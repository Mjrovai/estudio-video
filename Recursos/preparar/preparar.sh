#!/bin/bash
# Instala os programas que o Video Editor Studio usa. Quem chama é o app (Ajuda → Preparar este Mac…).
# Uso: preparar.sh voz|slides|ia     Linhas "@@fração|etapa" dizem o andamento.
# Tudo da voz fica em ~/Library/Application Support/Estudio/programas, sem senha e sem mexer no resto do Mac.
# Não apaga nada: o que é baixado fica na pasta temporária do macOS, que ele mesmo limpa.
set -euo pipefail
AQUI="$(cd "$(dirname "$0")" && pwd)"
P="${ESTUDIO_PROGRAMAS:-$HOME/Library/Application Support/Estudio/programas}"
HUB="$HOME/.cache/huggingface/hub"
MODELO_IA="qwen3.5:4b"
OLLAMA="http://127.0.0.1:11434"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/estudio-preparar.XXXXXX")"
VIGIA=""; DISCO=""
fim() { if [ -n "$VIGIA" ]; then kill "$VIGIA" 2>/dev/null || true; fi; if [ -n "$DISCO" ]; then hdiutil detach -quiet "$DISCO" 2>/dev/null || true; fi; }
trap fim EXIT
trap 'kill $(jobs -p) 2>/dev/null; exit 1' TERM INT
diz() { echo "@@$1|$2"; }
erro() { echo "$1" >&2; exit 1; }
livre() { [ "$(df -g "$HOME" | awk 'NR==2{print $4}')" -ge "$1" ] || erro "Falta espaço no disco: são precisos $1 GB livres."; }
# espera: roda em segundo plano para o "Parar" do app valer na hora
espera() { "$@" & wait $!; }
# vigiar pasta-ou-arquivo tamanho-em-MB de até etapa: andamento pelo tamanho no disco
vigiar() {
  ( while sleep 2; do m=$(du -sm "$1" 2>/dev/null | cut -f1 || true); m=${m:-0}
      echo "@@$(LC_ALL=C awk -v m="$m" -v t="$2" -v a="$3" -v b="$4" 'BEGIN{f=m/t; if(f>1)f=1; printf "%.3f", a+(b-a)*f}')|$5"; done ) &
  VIGIA=$!
}
parar_vigia() { if [ -n "$VIGIA" ]; then kill "$VIGIA" 2>/dev/null || true; wait "$VIGIA" 2>/dev/null || true; fi; VIGIA=""; }

baixar_modelo() {  # nome tamanho de até etapa versão (a que foi testada; vira a "main", que o app abre sem internet)
  vigiar "$HUB/models--${1//\//--}" "$2" "$3" "$4" "$5"
  espera "$P/venv/bin/python" -c 'import sys, pathlib; from huggingface_hub import snapshot_download
d = pathlib.Path(snapshot_download(sys.argv[1], revision=sys.argv[2])); r = d.parent.parent / "refs" / "main"
if not r.exists(): r.parent.mkdir(parents=True, exist_ok=True); r.write_text(sys.argv[2])' "$1" "$6"
  parar_vigia
}

# programa_dmg url nome equipe tamanho de até: copia o app do disco baixado, só se a assinatura for de quem o faz
programa_dmg() {
  local url="$1" nome="$2" equipe="$3" novo="/Applications/.$2-$$"
  [ -w /Applications ] || erro "Esta conta não pode instalar em Aplicativos. Entre com uma conta de administrador."
  vigiar "$TMP/$nome.dmg" "$4" "$5" "$6" "baixando o $nome"
  espera curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 -o "$TMP/$nome.dmg" "$url"
  parar_vigia; diz "$6" "instalando o $nome"
  mkdir "$TMP/disco-$nome"
  hdiutil attach -quiet -nobrowse -readonly -mountpoint "$TMP/disco-$nome" "$TMP/$nome.dmg"; DISCO="$TMP/disco-$nome"
  codesign --verify --deep --strict -R="anchor apple generic and certificate leaf[subject.OU] = \"$equipe\"" "$DISCO/$nome.app" 2>/dev/null \
    || erro "O $nome baixado não tem a assinatura esperada. Nada foi instalado."
  ditto "$DISCO/$nome.app" "$novo"
  mv "$novo" "/Applications/$nome.app"
  hdiutil detach -quiet "$DISCO"; DISCO=""
}

voz() {
  livre 14; mkdir -p "$P/bin"
  diz 0.01 "preparando"
  if [ -f "$AQUI/uv" ]; then cat "$AQUI/uv" > "$P/bin/uv"; chmod +x "$P/bin/uv"; fi
  UV="$P/bin/uv"; [ -x "$UV" ] || erro "Esta cópia do app não traz o instalador da voz. Use a do pacote para outro Mac."
  export UV_PYTHON_INSTALL_DIR="$P/python" UV_NO_CACHE=1 UV_NO_CONFIG=1 UV_NO_PROGRESS=1
  if [ ! -x "$P/venv/bin/python" ]; then
    espera "$UV" python install -q --managed-python --no-bin 3.12
    "$UV" venv -q --managed-python --python 3.12 "$P/venv"
  fi
  vigiar "$P/venv" 1300 0.04 0.30 "instalando os programas de voz"
  espera "$UV" pip sync -q --python "$P/venv/bin/python" --require-hashes --link-mode=copy "$AQUI/requisitos.txt"
  parar_vigia
  ln -sf "$("$P/venv/bin/python" -c 'import imageio_ffmpeg; print(imageio_ffmpeg.get_ffmpeg_exe())')" "$P/bin/ffmpeg"
  "$P/bin/ffmpeg" -hide_banner -version >/dev/null || erro "O programa de som (ffmpeg) não abriu."
  baixar_modelo mlx-community/whisper-large-v3-turbo 1540 0.30 0.55 "baixando o Whisper, que ouve a fala" a4aaeec0636e6fef84abdcbe3544cb2bf7e9f6fb
  baixar_modelo k2-fsa/OmniVoice 3080 0.55 0.97 "baixando o OmniVoice, que faz a voz" 3fc979d1cd72492cd679c5ac2611e0d7ac047ba1
  diz 0.98 "conferindo"
  "$P/venv/bin/python" -c 'import omnivoice, mlx_whisper, soundfile, librosa, torch; assert torch.backends.mps.is_available()'
  touch "$P/pronto"
}

slides() {
  if [ -d /Applications/LibreOffice.app ]; then return 0; fi
  livre 3; local base="https://download.documentfoundation.org/libreoffice/stable/" v
  v=$(curl -fsSL "$base" | grep -oE 'href="26\.[0-9]+\.[0-9]+/"' | grep -oE '[0-9.]+[0-9]' | sort -t. -k1,1n -k2,2n -k3,3n | head -1) || true
  [ -n "$v" ] || erro "Não achei o LibreOffice no site dele. Instale por libreoffice.org."
  programa_dmg "${base}$v/mac/aarch64/LibreOffice_${v}_MacOS_aarch64.dmg" LibreOffice 7P5S3ZLCN7 330 0.02 0.9
}

no_ar() { curl -fs -m 3 "$OLLAMA/api/version" >/dev/null; }
# um modelo de texto que já está no Ollama serve (o app usa os de mais de 1,8 GB)
tem_modelo() { curl -fs -m 5 "$OLLAMA/api/tags" | grep -oE '"size":[0-9]+' | cut -d: -f2 | awk '$1>1800000000{s=1} END{exit !s}'; }
ia() {
  if [ ! -d /Applications/Ollama.app ]; then livre 6; programa_dmg https://ollama.com/download/Ollama.dmg Ollama 3MU9H2V9Y9 230 0.02 0.2; fi
  diz 0.22 "abrindo o Ollama"
  no_ar || open -g -a /Applications/Ollama.app
  for _ in $(seq 60); do if no_ar; then break; fi; sleep 2; done
  no_ar || erro "O Ollama não respondeu. Abra-o em Aplicativos e tente de novo."
  if tem_modelo; then return 0; fi
  livre 5
  curl -fsN "$OLLAMA/api/pull" -d "{\"model\":\"$MODELO_IA\"}" | LC_ALL=C awk '
    /"error"/ { print "O Ollama não baixou o modelo: " $0 > "/dev/stderr"; exit 1 }
    /"completed"/ { t=$0; sub(/.*"total":/,"",t); sub(/[^0-9].*/,"",t); c=$0; sub(/.*"completed":/,"",c); sub(/[^0-9].*/,"",c)
      f=int(500*c/t); if (t>100000000 && f!=u) { u=f; printf "@@%.3f|baixando o modelo de IA\n", 0.24+0.74*c/t; fflush() } }'
  tem_modelo || erro "O modelo de IA não ficou no Ollama. Tente de novo."
}

case "${1:-}" in voz) voz;; slides) slides;; ia) ia;; *) erro "uso: preparar.sh voz|slides|ia";; esac
diz 1 "pronto"
