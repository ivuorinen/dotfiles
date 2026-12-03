#!/usr/bin/env bash
# Run the bats tests: all of them, or what the arguments select
# (`mise run test -- --filter-tags dfm`).

set -euo pipefail

if command -v bats > /dev/null; then
  # bats-run.sh ends the run with a list of every failing test (file:line).
  # Given no test path it runs tests/, the same run CI makes.
  # ${1+"$@"}: bash before 4.4 calls an empty "$@" unbound under set -u.
  "$(dirname -- "$0")/scripts/bats-run.sh" ${1+"$@"}
else
  echo "bats not installed. Run 'mise install' first." >&2
  exit 1
fi
