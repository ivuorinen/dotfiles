#!/usr/bin/env bats

# bats file_tags=bin

bats_require_minimum_version 1.5.0

# ae encrypts to the SSH public keys published on a GitHub profile; ad
# decrypts with the matching private key. age and curl are stubbed: nothing is
# fetched from github.com and no real key is ever used. The round-trip tests
# at the end run the real age against a throwaway key pair.

setup()
{
  load 'test_helper/common'
  common_setup
  A="$BATS_TEST_DIRNAME/../local/bin/a"
  AE="$BATS_TEST_DIRNAME/../local/bin/ae"
  AD="$BATS_TEST_DIRNAME/../local/bin/ad"
  TMP="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMP/bin" "$TMP/work"
  # ae and ad run a, which logs every run; keep that out of the real ~/.cache.
  export AGE_LOGFILE="$TMP/a.log"
  KEYS="$TMP/keys.txt"
  IDENTITY="$TMP/id"
  printf 'PRIVATE KEY\n' > "$IDENTITY"
  CALLS="$TMP/calls"
  : > "$CALLS"
  for tool in bash env mktemp dirname mkdir chmod rm mv cat stat grep date touch find; do
    ln -sf "$(command -v "$tool")" "$TMP/bin/$tool"
  done

  # Rejects a recipients file holding a malformed key (a line ending in
  # " invalid"), as real age 1.3.2+ does when it parses -R.
  cat > "$TMP/bin/age" << STUB
#!/usr/bin/env bash
printf 'age %s\n' "\$*" >> "$CALLS"
[ -n "\$AGE_FAIL" ] && exit 1
prev=""
for arg in "\$@"; do
  [ "\$prev" = "-R" ] && grep -q ' invalid\$' "\$arg" 2> /dev/null && exit 1
  prev="\$arg"
done
printf 'CIPHERTEXT\n'
STUB

  # Writes to whatever -o names, so the script's fetch path can be exercised.
  cat > "$TMP/bin/curl" << STUB
#!/usr/bin/env bash
printf 'curl %s\n' "\$*" >> "$CALLS"
out=""
while [ \$# -gt 0 ]; do
  [ "\$1" = "-o" ] && out="\$2"
  shift
done
[ -n "\$CURL_FAIL" ] && exit 22
# Simulates Ctrl-C mid-download: a partial file, then TERM to the script.
[ -n "\$CURL_KILL" ] && { printf 'ssh-ed' > "\$out"; kill -TERM "\$PPID"; exit 1; }
[ -n "\$CURL_EMPTY" ] && { : > "\$out"; exit 0; }
[ -n "\$CURL_BODY" ] && { printf '%s\n' "\$CURL_BODY" > "\$out"; exit 0; }
[ -n "\$out" ] && printf 'ssh-ed25519 AAAA fake\n' > "\$out"
STUB
  chmod +x "$TMP/bin/age" "$TMP/bin/curl"

  # secret.txt and secret.txt.age are each the other's output name, so
  # tests that expect a write remove the one they would produce.
  printf 'plaintext\n' > "$TMP/work/secret.txt"
  printf 'ENCRYPTED\n' > "$TMP/work/secret.txt.age"
}

# ae's output, for the tests that expect the encrypt to go through.
no_age_output()
{
  rm -f "$TMP/work/secret.txt.age"
}

# ad's output, for the tests that expect the decrypt to go through.
no_plain_output()
{
  rm -f "$TMP/work/secret.txt"
}

# A cached keys file older than the default 7-day bound.
stale_keys()
{
  printf 'ssh-ed25519 AAAA cached\n' > "$KEYS"
  chmod 0400 "$KEYS"
  touch -t 202001010000 "$KEYS"
}

teardown()
{
  # u+rwx, not u+w: a test that locks a directory (chmod 000) must leave it
  # listable again, or bats' rm -rf of its temp dir cannot descend into it.
  chmod -R u+rwx "$TMP" 2> /dev/null || true
}

age_run()
{
  script="$1"
  shift
  run env PATH="$TMP/bin" AGE_KEYSFILE="$KEYS" AGE_IDENTITY="$IDENTITY" \
    AGE_KEYSSOURCE="https://example.invalid/keys" "$script" "$@"
}

@test "ae: refuses to run without age installed" {
  rm "$TMP/bin/age"
  age_run "$AE" "$TMP/work/secret.txt"
  assert_failure 1
  assert_output --partial "age is not installed"
}

@test "ad: refuses to run without age installed" {
  rm "$TMP/bin/age"
  age_run "$AD" "$TMP/work/secret.txt.age"
  assert_failure 1
  assert_output --partial "age is not installed"
}

@test "ae: refuses to run without curl installed" {
  rm "$TMP/bin/curl"
  age_run "$AE" "$TMP/work/secret.txt"
  assert_failure 1
  assert_output --partial "curl is not installed"
}

@test "ae: no argument prints usage" {
  age_run "$AE"
  assert_failure 1
  assert_output --partial "Usage:"
}

@test "ad: no argument prints usage" {
  age_run "$AD"
  assert_failure 1
  assert_output --partial "Usage:"
}

@test "ae: rejects a file that does not exist" {
  age_run "$AE" "$TMP/work/missing.txt"
  assert_failure 1
  assert_output --partial "does not exist"
}

@test "ad: rejects a file that does not exist" {
  age_run "$AD" "$TMP/work/missing.age"
  assert_failure 1
  assert_output --partial "does not exist"
}

@test "ae: fetches the keys file when it is missing" {
  no_age_output
  age_run "$AE" "$TMP/work/secret.txt"
  assert_success
  grep -q 'https://example.invalid/keys' "$CALLS"
  assert_file_exists "$KEYS"
}

@test "ae: the fetched keys file is read-only" {
  no_age_output
  age_run "$AE" "$TMP/work/secret.txt"
  assert_equal "$(stat -c '%a' "$KEYS" 2> /dev/null || stat -f '%Lp' "$KEYS")" "400"
}

@test "ae: does not refetch keys that are already on disk" {
  no_age_output
  printf 'ssh-ed25519 AAAA existing\n' > "$KEYS"
  age_run "$AE" "$TMP/work/secret.txt"
  assert_success
  run ! grep -q '^curl ' "$CALLS"
}

@test "ae: refetches keys older than AGE_KEYS_MAX_AGE_DAYS" {
  # A key revoked on GitHub must stop receiving new files.
  no_age_output
  stale_keys
  age_run "$AE" "$TMP/work/secret.txt"
  assert_success
  grep -q '^curl ' "$CALLS"
  assert_equal "$(cat "$KEYS")" "ssh-ed25519 AAAA fake"
}

@test "ae: a failed refresh warns and keeps using the cached keys" {
  no_age_output
  stale_keys
  run --separate-stderr env PATH="$TMP/bin" CURL_FAIL=1 AGE_KEYSFILE="$KEYS" \
    AGE_KEYSSOURCE="https://example.invalid/keys" "$AE" "$TMP/work/secret.txt"
  assert_success
  assert_stderr --partial "using cached"
  assert_equal "$(cat "$KEYS")" "ssh-ed25519 AAAA cached"
  grep -q -- "-R $KEYS" "$CALLS"
  [ "$(find "$TMP" -maxdepth 1 -name 'keys.txt.*' | wc -l)" -eq 0 ]
}

@test "ae: a non-numeric AGE_KEYS_MAX_AGE_DAYS is an error" {
  no_age_output
  run env PATH="$TMP/bin" AGE_KEYS_MAX_AGE_DAYS=week AGE_KEYSFILE="$KEYS" \
    "$AE" "$TMP/work/secret.txt"
  assert_failure 1
  assert_output --partial "AGE_KEYS_MAX_AGE_DAYS"
}

@test "ae: an interrupted keys download leaves no temp file" {
  no_age_output
  run env PATH="$TMP/bin" CURL_KILL=1 AGE_KEYSFILE="$KEYS" \
    AGE_KEYSSOURCE="https://example.invalid/keys" "$AE" "$TMP/work/secret.txt"
  assert_failure
  assert_file_not_exists "$KEYS"
  [ "$(find "$TMP" -maxdepth 1 -name 'keys.txt.*' | wc -l)" -eq 0 ]
}

@test "ae: an empty fetch is an error" {
  no_age_output
  run env PATH="$TMP/bin" CURL_EMPTY=1 AGE_KEYSFILE="$KEYS" \
    AGE_KEYSSOURCE="https://example.invalid/keys" "$AE" "$TMP/work/secret.txt"
  assert_failure 1
  assert_output --partial "Failed to fetch keys"
}

@test "ae: an empty fetch leaves no keys file behind" {
  # Without the cleanup the next run finds a zero-byte keys file, decides it
  # does not need to fetch, and hands age an empty recipients list — a much
  # more confusing failure than the one above. ad already cleaned up here.
  no_age_output
  run env PATH="$TMP/bin" CURL_EMPTY=1 AGE_KEYSFILE="$KEYS" \
    AGE_KEYSSOURCE="https://example.invalid/keys" "$AE" "$TMP/work/secret.txt"
  assert_file_not_exists "$KEYS"
}

@test "ae: an HTTP error body is not cached as the keys file" {
  # curl -f fails on a 404, but a 200 page that holds no SSH keys must be
  # rejected too: a cached bad file is never refetched.
  no_age_output
  run env PATH="$TMP/bin" CURL_BODY="Not Found" AGE_KEYSFILE="$KEYS" \
    AGE_KEYSSOURCE="https://example.invalid/keys" "$AE" "$TMP/work/secret.txt"
  assert_failure 1
  assert_output --partial "Failed to fetch keys"
  assert_file_not_exists "$KEYS"
  [ "$(find "$TMP" -maxdepth 1 -name 'keys.txt.*' | wc -l)" -eq 0 ]
}

@test "ae: fetches with curl --fail" {
  no_age_output
  age_run "$AE" "$TMP/work/secret.txt"
  grep -q '^curl -fsSL' "$CALLS"
}

@test "ae: refuses to overwrite an existing .age file" {
  printf 'ssh-ed25519 AAAA existing\n' > "$KEYS"
  age_run "$AE" "$TMP/work/secret.txt"
  assert_failure 1
  assert_output --partial "already exists"
  assert_equal "$(cat "$TMP/work/secret.txt.age")" "ENCRYPTED"
  run ! grep -q '^age ' "$CALLS"
}

@test "ae: --force overwrites an existing .age file" {
  printf 'ssh-ed25519 AAAA existing\n' > "$KEYS"
  age_run "$AE" --force "$TMP/work/secret.txt"
  assert_success
  assert_equal "$(cat "$TMP/work/secret.txt.age")" "CIPHERTEXT"
}

@test "ad: never fetches keys" {
  no_plain_output
  age_run "$AD" "$TMP/work/secret.txt.age"
  assert_success
  run ! grep -q '^curl ' "$CALLS"
  assert_file_not_exists "$KEYS"
}

@test "ad: a missing identity is an error" {
  no_plain_output
  run env PATH="$TMP/bin" AGE_IDENTITY="$TMP/no-such-key" \
    "$AD" "$TMP/work/secret.txt.age"
  assert_failure 1
  assert_output --partial "AGE_IDENTITY"
}

@test "ae: errors go to stderr, not stdout" {
  run --separate-stderr env PATH="$TMP/bin" "$AE" "$TMP/work/missing.txt"
  assert_failure 1
  refute_output
  assert_stderr --partial "does not exist"
}

@test "ad: errors go to stderr, not stdout" {
  run --separate-stderr env PATH="$TMP/bin" "$AD" "$TMP/work/missing.age"
  assert_failure 1
  refute_output
  assert_stderr --partial "does not exist"
}

@test "ae: a failed encrypt keeps the existing .age file and leaves no temp" {
  printf 'ssh-ed25519 AAAA existing\n' > "$KEYS"
  run env PATH="$TMP/bin" AGE_FAIL=1 AGE_KEYSFILE="$KEYS" "$AE" -f "$TMP/work/secret.txt"
  assert_failure 1
  grep -q '^age ' "$CALLS"
  assert_equal "$(cat "$TMP/work/secret.txt.age")" "ENCRYPTED"
  [ "$(find "$TMP/work" -name 'tmp.*' | wc -l)" -eq 0 ]
}

@test "ae: encrypts to <file>.age" {
  no_age_output
  printf 'ssh-ed25519 AAAA existing\n' > "$KEYS"
  age_run "$AE" "$TMP/work/secret.txt"
  assert_success
  assert_file_exists "$TMP/work/secret.txt.age"
  assert_output --partial "encrypted successfully"
}

@test "ae: passes the keys file to age as the recipients list" {
  no_age_output
  printf 'ssh-ed25519 AAAA existing\n' > "$KEYS"
  age_run "$AE" "$TMP/work/secret.txt"
  grep -q -- "-R $KEYS" "$CALLS"
}

@test "ad: decrypts by stripping the .age suffix" {
  printf 'ssh-ed25519 AAAA existing\n' > "$KEYS"
  no_plain_output
  age_run "$AD" "$TMP/work/secret.txt.age"
  assert_success
  assert_file_exists "$TMP/work/secret.txt"
  assert_output --partial "decrypted successfully"
}

@test "ad: passes the private key, not the keys file, to age as the identity" {
  no_plain_output
  age_run "$AD" "$TMP/work/secret.txt.age"
  grep -q -- "-d -i $IDENTITY" "$CALLS"
}

@test "ad: refuses to overwrite an existing plaintext" {
  # The plaintext may hold edits newer than the ciphertext.
  printf 'NEWER EDITS\n' > "$TMP/work/secret.txt"
  age_run "$AD" "$TMP/work/secret.txt.age"
  assert_failure 1
  assert_output --partial "already exists"
  assert_equal "$(cat "$TMP/work/secret.txt")" "NEWER EDITS"
  run ! grep -q '^age ' "$CALLS"
}

@test "ad: --force overwrites an existing plaintext" {
  age_run "$AD" "$TMP/work/secret.txt.age" --force
  assert_success
  assert_equal "$(cat "$TMP/work/secret.txt")" "CIPHERTEXT"
}

@test "ad: refuses a file without the .age suffix, even with --force" {
  # The output name would equal the input: the ciphertext would be replaced
  # by its own plaintext.
  printf 'ENCRYPTED\n' > "$TMP/work/sealed"
  age_run "$AD" -f "$TMP/work/sealed"
  assert_failure 1
  assert_output --partial "no .age suffix"
  assert_equal "$(cat "$TMP/work/sealed")" "ENCRYPTED"
}

@test "ad: a failed decrypt does not overwrite the target" {
  # The plaintext is written to a temp file and only moved into place once age
  # succeeds, so a bad key must leave any existing file untouched.
  printf 'ssh-ed25519 AAAA existing\n' > "$KEYS"
  printf 'ORIGINAL\n' > "$TMP/work/secret.txt"
  run env PATH="$TMP/bin" AGE_FAIL=1 AGE_IDENTITY="$IDENTITY" \
    "$AD" --force "$TMP/work/secret.txt.age"
  assert_failure 1
  assert_output --partial "Failed to decrypt"
  assert_equal "$(cat "$TMP/work/secret.txt")" "ORIGINAL"
}

@test "ad: a failed decrypt leaves no temp file behind" {
  no_plain_output
  run env PATH="$TMP/bin" AGE_FAIL=1 AGE_IDENTITY="$IDENTITY" \
    "$AD" "$TMP/work/secret.txt.age"
  assert_failure 1
  grep -q '^age ' "$CALLS"
  [ "$(find "$TMP/work" -name 'tmp.*' | wc -l)" -eq 0 ]
}

# Real age, throwaway ed25519 key pair: encrypt to the public key (what the
# GitHub keys file holds), decrypt with the private key.
real_keypair()
{
  command -v age > /dev/null || skip "age is not installed"
  command -v ssh-keygen > /dev/null || skip "ssh-keygen is not installed"
  ssh-keygen -q -t ed25519 -N '' -f "$TMP/rt_key"
  cp "$TMP/rt_key.pub" "$KEYS"
  rm -f "$TMP/work/secret.txt.age"
}

@test "ae + ad: round trip with real age and an SSH key pair" {
  real_keypair
  run env AGE_KEYSFILE="$KEYS" "$AE" "$TMP/work/secret.txt"
  assert_success
  rm "$TMP/work/secret.txt"
  run env AGE_IDENTITY="$TMP/rt_key" "$AD" "$TMP/work/secret.txt.age"
  assert_success
  assert_equal "$(cat "$TMP/work/secret.txt")" "plaintext"
}

@test "a e + a d: round trip with real age exits 0 both ways" {
  real_keypair
  run env AGE_KEYSFILE="$KEYS" AGE_LOGFILE="$TMP/a.log" "$A" e "$TMP/work/secret.txt"
  assert_success
  rm "$TMP/work/secret.txt"
  run env AGE_IDENTITY="$TMP/rt_key" AGE_LOGFILE="$TMP/a.log" "$A" d "$TMP/work/secret.txt.age"
  assert_success
  assert_equal "$(cat "$TMP/work/secret.txt")" "plaintext"
  [ "$(find "$TMP/work" -name 'tmp.*' | wc -l)" -eq 0 ]
}

@test "a: rejects an HTTP error body as the keys file" {
  rm -f "$TMP/work/secret.txt.age"
  run env PATH="$TMP/bin" CURL_BODY="Not Found" AGE_KEYSFILE="$KEYS" \
    AGE_LOGFILE="$TMP/a.log" AGE_KEYSSOURCE="https://example.invalid/keys" \
    "$A" e "$TMP/work/secret.txt"
  assert_failure 1
  assert_file_not_exists "$KEYS"
}

a_run()
{
  run --separate-stderr env PATH="$TMP/bin" AGE_KEYSFILE="$KEYS" \
    AGE_LOGFILE="$TMP/a.log" AGE_KEYSSOURCE="https://example.invalid/keys" \
    "$@" "$A" e "$TMP/work/secret.txt"
}

@test "a: refetches keys older than AGE_KEYS_MAX_AGE_DAYS" {
  no_age_output
  stale_keys
  a_run
  assert_success
  assert_equal "$(cat "$KEYS")" "ssh-ed25519 AAAA fake"
}

@test "a: keeps fresh keys without fetching" {
  no_age_output
  printf 'ssh-ed25519 AAAA existing\n' > "$KEYS"
  a_run
  assert_success
  run ! grep -q '^curl ' "$CALLS"
}

@test "a: a failed refresh warns and keeps using the cached keys" {
  no_age_output
  stale_keys
  a_run CURL_FAIL=1
  assert_success
  assert_stderr --partial "using cached"
  assert_equal "$(cat "$KEYS")" "ssh-ed25519 AAAA cached"
  [ "$(find "$TMP" -maxdepth 1 -name 'keys.txt.*' | wc -l)" -eq 0 ]
}

@test "a: a directory refreshes the keys at most once" {
  # A failing refresh must not be retried (and time out) once per file.
  mkdir "$TMP/work/dir"
  printf 'one\n' > "$TMP/work/dir/one.txt"
  printf 'two\n' > "$TMP/work/dir/two.txt"
  stale_keys
  run env PATH="$TMP/bin" CURL_FAIL=1 AGE_KEYSFILE="$KEYS" AGE_LOGFILE="$TMP/a.log" \
    AGE_KEYSSOURCE="https://example.invalid/keys" "$A" e "$TMP/work/dir"
  assert_success
  [ "$(grep -c '^curl ' "$CALLS")" -eq 1 ]
  assert_file_exists "$TMP/work/dir/two.txt.age"
}

@test "a: an interrupted keys download leaves no temp file" {
  no_age_output
  a_run CURL_KILL=1
  assert_failure
  assert_file_not_exists "$KEYS"
  [ "$(find "$TMP" -maxdepth 1 -name 'keys.txt.*' | wc -l)" -eq 0 ]
}

# Runs a with fresh cached keys, so nothing is fetched.
a_args()
{
  printf 'ssh-ed25519 AAAA existing\n' > "$KEYS"
  run --separate-stderr env PATH="$TMP/bin" AGE_KEYSFILE="$KEYS" \
    AGE_IDENTITY="$IDENTITY" AGE_KEYSSOURCE="https://example.invalid/keys" \
    "$A" "$@"
}

@test "a: --delete removes the original after encrypting" {
  no_age_output
  a_args --delete e "$TMP/work/secret.txt"
  assert_success
  assert_not_exists "$TMP/work/secret.txt"
  assert_equal "$(cat "$TMP/work/secret.txt.age")" "CIPHERTEXT"
}

@test "a: --delete removes the .age file after decrypting" {
  no_plain_output
  a_args --delete d "$TMP/work/secret.txt.age"
  assert_success
  assert_not_exists "$TMP/work/secret.txt.age"
  assert_file_exists "$TMP/work/secret.txt"
}

@test "a: refuses to overwrite an existing .age file, on stderr" {
  a_args e "$TMP/work/secret.txt"
  assert_failure 1
  refute_output
  assert_stderr --partial "already exists"
  assert_equal "$(cat "$TMP/work/secret.txt.age")" "ENCRYPTED"
  run ! grep -q '^age ' "$CALLS"
}

@test "a: -f overwrites an existing .age file" {
  a_args -f e "$TMP/work/secret.txt"
  assert_success
  assert_equal "$(cat "$TMP/work/secret.txt.age")" "CIPHERTEXT"
}

@test "a: --force after the target overwrites too" {
  a_args e "$TMP/work/secret.txt" --force
  assert_success
  assert_equal "$(cat "$TMP/work/secret.txt.age")" "CIPHERTEXT"
}

@test "a: -v prints progress on stdout" {
  no_age_output
  a_args -v e "$TMP/work/secret.txt"
  assert_success
  assert_output --partial "File encrypted successfully"
}

@test "a: without -v a success prints nothing" {
  no_age_output
  a_args e "$TMP/work/secret.txt"
  assert_success
  refute_output
  refute_stderr
}

@test "a: a directory encrypt continues past a failed file" {
  mkdir "$TMP/work/dir"
  printf 'one\n' > "$TMP/work/dir/a1"
  printf 'OLD\n' > "$TMP/work/dir/a1.age"
  printf 'two\n' > "$TMP/work/dir/b2"
  printf 'three\n' > "$TMP/work/dir/c3"
  a_args e "$TMP/work/dir"
  assert_failure 1
  assert_file_exists "$TMP/work/dir/b2.age"
  assert_file_exists "$TMP/work/dir/c3.age"
  assert_equal "$(cat "$TMP/work/dir/a1.age")" "OLD"
  assert_stderr --partial "1 file(s) failed"
}

# Only the first target was read, so a glob such as `ae *.txt` encrypted one
# file, exited 0 and left the others in plaintext.
@test "a: every target given is processed" {
  printf 'one\n' > "$TMP/work/m1.txt"
  printf 'two\n' > "$TMP/work/m2.txt"
  a_args e "$TMP/work/m1.txt" "$TMP/work/m2.txt"
  assert_success
  assert_file_exists "$TMP/work/m1.txt.age"
  assert_file_exists "$TMP/work/m2.txt.age"
}

@test "a: a bad target among several fails the run but the rest still run" {
  printf 'one\n' > "$TMP/work/m1.txt"
  a_args e "$TMP/work/no-such-file" "$TMP/work/m1.txt"
  assert_failure 1
  assert_file_exists "$TMP/work/m1.txt.age"
  assert_stderr --partial "does not exist"
  assert_stderr --partial "1 of the given targets failed"
}

@test "ae: a glob of several files encrypts each one" {
  printf 'ssh-ed25519 AAAA existing\n' > "$KEYS"
  printf 'one\n' > "$TMP/work/g1.txt"
  printf 'two\n' > "$TMP/work/g2.txt"
  age_run "$AE" "$TMP/work/g1.txt" "$TMP/work/g2.txt"
  assert_success
  assert_file_exists "$TMP/work/g1.txt.age"
  assert_file_exists "$TMP/work/g2.txt.age"
}

# The actions run under `action || FAILED=…`, where errexit is off: a failed
# rm logged "deleted" and exited 0 with the plaintext still on disk. The rm
# stub fails only for the source, so the encrypt itself succeeds. It hands the
# real rm this test's PATH: an rm that is itself a wrapper (an agent's shell has
# one) looks rm up again, and would find the stub on the PATH a_args sets.
@test "a: a --delete that cannot remove the source fails the file" {
  local real_rm
  real_rm="$(command -v rm)"
  "$real_rm" -f "$TMP/bin/rm" "$TMP/work/secret.txt.age"
  printf '#!/usr/bin/env bash\nfor a in "$@"; do [ "$a" = "%s" ] && exit 1; done\nPATH=%q exec "%s" "$@"\n' \
    "$TMP/work/secret.txt" "$PATH" "$real_rm" > "$TMP/bin/rm"
  chmod +x "$TMP/bin/rm"
  a_args --delete e "$TMP/work/secret.txt"
  assert_failure 1
  assert_file_exists "$TMP/work/secret.txt.age"
  assert_file_exists "$TMP/work/secret.txt"
  assert_stderr --partial "could not delete"
}

# A failed install of refreshed keys logged "Keys file fetched" and went on;
# it is now a failed refresh: warn, keep the cached copy, leave no temp file.
@test "a: a refreshed keys file that cannot be installed falls back to the cache" {
  local real_mv
  real_mv="$(command -v mv)"
  stale_keys
  rm -f "$TMP/bin/mv"
  printf '#!/usr/bin/env bash\nfor last; do :; done\n[ "$last" = "%s" ] && exit 1\nexec "%s" "$@"\n' \
    "$KEYS" "$real_mv" > "$TMP/bin/mv"
  chmod +x "$TMP/bin/mv"
  rm -f "$TMP/work/secret.txt.age"
  age_run "$AE" "$TMP/work/secret.txt"
  assert_success
  assert_output --partial "Could not install refreshed keys"
  refute_output --partial "Keys file fetched"
  assert_equal "$(cat "$KEYS")" "ssh-ed25519 AAAA cached"
  run ls "$TMP"
  refute_output --partial "keys.txt."
}

# The prefix check let `ssh-ed25519 invalid` replace a good cache; age 1.3.2+
# then rejected that malformed key on every encrypt while the cache was fresh.
@test "a: a refreshed keys file age cannot parse is not installed" {
  stale_keys
  rm -f "$TMP/work/secret.txt.age"
  CURL_BODY='ssh-ed25519 invalid' age_run "$AE" "$TMP/work/secret.txt"
  assert_success
  assert_output --partial "Failed to refresh keys"
  assert_equal "$(cat "$KEYS")" "ssh-ed25519 AAAA cached"
  assert_file_exists "$TMP/work/secret.txt.age"
}

# nullglob turned an unreadable directory into an empty one, so a recursive
# run skipped it with a warning and could exit 0 with files left unprocessed.
@test "a: an unreadable nested directory counts as a failure" {
  [ "$(id -u)" -ne 0 ] || skip "root reads any directory"
  mkdir -p "$TMP/work/tree/locked"
  printf 'one\n' > "$TMP/work/tree/a1"
  printf 'two\n' > "$TMP/work/tree/locked/b2"
  chmod 000 "$TMP/work/tree/locked"
  a_args e "$TMP/work/tree"
  chmod 700 "$TMP/work/tree/locked"
  assert_failure 1
  assert_file_exists "$TMP/work/tree/a1.age"
  assert_stderr --partial "Cannot read directory"
}

# [[ -d ]] follows symlinks, so recursion left the tree: --delete removed
# files elsewhere, and a link to an ancestor recursed until it failed.
@test "a: a symlinked directory inside a tree is not followed" {
  mkdir -p "$TMP/work/tree" "$TMP/outside"
  printf 'in\n' > "$TMP/work/tree/a1"
  printf 'out\n' > "$TMP/outside/o1"
  ln -s "$TMP/outside" "$TMP/work/tree/link"
  ln -s "$TMP/work/tree" "$TMP/work/tree/loop"
  a_args --delete e "$TMP/work/tree"
  assert_success
  assert_file_exists "$TMP/work/tree/a1.age"
  assert_file_exists "$TMP/outside/o1"
  assert_not_exists "$TMP/outside/o1.age"
  assert_stderr --partial "symlinked directory"
}

@test "a: a symlinked directory named as the target is still processed" {
  mkdir -p "$TMP/outside"
  printf 'out\n' > "$TMP/outside/o1"
  ln -s "$TMP/outside" "$TMP/work/link"
  a_args e "$TMP/work/link"
  assert_success
  assert_file_exists "$TMP/outside/o1.age"
}

@test "a: -f never moves the output into a directory of that name" {
  rm "$TMP/work/secret.txt.age"
  mkdir "$TMP/work/secret.txt.age"
  a_args -f e "$TMP/work/secret.txt"
  assert_failure 1
  assert_stderr --partial "is a directory"
  [ "$(find "$TMP/work/secret.txt.age" -type f | wc -l)" -eq 0 ]
  assert_file_exists "$TMP/work/secret.txt"
}

@test "a: -f decrypt never moves the plaintext into a directory" {
  rm "$TMP/work/secret.txt"
  mkdir "$TMP/work/secret.txt"
  a_args -f --delete d "$TMP/work/secret.txt.age"
  assert_failure 1
  [ "$(find "$TMP/work/secret.txt" -type f | wc -l)" -eq 0 ]
  assert_file_exists "$TMP/work/secret.txt.age"
}

@test "a: a directory decrypt recurses like the encrypt" {
  rm "$TMP/work/secret.txt"
  mkdir -p "$TMP/work/sub/deeper"
  printf 'ENCRYPTED\n' > "$TMP/work/sub/deeper/n.txt.age"
  printf 'plain\n' > "$TMP/work/sub/notes.txt"
  a_args d "$TMP/work"
  assert_success
  assert_file_exists "$TMP/work/secret.txt"
  assert_file_exists "$TMP/work/sub/deeper/n.txt"
  assert_equal "$(cat "$TMP/work/sub/notes.txt")" "plain"
}

@test "a: a target that does not exist is an error" {
  a_args e "$TMP/work/missing.txt"
  assert_failure 1
  assert_stderr --partial "does not exist"
}
