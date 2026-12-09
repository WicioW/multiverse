#!/bin/bash
# Builds a release of Multiverse into dist/ and, with --publish, puts it on GitHub.
#
#   scripts/release.sh 0.1.0             build only
#   scripts/release.sh 0.1.0 --publish   build and create the GitHub release
#
# Push first: gh tags the head of the default branch on GitHub, not the local one.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?usage: scripts/release.sh X.Y.Z [--publish]}"
PUBLISH="${2:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "The version must look like 0.1.0." >&2; exit 1; }

# The updater installs only a release signed with the certificate pinned in Updater.swift.
PINNED=$(grep -o 'certificate leaf = H"[0-9a-f]*"' Sources/Multiverse/Updater.swift | grep -o '[0-9a-f]\{40\}')

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $VERSION" Info.plist
scripts/bundle.sh --universal
APP=build/Multiverse.app
codesign --verify --strict "$APP"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
codesign -d --extract-certificates="$WORK/cert" "$APP" 2>/dev/null || true
ACTUAL=$( [ -f "$WORK/cert0" ] && shasum "$WORK/cert0" | cut -d' ' -f1 || echo "none")
if [ "$ACTUAL" != "$PINNED" ]; then
    echo "The app is signed with certificate $ACTUAL, but the updater trusts only $PINNED." >&2
    echo "Build on the Mac that has the release key (~/Library/Keychains/interspace-signing.keychain-db)." >&2
    exit 1
fi

rm -rf dist
mkdir -p dist
# The window with the install steps. Finder lays it out: macOS asks once to let the terminal control Finder.
scripts/make-dmg.sh "$APP" "dist/Multiverse-$VERSION.dmg" Multiverse
# A name that never changes, for the download link in the README and for the updater.
cp "dist/Multiverse-$VERSION.dmg" dist/Multiverse.dmg
(cd dist && shasum -a 256 "Multiverse-$VERSION.dmg" > "Multiverse-$VERSION.dmg.sha256")
echo "Built dist/Multiverse-$VERSION.dmg ($(lipo -archs "$APP/Contents/MacOS/Multiverse"))"
cat "dist/Multiverse-$VERSION.dmg.sha256"

if [ "$PUBLISH" = "--publish" ]; then
    NOTES="Download **Multiverse.dmg**, open it and drag Multiverse to Applications.

The app is not notarized, so macOS blocks the first launch: open System Settings → Privacy & Security, scroll down and click **Open Anyway**. Then allow Accessibility and Screen Recording when Multiverse asks.

Already installed? Choose **Install Update** in the Multiverse menu."
    gh release create "v$VERSION" dist/Multiverse.dmg "dist/Multiverse-$VERSION.dmg" "dist/Multiverse-$VERSION.dmg.sha256" \
        --repo WicioW/multiverse --title "Multiverse $VERSION" --notes "$NOTES" --generate-notes
    scripts/update-cask.sh "$VERSION" --publish   # Homebrew: brew install --cask wiciow/multiverse/multiverse
fi
