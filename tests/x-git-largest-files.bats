#!/usr/bin/env bats

# x-git-largest-files.py reads packfiles with git verify-pack. The tests build
# a throwaway repository with one deliberately large object rather than
# pointing the script at this one, so the numbers are known and the result
# does not drift as this repo grows.

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  # See tests/claude-hooks-misc.bats: keeps fixture commits off the
  # 1Password-backed signing key, which costs 60s and fails when locked,
  # and keeps detached auto-maintenance from racing teardown's rm -rf.
  export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false \
    GIT_CONFIG_KEY_1=maintenance.auto GIT_CONFIG_VALUE_1=false
  # Same file: keeps fixture repos off the git environment a commit hook
  # inherits (GIT_INDEX_FILE and friends).
  unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR GIT_PREFIX

  GLF="$BATS_TEST_DIRNAME/../local/bin/x-git-largest-files.py"
  TMP="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMP"
  REPO="$TMP/repo"
  mkdir -p "$REPO"
  # No global or system git config: no hooks, no templates, no user identity
  # leaking in from the machine running the suite.
  export GIT_CONFIG_GLOBAL=/dev/null
  export GIT_CONFIG_SYSTEM=/dev/null
  git -C "$REPO" init --quiet
  # Random bytes so the object does not compress away to nothing.
  head -c 200000 /dev/urandom > "$REPO/big.bin"
  printf 'small\n' > "$REPO/small.txt"
  git -C "$REPO" add big.bin small.txt
  git -C "$REPO" commit --quiet -m "add files"
}

pack_it()
{
  git -C "$REPO" gc --quiet
}

glf()
{
  run env -C "$REPO" python3 "$GLF" "$@"
}

@test "glf: --help documents the options" {
  glf --help
  assert_success
  assert_output --partial -- "--files-exceeding"
  assert_output --partial -- "--match-count"
}

@test "glf: tells you to run git gc when there is no packfile" {
  # verify-pack has nothing to read in a repo of loose objects. Without the
  # guard the glob returns empty and git is handed no arguments.
  glf
  assert_failure 1
  assert_output --partial "No packfiles found"
  assert_output --partial "git gc"
}

@test "glf: finds the large file once the repo is packed" {
  pack_it
  glf
  assert_success
  assert_output --partial "big.bin"
}

@test "glf: prints the column header and the size unit" {
  pack_it
  glf
  assert_output --partial "All sizes in kB"
  assert_output --partial "path"
}

@test "glf: --match-count limits how many objects are listed" {
  pack_it
  glf --match-count 1
  # One data row: the header line plus one path.
  [ "$(printf '%s\n' "$output" | grep -c 'big.bin\|small.txt')" -eq 1 ]
}

@test "glf: --files-exceeding keeps the files above the cutoff" {
  pack_it
  glf --files-exceeding 1
  assert_output --partial "big.bin"
  refute_output --partial "small.txt"
}

@test "glf: --files-exceeding says so when nothing is that large" {
  pack_it
  glf --files-exceeding 999999
  assert_success
  assert_output --partial "No files found which match those criteria"
}

@test "glf: -p sorts by on-disk size instead of pack size" {
  pack_it
  glf -p
  assert_success
  assert_output --partial "big.bin"
}
