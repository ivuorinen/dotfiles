#!/usr/bin/env bats

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  TMPDIR_TEST="$BATS_TEST_TMPDIR/work"
  mkdir -p "$TMPDIR_TEST"
}

@test "x-foreach: exits 1 with usage when fewer than 2 args given" {
  run bash local/bin/x-foreach
  assert_failure 1
  assert_output --partial "Usage:"
}

@test "x-foreach: runs command in each matched directory" {
  mkdir -p "$TMPDIR_TEST/alpha" "$TMPDIR_TEST/beta"
  run bash local/bin/x-foreach "ls -d $TMPDIR_TEST/*/" echo ok
  assert_success
  assert_output --partial "ok"
}
