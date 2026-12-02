#!/usr/bin/env bats

# x-sha256sum-matcher answers match/no-match through its exit code, and takes
# two different routes to that answer: a byte compare when quiet, real hashing
# when verbose. Both routes are asserted, because a divergence between them
# would be invisible from either alone.

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  MATCHER="$BATS_TEST_DIRNAME/../local/bin/x-sha256sum-matcher"
  TMP="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMP"
  printf 'identical contents\n' > "$TMP/a"
  printf 'identical contents\n' > "$TMP/b"
  printf 'different contents\n' > "$TMP/c"
  # Same length as a/b so a length-only comparison would wrongly pass.
  printf 'identical contentX\n' > "$TMP/d"
}

@test "matcher: identical files exit 0" {
  run "$MATCHER" "$TMP/a" "$TMP/b"
  assert_success
}

@test "matcher: differing files exit 1" {
  run "$MATCHER" "$TMP/a" "$TMP/c"
  assert_failure 1
}

@test "matcher: same-length differing files exit 1" {
  run "$MATCHER" "$TMP/a" "$TMP/d"
  assert_failure 1
}

@test "matcher: the verbose hashing route agrees with the quiet route" {
  run "$MATCHER" -v "$TMP/a" "$TMP/b"
  assert_success
  run "$MATCHER" -v "$TMP/a" "$TMP/d"
  assert_failure 1
}

@test "matcher: verbose prints both digests and they are equal for a match" {
  run "$MATCHER" -v "$TMP/a" "$TMP/b"
  assert_success
  assert_output --partial "SHA256 for"
  # Two identical 64-hex digests must appear.
  digests=$(printf '%s\n' "$output" | grep -oE '[0-9a-f]{64}' | sort -u | wc -l)
  [ "$digests" -eq 1 ]
}

@test "matcher: verbose prints two distinct digests for a mismatch" {
  run "$MATCHER" -v "$TMP/a" "$TMP/d"
  assert_failure 1
  digests=$(printf '%s\n' "$output" | grep -oE '[0-9a-f]{64}' | sort -u | wc -l)
  [ "$digests" -eq 2 ]
}

@test "matcher: quiet mode says nothing on a match" {
  run "$MATCHER" "$TMP/a" "$TMP/b"
  refute_output
}

@test "matcher: the mismatch message goes to stderr" {
  run bash -c "'$MATCHER' '$TMP/a' '$TMP/c' 2>&1 >/dev/null"
  assert_output --partial "do not match"
}

@test "matcher: a missing file is reported and exits 1" {
  run "$MATCHER" "$TMP/a" "$TMP/no-such-file"
  assert_failure 1
  assert_output --partial "does not exist"
}

@test "matcher: --help exits 0 and prints usage" {
  run "$MATCHER" --help
  assert_success
  assert_output --partial "Usage:"
}

@test "matcher: an unknown option exits 1" {
  run "$MATCHER" --bogus "$TMP/a" "$TMP/b"
  assert_failure 1
}

@test "matcher: wrong argument count exits 1" {
  run "$MATCHER" "$TMP/a"
  assert_failure 1
  assert_output --partial "Two file arguments required"
}
