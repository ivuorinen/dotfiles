#!/usr/bin/env bats

# bats file_tags=theme

setup()
{
  load 'test_helper/common'
  common_setup
  TMPDIR_TEST="$BATS_TEST_TMPDIR/work"
  mkdir -p "$TMPDIR_TEST"
  export XDG_STATE_HOME="$TMPDIR_TEST"
  export THEME_HANDLERS_DIR="$TMPDIR_TEST/handlers.d"
  mkdir -p "$THEME_HANDLERS_DIR"
  APPLY="$BATS_TEST_DIRNAME/../config/theme/apply"
  export DOTFILES_THEME_FAMILY=catppuccin
}

counting_handler()
{
  cat > "$THEME_HANDLERS_DIR/count" << 'STUB'
#!/usr/bin/env bash
echo run >> "$TMPDIR_TEST/handler-runs"
STUB
  chmod +x "$THEME_HANDLERS_DIR/count"
}

@test "apply: records the applied family" {
  run "$APPLY" dark
  assert_success
  assert_equal "$(cat "$TMPDIR_TEST/dotfiles-theme/applied-family")" "catppuccin"
  # The choice file belongs to the user (`dfm theme family`); apply never writes it.
  assert_not_exists "$TMPDIR_TEST/dotfiles-theme/choice"
}

@test "apply: drops an older apply's family record and never reads it" {
  local state="$TMPDIR_TEST/dotfiles-theme"
  mkdir -p "$state"
  # The record older applies kept; it must not act as a saved choice.
  echo kanagawa > "$state/family"
  unset DOTFILES_THEME_FAMILY
  run "$APPLY" dark
  assert_success
  assert_not_exists "$state/family"
  assert_equal "$(cat "$state/applied-family")" "$(cat "$DOTFILES/config/theme/family")"
}

@test "apply: same mode and family skips the handlers" {
  counting_handler
  TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" dark
  TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" dark
  [ "$(wc -l < "$TMPDIR_TEST/handler-runs")" -eq 1 ]
}

@test "apply: a family switch at the same mode re-runs the handlers" {
  counting_handler
  TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" dark
  DOTFILES_THEME_FAMILY=kanagawa TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" dark
  [ "$(wc -l < "$TMPDIR_TEST/handler-runs")" -eq 2 ]
  assert_equal "$(cat "$TMPDIR_TEST/dotfiles-theme/applied-family")" "kanagawa"
}

@test "apply: logs stderr from a handler that exits 0 at INFO" {
  cat > "$THEME_HANDLERS_DIR/notes" << 'STUB'
#!/usr/bin/env bash
echo "theme: active family ships no palette for x; removed stale link" >&2
exit 0
STUB
  chmod +x "$THEME_HANDLERS_DIR/notes"
  run "$APPLY" dark
  assert_success
  grep -q "INFO handler 'notes': theme: active family ships no palette" "$TMPDIR_TEST/dotfiles-theme/log"
  assert_not_exists "$TMPDIR_TEST/dotfiles-theme/.handler-notes.err"
}

@test "apply: an unresolvable family still runs handlers and logs a WARN" {
  counting_handler
  DOTFILES_THEME_FAMILY=../nope TMPDIR_TEST="$TMPDIR_TEST" run "$APPLY" dark
  assert_success
  [ "$(wc -l < "$TMPDIR_TEST/handler-runs")" -eq 1 ]
  grep -q 'family unresolvable' "$TMPDIR_TEST/dotfiles-theme/log"
  assert_equal "$(cat "$TMPDIR_TEST/dotfiles-theme/applied-family")" "-"
}

@test "apply: rejects unknown mode" {
  run "$APPLY" purple
  assert_failure 2
  assert_output --partial "unknown mode 'purple'"
}

@test "apply: writes mode atomically when valid" {
  run "$APPLY" light
  assert_success
  assert_equal "$(cat "$TMPDIR_TEST/dotfiles-theme/mode")" "light"
}

@test "apply: idempotent (skip handlers on no-change)" {
  cat > "$THEME_HANDLERS_DIR/touched" << 'STUB'
#!/usr/bin/env bash
touch "$TMPDIR_TEST/handler-ran-$1"
STUB
  chmod +x "$THEME_HANDLERS_DIR/touched"
  TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" light
  rm -f "$TMPDIR_TEST/handler-ran-light"
  TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" light
  # Second call should NOT have re-run the handler
  assert_file_not_exists "$TMPDIR_TEST/handler-ran-light"
}

@test "apply: forks each handler in parallel with mode arg" {
  cat > "$THEME_HANDLERS_DIR/h1" << 'STUB'
#!/usr/bin/env bash
echo "h1 $1" > "${TMPDIR_TEST}/h1.out"
STUB
  cat > "$THEME_HANDLERS_DIR/h2" << 'STUB'
#!/usr/bin/env bash
echo "h2 $1" > "${TMPDIR_TEST}/h2.out"
STUB
  chmod +x "$THEME_HANDLERS_DIR/h1" "$THEME_HANDLERS_DIR/h2"
  TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" dark
  assert_equal "$(cat "$TMPDIR_TEST/h1.out")" "h1 dark"
  assert_equal "$(cat "$TMPDIR_TEST/h2.out")" "h2 dark"
}

@test "apply: continues when one handler fails" {
  cat > "$THEME_HANDLERS_DIR/ok" << 'STUB'
#!/usr/bin/env bash
echo "ok $1" > "${TMPDIR_TEST}/ok.out"
STUB
  cat > "$THEME_HANDLERS_DIR/bad" << 'STUB'
#!/usr/bin/env bash
exit 7
STUB
  chmod +x "$THEME_HANDLERS_DIR/ok" "$THEME_HANDLERS_DIR/bad"
  TMPDIR_TEST="$TMPDIR_TEST" run "$APPLY" light
  assert_success
  assert_equal "$(cat "$TMPDIR_TEST/ok.out")" "ok light"
  grep -q "WARN handler 'bad' exit=7" "$TMPDIR_TEST/dotfiles-theme/log"
}

failing_handler()
{
  cat > "$THEME_HANDLERS_DIR/flaky" << 'STUB'
#!/usr/bin/env bash
echo run >> "$TMPDIR_TEST/flaky-runs"
exit 1
STUB
  chmod +x "$THEME_HANDLERS_DIR/flaky"
}

# Age the retry file past apply's backoff window.
age_retry_file()
{
  touch -t 202001010000 "$TMPDIR_TEST/dotfiles-theme/retry"
}

# apply.lock outlives every apply (a lock file is never unlinked), so a
# released lock is one another process can take.
lock_is_free()
{
  bash -c '. "$1"; _acquire_lock "$2"' _ \
    "$DOTFILES/config/theme/_lib.sh" "$TMPDIR_TEST/dotfiles-theme/apply.lock"
}

@test "apply: a failed handler is re-run alone once the backoff passes" {
  failing_handler
  counting_handler
  TMPDIR_TEST="$TMPDIR_TEST" run "$APPLY" dark
  assert_success
  assert_equal "$(cat "$TMPDIR_TEST/dotfiles-theme/mode")" "dark"
  assert_equal "$(cat "$TMPDIR_TEST/dotfiles-theme/retry")" "flaky"
  grep -q 'handler failure; retrying flaky' "$TMPDIR_TEST/dotfiles-theme/log"
  age_retry_file
  TMPDIR_TEST="$TMPDIR_TEST" run "$APPLY" dark
  assert_success
  [ "$(wc -l < "$TMPDIR_TEST/flaky-runs")" -eq 2 ]
  [ "$(wc -l < "$TMPDIR_TEST/handler-runs")" -eq 1 ]
}

@test "apply: a failing handler is not retried inside the backoff window" {
  failing_handler
  TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" dark
  TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" dark
  TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" dark
  [ "$(wc -l < "$TMPDIR_TEST/flaky-runs")" -eq 1 ]
}

@test "apply: a retried handler that succeeds clears the retry file" {
  failing_handler
  TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" dark
  printf '#!/usr/bin/env bash\nexit 0\n' > "$THEME_HANDLERS_DIR/flaky"
  age_retry_file
  TMPDIR_TEST="$TMPDIR_TEST" run "$APPLY" dark
  assert_success
  assert_not_exists "$TMPDIR_TEST/dotfiles-theme/retry"
}

@test "apply: a mode change runs every handler despite a pending retry" {
  failing_handler
  counting_handler
  TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" dark
  TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" light
  [ "$(wc -l < "$TMPDIR_TEST/flaky-runs")" -eq 2 ]
  [ "$(wc -l < "$TMPDIR_TEST/handler-runs")" -eq 2 ]
}

@test "apply: concurrent applies past the backoff retry once" {
  export TMPDIR_TEST
  cat > "$THEME_HANDLERS_DIR/flaky" << 'STUB'
#!/usr/bin/env bash
echo run >> "$TMPDIR_TEST/flaky-runs"
sleep 1
exit 1
STUB
  chmod +x "$THEME_HANDLERS_DIR/flaky"
  "$APPLY" dark
  age_retry_file
  for _ in 1 2 3 4 5 6; do
    "$APPLY" dark &
  done
  wait
  # One run from the flip, one retry for the whole window.
  [ "$(wc -l < "$TMPDIR_TEST/flaky-runs")" -eq 2 ]
  assert_equal "$(cat "$TMPDIR_TEST/dotfiles-theme/retry")" "flaky"
  lock_is_free
}

@test "apply: a flip during a retry runs after it and keeps its retry list" {
  export TMPDIR_TEST
  # dark fails until dark-ok exists, then succeeds slowly; light fails.
  cat > "$THEME_HANDLERS_DIR/flaky" << 'STUB'
#!/usr/bin/env bash
if [ "$1" = dark ] && [ -e "$TMPDIR_TEST/dark-ok" ]; then
  sleep 2
  echo dark >> "$TMPDIR_TEST/order"
  exit 0
fi
echo "$1" >> "$TMPDIR_TEST/order"
exit 1
STUB
  chmod +x "$THEME_HANDLERS_DIR/flaky"
  "$APPLY" dark
  touch "$TMPDIR_TEST/dark-ok"
  : > "$TMPDIR_TEST/order"
  age_retry_file
  "$APPLY" dark &
  sleep 0.5
  "$APPLY" light
  wait
  assert_equal "$(cat "$TMPDIR_TEST/order")" "$(printf 'dark\nlight')"
  assert_equal "$(cat "$TMPDIR_TEST/dotfiles-theme/mode")" "light"
  assert_equal "$(cat "$TMPDIR_TEST/dotfiles-theme/retry")" "flaky"
}

@test "apply: an unresolvable family is not re-applied by every shell" {
  counting_handler
  DOTFILES_THEME_FAMILY=../nope TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" dark
  DOTFILES_THEME_FAMILY=../nope TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" dark
  [ "$(wc -l < "$TMPDIR_TEST/handler-runs")" -eq 1 ]
  [ "$(grep -c 'family unresolvable' "$TMPDIR_TEST/dotfiles-theme/log")" -eq 1 ]
  # Fixing the family is a state change, so the handlers run again.
  TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" dark
  [ "$(wc -l < "$TMPDIR_TEST/handler-runs")" -eq 2 ]
}

@test "apply: a retry gives way to an apply holding the lock" {
  failing_handler
  TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" dark
  age_retry_file
  # Another process holds the lock. fd 3 closed and output on /dev/null:
  # bats waits for every holder of its descriptors.
  bash -c '. "$1"; _acquire_lock "$2" && : > "$3" && exec sleep 30' _ \
    "$DOTFILES/config/theme/_lib.sh" "$TMPDIR_TEST/dotfiles-theme/apply.lock" \
    "$TMPDIR_TEST/held" 3>&- > /dev/null 2>&1 &
  local holder=$! _
  for _ in $(seq 1 50); do
    [[ -e "$TMPDIR_TEST/held" ]] && break
    sleep 0.1
  done
  TMPDIR_TEST="$TMPDIR_TEST" run "$APPLY" dark
  kill "$holder"
  assert_success
  [ "$(wc -l < "$TMPDIR_TEST/flaky-runs")" -eq 1 ]
}

@test "apply: a stale lock from a dead apply does not block a flip" {
  counting_handler
  mkdir -p "$TMPDIR_TEST/dotfiles-theme"
  bash -c 'exit 0' &
  dead=$!
  wait "$dead"
  echo "$dead" > "$TMPDIR_TEST/dotfiles-theme/apply.lock"
  TMPDIR_TEST="$TMPDIR_TEST" run "$APPLY" dark
  assert_success
  [ "$(wc -l < "$TMPDIR_TEST/handler-runs")" -eq 1 ]
  lock_is_free
}

@test "apply: kills handlers that exceed 5s timeout" {
  cat > "$THEME_HANDLERS_DIR/slow" << 'STUB'
#!/usr/bin/env bash
sleep 30
STUB
  chmod +x "$THEME_HANDLERS_DIR/slow"
  start=$SECONDS
  run "$APPLY" dark
  elapsed=$((SECONDS - start))
  assert_success
  [ "$elapsed" -lt 10 ]
  grep -q "WARN handler 'slow' exit=124" "$TMPDIR_TEST/dotfiles-theme/log"
}

@test "apply: a saved choice switches the family" {
  unset DOTFILES_THEME_FAMILY
  mkdir -p "$TMPDIR_TEST/dotfiles-theme"
  echo kanagawa > "$TMPDIR_TEST/dotfiles-theme/choice"
  run "$APPLY" dark
  assert_success
  assert_equal "$(cat "$TMPDIR_TEST/dotfiles-theme/applied-family")" "kanagawa"
  assert_equal "$(cat "$TMPDIR_TEST/dotfiles-theme/choice")" "kanagawa"
}

# Records the generation a handler sees while it runs, or "none".
generation_handler()
{
  cat > "$THEME_HANDLERS_DIR/gen" << 'STUB'
#!/usr/bin/env bash
gen="$XDG_STATE_HOME/dotfiles-theme/generation"
if [[ -r "$gen" ]]; then cat "$gen" > "$TMPDIR_TEST/seen"; else echo none > "$TMPDIR_TEST/seen"; fi
STUB
  chmod +x "$THEME_HANDLERS_DIR/gen"
}

@test "apply: writes a new generation after the handlers finish" {
  generation_handler
  TMPDIR_TEST="$TMPDIR_TEST" run "$APPLY" dark
  assert_success
  first="$(cat "$TMPDIR_TEST/dotfiles-theme/generation")"
  [ -n "$first" ]
  assert_equal "$(cat "$TMPDIR_TEST/seen")" "none"
  TMPDIR_TEST="$TMPDIR_TEST" run "$APPLY" light
  assert_success
  # The handler still saw the first stamp: the new one lands after it.
  assert_equal "$(cat "$TMPDIR_TEST/seen")" "$first"
  assert_not_equal "$(cat "$TMPDIR_TEST/dotfiles-theme/generation")" "$first"
}

@test "apply: a skipped apply leaves the generation unchanged" {
  run "$APPLY" dark
  assert_success
  first="$(cat "$TMPDIR_TEST/dotfiles-theme/generation")"
  run "$APPLY" dark
  assert_success
  assert_equal "$(cat "$TMPDIR_TEST/dotfiles-theme/generation")" "$first"
}

# --force (dfm theme reapply) re-runs every handler at an unchanged mode and
# family, the case the plain apply skips.
@test "apply --force: re-runs every handler when nothing changed" {
  counting_handler
  TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" dark
  TMPDIR_TEST="$TMPDIR_TEST" "$APPLY" dark
  [ "$(wc -l < "$TMPDIR_TEST/handler-runs")" -eq 1 ]
  first="$(cat "$TMPDIR_TEST/dotfiles-theme/generation")"
  sleep 1
  TMPDIR_TEST="$TMPDIR_TEST" run "$APPLY" --force dark
  assert_success
  [ "$(wc -l < "$TMPDIR_TEST/handler-runs")" -eq 2 ]
  assert_not_equal "$(cat "$TMPDIR_TEST/dotfiles-theme/generation")" "$first"
}

@test "apply --force: exits 1 and names a failed handler" {
  printf '#!/usr/bin/env bash\necho broken >&2\nexit 3\n' > "$THEME_HANDLERS_DIR/broken"
  chmod +x "$THEME_HANDLERS_DIR/broken"
  run "$APPLY" --force dark
  assert_failure 1
  assert_output --partial "handlers failed: broken"
  # The plain apply keeps its contract: a handler failure is logged, exit 0.
  run "$APPLY" light
  assert_success
}

@test "apply --force: rejects a missing or unknown mode" {
  run "$APPLY" --force
  assert_failure 2
  run "$APPLY" --force dusk
  assert_failure 2
}
