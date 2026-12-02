#!/usr/bin/env bats

# x-ssl-expiry-date opens a TLS connection and reads the certificate's
# notAfter date. openssl is stubbed with a fixed expiry, so the test does not
# depend on a reachable host or on whatever a real certificate happens to say
# this week. date is left real — the GNU/BSD parsing fallback is part of what
# is under test.

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  SSLX="$BATS_TEST_DIRNAME/../local/bin/x-ssl-expiry-date"
  TMP="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMP/bin"
  CALLS="$TMP/calls"
  : > "$CALLS"
  for tool in sh bash env date mktemp rm cat; do
    ln -sf "$(command -v "$tool")" "$TMP/bin/$tool"
  done

  cat > "$TMP/bin/openssl" << STUB
#!/usr/bin/env bash
printf 'openssl %s\n' "\$*" >> "$CALLS"
case "\$1" in
  s_client)
    [ -n "\$SSL_UNREACHABLE" ] && exit 1
    printf 'CERTIFICATE\n'
    ;;
  x509)
    printf 'notAfter=Mar 14 12:00:00 2030 GMT\n'
    ;;
esac
STUB
  chmod +x "$TMP/bin/openssl"
}

sslx()
{
  run env PATH="$TMP/bin" "$SSLX" "$@"
}

@test "ssl-expiry: no argument prints usage" {
  sslx
  assert_output --partial "Usage:"
  assert_output --partial "domain1.org"
}

@test "ssl-expiry: -h prints usage" {
  sslx -h
  assert_output --partial "Usage:"
}

@test "ssl-expiry: reports the expiry date and remaining days" {
  sslx example.com
  assert_success
  assert_output --partial "example.com"
  assert_output --partial "Expires: Mar 14 12:00:00 2030 GMT"
  assert_output --partial "Days:"
}

@test "ssl-expiry: the day count is positive for a future certificate" {
  sslx example.com
  days=$(printf '%s\n' "$output" | sed -n 's/.*Days: //p')
  [ "$days" -gt 0 ]
}

@test "ssl-expiry: -d prints just the host and the day count" {
  sslx -d example.com
  assert_output --regexp '^example\.com: [0-9]+$'
  refute_output --partial "Expires"
}

@test "ssl-expiry: connects to port 443 by default" {
  sslx example.com
  grep -q 'connect example.com:443' "$CALLS"
}

@test "ssl-expiry: -p overrides the port" {
  sslx -p 8443 example.com
  grep -q 'connect example.com:8443' "$CALLS"
}

@test "ssl-expiry: an unreachable host exits 3 and says which URL failed" {
  run env PATH="$TMP/bin" SSL_UNREACHABLE=1 "$SSLX" example.com
  assert_failure 3
  assert_output --partial "Failed to get cert from https://example.com:443/"
}

@test "ssl-expiry: checks every domain given" {
  sslx example.com example.org
  assert_output --partial "example.com"
  assert_output --partial "example.org"
  grep -q 'connect example.org:443' "$CALLS"
}

@test "ssl-expiry: leaves no temp file behind" {
  # The certificate is downloaded to a temp file that an EXIT trap removes.
  # Pointing TMPDIR at an empty directory makes the leftover check exact.
  mkdir -p "$TMP/tmpdir"
  run env PATH="$TMP/bin" TMPDIR="$TMP/tmpdir" "$SSLX" example.com
  assert_success
  [ -z "$(ls -A "$TMP/tmpdir")" ]
}
