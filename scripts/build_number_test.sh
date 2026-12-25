# build_number_test.sh — regression tests for scripts/build_number.sh
#
# Purpose: verifies the build number that the Android and macOS release
# pipelines derive from the pubspec version, and the rejection of versions
# that would give a wrong or ambiguous number.
#
# Usage: bash scripts/build_number_test.sh
# Exit code 0 = all tests pass, 1 = at least one failure (details printed).

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUBJECT="$SCRIPT_DIR/build_number.sh"

PASS=0
FAIL=0

FIXTURE="$(mktemp -t pubspec.XXXXXX)"
trap 'rm -f "$FIXTURE"' EXIT

# assert_output <version> <expected_build_number>
assert_output() {
  local version="$1" expected="$2" actual rc
  printf 'name: mangastash\nversion: %s\n' "$version" >"$FIXTURE"
  actual="$(bash "$SUBJECT" "$FIXTURE" 2>/dev/null)"
  rc=$?
  if [ $rc -eq 0 ] && [ "$actual" = "$expected" ]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL build number of %s: expected %s, got %s (rc=%d)\n' "$version" "$expected" "$actual" "$rc"
  fi
}

# assert_rejected <pubspec_line> <expected_message> — bad input must exit
# non-zero, name the reason on stderr and print no number.
assert_rejected() {
  local line="$1" expected="$2" stdout stderr rc
  printf 'name: mangastash\n%s\n' "$line" >"$FIXTURE"
  stdout="$(bash "$SUBJECT" "$FIXTURE" 2>/dev/null)"
  stderr="$(bash "$SUBJECT" "$FIXTURE" 2>&1 >/dev/null)"
  rc=$?
  if [ $rc -ne 0 ] && [ -z "$stdout" ] && [[ "$stderr" == *"$expected"* ]]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL reject %q: rc=%d, stdout=%q, stderr=%q\n' "$line" "$rc" "$stdout" "$stderr"
  fi
}

assert_output 0.3.15 3015
assert_output 1.0.0 1000000
assert_output 2.13.4 2013004

# 08 and 09 must be read in base 10, not as (invalid) octal.
assert_output 0.08.09 8009
assert_output 0000001.0000008.0000009 1008009

# A component above 999 would run into the next one: 0.3.1000 = 0.4.0.
assert_rejected 'version: 0.1000.0' 'must be below 1000'
assert_rejected 'version: 0.3.1000' 'must be below 1000'

# Too long for the shell: these would wrap around to a small number.
assert_rejected 'version: 0.18446744073709551617.1' 'must be below 1000'
assert_rejected 'version: 0.1.18446744073709551617' 'must be below 1000'
assert_rejected 'version: 18446744073709551617.0.1' 'major must be below 2100'

# Android accepts build numbers up to 2100000000.
assert_output 2099.999.999 2099999999
assert_rejected 'version: 2100.0.0' 'major must be below 2100'

assert_rejected 'version: 0.3' "unsupported version '0.3'"
assert_rejected 'version: 0.3.15+2' "unsupported version '0.3.15+2'"
assert_rejected 'description: no version here' "no 'version:' line"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
