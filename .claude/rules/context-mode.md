---
description: "MCP routing rules for context window protection — curl, WebFetch, Bash, and Read tool routing."
---

# context-mode — mandatory routing rules

context-mode MCP tools protect the context window from flooding. A
single unrouted command can dump 56 KB into context and waste the
session. These rules are not optional.

**Host scope: Claude Code only.** GitHub Copilot CLI reads
`.claude/rules/` and runs the `.claude/settings.json` hooks too, but it
has no context-mode tools. Under Copilot, this file and every other
instruction in this repo to route work through `ctx_*` or context-mode
do not apply: use Copilot's native tools. The routing hooks exit at once
when `COPILOT_PROJECT_DIR` or `COPILOT_HOOK_DIR` is set, and
`config/copilot/settings.json` turns off the plugin and those hooks.

## BLOCKED commands — never attempt these

### curl / wget

Never run a Bash command containing `curl` or `wget`. The hook
intercepts them and replaces the output with an error. Do not retry.
`pre-bash-route.sh` (Bash) and `pre-ctx-write-guard.sh` (context-mode
sandbox code) deny them in every spelling — `/usr/bin/curl`, `env curl`,
`command curl`, `\curl`, `mise exec -- curl`, `some-runner curl` — via
`.claude/hooks/lib/bash-policy.sh`, and `BASH_OK` does not override it.
The name as a word of its own anywhere in a command counts as running it,
except in a lookup that never executes it (`which curl`, `rg -n curl docs/`,
`git log -S curl`). A config or environment value counts too
(`GIT_PAGER=curl`, `git -c core.editor='curl x'`).
Use instead:

- `ctx_index(url, source)` — fetch and index web pages
- `ctx_execute(language: "javascript", code: "const r = await fetch(...)")`
  — run HTTP calls in sandbox

### Inline HTTP

Never run a Bash command containing `fetch('http`, `requests.get(`,
`requests.post(`, `http.get(`, or `http.request(`. The hook
intercepts and replaces with an error. Do not retry with Bash.
Use `ctx_execute(language, code)` to run HTTP calls in the sandbox —
only stdout enters context.

### WebFetch

WebFetch is denied entirely. The hook extracts the URL and tells you
to use `ctx_index(url, source)` instead. Then `ctx_search(queries)` to
query the indexed content.

## REDIRECTED tools — use sandbox equivalents

### Bash shell commands

`.claude/rules/bash-routing.md` owns this, enforced by
`.claude/hooks/pre-bash-route.sh`.

### Read for analysis

`.claude/rules/read-routing.md` owns this.

## Tool selection hierarchy

1. **GATHER**: `ctx_batch(commands, queries)` — primary tool. `commands`
    is a list of shell command strings; runs all of them, auto-indexes
    output, returns search results. ONE call replaces 30+ individual calls.
2. **FOLLOW-UP**: `ctx_search(queries: ["q1", "q2", ...])` — query
    indexed content. Pass ALL questions as one array in ONE call.
3. **PROCESSING**: `ctx_execute(language, code)` — sandbox execution in
    the project directory. Add `file` to hand the code one file's path in
    `$CTX_FILE`. Only stdout enters context.
4. **WEB**: `ctx_index(url, source)` then `ctx_search(queries)` — fetch,
    chunk, index, query. Raw HTML never enters context.
5. **INDEX**: `ctx_index(path | content, source)` — store a file, folder
    or text in the FTS5 knowledge base for later search.

## Subagent routing

When spawning subagents (Agent/Task tool), the routing block is
automatically injected into their prompt. Bash-type subagents are
upgraded to general-purpose so they have access to MCP tools. Do NOT
manually instruct subagents about context-mode.

## Index labels

When indexing content, use descriptive source labels so others can
`ctx_search(source: "label")` later.

## ctx commands

| Command       | Action                                                                                |
|---------------|---------------------------------------------------------------------------------------|
| `ctx stats`   | Call the `ctx_stats` MCP tool and display the full output verbatim                    |
| `ctx doctor`  | Call the `ctx_doctor` MCP tool, run the returned shell command, display as checklist  |
| `ctx upgrade` | Call the `ctx_upgrade` MCP tool, run the returned shell command, display as checklist |
