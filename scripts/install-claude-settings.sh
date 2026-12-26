#!/usr/bin/env bash
set -euo pipefail
# @description Merge the shared Claude Code settings into this machine's own.
#USAGE about "Merge local/state/claude/settings.json into this machine's Claude Code settings"
#
# The other files in local/state/claude are linked by dotbot. settings.json is
# not: Claude Code rewrites it when an option changes in its UI, and writes
# through a symlink, so a link would put one machine's changes into this
# public repo. A key in the shared file wins, lists included. Every other key
# (autoMode, hooks, env, deny rules) stays as the machine has it.

# Ensure DOTFILES is set even when script is invoked directly
if [[ -z "${DOTFILES:-}" ]]; then
  DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  export DOTFILES
fi
# shellcheck source=shared.sh
source "$DOTFILES/config/shared.sh"

shared="$DOTFILES/local/state/claude/settings.json"
dest="${XDG_STATE_HOME:-$HOME/.local/state}/claude"
settings="$dest/settings.json"

# The same rule as the guard on the links in dotbot-links.yaml: creating the
# new dir would switch CLAUDE_CONFIG_DIR to it and block the migration.
if [[ -d "$HOME/.claude" && ! -d "$dest" ]]; then
  msgr warn "Claude Code still runs from ~/.claude, skipping its settings:" \
    "run scripts/cleanup-move-claude-to-state.sh first"
  exit 0
fi
if [[ -L "$settings" ]]; then
  msgr err "$settings is a symlink: replace it with a real file, then run this again"
  exit 1
fi

# The temp file sits beside the target, so mv is a rename and a running
# session reads the old settings or the new ones, never a partial file.
# mktemp creates it 0600, the mode Claude Code gives its own.
mkdir -p "$dest"
tmp=$(mktemp "$settings.XXXXXX")
lib::register_cleanup "$tmp"
lib::trap_cleanup

if [[ -e "$settings" ]]; then
  # Merge a copy: a running session can save the file at any time, and the
  # check before the rename needs the exact version that was merged.
  old=$(mktemp "$settings.XXXXXX")
  lib::register_cleanup "$old"
  cat "$settings" > "$old"
  # jq -s lists every document of both files, so a count other than two means
  # the machine's file is empty or holds more than one.
  if ! jq -s 'if length == 2 then .[0] * .[1] else error("expected one JSON object") end' \
    "$old" "$shared" > "$tmp"; then
    msgr err "Cannot merge into $settings: fix the file by hand, then run this again"
    exit 1
  fi
  if jq -e -s '.[0] == .[1]' "$old" "$tmp" > /dev/null; then
    msgr ok "Claude Code settings are up to date"
    exit 0
  fi
  if ! cmp -s "$settings" "$old"; then
    msgr err "$settings was saved during the merge: run this again"
    exit 1
  fi
  mv -f "$old" "$settings.pre-merge"
else
  cat "$shared" > "$tmp"
fi

mv -f "$tmp" "$settings"
msgr run_done "Merged the shared Claude Code settings" "→ $settings"
