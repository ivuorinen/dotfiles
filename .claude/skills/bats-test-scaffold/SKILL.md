---
name: bats-test-scaffold
description: >-
  Scaffold a bats test file in tests/<script>.bats matching a script
  in local/bin/<script>. Use when adding tests for an existing
  script that lacks coverage.
user-invocable: true
allowed-tools: Bash, Read, Write, Edit
---

Scaffolds `tests/<script>.bats` for a script under `local/bin/<script>`.
The convention in this repo (per `docs/audit/arch-profile.md` rule 6
and `.claude/rules/local-bin-scripts.md`) is one bats file per script,
named after the script.

## Inputs

- `<script>` — basename of the file under `local/bin/` (no extension
  if the script has none; include extension if it does, e.g.
  `x-compare-versions.py`)

## Process

1. If `local/bin/<script>` exists, read its first 30 lines to extract:
    - shebang (`/usr/bin/env bash` vs `/bin/sh` vs `python3` etc.)
    - `# @description` tag if present (`dfm scripts` uses it)
    - first `usage()` / `--help` block, to seed `@test` cases

    When the test comes first (TDD), the script does not exist yet:
    take the shebang and interface from the planned script instead.

2. Reject if `tests/<script>.bats` already exists. Suggest editing
    the existing file instead.

3. Write the new file with this template (bash example — adapt
    the `bash …` line for python/sh as needed):

```bash
#!/usr/bin/env bats
# Tests for local/bin/<script>.

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
}

@test "<script>: prints usage on --help" {
  run bash local/bin/<script> --help
  assert_success
  assert_output --regexp '[Uu]sage'
}

@test "<script>: exits non-zero on missing required argument" {
  run bash local/bin/<script>
  assert_failure
}
```

The tag is `bin` for a `local/bin/` helper, `dfm` for `dfm*` and `theme`
for the theme and palette helpers; the table in
`.claude/rules/run-tests-before-push.md` lists them all.

For `/bin/sh` POSIX scripts, replace `bash local/bin/...` with
`sh local/bin/...`. For Python scripts, use `python3 local/bin/...`.
A script with no required argument gets a test of its other failure
mode in place of the missing-argument test.

4. Print the path of the new file and run `bats tests/<script>.bats`
    once to confirm the scaffold runs cleanly (the placeholder
    assertions may fail — that's fine, they prompt the user to
    adapt).

## Conventions enforced

- Use bare `bats` from PATH (mise) — never `./node_modules/.bin/bats`.
  This matches the repo's standard test invocation.
- `setup()` starts with `load 'test_helper/common'` and
  `common_setup`: each test gets its own `HOME` and XDG directories,
  stdin from `/dev/null`, the repo as working directory, and the
  bats-support, bats-assert and bats-file assertions. Fixtures go
  under `$BATS_TEST_TMPDIR`, which bats removes, so no `teardown()`
  is needed for them.
- A `# bats file_tags=` line names the area. The `bats-conventions`
  pre-commit hook rejects a file missing it or `common_setup`.
- At minimum: one `--help` test and one error-path test. Real
  behaviour assertions go in subsequent `@test` blocks added by
  the user.

## Verification

After scaffolding, the user should:

1. Replace the placeholder `@test` blocks with real behaviour
    assertions.
2. Run `bats tests/<script>.bats` and fix the script or the test until
    every case passes. The run at scaffold time checked the placeholders,
    not these assertions, and `.claude/rules/run-tests-before-push.md`
    asks for this run before each commit.
3. Run `scripts/bats-affected.sh --list local/bin/<script>` to confirm
    the pre-push hook picks the new file.
4. Commit the scaffold + behaviour tests together.
