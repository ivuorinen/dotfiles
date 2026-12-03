#!/usr/bin/env bats

# x-dc creates a directory. The interesting cases are idempotence and that it
# never reports failure for an already-existing path, since callers chain on
# its exit code.

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  X_DC="$BATS_TEST_DIRNAME/../local/bin/x-dc"
  TMP="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMP"
}

@test "x-dc: creates a directory" {
  run "$X_DC" "$TMP/new"
  assert_success
  assert_dir_exists "$TMP/new"
}

@test "x-dc: creates intermediate directories" {
  run "$X_DC" "$TMP/deep/nested/path"
  assert_success
  assert_dir_exists "$TMP/deep/nested/path"
}

@test "x-dc: is idempotent for an existing directory" {
  mkdir -p "$TMP/existing"
  run "$X_DC" "$TMP/existing"
  assert_success
  assert_dir_exists "$TMP/existing"
}

@test "x-dc: is silent unless VERBOSE is set" {
  run "$X_DC" "$TMP/quiet"
  refute_output
}

@test "x-dc: VERBOSE reports creation" {
  VERBOSE=1 run "$X_DC" "$TMP/loud"
  assert_success
  assert_output --partial "Creating directory"
}

@test "x-dc: VERBOSE distinguishes an existing directory" {
  mkdir -p "$TMP/there"
  VERBOSE=1 run "$X_DC" "$TMP/there"
  assert_success
  assert_output --partial "already exists"
}

@test "x-dc: no argument prints usage and exits 1" {
  run "$X_DC"
  assert_failure 1
  assert_output --partial "Usage:"
}

@test "x-dc: more than one argument is rejected" {
  run "$X_DC" "$TMP/a" "$TMP/b"
  assert_failure 1
  assert_dir_not_exists "$TMP/a"
}
