#!/usr/bin/env bash
# Async Bats runner: run matching test file when a script is edited.
# Runs in background (async: true) — output appears on next turn.

# Claude Code only. Copilot CLI's hook contract has no async, so the run would
# hold each edit for up to its 30-second hook limit, and plain-text output never
# reaches its agent.
# shellcheck source=lib/host.sh
source "${BASH_SOURCE[0]%/*}/lib/host.sh"
hook_is_copilot && exit 0

fp=$(jq -r '.tool_input.file_path // empty')
[[ -z "$fp" ]] && exit 0

name=$(basename "$fp")
test_file="$CLAUDE_PROJECT_DIR/tests/${name}.bats"
[[ ! -f "$test_file" ]] && exit 0

command -v bats > /dev/null || exit 0
echo "Running $test_file ..."
bats "$test_file"
