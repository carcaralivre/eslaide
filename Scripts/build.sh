#!/bin/bash
# Builds build/Eslaide.app.
#   Scripts/build.sh            build
#   Scripts/build.sh install    build, copy to /Applications and open
set -euo pipefail
cd "$(dirname "$0")/.."

APP=build/Eslaide.app
RES="$APP/Contents/Resources"

echo "→ Compilando"
swift build -c release --arch arm64 --arch x86_64
BIN=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Eslaide

echo "→ Montando o app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$RES"
cp "$BIN" "$APP/Contents/MacOS/Eslaide"
cp Resources/Info.plist "$APP/Contents/Info.plist"

echo "→ Ícone"
[ -f Icon/AppIcon.icon/icon.json ] || swift Scripts/make_icon.swift Icon
# Liquid Glass icon (macOS 26+) compiled into Assets.car.
xcrun actool Icon/AppIcon.icon \
  --compile "$RES" \
  --platform macosx \
  --minimum-deployment-target 13.0 \
  --app-icon AppIcon \
  --output-partial-info-plist build/icon-partial.plist \
  --errors --warnings >/dev/null
# Flattened squircle for older macOS.
ICONSET=build/AppIcon.iconset
rm -rf "$ICONSET"; mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Icon/legacy-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) Icon/legacy-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$RES/AppIcon.icns"

echo "→ Assinando"
# Sign with a stable identity when one exists, so macOS keeps the Accessibility
# permission across rebuilds. Falls back to ad-hoc.
IDENTITY=$(security find-identity -p codesigning -v 2>/dev/null | grep -m1 "Apple Development" | awk '{print $2}' || true)
# macOS sometimes re-adds Finder metadata, which codesign rejects; strip and retry.
signed=0
for attempt in 1 2 3 4 5; do
  xattr -cr "$APP"
  if codesign --force --sign "${IDENTITY:--}" --identifier app.eslaide.Eslaide "$APP" 2>/dev/null; then
    signed=1; break
  fi
  sleep 1
done
[ "$signed" = 1 ] || { echo "✗ Falha ao assinar"; exit 1; }
codesign --verify --strict "$APP"

echo "✓ $APP"

if [ "${1:-}" = "install" ]; then
  pkill -x Eslaide 2>/dev/null || true
  rm -rf /Applications/Eslaide.app
  cp -R "$APP" /Applications/
  xattr -cr /Applications/Eslaide.app
  open /Applications/Eslaide.app
  echo "✓ Instalado em /Applications"
fi
