#!/usr/bin/env bash
# check_apk_signer.sh — check that an APK is signed with the release key
#
# Purpose: the Android release pipeline (.github/workflows/android.yaml) runs
# this before any upload. Android installs an update only when it has the same
# certificate as the installed app, so an APK with the debug key or another
# key must not be published.
#
# Usage: bash scripts/check_apk_signer.sh <apk> <keystore>
# Environment:
#   ANDROID_KEYSTORE_PASSWORD  password of the keystore (required)
#   APKSIGNER                  apksigner to use; the default is the newest
#                              $ANDROID_HOME/build-tools/*/apksigner
# Exit code: 0 when every certificate in the APK is the one in the keystore,
# 1 otherwise (reason printed to stderr).

set -euo pipefail

die() {
  printf 'check_apk_signer: %s\n' "$1" >&2
  exit 1
}

[ "$#" -eq 2 ] || die "expected 2 arguments: <apk> <keystore>"
APK="$1"
KEYSTORE="$2"
[ -f "$APK" ] || die "APK not found: $APK"
[ -f "$KEYSTORE" ] || die "keystore not found: $KEYSTORE"
[ -n "${ANDROID_KEYSTORE_PASSWORD:-}" ] || die "ANDROID_KEYSTORE_PASSWORD is not set"
command -v keytool >/dev/null || die "keytool not found on PATH"

if [ -z "${APKSIGNER:-}" ]; then
  APKSIGNER="$(ls "${ANDROID_HOME:-}"/build-tools/*/apksigner 2>/dev/null | sort -V | tail -n 1 || true)"
  [ -n "$APKSIGNER" ] || die "apksigner not found (set ANDROID_HOME or APKSIGNER)"
fi

EXPECTED="$(keytool -list -v -storetype PKCS12 -alias mangastash \
  -keystore "$KEYSTORE" -storepass:env ANDROID_KEYSTORE_PASSWORD 2>/dev/null |
  awk '$1 == "SHA256:" { gsub(":", "", $2); print tolower($2); exit }' || true)"
[ -n "$EXPECTED" ] || die "cannot read the certificate from $KEYSTORE (check the password, the alias mangastash and that the file is PKCS12)"

CERTS="$("$APKSIGNER" verify --print-certs "$APK")" || die "apksigner could not verify $APK"
[[ "$CERTS" != *'CN=Android Debug'* ]] || die "$APK is signed with the Android debug key"

# The words before "certificate" differ between apksigner versions.
DIGESTS="$(awk '/certificate SHA-256 digest:/ { print tolower($NF) }' <<<"$CERTS")"
[ -n "$DIGESTS" ] || die "no certificate digest in the apksigner output for $APK"
while read -r DIGEST; do
  [ "$DIGEST" = "$EXPECTED" ] ||
    die "$APK has certificate $DIGEST, not the release key $EXPECTED"
done <<<"$DIGESTS"

printf '%s is signed with the release key %s\n' "$APK" "$EXPECTED"
