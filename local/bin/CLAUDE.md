# CLAUDE.md — `local/bin/`

Helper scripts and the `dfm` dotfiles manager. Loaded when working
with files under `local/bin/`.

## dfm — Dotfiles Manager

`local/bin/dfm` is a thin **git-style dispatcher**: `dfm <section>
<args>` resolves and execs `dfm-<section>` (sibling of the dispatcher
first, then `$PATH`), mirroring how git finds `git-<command>`. The
dispatcher resolves its own path (`BASH_SOURCE`, which `bash dfm` sets to
the file it found on `$PATH` while `$0` stays bare) through any symlinks first, so "the folder it
is in" is the script's real location (the repo's `local/bin`) even when
invoked via a `~/.local/bin/dfm` symlink — dropping a new `dfm-<sub>`
into `local/bin/` works immediately, before `./install` links it. No
argument or `help`/`-h`/`--help` prints a menu with status 0; an unknown
section or subcommand prints an error and the menu on stderr and exits 2
(`dfm_fallback` in each section, the same check in the dispatcher), so a
renamed command in a script or install config fails loudly. Each section
lives in its own executable:

- `local/bin/dfm-{install,mise,check,dotfiles,helpers,docs,scripts,tests,secrets,ssh,cleanup,theme}`
  — one file per section, each carrying its own `#USAGE` subtree.
- `local/bin/dfm-lib` — sourced (non-executable) shared library: the
  bootstrap family and the menu helpers (`menu_builder`, `dfm_menu`,
  `dfm_fallback`). Helpers one section uses live in that section
  (`secrets_*` in `dfm-secrets`). The missing exec bit keeps `dfm lib` from
  matching it and signals "source, don't run". Subcommands re-dispatch
  across sections via the `$DFM` variable it exports; same-section fan-out
  uses local function calls. Sections print through the external `msgr`
  command; dfm-lib does not source msgr.
  - Bootstrap is split for speed: `dfm_bootstrap_min` (variables only)
    serves menu/help paths and the commands that need no shell environment,
    while `dfm_bootstrap` also sources `config/shared.sh` (which pulls in
    `config/exports` — `mise activate`, `brew shellenv`, etc., ~200 ms).
    Most subcommands call `dfm_bootstrap_for "$@"`, which picks the cheap
    path for no-arg/help invocations and the full path for real actions;
    `dfm-docs`, `dfm-ssh`, `dfm-secrets` and `dfm-tests` always take the
    cheap path, and `dfm-check`/`dfm-theme` pick per command. There is no
    bash version guard: dfm runs on stock macOS bash 3.2, and
    `tests/dfm-lib.bats` rejects bash-4-only syntax in the dfm files.
  - Menus come from each section's `#USAGE` block (`dfm_menu`), the same
    spec the completions are generated from; the `dfm` listing renders
    every section in-process. `dfm-docs` and `dfm-scripts` build their
    menus from `docs/*.md` and `scripts/install-*.sh` instead.
  - Tools and packages are one section, `dfm-mise`. mise makes every config
    edit, always run from `$HOME` so a project's own config stays out of it,
    and writes through `~/.config/mise` so `mise.lock` follows. A formula
    `prune` is deliberately absent: it would uninstall phpenv's PHP.
    `remove` only asks `prune --dry-run` whether a formula is still needed,
    and has brew uninstall that one. It runs the cask prune only when that
    takes the named cask and no other.

Completions/docs/manpages: `scripts/install-completions.sh` stitches the
per-section `#USAGE` fragments into one `dfm` spec (skipping `dfm`/`dfm-*`
in its per-file loop), so the single `dfm` completion tree still covers
every section. Key commands:

- `dfm install all` — Xcode CLI tools (macOS), then `dfm install mise`, the
  rest of `mise bootstrap` (macOS defaults, the login shell), fonts (Linux),
  the shared Claude Code settings, cheat databases, gh extensions and
  completions; exits 1 naming any failed step
- `dfm install mise` — the declared packages (skipped without sudo), then the
  tools; exits 1 when a package fails. Host overlays run it after linking
  their `host.toml`
- `dfm mise add` / `remove` / `update` / `outdated` — mise tools and
  apt/dnf/Homebrew packages in this host's `host.toml`, or in the shared config
  with `--global`; the first three set the host up when it has no overlay,
  `host.toml` or link (`docs/mise.md`)
- `dfm mise status` / `apply` — check the declared packages / run
  `dfm install mise`
- `dfm dotfiles fmt` / `dfm dotfiles shfmt` — run `mise run fix` and then
  the prek `shfmt` hook, or the hook alone (the commit gate's own formatter
  and flags, not a second copy)
- `dfm dotfiles reset-nvim` — delete nvim's XDG data, state, cache and
  config, relink the config, run `dfm install mise`
- `dfm cleanup old-vms [--dry-run]` and the other cleanup steps fail when a
  tool fails, so `dfm cleanup all` reports it
- `dfm helpers <name>` — inspect aliases, colors, env, functions, path;
  `dfm helpers docs-*` (docs-aliases/nvim/tmux/wezterm/all) regenerate docs
- `dfm docs [name]` — list/show `docs/*.md` (glow → bat → cat; never
  scans `docs/audit/`)
- `dfm check arch` / `dfm check os` / `dfm check host` — the CPU
  (`uname -m`), the OS kernel name (`uname -s`) and the hostname
  (`uname -n`); with an argument, exit 0 on a match and 1 otherwise
- `dfm check perms [--fix]` — verify (or repair) the declared directory
  modes from `dotbot-links.yaml` plus a table of security-critical paths
  dotbot cannot express: the two `secrets.d` trees, `config/gh`,
  `config/git`, gnupg/aws/kube, and the secret files themselves at `0600`.
  `--fix` exists because dotbot's `create:` applies a mode only when it
  creates the path — it can establish a mode, never restore one. `./install`
  runs the `--fix` form last.
- `dfm scripts` — run `install-*.sh` scripts from `scripts/` (menu labels from `@description`)
- `dfm tests` — test visualization helpers
- `dfm theme family [name]` / `reset` / `mode` / `reapply [mode]` /
  `status` — list and switch families, print the mode, re-run every handler
  (`config/theme/apply --force`), and show the orchestrator's state. The
  engine stays in `config/theme/`; `theme-mode` stays the read API.
