#!/usr/bin/env bats
#
# Coverage for scripts/check-host-leak.sh, the pre-commit gate for
# .claude/rules/host-specific-config.md (agent-loopholes-2f346170). Each test
# builds a throwaway repo so the staged diff is fully controlled.

# bats file_tags=scripts

bats_require_minimum_version 1.5.0

setup()
{
  load 'test_helper/common'
  common_setup
  # See tests/claude-hooks-misc.bats: keeps fixture commits off a signing key
  # a system config may still set, and keeps detached auto-maintenance from
  # racing the removal of the test's directory.
  export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false \
    GIT_CONFIG_KEY_1=maintenance.auto GIT_CONFIG_VALUE_1=false
  SCRIPT="${BATS_TEST_DIRNAME}/../scripts/check-host-leak.sh"
  cd "$BATS_TEST_TMPDIR" || return 1
  git init -q repo && cd repo || return 1
  mkdir -p hosts/tunkki hosts/s config/app
  printf 'alias .p="cd ~/Code/old"\n' > config/app/rc
  git add -A && git commit -qm init
}

@test "check-host-leak: an added host name is rejected" {
  printf 'Host tunkki\n' >> config/app/rc
  git add config/app/rc
  run -1 bash "$SCRIPT" config/app/rc
  assert_output --partial "tunkki"
}

@test "check-host-leak: an added ~/Code path is rejected" {
  printf 'cd ~/Code/myorg/x\n' >> config/app/rc
  git add config/app/rc
  run -1 bash "$SCRIPT" config/app/rc
}

@test "check-host-leak: a machine's own keys in the shared Claude Code settings are rejected" {
  mkdir -p local/state/claude
  local settings=local/state/claude/settings.json key
  for key in autoMode hooks env; do
    printf '{\n  "effortLevel": "high",\n  "%s": {}\n}\n' "$key" > "$settings"
    git add "$settings"
    run -1 bash "$SCRIPT" "$settings"
    assert_output --partial "\"$key\""
    refute_output --partial "effortLevel"
  done
}

@test "check-host-leak: the committer's git diff settings do not change the result" {
  mkdir -p local/state/claude
  printf '{\n  "env": {}\n}\n' > local/state/claude/settings.json
  git add local
  local setting
  for setting in diff.noprefix=true diff.mnemonicPrefix=true diff.external=true; do
    git config "${setting%%=*}" "${setting#*=}"
    run bash "$SCRIPT" local/state/claude/settings.json
    assert_equal "$setting: $status" "$setting: 1"
    assert_output --partial 'local/state/claude/settings.json:   "env"'
    git config --unset "${setting%%=*}"
  done
}

@test "check-host-leak: a git attribute cannot hide an added line" {
  mkdir -p local/state/claude .git/info
  printf '{\n  "env": {}\n}\n' > local/state/claude/settings.json
  git add local
  git config diff.redacted.textconv 'sed /env/d'
  local attribute
  for attribute in diff=redacted -diff binary; do
    printf '*.json %s\n' "$attribute" > .git/info/attributes
    run bash "$SCRIPT" local/state/claude/settings.json
    assert_equal "$attribute: $status" "$attribute: 1"
    assert_output --partial 'local/state/claude/settings.json:   "env"'
  done
}

@test "check-host-leak: a diff that cannot be read fails the check" {
  git init -q "$BATS_TEST_TMPDIR/no-commits"
  cd "$BATS_TEST_TMPDIR/no-commits" || return 1
  printf 'Host tunkki\n' > rc
  git add rc
  run bash "$SCRIPT" rc
  assert_failure
  assert_output --partial "HEAD"
}

@test "check-host-leak: shared Claude Code settings pass, and so do those keys elsewhere" {
  mkdir -p local/state/claude
  printf '{\n  "effortLevel": "high"\n}\n' > local/state/claude/settings.json
  printf '{\n  "env": {}\n}\n' > config/app/settings.json
  git add local config
  run -0 bash "$SCRIPT" local/state/claude/settings.json config/app/settings.json
}

@test "check-host-leak: pre-existing references and short host names pass" {
  printf 'export s=1\n' >> config/app/rc
  git add config/app/rc
  run -0 bash "$SCRIPT" config/app/rc
}
