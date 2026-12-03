#!/usr/bin/env bats

# bats file_tags=bin

bats_require_minimum_version 1.5.0

# x-thumbgen walks a directory and shells out to ImageMagick for each image.
# magick and mimetype are stubbed: no image is decoded, and the MIME type is
# decided by file extension so the fixture needs no real image data. The stub
# still creates the output file, so the naming and directory-mirroring rules
# can be asserted from the filesystem.

setup()
{
  load 'test_helper/common'
  common_setup
  TG="$BATS_TEST_DIRNAME/../local/bin/x-thumbgen"
  TMP="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMP/bin" "$TMP/src/nested"
  CALLS="$TMP/calls"
  : > "$CALLS"
  for tool in bash env find mkdir rm cat; do
    ln -sf "$(command -v "$tool")" "$TMP/bin/$tool"
  done

  # Records the invocation and creates the output file, which is the last
  # argument. Nothing is decoded.
  cat > "$TMP/bin/magick" << STUB
#!/usr/bin/env bash
printf 'magick %s\n' "\$*" >> "$CALLS"
[ -n "\$MAGICK_FAIL" ] && exit 1
for last; do :; done
printf 'THUMB\n' > "\$last"
STUB

  cat > "$TMP/bin/mimetype" << 'STUB'
#!/usr/bin/env bash
f="${2:-$1}"
case "$f" in
  *.jpg | *.jpeg) printf 'image/jpeg\n' ;;
  *.png) printf 'image/png\n' ;;
  *.txt) printf 'text/plain\n' ;;
  *) printf 'application/octet-stream\n' ;;
esac
STUB
  chmod +x "$TMP/bin/magick" "$TMP/bin/mimetype"

  printf 'x\n' > "$TMP/src/photo.jpg"
  printf 'x\n' > "$TMP/src/notes.txt"
  printf 'x\n' > "$TMP/src/nested/deep.png"
}

tg()
{
  run env PATH="$TMP/bin" "$TG" "$@"
}

@test "thumbgen: -h prints usage and exits 0" {
  tg -h
  assert_success
  assert_output --partial "Usage:"
}

@test "thumbgen: --help prints usage and exits 0" {
  tg --help
  assert_success
  assert_output --partial "Usage:"
}

@test "thumbgen: an unknown long option is rejected" {
  tg --frobnicate "$TMP/src"
  assert_failure 1
  assert_output --partial "Unknown option --frobnicate"
}

@test "thumbgen: an invalid short option is rejected" {
  tg -z "$TMP/src"
  assert_failure 1
  assert_output --partial "Invalid option"
}

@test "thumbgen: -o without a value is rejected" {
  tg -o
  assert_failure 1
  assert_output --partial "requires an argument"
}

@test "thumbgen: no source directory is an error" {
  tg
  assert_failure 1
  assert_output --partial "Source directory not specified"
}

@test "thumbgen: a source directory that does not exist is an error" {
  tg "$TMP/nope"
  assert_failure 1
  assert_output --partial "does not exist"
}

@test "thumbgen: refuses to run without ImageMagick" {
  rm "$TMP/bin/magick"
  tg "$TMP/src"
  assert_failure 1
  assert_output --partial "'magick' command not found"
}

@test "thumbgen: refuses to run without mimetype" {
  rm "$TMP/bin/mimetype"
  tg "$TMP/src"
  assert_failure 1
  assert_output --partial "'mimetype' command not found"
}

@test "thumbgen: writes the thumbnail next to the source by default" {
  tg "$TMP/src"
  assert_success
  assert_file_exists "$TMP/src/photo_thumb.jpg"
}

@test "thumbgen: -o sends thumbnails to another directory" {
  tg -o "$TMP/out" "$TMP/src"
  assert_file_exists "$TMP/out/photo_thumb.jpg"
  assert_file_not_exists "$TMP/src/photo_thumb.jpg"
}

@test "thumbgen: mirrors the source subdirectories under the output" {
  tg -o "$TMP/out" "$TMP/src"
  assert_file_exists "$TMP/out/nested/deep_thumb.png"
}

@test "thumbgen: -s sets the suffix" {
  tg -s -small -o "$TMP/out" "$TMP/src"
  assert_file_exists "$TMP/out/photo-small.jpg"
}

@test "thumbgen: skips a file ImageMagick cannot read" {
  tg -o "$TMP/out" "$TMP/src"
  assert_output --partial "Skipping unsupported MIME type 'text/plain'"
  assert_file_not_exists "$TMP/out/notes_thumb.txt"
}

@test "thumbgen: does not make thumbnails of its own thumbnails" {
  # Running twice against the source directory is the normal case, since the
  # output defaults to the source.
  tg "$TMP/src"
  tg "$TMP/src"
  assert_file_not_exists "$TMP/src/photo_thumb_thumb.jpg"
}

@test "thumbgen: passes the resize, background and extent settings to magick" {
  run env PATH="$TMP/bin" THUMB_BACKGROUND=black THUMB_RESIZE=100x100 \
    THUMB_EXTENT=200x200 "$TG" -o "$TMP/out" "$TMP/src"
  grep -q -- '-resize 100x100' "$CALLS"
  grep -q -- '-background black' "$CALLS"
  grep -q -- '-extent 200x200' "$CALLS"
}

@test "thumbgen: THUMB_SOURCE is used when no directory is given" {
  run env PATH="$TMP/bin" THUMB_SOURCE="$TMP/src" THUMB_OUTPUT="$TMP/out" "$TG"
  assert_success
  assert_file_exists "$TMP/out/photo_thumb.jpg"
}

@test "thumbgen: a positional directory overrides THUMB_SOURCE" {
  mkdir -p "$TMP/other"
  printf 'x\n' > "$TMP/other/only.jpg"
  run env PATH="$TMP/bin" THUMB_SOURCE="$TMP/src" "$TG" -o "$TMP/out" "$TMP/other"
  assert_file_exists "$TMP/out/only_thumb.jpg"
  assert_file_not_exists "$TMP/out/photo_thumb.jpg"
}

@test "thumbgen: one failed conversion does not stop the run" {
  run env PATH="$TMP/bin" MAGICK_FAIL=1 "$TG" -o "$TMP/out" "$TMP/src"
  assert_success
  assert_output --partial "Failed to generate thumbnail"
  # Both images were still attempted.
  [ "$(grep -c '^magick ' "$CALLS")" -eq 2 ]
}
