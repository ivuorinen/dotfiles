#!/usr/bin/env bats
#
# Coverage for the remaining .claude/hooks/ scripts — the advisory and
# housekeeping half of the chain, which the dedicated files
# (pre-bash-route, pre-edit-block, pre-ctx-write-guard, pre-rules-lint,
# post-tool-context-mode-check, protected-paths-parity) do not reach.
#
# None of these block a tool call, which is exactly why they need tests: a
# non-blocking hook that stops working fails silently. There is no red gate to
# notice that the formatter stopped formatting or the failure log stopped
# logging.

bats_require_minimum_version 1.5.0

setup()
{
  # Fixture repos must not inherit commit.gpgsign from the developer's global
  # config: the signing key lives in 1Password, so a locked vault makes every
  # fixture commit block for 60s and then fail with "failed to write commit
  # object". That made the suite's result depend on the vault's lock timer.
  # Overriding only this one key leaves global user.name/email intact.
  #
  # maintenance.auto=false: every commit runs `git maintenance run --auto`,
  # which takes .git/objects/maintenance.lock and then daemonizes (the
  # maintenance.autoDetach default), so a child is still working in .git
  # after setup returns. A test that exits at once reaches teardown's rm -rf
  # while it runs, and rm fails with "Directory not empty".
  export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false \
    GIT_CONFIG_KEY_1=maintenance.auto GIT_CONFIG_VALUE_1=false

  # Fixture repos must not inherit the caller's git environment either. git
  # exports GIT_INDEX_FILE (and friends) to its hooks whenever the commit uses
  # a temporary index — `git commit <path>` and `git-hunk commit` both do — so
  # the pre-commit suite runs with them set. A fixture repo that inherits them
  # writes its trees against the outer repo's index and dies with
  # "invalid object … Error building trees". Without this the suite is green
  # standalone and red from the very hook that is supposed to gate it.
  unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR GIT_PREFIX

  # Copilot CLI sets these in its hooks, and async-bats.sh runs this suite from
  # one; inherited, they would switch the Claude-only hooks off mid-test.
  unset COPILOT_PROJECT_DIR COPILOT_HOOK_DIR

  HOOKS="${BATS_TEST_DIRNAME}/../.claude/hooks"
  WORK="$(mktemp -d)"
  export HOOKS WORK
}

teardown()
{
  rm -rf "$WORK"
}

# Most of these take a PostToolUse payload naming one file.
with_path()
{
  jq -cn --arg fp "$1" '{tool_input: {file_path: $fp}}'
}

# --- post-edit-lint.sh ----------------------------------------------------

# The validate skills ran only when invoked (agent-hooks-5c0be1dd); the hook
# runs them on every edit and feeds failures back with exit 2.
@test "post-edit-lint: an unquoted expansion in a shell script is reported" {
  command -v shellcheck > /dev/null || skip "shellcheck not installed"
  printf '#!/usr/bin/env bash\necho $foo\n' > "$WORK/s.sh"
  run -2 bash -c 'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' _ "$WORK/s.sh" "$HOOKS/post-edit-lint.sh"
  [[ "$output" == *"SC2086"* ]]
}

@test "post-edit-lint: a clean shell script passes" {
  command -v shellcheck > /dev/null || skip "shellcheck not installed"
  printf '#!/usr/bin/env bash\necho "$1"\n' > "$WORK/s.sh"
  run -0 bash -c 'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' _ "$WORK/s.sh" "$HOOKS/post-edit-lint.sh"
}

# CR-003, CR-004, CR-009: the 200-line guideline overran three times.
@test "post-edit-lint: a CLAUDE.md over 200 lines is reported" {
  mkdir -p "$WORK/d"
  seq 201 > "$WORK/d/CLAUDE.md"
  run -2 bash -c 'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' _ "$WORK/d/CLAUDE.md" "$HOOKS/post-edit-lint.sh"
  [[ "$output" == *"201 lines > 200"* ]]
  seq 200 > "$WORK/d/CLAUDE.md"
  run -0 bash -c 'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' _ "$WORK/d/CLAUDE.md" "$HOOKS/post-edit-lint.sh"
}

# The root instruction file is AGENTS.md, so the same limit applies to it.
@test "post-edit-lint: an AGENTS.md over 200 lines is reported" {
  mkdir -p "$WORK/d"
  seq 201 > "$WORK/d/AGENTS.md"
  run -2 bash -c 'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' _ "$WORK/d/AGENTS.md" "$HOOKS/post-edit-lint.sh"
  [[ "$output" == *"201 lines > 200"* ]]
}

# pre-rules-lint.sh cannot apply a Copilot patch, so the rule check runs again
# after the write.
@test "post-edit-lint: a hedged rule file is reported" {
  mkdir -p "$WORK/.claude/rules"
  printf -- '---\ndescription: "x"\n---\n\n# x\n\nYou should do this.\n' > "$WORK/.claude/rules/x.md"
  run -2 bash -c 'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' _ "$WORK/.claude/rules/x.md" "$HOOKS/post-edit-lint.sh"
  [[ "$output" == *"hedge words"* ]]
}

# --- Copilot CLI ------------------------------------------------------------
# Copilot runs these registrations too. Its apply_patch arrives as Edit with the
# patch text as tool_input, and it reads post-tool feedback only from
# additionalContext JSON on stdout (lib/host.sh).

# copilot_patch PATH... — an apply_patch payload updating each PATH.
copilot_patch()
{
  local p="*** Begin Patch"$'\n' f
  for f in "$@"; do p+="*** Update File: $f"$'\n'"@@"$'\n'; done
  jq -cn --arg p "${p}*** End Patch" '{tool_name: "Edit", tool_input: $p}'
}

@test "copilot: post-edit-lint checks every patched file and reports as additionalContext" {
  command -v shellcheck > /dev/null || skip "shellcheck not installed"
  printf '#!/usr/bin/env bash\necho $foo\n' > "$WORK/a.sh"
  printf '#!/usr/bin/env bash\necho $bar\n' > "$WORK/b.sh"
  run -0 env COPILOT_PROJECT_DIR="$WORK" bash -c 'printf "%s" "$1" | bash "$2"' _ \
    "$(copilot_patch "$WORK/a.sh" "$WORK/b.sh")" "$HOOKS/post-edit-lint.sh"
  ctx=$(printf '%s' "$output" | jq -r '.additionalContext')
  [[ "$ctx" == *"a.sh"*"SC2086"* ]]
  [[ "$ctx" == *"b.sh"* ]]
}

@test "copilot: post-edit-format formats a patched file" {
  command -v shfmt > /dev/null || skip "shfmt not installed"
  printf '#!/usr/bin/env bash\nif true; then\n        echo deep\nfi\n' > "$WORK/s.sh"
  run -0 env COPILOT_PROJECT_DIR="$WORK" bash -c 'printf "%s" "$1" | bash "$2"' _ \
    "$(copilot_patch "$WORK/s.sh")" "$HOOKS/post-edit-format.sh"
  grep -q '^  echo deep$' "$WORK/s.sh"
}

@test "copilot: post-edit-config-warn notes arrive as additionalContext" {
  : > "$WORK/biome.json"
  run -0 env COPILOT_HOOK_DIR="$WORK" bash -c 'printf "%s" "$1" | bash "$2"' _ \
    "$(copilot_patch "$WORK/biome.json")" "$HOOKS/post-edit-config-warn.sh"
  [[ "$(printf '%s' "$output" | jq -r '.additionalContext')" == *"Formatter/linter config changed"* ]]
}

@test "copilot: post-edit-dotbot-validate reports a malformed config as additionalContext" {
  command -v yamllint > /dev/null || python3 -c 'import yaml' 2> /dev/null \
    || skip "no yamllint and no PyYAML — nothing can validate"
  printf -- '- link:\n    ~/.foo: bar\n  bad indent here: [\n' > "$WORK/install.conf.yaml"
  run -0 env COPILOT_PROJECT_DIR="$WORK" bash -c 'printf "%s" "$1" | bash "$2"' _ \
    "$(copilot_patch "$WORK/install.conf.yaml")" "$HOOKS/post-edit-dotbot-validate.sh"
  [[ "$(printf '%s' "$output" | jq -r '.additionalContext')" == *"install.conf.yaml"* ]]
}

# BASH_OK lives in pre-bash-route.sh, which Copilot does not run; a Copilot
# prompt recorded here would authorise a concurrent Claude session's escape.
@test "copilot: prompt-record leaves the Claude record alone" {
  mkdir -p "$WORK/.claude"
  printf 'earlier claude prompt' > "$WORK/.claude/.last-prompt"
  run -0 bash -c 'printf "{\"prompt\":\"run cat please\"}" | CLAUDE_PROJECT_DIR="$1" COPILOT_PROJECT_DIR="$1" bash "$2"' \
    _ "$WORK" "$HOOKS/prompt-record.sh"
  [ "$(cat "$WORK/.claude/.last-prompt")" = "earlier claude prompt" ]
}

# Copilot kills a hook after 30 seconds and has no async: these two would only
# stall it.
@test "copilot: stop-lint-gate and async-bats no-op" {
  mkdir -p "$WORK/bin" "$WORK/tests"
  printf '#!/bin/sh\necho ran >> "%s"\nexit 1\n' "$WORK/ran" > "$WORK/bin/mise"
  cp "$WORK/bin/mise" "$WORK/bin/bats"
  chmod +x "$WORK/bin/mise" "$WORK/bin/bats"
  : > "$WORK/tests/demo.bats"
  run -0 env PATH="$WORK/bin:$PATH" CLAUDE_PROJECT_DIR="$WORK" COPILOT_PROJECT_DIR="$WORK" \
    bash "$HOOKS/stop-lint-gate.sh"
  run -0 env PATH="$WORK/bin:$PATH" CLAUDE_PROJECT_DIR="$WORK" COPILOT_HOOK_DIR="$WORK" bash -c \
    'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' _ "$WORK/demo" "$HOOKS/async-bats.sh"
  [ -z "$output" ]
  [ ! -e "$WORK/ran" ]
}

# --- prompt-record.sh -----------------------------------------------------

@test "prompt-record: writes the prompt 0600 for the BASH_OK check" {
  mkdir -p "$WORK/.claude"
  run -0 bash -c 'printf "{\"prompt\":\"run cat please\"}" | CLAUDE_PROJECT_DIR="$1" bash "$2"' _ "$WORK" "$HOOKS/prompt-record.sh"
  [ "$(cat "$WORK/.claude/.last-prompt")" = "run cat please" ]
  # GNU first: on Linux `stat -f` is filesystem status, not a format string, so
  # it prints a block of filesystem info and the BSD-first order appends the
  # real mode to that noise. BSD stat rejects -c on stderr with no stdout, so
  # this order is safe on macOS (audit-96494642 fixed the same idiom in
  # tests/dfm.bats and tests/theme-lib.bats).
  [ "$(stat -c '%a' "$WORK/.claude/.last-prompt" 2> /dev/null || stat -f '%Lp' "$WORK/.claude/.last-prompt")" = "600" ]
}

# --- post-edit-config-warn.sh -------------------------------------------
# Advisory only: a formatter config change is repo-wide, so it earns a note
# on stderr. It must never block, or editing .editorconfig would be
# impossible.

@test "post-edit-config-warn: warns on a formatter config, without blocking" {
  for f in .editorconfig biome.json .prettierrc.json .shellcheckrc stylua.toml .yamllint.yml; do
    : > "$WORK/$f"
    run -0 bash -c 'with_path() { jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}"; }; with_path "$1" | bash "$2"' \
      _ "$WORK/$f" "$HOOKS/post-edit-config-warn.sh"
    [[ "$output" == *"Formatter/linter config changed"* ]]
  done
}

@test "post-edit-config-warn: stays silent for ordinary files" {
  : > "$WORK/notes.md"
  run -0 bash -c 'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' \
    _ "$WORK/notes.md" "$HOOKS/post-edit-config-warn.sh"
  [ -z "$output" ]
}

@test "post-edit-config-warn: a missing file is not an error" {
  run -0 bash -c 'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' \
    _ "$WORK/.editorconfig-that-does-not-exist" "$HOOKS/post-edit-config-warn.sh"
}

# --- post-edit-dotbot-validate.sh ---------------------------------------
# Scoped to install.conf.yaml. This one DOES block (exit 2) — a malformed
# dotbot config breaks ./install, and the failure would otherwise appear far
# from the edit that caused it.

# Needs a validator present. This previously "passed" on macOS for the wrong
# reason: PyYAML was missing, the ImportError exited 2, and the assertion read
# that as a rejection of the YAML.
@test "post-edit-dotbot-validate: rejects malformed install.conf.yaml" {
  command -v yamllint > /dev/null || python3 -c 'import yaml' 2> /dev/null \
    || skip "no yamllint and no PyYAML — nothing can validate"
  printf -- '- link:\n    ~/.foo: bar\n  bad indent here: [\n' > "$WORK/install.conf.yaml"
  run -2 bash -c 'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' \
    _ "$WORK/install.conf.yaml" "$HOOKS/post-edit-dotbot-validate.sh"
  [[ "$output" == *"install.conf.yaml"* ]]
}

@test "post-edit-dotbot-validate: accepts a well-formed install.conf.yaml" {
  printf -- '---\n- defaults:\n    link:\n      relink: true\n- link:\n    ~/.bashrc: base/bashrc\n' \
    > "$WORK/install.conf.yaml"
  run -0 bash -c 'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' \
    _ "$WORK/install.conf.yaml" "$HOOKS/post-edit-dotbot-validate.sh"
}

# The repo's real install.conf.yaml must pass its own validator. The hook is
# scoped to `*install.conf.yaml`, so this covers that file alone —
# dotbot-links.yaml is never handed to it and asserting on it here would be
# theatre. Its YAML is covered by the yamllint hook instead.
@test "post-edit-dotbot-validate: the repo's own install.conf.yaml validates" {
  [ -f "${BATS_TEST_DIRNAME}/../install.conf.yaml" ]
  run -0 bash -c 'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' \
    _ "${BATS_TEST_DIRNAME}/../install.conf.yaml" "$HOOKS/post-edit-dotbot-validate.sh"
}

# The reason the two accept-tests above failed in CI: with no yamllint and no
# PyYAML the hook reported "YAML parse error ... ModuleNotFoundError" and
# exited 2, blocking a perfectly valid config. A missing parser means the file
# is unvalidated, not invalid.
@test "post-edit-dotbot-validate: a missing parser does not fail the edit" {
  mkdir -p "$WORK/bin"
  # python3 that has no yaml module, and a PATH with no yamllint.
  cat > "$WORK/bin/python3" << 'EOF'
#!/usr/bin/env bash
echo "ModuleNotFoundError: No module named 'yaml'" >&2
exit 1
EOF
  chmod +x "$WORK/bin/python3"
  # PATH holds only what the hook and this harness run — never /usr/bin,
  # where a distro yamllint lives (CI installs one), which would make the
  # "missing parser" path unreachable.
  local tool
  for tool in bash env jq; do
    ln -s "$(command -v "$tool")" "$WORK/bin/$tool"
  done
  printf -- '---\n- link:\n    ~/.bashrc: base/bashrc\n' > "$WORK/install.conf.yaml"
  run -0 "$WORK/bin/env" PATH="$WORK/bin" bash -c \
    'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' \
    _ "$WORK/install.conf.yaml" "$HOOKS/post-edit-dotbot-validate.sh"
  # Silence would be worse: a skipped check must not look like a passed one.
  [[ "$output" == *"not validated"* ]]
}

@test "post-edit-dotbot-validate: ignores yaml that is not a dotbot config" {
  printf 'this: [is, broken\n' > "$WORK/other.yaml"
  run -0 bash -c 'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' \
    _ "$WORK/other.yaml" "$HOOKS/post-edit-dotbot-validate.sh"
}

# --- pre-graphify-nudge.sh ----------------------------------------------
# Emits PreToolUse JSON carrying a one-line tip. It is paid per tool call, so
# the contract is: silent and free when there is no graph, one short line when
# there is.

@test "pre-graphify-nudge: silent when no graph exists" {
  run -0 env CLAUDE_PROJECT_DIR="$WORK" bash "$HOOKS/pre-graphify-nudge.sh" read
  [ -z "$output" ]
}

@test "pre-graphify-nudge: emits valid hook JSON when a graph exists" {
  mkdir -p "$WORK/graphify-out"
  : > "$WORK/graphify-out/graph.json"
  run -0 env CLAUDE_PROJECT_DIR="$WORK" bash "$HOOKS/pre-graphify-nudge.sh" read
  # Must be parseable and carry the documented event name, or Claude Code
  # discards it silently.
  [ "$(printf '%s' "$output" | jq -r '.hookSpecificOutput.hookEventName')" = "PreToolUse" ]
  [[ "$(printf '%s' "$output" | jq -r '.hookSpecificOutput.additionalContext')" == *"raw reads"* ]]
}

@test "pre-graphify-nudge: the search mode names grep, not reads" {
  mkdir -p "$WORK/graphify-out"
  : > "$WORK/graphify-out/graph.json"
  run -0 env CLAUDE_PROJECT_DIR="$WORK" bash "$HOOKS/pre-graphify-nudge.sh" search
  [[ "$(printf '%s' "$output" | jq -r '.hookSpecificOutput.additionalContext')" == *"raw grep"* ]]
}

@test "pre-graphify-nudge: never emits a permissionDecision" {
  mkdir -p "$WORK/graphify-out"
  : > "$WORK/graphify-out/graph.json"
  run -0 env CLAUDE_PROJECT_DIR="$WORK" bash "$HOOKS/pre-graphify-nudge.sh" read
  # It adds context; a decision here would silently gate every Read and Bash.
  [ "$(printf '%s' "$output" | jq -r '.hookSpecificOutput.permissionDecision // "none"')" = "none" ]
}

@test "pre-graphify-nudge: silent under Copilot CLI even when a graph exists" {
  mkdir -p "$WORK/graphify-out"
  : > "$WORK/graphify-out/graph.json"
  run -0 env CLAUDE_PROJECT_DIR="$WORK" COPILOT_PROJECT_DIR="$WORK" bash "$HOOKS/pre-graphify-nudge.sh" read
  [ -z "$output" ]
  run -0 env CLAUDE_PROJECT_DIR="$WORK" COPILOT_HOOK_DIR="$WORK" bash "$HOOKS/pre-graphify-nudge.sh" search
  [ -z "$output" ]
}

# --- log-failures.sh ----------------------------------------------------

@test "log-failures: appends one JSON line per failure" {
  mkdir -p "$WORK/.claude"
  run -0 bash -c 'printf "%s" "$1" | CLAUDE_PROJECT_DIR="$2" bash "$3"' _ \
    '{"tool_name":"Bash","error":"boom"}' "$WORK" "$HOOKS/log-failures.sh"
  [ -f "$WORK/.claude/hook-failures.log" ]
  [ "$(wc -l < "$WORK/.claude/hook-failures.log")" -eq 1 ]
  [ "$(jq -r '.tool' < "$WORK/.claude/hook-failures.log")" = "Bash" ]
  [ "$(jq -r '.error' < "$WORK/.claude/hook-failures.log")" = "boom" ]
  # The timestamp is what makes the log usable; an entry without one is noise.
  [[ "$(jq -r '.time' < "$WORK/.claude/hook-failures.log")" == 20[0-9][0-9]-* ]]
}

@test "log-failures: tail-rotates at the 1000-line cap" {
  mkdir -p "$WORK/.claude"
  # Seed past the cap so the next append triggers rotation.
  for i in $(seq 1 1005); do printf '{"n":%d}\n' "$i"; done > "$WORK/.claude/hook-failures.log"
  run -0 bash -c 'printf "%s" "$1" | CLAUDE_PROJECT_DIR="$2" bash "$3"' _ \
    '{"tool_name":"Edit","error":"x"}' "$WORK" "$HOOKS/log-failures.sh"
  [ "$(wc -l < "$WORK/.claude/hook-failures.log")" -eq 1000 ]
  # Rotation keeps the tail, so the newest entry has to survive it.
  [ "$(tail -1 "$WORK/.claude/hook-failures.log" | jq -r '.tool')" = "Edit" ]
}

# --- session-start-context.sh -------------------------------------------

@test "session-start-context: reports branch, dirty count and last commit" {
  git init -q "$WORK/repo"
  git -C "$WORK/repo" config user.email t@t.t
  git -C "$WORK/repo" config user.name t
  : > "$WORK/repo/a"
  git -C "$WORK/repo" add a
  git -C "$WORK/repo" commit -qm "feat: first"
  : > "$WORK/repo/dirty"

  run -0 env CLAUDE_PROJECT_DIR="$WORK/repo" bash "$HOOKS/session-start-context.sh"
  [[ "$output" == *"Dotfiles session context"* ]]
  [[ "$output" == *"Branch : "* ]]
  [[ "$output" == *"Dirty  : 1 file(s)"* ]]
  [[ "$output" == *"feat: first"* ]]
}

# It runs before anything else in a session, so a non-repo directory must not
# take the session down with it.
@test "session-start-context: survives a directory that is not a repo" {
  run -0 env CLAUDE_PROJECT_DIR="$WORK" bash "$HOOKS/session-start-context.sh"
  [[ "$output" == *"Branch : unknown"* ]]
}

# --- async-bats.sh ------------------------------------------------------
# Runs the matching test file after an edit. Every exit path is 0: it is a
# convenience, and a missing test file or absent bats must not fail the turn.

@test "async-bats: no matching test file is a silent no-op" {
  run -0 env CLAUDE_PROJECT_DIR="$WORK" bash -c \
    'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' \
    _ "$WORK/local/bin/nonexistent-script" "$HOOKS/async-bats.sh"
  [ -z "$output" ]
}

@test "async-bats: runs the test file matching the edited script" {
  mkdir -p "$WORK/tests"
  # bats is stubbed rather than really invoked. Running bats inside a bats run
  # inherits the parent's BATS_* environment, and on the Ubuntu runner the
  # child parsed no tests at all and printed `1..0` — a green result asserting
  # nothing. The hook's contract is "invoke bats on the matching test file",
  # so the stub records argv and the test checks exactly that.
  mkdir -p "$WORK/bin"
  : > "$WORK/tests/demo-script.bats"
  cat > "$WORK/bin/bats" << 'EOF'
#!/usr/bin/env bash
for a in "$@"; do printf '%s\n' "$a" >> "$STUB_BATS_ARGS"; done
EOF
  chmod +x "$WORK/bin/bats"

  run -0 env PATH="$WORK/bin:$PATH" STUB_BATS_ARGS="$WORK/bats.args" \
    CLAUDE_PROJECT_DIR="$WORK" bash -c \
    'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' \
    _ "$WORK/local/bin/demo-script" "$HOOKS/async-bats.sh"
  grep -Fqx "$WORK/tests/demo-script.bats" "$WORK/bats.args"
  [[ "$output" == *"Running"* ]]
}

@test "async-bats: an empty payload is a no-op" {
  run -0 env CLAUDE_PROJECT_DIR="$WORK" bash -c 'printf "{}" | bash "$1"' _ "$HOOKS/async-bats.sh"
}

# --- post-edit-format.sh ------------------------------------------------
# Dispatches by extension. Each formatter is command -v guarded, so on a host
# missing one the hook must no-op rather than fail.

@test "post-edit-format: formats a shell script in place" {
  command -v shfmt > /dev/null || skip "shfmt not installed"
  printf '#!/usr/bin/env bash\nif true; then\n        echo deep\nfi\n' > "$WORK/s.sh"
  run -0 bash -c 'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' \
    _ "$WORK/s.sh" "$HOOKS/post-edit-format.sh"
  # 8-space indent collapses to the repo's 2.
  grep -q '^  echo deep$' "$WORK/s.sh"
}

# The shebang anchor exists so zsh scripts under */bin/* are not shfmt'd —
# shfmt has no zsh support and mangles (( )) and glob qualifiers.
@test "post-edit-format: leaves a zsh script under bin/ alone" {
  command -v shfmt > /dev/null || skip "shfmt not installed"
  mkdir -p "$WORK/bin"
  printf '#!/usr/bin/env zsh\nif true; then\n        echo deep\nfi\n' > "$WORK/bin/z"
  before="$(cat "$WORK/bin/z")"
  run -0 bash -c 'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' \
    _ "$WORK/bin/z" "$HOOKS/post-edit-format.sh"
  [ "$(cat "$WORK/bin/z")" = "$before" ]
}

@test "post-edit-format: ignores extensions it has no formatter for" {
  printf 'unchanged   content\n' > "$WORK/f.txt"
  run -0 bash -c 'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' \
    _ "$WORK/f.txt" "$HOOKS/post-edit-format.sh"
  [ "$(cat "$WORK/f.txt")" = 'unchanged   content' ]
}

@test "post-edit-format: a missing file is a no-op" {
  run -0 bash -c 'jq -cn --arg fp "$1" "{tool_input: {file_path: \$fp}}" | bash "$2"' \
    _ "$WORK/gone.sh" "$HOOKS/post-edit-format.sh"
}

# --- notify-idle.sh -----------------------------------------------------
# Forwards hook-supplied text to pushover, falling back to osascript. That
# text is untrusted input reaching a command line, which is how the pushover
# eval defect was reachable from a hook in the first place — so the argv
# handling is the thing worth pinning here.

# Stub pushover so the hook's chosen branch is observable, recording argv one
# entry per line: per-line is what proves a payload arrived as ONE argument
# rather than being split by a shell that re-parsed it.
stub_pushover()
{
  mkdir -p "$WORK/bin"
  cat > "$WORK/bin/pushover" << 'EOF'
#!/usr/bin/env sh
for a in "$@"; do printf '%s\n' "$a" >> "$STUB_ARGS"; done
EOF
  chmod +x "$WORK/bin/pushover"
}

@test "notify-idle: forwards the message to pushover with a title" {
  stub_pushover
  run -0 env PATH="$WORK/bin:$PATH" STUB_ARGS="$WORK/args" bash -c \
    'printf "%s" "$1" | bash "$2"' _ '{"message":"build finished"}' "$HOOKS/notify-idle.sh"
  grep -Fqx 'Claude Code' "$WORK/args"
  grep -Fqx 'build finished' "$WORK/args"
}

@test "notify-idle: falls back to a default message" {
  stub_pushover
  run -0 env PATH="$WORK/bin:$PATH" STUB_ARGS="$WORK/args" bash -c \
    'printf "%s" "$1" | bash "$2"' _ '{}' "$HOOKS/notify-idle.sh"
  grep -Fqx 'Claude is waiting for input' "$WORK/args"
}

@test "notify-idle: names Copilot CLI when it is the host" {
  stub_pushover
  run -0 env PATH="$WORK/bin:$PATH" STUB_ARGS="$WORK/args" COPILOT_PROJECT_DIR="$WORK" bash -c \
    'printf "%s" "$1" | bash "$2"' _ '{}' "$HOOKS/notify-idle.sh"
  grep -Fqx 'Copilot CLI' "$WORK/args"
  grep -Fqx 'Copilot CLI is waiting for input' "$WORK/args"
}

# A notification body is untrusted text. It must reach pushover as a single
# argument with its metacharacters intact, never expanded en route.
@test "notify-idle: shell metacharacters survive as one literal argument" {
  stub_pushover
  run -0 env PATH="$WORK/bin:$PATH" STUB_ARGS="$WORK/args" bash -c \
    'printf "%s" "$1" | bash "$2"' _ \
    '{"message":"done $(id -u) \"quoted\" & more"}' "$HOOKS/notify-idle.sh"
  grep -Fqx 'done $(id -u) "quoted" & more' "$WORK/args"
  # The substitution must not have run: the caller's uid must not appear.
  run ! grep -q "done $(id -u) " "$WORK/args"
}

@test "notify-idle: exits cleanly when no notifier is installed" {
  # /usr/bin:/bin only — enough for bash and jq, but it holds neither
  # pushover (which lives in ~/.local/bin) nor osascript (macOS-only), so
  # both branches miss and the hook must still exit 0 rather than erroring.
  run -0 env PATH="/usr/bin:/bin" bash -c \
    'printf "%s" "$1" | bash "$2"' _ '{"message":"x"}' "$HOOKS/notify-idle.sh"
  [ -z "$output" ]
}
