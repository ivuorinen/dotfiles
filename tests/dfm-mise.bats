#!/usr/bin/env bats
# Tests for local/bin/dfm-mise.
#
# The commands install and uninstall software, so mise and brew are always
# stubs that record their arguments; the one test that runs the real mise stays
# offline and works on scratch files. The fake DOTFILES has an empty
# config/shared.sh: the full bootstrap sources it instead of the real
# config/exports, so PATH stays as the test sets it and the stub is the mise
# dfm runs. is-sudoer is a stub in the fake tree too.

# bats file_tags=dfm

setup()
{
  load 'test_helper/common'
  common_setup
  REPO="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  DFM="$REPO/local/bin/dfm"
  # The physical path, as dotbot prints it: macOS reaches TMPDIR through a link.
  FAKE="$(cd -P "$BATS_TEST_TMPDIR" && pwd)/dotfiles"
  STUBS="$BATS_TEST_TMPDIR/stubs"
  CALLS="$BATS_TEST_TMPDIR/calls"
  mkdir -p "$FAKE/config/mise/conf.d/brew" "$FAKE/config/mise/conf.d/system-packages" \
    "$FAKE/local/bin" "$STUBS"
  : > "$FAKE/config/shared.sh"
  : > "$CALLS"

  # The shared config, linked into HOME the way ./install does.
  printf '[tools]\nnode = "24"\n"npm:@scope/shared" = "1.0.0"\n' > "$FAKE/config/mise/config.toml"
  printf '[bootstrap.packages]\n"brew:tree" = "latest"\n' > "$FAKE/config/mise/conf.d/brew/mise.macos.toml"
  printf '[bootstrap.packages]\n"apt:curl" = "latest"\n' \
    > "$FAKE/config/mise/conf.d/system-packages/mise.linux.toml"
  ln -s "$FAKE/config/mise" "$HOME/.config/mise"

  OVERLAY="$FAKE/hosts/testhost/install.conf.yaml"
  HOST_TOML="$FAKE/hosts/testhost/config/mise/conf.d/host.toml"
  LINK="$HOME/.config/mise/conf.d/host.toml"
  SHARED="$HOME/.config/mise/config.toml"

  hostname_stub testhost
  sudoer_stub 0
  mise_stub
  brew_stub
}

# A formula prune uninstalls everything no config declares, phpenv's PHP
# included. Nothing here may ever run one for real.
teardown()
{
  run grep -vE -- '--dry-run|--manager brew-cask$' <(grep 'packages prune' "$CALLS")
  assert_failure 1
}

# mise on PATH that records its arguments and the folder it ran in. It answers
# `config get` from the file it is given and prints $BATS_TEST_TMPDIR/<command>
# for the listings. A config file with BROKEN in it cannot be parsed. A call
# containing the text in $BATS_TEST_TMPDIR/fail-on exits 1.
mise_stub()
{
  export STUB_DIR="$BATS_TEST_TMPDIR"
  cat > "$STUBS/mise" << 'EOF'
#!/bin/sh
echo "mise $*" >> "$STUB_DIR/calls"
pwd >> "$STUB_DIR/folders"
if [ -s "$STUB_DIR/fail-on" ]; then
  case "$*" in *"$(cat "$STUB_DIR/fail-on")"*) exit 1 ;; esac
fi
case "$*" in
  "config get -f "*" bootstrap.packages")
    grep -E '^"(brew|brew-cask|apt|dnf):' "$4" && exit 0
    echo "mise ERROR Key not found: $5 in $4" >&2
    exit 1
    ;;
  "config get -f "*)
    if grep -q BROKEN "$4"; then
      echo "mise ERROR TOML parse error at line 1" >&2
      exit 1
    fi
    name=${5#*\"}
    name=${name%\"}
    if ! value=$(grep -E "^\"?$name\"? = " "$4"); then
      echo "mise ERROR Key not found: $5 in $4" >&2
      exit 1
    fi
    # As mise prints it: a string without quotes, a table as key = "value".
    case "$value" in
      *" = {"*) echo "$value" | sed 's/.* = { \(.*\) }/\1/' ;;
      *) echo "$value" | sed 's/.* = "\(.*\)"/\1/' ;;
    esac
    ;;
  "ls "* | "outdated "*) cat "$STUB_DIR/$1" 2> /dev/null || : ;;
  *" prune "*"--dry-run"*) cat "$STUB_DIR/prune" 2> /dev/null || : ;;
esac
EOF
  chmod +x "$STUBS/mise"
}

# brew on PATH that records its arguments and whether autoremove is off.
brew_stub()
{
  cat > "$STUBS/brew" << 'EOF'
#!/bin/sh
echo "brew $* (${HOMEBREW_NO_AUTOREMOVE:+HOMEBREW_NO_AUTOREMOVE=$HOMEBREW_NO_AUTOREMOVE})" >> "$STUB_DIR/calls"
EOF
  chmod +x "$STUBS/brew"
}

# prune_says LINE — what `mise bootstrap packages prune --dry-run` prints.
prune_says()
{
  echo "$1" > "$BATS_TEST_TMPDIR/prune"
}

# What mise lists for ready_host and the shared config, as it prints to a pipe.
mise_lists_tools()
{
  cat > "$BATS_TEST_TMPDIR/ls" << 'EOF'
jq                 1.7.1            ~/.config/mise/conf.d/host.toml  1.7.1
node               24.1.0           ~/.config/mise/config.toml       24
npm:@scope/pkg     1.0.0 (missing)  ~/.config/mise/conf.d/host.toml  1.0.0
npm:@scope/shared  1.0.0            ~/.config/mise/config.toml       1.0.0
EOF
  cat > "$BATS_TEST_TMPDIR/outdated" << 'EOF'
jq    1.7.1  1.7.1      1.8.2   1.8.2   ~/.config/mise/conf.d/host.toml
node  24     [MISSING]  26.0.0  26.0.0  ~/.config/mise/config.toml
EOF
}

# mise_fails TEXT — every mise call containing TEXT exits 1.
mise_fails()
{
  printf '%s' "$1" > "$BATS_TEST_TMPDIR/fail-on"
}

hostname_stub()
{
  printf '#!/bin/sh\necho "%s"\n' "$1" > "$STUBS/hostname"
  chmod +x "$STUBS/hostname"
}

# sudoer_stub STATUS — is-sudoer in the fake tree, exiting STATUS.
sudoer_stub()
{
  printf '#!/bin/sh\nexit %s\n' "$1" > "$FAKE/local/bin/is-sudoer"
  chmod +x "$FAKE/local/bin/is-sudoer"
}

run_mise()
{
  run env PATH="$STUBS:$PATH" DOTFILES="$FAKE" "$DFM" mise "$@"
}

# The calls that change something, one per line.
changes()
{
  grep -vE '^mise (config get|ls|outdated) ' "$CALLS"
}

# A host that is completely set up, with jq and brew:wget in its host.toml.
ready_host()
{
  mkdir -p "${HOST_TOML%/*}"
  printf '# This host.\n\n[tools]\njq = "1.7.1"\n"npm:@scope/pkg" = "1.0.0"\n\n[bootstrap.packages]\n"brew:wget" = "latest"\n' \
    > "$HOST_TOML"
  printf -- '---\n- shell:\n    - bash local/bin/dfm install mise\n' > "$OVERLAY"
  ln -s "$HOST_TOML" "$LINK"
}

@test "dfm mise: the menu lists every command and no prune" {
  local name
  run_mise
  assert_success
  assert_output --partial "dfm mise <command>"
  for name in add remove update outdated status apply; do
    assert_line --regexp "^  $name "
  done
  refute_output --partial "prune"
}

@test "dfm-mise: prints its menu when it is run by a relative path" {
  run env PATH="$STUBS:$PATH" DOTFILES="$FAKE" bash local/bin/dfm-mise bogus
  assert_failure 2
  assert_output --partial "dfm mise <command>"
  run env PATH="$STUBS:$PATH" DOTFILES="$FAKE" bash local/bin/dfm-mise add
  assert_failure 2
  assert_output --partial "dfm mise <command>"
}

@test "dfm mise: without mise it says how to get it" {
  # A PATH with only what the dispatcher needs to start, and no mise.
  local bin="$BATS_TEST_TMPDIR/bin" tool name
  mkdir -p "$bin"
  for tool in bash dirname readlink; do
    ln -s "$(command -v "$tool")" "$bin/$tool"
  done
  for name in "status" "add jq" "outdated"; do
    # shellcheck disable=SC2086 # the command and its argument
    run env PATH="$bin" DOTFILES="$FAKE" "$DFM" mise $name
    assert_failure 1
    assert_output --partial "mise not found"
    assert_output --partial "dfm install mise"
  done
}

# --- status, apply, check ------------------------------------------------

@test "dfm mise status: reports a difference with exit 1" {
  run_mise status
  assert_success
  grep -qx 'mise bootstrap packages status --missing' "$CALLS"
  mise_fails 'status --missing'
  run_mise status
  assert_failure 1
}

@test "dfm check packages: asks dfm mise status and points to dfm mise apply" {
  mise_fails 'status --missing'
  run env PATH="$STUBS:$PATH" DOTFILES="$FAKE" "$DFM" check packages
  assert_failure 1
  assert_output --partial "dfm mise status"
  assert_output --partial "dfm mise apply"
}

@test "dfm mise apply: runs dfm install mise" {
  run_mise apply
  assert_success
  grep -qx 'mise bootstrap --only packages --yes' "$CALLS"
  grep -qx 'mise install --yes' "$CALLS"
}

# --- arguments -----------------------------------------------------------

@test "dfm mise: wrong arguments exit 2 before anything is created" {
  local args
  for args in "add" "add --bogus jq" "add --global" "remove" "status jq" "status --global" \
    "apply --global" "outdated jq" "outdated --dry-run" "status -n"; do
    # shellcheck disable=SC2086 # the command and its arguments
    run_mise $args
    [ "$status" -eq 2 ] || {
      echo "dfm mise $args exited $status, not 2"
      return 1
    }
  done
  run_mise add 'a"b'
  assert_failure 2
  run_mise add 'a b'
  assert_failure 2
  run_mise add ''
  assert_failure 2
  assert_not_exists "$FAKE/hosts"
  assert_file_empty "$CALLS"
}

# --- setting up this host ------------------------------------------------

@test "dfm mise add: a new host gets its overlay, host.toml and link" {
  run_mise add jq
  assert_success
  run cat "$OVERLAY"
  assert_output - << 'EOF'
---
# ./install runs tools/dotbot-defaults.yaml ahead of this file.
- shell:
    - echo "Configuring testhost"
- link:
    ~/.config/:
      glob: true
      force: true
      path: hosts/testhost/config/**
- shell:
    # A full install's mise step runs before this overlay, so it never saw the
    # host.toml linked above. ./install --links skips shell steps.
    - bash local/bin/dfm install mise
EOF
  assert_equal "$(head -c 1 "$HOST_TOML")" "#"
  grep -qx '\[tools\]' "$HOST_TOML"
  assert_equal "$(readlink "$LINK")" "$HOST_TOML"
}

@test "dfm mise add: names each file it wrote and says to commit it" {
  run_mise add jq
  assert_line --partial "hosts/testhost/install.conf.yaml: commit it"
  assert_line --partial "hosts/testhost/config/mise/conf.d/host.toml: commit it"
}

@test "dfm mise add: an empty overlay and an empty host.toml count as missing" {
  ready_host
  : > "$OVERLAY"
  : > "$HOST_TOML"
  run_mise add jq
  assert_success
  grep -q 'path: hosts/testhost/config/' "$OVERLAY"
  grep -qx '\[tools\]' "$HOST_TOML"
}

@test "dfm mise add: an overlay without the install step gets it at the end" {
  local before step
  step='    - bash local/bin/dfm install mise'
  ready_host
  # As another host has it, with the command only in a comment or in a message,
  # and without a final newline.
  for before in $'---\n- shell:\n    - echo hi\n' \
    $'---\n- shell:\n    # not yet: dfm install mise\n    - echo hi\n' \
    $'---\n- shell:\n    - echo "Next: dfm install mise"\n' \
    $'---\n- shell:\n    - "echo dfm install mise"\n' \
    $'---\n- shell:\n    - echo hi'; do
    printf '%s' "$before" > "$OVERLAY"
    run_mise add jq
    assert_success
    assert_equal "$(head -n "$(printf '%s\n' "${before%$'\n'}" | wc -l)" "$OVERLAY")" "${before%$'\n'}"
    assert_equal "$(tail -n 1 "$OVERLAY")" "$step"
    assert_equal "$(grep -cxF -- "$step" "$OVERLAY")" 1
  done
}

# A step after the marker is a syntax error, which breaks the next ./install.
@test "dfm mise add: an overlay with a YAML end marker is refused, not broken" {
  local flag
  for flag in --dry-run ''; do
    rm -rf "$FAKE/hosts" "$LINK"
    ready_host
    printf -- '---\n- shell:\n    - echo hi\n...\n' > "$OVERLAY"
    cp "$OVERLAY" "$BATS_TEST_TMPDIR/overlay"
    : > "$CALLS"
    run_mise add jq ${flag:+"$flag"}
    assert_failure 1
    assert_output --partial "delete the '...' line in hosts/testhost/install.conf.yaml"
    cmp "$OVERLAY" "$BATS_TEST_TMPDIR/overlay"
    assert_equal "$(changes)" ""
  done
}

@test "dfm mise add: an overlay that spells the install step another way keeps its own" {
  local step
  ready_host
  for step in 'dfm install mise' 'local/bin/dfm install mise' \
    '"bash local/bin/dfm install mise"'; do
    printf -- '---\n- shell:\n    - %s\n' "$step" > "$OVERLAY"
    cp "$OVERLAY" "$BATS_TEST_TMPDIR/overlay"
    run_mise add jq
    assert_success
    cmp "$OVERLAY" "$BATS_TEST_TMPDIR/overlay"
  done
}

@test "dfm mise add: a complete host is left as it is" {
  ready_host
  cp "$OVERLAY" "$BATS_TEST_TMPDIR/overlay"
  cp "$HOST_TOML" "$BATS_TEST_TMPDIR/host.toml"
  run_mise add yq
  assert_success
  refute_output --partial "commit it"
  cmp "$OVERLAY" "$BATS_TEST_TMPDIR/overlay"
  cmp "$HOST_TOML" "$BATS_TEST_TMPDIR/host.toml"
}

@test "dfm mise add: a link to another host is pointed at this one" {
  ready_host
  ln -sfn "$FAKE/hosts/other/config/mise/conf.d/host.toml" "$LINK"
  run_mise add yq
  assert_success
  assert_equal "$(readlink "$LINK")" "$HOST_TOML"
}

@test "dfm mise add: a file in the link's place is an error, never overwritten" {
  echo 'mine' > "$LINK"
  run_mise add yq
  assert_failure 1
  assert_output --partial "$LINK"
  assert_equal "$(cat "$LINK")" "mine"
  assert_not_exists "$FAKE/hosts"
  assert_equal "$(changes)" ""
}

@test "dfm mise: stops when ~/.config/mise is not this repo's" {
  local args
  rm "$HOME/.config/mise"
  mkdir "$HOME/.config/mise"
  for args in "add jq" "add --global jq" "remove jq" "update" "outdated"; do
    # shellcheck disable=SC2086 # the command and its arguments
    run_mise $args
    assert_failure 1
    assert_output --partial "./install --links"
  done
  assert_not_exists "$FAKE/hosts"
  assert_equal "$(changes)" ""
}

@test "dfm mise: a host name that is not a folder name is an error" {
  local name
  for name in "" "a/b"; do
    hostname_stub "$name"
    run_mise add jq
    assert_failure 1
    assert_output --partial "hostname -s"
  done
  assert_not_exists "$FAKE/hosts"
}

@test "dfm mise: runs mise from HOME, so a project's config stays out of it" {
  mkdir -p "$BATS_TEST_TMPDIR/project"
  cd "$BATS_TEST_TMPDIR/project"
  echo '[tools]' > mise.toml
  ready_host
  run_mise add yq
  run_mise status
  run_mise apply
  assert_equal "$(sort -u "$BATS_TEST_TMPDIR/folders")" "$(cd "$HOME" && pwd)"
}

@test "dfm mise add: the link is the one dotbot makes from the same overlay" {
  local dotbot="$REPO/tools/dotbot/bin/dotbot" ours
  [ -x "$dotbot" ] || skip "no dotbot checkout"
  run_mise add jq
  ours=$(readlink "$LINK")
  rm "$LINK"
  mkdir -p "$FAKE/tools"
  cp "$REPO/tools/dotbot-defaults.yaml" "$FAKE/tools/"
  run "$dotbot" -d "$FAKE" -c "$FAKE/tools/dotbot-defaults.yaml" "$OVERLAY" --except shell
  assert_success
  assert_equal "$(readlink "$LINK")" "$ours"
}

# --- add -----------------------------------------------------------------

@test "dfm mise add: writes each kind to this host's host.toml" {
  ready_host
  run_mise add yq brew:jq brew-cask:iterm2
  assert_success
  assert_equal "$(changes)" "mise use --yes --pin --path $LINK yq
mise bootstrap packages use --dry-run --path $LINK brew:jq
mise bootstrap packages use --yes --path $LINK brew:jq
mise bootstrap packages use --dry-run --path $LINK brew-cask:iterm2
mise bootstrap packages use --yes --path $LINK brew-cask:iterm2"
}

@test "dfm mise add --global: writes each kind to its shared file and sets up no host" {
  local brew="$HOME/.config/mise/conf.d/brew/mise.macos.toml"
  local linux="$HOME/.config/mise/conf.d/system-packages/mise.linux.toml"
  run_mise add yq brew:jq brew-cask:iterm2 apt:htop dnf:htop -g
  assert_success
  assert_equal "$(changes | grep -v -- --dry-run)" "mise use --yes --pin --path $SHARED yq
mise bootstrap packages use --yes --path $brew brew:jq
mise bootstrap packages use --yes --path $brew brew-cask:iterm2
mise bootstrap packages use --yes --path $linux apt:htop
mise bootstrap packages use --yes --path $linux dnf:htop"
  assert_not_exists "$FAKE/hosts"
  assert_not_exists "$LINK"
}

@test "dfm mise add: refuses what the shared config already has" {
  local name
  ready_host
  for name in node node@22 node@prefix:22 npm:@scope/shared npm:@scope/shared@2.0 brew:tree \
    apt:curl apt:curl@1:8.5.0-2; do
    run_mise add "$name"
    assert_failure 1
    assert_output --partial "config/mise/"
    assert_output --partial "--global"
  done
  assert_equal "$(changes)" ""
}

@test "dfm mise add: looks a tool up without its version, and a formula with its @" {
  ready_host
  run_mise add npm:@scope/pkg@1.0 brew:postgresql@17
  assert_success
  grep -qF 'tools."npm:@scope/pkg"' "$CALLS"
  grep -qF 'bootstrap.packages."brew:postgresql@17"' "$CALLS"
  grep -qx "mise use --yes --pin --path $LINK npm:@scope/pkg@1.0" "$CALLS"
}

@test "dfm mise add: a package mise cannot find is not written, and the rest still are" {
  ready_host
  mise_fails '--dry-run --path'
  run_mise add brew:nosuch yq
  assert_failure 1
  assert_equal "$(changes)" "mise bootstrap packages use --dry-run --path $LINK brew:nosuch
mise use --yes --pin --path $LINK yq"
}

@test "dfm mise add: without sudo rights a package is written but not installed" {
  ready_host
  sudoer_stub 1
  run_mise add apt:htop
  assert_success
  assert_output --partial "no sudo rights"
  grep -qx "mise bootstrap packages use --yes --no-install --path $LINK apt:htop" "$CALLS"
}

# --- remove --------------------------------------------------------------

@test "dfm mise remove: an undeclared name fails and changes nothing" {
  local name
  ready_host
  # node and brew:tree are declared, but in the shared config.
  for name in ripgrep node brew:tree; do
    run_mise remove "$name"
    assert_failure 1
    assert_output --partial "$name is not in hosts/testhost/config/mise/conf.d/host.toml"
  done
  assert_equal "$(changes)" ""
}

@test "dfm mise: a config file mise cannot read is not the same as a missing entry" {
  ready_host
  echo 'BROKEN' >> "$HOST_TOML"
  run_mise remove jq
  assert_failure 1
  assert_output --partial "TOML parse error"
  refute_output --partial "jq is not in"

  # Nor is it proof that the shared config lacks the tool.
  echo 'BROKEN' >> "$FAKE/config/mise/config.toml"
  run_mise add yq
  assert_failure 1
  assert_output --partial "TOML parse error"
  assert_equal "$(changes)" ""
}

@test "dfm mise remove: takes a tool out of host.toml through mise" {
  ready_host
  run_mise remove jq
  assert_success
  assert_equal "$(changes)" "mise unuse --yes --no-prune --path $LINK jq
mise prune --yes --tools jq"
}

@test "dfm mise remove: a tool whose entry could not be removed is not uninstalled" {
  ready_host
  mise_fails 'unuse'
  run_mise remove jq
  assert_failure 1
  assert_equal "$(changes)" "mise unuse --yes --no-prune --path $LINK jq"
}

@test "dfm mise remove: uninstalls a formula nothing needs any more" {
  ready_host
  prune_says 'mise remove brew:wget@1.25.0'
  run_mise remove brew:wget
  assert_success
  assert_output --partial "Removed brew:wget from hosts/testhost/config/mise/conf.d/host.toml"
  assert_equal "$(changes)" "mise config unset -f $LINK bootstrap.packages.\"brew:wget\"
mise bootstrap packages prune --dry-run
brew uninstall --formula wget (HOMEBREW_NO_AUTOREMOVE=1)"
}

# Names that only look like wget: a longer one, and a versioned formula, whose
# own @ comes before the one that starts the version.
@test "dfm mise remove: leaves a formula that something else still needs" {
  local line
  for line in 'remove brew:wget2@2.2.0' 'remove brew:wget@1.20@1.20.3_4'; do
    rm -rf "$FAKE/hosts" "$LINK"
    ready_host
    : > "$CALLS"
    prune_says "$line"
    run_mise remove brew:wget
    assert_success
    assert_output --partial "wget stays"
    grep -q '^mise config unset' "$CALLS"
    run grep '^brew' "$CALLS"
    assert_failure
  done
}

@test "dfm mise remove: uninstalls a versioned formula by its full name" {
  ready_host
  echo '"brew:php@8.1" = "latest"' >> "$HOST_TOML"
  prune_says 'remove brew:php@8.1@8.1.34_4'
  run_mise remove brew:php@8.1
  assert_success
  grep -q '^brew uninstall --formula php@8.1 ' "$CALLS"
}

@test "dfm mise remove: says so when a formula could not be checked or uninstalled" {
  ready_host
  prune_says 'mise remove brew:wget@1.25.0'
  mise_fails 'prune --dry-run'
  run_mise remove brew:wget
  assert_failure 1
  assert_output --partial "could not check"

  # Without the brew CLI. /usr/bin and /bin never hold one.
  mise_fails ''
  rm "$STUBS/brew"
  run env PATH="$STUBS:/usr/bin:/bin" DOTFILES="$FAKE" "$DFM" mise remove brew:wget
  assert_failure 1
  assert_output --partial "needs the brew CLI"
}

@test "dfm mise remove: brew uninstalls a cask Homebrew owns" {
  ready_host
  echo '"brew-cask:iterm2" = "latest"' >> "$HOST_TOML"
  prune_says 'mise WARN  brew-cask:iterm2: skipped: Homebrew owns this cask'
  run_mise remove brew-cask:iterm2
  assert_success
  assert_equal "$(changes | tail -n 1)" "brew uninstall --cask iterm2 ()"
}

@test "dfm mise remove: prints mise's reason when it cannot uninstall a cask" {
  ready_host
  echo '"brew-cask:some/tap/lock" = "latest"' >> "$HOST_TOML"
  prune_says 'mise WARN  brew-cask:lock: skipped: cannot uninstall pkg artifacts'
  run_mise remove brew-cask:some/tap/lock
  assert_failure 1
  assert_output --partial "cannot uninstall pkg artifacts"
  grep -qF "mise config unset -f $LINK bootstrap.packages.\"brew-cask:some/tap/lock\"" "$CALLS"
  run grep '^brew' "$CALLS"
  assert_failure
}

@test "dfm mise remove: mise uninstalls its own cask" {
  ready_host
  echo '"brew-cask:iterm2" = "latest"' >> "$HOST_TOML"
  prune_says 'mise remove brew-cask:iterm2@3.6'
  run_mise remove brew-cask:iterm2
  assert_success
  assert_equal "$(changes | tail -n 1)" "mise bootstrap packages prune --manager brew-cask"
}

# mise does not ask before a prune when stderr is no terminal, as here, or when
# its yes setting is on.
@test "dfm mise remove: a cask mise would only take along with another stays" {
  ready_host
  echo '"brew-cask:iterm2" = "latest"' >> "$HOST_TOML"
  prune_says $'mise remove brew-cask:iterm2@3.6\nmise remove brew-cask:lock@1.0'
  run_mise remove brew-cask:iterm2
  assert_failure 1
  assert_output --partial "iterm2 is still installed"
  assert_line --partial "remove brew-cask:lock@1.0"
  assert_line --partial "mise bootstrap packages prune --manager brew-cask"
  assert_equal "$(changes | tail -n 1)" "mise bootstrap packages prune --manager brew-cask --dry-run"
}

# prune lists neither a cask that is not installed nor one another config still
# declares, so the message cannot claim the first.
@test "dfm mise remove: says that another config may keep the cask" {
  ready_host
  echo '"brew-cask:iterm2" = "latest"' >> "$HOST_TOML"
  prune_says ''
  run_mise remove brew-cask:iterm2
  assert_success
  assert_output --partial "iterm2 stays: it is not installed, or another config still declares it"
}

@test "dfm mise remove: a cask that is not installed prunes no other cask" {
  local line
  for line in 'remove brew-cask:iterm2-beta@3.7' 'remove brew-cask:iterm2@beta@3.7'; do
    rm -rf "$FAKE/hosts" "$LINK"
    ready_host
    echo '"brew-cask:iterm2" = "latest"' >> "$HOST_TOML"
    prune_says "$line"
    run_mise remove brew-cask:iterm2
    assert_success
    assert_output --partial "not installed"
    assert_equal "$(changes | tail -n 1)" "mise bootstrap packages prune --manager brew-cask --dry-run"
  done
}

@test "dfm mise remove: prints the command for apt and dnf packages" {
  ready_host
  printf '"apt:htop" = "latest"\n"dnf:htop" = "latest"\n' >> "$HOST_TOML"
  run_mise remove apt:htop dnf:htop
  assert_success
  assert_output --partial "sudo apt-get remove htop"
  assert_output --partial "sudo dnf remove htop"
  assert_equal "$(changes)" "mise config unset -f $LINK bootstrap.packages.\"apt:htop\"
mise config unset -f $LINK bootstrap.packages.\"dnf:htop\""
}

@test "dfm mise remove: nothing is uninstalled when the entry could not be removed" {
  ready_host
  prune_says 'mise remove brew:wget@1.25.0'
  mise_fails 'config unset'
  run_mise remove brew:wget jq
  assert_failure 1
  # The next name still has its turn.
  assert_equal "$(changes)" "mise config unset -f $LINK bootstrap.packages.\"brew:wget\"
mise unuse --yes --no-prune --path $LINK jq
mise prune --yes --tools jq"
}

@test "dfm mise remove --global: edits the shared files and sets up no host" {
  run_mise remove --global node brew:tree
  assert_success
  grep -qx "mise unuse --yes --no-prune --path $SHARED node" "$CALLS"
  grep -qx "mise prune --yes --tools node" "$CALLS"
  grep -qx "mise config unset -f $HOME/.config/mise/conf.d/brew/mise.macos.toml bootstrap.packages.\"brew:tree\"" "$CALLS"
  assert_not_exists "$FAKE/hosts"
}

# --- update --------------------------------------------------------------

@test "dfm mise update: bumps every tool and package of this host and no shared one" {
  ready_host
  mise_lists_tools
  run_mise update
  assert_success
  assert_equal "$(changes)" "mise upgrade --global --bump --yes jq npm:@scope/pkg
mise bootstrap packages upgrade --yes brew:wget"
}

@test "dfm mise update: only the named ones, and a shared name is an error" {
  ready_host
  mise_lists_tools
  run_mise update jq node ripgrep
  assert_failure 1
  assert_output --partial "node is in config/mise/config.toml, which overrides host.toml; use --global"
  assert_output --partial "ripgrep is not in hosts/testhost/config/mise/conf.d/host.toml"
  assert_equal "$(changes)" "mise upgrade --global --bump --yes jq"
  : > "$CALLS"
  run_mise update brew:wget
  assert_success
  assert_equal "$(changes)" "mise bootstrap packages upgrade --yes brew:wget"
}

# mise upgrades the entry that wins, which is the shared one.
@test "dfm mise update: a host entry the shared config overrides is an error" {
  ready_host
  mise_lists_tools
  printf '\n[tools]\nnode = "22"\n' >> "$HOST_TOML"
  run_mise update node
  assert_failure 1
  assert_output --partial "overrides host.toml"
  assert_equal "$(changes)" ""
}

# mise ignores the pin of a package named in the call, and dfm names them all.
@test "dfm mise update: a pinned package is not upgraded past its pin" {
  local file=hosts/testhost/config/mise/conf.d/host.toml
  ready_host
  mise_lists_tools
  printf '"apt:htop" = "3.3.0-1"\n"dnf:htop" = { version = "3.3.0" }\n"brew:jq" = { os = "macos" }\n' >> "$HOST_TOML"
  run_mise update
  assert_success
  assert_line --partial "apt:htop is pinned to 3.3.0-1 in $file"
  assert_line --partial "dnf:htop is pinned to 3.3.0 in $file"
  assert_equal "$(changes | tail -n 1)" "mise bootstrap packages upgrade --yes brew:wget brew:jq"

  : > "$CALLS"
  run_mise update apt:htop brew:wget
  assert_failure 1
  assert_line --partial "apt:htop is pinned to 3.3.0-1 in $file"
  assert_equal "$(changes)" "mise bootstrap packages upgrade --yes brew:wget"

  : > "$CALLS"
  run_mise outdated
  assert_success
  assert_equal "$(changes)" "mise bootstrap packages upgrade --dry-run brew:wget brew:jq"

  : > "$CALLS"
  file=config/mise/conf.d/system-packages/mise.linux.toml
  printf '[bootstrap.packages]\n"apt:curl" = "8.5.0-2"\n' > "$FAKE/$file"
  run_mise update --global apt:curl
  assert_failure 1
  assert_line --partial "apt:curl is pinned to 8.5.0-2 in $file"
  assert_equal "$(changes)" ""
}

# A lookup that failed says nothing about the pin, so it cannot allow an upgrade.
@test "dfm mise update: a package whose pin mise cannot read is not upgraded" {
  ready_host
  mise_lists_tools
  echo '"brew:jq" = "latest"' >> "$HOST_TOML"
  mise_fails "$HOST_TOML bootstrap.packages.\"brew:wget\""
  run_mise update
  assert_failure 1
  assert_output --partial "mise cannot read hosts/testhost/config/mise/conf.d/host.toml"
  assert_equal "$(changes)" "mise upgrade --global --bump --yes jq npm:@scope/pkg
mise bootstrap packages upgrade --yes brew:jq"
}

@test "dfm mise update, outdated: fail when mise cannot list the packages" {
  local command
  ready_host
  mise_lists_tools
  mise_fails "$HOST_TOML bootstrap.packages"
  for command in update outdated; do
    : > "$CALLS"
    run_mise "$command"
    assert_failure 1
    assert_output --partial "mise cannot read hosts/testhost/config/mise/conf.d/host.toml"
    run grep 'packages upgrade' "$CALLS"
    assert_failure 1
  done
}

@test "dfm mise update: leaves out a package the shared config overrides" {
  ready_host
  mise_lists_tools
  echo '"brew:tree" = "latest"' >> "$HOST_TOML"
  run_mise update
  assert_success
  assert_line --partial "brew:tree is in config/mise/conf.d/brew/mise.macos.toml, which overrides host.toml; use --global"
  assert_equal "$(changes | tail -n 1)" "mise bootstrap packages upgrade --yes brew:wget"
}

@test "dfm mise update: a host with no entries is set up, and mise upgrades nothing" {
  mise_lists_tools
  printf 'node  24.1.0  ~/.config/mise/config.toml  24\n' > "$BATS_TEST_TMPDIR/ls"
  run_mise update
  assert_success
  assert_file_exists "$OVERLAY"
  assert_file_exists "$HOST_TOML"
  assert_link_exists "$LINK"
  assert_equal "$(changes)" ""
}

@test "dfm mise update --global: keeps exact pins unless a tool is named" {
  mise_lists_tools
  run_mise update --global
  assert_success
  assert_equal "$(changes)" "mise upgrade --global --yes node npm:@scope/shared
mise bootstrap packages upgrade --yes"
  : > "$CALLS"
  run_mise update --global node brew:tree
  assert_success
  assert_equal "$(changes)" "mise upgrade --global --bump --yes node
mise bootstrap packages upgrade --yes brew:tree"
  assert_not_exists "$FAKE/hosts"
}

@test "dfm mise update: a failing tool fails the command but packages still update" {
  ready_host
  mise_lists_tools
  mise_fails 'upgrade --global'
  run_mise update
  assert_failure 1
  grep -qx 'mise bootstrap packages upgrade --yes brew:wget' "$CALLS"
}

@test "dfm mise update: does not pass for up to date when mise cannot list the tools" {
  ready_host
  mise_fails 'ls --global'
  run_mise update
  assert_failure 1
}

@test "dfm mise update: without sudo rights the packages are skipped" {
  ready_host
  mise_lists_tools
  sudoer_stub 1
  run_mise update
  assert_success
  assert_output --partial "no sudo rights"
  assert_equal "$(changes)" "mise upgrade --global --bump --yes jq npm:@scope/pkg"
}

# --- outdated ------------------------------------------------------------

@test "dfm mise outdated: lists this host's tools and checks its packages" {
  ready_host
  mise_lists_tools
  run_mise outdated
  assert_success
  assert_line --regexp '^jq +1\.7\.1'
  refute_output --partial "node"
  grep -qx 'mise bootstrap packages upgrade --dry-run brew:wget' "$CALLS"
}

@test "dfm mise outdated --global: lists the shared tools and checks every package" {
  mise_lists_tools
  run_mise outdated --global
  assert_success
  assert_line --regexp '^node +24'
  refute_output --partial "jq"
  grep -qx 'mise bootstrap packages upgrade --dry-run' "$CALLS"
  assert_not_exists "$FAKE/hosts"
}

@test "dfm mise outdated: restores a missing link but creates no files" {
  ready_host
  mise_lists_tools
  rm "$LINK" "$OVERLAY"
  run_mise outdated
  assert_success
  assert_equal "$(readlink "$LINK")" "$HOST_TOML"
  assert_not_exists "$OVERLAY"
}

@test "dfm mise outdated: a host without host.toml has nothing to list" {
  mise_lists_tools
  run_mise outdated
  assert_success
  assert_output --partial "hosts/testhost/config/mise/conf.d/host.toml does not exist"
  assert_not_exists "$FAKE/hosts"
  assert_not_exists "$LINK"

  # A file in the link's place can list tools, so it is not "nothing".
  echo '[tools]' > "$LINK"
  run_mise outdated
  assert_failure 1
  assert_output --partial "is a file, not a link"
}

@test "dfm mise outdated: a failing mise fails the command" {
  ready_host
  mise_lists_tools
  mise_fails 'outdated --global'
  run_mise outdated
  assert_failure 1
}

# --- --dry-run -----------------------------------------------------------

# Every file with its checksum, link with its target, and folder.
snapshot()
{
  find "$FAKE" "$HOME" -type f -exec cksum {} + | sort
  find "$FAKE" "$HOME" -type l -exec ls -l {} + | sort
  find "$FAKE" "$HOME" -type d | sort
}

# dry_run_changes_nothing ARG... — run `dfm mise ARG...` and check that no file
# moved and that mise was only ever asked for a dry run.
dry_run_changes_nothing()
{
  local before
  before=$(snapshot)
  : > "$CALLS"
  run_mise "$@"
  assert_equal "$(snapshot)" "$before"
  assert_equal "$(changes | grep -v -- --dry-run)" ""
}

@test "dfm mise --dry-run: changes nothing on a host that is set up" {
  local args
  ready_host
  mise_lists_tools
  for args in "add -n yq brew:jq apt:htop" "remove --dry-run jq brew:wget" "update -n" \
    "update jq brew:wget -n" "apply -n" "add -g -n yq brew:jq" "remove -g -n node brew:tree" \
    "update -g -n" "update -g -n node"; do
    # shellcheck disable=SC2086 # the command and its arguments
    dry_run_changes_nothing $args
    assert_success
  done
}

@test "dfm mise --dry-run: names what a new host would get and creates none of it" {
  local args
  mise_lists_tools
  printf 'node  24.1.0  ~/.config/mise/config.toml  24\n' > "$BATS_TEST_TMPDIR/ls"
  for args in "add --dry-run yq" "update --dry-run"; do
    # shellcheck disable=SC2086 # the command and its arguments
    dry_run_changes_nothing $args
    assert_success
    assert_output --partial "Would create hosts/testhost/install.conf.yaml"
    assert_output --partial "Would create hosts/testhost/config/mise/conf.d/host.toml"
    assert_output --partial "Would link $LINK"
    refute_output --partial "commit it"
  done
}

@test "dfm mise --dry-run: says an overlay would get the install step" {
  ready_host
  printf -- '---\n- shell:\n    - echo hi\n' > "$OVERLAY"
  dry_run_changes_nothing add -n yq
  assert_success
  assert_output --partial "Would add the 'dfm install mise' step to hosts/testhost/install.conf.yaml"
}

@test "dfm mise add --dry-run: shows mise's own preview, once per name" {
  ready_host
  run_mise add --dry-run yq brew:jq
  assert_success
  assert_equal "$(changes)" "mise use --dry-run --pin --path $LINK yq
mise bootstrap packages use --dry-run --path $LINK brew:jq"
}

@test "dfm mise remove --dry-run: says what it would do, and an undeclared name still fails" {
  ready_host
  printf '"apt:htop" = "latest"\n"brew-cask:lock" = "latest"\n' >> "$HOST_TOML"
  run_mise remove -n jq brew:wget apt:htop brew-cask:lock
  assert_success
  # mise says whether it can uninstall a cask only once the entry is gone.
  assert_line --partial "Would remove brew-cask:lock from hosts/testhost/config/mise/conf.d/host.toml, then uninstall it if mise or Homebrew can"
  assert_line --partial "Would remove jq from hosts/testhost/config/mise/conf.d/host.toml, then uninstall it unless another project needs it"
  assert_line --partial "Would remove brew:wget from hosts/testhost/config/mise/conf.d/host.toml, then uninstall it unless something else needs it"
  assert_line --partial "Would remove apt:htop from hosts/testhost/config/mise/conf.d/host.toml and print the command to uninstall it"
  assert_equal "$(changes)" ""
  run_mise remove -n ripgrep
  assert_failure 1
}

@test "dfm mise update --dry-run: previews the same tools and packages as update" {
  ready_host
  mise_lists_tools
  run_mise update --dry-run
  assert_success
  assert_equal "$(changes)" "mise upgrade --global --bump --dry-run jq npm:@scope/pkg
mise bootstrap packages upgrade --dry-run brew:wget"
}

@test "dfm mise update --dry-run: says when mise cannot see an unlinked host.toml" {
  ready_host
  mise_lists_tools
  printf 'node  24.1.0  ~/.config/mise/config.toml  24\n' > "$BATS_TEST_TMPDIR/ls"
  rm "$LINK"
  dry_run_changes_nothing update -n
  assert_success
  assert_output --partial "Would link"
  assert_output --partial "until it is linked"
  assert_equal "$(changes)" ""

  # Linked to another host, mise lists that host's tools. This one has none.
  mise_lists_tools
  ln -s "$HOST_TOML.other" "$LINK"
  mv "$HOST_TOML" "$HOST_TOML.other"
  dry_run_changes_nothing update -n
  assert_success
  assert_equal "$(changes)" ""
}

@test "dfm mise apply --dry-run: previews the packages and tools, and installs nothing" {
  run_mise apply --dry-run
  assert_success
  assert_equal "$(cat "$CALLS")" "mise bootstrap --only packages,tools --dry-run"
}

# --- the real mise -------------------------------------------------------

# Use the real mise, offline and with its data in the test's own folder.
real_mise()
{
  rm "$STUBS/mise"
  command -v mise > /dev/null || skip "mise is not installed"
  export MISE_CONFIG_DIR="$HOME/.config/mise" MISE_OFFLINE=1
  export MISE_DATA_DIR="$BATS_TEST_TMPDIR/data" MISE_STATE_DIR="$BATS_TEST_TMPDIR/state"
  export MISE_CACHE_DIR="$BATS_TEST_TMPDIR/cache"
}

# The stub answers `config get` and `ls` the way mise does today. This runs the
# real one, so a mise release that changes what dfm reads fails here. Nothing
# is installed: is-sudoer says no, and a dnf entry needs no network.
@test "dfm mise: the real mise edits host.toml through the link" {
  real_mise
  sudoer_stub 1
  ready_host
  cd "$HOME"

  run_mise add dnf:htop
  assert_success
  grep -qx '"dnf:htop" = "latest"' "$HOST_TOML"
  assert_link_exists "$LINK"

  run mise ls --global --current --no-header
  assert_success
  assert_line --regexp '^jq +1\.7\.1 .*~/\.config/mise/conf\.d/host\.toml'
  run mise config get -f "$HOST_TOML" bootstrap.packages
  assert_line '"brew:wget" = "latest"'

  run_mise remove dnf:htop
  assert_success
  run grep 'dnf:' "$HOST_TOML"
  assert_failure
  assert_link_exists "$LINK"
  assert_equal "$(head -n 1 "$HOST_TOML")" "# This host."

  run_mise remove dnf:htop
  assert_failure 1
  assert_output --partial "dnf:htop is not in hosts/testhost/config/mise/conf.d/host.toml"
}

# mise unuse prunes before it rewrites mise.lock, so a locked tool stayed
# installed. The installed jq is a stand-in: an empty file in mise's layout, with
# the backend file prune needs to know it.
@test "dfm mise remove: the real mise uninstalls a tool that mise.lock pins" {
  real_mise
  export MISE_LOCKFILE=1
  ready_host
  printf '[tools]\njq = "1.7.1"\n' > "$HOST_TOML"
  printf '[tools]\n' > "$FAKE/config/mise/config.toml"
  printf '[[tools.jq]]\nversion = "1.7.1"\nbackend = "aqua:jqlang/jq"\n' > "$FAKE/config/mise/mise.lock"
  mkdir -p "$MISE_DATA_DIR/installs/jq/1.7.1"
  : > "$MISE_DATA_DIR/installs/jq/1.7.1/jq"
  printf 'short = "jq"\nfull = "aqua:jqlang/jq"\nexplicit_backend = true\n' \
    > "$MISE_DATA_DIR/installs/jq/.mise.backend.toml"
  cd "$HOME"

  run_mise remove jq
  assert_success
  run grep jq "$HOST_TOML"
  assert_failure
  assert_not_exists "$MISE_DATA_DIR/installs/jq/1.7.1"
}
