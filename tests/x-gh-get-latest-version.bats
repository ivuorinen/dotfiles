#!/usr/bin/env bats
# Tests for local/bin/x-gh-get-latest-version.
# Argument-parsing tests need no stubs (parse_arguments exits before any curl call).
# API-behaviour tests use a sequenced curl stub: each call reads its body from
# $STUB_DIR/res_N.json and its HTTP code from $STUB_DIR/code_N (0-indexed counter).

# bats file_tags=bin

bats_require_minimum_version 1.5.0

setup()
{
  load 'test_helper/common'
  common_setup
  STUB_DIR="$BATS_TEST_TMPDIR/stubs"
  mkdir -p "$STUB_DIR"
  export STUB_DIR
  export PATH="$STUB_DIR:$PATH"
  export _RATE_OK='{"resources":{"core":{"remaining":5000,"reset":9999999999}}}'
}

# Install the sequenced curl stub into STUB_DIR.
# When called with -o FILE (api_request pattern): body → FILE, code → stdout.
# When called without -o (check_rate_limits pattern): body → stdout.
_install_curl_stub()
{
  cat > "$STUB_DIR/curl" << 'STUB'
#!/usr/bin/env bash
n=$(cat "$STUB_DIR/call_count" 2>/dev/null || echo 0)
echo $((n + 1)) > "$STUB_DIR/call_count"
printf '%s\n' "$*" >> "$STUB_DIR/argv"
for a in "$@"; do
  [[ "$a" == "@-" ]] && cat >> "$STUB_DIR/stdin"
done
body=$(cat "$STUB_DIR/res_${n}.json" 2>/dev/null || echo '{}')
code=$(cat "$STUB_DIR/code_${n}" 2>/dev/null || echo 200)
output_file=""
for ((i = 1; i <= $#; i++)); do
  if [[ "${!i}" == "-o" ]]; then
    j=$((i + 1))
    output_file="${!j}"
    break
  fi
done
if [[ -n "$output_file" ]]; then
  printf '%s' "$body" > "$output_file"
  printf '%s' "$code"
else
  printf '%s' "$body"
fi
STUB
  chmod +x "$STUB_DIR/curl"
  echo 0 > "$STUB_DIR/call_count"
}

# Set the body and HTTP code for call N (0-indexed).
_set_curl_response()
{
  local n="$1" body="$2" code="${3:-200}"
  printf '%s' "$body" > "$STUB_DIR/res_${n}.json"
  printf '%s' "$code" > "$STUB_DIR/code_${n}"
}

# ── Argument parsing — exits before any curl call ────────────────────────────

@test "no args: shows usage, exits 0" {
  run bash local/bin/x-gh-get-latest-version
  assert_success
  assert_output --partial "Usage: x-gh-get-latest-version"
}

@test "--help: shows usage, exits 0" {
  run bash local/bin/x-gh-get-latest-version --help
  assert_success
  [[ "$output" == "Usage: x-gh-get-latest-version"* ]]
}

@test "unknown flag: exits non-zero, prints 'Unknown option'" {
  run bash local/bin/x-gh-get-latest-version owner/repo --bogus-flag
  assert_failure
  assert_output --partial "Unknown option"
}

@test "--branch without value: exits 1, mentions --branch in error" {
  run bash local/bin/x-gh-get-latest-version owner/repo --branch
  assert_failure 1
  assert_output --partial -- "--branch"
}

@test "two positional args: exits non-zero, prints 'Unexpected argument'" {
  run bash local/bin/x-gh-get-latest-version owner/repo extra-arg
  assert_failure
  assert_output --partial "Unexpected argument"
}

# ── API error handling — curl stub required ───────────────────────────────────

@test "404 from API: exits 2" {
  _install_curl_stub
  # Call 0: check_rate_limits (no -o)
  _set_curl_response 0 "$_RATE_OK" 200
  # Call 1: check_repository via api_request (-o FILE)
  _set_curl_response 1 '{"message":"Not Found"}' 404
  run bash local/bin/x-gh-get-latest-version owner/nonexistent
  assert_failure 2
  [[ "$output" == *"not found"* || "$output" == *"Not Found"* || "$output" == *"Repository"* ]]
}

@test "403 rate-limit exceeded: exits 3" {
  _install_curl_stub
  # Call 0: check_rate_limits (no -o)
  _set_curl_response 0 "$_RATE_OK" 200
  # Call 1: check_repository (-o FILE) — triggers 403 rate-limit path
  _set_curl_response 1 \
    '{"message":"API rate limit exceeded","rate":{"reset":9999999999}}' 403
  run bash local/bin/x-gh-get-latest-version owner/repo
  assert_failure 3
  assert_output --partial "rate limit"
}

@test "401 bad token: rate-limit check warns instead of exiting silently" {
  # The advisory rate-limit check used to die under set -e on the error body,
  # so an expired GITHUB_TOKEN produced a bare exit 1 with no message.
  _install_curl_stub
  _set_curl_response 0 '{"message":"Bad credentials"}' 401
  _set_curl_response 1 '{"message":"Bad credentials"}' 401
  GITHUB_TOKEN=expired run bash local/bin/x-gh-get-latest-version owner/repo
  assert_failure 1
  assert_output --partial "GITHUB_TOKEN was rejected"
  assert_output --partial "GitHub API error (401): Bad credentials"
}

@test "successful release fetch: exits 0, prints release tag" {
  _install_curl_stub
  # Call 0: check_rate_limits (no -o)
  _set_curl_response 0 "$_RATE_OK" 200
  # Call 1: check_repository (-o FILE)
  _set_curl_response 1 \
    '{"full_name":"owner/repo","default_branch":"main"}' 200
  # Call 2: get_release_version → /releases (-o FILE)
  _set_curl_response 2 \
    '[{"tag_name":"v1.2.3","prerelease":false,"created_at":"2024-01-01T00:00:00Z"}]' 200
  run bash local/bin/x-gh-get-latest-version owner/repo
  assert_success
  assert_output --partial "v1.2.3"
  # $output carries stderr too. api_request's temp-file trap fires in a
  # $(...) subshell after its local is gone; it must not trip set -u.
  refute_output --partial "unbound variable"
}

@test "GITHUB_TOKEN goes to curl on stdin, never on the command line" {
  # Any local user can read a process's argv.
  _install_curl_stub
  _set_curl_response 0 "$_RATE_OK" 200
  _set_curl_response 1 \
    '{"full_name":"owner/repo","default_branch":"main"}' 200
  _set_curl_response 2 \
    '[{"tag_name":"v1.2.3","prerelease":false,"created_at":"2024-01-01T00:00:00Z"}]' 200
  GITHUB_TOKEN=secret-token run bash local/bin/x-gh-get-latest-version owner/repo
  assert_success
  run ! grep -q 'secret-token' "$STUB_DIR/argv"
  [ "$(grep -cx 'Authorization: token secret-token' "$STUB_DIR/stdin")" -eq 3 ]
}
