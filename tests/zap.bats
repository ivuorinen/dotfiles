#!/usr/bin/env bats

# zap deletes files recursively from the current tree. Every test runs inside
# a temp directory: a bug in the selection logic must not be able to reach the
# repository.

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  ZAP="$BATS_TEST_DIRNAME/../local/bin/zap"
  TMP="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMP/nested/deeper"
  touch "$TMP/.DS_Store" "$TMP/nested/.DS_Store"
  touch "$TMP/mod.pyc" "$TMP/nested/deeper/other.pyc"
  touch "$TMP/keep.txt" "$TMP/nested/keep.py"
}

@test "zap ds: removes .DS_Store recursively" {
  run bash -c "cd '$TMP' && '$ZAP' ds"
  assert_success
  assert_not_exists "$TMP/.DS_Store"
  assert_not_exists "$TMP/nested/.DS_Store"
}

@test "zap ds: leaves .pyc and ordinary files alone" {
  bash -c "cd '$TMP' && '$ZAP' ds"
  assert_exists "$TMP/mod.pyc"
  assert_exists "$TMP/keep.txt"
  assert_exists "$TMP/nested/keep.py"
}

@test "zap pyc: removes .pyc recursively and keeps .py" {
  run bash -c "cd '$TMP' && '$ZAP' pyc"
  assert_success
  assert_not_exists "$TMP/mod.pyc"
  assert_not_exists "$TMP/nested/deeper/other.pyc"
  assert_exists "$TMP/nested/keep.py"
}

@test "zap pyc: leaves .DS_Store alone" {
  bash -c "cd '$TMP' && '$ZAP' pyc"
  assert_exists "$TMP/.DS_Store"
}

@test "zap all: removes both kinds and keeps the rest" {
  run bash -c "cd '$TMP' && '$ZAP' all"
  assert_success
  assert_not_exists "$TMP/.DS_Store"
  assert_not_exists "$TMP/mod.pyc"
  assert_exists "$TMP/keep.txt"
  assert_exists "$TMP/nested/keep.py"
}

@test "zap: unknown target exits 1 with usage on stderr" {
  run bash -c "cd '$TMP' && '$ZAP' bogus 2>&1 >/dev/null"
  assert_failure 1
  assert_output --partial "Usage:"
}

@test "zap: no argument exits 1 and deletes nothing" {
  run bash -c "cd '$TMP' && '$ZAP'"
  assert_failure 1
  assert_exists "$TMP/.DS_Store"
  assert_exists "$TMP/mod.pyc"
}
