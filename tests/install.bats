#!/usr/bin/env bats
# Coverage for ./install's host-overlay dispatch (audit-ba782899): the
# hosts/<host>/install.conf.yaml step must run on `--links` too, minus its
# shell provisioning directives. The real install is copied into a
# throwaway BASEDIR whose dotbot binary only records its arguments, and
# git/hostname are stubbed on PATH so nothing touches the real repo.

# bats file_tags=scripts

bats_require_minimum_version 1.5.0

setup()
{
  load 'test_helper/common'
  common_setup
  BASE="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$BASE/tools/dotbot/bin" "$BASE/hosts/testhost" "$BATS_TEST_TMPDIR/bin"
  cp "${BATS_TEST_DIRNAME}/../install" "$BASE/install"
  printf -- '---\n' > "$BASE/hosts/testhost/install.conf.yaml"

  LOG="$BATS_TEST_TMPDIR/dotbot.log"
  export LOG
  printf '#!/usr/bin/env bash\necho "$*" >> "$LOG"\n' > "$BASE/tools/dotbot/bin/dotbot"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$BATS_TEST_TMPDIR/bin/git"
  printf '#!/usr/bin/env bash\necho testhost\n' > "$BATS_TEST_TMPDIR/bin/hostname"
  chmod +x "$BASE/tools/dotbot/bin/dotbot" "$BATS_TEST_TMPDIR/bin/git" "$BATS_TEST_TMPDIR/bin/hostname"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

@test "install --links: applies the host overlay without shell steps" {
  run -0 bash "$BASE/install" --links
  run -0 cat "$LOG"
  assert_line --index 0 --partial -- "-c tools/dotbot-defaults.yaml dotbot-links.yaml"
  assert_line --index 1 --partial -- "-c tools/dotbot-defaults.yaml $BASE/hosts/testhost/install.conf.yaml --except shell"
  refute_line --index 1 --partial "snap"
  [ "${#lines[@]}" -eq 2 ]
}

@test "install: full run applies the host overlay with every directive" {
  run -0 bash "$BASE/install"
  run -0 cat "$LOG"
  assert_line --index 0 --partial -- "-c tools/dotbot-defaults.yaml dotbot-links.yaml install.conf.yaml"
  assert_line --index 1 --partial -- "-c tools/dotbot-defaults.yaml $BASE/hosts/testhost/install.conf.yaml"
  refute_line --index 1 --partial -- "--except"
}

@test "install: never loads a plugin directory" {
  # dotbot runs several -c files in order; the include plugin that used to
  # chain them broke on dotbot 1.24 and is gone.
  run -0 bash "$BASE/install"
  run -0 bash "$BASE/install" --links
  run -0 cat "$LOG"
  refute_output --partial -- "--plugin"
}

@test "install --links: a host without an overlay runs only the link config" {
  rm "$BASE/hosts/testhost/install.conf.yaml"
  run -0 bash "$BASE/install" --links
  run -0 cat "$LOG"
  [ "${#lines[@]}" -eq 1 ]
}

@test "install: warns about the plaintext file the old git store helper left" {
  mkdir -p "$HOME/.cache/git"
  : > "$HOME/.cache/git/git-credentials"
  run -0 --separate-stderr bash "$BASE/install" --links
  assert_stderr --partial "$HOME/.cache/git/git-credentials holds plaintext tokens"
  assert_stderr --partial "rm '$HOME/.cache/git/git-credentials'"
  # A warning only: the file is the user's to revoke and delete.
  assert_exists "$HOME/.cache/git/git-credentials"
}

@test "install: no credentials warning when the old store file is absent" {
  run -0 --separate-stderr bash "$BASE/install" --links
  refute_stderr --partial "git-credentials"
}

# A failed task in the main run (a `dfm install all` step that exits non-zero)
# used to stop ./install under `set -e`, skipping the host overlay and the
# after.d hooks that run on every install. Both must still run, and install
# must still report the failure.
@test "install: a failing main run still applies the host overlay and after.d hooks" {
  cat > "$BASE/tools/dotbot/bin/dotbot" << 'EOF'
#!/usr/bin/env bash
echo "$*" >> "$LOG"
case " $* " in
  *" install.conf.yaml "*) exit 1 ;;
esac
EOF
  mkdir -p "$BASE/hosts/testhost/after.d"
  printf '#!/usr/bin/env bash\ntouch "%s"\n' "$BATS_TEST_TMPDIR/after-ran" \
    > "$BASE/hosts/testhost/after.d/10-marker"
  chmod +x "$BASE/hosts/testhost/after.d/10-marker"

  run bash "$BASE/install"
  assert_failure 1
  assert_exists "$BATS_TEST_TMPDIR/after-ran"
  run -0 cat "$LOG"
  assert_line --index 1 --partial "$BASE/hosts/testhost/install.conf.yaml"
}

@test "install: a failing host overlay is reported after the after.d hooks" {
  cat > "$BASE/tools/dotbot/bin/dotbot" << 'EOF'
#!/usr/bin/env bash
echo "$*" >> "$LOG"
case "$*" in
  */hosts/testhost/install.conf.yaml*) exit 3 ;;
esac
EOF
  mkdir -p "$BASE/hosts/testhost/after.d"
  printf '#!/usr/bin/env bash\ntouch "%s"\n' "$BATS_TEST_TMPDIR/after-ran" \
    > "$BASE/hosts/testhost/after.d/10-marker"
  chmod +x "$BASE/hosts/testhost/after.d/10-marker"

  run bash "$BASE/install"
  assert_failure 3
  assert_exists "$BATS_TEST_TMPDIR/after-ran"
}
