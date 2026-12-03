#!/usr/bin/env bats

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  STUB_DIR="$BATS_TEST_TMPDIR/stubs"
  mkdir -p "$STUB_DIR"
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"

  # mysql stub: returns two table names, honoring -N (skip header row)
  # like the real client — the script relies on -N instead of sed
  cat > "$STUB_DIR/mysql" << 'STUB'
#!/usr/bin/env sh
skip_header=0
for arg in "$@"; do
  [ "$arg" = "-N" ] && skip_header=1
done
[ "$skip_header" -eq 1 ] || printf "Tables_in_db (wp_)\n"
printf "wp_options\n"
printf "wp_posts\n"
STUB
  chmod +x "$STUB_DIR/mysql"

  # mysqldump stub: records arg count and each arg on its own line
  cat > "$STUB_DIR/mysqldump" << STUB
#!/usr/bin/env sh
echo "\$#" > "$STUB_DIR/argc.txt"
printf "%s\n" "\$@" > "$STUB_DIR/args.txt"
STUB
  chmod +x "$STUB_DIR/mysqldump"

  export PATH="$STUB_DIR:$PATH"
  export STUB_DIR REPO_ROOT

  # The script writes its <db>_<name>_<timestamp>.sql dump to the current
  # directory. Run from inside STUB_DIR so that artifact lands there and is
  # removed by teardown instead of polluting the repo root.
  cd "$STUB_DIR" || return 1
}

@test "x-backup-mysql-with-prefix: passes each table as a separate argument" {
  run bash "$REPO_ROOT/local/bin/x-backup-mysql-with-prefix" wp_ mysite wordpress
  assert_success
  local argc
  argc=$(cat "$STUB_DIR/argc.txt")
  # database + wp_options + wp_posts = 3 args
  [ "$argc" -eq 3 ]
}

@test "x-backup-mysql-with-prefix: exits 1 without required arguments" {
  run bash "$REPO_ROOT/local/bin/x-backup-mysql-with-prefix"
  assert_failure 1
}
