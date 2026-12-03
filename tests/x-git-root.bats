#!/usr/bin/env bats

# x-git-root backs the `cdgr` alias as cd "$(x-git-root)". A silent failure
# would cd to the home directory, so the non-repo path must exit non-zero and
# print nothing on stdout.

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  X_GIT_ROOT="$BATS_TEST_DIRNAME/../local/bin/x-git-root"
  TMP="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMP"
}

@test "x-git-root: prints the repository top level from inside a repo" {
  run bash -c "cd '$BATS_TEST_DIRNAME/..' && '$X_GIT_ROOT'"
  assert_success
  # -e, not -d: in a linked worktree .git is a file pointing at the gitdir.
  assert_exists "$output/.git"
}

@test "x-git-root: prints the top level from a subdirectory, not the cwd" {
  run bash -c "cd '$BATS_TEST_DIRNAME' && '$X_GIT_ROOT'"
  assert_success
  refute_output "$BATS_TEST_DIRNAME"
  assert_exists "$output/.git"
}

@test "x-git-root: exits 1 outside a repository" {
  run bash -c "cd '$TMP' && '$X_GIT_ROOT'"
  assert_failure 1
}

@test "x-git-root: writes nothing to stdout outside a repository" {
  # cd "$(x-git-root)" would land in \$HOME if the error leaked to stdout.
  run bash -c "cd '$TMP' && '$X_GIT_ROOT' 2>/dev/null"
  assert_failure 1
  refute_output
}

@test "x-git-root: reports the failure on stderr" {
  run bash -c "cd '$TMP' && '$X_GIT_ROOT' 2>&1 >/dev/null"
  assert_output --partial "Not in a git repository"
}
