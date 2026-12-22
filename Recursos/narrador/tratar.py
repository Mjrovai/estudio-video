#!/usr/bin/env python3
"""Trata um GRUPO de áudios da mesma voz com o mesmo filtro e um ganho único.

  tratar.py --perfil robo|narracao|limpa --saida <pasta> a.wav b.wav ...  [--alvo -16]

Passe todas as falas da mesma voz de uma vez: assim o volume relativo e o timbre não mudam entre elas.
A duração de cada arquivo não muda (âncoras e legendas continuam valendo). Saída: wav 48 kHz estéreo.
"""
import argparse
import sys
from pathlib import Path

import numpy as np

from comum import SR, espectro, ff, ler, volume

# Efeito de robô aprovado. Sem loudnorm: normalizar cada fala em separado muda o timbre entre elas.
ROBO = ("highpass=f=120,aecho=0.8:0.5:6|11:0.32|0.22,chorus=0.6:0.8:18:0.35:0.3:2,"
        "acrusher=bits=10:mix=0.18")
COMP = "acompressor=threshold=-22dB:ratio=2.5:attack=8:release=140:knee=6"
CLAREZA = -16.5  # dB na faixa de 3 a 6 kHz, relativo ao total


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("arquivos", nargs="+", type=Path)
    ap.add_argument("--perfil", required=True, choices=["robo", "narracao", "limpa"])
    ap.add_argument("--saida", required=True, type=Path)
    ap.add_argument("--alvo", type=float, default=-16.0, help="LUFS do grupo (padrão -16)")
    a = ap.parse_args()
    if len({f.stem for f in a.arquivos}) < len(a.arquivos):
        sys.exit("ERRO: há arquivos com o mesmo nome; renomeie antes")
    if any(f.resolve().parent == a.saida.resolve() for f in a.arquivos):
        sys.exit("ERRO: a pasta de saída é a mesma da entrada; os originais seriam perdidos")
    a.saida.mkdir(parents=True, exist_ok=True)
    tmp = a.saida / "_tmp"
    tmp.mkdir(exist_ok=True)

    cadeia = [ROBO] if a.perfil == "robo" else ["highpass=f=75"]
    if a.perfil == "narracao":
        b = espectro(np.concatenate([ler(f) for f in a.arquivos]))
        g = min(6.0, max(0.0, CLAREZA - b["clareza"]))
        print(f"clareza medida {b['clareza']:.1f} dB, reforço {g:.1f} dB")
        if g > 0.5:
            cadeia += ["equalizer=f=250:t=q:w=1:g=-1.5", f"equalizer=f=3700:t=q:w=1.1:g={g:.2f}",
                       f"highshelf=f=7000:g={-0.8 * g:.2f}"]  # segura os "s"
    cadeia.append(COMP)

    meio = []
    for f in a.arquivos:
        n = round(len(ler(f, SR)))
        t = tmp / f"{f.stem}.wav"
        ff("-i", f, "-vn", "-af", ",".join(cadeia),
           "-ar", SR, "-ac", 1, "-c:a", "pcm_f32le", t)
        meio.append((t, n))
    lista = tmp / "lista.txt"
    lista.write_text("\n".join("file '" + str(t.resolve()).replace("'", "'\\''") + "'" for t, _ in meio))
    ff("-f", "concat", "-safe", 0, "-i", lista, "-c", "copy", tmp / "_grupo.wav")
    ganho = a.alvo - volume(tmp / "_grupo.wav")[0]
    for (t, n), f in zip(meio, a.arquivos):
        ff("-i", t, "-af", f"volume={ganho:.2f}dB,alimiter=limit=0.84:attack=3:release=60:level=disabled,"
           f"apad=whole_len={n},atrim=end_sample={n},pan=stereo|c0=c0|c1=c0",
           "-ar", SR, "-c:a", "pcm_s16le", a.saida / f"{f.stem}.wav")
    for x in tmp.iterdir():
        x.unlink()
    tmp.rmdir()
    print(f"{len(a.arquivos)} arquivo(s), perfil {a.perfil}, ganho único {ganho:+.1f} dB -> {a.saida}")


if __name__ == "__main__":
    main()
