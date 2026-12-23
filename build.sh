#!/bin/bash
# Compila e assina build/DellVolume.app. Solicitante: Paulo | 2026-12-23
set -euo pipefail
cd "$(dirname "$0")"
APP=build/DellVolume.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Ícone opcional: basta colocar um AppIcon.png de 1024x1024 nesta pasta.
if [ -f AppIcon.png ]; then
  SET=build/AppIcon.iconset; mkdir -p "$SET"
  for s in 16 32 128 256 512; do
    sips -z $s $s AppIcon.png --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) AppIcon.png --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns"
fi
cp Info.plist "$APP/Contents/"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
swiftc -O -swift-version 5 -target arm64-apple-macosx26.0 Sources/*.swift -o "$APP/Contents/MacOS/DellVolume"
# Assina com o primeiro certificado encontrado; "-" é assinatura local, sem identidade.
# Para distribuir, use SIGN_ID=-: o certificado leva o nome do titular e da empresa dentro do app.
ID=${SIGN_ID:-$(security find-identity -v -p codesigning | awk '/^ *1\)/{print $2}')}
codesign --force --sign "${ID:--}" "$APP"
echo "Pronto: $APP"
