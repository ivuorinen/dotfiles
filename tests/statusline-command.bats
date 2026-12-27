#!/usr/bin/env bats
#
# Tests for local/state/claude/statusline-command.sh, the Claude Code statusline.
# Feeds the script its stdin JSON and asserts on the rendered row: context-bar
# percentage math, the green/yellow/red ramp and its boundaries, model-name
# trimming, segment order, and the graceful skip when effort or context_window
# is absent.
#
# The ponytail badge is neutralised by pointing CLAUDE_CONFIG_DIR at an empty
# directory so the plugin glob matches nothing — output stays deterministic
# whether or not the ponytail plugin is installed on the test host.

# bats file_tags=hooks

setup()
{
  load 'test_helper/common'
  common_setup
  SL="$DOTFILES/local/state/claude/statusline-command.sh"
  export SL
  ESC=$(printf '\033')
  export ESC
}

# Render the statusline for the given JSON, badge disabled. Raw (keeps colours).
render()
{
  printf '%s' "$1" | CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/none" bash "$SL"
}

# Same, with ANSI colour escapes stripped — for structure assertions.
render_plain()
{
  render "$1" | sed "s/${ESC}\[[0-9;]*m//g"
}

# Build a JSON payload: $1 = total_input_tokens, $2 = context_window_size.
ctx()
{
  printf '{"cwd":"/tmp","model":{"display_name":"Opus 4.8"},"context_window":{"context_window_size":%s,"total_input_tokens":%s}}' "$2" "$1"
}

@test "context percentage is tokens / size" {
  run render_plain "$(ctx 50000 200000)"
  assert_success
  assert_output --partial "] 25%"
}

@test "bar fills proportionally to usage" {
  run render_plain "$(ctx 50000 200000)" # 25% -> 2 of 8 cells
  assert_output --partial "[██░░░░░░]"
}

@test "ramp is green below 75%" {
  run render "$(ctx 100000 200000)" # 50%
  assert_output --partial "${ESC}[38;5;70m"
}

@test "ramp is yellow from 75%" {
  run render "$(ctx 160000 200000)" # 80%
  assert_output --partial "${ESC}[38;5;178m"
}

@test "ramp turns red at 95%" {
  run render "$(ctx 190000 200000)" # 95%
  assert_output --partial "${ESC}[38;5;196m"
}

@test "94% is still yellow, not red" {
  run render "$(ctx 188000 200000)" # 94%
  assert_output --partial "${ESC}[38;5;178m"
  refute_output --partial "${ESC}[38;5;196m"
}

@test "colour wraps only the bar, brackets stay plain" {
  run render "$(ctx 190000 200000)"
  # '[' immediately precedes the colour escape; reset immediately precedes ']'
  assert_output --partial "[${ESC}[38;5;"
  assert_output --partial "${ESC}[0m]"
}

@test "model name has ' (1M context)' stripped" {
  run render_plain '{"cwd":"/tmp","model":{"display_name":"Opus 4.8 (1M context)"}}'
  assert_output "/tmp Opus 4.8"
}

@test "model name without the suffix is left intact" {
  run render_plain '{"cwd":"/tmp","model":{"display_name":"Sonnet 4.5"}}'
  assert_output "/tmp Sonnet 4.5"
}

@test "context segment is skipped when context_window is absent" {
  run render_plain '{"cwd":"/tmp","model":{"display_name":"Opus"}}'
  assert_success
  assert_output "/tmp Opus"
}

@test "effort segment is skipped when the model has no effort setting" {
  run render_plain "$(ctx 50000 200000)"
  assert_success
  assert_output "/tmp Opus 4.8 ctx:[██░░░░░░] 25%"
}

@test "order is directory, branch, model, effort, context" {
  git init -q -b topic "$HOME/proj"
  run render_plain "$(jq -n --arg cwd "$HOME/proj" '{
    cwd: $cwd,
    model: {display_name: "Opus 4.8"},
    effort: {level: "xhigh"},
    context_window: {context_window_size: 200000, total_input_tokens: 50000}
  }')"
  assert_success
  # shellcheck disable=SC2088 # the script prints a literal ~ for $HOME
  assert_output "~/proj topic Opus 4.8 e:xhigh ctx:[██░░░░░░] 25%"
}
