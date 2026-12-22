#!/bin/bash
# Builds Multiverse and packages it as build/Multiverse.app.
#
#   scripts/bundle.sh               for this Mac only
#   scripts/bundle.sh --universal   for Apple silicon and Intel, as a release needs
set -euo pipefail

cd "$(dirname "$0")/.."

BUILD_ARGS=(-c release)
if [ "${1:-}" = "--universal" ]; then
    BUILD_ARGS+=(--arch arm64 --arch x86_64)
fi

swift build "${BUILD_ARGS[@]}"

APP="build/Multiverse.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build "${BUILD_ARGS[@]}" --show-bin-path)/Multiverse" "$APP/Contents/MacOS/Multiverse"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns Resources/MenuBarIconTemplate.png Resources/MenuBarIconTemplate@2x.png "$APP/Contents/Resources/"

# macOS ties the Accessibility and Screen Recording grants to the signature. A build for this Mac gets the
# signature of the published releases, so the grants survive the way from a test build to a release and back.
# --universal keeps the old certificate: release.sh packs that copy for the updaters of 0.1.15 and before, and
# signs the other one with Developer ID itself.
IDENTITY="interspace local signing"
KEYCHAIN="$HOME/Library/Keychains/interspace-signing.keychain-db"
SECRET_FILE="$HOME/.config/interspace/signing-keychain-password"
DEVELOPER_ID="Developer ID Application"

if [ "${1:-}" != "--universal" ] && security find-identity -v -p codesigning | grep -q "$DEVELOPER_ID"; then
    codesign --force --options runtime --timestamp=none --sign "$DEVELOPER_ID" --identifier io.github.wiciow.multiverse "$APP"
elif [ -f "$KEYCHAIN" ] && [ -f "$SECRET_FILE" ]; then
    security unlock-keychain -p "$(cat "$SECRET_FILE")" "$KEYCHAIN"
    codesign --force --sign "$IDENTITY" --keychain "$KEYCHAIN" --identifier io.github.wiciow.multiverse "$APP"
else
    echo "No local signing identity (run scripts/setup-signing.sh). Using an ad-hoc signature:"
    echo "each new build must be allowed again in System Settings."
    codesign --force --sign - --identifier io.github.wiciow.multiverse "$APP"
fi

echo "Built $APP"
