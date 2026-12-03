# Plan: Faster, isolated bats suite

Date: 2026-12-02
Branch: `chore/faster-tests`, the bottom of a four-PR stack
Worktree: `.claude/worktrees/faster-tests`
Status: revision 3 — approved for implementation on 2026-12-02

## Goal

Make the bats suite cheap to run locally: every test hermetic (own `HOME`, temp dir, stdin, working directory and
git environment), the suite run in parallel, and the pre-push hook running only the test files the pushed changes
affect, while CI keeps running everything. Along the way: adopt the bats-assert, bats-file and bats-support
helpers and `# bats file_tags=`, remove `git-dirty-sh` and its tests, and fix the six failing tests. Deliver it
as a stack of pull requests that each stay under CodeRabbit's 100-file limit.

## Decisions made (2026-12-02)

1. CI keeps running the full suite on every PR and every push to `main`.
2. rush is the parallel engine.
3. No bats-all. The three helper libraries are pinned one by one, in the repo's own `.mise/config.toml` only:
    `npm:bats-assert` 2.2.4 (which has the stderr assertions), `npm:bats-support` 0.3.0, and bats-file 0.4.0 from
    its GitHub source archive through mise's `http:` backend. Your uncommitted global
    `"npm:@hyperupcall/bats-all" = "latest"` line is dropped, so `config/mise/config.toml` stays unchanged.
4. The stale, untracked `config/fish/completions/git-dirty.fish` is deleted locally. Done.
5. The work happens in a git worktree, and ships as a `gh stack` of PRs sized for CodeRabbit.
6. `tests.yml` and `linters.yml` drop `branches: [main]` from their `pull_request` triggers, so every stacked PR
    runs CI against its own base.
7. The leftover `conda:git` installs are removed from this machine (task 0). They came from the
    ivuorinen/git-dirty project, which you will move later.

## Scope & constraints

Touches `tests/**`, `scripts/bats-run.sh`, a new `scripts/bats-affected.sh`, `test-all.sh`,
`.pre-commit-config.yaml`, `.mise/config.toml`, `.github/workflows/tests.yml`, `.github/workflows/linters.yml`,
the docs, rules and skills in task 12, `local/bin/README.md` and `.claude/skills/new-script/SKILL.md`. Removes
`local/bin/git-dirty-sh`, `local/bin/git-dirty-sh.md` and `tests/git-dirty.bats`.

Must not change:

- the behaviour of any script under test (the removal aside);
- CI's full-suite gate on every PR into `main` and every push to `main`;
- the job names `Bats (ubuntu-latest)`, `Bats (macos-latest)` and `Lint (mise run lint)` (the ruleset requires
  the last one by name);
- vendored files, and the policy tier in `.claude/hooks/lib/bash-policy.sh`.

Conventions that bind every task:

- Conventional Commits (`.claude/rules/commit-format.md`).
- Commits only through `git-hunk`. `gh stack add -Am` stages with `git add -A`, so it is never used: branches are
  created with `git switch -c`, committed with `git-hunk`, and adopted with `gh stack init <branches>`.
- `.editorconfig`, shellcheck and shfmt, and a `#USAGE` spec on every `scripts/*.sh`.
- The context-mode sandbox runs in the main checkout, so every sandbox command starts with
  `cd /home/ivuorinen/.dotfiles/.claude/worktrees/faster-tests`.

## What the investigation established

- **Size.** 117 test files and 1452 `@test`s. `tests/git-dirty.bats` (27 tests) was the slowest file, at 25 s.
  Task 1 records the measured baseline.
- **Isolation today.**
    - 83 files never override `HOME`.
    - 79 files make their own `mktemp -d` dir and clean it up in `teardown()`. Only 25 use `BATS_TEST_TMPDIR`.
    - `x-help.bats` and `x-path.bats` write to the run-wide `BATS_TMPDIR`, `x-path.bats` under the fixed name
      `$BATS_TMPDIR/dir`, which collides when tests run in parallel.
    - No file loads a helper library, and no file has tags.
    - Six files repeat `unset COPILOT_PROJECT_DIR COPILOT_HOOK_DIR`, and many export `DOTFILES="$PWD"`.
- **Local failures (`theme-mode.bats:27`, `x-palette-probe.bats:29,35`).** The tests assume `run` gives the
  script `/dev/null` on stdin. Bats inherits the caller's stdin, so in a terminal `[[ -t 0 ]]` is true and the
  scripts probe the terminal.
    - Reproduced: `script -qec 'bats tests/theme-mode.bats tests/x-palette-probe.bats' /dev/null` fails tests 5
      and 6.
    - The same files with `< /dev/null` pass 7/7.
    - The run also writes OSC queries into the invoking terminal.
- **CI failures (`claude-hooks-misc.bats:174`, `post-tool-context-mode-check.bats:37`,
  `pre-ctx-write-guard.bats:52`, run 46819242653, ubuntu only).** Under Copilot the hooks exit before reading
  stdin. The test's `jq … | bash "$HOOK"` then writes to a closed pipe. The ubuntu runner ignores SIGPIPE, so
  `jq` prints `writing output failed: Broken pipe` into `$output`.
    - Reproduced with `trap '' PIPE`: 19 of 20 runs fail.
    - Fed through a here-string, the same input prints nothing.
- **Parallelism.** bats 1.14.0 runs `--jobs` through GNU parallel or shenwei356/rush (`--parallel-binary-name`,
  `BATS_PARALLEL_BINARY_NAME`). rush is in the mise registry as `aqua:shenwei356/rush` (latest 0.11.1).
- **The helper libraries.** I read the full bats-assert README.
    - The stderr assertions (`assert_stderr`, `refute_stderr`, `assert_stderr_line`, `refute_stderr_line`)
      arrived in bats-assert 2.2.0. They are defined inside `src/assert_output.bash`, `src/refute_output.bash`,
      `src/assert_line.bash` and `src/refute_line.bash` (checked in the published 2.1.0, 2.2.0 and 2.2.4
      packages).
    - bats-all 5.3.1 is the newest bats-all release. It bundles bats-assert **2.1.0**, bats-file 0.2.0 and
      bats-support 0.3.0, and none of the four stderr functions exist in the bundle.
    - npm has bats-assert 2.2.4 (peer dependency `bats-support ^0.3`) and bats-support 0.3.0.
    - npm's `bats-file` is a `0.0.1-security` placeholder, the name npm leaves after removing a malicious package.
      bats-file's GitHub releases (v0.4.0) have no assets, and mise's `github:` backend installs only release
      assets unless every platform gets its own `url`. mise's `http:` backend takes one URL template, so it
      installs bats-file from `https://github.com/bats-core/bats-file/archive/refs/tags/v{{ version }}.tar.gz`.
      Renovate's mise manager does not support the `http:` backend (its readme lists the supported ones), so
      that pin is bumped by hand, and a comment beside it says so.
    - README points the migration has to respect:
        - an expected value that starts with `-` needs `--` before it (`assert_output -- '-p'`);
        - `assert`/`refute` take simple commands only, not `[[ ]]`;
        - `assert_line --index` uses bats' `lines` array, which drops empty lines, the same as today's
          `${lines[N]}` checks;
        - the stderr assertions require `run --separate-stderr`; without it `assert_stderr` always fails and
          `refute_stderr` always passes.
    - `assert_output` with no argument asserts non-empty output. `refute_output` with no argument asserts empty
      output.
- **`setup_suite.bash`.** Verified in a scratch suite: a variable it exports and a variable it unsets both reach
  every test process. `exec </dev/null` inside a test makes `run` see no TTY, even under a pseudo-terminal.
- **mise.** mise finds its data, config, state and cache through `MISE_DATA_DIR`, `MISE_CONFIG_DIR`,
  `MISE_STATE_DIR` and `MISE_CACHE_DIR`, falling back to the `XDG_*` directories. The pinned tools are on `PATH`
  through activation, so a moved `HOME` does not stop them running. Measured during task 4: exporting the real
  directories made mise trust and load the repo and global config inside tests that call it, which cost about
  7–9 s on three files (`theme-family-resolvers`, `x-compare-versions`, `x-load-configs`) and let the machine's
  config leak into tests. The suite exports none of them.
- **prek at `pre-push`.** `files:` plus `pass_filenames: true` hands the hook the files the pushed commits change.
  prek splits the list only at the OS argument limit.
- **Stacked PRs.**
    - `gh stack` (github/gh-stack v0.3.0) sets each PR's base to the branch below it. It supports branches spread
      across worktrees, and adopts existing branches with `gh stack init <branches>`.
    - `tests.yml` and `linters.yml` trigger on `pull_request` with `branches: [main]`, so PRs above the bottom of
      the stack would get no Bats or Lint run until GitHub retargets them to `main`.
    - CodeRabbit's `reviews.auto_review.base_branches` defaults to `[]` (default branch only), and the central
      `ivuorinen/coderabbit/coderabbit.yaml` sets only `drafts: true`. PRs above the bottom therefore get no
      automatic review. A manual `@coderabbitai review` works on any PR (CodeRabbit command docs).
    - `graphify-out/` is untracked, so refreshing the graph never adds files to a PR.

## Delivery: the PR stack

All four branches live in the one worktree, each created from the one below with `git switch -c`. Each PR has to
pass on its own base.

| PR | Branch                           | Base                             | Content            | Files |
|----|----------------------------------|----------------------------------|--------------------|-------|
| 1  | `chore/faster-tests`             | `main`                           | tasks 2–6          | ~25   |
| 2  | `chore/faster-tests-migrate`     | `chore/faster-tests`             | task 7: five areas | 53    |
| 3  | `chore/faster-tests-migrate-bin` | `chore/faster-tests-migrate`     | task 8: bin        | ~63   |
| 4  | `chore/faster-tests-runner`      | `chore/faster-tests-migrate-bin` | tasks 9–12         | ~15   |

PR 1 also fixes the red ubuntu Bats job on `main`.

Submitting: `gh stack init chore/faster-tests chore/faster-tests-migrate chore/faster-tests-migrate-bin
chore/faster-tests-runner`, then `gh stack submit`. That is the point where the work leaves this machine, and it
happens only after every task's local verification has passed.

Reviews: PR 1 targets `main` and is auto-reviewed. PRs 2–4 get `@coderabbitai review`, one at a time, following
the rate-limit handling in your global instructions.

Merging is yours. GitHub retargets each upper PR to `main` once the PR below it merges.

## Tasks

### Before PR 1 — this machine only (nothing committed)

0. **Remove the stale `git` shim.** Measured during the baseline:
    - Every `git` call costs about 1.2 s here, against 1 ms for `/usr/bin/git`.
    - The cause: two leftover `conda:git` installs (2.39.2 and 2.56.0) that no mise config references make mise
      keep a `git` shim. The shims directory comes before `/usr/bin` on `PATH`, and since no active tool provides
      `git`, every call pays a full mise start-up before falling through to the system binary.
    - This hits every git call in the tests, the hooks and your interactive shells. `git-dirty.bats` ran at about
      39 s per test, and `git-update-dirs.bats` at about 20 s.
    - 68 commands resolve to a shim from this directory. Of those, the suite calls `git` (26 files) and `scalar`
      (2 files), both from `conda:git`, plus `bundle`, `ruby`, `checkov` and `codacy` once or twice each. Those
      four belong to tools that are configured but not active here, so they are left alone.
    - Change: `mise uninstall --all conda:git`, then `mise reshim`. It is reversible with `mise install
      conda:git@<version>`.
    - Verify: `command -v git` prints `/usr/bin/git`, and a `git --version` loop measures about 1 ms per call.
    - Also worth checking on the Mac: `ls -l ~/.local/share/mise/shims/git`.

### PR 1 — `chore/faster-tests` (base `main`)

1. **Record the baseline.**
    - Files: none. The numbers go into the PR description.
    - Change: time `scripts/bats-run.sh --timing tests/` in the worktree, before any other change, and list the
      slowest files.
    - Verify: both numbers are recorded (see "Baseline" below).

2. **Remove `git-dirty-sh` and its tests.**
    - Files:
        - delete `local/bin/git-dirty-sh`, `local/bin/git-dirty-sh.md` and `tests/git-dirty.bats`;
        - `local/bin/README.md:9`: drop the `git-dirty (based on git-extra-tools)` line;
        - `.claude/skills/new-script/SKILL.md:67`: make the naming example `git-fsck-dirs`.
    - Local leftovers, in the main checkout, where generated files live (untracked, so not part of any commit):
      after PR 1 merges, run `scripts/install-completions.sh` there, then delete any remaining `git-dirty-sh`
      completion, markdown or man page. Until then `main` still carries the script, so they are current there.
    - Verify:
        - `git grep -n 'git-dirty-sh' -- ':!docs/plans/2026-12-02-faster-tests.md'` matches nothing;
        - `git grep -n 'tests/git-dirty' -- ':!docs/plans/2026-12-02-faster-tests.md'` matches only the historical
          `docs/audit/findings/resolved.jsonl`;
        - `bats --count tests/` reports 1425.
    - Commit: `chore(bin)!: remove git-dirty-sh, superseded by ivuorinen/git-dirty`, with the footer
      `BREAKING CHANGE: git-dirty-sh and its completions and man page are removed; use git-dirty from
      github:ivuorinen/git-dirty`.

3. **Pin the suite's tools, and let stacked PRs run CI.**
    - Files:
        - `.mise/config.toml`: add `"npm:bats-assert" = "2.2.4"`, `"npm:bats-support" = "0.3.0"`,
          `"http:bats-file"` (version 0.4.0, the source-archive URL template and its `checksum`) and
          `rush = "0.11.1"`, in a repo-only block after "What the bats suite needs". `.mise/mise.lock` is
          gitignored (`.gitignore:177`), so the checksum lives in the config entry;
        - `.github/workflows/tests.yml`: add `npm:bats-assert npm:bats-support http:bats-file rush` to
          `install_args`, with a comment line for each. Drop `branches: [main]` from `pull_request`, so every
          stacked PR runs the suite against its own base. `push: branches: [main]` stays;
        - `.github/workflows/linters.yml`: drop `branches: [main]` from `pull_request`, for the same reason.
    - Local only: `git restore config/mise/config.toml` drops your uncommitted global bats-all line.
    - Verify:
        - inside the worktree, `mise where` for each helper prints a directory under which the library's
          `load.bash` exists;
        - `rush --version` prints 0.11.1;
        - `mise exec -- v8r .mise/config.toml` passes, and a scratch config with a wrong bats-file checksum makes
          `mise install` fail;
        - `actionlint` on both workflows, `zizmor`, and `mise run lint` are clean.
    - Commit: `chore(tooling): pin bats helpers and rush, run CI on stacked PRs`.

4. **Add the suite-wide setup and the shared helper.**
    - Files: new `tests/setup_suite.bash`, new `tests/test_helper/common.bash` and new `tests/test-helper.bats`.
    - `setup_suite` runs once per run, before tests move `HOME`:
        - Sources the `load.bash` of `bats-support`, then `bats-assert`, then `bats-file`, each found with
          `mise where`, and saves the functions they define to `$BATS_RUN_TMPDIR/bats-helpers.bash`. Loading
          them per test cost about 40 ms each time: bats-assert's `load.bash` finds its twelve files through
          `$(dirname …)` forks. If a library's `load.bash` is missing, it aborts with `bats helpers not
          installed: run mise install`.
        - Exports `UV_CACHE_DIR` from `uv cache dir`, so uv does not download into each test's empty cache. No
          `MISE_*_DIR` (see "mise" above). A migrated file that needs a working mise exports them itself.
        - Unsets `GIT_DIR`, `GIT_INDEX_FILE`, `GIT_WORK_TREE`, `GIT_OBJECT_DIRECTORY`, `GIT_COMMON_DIR` and
          `GIT_PREFIX`.
    - `common_setup` runs per test, called first from each file's `setup()`:
        - sources `$BATS_RUN_TMPDIR/bats-helpers.bash`;
        - `exec </dev/null`;
        - `cd` to the repo root;
        - `export DOTFILES=<repo root>`, so a worktree run never sources the main checkout;
        - `HOME=$BATS_TEST_TMPDIR/home`, with `XDG_CONFIG_HOME`, `XDG_STATE_HOME`, `XDG_CACHE_HOME` and
          `XDG_DATA_HOME` beneath it;
        - `unset COPILOT_PROJECT_DIR COPILOT_HOOK_DIR`;
        - a fixed test identity in `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME` and
          `GIT_COMMITTER_EMAIL`.
    - Verify:
        - `tests/test-helper.bats` asserts each guarantee: `HOME` is under `BATS_TEST_TMPDIR`; `[ -t 0 ]` is
          false; the working directory and `DOTFILES` are the repo root; `assert_stderr`, `assert_success` and
          `assert_file_exists` are defined; `shfmt --version` (a pinned tool) still runs with the moved `HOME`;
          `UV_CACHE_DIR` points outside the test's temp dir;
        - `GIT_INDEX_FILE=/nonexistent bats tests/test-helper.bats` passes. Its `GIT_INDEX_FILE` check is
          meaningful only when started this way;
        - `script -qec 'bats tests/test-helper.bats' /dev/null` passes;
        - with a helper path pointed at a missing directory, bats exits non-zero and the message names
          `mise install`;
        - shellcheck and shfmt are clean on both `.bash` files.
    - Commit: `test(bats): add suite setup and an isolating common helper`.

5. **Fix the three terminal-dependent failures.**
    - Files: `tests/theme-mode.bats` and `tests/x-palette-probe.bats` adopt `common_setup`. The comments claiming
      "bats run() captures stdin from /dev/null" are replaced with a pointer to `common_setup`.
    - Verify:
        - `script -qec 'bats tests/theme-mode.bats tests/x-palette-probe.bats' /dev/null` passes (today tests 5
          and 6 fail);
        - a plain run passes;
        - a run in the wezterm → tmux → ssh → tmux → herdr chain where the failure was first seen passes. Only
          you can run that one.
    - Commit: `test(theme): give terminal-probe tests a non-terminal stdin`.

6. **Fix the three CI failures (pipe race).**
    - Files: `tests/claude-hooks-misc.bats`, `post-tool-context-mode-check.bats`, `pre-ctx-write-guard.bats`,
      `pre-edit-block.bats`, `pre-bash-route.bats`, `pre-rules-lint.bats` and `protected-paths-parity.bats`.
      Each of the 50 `producer | bash "$HOOK"` sites, mostly inside each file's input helper, becomes
      `bash "$HOOK" <<< "$(producer)"`.
    - Verify:
        - running the no-op tests 20 times under `bash -c 'trap "" PIPE; exec bats -f "no-op" <files>'` passes
          20/20 (today 19/20 fail);
        - the seven files pass in a normal run.
    - Commit: `test(hooks): feed hook input through a here-string, not a pipe`.

### PR 2 — `chore/faster-tests-migrate` (base: PR 1)

7. **Move the `hooks`, `dfm`, `theme`, `shell` and `scripts` areas to the conventions**, one commit per area.
    For each file:
    - Add `# bats file_tags=<area>` below the header comment, using the taxonomy below.
    - `setup()` opens with `load 'test_helper/common'` and `common_setup`. A file without `setup()` gets one.
    - Replace `mktemp -d` directories with `$BATS_TEST_TMPDIR`.
    - Delete `teardown()` bodies that only `rm -rf` or restore per-process state (`cd`, `PATH`): each test runs in
      its own process.
    - Keep the teardowns that kill processes (the theme-watcher daemon, `tmux kill-server`) and the ones that
      restore permissions so bats can delete the directory (`age-wrappers`, `x-organize-audiobooks`).
      `theme-palettes` keeps its short `/tmp/tmx.*` `TMUX_TMPDIR`, with a comment naming the macOS Unix-socket
      path limit.
    - Drop the per-file copies of what `common_setup` now does: the six `unset COPILOT_*` lines,
      `export DOTFILES="$PWD"`, and ad-hoc git identity settings.
    - Rewrite assertions per the mapping below. A scratchpad codemod (never committed) handles the regular
      shapes, only at statement position, never inside `bash -c` strings or heredocs, and adds `--` before an
      expected value that starts with `-`. The rest are edited by hand.
    - Verify, per area:
        - each file's `bats --count` matches its count before the change;
        - the area passes;
        - the area skips the same tests as before the change. bats reports a skip as `ok`, so a probe that
          looked under the moved `HOME` (an installed plugin) turns a test into a skip that the pass count
          never shows. Link what the test needs into the new `HOME` instead;
        - `bats --filter-tags <area> tests/` selects exactly that area's files;
        - mutation spot-check: in three files per area, flip one expected value. That test must fail. Then
          restore it.
    - Commits: `test(<area>): adopt bats helpers, tags and per-test isolation`.

### PR 3 — `chore/faster-tests-migrate-bin` (base: PR 2)

8. **Move the `bin` area (63 files) to the conventions.** Same steps and checks as task 7, plus: replace
    `$BATS_TMPDIR` in `x-help.bats` and `x-path.bats` with `$BATS_TEST_TMPDIR`. One commit.

### PR 4 — `chore/faster-tests-runner` (base: PR 3)

9. **Gate the conventions at commit time.**
    - Files: `.pre-commit-config.yaml` gets a `bats-conventions` hook (`language: system`, `files:
      ^tests/.*\.bats$`). Like the existing `claude-md-length` hook, it fails any file lacking a
      `# bats file_tags=` line or a `common_setup` call.
    - Verify: `prek run bats-conventions --all-files` passes, and a scratch copy with the tag line removed
      fails.
    - Commit: `chore(prek): require file tags and the common helper in bats files`.

10. **Run the suite in parallel.**
    - Files:
        - `scripts/bats-run.sh`:
            - append `tests/` when no argument names an existing path, so `bats-run.sh --filter-tags theme`
              works on its own;
            - when `rush` is on `PATH` and no `-j`/`--jobs` was given, add `--jobs <online CPUs>` with
              `BATS_PARALLEL_BINARY_NAME=rush`, and print one line naming the mode;
            - update the `#USAGE` spec to match;
        - `test-all.sh`: forward `"$@"`, so `mise run test -- --filter-tags dfm` works;
        - `tests/bats-run.bats`: add cases for these changes;
        - any file that needs it after the flake hunt gets `BATS_NO_PARALLELIZE_WITHIN_FILE=true`, with the
          reason.
    - Verify:
        - the new `bats-run.bats` cases pass: a stubbed `rush` adds `--jobs`; `-j 1`, `-j4` and `--jobs=4` leave
          the arguments as given; flags alone get `tests/` appended;
        - the full suite passes five consecutive parallel runs on Linux (the bats docs' advice for finding
          inter-test dependencies);
        - with a deliberately failing scratch test, the closing failure list still names it under `--jobs`;
        - wall time is measured against task 1.
    - Commit: `perf(tests): run bats in parallel through rush`.

11. **Run only the affected tests at pre-push.**
    - Files:
        - new `scripts/bats-affected.sh` (`#USAGE`, `@description`, bash 3.2 safe). It runs the selection
          through `scripts/bats-run.sh`, and with `--list` it only prints the selection;
        - the `bats` hook in `.pre-commit-config.yaml`: entry `mise exec -- scripts/bats-affected.sh`,
          `pass_filenames: true`, `require_serial: true`, no `env -u` (task 4 moved it), and a rewritten
          comment;
        - `.claude/rules/run-tests-before-push.md`, changed in the same commit, so the rule and the hook never
          disagree;
        - new `tests/bats-affected.bats`.
    - Selection, per changed path:
        - a `tests/*.bats` file selects itself;
        - any other path under `tests/` triggers the full suite;
        - a shared file triggers the full suite: `config/lib.sh`, `config/shared.sh`, `config/exports`,
          `config/alias`, `local/bin/msgr`, `local/bin/dfm-lib`, `config/theme/_lib.sh`, `.claude/hooks/lib/*`,
          `scripts/bats-run.sh` and `scripts/bats-affected.sh`;
        - anything else selects `tests/<stem>.bats`, plus every test file containing the repo-relative path, the
          basename as a whole word, or the dispatcher form (`dfm-install` → `dfm install`). Patterns go to
          `grep -F -e`, never through `eval`;
        - if nothing is selected, it prints `no bats test covers: <paths>` and exits 0.
    - Verify:
        - `tests/bats-affected.bats` checks the selection with `--list`, including the historical miss:
          `local/bin/dfm-install` must select `tests/dfm.bats`. Also `config/lib.sh` selects the full suite,
          `tests/x-hr.bats` selects only itself, `local/bin/git-fsck-dirs` selects `tests/git-fsck-dirs.bats`,
          and a path with a space is handled;
        - live: `prek run bats --hook-stage pre-push --from-ref main --to-ref HEAD` runs the expected set.
    - Commit: `perf(prek): run only the bats files a push affects`.

12. **Update docs, rules and templates, then verify the whole stack.**
    - Files:
        - `.claude/rules/run-tests-before-push.md`: the test-writing conventions (`common_setup`,
          `BATS_TEST_TMPDIR`, assertions, the tag taxonomy, how to run one area or the full suite);
        - `docs/commands.md`: the new `bats-run.sh` behaviour, `--filter-tags` examples,
          `bats-affected.sh --list`;
        - `.github/CONTRIBUTING.md`: the bats helpers and rush come from `mise install`; tags;
        - the test template in `.claude/skills/bats-test-scaffold/SKILL.md`, and in
          `.claude/skills/theme-handler-scaffold/SKILL.md` if it carries one.
    - Graph: `graphify update .`, then `scripts/graphify-tests.py`, then `graphify export html`. It is untracked,
      so this adds nothing to any PR.
    - Verify:
        - `mise run lint` is clean (markdownlint, editorconfig, md tables), and the `rules-lint` hook passes;
        - the full suite passes serially and in parallel;
        - isolation proof: a run with an outer throwaway `HOME` (and the `MISE_*` directories pointed at the real
          ones) leaves that `HOME` empty;
        - `git status --porcelain` is identical before and after the run;
        - `script -qec 'scripts/bats-run.sh' /dev/null` passes;
        - the PR description carries a baseline-versus-after timing table;
        - CI passes on both operating systems for every PR in the stack.
    - Commit: `docs(tests): document the isolated, tagged bats conventions`.

### Baseline

Measured on this Linux machine, in the worktree, on 2026-12-02, with `scripts/bats-run.sh --timing tests/` on the
unchanged suite.

Before task 0, with the stale `git` shim in place, a `git` call cost 1191 ms (against 4 ms after). A run stopped
after 600 s had passed 347 tests. `git-dirty.bats` took about 39 s per test, and `git-update-dirs.bats` about
20 s.

After task 0 (the baseline the PRs compare against):

- 1452 tests, 1452 passed, none failed.
- 246 s wall time, run serially. The per-test times add up to 192 s, so about 54 s goes to bats' own work per
  file and per test outside the timed test bodies.
- The slowest files:

  | File                                | Time   |
  |-------------------------------------|--------|
  | `tests/pre-bash-route.bats`         | 27.8 s |
  | `tests/theme-family-resolvers.bats` | 17.8 s |
  | `tests/theme-actor.bats`            | 12.9 s |
  | `tests/pre-ctx-write-guard.bats`    | 10.2 s |
  | `tests/git-dirty.bats`              | 10.0 s |
  | `tests/x-ssh-audit.bats`            | 7.1 s  |

### file_tags taxonomy

Tag by where the code under test lives. A file covering two areas carries both tags (`dfm-theme.bats`:
`dfm,theme`). Tasks 7 and 8 assign each file by this rule, and the PRs list the result.

| Tag       | Code under test                                                     | Files |
|-----------|---------------------------------------------------------------------|-------|
| `dfm`     | `local/bin/dfm*`                                                    | 10    |
| `theme`   | `config/theme/**` and the theme and palette helpers in `local/bin/` | 10    |
| `hooks`   | `.claude/hooks/**`, agent statusline and extension code             | 11    |
| `shell`   | `config/{lib.sh,shared.sh,exports,alias}`, `base/*`, shell init     | 7     |
| `scripts` | `scripts/**`, `./install`, the suite's own runners and helper       | 15    |
| `bin`     | every other `local/bin/*` helper                                    | 63    |

### Assertion mapping

| Before                                               | After                                  |
|------------------------------------------------------|----------------------------------------|
| `[ "$status" -eq 0 ]`                                | `assert_success`                       |
| `[ "$status" -eq N ]` (N ≠ 0)                        | `assert_failure N`                     |
| `[ "$status" -ne 0 ]`                                | `assert_failure`                       |
| `[ "$output" = "X" ]`, `[[ "$output" == "X" ]]`      | `assert_output "X"`                    |
| `[ -z "$output" ]`                                   | `refute_output`                        |
| `[ -n "$output" ]`                                   | `assert_output`                        |
| `[[ "$output" == *"X"* ]]` (a single quoted literal) | `assert_output --partial "X"`          |
| `[[ "$output" != *"X"* ]]`                           | `refute_output --partial "X"`          |
| `[[ "$output" =~ R ]]`                               | `assert_output --regexp R`             |
| `[ "${lines[N]}" = "X" ]`                            | `assert_line --index N "X"`            |
| `[[ "$stderr" == *"X"* ]]`                           | `assert_stderr --partial "X"`          |
| `[[ "$stderr" != *"X"* ]]`                           | `refute_stderr --partial "X"`          |
| `[ -z "$stderr" ]`                                   | `refute_stderr`                        |
| `[ -f P ]`                                           | `assert_file_exists P`                 |
| `[ -d P ]`                                           | `assert_dir_exists P`                  |
| `[ -x P ]`                                           | `assert_file_executable P`             |
| `[ -s P ]`                                           | `assert_file_not_empty P`              |
| `[ ! -e P ]`                                         | `assert_not_exists P`                  |
| `[ ! -f P ]`                                         | `assert_file_not_exists P`             |
| `[ "$(cmd)" -eq N ]` and other value comparisons     | `assert_equal "$(cmd)" N`              |
| an expected value starting with `-`                  | the same assertion with `--` before it |
| `run -N` (347)                                       | unchanged: already a bats-native check |

The stderr rows apply only where the test's `run` uses `--separate-stderr`. Six files hold the 22 existing
`$stderr` references, and each of those files uses the flag, but not necessarily in every test (`install.bats`
has three references and two flagged runs). The codemod therefore converts a `$stderr` check only when its own
test's `run` carries the flag, and leaves any other for a hand decision.

## Adversarial hardening

- **complexity**
    - Examined the pre-push selection against parallelism alone. With `--jobs` the full suite may already take
      about a minute, so selection must earn its place. It is kept because you asked for it, and bounded to one
      script with an explicit full-suite list, backed by CI's full run.
    - Rejected three ways to select tests:
        - graphify test edges: a snapshot, and five test files resolve to no node;
        - a directory-to-tag map: a second list that has to agree with the code;
        - detecting which files are `source`d: regex edge cases to maintain.
    - Helper source: three separate pins instead of bats-all, whose newest release bundles a bats-assert without
      the stderr assertions. For bats-file, chose the one-line `http:` pin over a `github:` pin that would need a
      `url` per platform; the cost is a hand-bumped pin.
    - Stack size: four PRs rather than one per area (seven), since every review draws on the shared CodeRabbit
      budget. Each stays well under 100 files.
    - Removed:
        - about 70 rm-only teardowns, through `BATS_TEST_TMPDIR`;
        - the six `unset COPILOT_*` copies;
        - the per-file `DOTFILES` exports;
        - the hook entry's `env -u` list, moved into the one place every run passes through.
    - Rejected:
        - `slow` and `tty` test tags: nothing would consume them;
        - opt-in, per-file isolation: it would leave 83 files unisolated;
        - redirecting `TMPDIR`: Unix-socket path limits on macOS;
        - a `teardown_suite` check of `git status`: false failures while files are edited during async-bats runs;
        - a central CodeRabbit `base_branches: [".*"]`: it would change review scope for every repository.
- **review**
    - Examined the edge cases each task has to handle:
        - files that set their own `HOME` (34) do so after `common_setup`, so their value wins;
        - `-j` arrives as `-j4`, `-j 4` and `--jobs=4`;
        - a flag value can look like a path (accepted; tag names are not repo paths);
        - a deleted or renamed path in a push;
        - one-letter script stems (`t`, `o`) over-select, which errs safe;
        - paths with spaces are kept in quoted arrays;
        - an empty selection exits 0 with a message;
        - the helper snapshot holds the libraries' functions and none of bats's own, which it would replace;
        - expected values starting with `-` get `--`.
    - Added the cases to `bats-run.bats` and `bats-affected.bats`.
- **security**
    - The new boundary is pushed file paths flowing into `bats-affected.sh`. Their author is the repo's own
      committer. They reach only `grep -F -e` and `[[ -f ]]`: no `eval`, no unquoted expansion.
    - Supply chain:
        - bats-assert and bats-support (npm), bats-file (an `https://` GitHub source archive) and rush (aqua)
          are pinned exactly. The archive's `sha256` checksum is in the committed config entry, since
          `.mise/mise.lock` is not committed;
        - the `npm:` backend is the route `.claude/rules/no-npm.md` sanctions;
        - `npm:bats-file` must never be added: on npm that name is a security placeholder for a removed
          malicious package.
    - The git-environment scrub runs inside the test runner. It skips no hook; the pre-push entry does the same
      scrub today.
    - Widening the workflows' `pull_request` triggers grants nothing new. `tests.yml` keeps `contents: read`.
      `linters.yml`'s PR Lint job holds `issues`, `pull-requests` and `statuses: write`, which a same-repo PR
      into `main` already gets. A stacked PR is a same-repo PR too, and a fork PR still gets a read-only token
      whatever its base.
- **errors / leaks**
    - A failing `setup_suite` makes bats exit non-zero, and `bats-run.sh` already reports "no TAP report
      written". Task 4 tests that path.
    - `BATS_TEST_TMPDIR` is removed by bats. The permission-restoring teardowns stay, so that removal cannot
      fail.
    - Background processes (the theme-watcher daemon, tmux servers) keep their kill teardowns: under `--jobs`,
      a process holding a bats descriptor stalls the run, the gotcha `theme-actor.bats:271` already records.
    - Without rush, the run is serial.
- **migrations**: not applicable. No schema or stored data changes.
- **concurrency**
    - `--jobs` adds concurrent tests. Shared state found:
        - `x-path.bats`'s fixed `$BATS_TMPDIR/dir`: fixed in task 8;
        - tmux servers: each test has its own `TMUX_TMPDIR`;
        - the uv cache: uv locks its cache;
        - the mise directories: not shared, each test's `HOME` gives mise its own;
        - the repo working tree: task 12 proves it stays untouched.
    - The timing-sensitive files (`theme-actor` with its 5 s budget, `theme-watcher`, `x-until-success`,
      `x-multi-ping`) are what the five-run flake hunt targets. They get serialized within the file or fixed;
      they are never retried.
    - The stack: the four branches share one worktree, so only one is checked out at a time. gh stack's
      `rebase` and `sync` act on that worktree only while it is clean.
- **contract**
    - `git-dirty-sh` is removed: a breaking change, marked with `!` and a footer.
    - `bats-run.sh` gains path defaulting and automatic `--jobs`. Existing invocations behave the same apart
      from output order under `--jobs`.
    - The pre-push hook moves from the full suite to the affected tests, and the rule changes with it.
    - `mise run test` forwards its arguments.
    - Tests and Linters now run on PRs into any branch, not only `main`.
    - The repo has no version file. The changelog section follows from the commit types.
- **arch**
    - `tests/test_helper/` and `tests/setup_suite.bash` are bats' own conventions.
    - `scripts/bats-affected.sh` follows the `scripts/*.sh` pattern (`#USAGE`, shellcheck, shfmt), and the
      existing `usage-lint` hook covers it.
    - Test files keep the one-file-per-script layout (`.claude/rules/local-bin-scripts.md`).
- **perf**
    - `common_setup` loads three libraries per test. Task 12 measures the cost, and if it adds more than 10 % to
      serial wall time, bats-file gets loaded only by the files that use it.
    - The selection runs one `grep -F` per changed path over 116 files.
    - The `HOME` tree is one `mkdir -p` per test.
- **tests**
    - Each verification is a behaviour check, never a tautology:
        - the pseudo-terminal repro for the TTY fix;
        - the SIGPIPE-ignored repro for the CI fix;
        - mutation spot-checks for the codemod;
        - the historical `dfm-install` → `dfm.bats` pairing in the selection tests;
        - the outer-`HOME` isolation proof;
        - five parallel runs.
    - The stderr conversions keep `run --separate-stderr`, without which `refute_stderr` passes vacuously. The
      codemod refuses a stderr conversion in a test whose `run` lacks the flag.
    - `test-helper.bats`'s `GIT_INDEX_FILE` check passes trivially in a normal run, so task 4 runs it with the
      variable set.
- **config**
    - New test-time variables are set in one documented place (`common_setup` and `setup_suite`).
    - The new pins go into `.mise/config.toml` only. Renovate tracks the npm and aqua ones.
    - CI's `install_args` grows by four.
- **observability**: `bats-run.sh` prints its parallel mode. `bats-affected.sh` prints the selected files, or
  the path that triggered the full suite, so a push log shows what ran and why.
- **privacy / a11y / i18n**: not applicable. No personal data, user interface or locale is involved.

## Rollback / abort

Every task is its own commit, and every PR is its own layer. Reverting in reverse order undoes the work cleanly:

- dropping PR 4 restores serial runs and the full suite at pre-push;
- PRs 2 and 3 depend on PR 1's helper, so they revert with it or before it.

Nothing is pushed until the whole stack is green locally. CI on each PR is the last gate.

Abort and ask, rather than work around, if any of these happens:

- CI cannot resolve the npm pins through mise's npm backend;
- rush cannot drive bats with `--report-formatter tap`, so the closing failure list would be lost;
- `gh stack submit` cannot adopt the four branches without staging through `git add -A`.

## Open questions & accepted risks

- **The bats-file pin is not tracked by Renovate**, which does not support mise's `http:` backend. bats-file's
  last two releases were 2019 and 2023.
- **CodeRabbit on PRs 2–4.** They get a manual `@coderabbitai review` each, rather than a change to the central
  configuration that every repository shares.
- **The selection can miss a pairing no name or path reveals.** Such a failure shows up in CI after the push,
  not before it. `scripts/bats-run.sh` still runs everything locally on demand.
- **Changes to `.mise/config.toml` do not trigger tests at push**, since it is outside the hook's `files:`
  filter (unchanged). CI covers a bats or helper bump.
- **The uv cache is shared, not isolated.** Moving it makes uv download dependencies inside tests. mise is
  isolated instead: inside a test it sees the moved `HOME`, so a shim for a tool that is not activated fails
  there, and a test that needs a working mise has to export the `MISE_*_DIR` variables itself.
- **prek splits the filename list at the OS argument limit**, which would run the selection more than once. A
  push would need roughly 25,000 changed files to reach it.
- **The diff is large:** about 2,000 assertion lines across 116 files, split across PRs 2 and 3 and one commit
  per area.
- **Out of scope, routed:** `.github/copilot-instructions.md` still tells Copilot to use
  `./node_modules/.bin/bats`. The open finding `agent-hooks-7a3ac8a2` already tracks it (`/nitpicker
  agent-hooks`).
