#!/usr/bin/env bats
#
# Coverage for .claude/hooks/stop-lint-gate.sh — the Stop hook that runs
# `mise run lint` before a turn may finish, and returns exit 2 to push
# failures back into the conversation.
#
# mise is stubbed. Running the real chain here would take minutes and would
# test the linters rather than the gate, and the branches worth pinning are
# the failure paths: a gate that exits 0 on a broken lint is
# indistinguishable from a passing one until something ships.

# bats file_tags=hooks

bats_require_minimum_version 1.5.0

setup()
{
  load 'test_helper/common'
  common_setup
  HOOK="${BATS_TEST_DIRNAME}/../.claude/hooks/stop-lint-gate.sh"
  WORK="$BATS_TEST_TMPDIR/work"
  mkdir -p "$WORK/bin" "$WORK/repo"
  export HOOK WORK
}

# Build a mise stub whose `run lint` prints $1 and exits $2.
stub_mise()
{
  local lint_output="$1" lint_rc="$2"
  cat > "$WORK/bin/mise" << EOF
#!/usr/bin/env bash
if [[ "\$1 \$2" == "run lint" ]]; then
  printf '%s\n' "$lint_output"
  exit $lint_rc
fi
exit 0
EOF
  chmod +x "$WORK/bin/mise"
}

gate()
{
  env -i PATH="$WORK/bin:/usr/bin:/bin" HOME="$WORK" \
    CLAUDE_PROJECT_DIR="$WORK/repo" bash "$HOOK"
}

@test "stop-lint-gate: passes a clean lint" {
  stub_mise "No issues found." 0
  run -0 gate
}

# Exit 2 is the contract: it feeds the output back and keeps Claude working.
# Any other non-zero would end the turn with the failure unaddressed.
@test "stop-lint-gate: fails a dirty lint with exit 2 and the output" {
  stub_mise "src/foo.ts:1:1 lint/style/useConst  FIXABLE" 1
  run -2 gate
  assert_output --partial "Lint failed"
  assert_output --partial "useConst"
}

# editorconfig-checker downloads its binary on first run; a GitHub rate limit
# is an environment failure, not a code failure, and the message has to say so
# or the reader hunts a lint error that does not exist.
@test "stop-lint-gate: names the rate limit as the cause when that is the cause" {
  stub_mise "ec: Failed to download binary: HttpError: API rate limit exceeded" 1
  run -2 gate
  assert_output --partial "rate-limited"
  refute_output --partial "Lint failed — fix before finishing"
}

# Without mise the lint chain cannot run; passing silently would read as a
# clean lint.
@test "stop-lint-gate: a missing mise blocks instead of passing" {
  if [[ -x /usr/bin/mise || -x /bin/mise ]]; then
    skip "a system mise is on the stub PATH"
  fi
  run -2 gate
  assert_output --partial "mise not found"
}

# The hook cd's to CLAUDE_PROJECT_DIR and exits 0 if that fails, rather than
# blocking every turn on a misconfigured environment.
@test "stop-lint-gate: an unusable project dir does not wedge the turn" {
  run -0 env -i PATH="$WORK/bin:/usr/bin:/bin" HOME="$WORK" \
    CLAUDE_PROJECT_DIR="$WORK/nonexistent" bash "$HOOK"
}
