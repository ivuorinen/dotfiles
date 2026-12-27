# Plan: Share the global Claude Code config from the dotfiles

Date: 2026-12-26
Branch: `feat/share-claude-config`
Status: APPROVED for implementation on 2026-12-26 (revision 2)

## Goal

Every machine gets the same global `CLAUDE.md`, rules, agents and core settings from this repo. Private and per-machine
settings stay on each machine, because the repo is public.

## Scope and constraints

- New folder `local/state/claude/`, linked or merged into `~/.local/state/claude/`. Everything in `base/claude/` moves
  there, which today is only `statusline-command.sh`.
- Claude Code never writes to a tracked `settings.json`: that file is merged, not linked.
- A machine still using `~/.claude` is left alone until it has been migrated.

## Tasks

1. **Commit the pending hook and status line work.** The move touches three of those four files, so they go in first, as
    two commits. Verify: the tree is clean and the hooks pass.
2. **Move the status line script.** `git mv` it to `local/state/claude/`, and update its path in
    `tests/statusline-command.bats` and `cleanup-move-claude-to-state.sh`. The migration script still removes old links
    to `base/claude/`. Verify: both scripts' tests pass, with a new case for the migrated status line path.
3. **Copy the instruction files in.** Add `CLAUDE.md`, 6 rules and 3 agents. Wrap the 20 lines over 120 characters
    without changing any wording. Verify: text matches the originals apart from line breaks; lint passes.
4. **Link them.** In `dotbot-links.yaml`, link `statusline-command.sh`, `CLAUDE.md`, `rules/*.md` and `agents/*.md` one
    by one, with `create`, `relink`, `backup` and the migration guard. Add the folders to `clean`, so a renamed rule
    leaves no dead link. Keep the `base/claude` exclusion. Verify: a new bats test runs the guard for fresh,
    unmigrated, migrated and mixed homes; real dotbot runs in a scratch home.
5. **Add the shared `settings.json`.** It holds attribution, permissions, plugins, marketplaces, effort level,
    `modelSettings`, theme, interface options and the status line, which now runs
    `~/.local/state/claude/statusline-command.sh`. Add the file to `.v8rrc.yml`. Verify: v8r validates it.
6. **Write the merge.** `scripts/install-claude-settings.sh` runs `jq -s '.[0] * .[1]'` with the shared file last, and
    `dfm install all` calls it after mise. Verify: new bats tests, written first, cover a private key kept, a shared
    key updated, a second run changing nothing, broken JSON left untouched, and an unmigrated machine skipped.
7. **Extend the repo's checks to the new folder.** `check-host-leak.sh` covers `local/state/` and rejects `autoMode`,
    `hooks` or `env` in the shared settings. The pre-push test hook covers it too, as it did `base/`. Verify: new cases
    in `tests/check-host-leak.bats`, and `bats-affected.sh --list` picks the status line tests for the new path.
8. **Update the text that says otherwise.** `config/exports`, `dotbot-links.yaml`, `AGENTS.md`,
    `host-specific-config.md` and `run-tests-before-push.md`. The migration script's closing hints also say to run
    `./install`. Verify: no stale `base/claude` references, lint, full bats suite.
9. **Switch this Mac over.** Run `./install --links` and the merge script. Verify: files are links, `autoMode` and hooks
    are unchanged, the status line prints, and a new session lists the rules in `/context all`.

## Adversarial hardening

- complexity: dropped a `dfm install claude` command and a separate private settings file; dotbot's `backup` replaces a
  custom conflict step.
- review: covers a missing, broken or linked `settings.json`, a missing `jq`, and a machine with different rules.
- security: `skipAutoPermissionPrompt` stays local, so each machine confirms auto mode once. The shared permission list
  replaces the local one, so a permission removed here is removed everywhere.
- errors / leaks: the merge writes a temp file, then renames it. A failure leaves the old file, and the temp file is
  always removed.
- migrations: without the guard, linking would switch an unmigrated machine to an empty Claude folder and block its
  migration script. The guard was tried in bash, zsh, fish and dash. The `base/claude` exclusion stays, because a
  leftover folder there, such as one holding only `.DS_Store`, would make dotbot replace a real `~/.claude`.
- concurrency: a running session could save settings during the merge. The rename prevents a half-written file, and the
  merge writes only when something changed.
- contract: no command is removed. The status line script's path changes, and existing settings point at the old one, so
  that commit is marked as breaking.
- arch: follows the existing one-by-one links for herdr and the `scripts/install-*.sh` pattern. All Claude files now
  live in one folder that mirrors where they are installed.
- perf: not applicable; it handles about ten small files per install.
- tests: CI has no dotbot checkout, so the guard is tested by running its own text from `dotbot-links.yaml`. Moving the
  script out of `base/` would have dropped its tests from the pre-push hook; task 7 restores them.
- config / privacy: no secrets, private hosts or project paths found in the files to publish. Task 7 checks later edits.
- observability: the merge reports updated, unchanged or skipped.
- a11y / i18n: not applicable; there is no interface or translated text.

## Rollback

Revert the commits, which also puts the status line script back in `base/claude/`. Then restore the `*.dotbot-backup.*`
files. The merge keeps the previous settings as `settings.json.pre-merge`.

## Decisions and accepted risks

- Decided: `modelSettings` is shared. Effort set for a model that is not in the shared file is kept.
- Decided: this plan is committed under `docs/plans/`.
- Accepted: a permission added only on one machine is overwritten at the next `./install`.
- Accepted: changing the effort level, a model's settings or a plugin in Claude Code lasts until the next `./install`,
  unless the repo file is changed too.
- Accepted: removing a plugin from the shared file does not remove it elsewhere. Set it to `false` instead.
- Accepted: after pulling this change, other machines have a blank status line until `./install` runs there. Unmigrated
  machines have one until they are migrated.
- Not tested yet: that linked agent files load. Task 9 checks it; if they do not, agents are copied instead.
