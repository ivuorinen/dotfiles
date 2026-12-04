// Blocks the git mandates of the global RULES.md that a tool call shows before it runs.
// The rules are prose in every project; in this repo Claude Code enforces the same
// class with .claude/hooks/lib/bash-policy.sh, which omp never runs.
//
// Every tool call's command text is read (bash `command`, eval and ctx_execute `code`,
// ctx_batch `commands`), so a git command cannot slip through by changing tools.
//
// It reads text, not a parsed command. The text is split into simple commands on
// unquoted separators and quoted strings are blanked before the git checks, so a
// commit message or a search pattern that names a banned command passes. A quoted
// string is checked as a command of its own only when something runs it: `sh(...)`,
// subprocess and child_process calls, `bash -c '...'`, a `sh`/`$` tagged template.
// Aliases, variables, `git -c` config (alias.*, core.hooksPath), a message read from a
// file (-F), argument lists and generated commands all get through. It stops an honest
// mistake, not an agent working around it; the rule itself still binds.
// tests/pi-git-policy.bats holds the cases it must block and must let through.

interface ToolCallEvent {
  input?: { command?: unknown; code?: unknown; commands?: unknown }
}

interface PiApi {
  on: (...args: unknown[]) => void
}

interface GitBan {
  subcommands: string[]
  flags: RegExp
  reason: string
}

const LITERAL = /'([^']*)'|"((?:[^"\\]|\\.)*)"|`([^`]*)`/g
// What precedes a quoted string that is run as a command: a call, or `sh -c`.
// Each leading class leaves out the letter that follows it, so a failed match
// has one way to split the flags instead of quadratically many.
const CALL_RUNNER =
  /\b(?:sh|bash|system|popen|Popen|run|call|check_call|check_output|exec|execSync|spawnSync)\s*\(\s*$/
const SHELL_RUNNER = /\b(?:ba|z|da)?sh\s+-[abd-z]*c[a-z]*\s+$/
const TEMPLATE_RUNNER = /(?:\bsh|\$)$/
const NO_VERIFY_CALL =
  /\bcommit\s*\([^)]*\b(?:no_verify\s*=\s*True|noVerify\s*:\s*true)\b/
// A trailer starts a message line, so a subject that names the trailer passes.
// Under the m flag `^` is every line start, and the spaces before the trailer
// exclude line breaks, so a run of blank lines is not retried from every one.
const SESSION_REFERENCE =
  /(?:^|\\n|['"`])[^\S\r\n]*Claude-Session:|claude\.ai\/code\/session_/m
const PUBLISHING_COMMAND =
  /\bgit\b[^\n]*\b(?:commit|tag|notes)\b|\bgh\s+(?:pr|issue|release)\s+(?:create|edit|comment)\b|\bcommit\s*\(/
const MAX_NESTING = 3

const GIT_BANS: GitBan[] = [
  {
    subcommands: ['commit', 'push', 'merge', 'am', 'rebase'],
    flags: /\s--no-verify(?=[\s)]|$)/,
    reason:
      '--no-verify skips the git hooks (lint, commitlint, secret scan); let them run',
  },
  {
    subcommands: ['commit'],
    flags: /\s-[a-mo-zA-Z]*n[a-zA-Z]*(?=[\s)]|$)/,
    reason: 'git commit -n skips the git hooks; let them run',
  },
  {
    subcommands: ['add'],
    flags: /\s(?:--all|-[a-zB-Z]*A[a-zA-Z]*|\.|:\/)(?=[\s)]|$)/,
    reason: 'git add -A, --all and . stage the whole tree; stage the explicit paths',
  },
  {
    subcommands: ['commit'],
    flags: /\s(?:--all|-[b-zA-Z]*a[a-zA-Z]*)(?=[\s)]|$)/,
    reason: 'git commit -a and --all commit every tracked change; stage explicit paths',
  },
]

/** Simple commands of a text, split on separators outside quotes so a message's lines stay whole. */
function segments(text: string): string[] {
  const parts: string[] = []
  let start = 0
  let quote = ''
  for (let i = 0; i < text.length; i++) {
    const c = text.charAt(i)
    if (quote) {
      if (c === '\\' && quote === '"') i++
      else if (c === quote) quote = ''
    } else if (c === "'" || c === '"' || c === '`') {
      quote = c
    } else if (c === ';' || c === '|' || c === '&' || c === '\n') {
      parts.push(text.slice(start, i))
      start = i + 1
    }
  }
  parts.push(text.slice(start))
  return parts
}

/** The quoted strings in a segment that something runs as a command. */
function commandLiterals(segment: string): string[] {
  const found: string[] = []
  for (const match of segment.matchAll(LITERAL)) {
    const before = segment.slice(0, match.index)
    const template = match[3] !== undefined
    const run = template
      ? TEMPLATE_RUNNER.test(before)
      : CALL_RUNNER.test(before) || SHELL_RUNNER.test(before)
    if (run) {
      found.push(match[1] ?? match[2] ?? match[3] ?? '')
    }
  }
  return found
}

/** The arguments after `git <subcommand>` in a segment, or undefined when it is another command. */
function gitArguments(segment: string, subcommands: string[]): string | undefined {
  for (const git of segment.matchAll(/\bgit(?=\s)/g)) {
    // The global options before the subcommand (-C dir, -c k=v, --x=y) are skipped
    // a word at a time, so no regex repeats a group of quantified tokens, and the
    // subcommand is a whole word: `commit-tree` is never `commit`.
    const start = git.index + git[0].length
    const words = [...segment.slice(start).matchAll(/\S+/g)]
    let i = 0
    let word = words.at(i)
    while (word?.[0].startsWith('-')) {
      i += word[0] === '-C' || word[0] === '-c' ? 2 : 1
      word = words.at(i)
    }
    if (word && subcommands.includes(word[0])) {
      return segment.slice(start + word.index + word[0].length)
    }
  }
  return undefined
}

/** Why one simple command breaks a mandate by itself, before the strings it runs are checked. */
function directViolation(segment: string): string | undefined {
  // Quoted strings emptied, so message and pattern words never read as flags.
  const bare = segment.replace(LITERAL, "''")
  if (NO_VERIFY_CALL.test(bare)) {
    return "no_verify skips the git hooks in omp's commit helper; let them run"
  }
  if (PUBLISHING_COMMAND.test(bare) && SESSION_REFERENCE.test(segment)) {
    return 'session references (Claude-Session: trailers, claude.ai session links) never leave the machine; drop the line'
  }
  for (const ban of GIT_BANS) {
    const args = gitArguments(bare, ban.subcommands)
    if (args !== undefined && ban.flags.test(args)) return ban.reason
  }
  return undefined
}

/** Why a command text breaks a RULES.md git mandate, or undefined when it does not. */
function violation(text: string, depth = 0): string | undefined {
  for (const segment of segments(text)) {
    const reason = directViolation(segment)
    if (reason) return reason
    if (depth >= MAX_NESTING) continue
    for (const inner of commandLiterals(segment)) {
      const nested = violation(inner, depth + 1)
      if (nested) return nested
    }
  }
  return undefined
}

/**
 * Registers the pre-execution check; a throwing handler makes omp block the call.
 * The handler is synchronous: omp awaits whatever a handler returns, and a
 * Promise around an answer computed in place only costs a microtask per call.
 * eslint-plugin takes the factory's one argument and the object its handler
 * returns for an ESLint rule.
 */
// eslint-disable-next-line eslint-plugin/prefer-object-rule, eslint-plugin/require-meta-type, eslint-plugin/prefer-message-ids, eslint-plugin/require-meta-schema
export default function gitPolicy(pi: PiApi) {
  pi.on('tool_call', (event: ToolCallEvent) => {
    const input = event.input ?? {}
    const commands = Array.isArray(input.commands) ? input.commands : []
    for (const text of [input.command, input.code, ...commands]) {
      if (typeof text !== 'string') continue
      const reason = violation(text)
      if (reason) return { block: true, reason: `git-policy: ${reason}` }
    }
    return undefined
  })
}
