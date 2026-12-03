#!/usr/bin/env bats
# scripts/bats-affected.sh picks the bats files a push's changed paths can
# break, for the pre-push hook. --list prints the selection on stdout without
# running it; the reason (shared file, nothing covered) goes to stderr.

# bats file_tags=scripts

bats_require_minimum_version 1.5.0

setup()
{
  load 'test_helper/common'
  common_setup
  AFFECTED="$BATS_TEST_DIRNAME/../scripts/bats-affected.sh"
}

# stub_bats [status] — sets STUB to a directory holding a bats that prints its
# arguments instead of running anything, then exits with status (default 0).
stub_bats()
{
  STUB="$BATS_TEST_TMPDIR/stub"
  mkdir -p "$STUB"
  printf '%s\n' '#!/usr/bin/env bash' 'printf "ARG:%s\n" "$@"' "exit ${1:-0}" > "$STUB/bats"
  chmod +x "$STUB/bats"
}

@test "bats-affected: local/bin/dfm-install selects tests/dfm.bats" {
  # The pairing a file-name mapping missed: dfm.bats reaches the script
  # through the dispatcher, as `dfm install`.
  run --separate-stderr "$AFFECTED" --list local/bin/dfm-install
  assert_success
  assert_line tests/dfm.bats
  assert_line tests/dfm-install-mise.bats
}

@test "bats-affected: a test file selects only itself" {
  run --separate-stderr "$AFFECTED" --list tests/x-hr.bats
  assert_success
  assert_output tests/x-hr.bats
}

@test "bats-affected: a script selects the test file named after it" {
  # This file names the path too, so it is selected alongside.
  run --separate-stderr "$AFFECTED" --list local/bin/git-fsck-dirs
  assert_success
  assert_line tests/git-fsck-dirs.bats
}

@test "bats-affected: a shared library selects the whole suite and says why" {
  run --separate-stderr "$AFFECTED" --list local/bin/x-hr config/lib.sh
  assert_success
  assert_output tests/
  assert_stderr "bats-affected: config/lib.sh is shared, running the whole suite"
}

@test "bats-affected: the test helper, hook libraries and runners select the whole suite" {
  # Each path must exist: the selector matches path strings, so a misspelt
  # library name in both lists would pass while the real file ran nothing.
  local p
  for p in tests/test_helper/common.bash tests/setup_suite.bash .claude/hooks/lib/host.sh \
    scripts/bats-run.sh scripts/bats-affected.sh local/bin/msgr config/theme/_lib.sh; do
    assert_file_exists "$p"
    run --separate-stderr "$AFFECTED" --list "$p"
    assert_output tests/
  done
}

# A path with a space that no test names. Assembled from two parts so this
# file never holds it whole, or the selector would find this file.
unmatched()
{
  local p="local/bin/zz unmatched"
  printf '%s' "$p name"
}

@test "bats-affected: a path nothing covers selects nothing and exits 0" {
  run --separate-stderr "$AFFECTED" --list "$(unmatched)"
  assert_success
  refute_output
  assert_stderr "bats-affected: no bats test covers: $(unmatched)"
}

@test "bats-affected: a path with a space does not hide the other paths' tests" {
  run --separate-stderr "$AFFECTED" --list "$(unmatched)" tests/x-hr.bats
  assert_success
  assert_output tests/x-hr.bats
}

@test "bats-affected: a deleted test file selects nothing" {
  run --separate-stderr "$AFFECTED" --list tests/no-longer-here.bats
  assert_success
  refute_output
}

@test "bats-affected: without --list it runs the selection through bats-run.sh" {
  stub_bats
  run --separate-stderr env PATH="$STUB:$PATH" "$AFFECTED" tests/x-hr.bats
  assert_success
  assert_line "ARG:tests/x-hr.bats"
  refute_line "ARG:$DOTFILES/tests/"
  assert_stderr --partial "bats-affected: running 1 test file(s): tests/x-hr.bats"
}

@test "bats-affected: -h and --help print the usage and run nothing" {
  # Before, a help flag was taken for a changed path and ran every test file
  # that mentions it.
  local flag
  stub_bats
  for flag in -h --help; do
    run --separate-stderr env PATH="$STUB:$PATH" "$AFFECTED" "$flag"
    assert_success
    assert_line --index 0 "Usage: scripts/bats-affected.sh [-h] [--list] [path]..."
    assert_line --partial -- "--list"
    refute_line --partial "ARG:"
  done
}

@test "bats-affected: a failing run exits with bats' own status, so the push stops" {
  stub_bats 3
  run --separate-stderr env PATH="$STUB:$PATH" "$AFFECTED" tests/x-hr.bats
  assert_failure 3
  assert_line "ARG:tests/x-hr.bats"
}

@test "bats-affected: without --list a shared file runs the whole suite" {
  stub_bats
  run --separate-stderr env PATH="$STUB:$PATH" "$AFFECTED" config/alias
  assert_success
  assert_line "ARG:$DOTFILES/tests/"
}
