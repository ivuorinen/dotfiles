#!/usr/bin/env bats
# Tests for local/bin/git-ls-existing.
#
# The fixture only stages files: git ls-files reads the index, so no commit
# (and no signing key) is needed.

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  # See tests/claude-hooks-misc.bats: keeps fixture repos off the git
  # environment a commit hook inherits (GIT_INDEX_FILE and friends).
  unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR GIT_PREFIX
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

  SCRIPT="$BATS_TEST_DIRNAME/../local/bin/git-ls-existing"
  TMPDIR_TEST="$BATS_TEST_TMPDIR/work"
  mkdir -p "$TMPDIR_TEST"
  export TMPDIR_TEST

  mkdir "$TMPDIR_TEST/repo"
  cd "$TMPDIR_TEST/repo" || return 1
  git init -q
  touch kept.md gone.md 'with space.md' other.txt
  git add .
}

@test "git-ls-existing: prints usage on --help" {
  run "$SCRIPT" --help
  assert_success
  assert_output --partial "Usage"
}

@test "git-ls-existing: exits non-zero outside a git work tree" {
  cd "$TMPDIR_TEST"
  run "$SCRIPT"
  assert_failure
  assert_output --partial "not a git repository"
}

@test "git-ls-existing: omits a tracked file deleted from the work tree" {
  rm gone.md
  run "$SCRIPT"
  assert_success
  assert_output "$(printf '%s\n' kept.md other.txt 'with space.md')"
}

@test "git-ls-existing: passes pathspecs to git ls-files" {
  run "$SCRIPT" '*.txt'
  assert_success
  assert_output "other.txt"
}

@test "git-ls-existing: passes git ls-files options through" {
  touch new.md
  run "$SCRIPT" --cached --others --exclude-standard '*.md'
  assert_success
  assert_output --partial "new.md"
  assert_output --partial "kept.md"
}

@test "git-ls-existing: -z ends each path with NUL" {
  rm gone.md
  run bash -c '"$1" -z "*.md" | tr "\0" "|"' _ "$SCRIPT"
  assert_success
  assert_output "kept.md|with space.md|"
}

@test "git-ls-existing: keeps a tracked symlink whose target is missing" {
  ln -s missing-target dangling.md
  git add dangling.md
  run "$SCRIPT" '*.md'
  assert_success
  assert_output --partial "dangling.md"
}

@test "git-ls-existing: --full-name from a subdirectory checks from the top" {
  mkdir sub
  touch sub/inner.md
  git add sub/inner.md
  rm gone.md
  cd sub
  run "$SCRIPT" --full-name ':/*.md'
  assert_success
  assert_output "$(printf '%s\n' kept.md sub/inner.md 'with space.md')"
}
