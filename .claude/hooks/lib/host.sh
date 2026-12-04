# shellcheck shell=bash
# Host awareness for .claude/hooks. GitHub Copilot CLI runs this repo's
# .claude/settings.json hooks as well, under the same Claude event and tool
# names but with its own tool inputs and its own output contract. Sourcing
# this file only defines functions.
#
# Copilot's inputs (captured from its hook payloads, Copilot CLI 1.0.116):
# view/create/edit send `path`; rg and glob send `paths`; apply_patch arrives
# as Edit with the patch text itself as tool_input, naming each file in a
# `*** Add|Update|Delete File: <path>` or `*** Move to: <path>` header.
# Its output contract (`copilot help hooks`): exit 0 with JSON on stdout; a
# failing hook (Claude's exit 2) is a deny with no reason attached, and only
# `additionalContext` reaches the model from a postToolUse hook.

# hook_is_copilot — succeed under Copilot CLI, which sets these in every hook
# it runs. Claude Code sets neither.
hook_is_copilot()
{
  [[ -n "${COPILOT_PROJECT_DIR:-}${COPILOT_HOOK_DIR:-}" ]]
}

# hook_target_paths < PAYLOAD — print each file the tool call targets, one per
# line: Claude's file_path (notebook_path for NotebookEdit), Copilot's path, or
# every header path of a Copilot patch. Fails when the payload names no path.
# Reads stdin itself, so a hook needs no cat (some tests run with a bare PATH).
hook_target_paths()
{
  jq -er '
    .tool_input
    | if type == "string" then
        [splits("\n") | sub("\r$"; "")
          | capture("^\\s*\\*\\*\\* (?:(?:Add|Update|Delete) File|Move to): (?<p>.*\\S)\\s*$") | .p]
      else
        [.file_path // .notebook_path // .path]
      end
    | map(select(type == "string" and . != ""))
    | if length == 0 then error("no target path") else .[] end
  ' 2> /dev/null
}

# hook_deny LINE... — refuse a PreToolUse call with LINE... as the reason.
# Claude Code reads exit 2 and stderr. Copilot needs the JSON decision; should
# jq fail, exit 2 still refuses the call, only without the reason.
hook_deny()
{
  local why
  why=$(printf '%s\n' "$@")
  if hook_is_copilot; then
    jq -cn --arg why "$why" '{permissionDecision: "deny", permissionDecisionReason: $why}' || exit 2
    exit 0
  fi
  printf '%s\n' "$why" >&2
  exit 2
}

# hook_report STATUS TEXT — hand PostToolUse TEXT to the agent and exit.
# Claude Code shows stderr when STATUS is 2; Copilot reads only
# additionalContext, so STATUS does not apply there.
hook_report()
{
  local status=$1 text=$2
  if hook_is_copilot; then
    jq -cn --arg ctx "$text" '{additionalContext: $ctx}'
    exit 0
  fi
  printf '%s' "$text" >&2
  exit "$status"
}
