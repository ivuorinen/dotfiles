#!/usr/bin/env bash
# Post-edit: warn when formatter/linter configs are changed,
# since they affect the entire repo's code style.

# shellcheck source=lib/host.sh
source "${BASH_SOURCE[0]%/*}/lib/host.sh"

fps=$(hook_target_paths) || exit 0

notes=""
while IFS= read -r fp; do
  [[ -f "$fp" ]] || continue
  case "$(basename "$fp")" in
    .editorconfig | biome.json | .prettierrc.json | .shellcheckrc | stylua.toml | .yamllint.yml)
      notes+="NOTE: Formatter/linter config changed ($fp)."$'\n'
      notes+="Run 'prek run --all-files' to verify consistency."$'\n'
      ;;
    *) ;;
  esac
done <<< "$fps"

[[ -n "$notes" ]] && hook_report 0 "$notes"

exit 0
