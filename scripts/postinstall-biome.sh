#!/usr/bin/env bash
set -euo pipefail
# @description Migrate a project's biome.json after mise installs biome
#USAGE about "Migrate the active project's biome.json to the biome version mise just installed"
#
# The biome postinstall in config/mise/config.toml. It migrates the config of
# the project that triggered the install, so biome.json never lags the pin. CI
# skips this and fails on an unmigrated config instead (.mise/tasks/lint-biome).
# mise sets MISE_PROJECT_ROOT and puts the new biome on PATH.

config="${MISE_PROJECT_ROOT:-$PWD}/biome.json"

if [[ -n "${CI:-}" || ! -f "$config" ]]; then
  exit 0
fi

biome migrate --write --config-path="$config"
