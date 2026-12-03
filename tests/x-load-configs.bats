#!/usr/bin/env bats

# x-load-configs sources ~/.config/{exports,alias} plus -secret and
# per-host variants. The load order and the host suffix are the contract, so
# HOME is redirected and HOSTNAME is forced to a known value.

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  LOADER="$BATS_TEST_DIRNAME/../local/bin/x-load-configs"
  REPO="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  TMP="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMP/.config"
}

run_loader()
{
  run env HOME="$TMP" DOTFILES="$REPO" HOSTNAME="testbox" VERBOSE=1 "$LOADER"
}

@test "x-load-configs: succeeds when no config files exist" {
  run_loader
  assert_success
}

@test "x-load-configs: sources the base exports file" {
  printf 'AUDIT_MARKER=1\n' > "$TMP/.config/exports"
  run_loader
  assert_success
  assert_output --partial "Sourced"
  assert_output --partial "$TMP/.config/exports"
}

@test "x-load-configs: sources the host-specific variant" {
  printf 'A=1\n' > "$TMP/.config/exports-testbox"
  run_loader
  assert_output --partial "exports-testbox"
}

@test "x-load-configs: sources the secret variants" {
  printf 'A=1\n' > "$TMP/.config/exports-secret"
  printf 'A=1\n' > "$TMP/.config/exports-testbox-secret"
  run_loader
  assert_output --partial "exports-secret"
  assert_output --partial "exports-testbox-secret"
}

@test "x-load-configs: sources alias files too" {
  printf 'alias zz=ls\n' > "$TMP/.config/alias"
  run_loader
  assert_output --partial "$TMP/.config/alias"
}

@test "x-load-configs: host file for another host is not sourced" {
  printf 'A=1\n' > "$TMP/.config/exports-otherbox"
  run_loader
  refute_output --partial "Sourced $TMP/.config/exports-otherbox"
}

@test "x-load-configs: reports the host it resolved" {
  run_loader
  assert_output --partial "testbox"
}

@test "x-load-configs: strips the domain from a fully qualified hostname" {
  run env HOME="$TMP" DOTFILES="$REPO" HOSTNAME="testbox.example.com" VERBOSE=1 "$LOADER"
  assert_success
  assert_output --partial "testbox"
  refute_output --partial "testbox.example.com"
}

@test "x-load-configs: is silent without VERBOSE" {
  printf 'A=1\n' > "$TMP/.config/exports"
  run env HOME="$TMP" DOTFILES="$REPO" HOSTNAME="testbox" "$LOADER"
  assert_success
  refute_output --partial "Sourced"
}

@test "x-load-configs: a missing DOTFILES directory is a hard error" {
  run env HOME="$TMP" DOTFILES="$TMP/no-such-dotfiles" "$LOADER"
  assert_failure 1
  assert_output --partial "does not exist"
}
