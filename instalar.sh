#!/bin/bash
# Compila e instala o Estúdio em /Applications. Não troca o app enquanto ele estiver aberto.
set -euo pipefail
cd "$(dirname "$0")"
DESTINO=/Applications/Estudio.app
aberto() { ps -axo comm | grep -q "/Estudio$"; }
if aberto; then echo "O Estúdio está aberto: salve, feche e rode de novo."; exit 1; fi
./empacotar.sh
if aberto; then echo "O Estúdio foi aberto durante a compilação: feche e rode de novo."; exit 1; fi
rm -rf build/anterior; mkdir -p build/anterior
if [ -d "$DESTINO" ]; then mv "$DESTINO" build/anterior/Estudio.app.guardado; fi   # nome sem .app no fim: o Mac não o lista como app
mv build/Estudio.app "$DESTINO"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DESTINO"
echo "instalado: $DESTINO"
