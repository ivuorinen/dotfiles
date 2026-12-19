#!/usr/bin/env bats
#
# Tests for local/bin/x-what-is-keeping-volume. The macOS tools it reads
# (mount, diskutil, plutil, hdiutil, lsof) are stubs on PATH, so the suite runs
# on any host and never depends on what is plugged in.

bats_require_minimum_version 1.5.0

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  SCRIPT="$DOTFILES/local/bin/x-what-is-keeping-volume"
  STUBS="$BATS_TEST_TMPDIR/bin"
  MOUNTS="$BATS_TEST_TMPDIR/mounts"
  HOLDERS="$BATS_TEST_TMPDIR/holders"
  IMAGES="$BATS_TEST_TMPDIR/images"
  mkdir -p "$STUBS"
  : > "$HOLDERS"
  : > "$IMAGES"

  cat > "$MOUNTS" << 'EOF'
/dev/disk3s1s1 on / (apfs, sealed, local, read-only, journaled)
devfs on /dev (devfs, local, nobrowse)
map auto_home on /System/Volumes/Data/home (autofs, automounted, nobrowse)
/dev/disk3s3 on /Volumes/Recovery (apfs, local, journaled, nobrowse)
/dev/disk5s2 on /Volumes/USB Stick (apfs, local, nodev, nosuid, journaled)
EOF

  stub mount "cat '$MOUNTS'"
  # diskutil info -plist <mount point>: only / and Recovery are internal.
  stub diskutil 'case "$3" in / | /Volumes/Recovery) echo false ;; *) echo true ;; esac'
  stub plutil 'cat'
  stub hdiutil "cat '$IMAGES'"
  # lsof exits 1 when nothing is open, as the real one does.
  stub lsof "[ -s '$HOLDERS' ] || exit 1; cat '$HOLDERS'"
  PATH="$STUBS:$PATH"
}

stub()
{
  printf '#!/bin/sh\n%s\n' "$2" > "$STUBS/$1"
  chmod +x "$STUBS/$1"
}

# lsof -F pcLfn output: one process with two open files, one with its cwd.
hold_volume()
{
  cat > "$HOLDERS" << 'EOF'
p501
cGoogle Chrome
Lalice
f12
n/Volumes/USB Stick/first file.txt
f13
n/Volumes/USB Stick/second.txt
p777
czsh
Lbob
fcwd
n/Volumes/USB Stick
EOF
}

# hdiutil info output for one attached image. $1: path of the image file.
attach_image()
{
  cat > "$IMAGES" << EOF
framework       : 710
driver          : 710
================================================
image-path      : $1
image-alias     : $1
image-type      : read/write disk image
process ID      : 51342
framework name  : DiskImages2
/dev/disk6	GUID_partition_scheme
/dev/disk6s1	C12A7328-F81F-11D2-BA4B-00A0C93EC93B
EOF
}

@test "x-what-is-keeping-volume: prints usage on --help" {
  run "$SCRIPT" --help
  assert_success
  assert_output --partial "Usage: x-what-is-keeping-volume"
}

@test "x-what-is-keeping-volume: rejects an unknown argument" {
  run "$SCRIPT" --nope
  assert_failure 2
  assert_output --partial "Unknown argument: --nope"
}

@test "x-what-is-keeping-volume: refuses to run without the macOS tools" {
  rm "$STUBS"/*
  for tool in bash dirname; do
    ln -s "$(command -v "$tool")" "$STUBS/$tool"
  done
  PATH="$STUBS" run "$STUBS/bash" "$SCRIPT"
  assert_failure 2
  assert_output --partial "only works on macOS"
}

@test "x-what-is-keeping-volume: lists each process with its open file count and first path" {
  hold_volume
  run "$SCRIPT"
  assert_failure 1
  assert_line "/Volumes/USB Stick"
  assert_line --regexp '^ +501 +alice +Google Chrome +2 +/Volumes/USB Stick/first file\.txt$'
  assert_line --regexp '^ +777 +bob +zsh +1 +/Volumes/USB Stick$'
}

@test "x-what-is-keeping-volume: skips internal volumes" {
  hold_volume
  run "$SCRIPT"
  assert_failure 1
  refute_output --partial "Recovery"
  refute_line "/"
}

@test "x-what-is-keeping-volume: succeeds when no process uses the volume" {
  run "$SCRIPT"
  assert_success
  assert_line "/Volumes/USB Stick"
  assert_line --partial "no processes found"
}

@test "x-what-is-keeping-volume: succeeds when no external volume is mounted" {
  echo '/dev/disk3s1s1 on / (apfs, sealed, local)' > "$MOUNTS"
  run "$SCRIPT"
  assert_success
  assert_output --partial "No external volumes are mounted"
}

@test "x-what-is-keeping-volume: fails when the mount table cannot be read" {
  stub mount 'exit 1'
  run "$SCRIPT"
  assert_failure 1
  refute_output --partial "No external volumes"
}

@test "x-what-is-keeping-volume: warns on stderr that other users' processes are hidden" {
  [[ $EUID -ne 0 ]] || skip "root sees every process"
  run --separate-stderr "$SCRIPT"
  assert_success
  refute_output --partial "sudo"
  assert_stderr --regexp 'sudo .*x-what-is-keeping-volume'
}

@test "x-what-is-keeping-volume: keeps a volume name containing ' on ' and parentheses whole" {
  echo '/dev/disk5s2 on /Volumes/Work on tour (old) (hfs, local, journaled)' > "$MOUNTS"
  run "$SCRIPT"
  assert_success
  assert_line "/Volumes/Work on tour (old)"
}

@test "x-what-is-keeping-volume: replaces control characters in a volume name" {
  printf '/dev/disk5s2 on /Volumes/evil\033[31m (msdos, local)\n' > "$MOUNTS"
  run "$SCRIPT"
  assert_success
  assert_line "/Volumes/evil?[31m"
}

# An attached image keeps its file open in diskimagesiod, which runs as another
# user, so lsof without root reports nothing.
@test "x-what-is-keeping-volume: reports a disk image attached from the volume" {
  attach_image "/Volumes/USB Stick/my backup.sparsebundle"
  run "$SCRIPT"
  assert_failure 1
  assert_line --partial "/Volumes/USB Stick/my backup.sparsebundle (PID 51342)"
  assert_line --partial "diskutil eject /dev/disk6"
  refute_output --partial "no processes found"
}

@test "x-what-is-keeping-volume: ignores a disk image stored elsewhere" {
  attach_image "/Volumes/USB Stick 2/other.dmg"
  run "$SCRIPT"
  assert_success
  refute_output --partial "other.dmg"
}
