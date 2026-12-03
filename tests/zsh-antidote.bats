#!/usr/bin/env bats
#
# Tests for config/zsh/antidote.zsh, plus the zshrc and alias lines that
# changed with it.
#
# antidote is replaced by a stub function file so the tests run offline and
# can force bundle success or failure.

# bats file_tags=shell

setup()
{
  load 'test_helper/common'
  common_setup
  REPO="$PWD"
  TMP="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMP/antidote/functions" "$TMP/cfg"
  printf 'some/plugin\n' > "$TMP/cfg/plugins.txt"
}

# Write the stub antidote function body (autoload -Uz reads it as a function).
stub_antidote()
{
  printf '%s\n' "$1" > "$TMP/antidote/functions/antidote"
}

source_antidote()
{
  run env DOTFILES="$REPO" ANTIDOTE_DIR="$TMP/antidote" \
    ANTIDOTE_HOME="$TMP/home" ANTIDOTE_PLUGINS="$TMP/cfg/plugins" \
    zsh -f -c 'source "$DOTFILES/config/zsh/antidote.zsh"; echo "rc=$? bundled=${BUNDLED:-0}"'
}

@test "empty antidote directory (uninitialised submodule) warns and skips" {
  rm -rf "$TMP/antidote/functions"
  source_antidote
  assert_success
  assert_output --partial "antidote missing"
  assert_output --partial "rc=0"
  assert_not_exists "$TMP/cfg/plugins.zsh"
}

@test "failed bundle leaves no bundle file behind" {
  stub_antidote 'return 1'
  source_antidote
  assert_success
  assert_not_exists "$TMP/cfg/plugins.zsh"
  assert_not_exists "$TMP/cfg/plugins.zsh.tmp"
}

@test "successful bundle is written and sourced" {
  stub_antidote "print 'typeset -g BUNDLED=1'"
  source_antidote
  assert_success
  assert_output --partial "bundled=1"
  assert_file_not_empty "$TMP/cfg/plugins.zsh"
}

@test "0-byte bundle newer than the plugin list is rebuilt" {
  stub_antidote "print 'typeset -g BUNDLED=1'"
  touch -t 202001010000 "$TMP/cfg/plugins.txt"
  : > "$TMP/cfg/plugins.zsh"
  source_antidote
  assert_success
  assert_output --partial "bundled=1"
  assert_file_not_empty "$TMP/cfg/plugins.zsh"
}

# Runs only base/zshrc's gpg-agent ssh block, with a stub gpgconf so the
# result does not depend on the host's gnupg install. Extra arguments go to
# env(1) ahead of zsh, to set or unset SSH_AUTH_SOCK.
gpg_ssh_block()
{
  mkdir -p "$TMP/gpgbin"
  printf '#!/bin/sh\necho %s\n' "$TMP/S.gpg-agent.ssh" > "$TMP/gpgbin/gpgconf"
  chmod +x "$TMP/gpgbin/gpgconf"
  # "$@" first: env stops reading options (-u) at its first NAME=value.
  run env "$@" PATH="$TMP/gpgbin:$PATH" zsh -fc "
    source <(sed -n '/gpg-agent serves ssh keys/,/^fi\$/p' '$REPO/base/zshrc')
    print -r -- \"sock=\$SSH_AUTH_SOCK\"
    print -r -- \"preexec=\${preexec_functions[*]}\""
}

@test "zshrc: gpg-agent takes an unclaimed SSH_AUTH_SOCK and repoints pinentry per command" {
  gpg_ssh_block -u SSH_AUTH_SOCK
  assert_success
  assert_output --partial "sock=$TMP/S.gpg-agent.ssh"
  assert_output --regexp 'preexec=.*_gpg_ssh_updatetty'
}

@test "zshrc: an agent already in SSH_AUTH_SOCK wins and no per-command hook runs" {
  gpg_ssh_block SSH_AUTH_SOCK=/tmp/other-agent.sock
  assert_success
  assert_output --partial "sock=/tmp/other-agent.sock"
  refute_output --partial "_gpg_ssh_updatetty"
}

@test "config/alias keys host alias files on SHORT_HOST, not hostname" {
  run grep -n 'alias-\$(hostname)' "$REPO/config/alias"
  assert_failure 1
  run grep -c 'alias-\$SHORT_HOST' "$REPO/config/alias"
  [ "$output" -eq 2 ]
}

@test "fish keys host exports on SHORT_HOST, ignoring an inherited HOSTNAME" {
  run grep -n 'hosts/\$HOSTNAME' "$REPO/config/fish/exports.fish"
  assert_failure 1
  line="$(grep -m1 '^set -gx SHORT_HOST' "$REPO/config/fish/exports.fish")"
  [ -n "$line" ]
  run env HOSTNAME=inherited.example.org fish -N -c "$line; echo \$SHORT_HOST"
  assert_success
  assert_output "$(hostname -s)"
}
