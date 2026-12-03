#!/usr/bin/env bats

# bats file_tags=bin

bats_require_minimum_version 1.5.0

# git-attributes reports tracked files that only match a catch-all
# .gitattributes rule and suggests specific ones. The tests build a throwaway
# repository rather than running against this one, so the expected output is
# fixed instead of following whatever this repo currently tracks.
#
# "Missing" means git check-attr reports `text: auto` for a file — it matched
# `* text=auto` and nothing more specific.

setup()
{
  load 'test_helper/common'
  common_setup
  # See tests/claude-hooks-misc.bats: keeps fixture commits off the
  # 1Password-backed signing key, which costs 60s and fails when locked,
  # and keeps detached auto-maintenance from racing teardown's rm -rf.
  export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false \
    GIT_CONFIG_KEY_1=maintenance.auto GIT_CONFIG_VALUE_1=false

  GA="$BATS_TEST_DIRNAME/../local/bin/git-attributes"
  TMP="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMP"
  REPO="$TMP/repo"
  mkdir -p "$REPO"
  export GIT_CONFIG_GLOBAL=/dev/null
  export GIT_CONFIG_SYSTEM=/dev/null
  git -C "$REPO" init --quiet
  printf 'print("hi")\n' > "$REPO/main.py"
  printf '# Notes\n' > "$REPO/notes.md"
  printf '#!/usr/bin/env bash\necho hi\n' > "$REPO/deploy"
  cat > "$REPO/.gitattributes" << 'EOF'
* text=auto
*.py text eol=lf
EOF
  git -C "$REPO" add -A
  git -C "$REPO" commit --quiet -m "initial"
  cd "$REPO" || return 1
}

ga()
{
  run "$GA" "$@"
}

@test "git-attributes: --help prints usage and exits 0" {
  ga --help
  assert_success
  assert_output --partial -- "--write"
  assert_output --partial -- "--no-suggest"
}

@test "git-attributes: an unknown option is rejected" {
  ga --frobnicate
  assert_failure 1
  assert_output --partial "Unknown option: --frobnicate"
}

@test "git-attributes: --format-width requires a number" {
  ga --format-width wide
  assert_failure 1
  assert_output --partial "requires a numeric argument"
}

@test "git-attributes: refuses to run outside a repository" {
  cd "$TMP" || return 1
  ga
  assert_failure 1
  assert_output --partial "Not inside a git repository"
}

@test "git-attributes: refuses to run outside the repository root" {
  # The suggestions it writes are anchored at the root, so running from a
  # subdirectory would put them in the wrong place.
  mkdir -p "$REPO/src"
  cd "$REPO/src" || return 1
  ga
  assert_failure 1
  assert_output --partial "Not in git repository root"
  assert_output --partial "$REPO"
}

@test "git-attributes: runs in a root reached through a symlink" {
  # git reports the physical path while pwd reports the logical one, so
  # comparing them rejected the root itself whenever the path crossed a
  # symlink. That is every temporary directory on macOS, where /tmp and /var
  # are symlinks — but it is reachable anywhere.
  ln -s "$REPO" "$TMP/link"
  cd "$TMP/link" || return 1
  ga
  assert_success
  refute_output --partial "Not in git repository root"
}

@test "git-attributes: refuses to run without a .gitattributes" {
  rm "$REPO/.gitattributes"
  ga
  assert_failure 1
  assert_output --partial ".gitattributes file not found"
}

@test "git-attributes: reports files that only match the catch-all rule" {
  ga
  assert_output --partial "Missing .gitattributes rules detected"
}

@test "git-attributes: says nothing is missing when every file is covered" {
  printf '* text\n' > "$REPO/.gitattributes"
  git -C "$REPO" add .gitattributes
  ga
  assert_success
  assert_output --partial "All files have a corresponding rule"
}

@test "git-attributes: a file with its own rule is not reported" {
  # main.py matches "*.py text eol=lf", so it is covered.
  ga --no-suggest
  refute_output --partial "main.py"
}

@test "git-attributes: --no-suggest lists the files instead of rules" {
  ga --no-suggest
  assert_output --partial "rule missing for the following files"
  assert_output --partial "notes.md"
}

@test "git-attributes: suggests a rule for the extension it found" {
  ga
  assert_output --partial "*.md"
}

@test "git-attributes: suggests a rule for an extensionless shell script" {
  # deploy has no extension; only its shebang says what it is.
  ga
  assert_output --partial "deploy"
}

@test "git-attributes: exits 0 by default even with findings" {
  # Reporting is the default; failing the shell is opt-in, so this stays
  # usable interactively without `|| true`.
  ga
  assert_success
}

@test "git-attributes: --exit fails the shell when something is missing" {
  ga --exit
  assert_failure
}

@test "git-attributes: --exit still succeeds when nothing is missing" {
  printf '* text\n' > "$REPO/.gitattributes"
  git -C "$REPO" add .gitattributes
  ga --exit
  assert_success
}

@test "git-attributes: --write appends the suggestions to .gitattributes" {
  before=$(wc -l < "$REPO/.gitattributes")
  ga --write
  after=$(wc -l < "$REPO/.gitattributes")
  [ "$after" -gt "$before" ]
  grep -q '\*\.md' "$REPO/.gitattributes"
}

@test "git-attributes: --write writes rules, not log output" {
  # The suggestions are read through a command substitution, so anything the
  # logging helpers put on stdout is appended to the file verbatim — colour
  # escapes and progress lines included.
  ga --write
  run ! grep -q $'\033' "$REPO/.gitattributes"
  run ! grep -q 'Detecting shell scripts' "$REPO/.gitattributes"
  run ! grep -q 'Suggested .gitattributes rules' "$REPO/.gitattributes"
}

@test "git-attributes: --write does not need --verbose to do anything" {
  # check_gitattributes logs a debug line just before calling the writer. A
  # quiet msg_debug returns non-zero, and under `set -e` that ended the run
  # there, so the file was only ever written when --verbose was also passed.
  ga --write
  assert_success
  grep -q '\*\.md' "$REPO/.gitattributes"
}

@test "git-attributes: --write keeps the rules that were already there" {
  ga --write
  grep -q '^\* text=auto' "$REPO/.gitattributes"
  grep -q '\*\.py text eol=lf' "$REPO/.gitattributes"
}

@test "git-attributes: without --write the file is left alone" {
  before=$(cat "$REPO/.gitattributes")
  ga
  assert_equal "$(cat "$REPO/.gitattributes")" "$before"
}

@test "git-attributes: --verbose explains what it is doing" {
  ga --verbose
  [ "${#output}" -gt 0 ]
  assert_output --partial "Checking for pattern"
}

@test "git-attributes: --pattern changes what counts as missing" {
  # With a pattern no check-attr line can contain, nothing is ever reported.
  ga --pattern "no-such-attribute: value"
  assert_success
  assert_output --partial "All files have a corresponding rule"
}
