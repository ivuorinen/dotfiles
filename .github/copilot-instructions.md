# GitHub Copilot Cloud Agent Instructions

This is **ivuorinen's personal dotfiles repository**. It uses
[Dotbot](https://github.com/anishathalye/dotbot) (not GNU Stow) to symlink
configuration files into place, following the XDG Base Directory Specification.

---

## Directory Layout

| Source              | Symlink destination | Notes                                            |
|---------------------|---------------------|--------------------------------------------------|
| `base/*`            | `~/.*`              | Home-level dotfiles (`.` prefix added by Dotbot) |
| `config/*`          | `~/.config/`        | Application configurations                       |
| `local/bin/*`       | `~/.local/bin/`     | Helper scripts and utilities                     |
| `local/share/*`     | `~/.local/share/`   | Data files                                       |
| `local/man/**`      | `~/.local/man/`     | Manual pages                                     |
| `ssh/*`             | `~/.ssh/`           | SSH configuration (mode 0600)                    |
| `hosts/<hostname>/` | Layered overlay     | Machine-specific overrides                       |

Linking is driven by `install.conf.yaml` at the repo root (and an optional
`hosts/<hostname>/install.conf.yaml`). Dotbot plugins live in `tools/`.

---

## Essential Commands

```bash
# Install the pinned toolchain first (needed for linting/testing)
mise install

# Lint everything (`mise tasks` lists every task)
mise run lint              # every lint-* step, in order
mise run lint-biome        # JS/TS/JSON/MD via Biome
mise run lint-ec           # EditorConfig checker
mise run lint-markdownlint # Markdown linting
mise run lint-md-table     # Markdown table formatting

# Auto-fix
mise run fix-biome         # Biome autofix
mise run fix-prettier      # Prettier autofix (YAML)
mise run fix-md-table      # Fix markdown tables

# Format
mise run format            # Biome format

# Tests (Bats – Bash Automated Testing System)
mise run test              # Run all tests in tests/
bats tests/dfm.bats        # Run a single test file (bats from PATH, via mise)

# Shell linting (individual files)
shellcheck local/bin/<script>

# Lua formatting (neovim config)
stylua config/nvim/

# Pre-commit (all hooks at once)
prek run --all-files
```

**No package.json** — tools come from mise; do NOT use `npm`, `npx` or `yarn`.

> **MANDATORY: Run `mise run lint` before every commit. All lint issues must be
> fixed — no exceptions. A commit with lint errors is never acceptable.**

---

## Code Style Rules

| File type       | Formatter / Linter | Key settings                                                      |
|-----------------|--------------------|-------------------------------------------------------------------|
| Shell (bash/sh) | shfmt + shellcheck | 2-space, binary_next_line, switch_case_indent, function_next_line |
| Fish            | fish_indent        | 4-space indent, 120-char line limit                               |
| Lua             | stylua             | 90-char line limit (`stylua.toml`)                                |
| JSON / JS / TS  | Biome              | 90-char width (`biome.json`)                                      |
| Markdown        | Biome              | 120-char width override                                           |
| YAML            | Prettier           | Validated with yamllint (`.yamllint.yml`)                         |
| Python          | ruff               | Config in `pyproject.toml`                                        |

- **EditorConfig**: 2-space indent, UTF-8, LF line endings globally.
  `.editorconfig` has per-filetype overrides (4-space for PHP/fish, tabs for git config).
- **Shell scripts**: must include a shebang (`#!/usr/bin/env bash`) or
  `# shellcheck shell=bash`.
- **Commit messages**: Semantic Commits — `type(scope): summary`
  (e.g., `fix(tmux): correct prefix binding`). Enforced by commitlint.

### ShellCheck disabled rules (`.shellcheckrc`)

SC2039, SC2166, SC2154, SC1091, SC2174, SC2016 — these are intentionally
suppressed project-wide; do not add `# shellcheck disable` for them inline.

---

## Architecture

### Shell Configuration Chain

```text
base/bashrc ──┐
              ├──▶ config/shared.sh ──▶ config/exports  (env vars, XDG, PATH)
base/zshrc  ──┘                     └──▶ config/alias    (shell aliases)
```

Zsh additionally loads **antidote** (plugin manager, in `tools/antidote/`).
All three shells (bash, zsh, fish) render their prompt with **starship**;
`~/.config/starship.toml` links `config/starship/starship.toml`, whose
colours are the terminal's ANSI names.

### Key Scripts

- **`local/bin/msgr`** — colored output helper (`msgr msg|run|yay|err|warn`).
  Sourced by `dfm` and most scripts in `local/bin/`.
- **`local/bin/dfm`** — the main dotfiles manager script. Key sub-commands:
  - `dfm install all` — Xcode CLI tools, `mise bootstrap`, the mise tools, fonts (Linux), cheat DBs, gh extensions
  - `dfm mise add` / `remove` / `update` / `outdated` / `status` / `apply` — mise tools and apt, dnf and macOS
    Homebrew packages, for this host or with `--global` for all
  - `dfm dotfiles fmt` / `dfm dotfiles shfmt` — run `mise run fix` and the prek `shfmt` hook / the hook alone
  - `dfm dotfiles reset-nvim` — delete nvim's XDG data, state, cache and config, relink it
  - `dfm helpers docs-all` — regenerate generated docs under `docs/`
  - `dfm docs [name]` — list/show `docs/*.md`
  - `dfm scripts` — run `install-*.sh` scripts from `scripts/` (menu labels from `@description`)
  - `dfm helpers <name>` — inspect aliases, colors, env, functions, path
  - `dfm check arch` / `dfm check os` / `dfm check host` — CPU (`uname -m`), OS (`uname -s`), hostname

### mise — Unified Tool Manager

`config/mise/config.toml` pins language runtimes (Node LTS, Python 3, Go, Rust)
and CLI tools (fd, ripgrep, eza, neovim, delta, shellcheck, shfmt, stylua, etc.).
Run `mise install` after adding new tools to the config.

### Git Submodules

External dependencies (Dotbot, antidote, cheat cheatsheets)
are git submodules. All set to `ignore = dirty`. Updated automatically via
the `update-submodules.yml` GitHub Actions workflow.

### Host-specific Configs

Machine overrides live in `hosts/<hostname>/` (run `ls hosts/` for current list)
with their own `base/`, `config/`, and `install.conf.yaml`.

---

## Files You Must NOT Modify

The authoritative lists are `.claude/rules/vendored-files.md` (its `paths:`
frontmatter) and `.claude/rules/secrets-files.md`. No hook enforces them for
the cloud agent yet — this list is the only guard.

- **Vendored fish plugins:** `config/fish/functions/` — `fisher.fish`,
  `bass.fish`, `__bass.py`, `__z_add.fish`, `__z_clean.fish`
- **Git submodules:** `tools/**`, `config/cheat/cheatsheets/{community,tldr}/**`
- **Real secrets — never read, edit, or commit:** `config/fish/secrets.d/*`,
  `config/secrets.d/*` (only `*.example` and `README.md` are tracked)
- **Managed by the `gh` CLI:** `config/gh/hosts.yml` (excluded from Prettier)

---

## Important Gotchas

1. **POSIX scripts** — nine scripts in `local/bin/` use `sh`, not bash;
    `.claude/rules/posix-scripts.md` holds the list and the validation
    method. Never use `bash -n` on them.
2. **Fish config chain** — `config/fish/config.fish` →
    `exports.fish` → `alias.fish`. The `exports.fish` auto-sources
    `secrets.d/*.fish`. Only `*.example` files and `README.md` in
    `secrets.d/` are tracked.
3. **Scripts in `scripts/`** named `install-*.sh` are listed by
    `dfm scripts`; their `@description` tag is the menu label.
4. **Documentation** under `docs/` is generated — do not edit generated
    files manually; use `dfm helpers docs-all` to regenerate.
5. **`.github/copilot-instructions.md`** (this file) — do not delete or
    overwrite; update it incrementally when the repo changes significantly.

---

## Testing

Tests live in `tests/` and use [Bats](https://github.com/bats-core/bats-core).
Each script in `local/bin/` that has a `.bats` counterpart is fully covered.

```bash
mise run test         # run all tests
bats tests/dfm.bats   # run a single file (bats from PATH, via mise)
```

---

## CI / GitHub Actions Workflows

| Workflow file             | Purpose                                                                              |
|---------------------------|--------------------------------------------------------------------------------------|
| `tests.yml`               | Bats suite (Linux + macOS), `mise run fix` (fiximus commits) + `mise run lint`, fish |
| `linters.yml`             | PR lint (Biome, EditorConfig, md-tables, etc.)                                       |
| `update-submodules.yml`   | Scheduled submodule auto-update                                                      |
| `new-release.yml`         | Daily date-versioned tag + GitHub release                                            |
| `sync-labels.yml`         | Sync GitHub labels                                                                   |
| `semantic-pr.yml`         | Enforce semantic PR titles                                                           |
| `copilot-setup-steps.yml` | Provision the Copilot agent's environment                                            |

---

## Common Workflows for an Agent

### Adding a new helper script to `local/bin/`

1. Create the script with a `#!/usr/bin/env bash` shebang.
2. Add a `#USAGE about "<one-liner>"` line (`.claude/rules/local-bin-scripts.md`).
3. Source `msgr` for output: `. "$DOTFILES/local/bin/msgr"`.
4. Add a corresponding `.md` sidecar (follow existing patterns). The usage spec stays inline as `#USAGE`
    lines, never a `.usage.kdl` file (`.claude/rules/local-bin-scripts.md`).
5. Add a Bats test file in `tests/`.
6. Run `shellcheck local/bin/<script>` and `mise run lint`.

### Adding a new fish function to `config/fish/functions/`

1. Create `<name>.fish` following the existing patterns.
2. Validate: `fish -n config/fish/functions/<name>.fish` and
    `fish_indent --check config/fish/functions/<name>.fish`.

### Modifying Dotbot linking (`install.conf.yaml`)

Edit the file then validate the YAML with `yamllint install.conf.yaml`.
Dotbot config must remain valid YAML with the correct Dotbot schema.

### Adding a host-specific override

Add files under `hosts/<hostname>/` and update
`hosts/<hostname>/install.conf.yaml` using the same Dotbot schema.

### Formatting after edits

- Shell → `shfmt -i 2 -bn -ci -sr -fn -w <file>`
- Fish → `fish_indent -w <file>`
- Lua → `stylua <file>`
- JSON/JS/TS/MD → `mise run fix-biome`
- YAML → `mise run fix-prettier`

### Before every commit (mandatory, no exceptions)

```bash
mise run lint    # must pass with zero errors before any commit
```

If `mise run lint` reports errors, fix them and re-run until it is clean. Do not
commit with lint failures under any circumstances.
