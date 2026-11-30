---
name: yaml-validate
description: >-
  Validate YAML files after editing.
  Apply when writing or modifying any .yml or .yaml file.
user-invocable: false
allowed-tools: Read, mcp__plugin_context-mode_context-mode__ctx_batch
---

After editing any YAML file, validate it. Under Claude Code, run every
command below through context-mode's batch tool (`ctx_batch`;
`.claude/rules/bash-routing.md` owns the routing and the tool's name),
because `Bash` denies them. Under Copilot CLI, run them with its own shell
tool.

## 1. Syntax check

Run yamllint on the file:

```bash
yamllint <file>
```

If yamllint is not available, report `yamllint not available — <file> not validated`.

## 2. GitHub Actions workflows

If the file is under `.github/workflows/`, also run:

```bash
actionlint <file>
```

If actionlint is not available, report `actionlint not available — <file> not validated`.

## Files to skip

- `config/gh/hosts.yml` — managed by `gh` CLI, not hand-edited
