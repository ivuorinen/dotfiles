#!/usr/bin/env bats

# x-have backs `x-have <cmd> && ...` guards throughout the repo, so its exit
# code is the contract — dfm-install, the theme handlers and several x- tools
# branch on it.

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  X_HAVE="$BATS_TEST_DIRNAME/../local/bin/x-have"
}

@test "x-have: exits 0 for a command that exists" {
  run "$X_HAVE" bash
  assert_success
}

@test "x-have: exits 1 for a command that does not exist" {
  run "$X_HAVE" definitely-not-a-real-command-xyz
  assert_failure 1
}

@test "x-have: stays silent unless VERBOSE is set" {
  run "$X_HAVE" bash
  assert_success
  refute_output
}

@test "x-have: VERBOSE=1 reports the command as available" {
  VERBOSE=1 run "$X_HAVE" bash
  assert_success
  assert_output --partial "bash"
  assert_output --partial "available"
}

@test "x-have: VERBOSE=1 reports a missing command" {
  VERBOSE=1 run "$X_HAVE" definitely-not-a-real-command-xyz
  assert_failure 1
  assert_output --partial "NOT available"
}

@test "x-have: no argument prints usage and exits 1" {
  run "$X_HAVE"
  assert_failure 1
  assert_output --partial "Usage:"
}

@test "x-have: more than one argument prints usage and exits 1" {
  run "$X_HAVE" bash sh
  assert_failure 1
  assert_output --partial "Usage:"
}
