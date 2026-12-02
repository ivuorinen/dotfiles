#!/usr/bin/env bats

# pubkey copies a public key to the clipboard. The guard matters more than the
# copy: without it the script pipes a missing file into pbcopy and reports
# success, leaving the user with a stale clipboard.

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  PUBKEY="$BATS_TEST_DIRNAME/../local/bin/pubkey"
  TMP="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMP/bin" "$TMP/home/.ssh"
  CLIP="$TMP/clipboard"
  cat > "$TMP/bin/pbcopy" << STUB
#!/usr/bin/env bash
cat > "$CLIP"
STUB
  chmod +x "$TMP/bin/pbcopy"
  printf 'ssh-rsa AAAADEFAULT user@host\n' > "$TMP/home/.ssh/id_rsa.pub"
}

@test "pubkey: copies the default key when no argument is given" {
  run env PATH="$TMP/bin:$PATH" HOME="$TMP/home" "$PUBKEY"
  assert_success
  grep -q 'AAAADEFAULT' "$CLIP"
}

@test "pubkey: confirms the copy on stdout" {
  run env PATH="$TMP/bin:$PATH" HOME="$TMP/home" "$PUBKEY"
  assert_output --partial "copied"
}

@test "pubkey: copies an explicitly named key" {
  printf 'ssh-ed25519 AAAAOTHER user@host\n' > "$TMP/other.pub"
  run env PATH="$TMP/bin:$PATH" HOME="$TMP/home" "$PUBKEY" "$TMP/other.pub"
  assert_success
  grep -q 'AAAAOTHER' "$CLIP"
}

@test "pubkey: a missing key file exits 1 and copies nothing" {
  run env PATH="$TMP/bin:$PATH" HOME="$TMP/home" "$PUBKEY" "$TMP/no-such.pub"
  assert_failure 1
  assert_file_not_exists "$CLIP"
}

@test "pubkey: the missing-key error goes to stderr" {
  run env PATH="$TMP/bin:$PATH" HOME="$TMP/home" bash -c "'$PUBKEY' '$TMP/no-such.pub' 2>&1 >/dev/null"
  assert_output --partial "no such key file"
}

@test "pubkey: a missing default key is reported, not silently copied" {
  rm "$TMP/home/.ssh/id_rsa.pub"
  run env PATH="$TMP/bin:$PATH" HOME="$TMP/home" "$PUBKEY"
  assert_failure 1
  assert_file_not_exists "$CLIP"
}
