#!/usr/bin/env bats

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  TMPDIR_TEST="$BATS_TEST_TMPDIR/work"
  mkdir -p "$TMPDIR_TEST"
  export TMPDIR_TEST
  # Point to non-existent config so neither parse block runs
  export X_ENV_GROUPING="$TMPDIR_TEST/nonexistent.yaml"
}

@test "x-env-list: exits 0 and prints group headers without config file" {
  run bash local/bin/x-env-list
  assert_success
  assert_output --partial "# "
}

@test "x-env-list: does not add bogus groups from YAML colon parsing" {
  local cfg="$TMPDIR_TEST/grouping.yaml"
  cat > "$cfg" << 'YAML'
custom_grouping: []
protected_keys: []
skipped_keys: []
YAML
  X_ENV_GROUPING="$cfg" run bash local/bin/x-env-list
  # "custom_grouping" should NOT appear as a group header;
  # it would if the file were re-parsed as colon-separated pairs
  refute_output --partial "# custom_grouping"
}
