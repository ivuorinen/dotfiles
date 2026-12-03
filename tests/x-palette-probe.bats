#!/usr/bin/env bats
# Tests for local/bin/x-palette-probe. common_setup points stdin at
# /dev/null, so every colour query takes the no-tty path; the OSC round
# trip itself needs a real terminal and is not tested here.

# bats file_tags=theme

bats_require_minimum_version 1.5.0

setup()
{
  load 'test_helper/common'
  common_setup
  TMPDIR_TEST="$BATS_TEST_TMPDIR/work"
  mkdir -p "$TMPDIR_TEST"
  export TMPDIR_TEST
  PROBE="$BATS_TEST_DIRNAME/../local/bin/x-palette-probe"
}

@test "x-palette-probe: exits 0 without a terminal" {
  run "$PROBE"
  assert_success
}

@test "x-palette-probe: warns on stderr that queries are skipped" {
  run --separate-stderr "$PROBE"
  assert_success
  assert_stderr --partial "stdin is not a terminal"
  refute_output --partial "stdin is not a terminal"
}

@test "x-palette-probe: every query reports n/a without a terminal" {
  run --separate-stderr "$PROBE"
  assert_output --partial "Default fg (OSC 10): n/a (no tty)"
  assert_output --partial "Default bg (OSC 11): n/a (no tty)"
  [ "$(grep -c '^ *[0-9]\{1,2\} n/a (no tty)$' <<< "$output")" -eq 16 ]
}

@test "x-palette-probe: draws indexed swatches and the truecolor control row" {
  run --separate-stderr "$PROBE"
  assert_output --partial $'\033[41m'
  assert_output --partial $'\033[107m'
  assert_output --partial $'\033[48;2;255;0;0m'
  assert_output --partial "Truecolor control row (must NOT change):"
}
