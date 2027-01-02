# bump_version_test.sh — regression tests for scripts/bump_version.sh
#
# Purpose: verifies the version-bump computation and pubspec rewriting used by
# the manual release pipeline (.github/workflows/release.yaml) before a tag is
# pushed. Covers semver arithmetic (major/minor/patch), in-place pubspec
# rewriting, and rejection of malformed inputs.
#
# Usage: bash scripts/bump_version_test.sh
# Exit code 0 = all tests pass, 1 = at least one failure (details printed).

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUBJECT="$SCRIPT_DIR/bump_version.sh"

PASS=0
FAIL=0

make_fixture() {
  FIXTURE="$(mktemp -t pubspec.XXXXXX)"
  printf 'name: mangastash\ndescription: Manga Reader Apps\nversion: %s\n\nenvironment:\n  sdk: ">=3.7.2 <4.0.0"\n' "$1" >"$FIXTURE"
}

# assert_output <level> <old_version> <expected_new_version>
assert_output() {
  local level="$1" old="$2" expected="$3" actual rc
  make_fixture "$old"
  actual="$(bash "$SUBJECT" "$FIXTURE" "$level" 2>/dev/null)"
  rc=$?
  if [ $rc -eq 0 ] && [ "$actual" = "$expected" ]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL bump %s of %s: expected %s, got %s (rc=%d)\n' "$level" "$old" "$expected" "$actual" "$rc"
  fi
  rm -f "$FIXTURE"
}

# assert_rewritten <level> <old_version> <expected_new_version> — pubspec must
# end up with exactly the new version on its version: line and nothing else lost.
assert_rewritten() {
  local level="$1" old="$2" expected="$3" new_version line_count
  make_fixture "$old"
  bash "$SUBJECT" "$FIXTURE" "$level" >/dev/null || true
  new_version="$(grep -E '^version: ' "$FIXTURE" | sed 's/^version: //')"
  line_count="$(wc -l <"$FIXTURE" | tr -d ' ')"
  if [ "$new_version" = "$expected" ] && grep -q '^name: mangastash$' "$FIXTURE" && [ "$line_count" -eq 6 ]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL rewrite %s: version line is %q (expected %s), file has %s lines\n' "$level" "$new_version" "$expected" "$line_count"
  fi
  rm -f "$FIXTURE"
}

# assert_rejected <level> <version> — bad input must exit non-zero with a message.
assert_rejected() {
  local level="$1" old="$2" stderr rc
  make_fixture "$old"
  stderr="$(bash "$SUBJECT" "$FIXTURE" "$level" 2>&1 >/dev/null)"
  rc=$?
  if [ $rc -ne 0 ] && [ -n "$stderr" ]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL reject %s with version %s: rc=%d, stderr=%q\n' "$level" "$old" "$rc" "$stderr"
  fi
  rm -f "$FIXTURE"
}

assert_output patch 0.2.1 0.2.2
assert_output minor 0.2.1 0.3.0
assert_output major 0.2.1 1.0.0
assert_output patch 1.0.0 1.0.1
assert_output major 9.9.9 10.0.0

# Leading-zero components must be added in base 10, not octal (08/09 would
# otherwise abort the arithmetic and silently print the unchanged version.
assert_output minor 0.08.1 0.9.0
assert_output patch 0.2.08 0.2.9
assert_output major 1.09.3 2.0.0

assert_rewritten patch 0.2.1 0.2.2
assert_rewritten major 0.2.9 1.0.0

assert_rejected pre 0.2.1
assert_rejected patch 0.2.1+5
assert_rejected patch 0.2
assert_rejected patch 0.2.x

# assert_out_of_range <level> <version> — a next version that build_number.sh
# refuses must stop the release before the tag (#381). The pubspec stays as it was.
assert_out_of_range() {
  local level="$1" old="$2" output rc
  make_fixture "$old"
  cp "$FIXTURE" "$FIXTURE.before"
  output="$(bash "$SUBJECT" "$FIXTURE" "$level" 2>&1)"
  rc=$?
  if [ $rc -ne 0 ] && printf '%s' "$output" | grep -q 'must be below' && cmp -s "$FIXTURE" "$FIXTURE.before"; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL out of range %s of %s: rc=%d, output=%q\n' "$level" "$old" "$rc" "$output"
  fi
  rm -f "$FIXTURE" "$FIXTURE.before"
}

assert_out_of_range patch 0.3.999
assert_out_of_range minor 0.999.4
assert_out_of_range major 2099.1.1
assert_output patch 0.3.998 0.3.999

# The pubspec keeps its file mode (mktemp makes files that only the owner reads).
make_fixture 0.2.1
chmod 644 "$FIXTURE"
bash "$SUBJECT" "$FIXTURE" patch >/dev/null
MODE="$(ls -l "$FIXTURE" | cut -c1-10)"
if [ "$MODE" = '-rw-r--r--' ]; then
  PASS=$((PASS + 1))
else
  FAIL=$((FAIL + 1))
  printf 'FAIL file mode after a bump: %s (expected -rw-r--r--)\n' "$MODE"
fi
rm -f "$FIXTURE"

# No temporary file stays, neither after a bump nor after a failed awk. The fake
# mktemp puts the file in a known folder: on macOS, mktemp ignores TMPDIR.
assert_no_leftover() {
  local name="$1" awk_line="$2" box left
  box="$(mktemp -d)"
  mkdir "$box/bin" "$box/tmp"
  printf '#!/bin/sh\nexec %s "%s/tmp/t.XXXXXX"\n' "$(command -v mktemp)" "$box" >"$box/bin/mktemp"
  printf '#!/bin/sh\n%s\n' "$awk_line" >"$box/bin/awk"
  chmod +x "$box/bin/mktemp" "$box/bin/awk"
  make_fixture 0.2.1
  PATH="$box/bin:$PATH" bash "$SUBJECT" "$FIXTURE" patch >/dev/null 2>&1
  left="$(ls "$box/tmp" | wc -l | tr -d ' ')"
  if [ "$left" -eq 0 ]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL leftover %s: %s temporary file(s)\n' "$name" "$left"
  fi
  rm -rf "$box" "$FIXTURE"
}

assert_no_leftover 'after a bump' "exec $(command -v awk) \"\$@\""
assert_no_leftover 'after a failed awk' 'exit 1'

# A pubspec without a version: line must fail with the friendly die() message
# (set -e must not abort on the empty grep pipeline before die runs).
NO_VERSION_FIXTURE="$(mktemp -t pubspec.noversion.XXXXXX)"
printf 'name: mangastash\ndescription: no version here\n' >"$NO_VERSION_FIXTURE"
STDERR_NOV="$(bash "$SUBJECT" "$NO_VERSION_FIXTURE" patch 2>&1 >/dev/null)"
RC_NOV=$?
if [ "$RC_NOV" -ne 0 ] && printf '%s' "$STDERR_NOV" | grep -q "no 'version:' line"; then
  PASS=$((PASS + 1))
else
  FAIL=$((FAIL + 1))
  printf 'FAIL missing version line: rc=%d, stderr=%q (expected friendly message)\n' "$RC_NOV" "$STDERR_NOV"
fi
rm -f "$NO_VERSION_FIXTURE"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
