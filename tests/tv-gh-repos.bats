#!/usr/bin/env bats

# bats file_tags=bin

bats_require_minimum_version 1.5.0

# tv-gh-repos backs a television channel: it caches the repository list from
# gh and acts on a selected row. gh is stubbed, so nothing is fetched and no
# clone, pull or browser launch reaches the network. XDG_CACHE_HOME and
# GH_REPOS_CODE_ROOT point into the fixture, so neither the real cache nor
# ~/Code is read or written.

setup()
{
  load 'test_helper/common'
  common_setup
  # See tests/claude-hooks-misc.bats: keeps fixture commits off the
  # 1Password-backed signing key, which costs 60s and fails when locked.
  # This file alone spent 253s of the suite's runtime on that timeout.
  # Also keeps detached auto-maintenance from racing teardown's rm -rf.
  export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false \
    GIT_CONFIG_KEY_1=maintenance.auto GIT_CONFIG_VALUE_1=false

  TVR="$BATS_TEST_DIRNAME/../local/bin/tv-gh-repos"
  TMP="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMP/bin" "$TMP/cache" "$TMP/code"
  CALLS="$TMP/calls"
  CLIP="$TMP/clipboard"
  : > "$CALLS"
  for tool in bash env jq date stat sed awk sort cat mktemp mkdir rm mv printf head tr wc dirname basename; do
    src="$(command -v "$tool")" && ln -sf "$src" "$TMP/bin/$tool"
  done
  # Outside a project that pins git, its mise shim falls back to the next git on
  # PATH, and this PATH has none. Link the real one.
  ln -sf "$(type -aP git | grep -v '/mise/shims/' | head -1)" "$TMP/bin/git"

  cat > "$TMP/bin/gh" << STUB
#!/usr/bin/env bash
printf 'gh %s\n' "\$*" >> "$CALLS"

if [ "\$1" = "api" ]; then
  case "\$*" in
    *user/orgs*) printf '[{"login":"acme"}]\n' ;;
    *) printf 'tester\n' ;;
  esac
  exit 0
fi

if [ "\$1" = "repo" ] && [ "\$2" = "list" ]; then
  # GH_LIST_FAIL names the one owner whose listing fails
  [ "\$3" = "\${GH_LIST_FAIL:-}" ] && { printf 'boom\n' >&2; exit 1; }
  case "\$3" in
    tester)
      cat << 'JSON'
[
  {"nameWithOwner":"tester/alpha","visibility":"PUBLIC","isFork":false,
    "description":"first repo","url":"https://example.invalid/tester/alpha"},
  {"nameWithOwner":"tester/beta","visibility":"PRIVATE","isFork":true,
    "description":"a fork","url":"https://example.invalid/tester/beta"}
]
JSON
      ;;
    acme)
      cat << 'JSON'
[
  {"nameWithOwner":"acme/gamma","visibility":"PUBLIC","isFork":false,
    "description":"org repo","url":"https://example.invalid/acme/gamma"}
]
JSON
      ;;
    *) printf '[]\n' ;;
  esac
  exit 0
fi

if [ "\$1" = "repo" ] && [ "\$2" = "view" ]; then
  case "\$*" in
    *sshUrl*) printf 'git@example.invalid:%s.git\n' "\$3" ;;
    *url*) printf 'https://example.invalid/%s\n' "\$3" ;;
  esac
  exit 0
fi
STUB

  printf '#!/usr/bin/env bash\ncat > "%s"\n' "$CLIP" > "$TMP/bin/xclip"
  chmod +x "$TMP/bin/gh" "$TMP/bin/xclip"
}

tvr()
{
  run env PATH="$TMP/bin" HOME="$TMP/home" XDG_CACHE_HOME="$TMP/cache" \
    GH_REPOS_CODE_ROOT="$TMP/code" "$TVR" "$@"
}

# A local checkout of one of the fixture repositories.
clone_locally()
{
  local repo="$1"
  mkdir -p "$TMP/code/$(dirname "$repo")"
  git init --quiet -b main "$TMP/code/$repo"
  printf 'x\n' > "$TMP/code/$repo/file"
  git -C "$TMP/code/$repo" add -A
  git -C "$TMP/code/$repo" commit --quiet -m first
}

@test "tv-gh-repos: no command prints usage" {
  tvr
  assert_success
  assert_output --partial "clone"
  assert_output --partial "preview"
}

@test "tv-gh-repos: an unknown command exits 1" {
  tvr frobnicate
  assert_failure 1
}

@test "tv-gh-repos: refuses to run without gh" {
  rm "$TMP/bin/gh"
  tvr list
  assert_failure
  assert_output --partial "required command not found: gh"
}

@test "tv-gh-repos: list builds the cache and prints a row per repository" {
  tvr list
  assert_success
  assert_output --partial "tester/alpha"
  assert_output --partial "tester/beta"
  assert_output --partial "acme/gamma"
}

@test "tv-gh-repos: the cache files are written" {
  tvr list
  assert_file_not_empty "$TMP/cache/television/gh-repos/repos.json"
  assert_file_not_empty "$TMP/cache/television/gh-repos/repos.tsv"
}

@test "tv-gh-repos: organisations are included as well as the user" {
  tvr list
  grep -q 'gh repo list tester' "$CALLS"
  grep -q 'gh repo list acme' "$CALLS"
}

@test "tv-gh-repos: GH_REPOS_INCLUDE_ORGS=0 asks only for the user" {
  run env PATH="$TMP/bin" HOME="$TMP/home" XDG_CACHE_HOME="$TMP/cache" \
    GH_REPOS_CODE_ROOT="$TMP/code" GH_REPOS_INCLUDE_ORGS=0 "$TVR" list
  grep -q 'gh repo list tester' "$CALLS"
  run ! grep -q 'gh repo list acme' "$CALLS"
}

@test "tv-gh-repos: a second list inside the TTL does not call gh again" {
  tvr list
  : > "$CALLS"
  tvr list
  assert_file_empty "$CALLS"
}

@test "tv-gh-repos: --refresh rebuilds the cache anyway" {
  tvr list
  : > "$CALLS"
  tvr list --refresh
  grep -q 'gh repo list tester' "$CALLS"
}

@test "tv-gh-repos: an expired cache is rebuilt" {
  tvr list
  : > "$CALLS"
  run env PATH="$TMP/bin" HOME="$TMP/home" XDG_CACHE_HOME="$TMP/cache" \
    GH_REPOS_CODE_ROOT="$TMP/code" GH_REPOS_CACHE_TTL_SECONDS=0 "$TVR" list
  grep -q 'gh repo list tester' "$CALLS"
}

@test "tv-gh-repos: refresh says where the cache is" {
  tvr refresh
  assert_success
  assert_output --partial "Refreshed cache"
}

@test "tv-gh-repos: one owner failing does not lose the others" {
  # A single inaccessible organisation must not empty the whole list.
  run env PATH="$TMP/bin" HOME="$TMP/home" XDG_CACHE_HOME="$TMP/cache" \
    GH_REPOS_CODE_ROOT="$TMP/code" GH_LIST_FAIL=acme "$TVR" list
  assert_success
  assert_output --partial "tester/alpha"
  assert_output --partial "tester/beta"
  refute_output --partial "acme/gamma"
}

@test "tv-gh-repos: a refresh leaves a concurrent refresh's files alone" {
  # The exit trap used to glob owner.* and repos.*.* across the cache
  # dir, deleting whatever another refresh had in flight.
  tvr refresh
  assert_success
  local cache_dir
  cache_dir="$(dirname "$(find "$TMP/cache" -name repos.json | head -n 1)")"
  : > "$cache_dir/owner.ndjson.OTHER1"
  : > "$cache_dir/repos.json.OTHER2"
  mkdir "$cache_dir/refresh.OTHER3"
  tvr refresh
  assert_success
  assert_exists "$cache_dir/owner.ndjson.OTHER1"
  assert_exists "$cache_dir/repos.json.OTHER2"
  assert_dir_exists "$cache_dir/refresh.OTHER3"
  # and its own per-run dir is gone
  [ "$(find "$cache_dir" -maxdepth 1 -name 'refresh.*' | wc -l | tr -d ' ')" -eq 1 ]
}

@test "tv-gh-repos: an unknown list argument is rejected" {
  tvr list sideways
  assert_failure
  assert_output --partial "unknown list argument"
}

@test "tv-gh-repos: the public filter drops private repositories" {
  tvr list public
  assert_output --partial "tester/alpha"
  refute_output --partial "tester/beta"
}

@test "tv-gh-repos: the private filter keeps only private repositories" {
  tvr list private
  assert_output --partial "tester/beta"
  refute_output --partial "tester/alpha"
}

@test "tv-gh-repos: the forks filter splits forks from the rest" {
  tvr list forks
  assert_output --partial "tester/beta"
  refute_output --partial "tester/alpha"
  tvr list non-forks
  assert_output --partial "tester/alpha"
  refute_output --partial "tester/beta"
}

@test "tv-gh-repos: the user and organizations filters split by owner type" {
  tvr list user
  assert_output --partial "tester/alpha"
  refute_output --partial "acme/gamma"
  tvr list organizations
  assert_output --partial "acme/gamma"
  refute_output --partial "tester/alpha"
}

@test "tv-gh-repos: the cloned filter reflects what is on disk" {
  clone_locally "tester/alpha"
  tvr list cloned
  assert_output --partial "tester/alpha"
  refute_output --partial "acme/gamma"
}

@test "tv-gh-repos: the uncloned filter is the complement" {
  clone_locally "tester/alpha"
  tvr list uncloned
  refute_output --partial "tester/alpha"
  assert_output --partial "acme/gamma"
}

@test "tv-gh-repos: --json emits parseable JSON with the same repositories" {
  tvr list --json
  assert_success
  printf '%s' "$output" | jq -e 'type == "array"' > /dev/null
  printf '%s' "$output" | jq -e 'map(.nameWithOwner) | index("tester/alpha")' > /dev/null
}

@test "tv-gh-repos: a command that needs a repository says so" {
  for cmd in clone open pull edit copy-url; do
    tvr "$cmd"
    [ "$status" -ne 0 ] || {
      echo "$cmd accepted no argument"
      return 1
    }
    [[ "$output" == *"requires OWNER/REPO"* ]] || {
      echo "$cmd did not explain what it needs"
      return 1
    }
  done
}

@test "tv-gh-repos: a repository name that is not owner/repo is rejected" {
  # The name reaches git and gh command lines, so it is validated first.
  tvr clone 'evil; rm -rf /'
  assert_failure
  assert_output --partial "invalid repository name"
  run ! grep -q 'repo view' "$CALLS"
}

@test "tv-gh-repos: cloning something already cloned does nothing" {
  clone_locally "tester/alpha"
  tvr clone tester/alpha
  assert_success
  assert_output --partial "Already cloned"
  run ! grep -q 'repo view' "$CALLS"
}

@test "tv-gh-repos: a target that exists but is not a repository is an error" {
  mkdir -p "$TMP/code/tester/alpha"
  tvr clone tester/alpha
  assert_failure
  assert_output --partial "not a Git repository"
}

@test "tv-gh-repos: pulling something that is not cloned is an error" {
  tvr pull tester/alpha
  assert_failure
  assert_output --partial "not cloned"
}

@test "tv-gh-repos: pulling refuses to touch a dirty worktree" {
  # --ff-only would fail anyway, but the point is to say why before running
  # anything and to show what is dirty.
  clone_locally "tester/alpha"
  printf 'uncommitted\n' >> "$TMP/code/tester/alpha/file"
  tvr pull tester/alpha
  assert_failure
  assert_output --partial "worktree is dirty"
}

@test "tv-gh-repos: editing something that is not cloned is an error" {
  tvr edit tester/alpha
  assert_failure
  assert_output --partial "not cloned"
}

@test "tv-gh-repos: copy-url puts the url on the clipboard" {
  tvr copy-url tester/alpha
  assert_success
  assert_output --partial "Copied: https://example.invalid/tester/alpha"
  grep -q 'https://example.invalid/tester/alpha' "$CLIP"
}

@test "tv-gh-repos: copy-url says so when there is no clipboard command" {
  rm "$TMP/bin/xclip"
  tvr copy-url tester/alpha
  assert_failure
  assert_output --partial "no supported clipboard command"
}

@test "tv-gh-repos: open asks gh to open the page" {
  tvr open tester/alpha
  assert_success
  grep -q 'repo view tester/alpha --web' "$CALLS"
}
