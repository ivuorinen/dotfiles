---
description: "Query the graphify knowledge graph before browsing source; update it after code changes."
---

# graphify before raw source

For any question about this codebase — architecture, file relationships,
where something lives — run `graphify query "<question>"` first whenever
`graphify-out/graph.json` exists. Use `graphify path "<A>" "<B>"` for
relationships and `graphify explain "<concept>"` for a focused concept.
These return a scoped subgraph, far smaller than `GRAPH_REPORT.md` or raw
grep output. They print output, so under Claude Code run them through
`ctx_execute` / `ctx_batch` (`pre-bash-route.sh` denies them on `Bash`);
Copilot CLI runs them with its own shell tool.

Use `graphify-out/wiki/index.md` for broad navigation when it exists, never
raw source browsing.

Read `graphify-out/GRAPH_REPORT.md` only for broad architecture review, or
when query/path/explain did not surface enough context.

After modifying code, refresh the graph (AST-only, no API cost):

```bash
graphify update .            # re-extract changed files
scripts/graphify-tests.py    # re-add the bats suite
graphify export html         # regenerate the viewer
```

The second step is not optional. `graphify update` rebuilds `graph.json` from
its own extractors, which have no `.bats` support, so it drops the test
subgraph every time. `scripts/graphify-tests.md` explains why the suite needs
a repo-owned extractor rather than a graphify extension.

When the user types `/graphify`, invoke the graphify skill before anything
else. It is a personal skill, not part of this repo.
`scripts/postinstall-graphify.sh` writes it to `$CLAUDE_CONFIG_DIR/skills/graphify/`
(or `~/.claude/skills/graphify/`), and mise runs that script whenever it installs
a graphifyy version, so the skill's instructions match the CLI. To reinstall by
hand, run the script, never `graphify install`: that also writes this machine's
home path into the tracked `local/state/claude/CLAUDE.md`.

A `PreToolUse` hook on `Read` and `Bash` prints a one-line reminder per call
(`.claude/hooks/pre-graphify-nudge.sh`; Claude Code only, silent under
Copilot CLI). It is a nudge, not a copy of this
rule — this file is the authority, and it stays deliberately short because
the hook is paid per tool call rather than per session. Pass the same
instruction to subagents doing code exploration.
