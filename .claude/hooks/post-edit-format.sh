#!/usr/bin/env bash
# Post-edit formatter: auto-format file based on extension.
# Receives tool output JSON on stdin. Every file the call targets is
# formatted: one under Claude Code, each patched file under Copilot CLI
# (lib/host.sh).

# shellcheck source=lib/host.sh
source "${BASH_SOURCE[0]%/*}/lib/host.sh"

fps=$(hook_target_paths) || exit 0

while IFS= read -r fp; do
  [[ -f "$fp" ]] || continue
  case "$fp" in
    *.sh | */bin/*)
      # Anchor the shebang match to bash/sh interpreters so zsh/fish/python
      # scripts in */bin/* do not get shfmt'd. shfmt does not support zsh
      # and would mangle (( )) expansion forms and glob qualifiers.
      head -1 "$fp" | grep -qE '^#!.*(/|env )(bash|sh)( |$)' \
        && command -v shfmt > /dev/null \
        && shfmt -i 2 -bn -ci -sr -fn -w "$fp"
      ;;
    *.fish)
      command -v fish_indent > /dev/null && fish_indent -w "$fp"
      ;;
    *.lua)
      command -v stylua > /dev/null && stylua "$fp"
      ;;
    *.md)
      command -v biome > /dev/null && biome format --write "$fp" 2> /dev/null
      command -v markdown-table-formatter > /dev/null \
        && markdown-table-formatter "$fp" 2> /dev/null
      ;;
    *.yml | *.yaml)
      command -v prettier > /dev/null && prettier --write "$fp" 2> /dev/null
      ;;
    *) ;;
  esac
done <<< "$fps"

exit 0
