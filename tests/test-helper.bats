#!/usr/bin/env bats
# Tests for tests/setup_suite.bash and tests/test_helper/common.bash, the
# isolation every test file gets. The scrub test means something only when
# the run starts with the variables set:
#   GIT_INDEX_FILE=/nonexistent COPILOT_PROJECT_DIR=x bats tests/test-helper.bats

# bats file_tags=scripts

bats_require_minimum_version 1.5.0

setup()
{
  load 'test_helper/common'
  common_setup
}

@test "common_setup: HOME and the XDG directories are inside the test's temp dir" {
  assert_equal "$HOME" "$BATS_TEST_TMPDIR/home"
  assert_equal "$XDG_CONFIG_HOME" "$HOME/.config"
  assert_equal "$XDG_STATE_HOME" "$HOME/.local/state"
  assert_equal "$XDG_CACHE_HOME" "$HOME/.cache"
  assert_equal "$XDG_DATA_HOME" "$HOME/.local/share"
  assert_dir_exists "$XDG_STATE_HOME"
}

@test "common_setup: stdin is not a terminal, even when bats runs in one" {
  run bash -c '[ -t 0 ]'
  assert_failure
}

@test "common_setup: the working directory and DOTFILES are this repository" {
  assert_equal "$DOTFILES" "$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  assert_equal "$PWD" "$DOTFILES"
  assert_file_exists "$DOTFILES/tests/setup_suite.bash"
}

@test "common_setup: a commit gets the test identity" {
  git init -q "$BATS_TEST_TMPDIR/repo"
  run git -C "$BATS_TEST_TMPDIR/repo" commit -q --allow-empty -m test
  assert_success
  run git -C "$BATS_TEST_TMPDIR/repo" log -1 --format='%an <%ae>'
  assert_output 'bats <bats@example.invalid>'
}

@test "setup_suite and common_setup: git and Copilot variables the caller set are gone" {
  assert_equal "${GIT_INDEX_FILE-unset}" unset
  assert_equal "${GIT_DIR-unset}" unset
  assert_equal "${GIT_WORK_TREE-unset}" unset
  assert_equal "${COPILOT_PROJECT_DIR-unset}" unset
  assert_equal "${COPILOT_HOOK_DIR-unset}" unset
}

@test "common_setup: bats inside a test is bin/bats, which needs nothing exported" {
  assert_equal "$(command -v bats)" "$BATS_ROOT/bin/bats"
  run env -u 'BASH_FUNC_bats_readlinkf%%' bats --version
  assert_success
  assert_output --partial "Bats "
}

@test "common_setup: a pinned tool still runs with HOME moved" {
  run shfmt --version
  assert_success
}

@test "setup_suite: uv keeps the caller's cache instead of the test's empty one" {
  command -v uv > /dev/null || skip "uv not installed"
  assert [ -n "${UV_CACHE_DIR-}" ]
  refute_regex "$UV_CACHE_DIR" "^$BATS_TEST_TMPDIR"
}

@test "helpers: bats-assert has the stderr assertions, and bats-file is loaded" {
  run --separate-stderr bash -c 'echo out; echo err >&2'
  assert_success
  assert_output out
  assert_stderr err
  assert_stderr_line --index 0 err
  refute_stderr --partial out
  touch "$BATS_TEST_TMPDIR/file"
  assert_file_exists "$BATS_TEST_TMPDIR/file"
}

# common_setup sources this file in every test, so a bats function in it would
# replace the one bats itself defined.
@test "setup_suite: the helper snapshot holds the three libraries and none of bats" {
  local snap="$BATS_RUN_TMPDIR/bats-helpers.bash"
  assert_file_exists "$snap"
  run grep -c -E '^(batslib_err|assert_output|assert_file_exists) \(\)' "$snap"
  assert_output 3
  run grep -c -E '^(run|load|skip|bats_load_library|setup_suite|bats_helper_load) \(\)' "$snap"
  assert_output 0
}

@test "setup_suite: a missing helper library aborts the run and says to run mise install" {
  mkdir -p "$BATS_TEST_TMPDIR/suite" "$BATS_TEST_TMPDIR/bin"
  cp "$BATS_TEST_DIRNAME/setup_suite.bash" "$BATS_TEST_TMPDIR/suite/"
  printf '@test "never runs" { true; }\n' > "$BATS_TEST_TMPDIR/suite/x.bats"
  # A mise that knows no install directory, as on a clone before mise install.
  printf '#!/bin/sh\necho /nonexistent\n' > "$BATS_TEST_TMPDIR/bin/mise"
  chmod +x "$BATS_TEST_TMPDIR/bin/mise"
  run env PATH="$BATS_TEST_TMPDIR/bin:$PATH" bats "$BATS_TEST_TMPDIR/suite/x.bats"
  assert_failure
  assert_output --partial 'bats helpers not installed: run mise install'
  refute_output --partial 'ok 1 never runs'
}
