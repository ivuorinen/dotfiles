#!/usr/bin/env bats
# Tests for local/bin/o.

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  TMPDIR_TEST="$BATS_TEST_TMPDIR/work"
  mkdir -p "$TMPDIR_TEST"
  export TMPDIR_TEST
  mkdir "$TMPDIR_TEST/orgfiles"
  # stub nvim so tests observe the cwd and arguments instead of opening an editor
  printf '#!/usr/bin/env bash\necho "$PWD nvim $*"\nexit "${NVIM_STUB_EXIT:-0}"\n' > "$TMPDIR_TEST/nvim"
  chmod +x "$TMPDIR_TEST/nvim"
  PATH="$TMPDIR_TEST:$PATH"
}

@test "o: opens next-actions.org in \$HOME/orgfiles with the org agenda" {
  HOME="$TMPDIR_TEST" run bash local/bin/o
  assert_success
  assert_output "$(cd "$TMPDIR_TEST/orgfiles" && pwd) nvim next-actions.org +Org agenda"
}

@test "o: passes nvim's exit status through" {
  HOME="$TMPDIR_TEST" NVIM_STUB_EXIT=3 run bash local/bin/o
  assert_failure 3
}

@test "o: fails without starting nvim when \$HOME/orgfiles is missing" {
  rmdir "$TMPDIR_TEST/orgfiles"
  HOME="$TMPDIR_TEST" run bash local/bin/o
  assert_failure
  refute_output --partial "nvim"
}
