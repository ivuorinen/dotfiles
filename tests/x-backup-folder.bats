#!/usr/bin/env bats

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  WORK_DIR="$BATS_TEST_TMPDIR/work"
  mkdir -p "$WORK_DIR"
  SCRIPT="$(pwd)/local/bin/x-backup-folder"
  cd "$WORK_DIR" || exit 1
}

@test "x-backup-folder: exits 1 with clear message for nonexistent directory" {
  run bash "$SCRIPT" "/tmp/does-not-exist-$$"
  assert_failure 1
  assert_output --partial "does not exist"
}

@test "x-backup-folder: creates tar.gz for existing directory" {
  mkdir -p "$WORK_DIR/src"
  echo "hello" > "$WORK_DIR/src/file.txt"
  run bash "$SCRIPT" "$WORK_DIR/src"
  assert_success
  local found=0
  for f in ./*.tar.gz; do [ -f "$f" ] && found=1 && break; done
  [ "$found" -eq 1 ]
}

@test "x-backup-folder: exits 1 when no arguments given" {
  run bash "$SCRIPT"
  assert_failure 1
}
