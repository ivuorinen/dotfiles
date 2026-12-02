#!/usr/bin/env bats

# x-open-ports formats listening sockets as a Markdown table or JSON. Both
# lsof and ss are stubbed with fixed output, so the tests assert the parsing
# and formatting rather than whatever happens to be listening on the host —
# which would make the suite depend on the machine running it.

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  PORTS="$BATS_TEST_DIRNAME/../local/bin/x-open-ports"
  TMP="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMP/bin"
  # The JSON path additionally uses cut; a missing entry here surfaces as a
  # bare exit 127 rather than a useful failure.
  for tool in bash env awk sort uniq cat grep sed cut tr head; do
    ln -sf "$(command -v "$tool")" "$TMP/bin/$tool"
  done
  cat > "$TMP/bin/lsof" << 'STUB'
#!/usr/bin/env bash
cat << 'OUT'
COMMAND PID USER FD TYPE DEVICE SIZE/OFF NODE NAME
sshd 1234 root 3u IPv4 12345 0t0 TCP *:22 (LISTEN)
nginx 5678 www-data 6u IPv4 23456 0t0 TCP 127.0.0.1:8080 (LISTEN)
OUT
STUB
  chmod +x "$TMP/bin/lsof"
}

ports()
{
  run env PATH="$TMP/bin" "$PORTS" "$@"
}

@test "x-open-ports: --help exits 0 and documents both formats" {
  ports --help
  assert_success
  assert_output --partial -- "--json"
  assert_output --partial "Usage:"
}

@test "x-open-ports: prints a markdown table by default" {
  ports
  assert_success
  assert_output --partial "| User"
  assert_output --partial "|---"
}

@test "x-open-ports: extracts the port from the address column" {
  ports
  assert_output --partial "22"
  assert_output --partial "8080"
}

@test "x-open-ports: reports the listening command" {
  ports
  assert_output --partial "sshd"
  assert_output --partial "nginx"
}

@test "x-open-ports: reports the owning user" {
  ports
  assert_output --partial "root"
  assert_output --partial "www-data"
}

@test "x-open-ports: does not emit the lsof header row as data" {
  ports
  refute_output --partial "SIZE/OFF"
  refute_output --partial "COMMAND PID USER"
}

@test "x-open-ports: --json produces parseable JSON" {
  ports --json
  assert_success
  printf '%s' "$output" | python3 -c 'import json,sys; json.load(sys.stdin)'
}

@test "x-open-ports: --json carries the same ports as the table" {
  ports --json
  assert_output --partial "22"
  assert_output --partial "8080"
}

@test "x-open-ports: an unknown option is rejected" {
  ports --definitely-not-an-option
  assert_failure
}
