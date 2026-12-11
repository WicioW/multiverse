#!/bin/bash
# Points the Homebrew cask in the tap github.com/WicioW/homebrew-multiverse at a published release.
#
#   scripts/update-cask.sh 0.1.0             write dist/multiverse.rb only
#   scripts/update-cask.sh 0.1.0 --publish   also put it in the tap as Casks/multiverse.rb (gh api)
#
# release.sh --publish runs it. The cask itself lives in the tap: this changes only its version and checksum.
# The checksum comes from the release on GitHub, so the cask matches what is really published.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?usage: scripts/update-cask.sh X.Y.Z [--publish]}"
TAP="${MULTIVERSE_TAP:-WicioW/homebrew-multiverse}"
FILE="repos/$TAP/contents/Casks/multiverse.rb"

SHA=$(curl -fsSL "https://github.com/WicioW/multiverse/releases/download/v$VERSION/Multiverse-$VERSION.dmg.sha256" | awk '{ print $1 }')
[ ${#SHA} = 64 ] || { echo "No SHA-256 for v$VERSION on GitHub." >&2; exit 1; }

mkdir -p dist
gh api "$FILE" --jq .content | base64 -d \
    | sed -E -e "s/^  version \"[^\"]*\"/  version \"$VERSION\"/" -e "s/^  sha256 \"[^\"]*\"/  sha256 \"$SHA\"/" \
        | perl -0pe 's/\n\n  caveats <<~EOS.*?\n  EOS\n/\n/s' \
    > dist/multiverse.rb
grep -q "version \"$VERSION\"" dist/multiverse.rb && grep -q "sha256 \"$SHA\"" dist/multiverse.rb \
    || { echo "The cask has no version or sha256 line to change." >&2; exit 1; }
echo "Cask: dist/multiverse.rb ($VERSION)"

if [ "${2:-}" = "--publish" ]; then
    OLD=$(gh api "$FILE" --jq .sha)
    ID=$(gh api user --jq .id); LOGIN=$(gh api user --jq .login)
    # Committer set explicitly: the noreply address, never the account's real email.
    gh api -X PUT "$FILE" --silent \
        -f message="Multiverse $VERSION" \
        -f content="$(base64 < dist/multiverse.rb | tr -d '\n')" \
        -f sha="$OLD" \
        -f "committer[name]=$LOGIN" -f "committer[email]=$ID+$LOGIN@users.noreply.github.com"
    echo "Tap: https://github.com/$TAP/blob/HEAD/Casks/multiverse.rb"
fi
