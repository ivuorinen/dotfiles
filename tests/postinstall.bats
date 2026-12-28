#!/usr/bin/env bats
#
# scripts/postinstall-*.sh run as mise postinstall commands
# (config/mise/config.toml). biome and graphify are PATH stubs that log their
# arguments. graphify's also writes the two files the real one does, the skill
# and CLAUDE.md, into the CLAUDE_CONFIG_DIR it gets.

# bats file_tags=scripts

bats_require_minimum_version 1.5.0

setup()
{
  load 'test_helper/common'
  common_setup
  SCRIPTS="$BATS_TEST_DIRNAME/../scripts"
  CALLS="$BATS_TEST_TMPDIR/calls"
  PROJECT="$BATS_TEST_TMPDIR/project"
  mkdir -p "$BATS_TEST_TMPDIR/bin" "$PROJECT"
  : > "$CALLS"
  printf '#!/bin/sh\necho "biome $*" >> "%s"\n' "$CALLS" > "$BATS_TEST_TMPDIR/bin/biome"
  cat > "$BATS_TEST_TMPDIR/bin/graphify" << EOF
#!/bin/sh
echo "graphify \$*" >> "$CALLS"
mkdir -p "\$CLAUDE_CONFIG_DIR/skills/graphify"
echo skill > "\$CLAUDE_CONFIG_DIR/skills/graphify/SKILL.md"
echo "# graphify" >> "\$CLAUDE_CONFIG_DIR/CLAUDE.md"
EOF
  chmod +x "$BATS_TEST_TMPDIR/bin/biome" "$BATS_TEST_TMPDIR/bin/graphify"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  export MISE_PROJECT_ROOT="$PROJECT"
  unset CI CLAUDE_CONFIG_DIR
}

@test "postinstall-biome: migrates the project's biome.json" {
  : > "$PROJECT/biome.json"
  run -0 "$SCRIPTS/postinstall-biome.sh"
  assert_equal "$(cat "$CALLS")" "biome migrate --write --config-path=$PROJECT/biome.json"
}

@test "postinstall-biome: does nothing without a biome.json" {
  run -0 "$SCRIPTS/postinstall-biome.sh"
  assert_equal "$(cat "$CALLS")" ""
}

@test "postinstall-biome: does nothing in CI" {
  : > "$PROJECT/biome.json"
  CI=true run -0 "$SCRIPTS/postinstall-biome.sh"
  assert_equal "$(cat "$CALLS")" ""
}

@test "postinstall-graphify: defaults to the state directory" {
  run -0 "$SCRIPTS/postinstall-graphify.sh"
  assert_equal "$(cat "$CALLS")" "graphify install --platform claude"
  assert_file_exists "$XDG_STATE_HOME/claude/skills/graphify/SKILL.md"
}

@test "postinstall-graphify: leaves a live ~/.claude in use" {
  mkdir -p "$HOME/.claude"
  run -0 "$SCRIPTS/postinstall-graphify.sh"
  assert_file_exists "$HOME/.claude/skills/graphify/SKILL.md"
  assert_not_exists "$XDG_STATE_HOME/claude"
}

@test "postinstall-graphify: keeps a CLAUDE_CONFIG_DIR that is set" {
  CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/claude" run -0 "$SCRIPTS/postinstall-graphify.sh"
  assert_file_exists "$BATS_TEST_TMPDIR/claude/skills/graphify/SKILL.md"
}

@test "postinstall-graphify: accepts a relative CLAUDE_CONFIG_DIR" {
  cd "$BATS_TEST_TMPDIR"
  CLAUDE_CONFIG_DIR=relative run -0 "$SCRIPTS/postinstall-graphify.sh"
  assert_file_exists "$BATS_TEST_TMPDIR/relative/skills/graphify/SKILL.md"
}

@test "postinstall-graphify: leaves the shared CLAUDE.md alone" {
  mkdir -p "$XDG_STATE_HOME/claude"
  echo shared > "$BATS_TEST_TMPDIR/shared.md"
  ln -s "$BATS_TEST_TMPDIR/shared.md" "$XDG_STATE_HOME/claude/CLAUDE.md"
  run -0 "$SCRIPTS/postinstall-graphify.sh"
  assert_equal "$(cat "$BATS_TEST_TMPDIR/shared.md")" "shared"
}
