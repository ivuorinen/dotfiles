# shellcheck shell=bash
# Per-test isolation and the bats helper libraries. Every test file starts its
# setup() with:
#
#   load 'test_helper/common'
#   common_setup
#
# Each test already runs in its own process with its own BATS_TEST_TMPDIR,
# which bats deletes afterwards. common_setup closes what that leaves open:
# the caller's stdin, HOME, working directory and git identity.

common_setup()
{
  # bats-assert needs bats-support loaded first. tests/setup_suite.bash puts
  # all three on BATS_LIB_PATH.
  bats_load_library bats-support
  bats_load_library bats-assert
  bats_load_library bats-file

  # bats hands a test the stdin it was started with. Run from a terminal, a
  # script under test would see a TTY and start querying it.
  exec < /dev/null

  # The repository the test file belongs to, so a run from a worktree never
  # reads the main checkout.
  DOTFILES="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  export DOTFILES
  cd "$DOTFILES" || return 1

  export HOME="$BATS_TEST_TMPDIR/home"
  export XDG_CONFIG_HOME="$HOME/.config"
  export XDG_STATE_HOME="$HOME/.local/state"
  export XDG_CACHE_HOME="$HOME/.cache"
  export XDG_DATA_HOME="$HOME/.local/share"
  mkdir -p "$XDG_CONFIG_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME"

  # The agent hooks exit early under Copilot CLI, which sets these.
  unset COPILOT_PROJECT_DIR COPILOT_HOOK_DIR

  # HOME no longer holds the user's git config, so commits need an identity.
  export GIT_AUTHOR_NAME=bats GIT_AUTHOR_EMAIL=bats@example.invalid
  export GIT_COMMITTER_NAME=bats GIT_COMMITTER_EMAIL=bats@example.invalid
}
