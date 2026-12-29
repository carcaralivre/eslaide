#!/bin/bash
# Prepares a new version for GitHub.
#   Scripts/release.sh 1.5            bump version, build, sign, zip
#   Scripts/release.sh 1.5 publish    ...and create the GitHub release (tag v1.5)
#
# Installed copies of Eslaide pick up the release on their own: they download
# build/Eslaide.zip and accept it only if its signature matches theirs. Publishing
# stops if the current release wouldn't accept the new one.
# Commit and push the version bump before publishing.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?Uso: Scripts/release.sh <versão> [publish]}"
PLIST=Resources/Info.plist
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+)*$ ]] || { echo "✗ Versão inválida: $VERSION"; exit 1; }

CURRENT=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST")
if [ "$VERSION" != "$CURRENT" ]; then
  if [ "$(printf '%s\n' "$VERSION" "$CURRENT" | sort -V | tail -n1)" != "$VERSION" ]; then
    echo "✗ $VERSION é mais antiga que a atual ($CURRENT)"; exit 1
  fi
  BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$PLIST")
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $((BUILD + 1))" "$PLIST"
fi

if [ "${2:-}" = "publish" ]; then export ESLAIDE_REQUIRE_IDENTITY=1; fi
unset ESLAIDE_DEV
Scripts/build.sh
rm -f build/Eslaide.zip
ditto -c -k --keepParent build/Eslaide.app build/Eslaide.zip
echo "✓ build/Eslaide.zip ($VERSION)"

if [ "${2:-}" = "publish" ]; then
  echo "→ Conferindo com a release atual"
  PREVIOUS=$(mktemp -d)
  trap 'rm -rf "$PREVIOUS"' EXIT
  gh release download --pattern Eslaide.zip --dir "$PREVIOUS"
  ditto -x -k "$PREVIOUS/Eslaide.zip" "$PREVIOUS"
  RULE=$(codesign -d -r- "$PREVIOUS/Eslaide.app" 2>/dev/null | sed -n 's/^.*designated => //p')
  [ -n "$RULE" ] || { echo "✗ Não consegui ler a assinatura da release atual"; exit 1; }
  codesign --verify --strict -R="$RULE" build/Eslaide.app || {
    echo "✗ As cópias instaladas recusariam esta versão: a assinatura não é a mesma"; exit 1; }

  gh release create "v$VERSION" build/Eslaide.zip --title "Eslaide $VERSION" --generate-notes
  echo "✓ Release v$VERSION publicada"
fi
