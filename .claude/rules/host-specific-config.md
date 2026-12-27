---
description: "Machine-specific config must live under hosts/<hostname>/, never in the shared config/ tree."
paths:
  - "config/**"
  - "hosts/**"
  - "base/**"
  - "ssh/**"
  - "local/state/**"
---

# Host-specific configuration

Personal hostnames, SSH targets, paths under `~/Code/<your-org>/`,
private session lists, machine-only mise tools, and any other
machine-specific value must live under
`hosts/<hostname>/config/<app>/...`, never in the shared `config/`
tree.

The dotbot host overlay (`hosts/<hostname>/install.conf.yaml`) layers
these on top of the global config at install time, so the shared tree
stays portable across machines and forks.

Use the `host-override` skill to scaffold a new overlay when adding
machine-specific config.

The global Claude Code config in `local/state/claude/` has no host overlay.
A private or machine-only rule goes into `~/.local/state/claude/rules/` on
that machine, and `autoMode`, `hooks` and `env` stay in its
`~/.local/state/claude/settings.json`.

The `host-leak-check` pre-commit hook (`scripts/check-host-leak.sh`)
rejects staged lines under `config/`, `base/`, `ssh/` or `local/state/`
that add a `hosts/` directory name (three characters or longer), this
machine's `hostname -s`, or a `~/Code/…` / `/Users/<user>/Code/…` path, and
those three keys in the shared Claude Code settings. It checks added lines
only; references already in the shared tree predate it.
