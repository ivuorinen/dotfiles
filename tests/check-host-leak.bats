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

@test "check-host-leak: pre-existing references and short host names pass" {
  printf 'export s=1\n' >> config/app/rc
  git add config/app/rc
  run -0 bash "$SCRIPT" config/app/rc
}
