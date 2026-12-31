#!/bin/bash
# Faz build/pacote/<data>/Video-Editor-Studio.zip: uma pasta com o manual em PDF e o app para outro Mac, com o instalador das partes que faltam (Ajuda → Preparar este Mac…).
set -euo pipefail
cd "$(dirname "$0")"
UV=$(readlink -f "$(command -v uv)")
SAI="build/pacote/$(date +%Y%m%d-%H%M%S)"; P="$SAI/Video Editor Studio"; mkdir -p "$P"
APP="$P/Video Editor Studio.app" UV="$UV" ./empacotar.sh
cp "manual/Manual do Video Editor Studio.pdf" LICENSE TERCEIROS.md "$P/"
ditto -c -k --norsrc --noextattr --keepParent "$P" "$SAI/Video-Editor-Studio.zip"
echo "pacote: $SAI/Video-Editor-Studio.zip ($(du -h "$SAI/Video-Editor-Studio.zip" | cut -f1 | tr -d ' '))"
