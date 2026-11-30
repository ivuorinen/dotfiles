---
name: dotbot-validate
description: >-
  Validate Dotbot install.conf.yaml files after editing.
  Apply when writing or modifying any install.conf.yaml.
user-invocable: false
allowed-tools: Read, mcp__plugin_context-mode_context-mode__ctx_batch
---

After editing any `install.conf.yaml` file, validate it. Under Claude Code,
run every command below through context-mode's batch tool (`ctx_batch`;
`.claude/rules/bash-routing.md` owns the routing and the tool's name),
because `Bash` denies them. Under Copilot CLI, run them with its own shell
tool.

## 1. YAML syntax

```bash
yamllint -d relaxed <file>
```

If yamllint is not available, report `yamllint not available — <file> not validated`.

## 2. Link target verification

For each `link` entry, verify the source path exists relative
to the repo root. Report any missing source files.

## 3. Host-specific configs

Files in `hosts/<hostname>/install.conf.yaml` overlay the
global config. Verify that any `include` directives reference
existing files.

## Key locations

- `install.conf.yaml` — global config
- `hosts/*/install.conf.yaml` — per-host overlays
