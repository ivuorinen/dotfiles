#!/usr/bin/env bats
#
# scripts/cleanup-move-claude-to-state.sh moves ~/.claude, so every test runs
# it against the scratch HOME from common_setup. DOTFILES is a fake checkout
# whose shared.sh loads only the real lib.sh, because the full one sources
# config/exports, which rebuilds PATH and would drop the stubs below. ps is a
# stub, or the script would refuse to run while Claude Code is open.

# bats file_tags=scripts

setup()
{
  load 'test_helper/common'
  common_setup
  SCRIPT="$BATS_TEST_DIRNAME/../scripts/cleanup-move-claude-to-state.sh"
  FAKE="$BATS_TEST_TMPDIR/dotfiles"
  STUBS="$BATS_TEST_TMPDIR/stubs"
  OLD="$HOME/.claude"
  NEW="$XDG_STATE_HOME/claude"
  mkdir -p "$FAKE/config" "$STUBS"

  printf 'source "%s/config/lib.sh"\n' "$DOTFILES" > "$FAKE/config/shared.sh"
  printf '#!/bin/sh\nprintf "%%s\\n" "$*"\n' > "$STUBS/msgr"
  printf '#!/bin/sh\necho /bin/zsh\n' > "$STUBS/ps"
  chmod +x "$STUBS/msgr" "$STUBS/ps"
}

# claude_dir <dir> <hook command>: a Claude Code dir with one hook script and
# a settings.json that runs it with the given command.
claude_dir()
{
  mkdir -p "$1/hooks"
  printf '#!/bin/sh\necho "hook ran: $*"\n' > "$1/hooks/h.sh"
  chmod +x "$1/hooks/h.sh"
  jq -n --arg command "$2" \
    '{hooks: {UserPromptSubmit: [{hooks: [{type: "command", command: $command}]}]}}' \
    > "$1/settings.json"
}

move_claude()
{
  run env PATH="$STUBS:$PATH" DOTFILES="$FAKE" bash "$SCRIPT"
}

# Run the migrated hook command the way Claude Code does: through /bin/sh.
run_hook()
{
  local command
  command="$(jq -r '.hooks.UserPromptSubmit[0].hooks[0].command' "$NEW/settings.json")"
  run env CLAUDE_CONFIG_DIR="$NEW" /bin/sh -c "$command"
}

@test "cleanup-move-claude-to-state: a hook path in single quotes runs after the move" {
  claude_dir "$OLD" "'$OLD/hooks/h.sh'"
  move_claude
  assert_success
  run_hook
  assert_success
  assert_output "hook ran: "
}

@test "cleanup-move-claude-to-state: a re-run repairs a hook path left in single quotes" {
  claude_dir "$NEW" "'\${CLAUDE_CONFIG_DIR:-\$HOME/.claude}/hooks/h.sh'"
  move_claude
  assert_success
  run_hook
  assert_success
  assert_output "hook ran: "
}

@test "cleanup-move-claude-to-state: the statusline runs from the new dir after the move" {
  claude_dir "$OLD" true
  jq '.statusLine = {type: "command", command: "~/.claude/statusline-command.sh"}' \
    "$OLD/settings.json" > "$BATS_TEST_TMPDIR/settings.json"
  mv "$BATS_TEST_TMPDIR/settings.json" "$OLD/settings.json"
  move_claude
  assert_success
  # The script behind that path is a link only ./install makes.
  assert_output --partial "$FAKE/install"
  run jq -r '.statusLine.command' "$NEW/settings.json"
  # shellcheck disable=SC2088 # the settings file holds a literal ~
  assert_output "~${NEW#"$HOME"}/statusline-command.sh"
}

@test "cleanup-move-claude-to-state: the old statusline link is removed" {
  claude_dir "$OLD" true
  ln -s "$FAKE/base/claude/statusline-command.sh" "$OLD/statusline-command.sh"
  move_claude
  assert_success
  assert_link_not_exists "$NEW/statusline-command.sh"
}

@test "cleanup-move-claude-to-state: other single-quoted hook arguments stay literal" {
  claude_dir "$OLD" "\"$OLD/hooks/h.sh\" '\$HOME'"
  move_claude
  assert_success
  run_hook
  assert_success
  assert_output 'hook ran: $HOME'
}
