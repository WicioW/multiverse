#!/bin/bash
# Builds a release of Multiverse into dist/ and, with --publish, puts it on GitHub.
#
#   scripts/release.sh 0.1.0             build and notarize
#   scripts/release.sh 0.1.0 --publish   also create the GitHub release and update the Homebrew cask
#
# Each release has two disk images of the same app:
#   Multiverse-Installer.dmg  signed with Developer ID and notarized: the download link, Homebrew,
#                             and the updater from 0.1.16 on.
#   Multiverse.dmg            signed with the old self-signed certificate: the only name and signature the
#                             updaters of 0.1.15 and before take. The copy it installs then moves to the
#                             notarized one by itself (UpdateInstaller.offers).
# Push first: gh tags the head of the default branch on GitHub, not the local one.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?usage: scripts/release.sh X.Y.Z [--publish]}"
PUBLISH="${2:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "The version must look like 0.1.0." >&2; exit 1; }
DEVELOPER_ID="Developer ID Application: WIKTOR WINCENTY WOLAK KSIAZEK (45NC5FBF8J)"

# Each build must satisfy its requirement in Updater.swift, or the updater will refuse it.
requirement() { sed -n "s/^ *private static let $1 = #\"\\(.*\\)\"#\$/\\1/p" Sources/Multiverse/Updater.swift; }
LEGACY=$(requirement legacyRequirementText)
DEVID=$(requirement developerIDRequirementText)
[ -n "$LEGACY" ] && [ -n "$DEVID" ] || { echo "No release requirements found in Updater.swift." >&2; exit 1; }
check() {
    codesign --verify --strict "$1" && codesign --verify --test-requirement="=$2" "$1" \
        || { echo "$1 does not satisfy: $2" >&2; return 1; }
}

# What's New: each release says what is new, or says on purpose that it has nothing to show.
if ! grep -q "\"$VERSION\": Entry(" Sources/Multiverse/WhatsNew.swift && [ "${NO_NEWS:-}" != 1 ]; then
    echo "No What's New for $VERSION in Sources/Multiverse/WhatsNew.swift. Add one, or run with NO_NEWS=1." >&2
    exit 1
fi

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $VERSION" Info.plist
scripts/bundle.sh --universal
APP=build/Multiverse.app
check "$APP" "$LEGACY" || { echo "Build on the Mac that has the release key (~/Library/Keychains/interspace-signing.keychain-db)." >&2; exit 1; }

rm -rf dist
mkdir -p dist
# The window with the install steps. Finder lays it out: macOS asks once to let the terminal control Finder.
scripts/make-dmg.sh "$APP" dist/Multiverse.dmg Multiverse

# The same app, signed with Developer ID. Hardened runtime and a secure timestamp: notarization needs both.
# No nested code, so no --deep.
codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" --identifier io.github.wiciow.multiverse "$APP"
check "$APP" "$DEVID" || exit 1
DMG=dist/Multiverse-Installer.dmg
scripts/make-dmg.sh "$APP" "$DMG" Multiverse notarized
codesign --force --timestamp --sign "$DEVELOPER_ID" "$DMG"
# Apple checks the image and everything in it; --wait takes a few minutes.
if ! OUTPUT=$(xcrun notarytool submit "$DMG" --keychain-profile notary --wait 2>&1) || ! grep -q "status: Accepted" <<<"$OUTPUT"; then
    echo "$OUTPUT" >&2
    ID=$(sed -n 's/^ *id: //p' <<<"$OUTPUT" | head -1)
    [ -n "$ID" ] && xcrun notarytool log "$ID" --keychain-profile notary >&2
    exit 1
fi
# The ticket goes into the image, so Gatekeeper accepts it also with no internet.
xcrun stapler staple "$DMG"
spctl -a -vvv -t install "$DMG"
spctl -a -vvv "$APP"

# A name with the version, for the Homebrew cask.
cp "$DMG" "dist/Multiverse-$VERSION.dmg"
(cd dist && shasum -a 256 "Multiverse-$VERSION.dmg" > "Multiverse-$VERSION.dmg.sha256")
echo "Built dist/Multiverse-Installer.dmg and dist/Multiverse.dmg ($(lipo -archs "$APP/Contents/MacOS/Multiverse"))"
cat "dist/Multiverse-$VERSION.dmg.sha256"

if [ "$PUBLISH" = "--publish" ]; then
    NOTES="Download **Multiverse-Installer.dmg**, open it and drag Multiverse to Applications. Then allow its two permissions: Screen & System Audio Recording, and System & App Protection Override (Device Control and Data Access on macOS 27.0-27.2, Accessibility before). On macOS 27.3 Multiverse shows the steps.

Already installed? Choose **Install Update** in the Multiverse menu. Multiverse is now signed and notarized by Apple: after the update from a version before 0.1.16, macOS asks for both permissions once more.

Multiverse.dmg is the same version for the updater of older copies."
    gh release create "v$VERSION" dist/Multiverse-Installer.dmg dist/Multiverse.dmg "dist/Multiverse-$VERSION.dmg" "dist/Multiverse-$VERSION.dmg.sha256" \
        --repo WicioW/multiverse --title "Multiverse $VERSION" --notes "$NOTES" --generate-notes
    scripts/update-cask.sh "$VERSION" --publish   # Homebrew: brew install --cask wiciow/multiverse/multiverse
fi
