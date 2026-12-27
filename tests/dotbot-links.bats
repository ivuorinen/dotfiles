#!/usr/bin/env bats
#
# The guard in dotbot-links.yaml that keeps Claude Code's links off a machine
# still running from ~/.claude. A link there would create
# ~/.local/state/claude, which switches CLAUDE_CONFIG_DIR to an empty dir and
# makes scripts/cleanup-move-claude-to-state.sh refuse to run. CI has no
# dotbot checkout, so the tests run the guard's own text from the file.

# bats file_tags=scripts

setup()
{
  load 'test_helper/common'
  common_setup
  LINKS="$DOTFILES/dotbot-links.yaml"
  GUARD="$(sed -n 's/^ *if: &claude_migrated //p' "$LINKS")"
  [ -n "$GUARD" ]
}

# in_every_shell <expected status>: dotbot runs the guard in the login shell,
# so it has to give the same answer in each shell this repo configures.
in_every_shell()
{
  local shell
  for shell in bash zsh fish; do
    command -v "$shell" > /dev/null || continue
    run "$shell" -c "$GUARD"
    assert_equal "$shell: $status" "$shell: $1"
  done
}

@test "dotbot-links: a fresh machine gets the Claude Code links" {
  in_every_shell 0
}

@test "dotbot-links: a machine still on ~/.claude is left alone" {
  mkdir -p "$HOME/.claude"
  in_every_shell 1
}

@test "dotbot-links: a migrated machine gets the Claude Code links" {
  mkdir -p "$HOME/.local/state/claude"
  in_every_shell 0
}

@test "dotbot-links: a leftover ~/.claude beside the new dir changes nothing" {
  mkdir -p "$HOME/.claude" "$HOME/.local/state/claude"
  in_every_shell 0
}

@test "dotbot-links: every link into Claude Code's dir carries the guard" {
  run awk '
    /^- / { in_link = /^- link:/ }
    !in_link { next }
    /^    [^ #]/ { if (name && !guarded) print name; name = ""; guarded = 0 }
    /^    ~\/\.local\/state\/claude/ { name = $1; links++ }
    /^      if: [&*]claude_migrated/ { guarded = 1 }
    END { if (name && !guarded) print name; if (!links) print "no links found" }
  ' "$LINKS"
  assert_success
  assert_output ""
}
