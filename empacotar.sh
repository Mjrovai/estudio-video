#!/bin/bash
# Compila e monta Estudio.app (sem Xcode: SwiftPM + Info.plist + assinatura local).
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP=${APP:-build/Estudio.app}
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Estudio "$APP/Contents/MacOS/Estudio"
cp .build/release/estudio-cli build/estudio-cli
cp -R Recursos/apresentacao Recursos/narrador "$APP/Contents/Resources/"; rm -rf "$APP/Contents/Resources/narrador/__pycache__"
cp Recursos/icone/Estudio.icns "$APP/Contents/Resources/"
python3 manual/gera_html.py; cp manual/Manual.html "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Estúdio</string>
  <key>CFBundleDisplayName</key><string>Estúdio</string>
  <key>CFBundleIdentifier</key><string>com.mjrovai.estudio</string>
  <key>CFBundleExecutable</key><string>Estudio</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>$(git rev-list --count HEAD)</string>
  <key>CFBundleIconFile</key><string>Estudio</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
  <key>CFBundleDocumentTypes</key><array><dict>
    <key>CFBundleTypeName</key><string>Projeto do Estúdio</string>
    <key>CFBundleTypeRole</key><string>Editor</string>
    <key>LSHandlerRank</key><string>None</string>
    <key>LSItemContentTypes</key><array><string>public.json</string></array>
  </dict></array>
</dict></plist>
P
codesign --force --sign - "$APP"
echo "pronto: $APP"
