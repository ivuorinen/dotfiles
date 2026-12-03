#!/usr/bin/env bats
# Tests for local/bin/deja-hook.
#
# Each test runs the launcher with PATH set to a directory of stubs only, so a
# deja installed on the machine (or in CI) can never answer in a stub's place.

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  TMPDIR_TEST="$BATS_TEST_TMPDIR/work"
  mkdir -p "$TMPDIR_TEST"
  export TMPDIR_TEST
  SCRIPT="$DOTFILES/local/bin/deja-hook"
  STUBS="$TMPDIR_TEST/bin"
  mkdir -p "$STUBS" "$TMPDIR_TEST/empty"
  unset DEJA_HOOK_BIN DEJA_BIN

  # A stub prints its label and arguments, echoes stdin when asked to, and
  # exits with $STUB_EXIT (default 0). Only shell builtins: PATH has no tools.
  for name in deja hook-bin deja-bin; do
    cat > "$STUBS/$name" << EOF
#!/bin/sh
printf '%s:%s\n' "$name" "\$*"
if [ -n "\${STUB_STDIN:-}" ]; then
  while IFS= read -r line; do printf '%s\n' "\$line"; done
fi
exit "\${STUB_EXIT:-0}"
EOF
    chmod +x "$STUBS/$name"
  done
}

@test "deja-hook: passes --help through to deja" {
  run env PATH="$STUBS" "$BASH" "$SCRIPT" --help
  assert_success
  assert_output "deja:--help"
}

@test "deja-hook: returns deja's exit status when deja fails" {
  run env PATH="$STUBS" STUB_EXIT=3 "$BASH" "$SCRIPT" hook-context
  assert_failure 3
  assert_output "deja:hook-context"
}

@test "deja-hook: runs DEJA_HOOK_BIN first when it is executable" {
  run env PATH="$STUBS" DEJA_HOOK_BIN="$STUBS/hook-bin" \
    DEJA_BIN="$STUBS/deja-bin" "$BASH" "$SCRIPT" hook-prompt --copilot
  assert_success
  assert_output "hook-bin:hook-prompt --copilot"
}

@test "deja-hook: falls back to DEJA_BIN when DEJA_HOOK_BIN is stale" {
  run env PATH="$STUBS" DEJA_HOOK_BIN="$TMPDIR_TEST/missing" \
    DEJA_BIN="$STUBS/deja-bin" "$BASH" "$SCRIPT" hook-tool
  assert_success
  assert_output "deja-bin:hook-tool"
}

@test "deja-hook: falls back to deja on PATH when both overrides are unusable" {
  touch "$TMPDIR_TEST/not-executable"
  run env PATH="$STUBS" DEJA_HOOK_BIN="$TMPDIR_TEST/not-executable" \
    DEJA_BIN="$TMPDIR_TEST/missing" "$BASH" "$SCRIPT" hook-session-end
  assert_success
  assert_output "deja:hook-session-end"
}

@test "deja-hook: passes the hook payload on stdin through to deja" {
  run env PATH="$STUBS" STUB_STDIN=1 "$BASH" "$SCRIPT" hook-prompt \
    <<< '{"session_id":"s1"}'
  assert_success
  assert_line --index 0 "deja:hook-prompt"
  assert_line --index 1 '{"session_id":"s1"}'
}

@test "deja-hook: exits 0 with no output when deja is not installed" {
  run env PATH="$TMPDIR_TEST/empty" "$BASH" "$SCRIPT" hook-context --copilot
  assert_success
  refute_output
}
