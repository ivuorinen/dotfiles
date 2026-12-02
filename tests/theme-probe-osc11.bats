#!/usr/bin/env bats

# bats file_tags=theme

setup()
{
  load 'test_helper/common'
  common_setup
  TMPDIR_TEST="$BATS_TEST_TMPDIR/work"
  mkdir -p "$TMPDIR_TEST"
  PROBE="$BATS_TEST_DIRNAME/../config/theme/probe-osc11"
}

@test "probe-osc11: dark hex => 'dark'" {
  printf '\033]11;rgb:1e1e/1e1e/2e2e\007' > "$TMPDIR_TEST/in"
  run "$PROBE" --input "$TMPDIR_TEST/in" --timeout 1
  assert_success
  assert_output "dark"
}

@test "probe-osc11: light hex => 'light'" {
  printf '\033]11;rgb:eff1/f5f5/f5f5\007' > "$TMPDIR_TEST/in"
  run "$PROBE" --input "$TMPDIR_TEST/in" --timeout 1
  assert_success
  assert_output "light"
}

@test "probe-osc11: ST-terminated reply => parsed from partial read" {
  printf '\033]11;rgb:1e1e/1e1e/2e2e\033\134' > "$TMPDIR_TEST/in"
  run "$PROBE" --input "$TMPDIR_TEST/in" --timeout 1
  assert_success
  assert_output "dark"
}

@test "probe-osc11: no response => empty stdout, exit 0" {
  : > "$TMPDIR_TEST/in"
  run "$PROBE" --input "$TMPDIR_TEST/in" --timeout 0.1
  assert_success
  refute_output
}

@test "probe-osc11: malformed response => empty stdout, exit 0" {
  printf 'not a valid sequence' > "$TMPDIR_TEST/in"
  run "$PROBE" --input "$TMPDIR_TEST/in" --timeout 0.1
  assert_success
  refute_output
}
