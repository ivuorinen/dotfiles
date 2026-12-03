#!/usr/bin/env bats
#
# check-exclusion-drift is the only thing keeping the third-party exclusion
# lists (.grype.yaml, .codacy.yml, [tool.ruff], [tool.bandit],
# .mega-linter.yml, codeql-config.yml, .yamllint.yml) in step -- .codacy.yml states the requirement in prose but
# nothing enforced it before this gate. The tests that matter are the failing
# ones: a checker that always exits 0 reports green forever and is worse than
# no checker at all.
#
# Each test builds a throwaway fixture repo and points the script at it with
# EXCLUSION_CHECK_ROOT, so nothing here depends on the live config files.

# bats file_tags=scripts

setup()
{
  load 'test_helper/common'
  common_setup
  CHECK="$BATS_TEST_DIRNAME/../scripts/check-exclusion-drift.py"
  export EXCLUSION_CHECK_ROOT="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$EXCLUSION_CHECK_ROOT"

  cat > "$EXCLUSION_CHECK_ROOT/.grype.yaml" << 'EOF'
exclude:
  - "./tools/**"
  - "./node_modules/**"
EOF

  cat > "$EXCLUSION_CHECK_ROOT/.codacy.yml" << 'EOF'
exclude_paths:
  - "tools/**"
  - "node_modules/**"
EOF

  cat > "$EXCLUSION_CHECK_ROOT/pyproject.toml" << 'EOF'
[tool.ruff]
extend-exclude = ["tools"]

[tool.bandit]
exclude_dirs = ["./tools", "./node_modules"]
EOF

  cat > "$EXCLUSION_CHECK_ROOT/.mega-linter.yml" << 'EOF'
FILTER_REGEX_EXCLUDE: >
  (node_modules|tools)
EOF

  cat > "$EXCLUSION_CHECK_ROOT/.yamllint.yml" << 'EOF'
extends: default

ignore: |
  node_modules
  tools/*

rules:
  line-length: disable
EOF
}

@test "check-exclusion-drift: --update writes a baseline" {
  run "$CHECK" --update
  assert_success
  assert_file_exists "$EXCLUSION_CHECK_ROOT/.exclusion-baseline.json"
}

@test "check-exclusion-drift: passes when nothing has moved" {
  "$CHECK" --update
  run "$CHECK"
  assert_success
  assert_output --partial "OK"
}

@test "check-exclusion-drift: fails when a tree is missing a baseline" {
  run "$CHECK"
  assert_failure 1
  assert_output --partial "no baseline"
}

@test "check-exclusion-drift: catches a tree added to only one gate" {
  "$CHECK" --update
  # The drift this whole gate exists to catch: a new vendored tree lands in
  # .codacy.yml and nobody mirrors it into the other four.
  printf '  - "config/fzf/**"\n' >> "$EXCLUSION_CHECK_ROOT/.codacy.yml"
  run "$CHECK"
  assert_failure 1
  assert_output --partial "NEW"
  assert_output --partial "config/fzf"
  assert_output --partial "absent from"
}

@test "check-exclusion-drift: catches a tree dropped from every gate" {
  "$CHECK" --update
  cat > "$EXCLUSION_CHECK_ROOT/.grype.yaml" << 'EOF'
exclude:
  - "./tools/**"
EOF
  cat > "$EXCLUSION_CHECK_ROOT/.codacy.yml" << 'EOF'
exclude_paths:
  - "tools/**"
EOF
  cat > "$EXCLUSION_CHECK_ROOT/pyproject.toml" << 'EOF'
[tool.ruff]
extend-exclude = ["tools"]

[tool.bandit]
exclude_dirs = ["./tools"]
EOF
  cat > "$EXCLUSION_CHECK_ROOT/.mega-linter.yml" << 'EOF'
FILTER_REGEX_EXCLUDE: >
  (tools)
EOF
  cat > "$EXCLUSION_CHECK_ROOT/.yamllint.yml" << 'EOF'
ignore: |
  tools
EOF
  run "$CHECK"
  assert_failure 1
  assert_output --partial "DROPPED"
  assert_output --partial "node_modules"
}

@test "check-exclusion-drift: catches coverage changing for an existing tree" {
  "$CHECK" --update
  # tools loses its ruff entry but stays everywhere else -- the matrix changes
  # even though no tree appears or disappears.
  cat > "$EXCLUSION_CHECK_ROOT/pyproject.toml" << 'EOF'
[tool.ruff]
extend-exclude = []

[tool.bandit]
exclude_dirs = ["./tools", "./node_modules"]
EOF
  run "$CHECK"
  assert_failure 1
  assert_output --partial "CHANGED"
  assert_output --partial "no longer in"
  assert_output --partial "ruff"
}

@test "check-exclusion-drift: normalises ./ prefixes and glob suffixes" {
  # ./tools/** and tools must be recognised as the same tree, otherwise every
  # gate looks like it covers something different and the check is noise.
  "$CHECK" --update
  baseline="$EXCLUSION_CHECK_ROOT/.exclusion-baseline.json"
  run grep -c '"tools"' "$baseline"
  assert_success
  run grep -c 'tools/\*\*' "$baseline"
  assert_output "0"
}

@test "check-exclusion-drift: reads the yamllint ignore block scalar" {
  "$CHECK" --update
  # yamllint's ignore list is one gitignore-style string, not a YAML list:
  # the `rules:` key after the block must not be read as an entry, and an
  # entry added inside the block must count.
  run grep -cE 'rules|line-length' "$EXCLUSION_CHECK_ROOT/.exclusion-baseline.json"
  assert_output "0"
  cat > "$EXCLUSION_CHECK_ROOT/.yamllint.yml" << 'EOF'
extends: default

ignore: |
  node_modules
  tools/*
  config/mise/locks

rules:
  line-length: disable
EOF
  run "$CHECK"
  assert_failure 1
  assert_output --partial "NEW      config/mise/locks"
  assert_output --partial "covered by: yamllint"
}

@test "check-exclusion-drift: real repo config is in step with its baseline" {
  # Guards the committed .exclusion-baseline.json against being stale.
  unset EXCLUSION_CHECK_ROOT
  run "$CHECK"
  assert_success
}
