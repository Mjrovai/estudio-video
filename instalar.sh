#!/bin/bash
# Compila e instala o Video Editor Studio em /Applications. Não troca o app enquanto ele estiver aberto.
set -euo pipefail
cd "$(dirname "$0")"
DESTINO="/Applications/Video Editor Studio.app"
aberto() { ps -axo comm | grep -q "/Estudio$"; }
if aberto; then echo "O Video Editor Studio está aberto: salve, feche e rode de novo."; exit 1; fi
# o uv vai dentro do app: é ele que instala a voz e as legendas
if [ -z "${UV:-}" ] && command -v uv >/dev/null; then UV=$(readlink -f "$(command -v uv)"); export UV; fi
[ -n "${UV:-}" ] || echo "aviso: sem o uv, o app não consegue instalar a voz (https://docs.astral.sh/uv/)"
./empacotar.sh
if aberto; then echo "O Video Editor Studio foi aberto durante a compilação: feche e rode de novo."; exit 1; fi
rm -rf build/anterior; mkdir -p build/anterior
if [ -d "$DESTINO" ]; then mv "$DESTINO" "build/anterior/app.guardado"; fi   # nome sem .app no fim: o Mac não o lista como app
if [ -d /Applications/Estudio.app ]; then mv /Applications/Estudio.app build/anterior/nome-antigo.guardado; fi   # até 23/12/2026 o app se chamava Estúdio
mv "build/Video Editor Studio.app" "$DESTINO"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DESTINO"
echo "instalado: $DESTINO"
