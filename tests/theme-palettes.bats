#!/usr/bin/env bats
# Every theme family under config/theme/palettes.d/<family>/<mode>/ ships
# the full set of files the handlers resolve, in both modes, and every
# structured file parses. A family missing one would make its handler
# unlink that app's palette at runtime; this catches it in CI instead.

# bats file_tags=theme

setup()
{
  load 'test_helper/common'
  common_setup
  ROOT="$BATS_TEST_DIRNAME/.."
  PD="$ROOT/config/theme/palettes.d"
  # tmux.thm.conf is optional: only families that override @thm_* ship it.
  REQUIRED=(gh-dash.theme.yml television.toml)
}

families()
{
  local d
  for d in "$PD"/*/; do
    basename -- "$d"
  done
}

check_complete()
{
  local pd=$1 fam mode f missing=()
  for fam in $(PD="$pd" families); do
    for mode in dark light; do
      for f in "${REQUIRED[@]}"; do
        [[ -e "$pd/$fam/$mode/$f" ]] || missing+=("$fam/$mode/$f")
      done
    done
  done
  if ((${#missing[@]})); then
    printf 'missing: %s\n' "${missing[@]}"
    return 1
  fi
}

@test "palettes: at least catppuccin, kanagawa, oasis and warm-burnout exist" {
  assert_dir_exists "$PD/catppuccin"
  assert_dir_exists "$PD/kanagawa"
  assert_dir_exists "$PD/oasis"
  assert_dir_exists "$PD/warm-burnout"
}

@test "palettes: every family ships every handler file in both modes" {
  check_complete "$PD"
}

@test "palettes: the completeness check fails when a file is missing" {
  cp -R "$PD" "$BATS_TEST_TMPDIR/pd"
  rm "$BATS_TEST_TMPDIR/pd/kanagawa/light/television.toml"
  run check_complete "$BATS_TEST_TMPDIR/pd"
  assert_failure 1
  assert_output --partial "kanagawa/light/television.toml"
}

@test "palettes: the tracked family file names an existing family" {
  run cat "$ROOT/config/theme/family"
  assert_success
  assert_dir_exists "$PD/$output"
}

@test "palettes: every TOML palette parses" {
  command -v python3 > /dev/null 2>&1 || skip "python3 not installed"
  run python3 - "$PD" << 'PY'
import pathlib, sys, tomllib
bad = []
for p in sorted(pathlib.Path(sys.argv[1]).rglob("*.toml")):
    try:
        tomllib.loads(p.read_text())
    except Exception as e:  # noqa: BLE001 - report every parse failure
        bad.append(f"{p}: {e}")
print("\n".join(bad))
sys.exit(1 if bad else 0)
PY
  assert_success
}

# starship_colours <file> — every colour word the prompt's styles use, minus
# modifiers. Starship renders an unknown colour uncoloured, without a
# warning, and its schema types styles as plain strings, so neither v8r nor
# starship catches a stray palette role; this does.
starship_colours()
{
  python3 - "$1" << 'PY'
import re, sys, tomllib

base = tomllib.loads(open(sys.argv[1]).read())
MODS = {"bold", "italic", "underline", "dimmed", "inverted", "blink", "hidden",
        "strikethrough", "none", "prev_fg", "prev_bg"}


def styles(v, key=""):
    if isinstance(v, dict):
        for k, x in v.items():
            yield from styles(x, k)
    elif isinstance(v, list):
        for x in v:
            yield from styles(x, key)
    elif isinstance(v, str):
        if "style" in key:
            yield v
        yield from re.findall(r"\]\(([^)$]+)\)", v)


print("\n".join(sorted({w.split(":", 1)[-1] for s in styles(base) for w in s.split()} - MODS)))
PY
}

# The 8 standard names starship documents, plain and with bright-.
ANSI_NAMES='^(bright-)?(black|red|green|blue|yellow|purple|cyan|white)$'

@test "palettes: the starship prompt uses only ANSI colour names" {
  command -v python3 > /dev/null 2>&1 || skip "python3 not installed"
  run starship_colours "$ROOT/config/starship/starship.toml"
  assert_success
  echo "$output"
  assert_output --partial "cyan"
  run grep -Ev "$ANSI_NAMES" <<< "$output"
  assert_failure 1
}

@test "palettes: the starship check catches a palette role" {
  command -v python3 > /dev/null 2>&1 || skip "python3 not installed"
  printf '[directory]\nstyle = "sky"\n' > "$BATS_TEST_TMPDIR/s.toml"
  run starship_colours "$BATS_TEST_TMPDIR/s.toml"
  run grep -Ev "$ANSI_NAMES" <<< "$output"
  assert_success
  assert_output "sky"
}

@test "palettes: every YAML palette parses" {
  command -v yamllint > /dev/null 2>&1 || skip "yamllint not installed"
  run yamllint -d '{extends: relaxed, rules: {line-length: disable}}' "$PD"
  assert_success
}

# Private tmux socket dir under /tmp, not BATS_TEST_TMPDIR: the socket
# path must fit macOS's 104-byte sun_path, and a deep TMPDIR overflows it.
private_tmux()
{
  # shellcheck disable=SC2030,SC2031
  TMUX_TMPDIR="$(mktemp -d /tmp/tmx.XXXXXX)"
  export TMUX_TMPDIR
  unset TMUX
}

teardown()
{
  if [[ -n "${TMUX_TMPDIR:-}" && "$TMUX_TMPDIR" == /tmp/tmx.* ]]; then
    tmux kill-server 2> /dev/null || true
    rm -rf -- "$TMUX_TMPDIR"
  fi
}

@test "palettes: every tmux palette parses" {
  command -v tmux > /dev/null 2>&1 || skip "tmux not installed"
  private_tmux
  # `sleep`, not a shell: a shell pane would run shell init, which spawns
  # the theme watcher with this test's environment.
  tmux -f /dev/null new-session -d -s parse 'sleep 300'
  local f rc=0
  for f in "$PD"/*/*/tmux.thm.conf "$ROOT/config/tmux/catppuccin.conf"; do
    tmux source-file -n "$f" || {
      echo "parse error: $f"
      rc=1
    }
  done
  tmux kill-server
  [ "$rc" -eq 0 ]
}

@test "tmux.conf: server options stay idempotent across the flip-time reload" {
  command -v tmux > /dev/null 2>&1 || skip "tmux not installed"
  private_tmux
  tmux -f /dev/null new-session -d -s idem 'sleep 300'
  # handlers.d/tmux re-sources tmux.conf on every flip, so any appending
  # `set -as`/`-ag` on an array option would grow it without bound.
  grep -E '^set +-s +terminal-features' "$ROOT/config/tmux/tmux.conf" > "$BATS_TEST_TMPDIR/tf.conf"
  assert_file_not_empty "$BATS_TEST_TMPDIR/tf.conf"
  tmux source-file "$BATS_TEST_TMPDIR/tf.conf"
  local once
  once="$(tmux show -s terminal-features | wc -l)"
  tmux source-file "$BATS_TEST_TMPDIR/tf.conf"
  tmux source-file "$BATS_TEST_TMPDIR/tf.conf"
  local thrice
  thrice="$(tmux show -s terminal-features | wc -l)"
  tmux kill-server
  [ "$once" -eq "$thrice" ]
  run grep -nE '^set(-option)? +-[a-z]*a[a-z]* +terminal-features' "$ROOT/config/tmux/tmux.conf"
  assert_failure 1
}
