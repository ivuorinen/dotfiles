# AGENTS.md

## Repository Overview

Personal dotfiles repository for Ismo Vuorinen.
Uses **Dotbot** (not GNU Stow) to symlink configuration files into place.
The directory layout follows the XDG Base Directory Specification.

## Directory Layout and Linking

Installation: `./install` runs Dotbot with `install.conf.yaml`,
then applies `hosts/<hostname>/install.conf.yaml` if it exists.
Use `./install --links` to refresh symlinks only (skips shell provisioning steps).
Link steps live in `dotbot-links.yaml`; a full install passes dotbot
`tools/dotbot-defaults.yaml`, `dotbot-links.yaml` and `install.conf.yaml`
(several `-c` files run in order), so the shell steps come on top.

## Commands

Workflow commands (lint, format, test, shell/Lua tooling, pre-commit,
biome migration) are catalogued in `docs/commands.md`. Most are also
exposed via `dfm <subcommand>` and the mise file tasks in `.mise/tasks/`
(run `dfm help` or `mise tasks` to list). There is no `package.json`.

## Commit Convention

Format and examples live in `.claude/rules/commit-format.md`.
Enforced at hook time by commitlint extending
`@ivuorinen/commitlint-config`.

## Architecture

### Shell Configuration Chain

Both `base/bashrc` and `base/zshrc` source `config/shared.sh`,
which loads:

- `config/lib.sh` — centralized logging + error/cleanup helpers
- `config/exports` — environment variables, XDG dirs, PATH
- `config/alias` — shell aliases

Zsh additionally uses **antidote** (in `tools/antidote/`) for plugin
management. All three shells (bash, zsh, fish) render their prompt
with **starship**.

### Centralized Logging (`config/lib.sh`)

`config/shared.sh` sources `config/lib.sh` first, so its helpers
are available in every interactive shell and in every script that
sources `shared.sh` (including all `dfm-*` subcommands, which reach it
through `dfm_bootstrap`). Adapted from the dfm `common.sh` logging
functions and made portable across bash 3.2+, bash 5, and zsh (severities
map via a `case` statement, not a bash-only associative array).

`lib.sh` is side-effect-free on source — it only defines functions and
constants; the mandate is `.claude/rules/lib-sh-side-effects.md`.

### Theme Orchestrator (`config/theme/`)

Dark/light theming is owned by a stand-alone orchestrator. The details
live in `config/theme/CLAUDE.md`, which loads when you work in that
directory; `local/bin/theme-mode` is the public read API, and
`dfm theme` lists and switches theme families (the choice is saved per
machine under `$XDG_STATE_HOME`, never in the repo), re-runs the handlers
and shows the orchestrator's state.

Terminal apps take their colours from the terminal: WezTerm ships one ANSI
scheme per theme family and mode. Configure an app with the 16 ANSI colour
names, never hex, and with no ANSI colour as a background fill. Only an app
that can't do that gets a theme handler (`config/theme/CLAUDE.md`).

### msgr — Messaging Helper

`local/bin/msgr` provides colored output functions (`msgr msg`,
`msgr run`, `msgr yay`, `msgr err`, `msgr warn`). Sourced by `dfm`
and most scripts in `local/bin/`.

### dfm — Dotfiles Manager

`local/bin/dfm` is a git-style dispatcher: `dfm <section> <args>` execs
`dfm-<section>`. Architecture, the `dfm-lib` contract, and the command
list live in `local/bin/CLAUDE.md`, which loads when working there.

### mise — Unified Tool Manager

`config/mise/config.toml` pins the language runtimes and CLI tools.
Activated via `eval "$(mise activate bash)"` in `config/exports`.
Python tools are `pipx:` entries in that file. Install mandates:
`.claude/rules/mise-packages.md`.

### Global Claude Code Config (`local/state/claude/`)

The global `CLAUDE.md`, rules, agents and statusline script, linked one by
one into `~/.local/state/claude/`. `settings.json` there is merged instead
(`scripts/install-claude-settings.sh`), because Claude Code writes through a
link. This repo is public: private rules and settings go directly into
`~/.local/state/claude/` on the machine they are for.

### Host-specific Configs

Machine-specific overrides live in `hosts/<hostname>/`
with their own `base/`, `config/`, and `install.conf.yaml`.
These are layered on top of the global config during installation.

There is also a hostname-suffix dispatch inside `config/exports` for
shell-export overrides: any file at `~/.config/exports-<hostname>`
(or `-secret` variant) is sourced when the bash/zsh shell starts on
that machine. The canonical home for those files is
`hosts/<hostname>/config/exports-<hostname>`; the host overlay
symlinks them into `~/.config/` automatically.

## Code Style

- **Shell scripts**: shebang/shellcheck rules and shfmt settings are
  in `.claude/rules/shell-scripts.md`. shfmt config lives in
  `.editorconfig`.
- **Formatters**: stylua (Lua), Biome (JSON/JS/TS/Markdown), Prettier +
  yamllint (YAML). Their config files are authoritative; `.editorconfig`
  carries the per-filetype indent overrides.

## Gotchas

- **POSIX scripts** (validation rule in `.claude/rules/posix-scripts.md`,
  which holds the authoritative list): eight scripts are `sh`, not bash —
  seven `#!/bin/sh` under `local/bin/`, plus `local/bin/pushover` on
  `#!/usr/bin/env sh`. Validate them with `sh -n` or `dash -n`, never
  `bash -n`.
- **Vendored files**: five fish plugin functions under
  `config/fish/functions/` (`fisher.fish`, `bass.fish`, `__bass.py`,
  `__z_add.fish`, `__z_clean.fish`).
  Edit policy: `.claude/rules/vendored-files.md`.
  Third-party licenses: `NOTICE`.
- **Fish config**: `config/fish/` has its own config chain
  (`config.fish`, `exports.fish`, `alias.fish`) plus 60+ functions.
- **gh CLI config**: `config/gh/hosts.yml` is managed by `gh` CLI
  and excluded from prettier (see `.prettierignore`).
- **Python**: Two scripts (`x-compare-versions.py`,
  `x-git-largest-files.py`) linted by Ruff (config in `pyproject.toml`).
- **Fish secrets**: `config/fish/secrets.d/*.fish` files are auto-sourced
  by `exports.fish`. Copy `github.fish.example` → `github.fish` for local
  secrets. Commit policy: `.claude/rules/secrets-files.md`.

## Claude Code Configuration

Hooks, skills and subagents live in `.claude/settings.json`,
`.claude/skills/` and `.claude/agents/`. Read those rather than a list
here — the list drifts, and the hook chain is the authority on what is
enforced.

- **Plugins** (required for Claude Code):
  - `context-mode`: Context window protection — must be
    installed for this repo. See routing rules below.
  - `context7`: Live documentation lookup

## context-mode

Mandatory MCP routing rules live in `.claude/rules/context-mode.md`.
That file is the single source of truth — do not duplicate its content
back into this file.

context-mode is Claude Code only. GitHub Copilot CLI reads this file,
`.claude/rules/` and the `.claude/settings.json` hooks, but uses its
native tools: the four routing hooks (`pre-bash-route.sh`,
`pre-graphify-nudge.sh`, `pre-ctx-write-guard.sh`,
`post-tool-context-mode-check.sh`) exit at once when
`COPILOT_PROJECT_DIR` or `COPILOT_HOOK_DIR` is set, and
`config/copilot/settings.json` turns off `context-mode@context-mode` and
lists those hooks' registrations in `disabledHooks`. Each key is
Copilot's content hash of one registration (`hooks.discover` reports it
as `disableKey`), so editing a registration in `.claude/settings.json`
changes its key; the in-script check still covers the hook until the
list is refreshed.

The other hooks are host-aware through `.claude/hooks/lib/host.sh`:
`pre-edit-block.sh` and the post-edit hooks read Copilot's tool inputs
and answer in its output contract, while `prompt-record.sh`,
`async-bats.sh` and `stop-lint-gate.sh` exit at once under Copilot. So
under Copilot nothing runs the Stop lint gate or the Bash policy denies
in `lib/bash-policy.sh`: run `mise run lint` before finishing, and the
rules those denies enforce bind all the same.

## graphify

This project has a knowledge graph at `graphify-out/` with god nodes,
community structure, and cross-file relationships. It is built by the
`graphify` skill (a personal skill, installed by
`scripts/postinstall-graphify.sh`) and holds a wiki
(`wiki/index.md`), a full report (`GRAPH_REPORT.md`), and the graph itself
(`graph.json`).

When to query it, which entry point to use, and when to rebuild it are
mandates — they live in `.claude/rules/graphify-first.md`. Do not duplicate
them back into this file.
