#!/usr/bin/env bats
#
# Tests for config/lib.sh — the centralized logging + error/cleanup
# library. Verifies the level filter, error codes, cleanup helpers, and
# the critical invariant that sourcing is side-effect-free (no set -e,
# no traps) so it is safe to load into interactive shells.

# bats file_tags=shell

setup()
{
  load 'test_helper/common'
  common_setup
  LIB="$DOTFILES/config/lib.sh"
  export LIB
}

# ── Loading is side-effect-free ───────────────────────────────

@test "sourcing lib.sh does not enable set -e" {
  run bash -c 'source "$LIB"; false; echo survived'
  assert_success
  assert_output --partial "survived"
}

@test "double-sourcing is a no-op and returns cleanly" {
  run bash -c 'source "$LIB"; source "$LIB"; echo ok'
  assert_success
  assert_output --partial "ok"
}

# ── Simple logging ────────────────────────────────────────────

@test "lib::log prints a timestamped line to stdout" {
  run bash -c 'source "$LIB"; lib::log hello'
  assert_success
  assert_output --regexp '^\[[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\] hello$'
}

@test "lib::error prefixes ERROR and writes to stderr" {
  run bash -c 'source "$LIB"; lib::error boom 2>&1 1>/dev/null'
  assert_success
  assert_output --partial "ERROR: boom"
}

# ── Level filtering ───────────────────────────────────────────

@test "logger::debug is suppressed at the default INFO level" {
  run bash -c 'source "$LIB"; logger::debug hidden; logger::info shown'
  assert_success
  refute_output --partial "hidden"
  assert_output --partial "shown"
  assert_output --partial "[INFO]"
}

@test "logger::debug is shown when LOG_LEVEL=DEBUG" {
  run bash -c 'export LOG_LEVEL=DEBUG; source "$LIB"; logger::debug dbg'
  assert_success
  assert_output --partial "dbg"
  assert_output --partial "[DEBUG]"
}

@test "logger::warn and logger::error are shown at INFO" {
  run bash -c 'source "$LIB"; logger::warn careful; logger::error nope'
  assert_success
  assert_output --partial "[WARN]"
  assert_output --partial "careful"
  assert_output --partial "[ERROR]"
  assert_output --partial "nope"
}

@test "logger::log rejects an unknown level" {
  run bash -c 'source "$LIB"; logger::log NOPE x'
  assert_failure 1
  assert_output --partial "Invalid log level: NOPE"
}

@test "an invalid LOG_LEVEL falls back to INFO with a warning" {
  run bash -c 'export LOG_LEVEL=BOGUS; source "$LIB"; echo "LL=$LOG_LEVEL"'
  assert_success
  assert_output --partial "Invalid LOG_LEVEL: BOGUS"
  assert_output --partial "LL=INFO"
}

@test "logger::log with no arguments returns non-zero and emits an error" {
  run bash -c 'source "$LIB"; logger::log 2>&1'
  assert_failure
  assert_output --partial "missing level argument"
}

@test "LOG_LEVEL set to invalid value after sourcing still filters correctly" {
  run bash -c 'source "$LIB"; LOG_LEVEL=BOGUS; logger::debug hidden; logger::info shown'
  assert_success
  refute_output --partial "hidden"
  assert_output --partial "shown"
}

# ── Error codes ───────────────────────────────────────────────

@test "named error codes are exported with expected values" {
  run bash -c 'source "$LIB"; echo "$LIB_E_SUCCESS $LIB_E_INVALID_ARGUMENT $LIB_E_COMMAND_NOT_FOUND $LIB_E_FILE_NOT_FOUND"'
  assert_success
  assert_output "0 1 2 5"
}

# ── Cleanup ───────────────────────────────────────────────────

@test "lib::cleanup removes registered paths" {
  run env TMPDIR="$BATS_TEST_TMPDIR" bash -c 'source "$LIB"; f=$(mktemp); lib::register_cleanup "$f"; lib::cleanup; [[ -e "$f" ]] && echo EXISTS || echo GONE'
  assert_success
  assert_output --partial "GONE"
}

@test "lib::cleanup leaves an inherited TEMP_DIR alone" {
  run env TMPDIR="$BATS_TEST_TMPDIR" bash -c 'source "$LIB"; TEMP_DIR=$(mktemp -d); lib::cleanup; [[ -d "$TEMP_DIR" ]] && echo EXISTS || echo GONE; rm -rf "$TEMP_DIR"'
  assert_success
  assert_output --partial "EXISTS"
}
