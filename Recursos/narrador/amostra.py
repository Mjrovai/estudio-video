#!/usr/bin/env python3
"""Prepara a amostra de uma voz: mono, 24 kHz, sem silêncio nas pontas; mede e escreve o que ouviu.

Uso: amostra.py gravação saída.wav língua       Resposta: uma linha "@@{json}" (dur, ruido, pico, ouvi) ou "@@{erro}".
"""
import json, os, subprocess as sp, sys

os.environ["HF_HUB_OFFLINE"] = "1"
import numpy as np
import soundfile as sf
from comum import ler, piso
from narrador import OUVIR, PY_OUVIR, SR, aparar

LIMITE = 20.0      # a voz sai melhor com uma amostra curta


def main():
    entra, sai, lingua = sys.argv[1:4]
    x = aparar(ler(entra, SR))
    pico = float(np.abs(x).max())
    if pico < 0.01:
        raise ValueError("quase não há som nesta gravação. Confira o microfone")
    dur = len(x) / SR
    if dur < 4:
        raise ValueError("a gravação é curta demais: são precisos pelo menos 4 segundos de fala")
    if dur > LIMITE:
        raise ValueError(f"a gravação tem {dur:.0f} segundos. Use um trecho de até {LIMITE:.0f}, só com a voz da pessoa")
    sf.write(sai, x * (0.7 / pico), SR, subtype="PCM_16")
    r = sp.run([str(PY_OUVIR), "-c", OUVIR, lingua, sai], capture_output=True, text=True)
    if "@@" not in r.stdout:
        raise RuntimeError("o Whisper não respondeu: " + (r.stderr.strip().splitlines() or ["?"])[-1])
    ws = json.loads(r.stdout.split("@@")[1])[sai]
    return {"dur": dur, "ruido": piso(x), "pico": pico, "ouvi": " ".join(w[0] for w in ws)}


if __name__ == "__main__":
    try:
        print("@@" + json.dumps(main(), ensure_ascii=False))
    except Exception as e:
        print("@@" + json.dumps({"erro": str(e) or type(e).__name__}, ensure_ascii=False))
