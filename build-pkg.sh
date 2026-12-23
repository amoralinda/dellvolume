#!/bin/bash
# Gera o instalador dist/DellVolume-<versão>.pkg. Solicitante: Paulo | 2026-12-23
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
V=$(plutil -extract CFBundleShortVersionString raw Info.plist)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
mkdir -p "$W/root" "$W/scripts" dist
ditto build/DellVolume.app "$W/root/DellVolume.app"

cat > "$W/scripts/preinstall" <<'S'
#!/bin/bash
# Encerra a versão aberta para ela devolver as teclas ao macOS.
pkill -x DellVolume && sleep 1
exit 0
S
cat > "$W/scripts/postinstall" <<'S'
#!/bin/bash
# Abre o app na sessão de quem está usando o Mac; a primeira abertura liga o início automático.
U=$(stat -f %Su /dev/console)
if [ -n "$U" ] && [ "$U" != root ] && [ "$U" != loginwindow ]; then
  launchctl asuser "$(id -u "$U")" sudo -u "$U" open /Applications/DellVolume.app
fi
exit 0
S
chmod +x "$W/scripts/"*

# Sem isto, o instalador poderia atualizar outra cópia do app em vez de usar Aplicativos.
pkgbuild --analyze --root "$W/root" "$W/c.plist" >/dev/null
plutil -replace 0.BundleIsRelocatable -bool NO "$W/c.plist"
pkgbuild --root "$W/root" --component-plist "$W/c.plist" --scripts "$W/scripts" \
  --identifier local.dellvolume.pkg --version "$V" --install-location /Applications "$W/app.pkg" >/dev/null
cat > "$W/dist.xml" <<D
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
<title>DellVolume</title>
<options customize="never" require-scripts="false" hostArchitectures="arm64"/>
<volume-check><allowed-os-versions><os-version min="26.0"/></allowed-os-versions></volume-check>
<choices-outline><line choice="app"/></choices-outline>
<choice id="app" title="DellVolume"><pkg-ref id="local.dellvolume.pkg"/></choice>
<pkg-ref id="local.dellvolume.pkg" version="$V">app.pkg</pkg-ref>
</installer-gui-script>
D
productbuild --distribution "$W/dist.xml" --package-path "$W" "dist/DellVolume-$V.pkg" >/dev/null
echo "Pronto: dist/DellVolume-$V.pkg"
