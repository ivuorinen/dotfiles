#!/usr/bin/env bash
# @description Fail when staged lines leak machine-specific values into shared config
#USAGE about "Reject host names, ~/Code paths and private Claude Code settings added to the shared tree"
#USAGE arg "[file]..." help="Staged files to check (pre-commit passes them)"
#
# .claude/rules/host-specific-config.md: personal hostnames, SSH targets and
# paths under ~/Code/<org>/ belong in hosts/<hostname>/, never in the shared
# tree. Nothing enforced it, and A-001 shows it happened
# (agent-loopholes-2f346170).
#
# Only lines the staged diff ADDS are checked. The shared tree already carries
# deliberate cross-machine references (the ~/Code aliases, git includeIf
# paths, ssh/config hosts); checking whole files would fail every unrelated
# edit to them. This gate stops new leaks, it does not relitigate old ones.
#
# The shared Claude Code settings also reject the keys that describe one
# machine: autoMode names private hosts and repositories, hooks hold paths to
# locally installed scripts, and env can hold credentials.
#
# ponytail: host names shorter than three characters (hosts/s) are skipped —
# as whole words they match ordinary text. A host named like a common word
# (hosts/air vs the `air-verse/air` tool) can still false-positive on an added
# line. Catch the first in review; switch to an allowlist if the second bites.

set -euo pipefail

root=$(git rev-parse --show-toplevel)

names=()
for d in "$root"/hosts/*/; do
  n=$(basename "$d")
  [[ ${#n} -ge 3 ]] && names+=("$n")
done
current=$(hostname -s 2> /dev/null || true)
[[ ${#current} -ge 3 ]] && names+=("$current")

pattern='(~|\$HOME|\$\{HOME\}|/Users/[^/[:space:]]+|/home/[^/[:space:]]+)/Code/[^[:space:]]'
if [[ ${#names[@]} -gt 0 ]]; then
  pattern+="|\\b($(
    IFS='|'
    printf '%s' "${names[*]}"
  ))\\b"
fi
pattern+='|^local/state/claude/settings\.json: .*"(autoMode|hooks|env)"[[:space:]]*:'

# Added lines only, each prefixed with its file so a hit is locatable.
# diff-index and not diff: it is git's command for scripts, so display settings
# (diff.noprefix, colour, textconv) do not reach the awk below. The two options
# cover the rest, an external diff driver and a file marked as binary. A git
# failure ends the script here, before the grep whose no-match is a pass.
added=$(git diff-index --cached -U0 --no-ext-diff --text HEAD -- "$@" | awk '
  /^\+\+\+ / { file = substr($0, 7); next }
  /^\+/ { print file ": " substr($0, 2) }
')
hits=$(grep -iE -- "$pattern" <<< "$added" || true)

if [[ -n "$hits" ]]; then
  printf 'Machine-specific values added to the shared tree (move them under hosts/<hostname>/,\n' >&2
  printf 'or for Claude Code keep them in the settings.json of that machine):\n%s\n' "$hits" >&2
  printf 'See .claude/rules/host-specific-config.md.\n' >&2
  exit 1
fi
exit 0
