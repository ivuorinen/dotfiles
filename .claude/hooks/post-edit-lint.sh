#!/usr/bin/env bash
# PostToolUse on Edit|Write: validate the edited file and feed failures back.
#
# The shell-validate, fish-validate and yaml-validate skills say "after
# editing, validate", but a skill runs only when the agent chooses to invoke
# it (agent-hooks-5c0be1dd). This hook runs the same checks every time.
# Also enforces the 200-line CLAUDE.md guideline that overran three times
# with no guard (agent-hooks-87e53452; the pre-commit `claude-md-length` hook
# is the commit-time twin). AGENTS.md, the root instruction file, counts too.
#
# PostToolUse cannot block — the edit has landed. Exit 2 puts the failure in
# front of the agent to fix; it is feedback, not a gate. A missing linter is
# reported, never skipped silently. Vendored paths are left alone.
# Receives tool output JSON on stdin. Every file the call targets is checked:
# one under Claude Code, each patched file under Copilot CLI, where the
# failures reach the agent as additionalContext (lib/host.sh).
#
# Rule files get lib/rules-lint.sh here too. pre-rules-lint.sh checks them
# before the write, but it cannot apply a Copilot patch, so under Copilot this
# is the first check a rule edit meets (the rules-lint pre-commit hook is the
# second).

# shellcheck source=lib/protected-paths.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/protected-paths.sh"
# shellcheck source=lib/host.sh
source "${BASH_SOURCE[0]%/*}/lib/host.sh"

fps=$(hook_target_paths) || exit 0
rules_lint="${BASH_SOURCE[0]%/*}/lib/rules-lint.sh"

problems=""

# run_check TOOL CMD... — append CMD's output to $problems when it fails, or
# a "not available" line when TOOL is absent.
run_check()
{
  local tool=$1 out
  shift
  if ! command -v "$tool" > /dev/null 2>&1; then
    problems+="$tool not available — $fp not checked by it."$'\n'
    return 0
  fi
  if ! out=$("$@" 2>&1); then
    problems+="$out"$'\n'
  fi
  return 0
}

while IFS= read -r fp; do
  [[ -f "$fp" ]] || continue
  [[ "$fp" =~ $PROTECTED_RE ]] && continue

  case "$fp" in
    */CLAUDE.md | */AGENTS.md)
      lines=$(wc -l < "$fp")
      ((lines > 200)) && problems+="$fp: $lines lines > 200 — move detail into .claude/rules/ or a subdirectory CLAUDE.md."$'\n'
      ;;
    */.claude/rules/*.md)
      run_check bash bash "$rules_lint" "$fp"
      ;;
    *.fish)
      run_check fish fish --no-execute "$fp"
      ;;
    *.yml | *.yaml)
      run_check yamllint yamllint -f parsable "$fp"
      case "$fp" in
        */.github/workflows/*) run_check actionlint actionlint "$fp" ;;
        *) ;;
      esac
      ;;
    *)
      # Shell by shebang or directive, wherever it lives: local/bin scripts
      # carry no extension. zsh is excluded — shellcheck does not parse it.
      if head -1 "$fp" | grep -qE '^#!.*(/|env )(bash|sh)( |$)' \
        || grep -qE '^# shellcheck shell=(bash|sh)' "$fp"; then
        run_check shellcheck shellcheck -f gcc "$fp"
      fi
      ;;
  esac
done <<< "$fps"

[[ -n "$problems" ]] && hook_report 2 "$problems"

exit 0
