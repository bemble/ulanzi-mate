#!/usr/bin/env bash
# Builds the release zip: a universal "Ulanzi Mate.app" signed with SIGN_IDENTITY
# (the self-signed "Ulanzi Mate" identity in CI), zipped as .build/Ulanzi-Mate-<version>.zip.
# Usage: scripts/release.sh 1.x
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION="${1:?usage: scripts/release.sh 1.x}"
if [[ ! "$VERSION" =~ ^1\.[0-9]+(-rc\.[0-9]+)?$ ]]; then
    echo "Version must look like 1.4 (or 1.4-rc.1), got \"$VERSION\"" >&2
    exit 1
fi

UNIVERSAL=1 VERSION="${VERSION%%-*}" scripts/bundle-app.sh

ZIP=".build/Ulanzi-Mate-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent ".build/Ulanzi Mate.app" "$ZIP"
lipo -archs ".build/Ulanzi Mate.app/Contents/MacOS/UlanziMate"
shasum -a 256 "$ZIP"
