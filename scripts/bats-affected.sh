#!/usr/bin/env bash
# @description Run the bats test files that changed paths affect
#USAGE about "Select the bats files covering the given changed paths and run them through bats-run.sh"
#USAGE flag "-h --help" help="Show help"
#USAGE flag "--list" help="Print the selected test files instead of running them"
#USAGE arg "[path]..." help="Changed paths, relative to the repository root (the pre-push hook passes them)"
#
# The pre-push hook runs this with the files the pushed commits change, so a
# push pays for the tests it can break rather than the whole suite. Per path:
#
#   - tests/*.bats selects itself;
#   - any other path under tests/ (the common helper, setup_suite.bash) runs
#     the whole suite, since every test loads it;
#   - a file that most scripts source runs the whole suite (the case below);
#   - anything else selects tests/<stem>.bats, plus every test file holding
#     the repo-relative path, the basename as a whole word, or the dfm
#     dispatcher form (local/bin/dfm-install -> "dfm install", which is how
#     tests/dfm.bats reaches it).
#
# A pairing that no name or path reveals can still slip through; CI runs the
# whole suite on every PR. Paths reach only [[ -f ]] and `grep -F -e`, never
# eval. Plain bash 3.2: no associative arrays, no mapfile.

set -euo pipefail

root=$(cd -- "$(dirname -- "$0")/.." && pwd)
cd "$root"

# The help is built from the #USAGE lines above, so it is written once.
usage()
{
  echo "Usage: scripts/bats-affected.sh [-h] [--list] [path]..."
  awk -F'"' '/^#USAGE about/ { print $2 } /^#USAGE (flag|arg)/ { printf "  %-10s %s\n", $2, $4 }' \
    "$root/scripts/bats-affected.sh"
  return 0
}

list=0
paths=()
for arg in ${1+"$@"}; do
  case "$arg" in
    -h | --help)
      usage
      exit 0
      ;;
    --list) list=1 ;;
    *) paths+=("$arg") ;;
  esac
done

selection=""
add()
{ # <test file>: add once, keeping the order paths named them
  local file="$1"
  case $'\n'"$selection"$'\n' in
    *$'\n'"$file"$'\n'*) ;;
    *) selection="$selection${selection:+$'\n'}$file" ;;
  esac
  return 0
}

full=""
for p in ${paths[@]+"${paths[@]}"}; do
  case "$p" in
    tests/*.bats)
      [[ -f "$p" ]] && add "$p"
      continue
      ;;
    tests/* | config/lib.sh | config/shared.sh | config/exports | config/alias | \
      local/bin/msgr | local/bin/dfm-lib | config/theme/_lib.sh | .claude/hooks/lib/* | \
      scripts/bats-run.sh | scripts/bats-affected.sh)
      full="$p"
      break
      ;;
    *)
      # Any other path is matched by its name and its path below.
      ;;
  esac
  base=${p##*/}
  stem=${base%.*}
  [[ -f "tests/$stem.bats" ]] && add "tests/$stem.bats"
  patterns=(-e "$p")
  if [[ $base == dfm-* ]]; then
    patterns+=(-e "dfm ${base#dfm-}")
  fi
  while IFS= read -r t; do
    add "$t"
  done < <(
    grep -lF "${patterns[@]}" tests/*.bats || true
    grep -lFw -e "$base" tests/*.bats || true
  )
done

if [[ -n "$full" ]]; then
  echo "bats-affected: $full is shared, running the whole suite" >&2
  if ((list)); then
    echo "tests/"
    exit 0
  fi
  exec "$root/scripts/bats-run.sh"
fi

if [[ -z "$selection" ]]; then
  echo "bats-affected: no bats test covers: ${paths[*]-}" >&2
  exit 0
fi

if ((list)); then
  printf '%s\n' "$selection"
  exit 0
fi

files=()
while IFS= read -r t; do
  files+=("$t")
done <<< "$selection"
echo "bats-affected: running ${#files[@]} test file(s): ${files[*]}" >&2
exec "$root/scripts/bats-run.sh" "${files[@]}"
