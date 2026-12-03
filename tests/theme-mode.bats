#!/usr/bin/env bats

# bats file_tags=theme

setup()
{
  load 'test_helper/common'
  common_setup
  TMPDIR_TEST="$BATS_TEST_TMPDIR/work"
  mkdir -p "$TMPDIR_TEST"
  export XDG_STATE_HOME="$TMPDIR_TEST"
  THEME_MODE="$BATS_TEST_DIRNAME/../local/bin/theme-mode"
}

@test "theme-mode: prints state file content when present" {
  mkdir -p "$TMPDIR_TEST/dotfiles-theme"
  echo "light" > "$TMPDIR_TEST/dotfiles-theme/mode"
  run "$THEME_MODE"
  assert_success
  assert_output "light"
}

@test "theme-mode: defaults to dark when no state file and no TTY" {
  # common_setup points stdin at /dev/null, so [ -t 0 ] is false
  run "$THEME_MODE"
  assert_success
  assert_output "dark"
}

@test "theme-mode: trims trailing newline from state file" {
  mkdir -p "$TMPDIR_TEST/dotfiles-theme"
  printf 'dark\n' > "$TMPDIR_TEST/dotfiles-theme/mode"
  run "$THEME_MODE"
  assert_output "dark"
}
