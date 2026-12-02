#!/usr/bin/env bats

# x-clean-vendordirs deletes recursively, so the tests care most about what it
# does NOT remove. Everything runs in a temp tree.

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  CLEAN="$BATS_TEST_DIRNAME/../local/bin/x-clean-vendordirs"
  TMP="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMP/proj/node_modules/pkg" "$TMP/proj/vendor/lib" "$TMP/proj/src"
  mkdir -p "$TMP/proj/.hidden/node_modules" "$TMP/proj/keep_vendor_files"
  touch "$TMP/proj/src/app.js" "$TMP/proj/node_modules/pkg/index.js"
  touch "$TMP/proj/keep_vendor_files/note.txt"
  # A file (not a directory) named vendor must survive: the script matches -type d.
  touch "$TMP/proj/vendor.txt"
}

@test "clean-vendordirs: removes node_modules and vendor directories" {
  run "$CLEAN" "$TMP/proj"
  assert_success
  assert_dir_not_exists "$TMP/proj/node_modules"
  assert_dir_not_exists "$TMP/proj/vendor"
}

@test "clean-vendordirs: reaches dot-directories" {
  run "$CLEAN" "$TMP/proj"
  assert_success
  assert_dir_not_exists "$TMP/proj/.hidden/node_modules"
  assert_dir_exists "$TMP/proj/.hidden"
}

@test "clean-vendordirs: keeps source and unrelated directories" {
  run "$CLEAN" "$TMP/proj"
  assert_dir_exists "$TMP/proj/src"
  assert_file_exists "$TMP/proj/src/app.js"
  assert_dir_exists "$TMP/proj/keep_vendor_files"
  assert_file_exists "$TMP/proj/keep_vendor_files/note.txt"
}

@test "clean-vendordirs: keeps a file named vendor" {
  run "$CLEAN" "$TMP/proj"
  assert_file_exists "$TMP/proj/vendor.txt"
}

@test "clean-vendordirs: prints what it removed" {
  run "$CLEAN" "$TMP/proj"
  assert_output --partial "node_modules"
  assert_output --partial "vendor"
}

@test "clean-vendordirs: a missing directory is an error" {
  run "$CLEAN" "$TMP/no-such-dir"
  assert_failure 1
  assert_output --partial "does not exist"
}

@test "clean-vendordirs: defaults to the current directory" {
  run bash -c "cd '$TMP/proj' && '$CLEAN'"
  assert_success
  assert_dir_not_exists "$TMP/proj/node_modules"
}

@test "clean-vendordirs: succeeds on a tree with nothing to remove" {
  mkdir -p "$TMP/clean-tree/src"
  run "$CLEAN" "$TMP/clean-tree"
  assert_success
  assert_dir_exists "$TMP/clean-tree/src"
}
