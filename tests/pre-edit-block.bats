#!/usr/bin/env bats
#
# Coverage for .claude/hooks/pre-edit-block.sh — the PreToolUse guard that
# blocks edits to vendored and submodule files, and blocks both reads
# and edits of real secrets.d fish files.
#
# The guard's patterns are all anchored with a leading `*/`, so every path
# here is absolute. A bare "tools/dotbot/x" would not match, and a test using one
# would pass while proving nothing.

bats_require_minimum_version 1.5.0

setup()
{
  HOOK="${BATS_TEST_DIRNAME}/../.claude/hooks/pre-edit-block.sh"
  REPO=/home/someone/.dotfiles
  export HOOK REPO
  # Set by Copilot CLI in its hooks; inherited, they would turn every refusal
  # below into Copilot's JSON deny (exit 0).
  unset COPILOT_PROJECT_DIR COPILOT_HOOK_DIR
}

# Feed the hook a PreToolUse payload for one file path and tool.
# Tool defaults to Edit — the guard treats Read differently, and every
# Read-specific case names the tool explicitly.
decide()
{
  bash "$HOOK" <<< "$(jq -cn --arg fp "$1" --arg tool "${2:-Edit}" \
    '{tool_name: $tool, tool_input: {file_path: $fp}}')"
}

# Copilot CLI payloads (shapes captured from its hooks): the same Claude tool
# names with Copilot's own inputs. copilot_tool TOOL JSON-INPUT;
# copilot_patch PATCH-TEXT is apply_patch, which arrives as Edit with the
# patch text itself as tool_input.
copilot_tool()
{
  bash "$HOOK" <<< "$(jq -cn --arg t "$1" --argjson in "$2" '{tool_name: $t, tool_input: $in}')"
}
copilot_patch()
{
  bash "$HOOK" <<< "$(jq -cn --arg p "$1" '{tool_name: "Edit", tool_input: $p}')"
}

@test "pre-edit-block: blocks vendored files" {
  run -2 decide "$REPO/config/fish/functions/bass.fish"
  [[ "$output" == *"do not edit it in place"* ]]
}

# fzf is no longer vendored: its shell integration comes from the mise binary,
# so the former vendored paths and the fzf loaders must be editable.
@test "pre-edit-block: the fzf loaders are project code" {
  run -0 decide "$REPO/config/fzf/fzf.bash"
  run -0 decide "$REPO/config/fzf/fzf.zsh"
}

@test "pre-edit-block: a generated man page is still writable" {
  run -0 decide "$REPO/local/man/man1/dfm.1"
}

# A vendored group added after an audit found these five editable
# despite sitting beside 60+ hand-written functions with no naming signal.
@test "pre-edit-block: blocks the vendored fish plugin functions" {
  run -2 decide "$REPO/config/fish/functions/fisher.fish"
  run -2 decide "$REPO/config/fish/functions/bass.fish"
  run -2 decide "$REPO/config/fish/functions/__bass.py"
  run -2 decide "$REPO/config/fish/functions/__z_add.fish"
  run -2 decide "$REPO/config/fish/functions/__z_clean.fish"
  [[ "$output" == *"vendored-files.md"* ]]
}

@test "pre-edit-block: blocks files inside git submodules" {
  run -2 decide "$REPO/tools/dotbot/src/dotbot/cli.py"
  run -2 decide "$REPO/tools/antidote/functions/antidote"
  [[ "$output" == *"submodule"* ]]
  run -2 decide "$REPO/config/cheat/cheatsheets/tldr/tldr/umask"
  run -2 decide "$REPO/config/cheat/cheatsheets/community/foo"
}

@test "pre-edit-block: blocks edits to real secrets.d fish files" {
  run -2 decide "$REPO/config/fish/secrets.d/github.fish"
  [[ "$output" == *"gitignored"* ]]
}

# The .example files are the committed templates — they are the one thing in
# secrets.d that is meant to be edited.
@test "pre-edit-block: allows the secrets.d example templates" {
  run -0 decide "$REPO/config/fish/secrets.d/github.fish.example"
}

@test "pre-edit-block: allows ordinary repo files" {
  run -0 decide "$REPO/local/bin/dfm"
  run -0 decide "$REPO/config/fish/functions/mkcd.fish"
  run -0 decide "$REPO/README.md"
}

# Reads are governed by a separate branch: secrets are credentials, so reading
# one is as forbidden as writing it.
@test "pre-edit-block: blocks reading a real secrets.d fish file" {
  run -2 decide "$REPO/config/fish/secrets.d/github.fish" Read
  [[ "$output" == *"contains secrets"* ]]
}

@test "pre-edit-block: allows reading the secrets.d example" {
  run -0 decide "$REPO/config/fish/secrets.d/github.fish.example" Read
}

# The bash/zsh tree holds .sh credentials and was matched by neither branch,
# which only knew `*.fish` (agent-loopholes-da375736).
@test "pre-edit-block: guards the bash/zsh secrets tree for reads and edits" {
  run -2 decide "$REPO/config/secrets.d/tfs.sh" Read
  run -2 decide "$REPO/config/secrets.d/tfs.sh"
  run -0 decide "$REPO/config/secrets.d/github.sh.example" Read
  run -0 decide "$REPO/config/secrets.d/README.md"
}

# Deliberate asymmetry: vendored files are read-only, not read-blocked. A Read
# of a vendored file is legitimate; only Edit/Write is refused.
@test "pre-edit-block: reading a vendored file is allowed" {
  run -0 decide "$REPO/config/fish/functions/bass.fish" Read
  run -0 decide "$REPO/config/fish/functions/fisher.fish" Read
}

# The raw path was matched unnormalised, so case (APFS is case-insensitive),
# `./`, `//` and `..` spellings reached protected files (agent-loopholes-88c3bb49).
@test "pre-edit-block: normalises case, dot and doubled-slash spellings" {
  run -2 decide "./CONFIG/FISH/FUNCTIONS/BASS.FISH" Write
  run -2 decide "$REPO/tools/./dotbot/x" Write
  run -2 decide "$REPO/tools//dotbot/x" Write
  run -2 decide "$REPO/tools/x/../dotbot/x" Write
  run -2 decide "$REPO/CONFIG/FISH/SECRETS.D/github.fish" Read
  run -0 decide "$REPO/./local/bin/dfm" Write
}

# Grep and Glob read file content and names, NotebookEdit writes; all three
# were outside the matcher (agent-loopholes-9168e487).
search()
{
  bash "$HOOK" <<< "$(jq -cn --arg tool "$1" --arg path "$2" --arg extra "${3:-}" '
    {tool_name: $tool, tool_input: ({path: $path} | if $extra == "" then . elif $tool == "Grep" then .glob = $extra else .pattern = $extra end)}
  ')"
}

# A Grep glob overrides ripgrep's ignore rules, so `**/github.fish` under
# config/fish read the gitignored credentials (agent-loopholes-85be385e).
@test "pre-edit-block: a Grep glob over a directory holding a secrets tree is refused" {
  # shellcheck disable=SC2030,SC2031
  export CLAUDE_PROJECT_DIR="$REPO"
  run -2 search Grep "config/fish" "**/github.fish"
  [[ "$output" == *"overrides ripgrep's ignore rules"* ]]
  run -2 search Grep "$REPO/config" "*.sh"
  run -2 search Grep "$REPO" "*.fish"
  run -2 search Grep "" "*.fish"
  run -2 search Grep "$REPO/config/fish/../fish" "*.fish"
  run -0 search Grep "$REPO/local/bin" "*.sh"
  run -0 search Grep "config/nvim" "*.lua"
  run -0 search Grep "config/fish" "*.example"
  run -0 search Grep "$REPO/config"
}

@test "pre-edit-block: guards Grep, Glob and NotebookEdit paths" {
  run -2 search Grep "$REPO/config/fish/secrets.d"
  run -2 search Grep "$REPO/config" "secrets.d/*.fish"
  run -2 search Glob "$REPO/config/secrets.d"
  run -2 search Glob "$REPO" "config/fish/secret?.d/*"
  run -0 search Grep "$REPO/local/bin"
  run -0 search Glob "$REPO" "**/*.md"
  run -0 search Grep "$REPO/config/fish/functions/bass.fish"
  run -0 bash -c 'bash "$1" <<< "$(jq -cn "{tool_name: \"Grep\", tool_input: {pattern: \"secrets.d\"}}")"' _ "$HOOK"
  run -2 bash -c 'bash "$1" <<< "$(jq -cn --arg p "$2" "{tool_name: \"NotebookEdit\", tool_input: {notebook_path: \$p}}")"' _ "$HOOK" "$REPO/tools/dotbot/x.ipynb"
  run -0 bash -c 'bash "$1" <<< "$(jq -cn --arg p "$2" "{tool_name: \"NotebookEdit\", tool_input: {notebook_path: \$p}}")"' _ "$HOOK" "$REPO/notes/x.ipynb"
}

# Fails closed: a payload the guard cannot understand is refused rather than
# waved through, so a schema change surfaces as a block instead of silence.
@test "pre-edit-block: refuses a payload with no file_path" {
  run -2 bash -c 'bash "$1" <<< "{\"tool_name\":\"Edit\"}"' _ "$HOOK"
  [[ "$output" == *"invalid hook payload"* ]]
  run -2 bash -c 'bash "$1" <<< "not json at all"' _ "$HOOK"
}

# Copilot's view/create/edit send `path`: it was refused as a payload with no
# file_path, which blocked every native read and edit under Copilot.
@test "pre-edit-block: guards Copilot CLI's path field" {
  run -0 copilot_tool Read "{\"path\": \"$REPO/AGENTS.md\", \"view_range\": [1, 5]}"
  run -2 copilot_tool Read "{\"path\": \"$REPO/config/fish/secrets.d/github.fish\"}"
  [[ "$output" == *"do not read"* ]]
  run -0 copilot_tool Write "{\"path\": \"$REPO/notes/new.md\", \"file_text\": \"x\"}"
  run -2 copilot_tool Edit "{\"path\": \"$REPO/config/fish/functions/bass.fish\"}"
}

# Copilot's rg and glob name their roots in `paths` (a string, or a list).
@test "pre-edit-block: guards Copilot CLI's search roots" {
  # shellcheck disable=SC2030,SC2031
  export CLAUDE_PROJECT_DIR="$REPO"
  run -0 copilot_tool Grep "{\"pattern\": \"x\", \"paths\": \"$REPO/local/bin\", \"glob\": \"*.sh\"}"
  run -0 copilot_tool Grep "{\"pattern\": \"x\", \"paths\": \"$REPO\"}"
  run -2 copilot_tool Grep "{\"pattern\": \"x\", \"paths\": \"$REPO/config/fish/secrets.d\"}"
  run -2 copilot_tool Grep "{\"pattern\": \"x\", \"paths\": \"$REPO/config/fish\", \"glob\": \"*.fish\"}"
  [[ "$output" == *"overrides ripgrep's ignore rules"* ]]
  run -2 copilot_tool Grep "{\"pattern\": \"x\", \"paths\": [\"$REPO/local/bin\", \"$REPO/config\"], \"glob\": \"*.sh\"}"
  run -0 copilot_tool Glob "{\"pattern\": \"**/*.md\", \"paths\": \"$REPO\"}"
  run -2 copilot_tool Glob "{\"pattern\": \"*\", \"paths\": \"$REPO/config/secrets.d\"}"
}

# apply_patch arrives as Edit with the patch text as tool_input; every file
# header in it is a target, including a move's destination.
@test "pre-edit-block: guards every file in a Copilot apply_patch" {
  nl=$'\n'
  run -0 copilot_patch "*** Begin Patch${nl}*** Update File: $REPO/notes/a.md${nl}@@${nl}-x${nl}+y${nl}*** End Patch"
  run -0 copilot_patch "*** Begin Patch${nl}*** Add File: $REPO/notes/b.md${nl}+hello${nl}*** End Patch"
  run -2 copilot_patch "*** Begin Patch${nl}*** Add File: $REPO/config/fish/secrets.d/github.fish${nl}+x${nl}*** End Patch"
  [[ "$output" == *"holds credentials"* ]]
  run -2 copilot_patch "*** Begin Patch${nl}*** Update File: $REPO/notes/a.md${nl}@@${nl}-x${nl}+y${nl}*** Update File: $REPO/tools/dotbot/x.py${nl}@@${nl}-a${nl}+b${nl}*** End Patch"
  [[ "$output" == *"vendored or inside a submodule"* ]]
  run -2 copilot_patch "*** Begin Patch${nl}*** Update File: $REPO/notes/a.md${nl}*** Move to: $REPO/config/secrets.d/x${nl}*** End Patch"
  run -2 copilot_patch "*** Begin Patch${nl}*** Delete File: $REPO/config/fish/functions/bass.fish${nl}*** End Patch"
  run -2 copilot_patch "*** Begin Patch${nl}  *** Update File: $REPO/config/fish/secrets.d/github.fish${nl}*** End Patch"
  # No file header at all: nothing to check, so it fails closed.
  run -2 copilot_patch "*** Begin Patch${nl}*** End Patch"
  [[ "$output" == *"invalid hook payload"* ]]
}

# Copilot treats a failing hook (exit 2) as a deny with no reason attached, so
# under Copilot a refusal is its JSON decision on stdout with exit 0.
@test "pre-edit-block: under Copilot a refusal is a JSON deny carrying its reason" {
  export COPILOT_PROJECT_DIR="$REPO"
  run -0 copilot_tool Edit "{\"path\": \"$REPO/config/fish/functions/bass.fish\"}"
  [ "$(printf '%s' "$output" | jq -r '.permissionDecision')" = "deny" ]
  [[ "$(printf '%s' "$output" | jq -r '.permissionDecisionReason')" == *"vendored or inside a submodule"* ]]
  run -0 copilot_patch "*** Begin Patch"$'\n'"*** End Patch"
  [ "$(printf '%s' "$output" | jq -r '.permissionDecision')" = "deny" ]
  run -0 copilot_tool Read "{\"path\": \"$REPO/AGENTS.md\"}"
  [ -z "$output" ]
}
