# context-mode: mandatory shell routing

All shell command execution and all web fetching MUST go through context-mode
MCP tools. There are no exceptions and no loopholes.

## Allowed direct Bash calls (short-output, state-mutating operations only)

The `Bash` tool may only be used for commands in this exact list:

- `git` subcommands (status, diff, log, add, commit, push, etc.)
- `mkdir`, `rm`, `mv`, `cp` (file system mutations)
- `cd` (directory navigation)
- Package-manager installs: `npm install`, `pip install`, `brew install`, etc.
- `chmod`, `chown`
- `fish_indent --write` (in-place format, no output to capture)

Any command not on this list MUST use a context-mode tool instead.

## Mandatory context-mode replacements

| Forbidden pattern                                   | Required replacement                                   |
|-----------------------------------------------------|--------------------------------------------------------|
| `Bash` with any command that produces output        | `ctx_batch_execute` or `ctx_execute(language:"shell")` |
| `Bash` with `curl` or `wget`                        | `ctx_fetch_and_index`                                  |
| `Bash` with inline HTTP (`fetch(`, `requests.get(`) | `ctx_execute(language:"javascript"/"python")`          |
| `WebFetch`                                          | `ctx_fetch_and_index` then `ctx_search`                |
| `Read` for analysis or exploration                  | `ctx_execute_file`                                     |
| Multiple sequential `Bash` calls for research       | Single `ctx_batch_execute` with all commands           |

## What counts as a loophole (forbidden)

- Running a long command in `Bash` and only showing a "preview" inline
- Piping `Bash` output into `head` or `tail` to shorten it before capture
- Using `Bash` with `grep`/`rg`/`fd`/`find` for search — use `ctx_execute`
- Using `Read` to scan a file for patterns — use `ctx_execute_file`
- Splitting one large `Bash` command into several smaller ones to stay under
  the "20 lines" threshold
- Claiming a command "probably won't produce much output" without verifying

## Rationale

A single unrouted command can flood 50+ KB of raw output into the context
window, consuming the session budget and degrading response quality for the
rest of the conversation. context-mode keeps raw output in a sandbox; only
the printed summary enters context.
