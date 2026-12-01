#!/bin/bash
# Prepares a new version for GitHub.
#   Scripts/release.sh 1.3            bump version, build, sign, zip
#   Scripts/release.sh 1.3 publish    ...and create the GitHub release (tag v1.3)
#
# Installed copies of Eslaide pick up the release on their own: they download
# build/Eslaide.zip and accept it only if it is signed by the same certificate.
# Commit and push the version bump before publishing.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?Uso: Scripts/release.sh <versão> [publish]}"
PLIST=Resources/Info.plist

BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$PLIST")
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $((BUILD + 1))" "$PLIST"

Scripts/build.sh
rm -f build/Eslaide.zip
ditto -c -k --keepParent build/Eslaide.app build/Eslaide.zip
echo "✓ build/Eslaide.zip ($VERSION)"

if [ "${2:-}" = "publish" ]; then
  gh release create "v$VERSION" build/Eslaide.zip --title "Eslaide $VERSION" --generate-notes
  echo "✓ Release v$VERSION publicada"
fi
