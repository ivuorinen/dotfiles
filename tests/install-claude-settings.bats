#!/usr/bin/env bats
#
# scripts/install-claude-settings.sh merges the shared Claude Code settings
# into the machine's own file, which also holds keys that must never be lost
# (autoMode, hooks, deny rules). DOTFILES is a fake checkout with a small
# shared file; its shared.sh loads only the real lib.sh, because the full one
# sources config/exports, which rebuilds PATH and would drop the msgr stub.

# bats file_tags=scripts

setup()
{
  load 'test_helper/common'
  common_setup
  SCRIPT="$BATS_TEST_DIRNAME/../scripts/install-claude-settings.sh"
  FAKE="$BATS_TEST_TMPDIR/dotfiles"
  STUBS="$BATS_TEST_TMPDIR/stubs"
  SHARED="$FAKE/local/state/claude/settings.json"
  DEST="$XDG_STATE_HOME/claude"
  mkdir -p "$FAKE/config" "$(dirname "$SHARED")" "$STUBS"
  printf 'source "%s/config/lib.sh"\n' "$DOTFILES" > "$FAKE/config/shared.sh"
  printf '#!/bin/sh\nprintf "%%s\\n" "$*"\n' > "$STUBS/msgr"
  chmod +x "$STUBS/msgr"
  cat > "$SHARED" << 'JSON'
{
  "effortLevel": "xhigh",
  "permissions": {"allow": ["Bash(rg:*)"]},
  "modelSettings": {"model-a": {"effortLevel": "xhigh"}}
}
JSON
}

# settings <json>: give the machine a settings.json.
settings()
{
  mkdir -p "$DEST"
  printf '%s\n' "$1" > "$DEST/settings.json"
}

merge()
{
  run env PATH="$STUBS:$PATH" DOTFILES="$FAKE" bash "$SCRIPT"
}

# assert_settings <json>: the machine's file holds this, whatever the layout.
assert_settings()
{
  assert_equal "$(jq -cS . "$DEST/settings.json")" "$(jq -cnS "$1")"
}

@test "install-claude-settings: a machine without settings gets the shared ones" {
  merge
  assert_success
  assert_settings "$(cat "$SHARED")"
  run ls -l "$DEST/settings.json"
  assert_output --regexp '^-rw-------'
}

@test "install-claude-settings: shared keys win and the machine's own keys stay" {
  settings '{
    "effortLevel": "low",
    "permissions": {"allow": ["Bash(ls:*)"], "deny": ["Bash(rm:*)"]},
    "modelSettings": {"model-b": {"effortLevel": "low"}},
    "autoMode": {"environment": ["$defaults", "private"]}
  }'
  merge
  assert_success
  assert_settings '{
    "effortLevel": "xhigh",
    "permissions": {"allow": ["Bash(rg:*)"], "deny": ["Bash(rm:*)"]},
    "modelSettings": {"model-a": {"effortLevel": "xhigh"}, "model-b": {"effortLevel": "low"}},
    "autoMode": {"environment": ["$defaults", "private"]}
  }'
}

@test "install-claude-settings: the settings from before a change are kept" {
  settings '{"effortLevel": "low"}'
  merge
  assert_success
  run cat "$DEST/settings.json.pre-merge"
  assert_output '{"effortLevel": "low"}'
}

@test "install-claude-settings: a second run leaves the file alone" {
  settings '{"effortLevel": "low"}'
  merge
  local before
  before="$(ls -i "$DEST/settings.json")"
  merge
  assert_success
  assert_output --partial "up to date"
  assert_equal "$(ls -i "$DEST/settings.json")" "$before"
}

@test "install-claude-settings: a file that is not valid JSON is left as it was" {
  settings '{"effortLevel": "low",'
  merge
  assert_failure
  assert_output --partial "$DEST/settings.json"
  run cat "$DEST/settings.json"
  assert_output '{"effortLevel": "low",'
  run ls -A "$DEST"
  assert_output "settings.json"
}

@test "install-claude-settings: a file that is not one JSON object is left as it was" {
  local own
  for own in '{"env": {"A": "b"}} {"hooks": {}}' '["a"]' ''; do
    settings "$own"
    merge
    assert_failure
    assert_output --partial "$DEST/settings.json"
    run cat "$DEST/settings.json"
    assert_output "$own"
    run ls -A "$DEST"
    assert_output "settings.json"
  done
}

@test "install-claude-settings: a setting saved during the merge is not lost" {
  settings '{"effortLevel": "low"}'
  # A session saves the file right after each jq run has read it.
  printf '#!/bin/sh\n"%s" "$@"\nstatus=$?\nprintf "%%s" "%s" > "%s"\nexit $status\n' \
    "$(command -v jq)" '{\"env\": {\"A\": \"b\"}}' "$DEST/settings.json" > "$STUBS/jq"
  chmod +x "$STUBS/jq"
  merge
  rm "$STUBS/jq"
  assert_failure
  assert_output --partial "run this again"
  run cat "$DEST/settings.json"
  assert_output '{"env": {"A": "b"}}'
  run ls -A "$DEST"
  assert_output "settings.json"
}

@test "install-claude-settings: a linked settings file is refused" {
  mkdir -p "$DEST"
  echo '{"effortLevel": "low"}' > "$BATS_TEST_TMPDIR/target.json"
  ln -s "$BATS_TEST_TMPDIR/target.json" "$DEST/settings.json"
  merge
  assert_failure
  assert_output --partial "symlink"
  assert_link_exists "$DEST/settings.json"
  run cat "$BATS_TEST_TMPDIR/target.json"
  assert_output '{"effortLevel": "low"}'
}

@test "install-claude-settings: a machine still on ~/.claude is skipped" {
  mkdir -p "$HOME/.claude"
  merge
  assert_success
  assert_output --partial "cleanup-move-claude-to-state.sh"
  assert_not_exists "$DEST"
}

@test "install-claude-settings: the real shared file leaves private keys and deny rules alone" {
  cp "$DOTFILES/local/state/claude/settings.json" "$SHARED"
  local own='{
    "env": {"A": "b"},
    "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "true"}]}]},
    "autoMode": {"environment": ["$defaults", "private"]},
    "permissions": {"deny": ["Bash(rm:*)"]}
  }'
  settings "$own"
  merge
  assert_success
  run jq -cS '{env, hooks, autoMode, permissions: {deny: .permissions.deny}}' "$DEST/settings.json"
  assert_output "$(jq -cS . <<< "$own")"
}
