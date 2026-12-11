#!/bin/bash
# Builds a release of Multiverse into dist/ and, with --publish, puts it on GitHub.
#
#   scripts/release.sh 0.1.0                         build only
#   scripts/release.sh 0.1.0 --publish               build and create the GitHub release
#   scripts/release.sh 0.1.0 --notarize [--publish]  sign with Developer ID and notarize with Apple
#
# Push first: gh tags the head of the default branch on GitHub, not the local one.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?usage: scripts/release.sh X.Y.Z [--notarize] [--publish]}"
PUBLISH="" NOTARIZE=""
for arg in "${@:2}"; do
    case "$arg" in
        --publish) PUBLISH=1 ;;
        --notarize) NOTARIZE=1 ;;
        *) echo "Unknown option $arg" >&2; exit 1 ;;
    esac
done
DEVELOPER_ID="Developer ID Application: WIKTOR WINCENTY WOLAK KSIAZEK (45NC5FBF8J)"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "The version must look like 0.1.0." >&2; exit 1; }

# The updater installs only a release that satisfies the requirement in Updater.swift.
REQUIREMENT=$(sed -n 's/^ *#"\(identifier .*\)"#$/\1/p' Sources/Multiverse/Updater.swift)
[ -n "$REQUIREMENT" ] || { echo "No release requirement found in Updater.swift." >&2; exit 1; }

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $VERSION" Info.plist
scripts/bundle.sh --universal
APP=build/Multiverse.app
if [ -n "$NOTARIZE" ]; then
    # Hardened runtime and a secure timestamp: notarization needs both. No nested code, so no --deep.
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" --identifier io.github.wiciow.multiverse "$APP"
fi
codesign --verify --strict "$APP"
if ! codesign --verify --test-requirement="=$REQUIREMENT" "$APP"; then
    echo "The app's signature does not satisfy the updater's requirement in Updater.swift." >&2
    echo "Build on the Mac that has the release key (~/Library/Keychains/interspace-signing.keychain-db), or use --notarize." >&2
    exit 1
fi

rm -rf dist
mkdir -p dist
# The window with the install steps. Finder lays it out: macOS asks once to let the terminal control Finder.
scripts/make-dmg.sh "$APP" "dist/Multiverse-$VERSION.dmg" Multiverse
if [ -n "$NOTARIZE" ]; then
    DMG="dist/Multiverse-$VERSION.dmg"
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
fi
# A name that never changes, for the download link in the README and for the updater.
cp "dist/Multiverse-$VERSION.dmg" dist/Multiverse.dmg
(cd dist && shasum -a 256 "Multiverse-$VERSION.dmg" > "Multiverse-$VERSION.dmg.sha256")
echo "Built dist/Multiverse-$VERSION.dmg ($(lipo -archs "$APP/Contents/MacOS/Multiverse"))"
cat "dist/Multiverse-$VERSION.dmg.sha256"

if [ -n "$PUBLISH" ]; then
    if [ -n "$NOTARIZE" ]; then
        NOTES="Download **Multiverse.dmg**, open it and drag Multiverse to Applications. Then allow Accessibility and Screen Recording when Multiverse asks.

Already installed? Choose **Install Update** in the Multiverse menu. This version is signed by Apple's Developer ID, so macOS asks for Accessibility and Screen Recording once more after the update: allow them again in System Settings → Privacy & Security."
    else
        NOTES="Download **Multiverse.dmg**, open it and drag Multiverse to Applications.

The app is not notarized, so macOS blocks the first launch: open System Settings → Privacy & Security, scroll down and click **Open Anyway**. Then allow Accessibility and Screen Recording when Multiverse asks.

Already installed? Choose **Install Update** in the Multiverse menu."
    fi
    gh release create "v$VERSION" dist/Multiverse.dmg "dist/Multiverse-$VERSION.dmg" "dist/Multiverse-$VERSION.dmg.sha256" \
        --repo WicioW/multiverse --title "Multiverse $VERSION" --notes "$NOTES" --generate-notes
    scripts/update-cask.sh "$VERSION" --publish   # Homebrew: brew install --cask wiciow/multiverse/multiverse
fi
