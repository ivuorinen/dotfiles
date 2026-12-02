#!/usr/bin/env bats

# bats file_tags=theme

setup()
{
  # Where tmux-palette finds catppuccin/tmux, under the developer's own HOME,
  # which common_setup moves.
  TMUX_PLUGIN="$HOME/.local/share/tmux/plugins/tmux"
  load 'test_helper/common'
  common_setup
  TMPDIR_TEST="$BATS_TEST_TMPDIR/work"
  mkdir -p "$TMPDIR_TEST"
  export XDG_STATE_HOME="$TMPDIR_TEST"
  # handlers.d/claude must never rewrite the developer's real settings.
  export CLAUDE_CONFIG_DIR="$TMPDIR_TEST/claude"
  HD="$BATS_TEST_DIRNAME/../config/theme/handlers.d"
  # Pin the family so assertions don't follow the tracked default.
  export DOTFILES_THEME_FAMILY=catppuccin
  # Never touch the developer's real tmux server: a private socket dir,
  # and no inherited $TMUX pointing at the outer session. The dir is under
  # /tmp, not BATS_TEST_TMPDIR: the socket path must fit macOS's 104-byte
  # sun_path, and a deep TMPDIR overflows it.
  TMUX_TMPDIR="$(mktemp -d /tmp/tmx.XXXXXX)"
  export TMUX_TMPDIR
  unset TMUX
}

teardown()
{
  tmux kill-server 2> /dev/null || true
  rm -rf -- "$TMUX_TMPDIR"
}

# A DOTFILES tree whose only family ("bare") ships no palettes at all,
# for the "missing palette ⇒ unlinked" paths.
bare_family()
{
  local real="$BATS_TEST_DIRNAME/.."
  export DOTFILES="$TMPDIR_TEST/dot"
  mkdir -p "$DOTFILES/config/theme/palettes.d/bare/dark" "$DOTFILES/config/theme/palettes.d/bare/light" \
    "$DOTFILES/config/television"
  cp "$real/config/television/base.toml" "$DOTFILES/config/television/base.toml"
  mkdir -p "$DOTFILES/config/television/cable" "$DOTFILES/config/television/themes"
  export DOTFILES_THEME_FAMILY=bare
}

@test "tmux handler: succeeds even when no tmux server is running" {
  run "$HD/tmux" dark
  assert_success
}

# Throwaway server whose pane runs `sleep`, not a shell: a shell pane
# would run the user's shell init, which spawns the theme watcher with
# this test's environment.
test_server()
{
  tmux -f /dev/null new-session -d -s theme-test 'sleep 300'
}

# Poll (up to ~5 s) until the tmux option $1 is set; prints its value.
wait_for_option()
{
  local _ v
  for _ in $(seq 1 50); do
    v="$(tmux show -gv "$1" 2> /dev/null)"
    [[ -n "$v" ]] && break
    sleep 0.1
  done
  printf '%s' "$v"
}

@test "tmux handler: reloads the config once (no recursion)" {
  command -v tmux > /dev/null 2>&1 || skip "tmux not installed"
  test_server
  # Stub config: records each load, and runs the same bootstrap the real
  # tmux.conf does. If the bootstrap re-entered the handler, the marker
  # would keep growing past one entry.
  cat > "$TMPDIR_TEST/tmux.conf" << STUB
set -ga @theme_test_loads x
run-shell '"$DOTFILES/config/theme/tmux-palette" dark'
STUB
  THEME_TMUX_CONF="$TMPDIR_TEST/tmux.conf" run timeout 5s "$HD/tmux" dark
  assert_success
  assert_equal "$(wait_for_option @theme_test_loads)" "x"
  sleep 1
  assert_equal "$(tmux show -gv @theme_test_loads)" "x"
}

@test "tmux handler: a slow config reload does not block apply's budget" {
  command -v tmux > /dev/null 2>&1 || skip "tmux not installed"
  test_server
  # The real tmux.conf takes ~10 s (TPM); the handler must hand it to the
  # server and return well inside apply's 5 s timeout.
  printf '%s\n' "run-shell 'sleep 8'" 'set -g @theme_test_done yes' > "$TMPDIR_TEST/tmux.conf"
  local start=$SECONDS
  THEME_TMUX_CONF="$TMPDIR_TEST/tmux.conf" run timeout 5s "$HD/tmux" dark
  assert_success
  ((SECONDS - start < 3))
}

@test "tmux handler: a flip makes every client re-query the terminal colours" {
  # A detached test server has no clients, so a stub tmux lists a fake
  # client whose pid is a listener that records SIGWINCH, plus a client
  # with a non-numeric pid that must be skipped.
  mkdir -p "$TMPDIR_TEST/bin"
  local ready="$TMPDIR_TEST/ready" got="$TMPDIR_TEST/winch"
  bash -c 'trap "touch \"$2\"; exit" WINCH; touch "$1"; for _ in $(seq 50); do sleep 0.1; done' \
    _ "$ready" "$got" &
  local listener=$!
  cat > "$TMPDIR_TEST/bin/tmux" << STUB
#!/usr/bin/env bash
[[ "\$1" == list-clients ]] && printf '%s\n' '/dev/ttys999 $listener' '/dev/ttys998 nope'
exit 0
STUB
  chmod +x "$TMPDIR_TEST/bin/tmux"
  : > "$TMPDIR_TEST/tmux.conf"
  for _ in $(seq 1 50); do
    [[ -e "$ready" ]] && break
    sleep 0.1
  done
  PATH="$TMPDIR_TEST/bin:$PATH" THEME_TMUX_CONF="$TMPDIR_TEST/tmux.conf" run "$HD/tmux" dark --now
  assert_success
  for _ in $(seq 1 20); do
    [[ -e "$got" ]] && break
    sleep 0.1
  done
  assert_exists "$got"
}

@test "tmux handler: a missing config fails loudly" {
  command -v tmux > /dev/null 2>&1 || skip "tmux not installed"
  test_server
  THEME_TMUX_CONF="$TMPDIR_TEST/nope.conf" run "$HD/tmux" dark
  assert_failure 1
  assert_output --partial "missing config"
}

@test "handlers: resolve palettes through _palette, never a hand-built path" {
  # .claude/rules/theme-handler-contract.md: a literal palettes.d path in a
  # handler bypasses the family lookup and its missing-palette cleanup.
  # Comment lines may describe the layout; only code lines count.
  run grep -lE '^[^#]*palettes\.d' "$HD"/* "$BATS_TEST_DIRNAME/../config/theme/tmux-palette"
  echo "$output"
  assert_failure 1
}

@test "tmux-palette: loads the family's colours, and a flip leaves none behind" {
  command -v tmux > /dev/null 2>&1 || skip "tmux not installed"
  [[ -r "$TMUX_PLUGIN/catppuccin_tmux.conf" ]] || skip "catppuccin/tmux not installed"
  mkdir -p "$HOME/.local/share/tmux/plugins"
  ln -s "$TMUX_PLUGIN" "$HOME/.local/share/tmux/plugins/tmux"
  test_server
  local tp="$BATS_TEST_DIRNAME/../config/theme/tmux-palette"
  DOTFILES_THEME_FAMILY=oasis run "$tp" dark
  assert_success
  assert_equal "$(tmux show -gv @thm_bg)" "#000000"
  assert_equal "$(tmux show -gv @_win_active_bg)" "#{@thm_pink}"
  # catppuccin ships no dark tmux.thm.conf: the plugin's options pass resets
  # every @thm_* and its theme pass fills in upstream Mocha.
  DOTFILES_THEME_FAMILY=catppuccin run "$tp" dark
  assert_success
  assert_equal "$(tmux show -gv @thm_bg)" "#1e1e2e"
  assert_equal "$(tmux show -gv @_win_active_bg)" "#{@thm_mauve}"
  # A family that ships no tmux palette at all gets the same upstream colours.
  bare_family
  run "$tp" light
  assert_success
  assert_equal "$(tmux show -gv @thm_bg)" "#eff1f5"
}

@test "tmux-palette: without the catppuccin/tmux plugin it is a skip" {
  # shellcheck disable=SC2030,SC2031
  export HOME="$TMPDIR_TEST/home"
  run "$BATS_TEST_DIRNAME/../config/theme/tmux-palette" dark
  assert_success
  assert_output --partial "catppuccin/tmux is not installed"
}

@test "handlers: an invalid family exits 1" {
  # shellcheck disable=SC2030,SC2031
  export HOME="$TMPDIR_TEST/home"
  mkdir -p "$HOME/.config"
  for h in gh-dash television; do
    DOTFILES_THEME_FAMILY=../catppuccin run "$HD/$h" dark
    [ "$status" -eq 1 ] || {
      echo "$h exited $status"
      return 1
    }
  done
}

@test "composed handlers: a family without palettes writes no theme" {
  bare_family
  run "$HD/gh-dash" dark
  assert_success
  assert_equal "$(cat "$TMPDIR_TEST/dotfiles-theme/gh-dash-config.yml")" "{}"
  run "$HD/television" dark
  assert_success
  assert_file_exists "$TMPDIR_TEST/dotfiles-theme/television/config.toml"
  run grep -q "^theme = " "$TMPDIR_TEST/dotfiles-theme/television/config.toml"
  assert_failure
}

@test "handlers: kanagawa resolves every palette" {
  # shellcheck disable=SC2030,SC2031
  export HOME="$TMPDIR_TEST/home"
  mkdir -p "$HOME/.config"
  # shellcheck disable=SC2030,SC2031
  export DOTFILES_THEME_FAMILY=kanagawa
  for h in gh-dash television; do
    run "$HD/$h" light
    assert_success
  done
  grep -q "kanagawa-lotus-aa.toml" "$TMPDIR_TEST/dotfiles-theme/television/config.toml"
}

@test "handlers: oasis resolves every palette" {
  # shellcheck disable=SC2030,SC2031
  export HOME="$TMPDIR_TEST/home"
  mkdir -p "$HOME/.config"
  # shellcheck disable=SC2030,SC2031
  export DOTFILES_THEME_FAMILY=oasis
  for h in gh-dash television; do
    run "$HD/$h" dark
    assert_success
  done
  grep -q "oasis-abyss-dark.toml" "$TMPDIR_TEST/dotfiles-theme/television/config.toml"
}

@test "handlers: warm-burnout resolves every palette" {
  # shellcheck disable=SC2030,SC2031
  export HOME="$TMPDIR_TEST/home"
  mkdir -p "$HOME/.config"
  # shellcheck disable=SC2030,SC2031
  export DOTFILES_THEME_FAMILY=warm-burnout
  for h in gh-dash television; do
    run "$HD/$h" dark
    assert_success
  done
  grep -q "warm-burnout-dark.toml" "$TMPDIR_TEST/dotfiles-theme/television/config.toml"
}

@test "gh-dash handler: writes the theme overlay into the state dir, not ~/.config" {
  # shellcheck disable=SC2030,SC2031
  export HOME="$TMPDIR_TEST/home"
  mkdir -p "$HOME/.config"
  run "$HD/gh-dash" dark
  assert_success
  assert_file_exists "$TMPDIR_TEST/dotfiles-theme/gh-dash-config.yml"
  # Only the palette: the sections live in the config/gh-dash/config.yml
  # base layer, which gh-dash loads underneath this overlay.
  grep -q "^theme:" "$TMPDIR_TEST/dotfiles-theme/gh-dash-config.yml"
  run grep -q "prSections" "$TMPDIR_TEST/dotfiles-theme/gh-dash-config.yml"
  assert_failure
  assert_not_exists "$HOME/.config/gh-dash/config.yml"
  [ -z "$(find "$HOME/.config" -type f 2> /dev/null)" ]
}

@test "gh-dash handler: rejects invalid mode" {
  run "$HD/gh-dash" purple
  assert_failure 2
}

@test "television handler: composes config dir in the state dir, not ~/.config" {
  # shellcheck disable=SC2030,SC2031
  export HOME="$TMPDIR_TEST/home"
  mkdir -p "$HOME/.config"
  run "$HD/television" light
  assert_success
  assert_file_exists "$TMPDIR_TEST/dotfiles-theme/television/config.toml"
  grep -q "catppuccin-latte-mauve" "$TMPDIR_TEST/dotfiles-theme/television/config.toml"
  assert_link_exists "$TMPDIR_TEST/dotfiles-theme/television/cable"
  assert_link_exists "$TMPDIR_TEST/dotfiles-theme/television/themes"
  assert_not_exists "$HOME/.config/television/config.toml"
  [ -z "$(find "$HOME/.config" -type f 2> /dev/null)" ]
}

@test "television handler: a failed config write exits 1 with a message" {
  run "$HD/television" light
  assert_success
  # The links are already in place, so only the config write can fail.
  tvdir="$TMPDIR_TEST/dotfiles-theme/television"
  chmod 555 "$tvdir"
  run "$HD/television" dark
  chmod 755 "$tvdir"
  assert_failure 1
  assert_output --partial "television handler: cannot write"
}

@test "television handler: rejects invalid mode" {
  run "$HD/television" purple
  assert_failure 2
}

# settings.json with content $1 in the sandboxed CLAUDE_CONFIG_DIR (set in
# setup), and the orchestrator's mode file set to $2.
claude_fixture()
{
  mkdir -p "$CLAUDE_CONFIG_DIR" "$TMPDIR_TEST/dotfiles-theme"
  printf '%s\n' "$1" > "$CLAUDE_CONFIG_DIR/settings.json"
  echo "$2" > "$TMPDIR_TEST/dotfiles-theme/mode"
}

@test "claude handler: writes the theme file and selects it, keeping other keys" {
  command -v jq > /dev/null 2>&1 || skip "jq not installed"
  claude_fixture '{"theme": "auto", "hooks": {"Stop": []}, "model": "x"}' light
  run "$HD/claude" light
  assert_success
  assert_equal "$(jq -r .base "$CLAUDE_CONFIG_DIR/themes/dotfiles.json")" "light"
  assert_equal "$(jq -r .theme "$CLAUDE_CONFIG_DIR/settings.json")" "custom:dotfiles"
  assert_equal "$(jq -c '.hooks' "$CLAUDE_CONFIG_DIR/settings.json")" '{"Stop":[]}'
  assert_equal "$(jq -r .model "$CLAUDE_CONFIG_DIR/settings.json")" "x"
}

@test "claude handler: takes the base from theme-mode, not its argument" {
  command -v jq > /dev/null 2>&1 || skip "jq not installed"
  claude_fixture '{"theme": "custom:dotfiles"}' dark
  run "$HD/claude" light
  assert_success
  assert_equal "$(jq -r .base "$CLAUDE_CONFIG_DIR/themes/dotfiles.json")" "dark"
}

@test "claude handler: a flip rewrites only the theme file" {
  command -v jq > /dev/null 2>&1 || skip "jq not installed"
  claude_fixture '{"theme": "auto"}' dark
  "$HD/claude" dark
  local before
  before="$(ls -i "$CLAUDE_CONFIG_DIR/settings.json")"
  echo light > "$TMPDIR_TEST/dotfiles-theme/mode"
  run "$HD/claude" light
  assert_success
  assert_equal "$(jq -r .base "$CLAUDE_CONFIG_DIR/themes/dotfiles.json")" "light"
  assert_equal "$(ls -i "$CLAUDE_CONFIG_DIR/settings.json")" "$before"
}

@test "claude handler: an unchanged mode rewrites nothing" {
  command -v jq > /dev/null 2>&1 || skip "jq not installed"
  claude_fixture '{"theme": "auto"}' dark
  "$HD/claude" dark
  local before
  before="$(ls -i "$CLAUDE_CONFIG_DIR/themes/dotfiles.json")"
  run "$HD/claude" dark
  assert_success
  assert_equal "$(ls -i "$CLAUDE_CONFIG_DIR/themes/dotfiles.json")" "$before"
}

@test "claude handler: no settings file is a skip and creates nothing" {
  run "$HD/claude" dark
  assert_success
  assert_output --partial "skipping"
  assert_not_exists "$CLAUDE_CONFIG_DIR"
}

@test "claude handler: without jq the theme file is still written" {
  claude_fixture '{"theme": "auto"}' dark
  mkdir -p "$TMPDIR_TEST/bin"
  local t
  for t in bash dirname cat mkdir mktemp mv rm; do
    ln -s "$(command -v "$t")" "$TMPDIR_TEST/bin/$t"
  done
  PATH="$TMPDIR_TEST/bin" run "$HD/claude" dark
  assert_success
  assert_output --partial "jq not in PATH"
  [[ "$(cat "$CLAUDE_CONFIG_DIR/themes/dotfiles.json")" == *'"base": "dark"'* ]]
  assert_equal "$(cat "$CLAUDE_CONFIG_DIR/settings.json")" '{"theme": "auto"}'
}

@test "claude handler: a symlinked settings file stays a link" {
  command -v jq > /dev/null 2>&1 || skip "jq not installed"
  claude_fixture '{"theme": "auto"}' dark
  mv "$CLAUDE_CONFIG_DIR/settings.json" "$TMPDIR_TEST/real.json"
  ln -s "$TMPDIR_TEST/real.json" "$CLAUDE_CONFIG_DIR/settings.json"
  run "$HD/claude" dark
  assert_success
  assert_output --partial "is a symlink"
  assert_link_exists "$CLAUDE_CONFIG_DIR/settings.json"
  assert_equal "$(cat "$TMPDIR_TEST/real.json")" '{"theme": "auto"}'
}

@test "claude handler: unparsable settings exit 1 and stay untouched" {
  command -v jq > /dev/null 2>&1 || skip "jq not installed"
  claude_fixture '{"theme": ' dark
  run "$HD/claude" dark
  assert_failure 1
  assert_output --partial "claude handler: cannot parse"
  assert_equal "$(cat "$CLAUDE_CONFIG_DIR/settings.json")" '{"theme": '
  [ -z "$(find "$CLAUDE_CONFIG_DIR" -name 'settings.json.*')" ]
}

@test "claude handler: rejects invalid mode" {
  run "$HD/claude" purple
  assert_failure 2
}
