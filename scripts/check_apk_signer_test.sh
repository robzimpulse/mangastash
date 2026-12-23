# check_apk_signer_test.sh — regression tests for scripts/check_apk_signer.sh
#
# Purpose: verifies that the Android release pipeline accepts an APK only when
# its certificate is the one in the release keystore. Two throwaway keystores
# are made with keytool; apksigner is a stub that prints the certificates a
# test asks for, so no APK or Android SDK is needed.
#
# Usage: bash scripts/check_apk_signer_test.sh (needs keytool and openssl)
# Exit code 0 = all tests pass, 1 = at least one failure (details printed).

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUBJECT="$SCRIPT_DIR/check_apk_signer.sh"

PASS=0
FAIL=0

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

ANDROID_KEYSTORE_PASSWORD="$(openssl rand -hex 16)"
export ANDROID_KEYSTORE_PASSWORD

# make_keystore <name> — writes $WORK_DIR/<name>.jks with a new key.
make_keystore() {
  keytool -genkeypair -storetype PKCS12 -alias mangastash -keyalg RSA -keysize 2048 \
    -validity 1 -dname "CN=Test $1" -keystore "$WORK_DIR/$1.jks" \
    -storepass:env ANDROID_KEYSTORE_PASSWORD 2>/dev/null
}

# digest_of <name> — SHA-256 of the certificate as apksigner prints it,
# computed with openssl so that it does not repeat the script's own parsing.
digest_of() {
  keytool -exportcert -storetype PKCS12 -alias mangastash -keystore "$WORK_DIR/$1.jks" \
    -storepass:env ANDROID_KEYSTORE_PASSWORD 2>/dev/null | openssl dgst -sha256 | sed 's/^.*= *//'
}

make_keystore release
make_keystore other
RELEASE="$(digest_of release)"
OTHER="$(digest_of other)"
if [ "${#RELEASE}" -ne 64 ] || [ "${#OTHER}" -ne 64 ] || [ "$RELEASE" = "$OTHER" ]; then
  printf 'FAIL setup: keytool did not make two different keys\n'
  exit 1
fi

: >"$WORK_DIR/app.apk"

# The stub prints $STUB_CERTS, or fails when it is not called as documented.
cat >"$WORK_DIR/apksigner" <<'STUB'
#!/usr/bin/env bash
[ "$1 $2" = 'verify --print-certs' ] && [ -f "$3" ] || exit 2
printf '%s\n' "$STUB_CERTS"
exit "${STUB_RC:-0}"
STUB
chmod +x "$WORK_DIR/apksigner"
export APKSIGNER="$WORK_DIR/apksigner"
export STUB_CERTS STUB_RC=0

# check <name> <expected_rc> <expected_message> — runs the script on the
# release keystore; the message proves that it stopped for the right reason.
check() {
  local name="$1" expected_rc="$2" expected="$3" output rc
  output="$(bash "$SUBJECT" "$WORK_DIR/app.apk" "$WORK_DIR/release.jks" 2>&1)"
  rc=$?
  if [ "$rc" -eq "$expected_rc" ] && [[ "$output" == *"$expected"* ]]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL %s: rc=%d (expected %d), output=%q\n' "$name" "$rc" "$expected_rc" "$output"
  fi
}

STUB_CERTS="Signer #1 certificate DN: CN=MangaStash
Signer #1 certificate SHA-256 digest: $RELEASE
Signer #1 certificate SHA-1 digest: 0000
Signer #1 public key SHA-256 digest: $OTHER"
check 'same key' 0 'signed with the release key'

STUB_CERTS="V2 Signer: certificate DN: CN=MangaStash
V2 Signer: certificate SHA-256 digest: $RELEASE"
check 'same key, other apksigner wording' 0 'signed with the release key'

STUB_CERTS="Signer #1 certificate DN: CN=MangaStash
Signer #1 certificate SHA-256 digest: $OTHER"
check 'other key' 1 'not the release key'

STUB_CERTS="V2 Signer: certificate SHA-256 digest: $RELEASE
V3 Signer: certificate SHA-256 digest: $OTHER"
check 'second signer has another key' 1 'not the release key'

STUB_CERTS="Signer #1 certificate DN: C=US, O=Android, CN=Android Debug
Signer #1 certificate SHA-256 digest: $RELEASE"
check 'debug key with a matching digest' 1 'Android debug key'

STUB_CERTS='Signer #1 certificate DN: CN=MangaStash'
check 'no digest' 1 'no certificate digest'

STUB_CERTS="Signer #1 certificate SHA-256 digest: $RELEASE"
STUB_RC=1
check 'apksigner rejects the APK' 1 'apksigner could not verify'
STUB_RC=0

PASSWORD="$ANDROID_KEYSTORE_PASSWORD"
unset ANDROID_KEYSTORE_PASSWORD
check 'password not set' 1 'ANDROID_KEYSTORE_PASSWORD is not set'
export ANDROID_KEYSTORE_PASSWORD="not-$PASSWORD"
check 'wrong password' 1 'check the password, the alias mangastash and that the file is PKCS12'
export ANDROID_KEYSTORE_PASSWORD="$PASSWORD"

# A PATH with only bash: the reason must be the missing tool, not the keystore.
mkdir "$WORK_DIR/bin"
ln -s "$BASH" "$WORK_DIR/bin/bash"
PATH="$WORK_DIR/bin" check 'no keytool' 1 'keytool not found on PATH'

# Without $APKSIGNER the newest build-tools version wins: 36 is newer than 9.
mkdir -p "$WORK_DIR/sdk/build-tools/36.0.0" "$WORK_DIR/sdk/build-tools/9.0.0"
cp "$WORK_DIR/apksigner" "$WORK_DIR/sdk/build-tools/36.0.0/apksigner"
printf '#!/usr/bin/env bash\nexit 1\n' >"$WORK_DIR/sdk/build-tools/9.0.0/apksigner"
chmod +x "$WORK_DIR/sdk/build-tools/9.0.0/apksigner"
unset APKSIGNER
export ANDROID_HOME="$WORK_DIR/sdk"
check 'newest build-tools' 0 'signed with the release key'

export ANDROID_HOME="$WORK_DIR/empty"
check 'no build-tools' 1 'apksigner not found'

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
