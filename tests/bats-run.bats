#!/usr/bin/env bats
# scripts/bats-run.sh wraps the suite run in the pre-commit hook, CI and
# test-all.sh. It must keep bats' exit status and end with one block naming
# every failing test as file:line, plus GitHub annotations under Actions.

# bats file_tags=scripts

setup()
{
  load 'test_helper/common'
  common_setup
  RUN="$BATS_TEST_DIRNAME/../scripts/bats-run.sh"
  FIX="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$FIX"
  # printf, not a heredoc: bats 1.10 (Ubuntu's apt package) preprocesses any
  # line starting with `@test`, even inside a heredoc, so a heredoc fixture
  # became three extra tests of this file and a mangled sample.bats.
  printf '%s\n' \
    '#!/usr/bin/env bats' \
    'helper() { [ "$1" = ok ]; }' \
    '@test "passes" { true; }' \
    '@test "fails inline, with | pipe" {' \
    '  run echo hi' \
    '  [ "$output" = bye ]' \
    '}' \
    '@test "fails in helper" { helper nope; }' \
    > "$FIX/sample.bats"
  # A --jobs run exports its engine to every test; here it would read as the
  # caller's own choice.
  unset GITHUB_ACTIONS GITHUB_STEP_SUMMARY BATS_PARALLEL_BINARY_NAME
}

# run_wrapper [NAME=VALUE...] <command> [args...] — `run` with per-call
# environment, so GitHub Actions variables reach only the call that sets them.
run_wrapper()
{
  run env "$@"
}

@test "bats-run: a red run keeps bats' non-zero exit" {
  run_wrapper "$RUN" "$FIX/sample.bats"
  assert_failure
}

@test "bats-run: a green run exits 0 and prints no summary" {
  run_wrapper "$RUN" "$FIX/sample.bats" -f passes
  assert_success
  refute_output --partial "failing bats test"
}

@test "bats-run: the summary names every failure with file:line and assertion" {
  run_wrapper "$RUN" "$FIX/sample.bats"
  assert_output --partial "2 failing bats test(s)"
  assert_output --partial "sample.bats:6  fails inline, with | pipe"
  assert_output --partial '[ "$output" = bye ]'
}

@test "bats-run: a failure inside a helper points at the test's line" {
  run_wrapper "$RUN" "$FIX/sample.bats"
  # The helper is on line 2; the test that called it is on line 8.
  assert_output --partial "sample.bats:8  fails in helper"
  refute_output --partial "sample.bats:2 "
}

@test "bats-run: GitHub Actions gets escaped ::error annotations" {
  run_wrapper GITHUB_ACTIONS=true "$RUN" "$FIX/sample.bats"
  assert_output --regexp '::error file=.*sample\.bats,line=6,title=bats%3A fails inline%2C with [|] pipe::\[ "\$output" = bye ]'
  assert_output --partial "line=8,title=bats%3A fails in helper::"
}

@test "bats-run: GitHub Actions gets a job-summary table" {
  run_wrapper GITHUB_ACTIONS=true GITHUB_STEP_SUMMARY="$BATS_TEST_TMPDIR/summary.md" "$RUN" "$FIX/sample.bats"
  grep -q '^### 2 failing bats test(s)$' "$BATS_TEST_TMPDIR/summary.md"
  grep -qF '| fails inline, with \| pipe |' "$BATS_TEST_TMPDIR/summary.md"
}

@test "bats-run: no annotations outside GitHub Actions" {
  run_wrapper "$RUN" "$FIX/sample.bats"
  refute_output --partial "::error"
}

@test "bats-run: a bats abort says no report was written" {
  run_wrapper "$RUN" "$FIX/does-not-exist.bats"
  assert_failure
  assert_output --partial "no TAP report written"
}

# stub_path <rush|shim|none> — sets STUB_PATH: system tools, a bats that prints
# its engine and arguments instead of running anything, and rush as a binary,
# as a mise shim (a symlink to mise), or absent.
stub_path()
{
  local tools="$BATS_TEST_TMPDIR/tools" stub="$BATS_TEST_TMPDIR/stub" t
  mkdir -p "$tools" "$stub" "$BATS_TEST_TMPDIR/mise"
  for t in bash dirname mktemp rm getconf basename readlink awk wc tr cat; do
    ln -sf "$(command -v "$t")" "$tools/$t"
  done
  printf '%s\n' '#!/usr/bin/env bash' 'echo "ENGINE:${BATS_PARALLEL_BINARY_NAME-}"' \
    'printf "ARG:%s\n" "$@"' > "$stub/bats"
  chmod +x "$stub/bats"
  case "$1" in
    rush)
      printf '#!/bin/sh\n' > "$stub/rush"
      chmod +x "$stub/rush"
      ;;
    shim)
      mkdir -p "$BATS_TEST_TMPDIR/real"
      printf '#!/bin/sh\n' > "$BATS_TEST_TMPDIR/real/rush"
      printf '#!/bin/sh\n[ "$*" = "which rush" ] && echo %s\n' "$BATS_TEST_TMPDIR/real/rush" \
        > "$BATS_TEST_TMPDIR/mise/mise"
      chmod +x "$BATS_TEST_TMPDIR/real/rush" "$BATS_TEST_TMPDIR/mise/mise"
      ln -s "$BATS_TEST_TMPDIR/mise/mise" "$stub/rush"
      ;;
  esac
  STUB_PATH="$stub:$BATS_TEST_TMPDIR/mise:$tools"
}

@test "bats-run: flags alone run the repo's tests/ directory" {
  stub_path none
  run_wrapper PATH="$STUB_PATH" "$RUN" --filter-tags theme
  assert_success
  assert_output --partial "$(printf 'ARG:--filter-tags\nARG:theme')"
  assert_line "ARG:$DOTFILES/tests/"
}

@test "bats-run: a flag's value is not a test path, even when a directory has its name" {
  stub_path none
  # The working directory is the repo root, where the scripts tag is also a directory.
  assert_dir_exists scripts
  run_wrapper PATH="$STUB_PATH" "$RUN" --filter-tags scripts
  assert_success
  assert_output --partial "$(printf 'ARG:--filter-tags\nARG:scripts')"
  assert_line "ARG:$DOTFILES/tests/"
}

@test "bats-run: a test path, even a missing .bats file, adds no tests/" {
  stub_path none
  run_wrapper PATH="$STUB_PATH" "$RUN" "$FIX/sample.bats"
  assert_line "ARG:$FIX/sample.bats"
  refute_line "ARG:$DOTFILES/tests/"
  run_wrapper PATH="$STUB_PATH" "$RUN" "$FIX/missing.bats"
  assert_line "ARG:$FIX/missing.bats"
  refute_line "ARG:$DOTFILES/tests/"
}

@test "bats-run: with rush on PATH it adds --jobs <online CPUs> through rush" {
  local cpus
  cpus="$(getconf _NPROCESSORS_ONLN)"
  stub_path rush
  run_wrapper PATH="$STUB_PATH" "$RUN" "$FIX/sample.bats"
  assert_success
  assert_line "ENGINE:$BATS_TEST_TMPDIR/stub/rush"
  assert_output --partial "$(printf 'ARG:--jobs\nARG:%s' "$cpus")"
  assert_output --partial "bats-run: $cpus parallel jobs through rush"
}

@test "bats-run: a mise shim for rush gives bats the binary behind it" {
  stub_path shim
  run_wrapper PATH="$STUB_PATH" "$RUN" "$FIX/sample.bats"
  assert_success
  assert_line "ENGINE:$BATS_TEST_TMPDIR/real/rush"
  assert_line "ARG:--jobs"
}

@test "bats-run: without rush the run is serial" {
  stub_path none
  run_wrapper PATH="$STUB_PATH" "$RUN" "$FIX/sample.bats"
  assert_success
  assert_line "ENGINE:"
  refute_line "ARG:--jobs"
  assert_output --partial "bats-run: serial, no rush on PATH"
}

@test "bats-run: -j 1 is passed as given, through rush" {
  stub_path rush
  run_wrapper PATH="$STUB_PATH" "$RUN" -j 1 "$FIX/sample.bats"
  assert_success
  refute_line "ARG:--jobs"
  assert_output --partial "$(printf 'ARG:-j\nARG:1\nARG:%s' "$FIX/sample.bats")"
  assert_line "ENGINE:$BATS_TEST_TMPDIR/stub/rush"
}

@test "bats-run: -j4 and --jobs=4 are passed as given" {
  stub_path rush
  run_wrapper PATH="$STUB_PATH" "$RUN" -j4 "$FIX/sample.bats"
  refute_line "ARG:--jobs"
  assert_line "ARG:-j4"
  run_wrapper PATH="$STUB_PATH" "$RUN" --jobs=4 "$FIX/sample.bats"
  refute_line "ARG:--jobs"
  assert_line "ARG:--jobs=4"
}
