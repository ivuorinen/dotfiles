#!/usr/bin/env bats

# bats file_tags=dfm

setup()
{
  load 'test_helper/common'
  common_setup
}

# ── Group 1: Main help & routing ──────────────────────────────

@test "dfm help shows usage" {
  run bash local/bin/dfm help
  assert_success
  assert_output --partial "Usage: dfm"
}

@test "bash dfm found on PATH loads dfm-lib from its own folder" {
  # `bash dfm` searches PATH but leaves $0 as the bare name, which names a
  # file in the current directory, not the dfm that runs.
  cd "$BATS_TEST_TMPDIR"
  PATH="$DOTFILES/local/bin:$PATH" run bash dfm help
  assert_success
  assert_output --partial "Usage: dfm"
}

@test "dfm with no args shows full usage with all sections" {
  run bash local/bin/dfm
  assert_success
  assert_output --partial "Usage: dfm"
  assert_output --partial "dfm install"
  assert_output --partial "dfm check"
  assert_output --partial "dfm helpers"
  assert_output --partial "dfm docs"
  assert_output --partial "dfm dotfiles"
  assert_output --partial "dfm scripts"
}

@test "dfm with invalid section fails with exit 2 and shows usage" {
  run bash local/bin/dfm nonexistent
  assert_failure 2
  assert_output --partial "unknown section: dfm nonexistent"
  assert_output --partial "Usage: dfm"
}

# ── Group 2: Install menu completeness ────────────────────────

@test "dfm install menu shows all entries" {
  run bash local/bin/dfm install
  assert_success
  assert_output --partial "all"
  assert_output --partial "cheat-databases"
  assert_output --partial "fonts"
  assert_output --partial "gh"
  assert_output --partial "macos"
  assert_output --partial "mise"
  assert_output --partial "xcode-cli-tools"
  # imagemagick is a mise tool; old version managers are `dfm cleanup old-vms`.
  refute_output --partial "imagick"
  refute_output --partial "mise-cleanup"
}

@test "dfm install with invalid subcommand fails with exit 2 and shows the menu" {
  run bash local/bin/dfm install nonexistent
  assert_failure 2
  assert_output --partial "unknown command: dfm install nonexistent"
  assert_output --partial "dfm install"
}

# ── Group 3: Other section menus ──────────────────────────────

@test "dfm helpers menu shows entries" {
  run bash local/bin/dfm helpers
  assert_success
  assert_output --partial "aliases"
  assert_output --partial "colors"
  assert_output --partial "path"
  assert_output --partial "env"
}

@test "dfm docs menu lists docs/*.md with first-header descriptions" {
  run bash local/bin/dfm docs
  assert_success
  assert_output --partial "Shell Aliases"
  assert_output --partial "Interesting folders"
  assert_output --partial "tmux keybindings"
  refute_output --partial "audit"
  refute_output --partial "findings"
}

@test "dfm docs renders a doc file" {
  # stdout is a pipe under `run`, so dfm docs emits plain text — the same
  # path a user gets from `dfm docs folders | grep`. Previously this went
  # through glow, which returns zero bytes while exiting 0 in some
  # non-interactive environments, so the test passed from a terminal and
  # failed from the pre-commit hook.
  run bash local/bin/dfm docs folders
  assert_success
  assert_output --partial "Interesting"
}

@test "dfm docs rejects unknown doc" {
  run bash local/bin/dfm docs no-such-doc
  assert_failure 2
  assert_output --partial "Documentation not found"
}

@test "dfm docs and dfm scripts show their menu for a help flag" {
  run bash local/bin/dfm docs help
  assert_success
  assert_output --partial "Shell Aliases"
  run bash local/bin/dfm scripts --help
  assert_success
  assert_output --partial "dfm scripts"
  refute_output --partial "Script not found"
}

@test "dfm scripts with an unknown script fails with exit 2" {
  run bash local/bin/dfm scripts no-such-script
  assert_failure 2
  assert_output --partial "Script not found: no-such-script"
}

@test "dfm theme menu shows entries" {
  run bash local/bin/dfm theme
  assert_success
  local e
  for e in family reset mode reapply; do
    [[ "$output" == *"$e"* ]] || {
      echo "dfm theme menu lacks '$e'"
      return 1
    }
  done
}

@test "dfm theme family lists the families" {
  # A private state dir: listing reads the saved choice, never the real one.
  run env XDG_STATE_HOME="$BATS_TEST_TMPDIR" bash local/bin/dfm theme family
  assert_success
  assert_output --partial "catppuccin"
  assert_output --partial "kanagawa"
  assert_output --partial "oasis"
  assert_output --partial "warm-burnout"
}

@test "dfm theme mode prints dark or light" {
  # No mode file in the private state dir, so stdin must not be a terminal:
  # theme-mode would otherwise send an OSC 11 query to the developer's.
  run env XDG_STATE_HOME="$BATS_TEST_TMPDIR" bash local/bin/dfm theme mode < /dev/null
  assert_success
  [[ "${lines[${#lines[@]} - 1]}" =~ ^(dark|light)$ ]]
}

@test "dfm theme reset and mode reject extra arguments" {
  mkdir -p "$BATS_TEST_TMPDIR/dotfiles-theme"
  printf 'kanagawa\n' > "$BATS_TEST_TMPDIR/dotfiles-theme/choice"
  run env XDG_STATE_HOME="$BATS_TEST_TMPDIR" bash local/bin/dfm theme reset kanagawa
  assert_failure 2
  assert_output --partial "takes no arguments"
  # The saved choice survives the rejected reset.
  assert_equal "$(cat "$BATS_TEST_TMPDIR/dotfiles-theme/choice")" "kanagawa"
  run env XDG_STATE_HOME="$BATS_TEST_TMPDIR" bash local/bin/dfm theme mode dark < /dev/null
  assert_failure 2
}

@test "dfm dotfiles menu shows entries" {
  run bash local/bin/dfm dotfiles
  assert_success
  assert_output --partial "fmt"
  assert_output --partial "shfmt"
  assert_output --partial "reset-nvim"
  refute_output --partial "yamlfmt"
  refute_output --partial "reset_all"
}

@test "dfm check menu shows entries" {
  run bash local/bin/dfm check
  assert_success
  assert_output --partial "arch"
  assert_output --partial "host"
}

@test "dfm scripts menu lists install scripts" {
  run bash local/bin/dfm scripts
  assert_success
  assert_output --partial "fonts"
  assert_output --partial "gh-extensions"
}

@test "dfm tests menu shows entries" {
  run bash local/bin/dfm tests
  assert_success
  assert_output --partial "msgr"
  assert_output --partial "params"
}

# Tools and packages are one section, `dfm mise`; the apt, brew and packages
# sections are gone.
@test "bare dfm lists the mise section and no apt, brew or packages section" {
  run bash local/bin/dfm
  assert_success
  assert_output --partial "dfm mise <command>"
  refute_output --partial "dfm apt "
  refute_output --partial "dfm brew "
  refute_output --partial "dfm packages "
}

@test "dfm apt, dfm brew and dfm packages are unknown sections" {
  run bash local/bin/dfm apt
  assert_failure 2
  run bash local/bin/dfm brew install
  assert_failure 2
  run bash local/bin/dfm packages status
  assert_failure 2
}

# config/exports emits `msg "Setting up …"` for many tools, guarded by
# VERBOSE. A full-bootstrap action must keep that guard intact. A prior
# regression sourced msgr (whose bare msg() prints unconditionally)
# before shared.sh, so the guarded definitions were skipped and every
# setup line leaked onto stdout. See dfm_bootstrap's ordering in dfm-lib.
@test "a full-bootstrap action does not leak exports setup messages" {
  run bash local/bin/dfm helpers path
  assert_success
  refute_output --partial "Setting up"
}

@test "VERBOSE=1 still surfaces exports setup messages on demand" {
  run env VERBOSE=1 bash local/bin/dfm helpers path
  assert_success
  assert_output --partial "Setting up"
}

# ── Group 4: Check commands ───────────────────────────────────

@test "dfm check arch returns the CPU architecture" {
  run bash local/bin/dfm check arch
  assert_success
  assert_output "$(uname -m)"
}

@test "dfm check arch with matching value exits 0" {
  run bash local/bin/dfm check arch "$(uname -m)"
  assert_success
}

@test "dfm check arch with non-matching value exits 1" {
  run bash local/bin/dfm check arch FakeArch
  assert_failure 1
  # The OS name is not an architecture.
  run bash local/bin/dfm check arch "$(uname -s)"
  assert_failure 1
}

@test "dfm check os returns the OS kernel name" {
  run bash local/bin/dfm check os
  assert_success
  assert_output "$(uname -s)"
}

@test "dfm check os compares against the OS kernel name" {
  run bash local/bin/dfm check os "$(uname -s)"
  assert_success
  run bash local/bin/dfm check os FakeOS
  assert_failure 1
}

@test "dfm check host returns current hostname" {
  run bash local/bin/dfm check host
  assert_success
  assert_output
}

@test "dfm check host with non-matching value exits 1" {
  run bash local/bin/dfm check host fakehostname
  assert_failure 1
}

# ── Group 5: Secrets ──────────────────────────────────────────

# Build a minimal fake DOTFILES tree so `dfm secrets create` writes
# into a throwaway dir instead of the real repo. Only shared.sh and
# msgr are needed for dfm to start.
fake_dotfiles()
{
  local dir="$1"
  mkdir -p "$dir/local/bin" "$dir/config"
  cp local/bin/msgr "$dir/local/bin/"
  : > "$dir/config/shared.sh"
}

@test "dfm secrets menu lists all subcommands" {
  run bash local/bin/dfm secrets
  assert_success
  assert_output --partial "create"
  assert_output --partial "list"
  assert_output --partial "show"
  assert_output --partial "remove"
  assert_output --partial "github"
}

@test "dfm secrets create with no env name errors" {
  run bash local/bin/dfm secrets create
  assert_failure 1
  assert_output --partial "Usage"
}

@test "dfm secrets create rejects invalid env var name" {
  run bash local/bin/dfm secrets create 1BAD
  assert_failure 1
  assert_output --partial "Invalid environment variable name"
}

@test "dfm secrets create rejects path-traversing filename" {
  run bash local/bin/dfm secrets create GITHUB_TOKEN ../evil
  assert_failure 1
  assert_output --partial "Invalid secrets filename"
}

@test "dfm secrets create derives filename from env name and writes both shells" {
  local tmp
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  run bash -c "printf 'secretvalue\n' | DOTFILES='$tmp' bash local/bin/dfm secrets create GITHUB_TOKEN"
  assert_success
  assert_file_exists "$tmp/config/fish/secrets.d/github.fish"
  assert_file_exists "$tmp/config/secrets.d/github.sh"
  [[ "$(cat "$tmp/config/fish/secrets.d/github.fish")" == *"set -x GITHUB_TOKEN 'secretvalue'"* ]]
  # checkov:skip=CKV_SECRET_6:test fixture, not a credential
  [[ "$(cat "$tmp/config/secrets.d/github.sh")" == *"export GITHUB_TOKEN='secretvalue'"* ]]
}

@test "dfm secrets create stores special characters verbatim in both shells" {
  local tmp value
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  # A value with $, ", \, ', backtick and a space — chars that would be
  # expanded or break the file if written inside double quotes. Pass it
  # via stdin and positional args so the test harness never re-quotes it.
  value=$'a$b"c\\d\'e f`g'
  printf '%s\n' "$value" > "$tmp/in"

  run bash -c 'DOTFILES="$1" bash local/bin/dfm secrets create MY_SECRET < "$2"' _ "$tmp" "$tmp/in"
  assert_success

  # sh: sourcing must yield the original value unchanged.
  run bash -c '. "$1"; printf "%s" "$MY_SECRET"' _ "$tmp/config/secrets.d/my.sh"
  assert_output "$value"

  # fish: sourcing must yield the original value unchanged.
  if command -v fish > /dev/null 2>&1; then
    # --no-config: only the secret file is sourced, not the developer's config.
    run fish --no-config -c 'source $argv[1]; printf "%s" $MY_SECRET' "$tmp/config/fish/secrets.d/my.fish"
    assert_output "$value"
  fi
}

@test "dfm secrets create preserves leading and trailing whitespace" {
  local tmp value
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  # IFS= read must not trim surrounding spaces from the secret value.
  value="  spaced value  "
  printf '%s\n' "$value" > "$tmp/in"
  run bash -c 'DOTFILES="$1" bash local/bin/dfm secrets create MY_SECRET < "$2"' _ "$tmp" "$tmp/in"
  assert_success
  run bash -c '. "$1"; printf "%s" "$MY_SECRET"' _ "$tmp/config/secrets.d/my.sh"
  assert_output "$value"
}

@test "dfm secrets create writes files readable only by owner" {
  local tmp perms
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  run bash -c "printf 'tok\n' | DOTFILES='$tmp' bash local/bin/dfm secrets create GITHUB_TOKEN"
  assert_success
  perms="$(stat -c '%a' "$tmp/config/secrets.d/github.sh" 2> /dev/null \
    || stat -f '%Lp' "$tmp/config/secrets.d/github.sh")"
  assert_equal "$perms" "600"
}

@test "dfm secrets create honors an explicit filename" {
  local tmp
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  run bash -c "printf 'tok\n' | DOTFILES='$tmp' bash local/bin/dfm secrets create SONAR_TOKEN sonarcloud"
  assert_success
  assert_file_exists "$tmp/config/fish/secrets.d/sonarcloud.fish"
  assert_file_exists "$tmp/config/secrets.d/sonarcloud.sh"
  [[ "$(cat "$tmp/config/fish/secrets.d/sonarcloud.fish")" == *'set -x SONAR_TOKEN'* ]]
}

@test "dfm secrets create with empty value errors" {
  local tmp
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  run bash -c "printf '\n' | DOTFILES='$tmp' bash local/bin/dfm secrets create GITHUB_TOKEN"
  assert_failure 1
  assert_output --partial "No value provided"
  assert_file_not_exists "$tmp/config/secrets.d/github.sh"
}

@test "dfm secrets github delegates to create with github filename" {
  local tmp
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  run bash -c "printf 'ghtok\n' | DOTFILES='$tmp' bash local/bin/dfm secrets github"
  assert_success
  assert_file_exists "$tmp/config/fish/secrets.d/github.fish"
  assert_file_exists "$tmp/config/secrets.d/github.sh"
  [[ "$(cat "$tmp/config/secrets.d/github.sh")" == *"export GITHUB_TOKEN='ghtok'"* ]]
}

@test "dfm secrets list reports nothing when no secrets exist" {
  local tmp
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  run bash -c "DOTFILES='$tmp' bash local/bin/dfm secrets list"
  assert_success
  assert_output --partial "No secrets configured"
}

@test "dfm secrets list shows configured names and env vars without values" {
  local tmp
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  printf 'topsecret\n' | DOTFILES="$tmp" bash local/bin/dfm secrets create GITHUB_TOKEN
  run bash -c "DOTFILES='$tmp' bash local/bin/dfm secrets list"
  assert_success
  assert_output --partial "github"
  assert_output --partial "GITHUB_TOKEN"
  # The value must never appear in the listing.
  refute_output --partial "topsecret"
}

@test "dfm secrets show displays the stored value" {
  local tmp
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  printf 'mytok\n' | DOTFILES="$tmp" bash local/bin/dfm secrets create GITHUB_TOKEN
  run bash -c "DOTFILES='$tmp' bash local/bin/dfm secrets show github"
  assert_success
  assert_output --partial "GITHUB_TOKEN"
  assert_output --partial "mytok"
}

@test "dfm secrets show errors for an unknown secret" {
  run bash local/bin/dfm secrets show nope
  assert_failure 1
  assert_output --partial "No secret named"
}

@test "dfm secrets show with no name errors" {
  run bash local/bin/dfm secrets show
  assert_failure 1
  assert_output --partial "Usage"
}

@test "dfm secrets remove deletes both files after confirmation" {
  local tmp
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  printf 'tok\n' | DOTFILES="$tmp" bash local/bin/dfm secrets create GITHUB_TOKEN
  run bash -c "printf 'y\n' | DOTFILES='$tmp' bash local/bin/dfm secrets remove github"
  assert_success
  assert_file_not_exists "$tmp/config/fish/secrets.d/github.fish"
  assert_file_not_exists "$tmp/config/secrets.d/github.sh"
}

@test "dfm secrets remove keeps files when not confirmed" {
  local tmp
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  printf 'tok\n' | DOTFILES="$tmp" bash local/bin/dfm secrets create GITHUB_TOKEN
  run bash -c "printf 'n\n' | DOTFILES='$tmp' bash local/bin/dfm secrets remove github"
  assert_success
  assert_output --partial "Aborted"
  assert_file_exists "$tmp/config/fish/secrets.d/github.fish"
  assert_file_exists "$tmp/config/secrets.d/github.sh"
}

@test "dfm secrets remove reports a file it could not delete" {
  [ "$(id -u)" -ne 0 ] || skip "root ignores the read-only directory"
  local tmp
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  printf 'tok\n' | DOTFILES="$tmp" bash local/bin/dfm secrets create GITHUB_TOKEN
  chmod 500 "$tmp/config/secrets.d"
  run bash -c "printf 'y\n' | DOTFILES='$tmp' bash local/bin/dfm secrets remove github"
  chmod 700 "$tmp/config/secrets.d"
  assert_failure 1
  assert_output --partial "Failed to remove secret 'github'"
  refute_output --partial "Removed secret"
  assert_file_exists "$tmp/config/secrets.d/github.sh"
}

@test "dfm secrets remove errors for an unknown secret" {
  run bash local/bin/dfm secrets remove nope
  assert_failure 1
  assert_output --partial "No secret named"
}

@test "dfm secrets remove rejects a path-traversing name" {
  run bash local/bin/dfm secrets remove ../evil
  assert_failure 1
  assert_output --partial "Invalid secrets name"
}

@test "dfm secrets create derives the filename by stripping the suffix" {
  local tmp
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  printf 'tok\n' | DOTFILES="$tmp" bash local/bin/dfm secrets create SONAR_TOKEN
  assert_file_exists "$tmp/config/fish/secrets.d/sonar.fish"
  assert_file_exists "$tmp/config/secrets.d/sonar.sh"
}

@test "dfm secrets create rejects a dot-only filename" {
  run bash -c "printf 'tok\n' | bash local/bin/dfm secrets create FOO ."
  assert_failure 1
  assert_output --partial "Invalid secrets filename"
}

@test "dfm secrets create errors when the env name derives to nothing" {
  run bash -c "printf 'tok\n' | bash local/bin/dfm secrets create _TOKEN"
  assert_failure 1
  assert_output --partial "Could not derive a filename"
}

@test "dfm secrets show rejects a path-traversing name" {
  run bash local/bin/dfm secrets show ../evil
  assert_failure 1
  assert_output --partial "Invalid secrets name"
}

@test "dfm secrets create writes secrets.d directories owner-only" {
  local tmp perms
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  printf 'tok\n' | DOTFILES="$tmp" bash local/bin/dfm secrets create GITHUB_TOKEN
  perms="$(stat -c '%a' "$tmp/config/secrets.d" 2> /dev/null \
    || stat -f '%Lp' "$tmp/config/secrets.d")"
  assert_equal "$perms" "700"
}

@test "dfm secrets create re-tightens pre-existing broad permissions" {
  local tmp fperms dperms
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  # Simulate a secret created the old way, world-readable.
  mkdir -p "$tmp/config/fish/secrets.d" "$tmp/config/secrets.d"
  printf 'old\n' > "$tmp/config/secrets.d/github.sh"
  printf 'old\n' > "$tmp/config/fish/secrets.d/github.fish"
  chmod 644 "$tmp/config/secrets.d/github.sh" "$tmp/config/fish/secrets.d/github.fish"
  chmod 755 "$tmp/config/secrets.d"
  printf 'newtok\n' | DOTFILES="$tmp" bash local/bin/dfm secrets create GITHUB_TOKEN
  fperms="$(stat -c '%a' "$tmp/config/secrets.d/github.sh" 2> /dev/null \
    || stat -f '%Lp' "$tmp/config/secrets.d/github.sh")"
  dperms="$(stat -c '%a' "$tmp/config/secrets.d" 2> /dev/null \
    || stat -f '%Lp' "$tmp/config/secrets.d")"
  assert_equal "$fperms" "600"
  assert_equal "$dperms" "700"
}

@test "dfm secrets create tightens an existing file before writing to it" {
  local tmp fperms
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  mkdir -p "$tmp/config/secrets.d" "$tmp/config/fish/secrets.d/github.fish"
  printf 'old\n' > "$tmp/config/secrets.d/github.sh"
  chmod 644 "$tmp/config/secrets.d/github.sh"
  # A directory where the fish file belongs makes the first write fail. The
  # sh file is 0600 by then, because the modes are set before any write.
  run bash -c "printf 'newtok\n' | DOTFILES='$tmp' bash local/bin/dfm secrets create GITHUB_TOKEN"
  chmod 700 "$tmp/config/fish/secrets.d/github.fish"
  assert_failure 1
  assert_output --partial "Failed to write secret files"
  fperms="$(stat -c '%a' "$tmp/config/secrets.d/github.sh" 2> /dev/null \
    || stat -f '%Lp' "$tmp/config/secrets.d/github.sh")"
  assert_equal "$fperms" "600"
}

@test "dfm secrets remove deletes a secret present in only one shell" {
  local tmp
  tmp="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$tmp"
  fake_dotfiles "$tmp"
  printf 'tok\n' | DOTFILES="$tmp" bash local/bin/dfm secrets create GITHUB_TOKEN
  rm -f "$tmp/config/fish/secrets.d/github.fish"
  run bash -c "printf 'y\n' | DOTFILES='$tmp' bash local/bin/dfm secrets remove github"
  assert_success
  assert_file_not_exists "$tmp/config/secrets.d/github.sh"
}
