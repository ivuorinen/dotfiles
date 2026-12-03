#!/usr/bin/env bats

# bats file_tags=bin

bats_require_minimum_version 1.5.0

setup()
{
  load 'test_helper/common'
  common_setup
  STUB_DIR="$BATS_TEST_TMPDIR/stubs"
  mkdir -p "$STUB_DIR"

  # quota stub: returns a line with quota field = 0
  cat > "$STUB_DIR/quota" << 'STUB'
#!/usr/bin/env sh
printf '%s\n' "Filesystem  kbytes  quota  limit"
printf '%s\n' "---"
printf '%s\n' "/dev/disk1  1000    0      0"
STUB
  chmod +x "$STUB_DIR/quota"

  export PATH="$STUB_DIR:$PATH"
  export STUB_DIR
}

@test "x-quota-usage: skips zero-quota rows without dividing by zero" {
  run local/bin/x-quota-usage
  assert_success
  refute_output --partial "division by zero"
  # The only row has quota 0, so it is filtered out and no table is rendered.
  refute_output --partial "Mount"
}

@test "x-quota-usage: renders a usage bar for a non-zero quota" {
  cat > "$STUB_DIR/quota" << 'STUB'
#!/usr/bin/env sh
printf '%s\n' "Filesystem  kbytes   quota    limit"
printf '%s\n' "---"
printf '%s\n' "/dev/disk1  500000   1000000  1200000"
STUB
  chmod +x "$STUB_DIR/quota"

  # Force LC_ALL=C so the awk "%.1f" percentage uses a '.' decimal
  # separator regardless of the host locale (e.g. fi_FI prints "50,0").
  run env LC_ALL=C local/bin/x-quota-usage
  assert_success
  assert_output --partial "Mount"
  assert_output --partial "50.0%"
  # The 25-char bar of '#'/'_' inside brackets must actually render.
  assert_output --regexp '\[[#_]{25}\]'
}

@test "x-quota-usage: exits 1 when quota output is empty" {
  printf '#!/usr/bin/env sh\n' > "$STUB_DIR/quota"
  chmod +x "$STUB_DIR/quota"

  run local/bin/x-quota-usage
  assert_failure 1
  assert_output --partial "quota was empty"
}
