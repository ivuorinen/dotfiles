#!/usr/bin/env bats

# `dfm install mise` installs the mise binary through mise.run when none is on
# PATH. mise.run writes ~/.local/bin/mise unless MISE_INSTALL_PATH says
# otherwise, while ensure_mise puts $XDG_BIN_HOME on PATH, so with a custom
# XDG_BIN_HOME the binary used to land where no later step looked for it.
# curl is a stub serving an installer that writes a fake mise to
# MISE_INSTALL_PATH (or mise.run's default), DOTFILES is a scratch tree whose
# shared.sh is empty, and PATH keeps no directory that holds a real mise.

# bats file_tags=dfm

bats_require_minimum_version 1.5.0

setup()
{
  load 'test_helper/common'
  common_setup
  REPO="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  TMP="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMP/dotfiles/config" "$TMP/dotfiles/local/bin" "$TMP/bin" \
    "$TMP/home" "$TMP/xdgbin"
  : > "$TMP/dotfiles/config/shared.sh"
  ln -s "$REPO/local/bin/msgr" "$TMP/dotfiles/local/bin/msgr"
  sudoer_stub 0
  # dfm-install runs under `env bash`; keep the bash running this test first
  # on the trimmed PATH.
  ln -s "$BASH" "$TMP/bin/bash"

  # The installer goes to -o FILE, or to stdout without it. CURL_FAIL fails
  # the way `curl -f` does, writing nothing; CURL_CUT delivers the whole
  # script and then reports a broken transfer (exit 18), the case where a
  # piped-in installer had already run.
  cat > "$TMP/bin/curl" << 'STUB'
#!/usr/bin/env bash
[ -n "${CURL_FAIL:-}" ] && exit 22
out=/dev/stdout
while [ $# -gt 0 ]; do
  [ "$1" = "-o" ] && out="$2"
  shift
done
cat > "$out" << 'INSTALLER'
p="${MISE_INSTALL_PATH:-$HOME/.local/bin/mise}"
mkdir -p "${p%/*}"
printf '#!/bin/sh\nexit 0\n' > "$p"
chmod +x "$p"
INSTALLER
[ -n "${CURL_CUT:-}" ] && exit 18
exit 0
STUB
  chmod +x "$TMP/bin/curl"

  # The runner's own mise would make ensure_mise return before installing.
  NO_MISE_PATH=""
  local dir
  IFS=: read -ra dirs <<< "$PATH"
  for dir in "${dirs[@]}"; do
    [ -x "$dir/mise" ] && continue
    NO_MISE_PATH="${NO_MISE_PATH:+$NO_MISE_PATH:}$dir"
  done
}

# sudoer_stub STATUS — whether the user running the install has sudo rights.
sudoer_stub()
{
  printf '#!/bin/sh\nexit %s\n' "$1" > "$TMP/dotfiles/local/bin/is-sudoer"
  chmod +x "$TMP/dotfiles/local/bin/is-sudoer"
}

# Run `dfm install mise`; extra NAME=value arguments go to env.
install_mise()
{
  run env PATH="$TMP/bin:$NO_MISE_PATH" HOME="$TMP/home" DOTFILES="$TMP/dotfiles" \
    GITHUB_TOKEN=test "$@" "$REPO/local/bin/dfm-install" mise
}

@test "dfm install mise: a custom XDG_BIN_HOME receives the mise binary" {
  install_mise XDG_BIN_HOME="$TMP/xdgbin"
  assert_success
  assert_file_executable "$TMP/xdgbin/mise"
  assert_not_exists "$TMP/home/.local/bin/mise"
  assert_output --partial "mise tools installed!"
}

@test "dfm install mise: a failed installer download fails the step" {
  install_mise XDG_BIN_HOME="$TMP/xdgbin" CURL_FAIL=1
  assert_failure
  assert_output --partial "Failed to install mise"
  refute_output --partial "mise tools installed!"
}

@test "dfm install mise: a transfer cut after the script arrives runs nothing" {
  install_mise XDG_BIN_HOME="$TMP/xdgbin" CURL_CUT=1
  assert_failure
  assert_output --partial "Failed to install mise"
  assert_not_exists "$TMP/xdgbin/mise"
}

@test "dfm install mise: without XDG_BIN_HOME mise goes to ~/.local/bin" {
  run env -u XDG_BIN_HOME PATH="$TMP/bin:$NO_MISE_PATH" HOME="$TMP/home" \
    DOTFILES="$TMP/dotfiles" GITHUB_TOKEN=test "$REPO/local/bin/dfm-install" mise
  assert_success
  assert_file_executable "$TMP/home/.local/bin/mise"
}

# A host-unsupported tool makes `mise install` fail while the rest installed:
# the step still succeeds, but says so instead of claiming success.
@test "dfm install mise: a failed tool install ends with a warning, not success" {
  printf '#!/bin/sh\necho "mise $*" >> "%s"\n[ "$1" = install ] && exit 1\nexit 0\n' \
    "$TMP/calls" > "$TMP/bin/mise"
  chmod +x "$TMP/bin/mise"
  install_mise
  assert_success
  assert_output --partial "installed with warnings"
  refute_output --partial "mise tools installed!"
  grep -qx 'mise reshim' "$TMP/calls"
}

# Host overlays run only this command after linking their host.toml, so it
# covers both parts of the mise config. A tool can need a system package, so
# the packages come first. The rest of the bootstrap stays out: its macOS hook
# restarts apps and calls sudo on every run.
@test "dfm install mise: applies only the packages part of the bootstrap, before the tools" {
  printf '#!/bin/sh\necho "mise $*" >> "%s"\nexit 0\n' "$TMP/calls" > "$TMP/bin/mise"
  chmod +x "$TMP/bin/mise"
  mkdir -p "$TMP/dotfiles/config/mise"
  : > "$TMP/dotfiles/config/mise/mise.lock"
  install_mise
  assert_success
  assert_equal "$(tr '\n' '|' < "$TMP/calls")" \
    'mise bootstrap --only packages --yes|mise install --yes|mise reshim|'
}

@test "dfm install mise: failed packages fail the step but the tools still install" {
  printf '#!/bin/sh\necho "mise $*" >> "%s"\n[ "$1" = bootstrap ] && exit 1\nexit 0\n' \
    "$TMP/calls" > "$TMP/bin/mise"
  chmod +x "$TMP/bin/mise"
  install_mise
  assert_failure 1
  assert_output --partial "Some packages failed to install"
  grep -qx 'mise install --yes' "$TMP/calls"
  grep -qx 'mise reshim' "$TMP/calls"
}

@test "dfm install mise: a user without sudo rights still gets the tools" {
  printf '#!/bin/sh\necho "mise $*" >> "%s"\nexit 0\n' "$TMP/calls" > "$TMP/bin/mise"
  chmod +x "$TMP/bin/mise"
  sudoer_stub 1
  install_mise
  assert_success
  assert_output --partial "has no sudo rights"
  grep -qx 'mise install --yes' "$TMP/calls"
  run ! grep -q 'bootstrap' "$TMP/calls"
}

# mise creates the global lockfile only through `mise lock --global`. Without
# it an exact-pinned pypi:/pipx: tool installs into a <version>~uv~<hash> dir
# that mise never finds, so it stays "missing" after every install. The lock
# can record a newer graph than the install resolved, which names another
# dir, so the tools are installed again after it.
@test "dfm install mise: creates the global lockfile between two installs" {
  printf '#!/bin/sh\necho "mise $*" >> "%s"\nexit 0\n' "$TMP/calls" > "$TMP/bin/mise"
  chmod +x "$TMP/bin/mise"
  install_mise
  assert_success
  assert_output --partial "mise tools installed!"
  assert_equal "$(grep -E '^mise (install|lock) ' "$TMP/calls" | tr '\n' '|')" \
    'mise install --yes|mise lock --global|mise install --yes|'
}

# Once the lockfile exists `mise install` keeps it current, and a full
# `mise lock --global` resolves every tool on every platform, which is slow.
@test "dfm install mise: an existing global lockfile is not locked again" {
  printf '#!/bin/sh\necho "mise $*" >> "%s"\nexit 0\n' "$TMP/calls" > "$TMP/bin/mise"
  chmod +x "$TMP/bin/mise"
  mkdir -p "$TMP/dotfiles/config/mise"
  : > "$TMP/dotfiles/config/mise/mise.lock"
  install_mise
  assert_success
  grep -qx 'mise install --yes' "$TMP/calls"
  run ! grep -q 'mise lock' "$TMP/calls"
}

@test "dfm install mise: a failed global lock ends with a warning, not success" {
  printf '#!/bin/sh\necho "mise $*" >> "%s"\n[ "$1" = lock ] && exit 1\nexit 0\n' \
    "$TMP/calls" > "$TMP/bin/mise"
  chmod +x "$TMP/bin/mise"
  install_mise
  assert_success
  assert_output --partial "installed with warnings"
  refute_output --partial "mise tools installed!"
}
