#!/bin/bash
# Compila e monta Video Editor Studio.app (sem Xcode: SwiftPM + Info.plist + assinatura local).
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP="${APP:-build/Video Editor Studio.app}"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Estudio "$APP/Contents/MacOS/Estudio"
cp .build/release/estudio-cli build/estudio-cli
cp -R Recursos/apresentacao Recursos/narrador Recursos/preparar "$APP/Contents/Resources/"; rm -rf "$APP/Contents/Resources/narrador/__pycache__"
cp Recursos/icone/Estudio.icns "$APP/Contents/Resources/"
python3 manual/gera_html.py; cp manual/Manual.html LICENSE TERCEIROS.md "$APP/Contents/Resources/"
# o PDF precisa de um Python com playwright e do Chrome; sem eles, o app sai só com o manual em página
PYPDF="${PYPDF:-$HOME/.venvs/mjrobot-video/bin/python}"; [ -x "$PYPDF" ] || PYPDF=python3
rm -f "manual/Manual do Video Editor Studio.pdf"
if "$PYPDF" manual/gera_pdf.py 2>/dev/null; then cp "manual/Manual do Video Editor Studio.pdf" "$APP/Contents/Resources/"; else echo "aviso: sem o manual em PDF (falta o playwright ou o Chrome)"; fi
# o instalador da voz (uv) e, se existir, uma cópia pequena do vídeo de apresentação
if [ -n "${UV:-}" ]; then
  cp "$UV" "$APP/Contents/Resources/preparar/uv"
  V="$HOME/video/projetos/Manual do Video Editor Studio/videos/Manual do Video Editor Studio - celular.mp4"
  if [ -f "$V" ]; then cp "$V" "$APP/Contents/Resources/Apresentacao.mp4"; fi
fi
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Video Editor Studio</string>
  <key>CFBundleDisplayName</key><string>Video Editor Studio</string>
  <key>CFBundleIdentifier</key><string>com.mjrovai.estudio</string>
  <key>CFBundleExecutable</key><string>Estudio</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>$(git rev-list --count HEAD)</string>
  <key>CFBundleIconFile</key><string>Estudio</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSMicrophoneUsageDescription</key><string>Para gravar a amostra de uma voz que você quer clonar.</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
  <key>CFBundleDocumentTypes</key><array><dict>
    <key>CFBundleTypeName</key><string>Projeto do Video Editor Studio</string>
    <key>CFBundleTypeRole</key><string>Editor</string>
    <key>LSHandlerRank</key><string>None</string>
    <key>LSItemContentTypes</key><array><string>public.json</string></array>
  </dict></array>
</dict></plist>
P
codesign --force --sign - "$APP"
echo "pronto: $APP"
