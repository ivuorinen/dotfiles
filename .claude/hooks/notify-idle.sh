#!/usr/bin/env bash
# Notification hook: alert when the agent goes idle.
# Uses pushover if available, falls back to macOS native notification.
# Copilot CLI runs this registration too, so the alert names the host.

# shellcheck source=lib/host.sh
source "${BASH_SOURCE[0]%/*}/lib/host.sh"

title="Claude Code" idle="Claude is waiting for input"
if hook_is_copilot; then
  title="Copilot CLI" idle="Copilot CLI is waiting for input"
fi
msg=$(jq -r --arg d "$idle" '.message // $d')

if command -v pushover > /dev/null; then
  pushover "$title" "$msg"
elif command -v osascript > /dev/null; then
  # Pass the text as argv so AppleScript never parses it as code.
  osascript \
    -e 'on run argv' \
    -e 'display notification (item 1 of argv) with title (item 2 of argv)' \
    -e 'end run' \
    -- "$msg" "$title"
fi

exit 0
