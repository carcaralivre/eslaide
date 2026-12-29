#!/bin/bash
# Builds build/Eslaide.app.
#   Scripts/build.sh            build
#   Scripts/build.sh install    build, copy to /Applications and open
#
# ESLAIDE_DEV=1                 include the README image generator and debug aids
# ESLAIDE_IDENTITY=<hash>       certificate to sign with, if there are several
# ESLAIDE_REQUIRE_IDENTITY=1    fail instead of signing ad-hoc (used to publish)
set -euo pipefail
cd "$(dirname "$0")/.."

APP=build/Eslaide.app
RES="$APP/Contents/Resources"

echo "→ Compilando"
FLAGS=(-c release --arch arm64 --arch x86_64)
if [ -n "${ESLAIDE_DEV:-}" ]; then FLAGS+=(-Xswiftc -DESLAIDE_DEV); fi
swift build "${FLAGS[@]}"
BIN=$(swift build "${FLAGS[@]}" --show-bin-path)/Eslaide

echo "→ Montando o app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$RES"
cp "$BIN" "$APP/Contents/MacOS/Eslaide"
# Debug symbols carry paths from this Mac and make the download bigger.
strip -S -x "$APP/Contents/MacOS/Eslaide"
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
IDENTITIES=$(security find-identity -p codesigning -v 2>/dev/null | grep "Apple Development" | awk '{print $2}' || true)
IDENTITY="${ESLAIDE_IDENTITY:-$(echo "$IDENTITIES" | head -n1)}"
if [ -z "$IDENTITY" ]; then
  if [ -n "${ESLAIDE_REQUIRE_IDENTITY:-}" ]; then
    echo "✗ Nenhum certificado Apple Development válido neste Mac"; exit 1
  fi
  echo "! Sem certificado: assinatura ad-hoc, só para uso neste Mac"
elif [ -z "${ESLAIDE_IDENTITY:-}" ] && [ "$(echo "$IDENTITIES" | wc -l)" -gt 1 ]; then
  echo "! Há mais de um certificado; usando $IDENTITY (escolha com ESLAIDE_IDENTITY)"
fi

# The hardened runtime keeps other programs from injecting code into Eslaide and
# using its Accessibility permission.
sign() {
  # macOS sometimes re-adds Finder metadata, which codesign rejects; strip and retry.
  local error=""
  for _ in 1 2 3 4 5; do
    xattr -cr "$APP"
    if error=$(codesign --force --options runtime --sign "${IDENTITY:--}" \
        --identifier app.eslaide.Eslaide "$@" "$APP" 2>&1); then return 0; fi
    sleep 1
  done
  echo "$error"; echo "✗ Falha ao assinar"; return 1
}
sign
if [ -n "$IDENTITY" ]; then
  # Updates must match this rule. By default it names the certificate, so any
  # other certificate would cut installed copies off; naming the team instead
  # allows changing certificates (such as to a Developer ID) later on.
  TEAM=$(codesign -dv "$APP" 2>&1 | sed -n 's/^TeamIdentifier=//p')
  [[ "$TEAM" =~ ^[A-Z0-9]{10}$ ]] || { echo "✗ Certificado sem time"; exit 1; }
  sign "-r=designated => identifier \"app.eslaide.Eslaide\" and anchor apple generic and certificate leaf[subject.OU] = \"$TEAM\""
fi
codesign --verify --strict "$APP"
SIGNATURE=$(codesign -dv "$APP" 2>&1)
[[ "$SIGNATURE" =~ flags=[^\ ]*runtime ]] || { echo "✗ App sem hardened runtime"; exit 1; }

echo "✓ $APP"

if [ "${1:-}" = "install" ]; then
  pkill -x Eslaide 2>/dev/null || true
  rm -rf /Applications/Eslaide.app
  cp -R "$APP" /Applications/
  xattr -cr /Applications/Eslaide.app
  open /Applications/Eslaide.app
  echo "✓ Instalado em /Applications"
fi
