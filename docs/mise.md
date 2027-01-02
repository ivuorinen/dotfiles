# mise

[mise](https://mise.jdx.dev) is the single source of truth for language
runtimes and CLI tools in this setup. It replaces asdf, nvm, pyenv,
rbenv, and most of Homebrew's role for developer tooling. Tools are
pinned in `config/mise/config.toml` and installed into per-version
shims, so `which node`, `which gopass`, etc. resolve to mise rather than
a system or Homebrew path.

## How it is wired here

- **Config**: `config/mise/config.toml` (symlinked to `~/.config/mise/`).
  Tools are grouped by function (runtimes, shell, search, git, linters,
  security, …), not by backend.
- **Activation**: `config/exports` runs `mise activate` for bash/zsh:

  ```bash
  eval "$(env -u MISE_SHELL SHELL=bash mise activate bash)"
  ```

  Fish activates separately in its own config chain.
- **Backends**: an unprefixed key (e.g. `ripgrep`) resolves through
  the default aqua registry. Prefixed keys pick a specific backend:
  `npm:prettier`, `dotnet:csharpier`, `github:owner/repo`, `pipx:…`,
  `aqua:owner/repo`.
- **Reproducibility**: `lockfile = true` writes `mise.lock` with
  checksums for project configs. The global config's lockfile
  (`config/mise/mise.lock`, untracked) comes only from `mise lock --global`,
  which `dfm install mise` runs when the file is absent. Without it, an
  exact-pinned `pipx:`/`pypi:` tool is reported missing after every install.
  `idiomatic_version_file = true` makes mise respect
  `.nvmrc`, `.python-version`, `.go-version`, etc. in other projects.
- **npm/dotnet tools live in mise, not `package.json`**, so hook scripts
  and interactive shells get them on PATH without relying on a package
  manager's `node_modules/.bin` shim. This repo has no `package.json`: its
  lint, fix and test commands are mise file tasks in `.mise/tasks/`.

## Everyday commands

| Command                 | Does                                             |
|-------------------------|--------------------------------------------------|
| `mise install`          | Install everything pinned in the config          |
| `mise install <tool>`   | Install one tool (alias `mise i`)                |
| `mise ls`               | List installed/active tool versions              |
| `mise outdated`         | Show tools with newer versions available         |
| `mise upgrade`          | Upgrade tools to latest allowed versions         |
| `mise use <tool>@<ver>` | Pin a version in the nearest config              |
| `mise exec <tool> -- …` | Run a command with a tool on PATH (alias `x`)    |
| `mise run <task>`       | Run a task defined in config (alias `r`)         |
| `mise prune`            | Delete unused installed versions                 |
| `mise reshim`           | Rebuild shims after a manual install             |
| `mise doctor`           | Diagnose activation / PATH problems (alias `dr`) |
| `mise self-update`      | Update mise itself                               |

## Adding, removing and updating: `dfm mise`

`dfm mise` edits the config through mise and installs or uninstalls in the same
step. It works on this machine's `hosts/<host>/config/mise/conf.d/host.toml`;
`-g` / `--global` picks the config every host shares instead.

| Command                   | Does                                                         |
|---------------------------|--------------------------------------------------------------|
| `dfm mise add <name>…`    | Add to the config and install; a tool gets an exact version  |
| `dfm mise remove <name>…` | Remove from the config, and uninstall                        |
| `dfm mise update [name…]` | Update everything this host's file lists, or only the named  |
| `dfm mise outdated`       | List what has an update                                      |
| `dfm mise status`         | List the declared packages; exit 1 if one differs            |
| `dfm mise apply`          | Install every declared package and tool (`dfm install mise`) |

A name starting with `brew:`, `brew-cask:`, `apt:` or `dnf:` is a package;
anything else is a tool, with a backend prefix if it is not in mise's default
registry. `add`, `remove`, `update` and `apply` take `-n` / `--dry-run`.

- **First use on a machine.** `add`, `remove` and `update` create what the host
  is missing: its folder, `install.conf.yaml` with the `dfm install mise` step,
  `host.toml` and its link. Commit the files they name.
- **Shared tools.** `config.toml` overrides `host.toml`, so a tool it has can
  only be changed with `--global`. `update --global` leaves exact pins alone
  unless you name the tool: Renovate moves them, and holds some back (Python).
  Without names it covers every declared package, those in `host.toml` too, and
  so does `outdated --global`. After `add --global`, move the new entry under
  its group in the file.
- **Pinned packages.** `update` never takes a package past a version set in the
  config, and says which ones it left: mise cannot move a package's pin. Change
  it in the file, then run `dfm mise apply`.
- **Uninstalling.** A tool stays when another project's config needs it, and a
  formula when something else still does. apt and dnf packages are never
  uninstalled; `remove` prints the command. A cask that installed a pkg has to
  be uninstalled by hand, and `remove` says so. mise uninstalls the casks it
  installed only as a group: every one no config lists. If that would take
  another cask too, `remove` uninstalls neither and prints the command.

A tool with options is a `[tools.<name>]` table at the end of `config.toml`,
added by hand, and its `postinstall` command is a script,
`scripts/postinstall-<tool>.sh`; run `dfm mise apply` afterwards. If a tool needs
a shell completion or alias, wire it in `config/alias` or `config/fish/`.

A full install's mise step runs before the host overlays, so each host's
`install.conf.yaml` runs `dfm install mise` again after linking `host.toml`.

## Homebrew formulae and casks via mise (bootstrap packages)

On macOS, mise installs the Homebrew formulae and casks without the `brew`
CLI. They live under `[bootstrap.packages]` in
`config/mise/conf.d/brew/mise.macos.toml` as `"brew:<formula>" = "latest"`
and `"brew-cask:<cask>" = "latest"`. That file loads only in the macOS
platform environment: `auto_env = true` in `config/mise/miserc.toml`,
exported as `MISE_AUTO_ENV=true` by `config/exports` and
`config/fish/exports.fish`. mise pours formulae into the canonical Homebrew
prefix (`/opt/homebrew`), so paths match a native `brew install`, and
anything Homebrew already installed counts as installed. On Intel Macs mise
skips the formulae (its brew manager is Apple-silicon only) and still
installs the casks.

`dfm mise` adds, removes and updates them (above).
`mise bootstrap packages import -m brew` records the formulae already installed
in `[bootstrap.packages]`.

> **Do not run `mise bootstrap packages prune`.** It removes every formula
> and cask no mise config declares, phpenv's PHP versions and extensions
> included. dfm has no brew cleanup step for a related reason: mise and the
> brew CLI share `/opt/homebrew`, and `brew cleanup` / `brew autoremove` can
> remove or relink kegs mise poured.

`dfm install mise`, and so `dfm install all`, also installs what is missing,
before the tools. Only on-request **leaves** are listed — mise resolves each
formula's dependency closure, so transitive deps must not be added. Fonts are
casks too, on macOS only: on Linux mise installs font casks only after
creating a Linuxbrew prefix with sudo, so Linux keeps
`scripts/install-fonts.sh`. PHP is managed by `phpenv.fish` (homebrew
provider), not by mise.

## Linux distribution packages

`config/mise/conf.d/system-packages/mise.linux.toml` lists the apt
(Debian/Ubuntu) and dnf (Fedora/RHEL) packages under
`[bootstrap.packages]`: build toolchains, headers for compiling languages,
and CLI utilities no mise backend provides. It loads only in the `linux`
platform environment, and mise skips the entries whose manager is not on
`PATH`, so one list serves both distros. Tools already pinned in
`[tools]` are not repeated there.

`dfm install mise` (part of `dfm install all`) and `dfm mise` install them
through sudo; a user without sudo rights gets a warning instead of a prompt
that cannot succeed.

## macOS defaults

`config/mise/conf.d/macos-defaults/mise.macos.toml` holds the macOS
preferences as `[bootstrap.macos.defaults."<domain>"]` tables, the login
shell (`[bootstrap.user] login_shell = "fish"`), and a `post-defaults`
hook. It loads only in the `macos` platform environment. mise writes
preferences as the user and never templates them, so the hook covers the
rest: the three preferences whose value holds `$HOME`, the app restarts,
and the root-level settings (`nvram`, `pmset`, `systemsetup`, the login
window). The hook runs under `sh -o errexit`, so a failing command fails
the run instead of being skipped silently.

| Command                                          | Does                                        |
|--------------------------------------------------|---------------------------------------------|
| `dfm install macos`                              | `mise bootstrap --only macos-defaults,user` |
| `mise bootstrap macos defaults status`           | Show which preferences differ               |
| `mise bootstrap --only macos-defaults --dry-run` | Preview the writes and the hook             |

`dfm install all` applies it through `mise bootstrap`, which sets the login
shell after the packages that install fish.
Writing the `com.apple.Safari` domain needs Full Disk Access for the
terminal running mise, because Safari is sandboxed.

## Gotchas

- `experimental = true` is set — some commands (`deps`, `oci`, `mcp`) are
  marked experimental and may change.
- Prefer mise versions over hardcoded Homebrew paths anywhere in this
  repo — the migration to mise is intentional and complete.
