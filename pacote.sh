#!/bin/bash
# Faz build/pacote/Estudio.zip: o app para outro Mac, com o instalador das partes que faltam (Ajuda → Preparar este Mac…).
set -euo pipefail
cd "$(dirname "$0")"
UV=$(readlink -f "$(command -v uv)")
SAI="build/pacote/$(date +%Y%m%d-%H%M%S)"; mkdir -p "$SAI"
APP="$SAI/Estudio.app" UV="$UV" ./empacotar.sh
ditto -c -k --keepParent "$SAI/Estudio.app" "$SAI/Estudio.zip"
echo "pacote: $SAI/Estudio.zip ($(du -h "$SAI/Estudio.zip" | cut -f1 | tr -d ' '))"
