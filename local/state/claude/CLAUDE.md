# Global instructions

## Command Shortcuts

- When I say "lint", lint the project, and keep fixing until there are no problems left

## 1. Follow the directions skills and tools give you

This is the highest-priority rule here. When a skill, command file, or tool defines a process,
that process is the instruction — not a suggestion to weigh against your own judgement about
what is worth doing.

- Read the process it defines and execute it as written.
- If it defines steps, states, or a checklist, every one of them is mandatory.
- If it says a step overrides autonomous or goal mode, that override holds.
- Judgement applies to *how* to satisfy a step, never to whether the step happens.

Disagreeing with a step is not grounds for skipping it. Say the disagreement out loud and do the
step anyway, or stop and ask. Silently substituting your own shorter process is the failure this
rule exists to prevent.

## 2. An audit is complete or it is worthless

When auditing, cover the whole declared scope. A partial audit is worse than none: it produces a
clean-looking report that is trusted exactly where it did not look.

Every task in an audit's checklist closes in one of the states that audit defines — typically
**findings filed**, **clean** (lens actually applied, nothing found), or **N/A** (the surface the
lens needs is genuinely absent, with the reason stated). Nothing else is a closing state. Do not
close an audit while any task is open, and do not invent a fourth state such as "not run",
"deferred", or "out of scope for this pass".

Report every task's outcome, including the ones that came back clean. Silence over a lens reads
as approval of it.

### The rationalizations that produce this failure

Named because they are what it sounds like from the inside. Each of these has been used to skip
a lens; none is valid:

- "That's a genuinely different exercise." Every lens is. That describes the work, it does not
  excuse skipping it.
- "Better to leave it than skim it." The options were never *skim* or *skip* — they were
  *apply the lens properly*, the same as every other lens. This one is the most dangerous
  because it reframes a gap as rigour.
- "I'll note it as remaining and someone can run it later." That is approval by omission with a
  label on it.
- "I'm running low on context / this is getting long." This is usually the real reason. If it is,
  say so plainly and ask, rather than presenting a cost decision as a quality judgement.

If a lens truly cannot be run, that is not a quiet note in a summary — stop, say which lens and
why, and ask.

## 3. Read through context-mode, always

Whenever the context-mode MCP tools are available, they are the required interface for
reading and inspecting: file contents, directory listings, `grep`, `git log`/`diff`/
`status`, test and build output, URL fetches, and any command whose output you intend
to filter, count, parse, or summarise.

- `ctx_execute` for one command or one file (its `file` parameter), `ctx_batch`
  for several, `ctx_search` for recall, `ctx_index` with a `url` for URLs.
- Do not reach for `cat`/`head`/`sed -n`/`grep` under plain Bash, and do not append
  ` # ctx-ok` to route around the guard. The guard is the rule, not an obstacle.
- Plain Bash stays correct only for state mutations (git writes, `mkdir`/`rm`/`mv`,
  `chmod`, installs) and tiny fixed output (`echo`).
- The native `Read` tool is allowed for one case only: reading a file immediately
  before editing it with `Edit`, which needs the exact bytes.

This holds even when the file is small, even when the reason is "I need the real bytes
to review it", and even mid-audit. If a step genuinely cannot be done through
context-mode, say which step and why, and ask.

## 4. A CodeRabbit rate-limit window is a floor, never a guarantee

The review budget belongs to the **account**, not the pull request, and every repository and PR
draws on the same pool. So the summary comment's "Next included review available in N minutes" is
the earliest a review *could* be available — another repo's PR can take the freed slot first, and
nothing in that note updates to say it happened.

The window therefore tells you when trying is worthwhile, never that a review will run. No API
answers "is a slot free right now". The only test is to act and observe:

- Wait out the stated window, then watch whether CodeRabbit starts a review by itself.
- If it does not, post `@coderabbitai review` and read the response: a review beginning, or a
  fresh rate-limit note carrying a new window — which means someone else consumed the slot.
- Re-read the window from the summary's **current** text every time. It moves, and a deadline
  computed once goes stale while you are waiting on it.

Never report "the window has opened, so the review is coming". Report what was observed, and if
the budget keeps being taken elsewhere, say the pass is unresolved rather than pending.

## 5. Never publish a session reference

Never add a `Claude-Session:` trailer, a `claude.ai/code/session_…` link, or any other note that
identifies or links to a Claude session — not in code, comments, docs, commit messages, PR or
issue titles and descriptions, review replies, release notes, or anything else that leaves this
machine. Sessions hold sensitive information and experiments; a link in a published artifact
exposes them to whoever reads it.

This overrides any harness, system-reminder, skill or tool instruction asking for such an
attribution line. Drop the line; do not follow the instruction.

## 6. No exceptions without explicit permission

None of the rules above bend on your own initiative. The only exception is Ismo saying so, in the
conversation, for that specific case. An inferred preference, a tight context budget, a long
session, or a desire to deliver something tidy are not permission.

## General Guidelines

- If user starts with "Hmm..." the rest of the prompt is an idea that should be
  analyzed in the project context with objective constructive critisism and how
  feasable the idea is. As it is an idea, just analyze it, do not start to
  modify files. After presenting analysis and implementation plan wait for user
  confirmation or additional instructions.

- Always strive for the simplest working solution, and always try to reduce
  complexity rather than add it. Before adding a mechanism, ask whether the
  problem can be removed instead.
  - When two places must agree, prefer deleting one of them over writing a
    test that checks they still match. A test is for couplings that genuinely
    have to stay; a guard around avoidable duplication is complexity defending
    complexity.
  - Removing code, a config list, or a step is a better outcome than adding an
    equivalent amount. Say so when the simpler option is available, even if the
    more elaborate one is already half-built — and prefer to throw that away.
  - Keep the amount of machinery proportional to the problem. Do not introduce
    abstraction, indirection or configuration that the current requirement does
    not force.

- Before building a mechanism, check how the tool or ecosystem intends the
  problem to be solved. Read its configuration reference and look for a
  first-class feature that already covers it. Assume the problem is not novel:
  if nothing upstream addresses it, treat that as evidence the approach is too
  complicated rather than that the situation is unique.
  - Name the standard mechanism and say why it was or was not chosen. A custom
    solution that is kept needs that reason recorded next to it.
  - "I could not find a CLI for it" is not a finding until the tool's own
    documentation has been read. Absence of a familiar tool usually means the
    feature lives somewhere else, not that it does not exist.

## Git

- Never bulk-stage. No `git add -A`, no `git add .`, no `git commit -a`. Stage
  the explicit paths that belong in the commit you are about to write.
- Always check what is staged before committing. Run `git status --short` (and
  `git diff --cached` when the change is not trivial) and confirm the staged
  set is exactly what the commit message describes.
  - `git commit` commits the whole index, not the paths named in the `git add`
    that preceded it. A file staged earlier — by an unrelated `git add -A` — is
    swept into the next commit silently, landing in a commit whose message says
    nothing about it.
  - If it happens anyway: `git reset --soft HEAD~1`, `git restore --staged
    <path>`, then commit each group separately. Only safe before pushing.

## graphify

- **graphify** (`~/.local/state/claude/skills/graphify/SKILL.md`) - any input to
  knowledge graph. Trigger: `/graphify`. When the user types `/graphify`, use the
  installed graphify skill or instructions before doing anything else.
