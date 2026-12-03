#!/usr/bin/env bash
# CI only: imports the release signing identity (SIGNING_P12_BASE64,
# SIGNING_P12_PASSWORD) into a temporary keychain, adds it to the search list
# and exports SIGN_KEYCHAIN and SIGN_IDENTITY for scripts/bundle-app.sh.
set -euo pipefail

KEYCHAIN="$RUNNER_TEMP/signing.keychain-db"
KEYCHAIN_PASSWORD="$(openssl rand -hex 16)"
P12="$RUNNER_TEMP/identity.p12"

echo "$SIGNING_P12_BASE64" | base64 --decode > "$P12"
security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security set-keychain-settings -lut 3600 "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security import "$P12" -k "$KEYCHAIN" -P "$SIGNING_P12_PASSWORD" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null
rm "$P12"

# codesign looks identities up through the search list.
EXISTING="$(security list-keychains -d user | tr -d '"' | xargs)"
# shellcheck disable=SC2086
security list-keychains -d user -s "$KEYCHAIN" $EXISTING
security find-identity -p codesigning "$KEYCHAIN"

# Sign by certificate hash: unambiguous, and doesn't need the identity to be trusted.
IDENTITY="$(security find-identity -p codesigning "$KEYCHAIN" | awk '/"Ulanzi Mate"/ { print $2; exit }')"
if [[ -z "$IDENTITY" ]]; then
    echo "The \"Ulanzi Mate\" identity wasn't imported" >&2
    exit 1
fi
{
    echo "SIGN_KEYCHAIN=$KEYCHAIN"
    echo "SIGN_IDENTITY=$IDENTITY"
} >> "$GITHUB_ENV"
