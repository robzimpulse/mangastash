#!/usr/bin/env bash
# build_number.sh — print the build number for the version in a pubspec.yaml
#
# Purpose: the Android and macOS release pipelines pass this number to
# `flutter build --build-number`. It is major * 1000000 + minor * 1000 + patch
# (0.3.15 -> 3015), so the same tag always gives the same number and a higher
# version always gives a higher one. Android refuses an update with a lower
# number than the installed app.
#
# Usage: bash scripts/build_number.sh <pubspec_path>
# Exit code: 0 on success (build number on stdout), 1 on any invalid input
# (reason printed to stderr).

set -euo pipefail

die() {
  printf 'build_number: %s\n' "$1" >&2
  exit 1
}

[ "$#" -eq 1 ] || die "expected 1 argument: <pubspec_path>"
PUBSPEC="$1"
[ -f "$PUBSPEC" ] || die "pubspec not found: $PUBSPEC"

VERSION="$(grep -E '^version: ' "$PUBSPEC" | head -n 1 | sed 's/^version: //' || true)"
[ -n "$VERSION" ] || die "no 'version:' line found in $PUBSPEC"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
  die "unsupported version '$VERSION' (expected plain major.minor.patch, e.g. 0.2.1)"

IFS='.' read -r MAJOR MINOR PATCH <<<"$VERSION"
# 10# forces base 10: without it 08/09 components parse as (invalid) octal.
[ "$((10#$MINOR))" -lt 1000 ] && [ "$((10#$PATCH))" -lt 1000 ] ||
  die "unsupported version '$VERSION' (minor and patch must be below 1000)"

printf '%s\n' "$((10#$MAJOR * 1000000 + 10#$MINOR * 1000 + 10#$PATCH))"
