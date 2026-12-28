#!/usr/bin/env bash
set -euo pipefail
# @description Refresh the graphify skill after mise installs graphifyy
#USAGE about "Reinstall the graphify Claude Code skill so it matches the installed CLI"
#
# The pipx:graphifyy postinstall in config/mise/config.toml. The skill is a copy
# in Claude Code's config directory, so without this it keeps the instructions
# of an older CLI. mise puts the new graphify on PATH.

# mise can run outside a login shell, so pick Claude Code's config directory the
# way config/exports does.
config_dir="${CLAUDE_CONFIG_DIR:-}"
if [[ -z "$config_dir" ]]; then
  config_dir="${XDG_STATE_HOME:-$HOME/.local/state}/claude"
  if [[ -d "$HOME/.claude" && ! -d "$config_dir" ]]; then
    config_dir="$HOME/.claude"
  fi
fi
mkdir -p "$config_dir/skills"

# `graphify install` also adds a block with this machine's home path to the
# CLAUDE.md beside the skills. That file links to local/state/claude/CLAUDE.md in
# this public repo, which already names the skill. So graphify gets a throwaway
# config directory where only skills/ is real.
tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT
# realpath: a relative target would resolve inside $tmp_dir and dangle.
ln -s "$(realpath "$config_dir/skills")" "$tmp_dir/skills"
CLAUDE_CONFIG_DIR="$tmp_dir" graphify install --platform claude
