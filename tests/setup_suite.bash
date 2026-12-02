# shellcheck shell=bash
# Run-wide setup. bats calls setup_suite once per run, before any test, and
# its exports and unsets reach every test process. Per-test isolation is
# test_helper/common.bash; this file does what has to happen once, before a
# test moves HOME away from the real mise config.

# Links one helper library under its own name in the run's library folder.
# mise names an install directory after its version (installs/http-bats-file/
# 0.4.0), while bats_load_library finds a library by name.
bats_helper_link()
{ # <name> <directory holding load.bash>
  if [[ ! -f $2/load.bash ]]; then
    printf 'bats helpers not installed: run mise install (no %s)\n' "$2/load.bash" >&2
    return 1
  fi
  ln -s "$2" "$BATS_RUN_TMPDIR/bats-lib/$1"
}

setup_suite()
{
  local root
  root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

  # The helper libraries are pinned in .mise/config.toml.
  mkdir -p "$BATS_RUN_TMPDIR/bats-lib"
  bats_helper_link bats-support "$(mise -C "$root" where npm:bats-support)/node_modules/bats-support" || return 1
  bats_helper_link bats-assert "$(mise -C "$root" where npm:bats-assert)/node_modules/bats-assert" || return 1
  bats_helper_link bats-file "$(mise -C "$root" where http:bats-file)" || return 1
  export BATS_LIB_PATH="$BATS_RUN_TMPDIR/bats-lib${BATS_LIB_PATH:+:$BATS_LIB_PATH}"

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

  # A git hook (the pre-push run) exports these for the repository being
  # pushed. Left set, they point every git call in a test at that repository
  # instead of the throwaway one the test made.
  unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR GIT_PREFIX
}
