# Commands

Quick reference for common workflows. Most commands are also
discoverable via `dfm help` and the mise file tasks in `.mise/tasks/`
(`mise tasks` lists them).

## Setup

```bash
mise install   # Install the pinned toolchain (required before lint/test)
```

## Linting

```bash
mise run lint              # Runs all nine lint-* steps below, in order
mise run lint-biome        # Biome only
mise run lint-prettier     # Prettier (YAML) check only
mise run lint-ec           # EditorConfig checker only
mise run lint-md-table     # Markdown table formatting check
mise run lint-markdownlint # markdownlint (honors .markdownlintignore)
mise run lint-v8r          # JSON Schema validation of schema-backed configs
mise run lint-usage        # usage lint for scripts/ and local/bin/
mise run lint-bandit       # Python SAST (config in [tool.bandit], pyproject.toml)
mise run lint-exclusions   # Third-party exclusion lists agree across gates (scripts/check-exclusion-drift.py)
mise run fix               # Autofix everything (biome + prettier + markdownlint + md-table); alias: lint-fix
mise run fix-markdownlint  # Auto-fix markdownlint issues (honors .markdownlintignore)
mise run fix-md-table      # Auto-fix markdown tables
```

## Formatting

```bash
mise run fix-biome     # Autofix with biome (JS/TS/JSON/MD)
mise run fix-prettier  # Autofix with prettier (YAML); alias: format-yaml
mise run format        # Format with biome
```

## Testing

```bash
mise run test                          # Run all tests (bash test-all.sh)
mise run test -- --filter-tags dfm     # Run one area (tag) of the suite
scripts/bats-run.sh                    # Run the suite as CI does; ends with a
                                       # file:line list of every failing test
scripts/bats-run.sh --filter-tags theme --filter-tags shell  # theme OR shell
scripts/bats-run.sh -j 1 tests/x-hr.bats   # Serial run of one file
scripts/bats-affected.sh --list local/bin/dfm-install  # Test files the
                                       # pre-push hook picks for those paths
bats tests/dfm.bats                    # Run a single test file (bats from PATH, via mise)
```

`scripts/bats-run.sh` adds the repo's `tests/` when no argument names a test
path, and runs bats with `--jobs <online CPUs>` through rush (pinned in
`.mise/config.toml`) unless the arguments carry `-j`/`--jobs`; without rush on
PATH the run is serial. `--filter-tags A,B` runs the tests tagged both (a
file's tags apply to every test in it), and repeating the flag ORs the lists.
The tags and the test-writing conventions are in
`.claude/rules/run-tests-before-push.md`.

## Shell / Lua

```bash
shellcheck <script>     # Lint shell scripts
stylua config/nvim/     # Format neovim Lua files
```

## Pre-commit

```bash
prek run --all-files
```

## Tooling maintenance

```bash
biome migrate --write   # Update biome schema version (mise-pinned biome)
```
