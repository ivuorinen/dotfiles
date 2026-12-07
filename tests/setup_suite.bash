# shellcheck shell=bash
# Run-wide setup. bats calls setup_suite once per run, before any test, and
# its exports and unsets reach every test process. Per-test isolation is
# test_helper/common.bash; this file does what has to happen once, before a
# test moves HOME away from the real mise config.

# Sources one helper library through its entry point, load.bash.
bats_helper_load()
{ # <directory holding load.bash>
  local dir="$1"
  if [[ ! -f $dir/load.bash ]]; then
    printf 'bats helpers not installed: run mise install (no %s)\n' "$dir/load.bash" >&2
    return 1
  fi
  # shellcheck source=/dev/null
  source "$dir/load.bash"
}

setup_suite()
{
  local root before
  root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

  # The helper libraries are pinned in .mise/config.toml, and bats-assert
  # needs bats-support loaded first. Every test runs in its own process, and
  # bats-assert's load.bash finds each of its twelve files through a
  # `$(dirname …)` fork, about 40 ms in every test that loads it. So they are
  # loaded once here, and the functions they define are saved to one file
  # that common_setup sources.
  before="$(compgen -A function)"
  bats_helper_load "$(mise -C "$root" where npm:bats-support)/node_modules/bats-support" || return 1
  bats_helper_load "$(mise -C "$root" where npm:bats-assert)/node_modules/bats-assert" || return 1
  bats_helper_load "$(mise -C "$root" where http:bats-file)" || return 1
  # shellcheck disable=SC2046 # one function name per word
  declare -f $(compgen -A function | grep -vxF "$before") > "$BATS_RUN_TMPDIR/bats-helpers.bash"

  # Tests move HOME and the XDG directories. uv would then download every
  # dependency again into the test's empty cache, so keep the real one. mise
  # is left to the moved HOME on purpose: the pinned tools are already on
  # PATH, and pointing mise at the real config and trust records made it load
  # the user's global config inside tests, about 20 % slower and no longer
  # isolated from the machine.
  if [[ -z ${UV_CACHE_DIR-} ]] && command -v uv > /dev/null; then
    UV_CACHE_DIR="$(uv cache dir)"
    export UV_CACHE_DIR
  fi

  # "Already on PATH" has to hold without the shims. A shim runs mise, and
  # under a test's moved HOME mise finds neither its trust records (every
  # config, the repo's included, is "not trusted") nor its installs (it
  # downloads the tool again). So the active tools' own bin directories go
  # first and the shims dir is dropped; a command no mise tool provides, such
  # as git, then resolves to the system copy the shim would have run.
  local bins dir path=""
  local -a dirs
  bins="$(mise -C "$root" bin-paths 2> /dev/null | paste -sd : -)"
  IFS=: read -ra dirs <<< "$PATH"
  for dir in "${dirs[@]}"; do
    [[ $dir == */mise/shims ]] || path="${path:+$path:}$dir"
  done
  export PATH="${bins:+$bins:}$path"

  # git exports these to its hooks: the pre-push run, and the pre-commit run
  # of a commit that uses a temporary index (`git commit <path>`, `git-hunk
  # commit`). Left set, they point every git call in a test at the outer
  # repository instead of the throwaway one the test made, and a fixture
  # commit dies with "invalid object … Error building trees".
  unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR GIT_PREFIX
}
