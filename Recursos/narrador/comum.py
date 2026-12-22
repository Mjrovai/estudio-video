"""Funções comuns: medição de volume, espectro e tom. Roda no venv do OmniVoice."""
import re
import subprocess as sp
import warnings
from pathlib import Path

import numpy as np

warnings.filterwarnings("ignore")
SKILL = Path(__file__).resolve().parent.parent
VOZES = SKILL / "voices"
SR = 48000
PY_WHISPER = Path.home() / ".venvs/mjrobot-video/bin/python"
BANDAS = {"graves": (80, 300), "medios": (300, 1000), "fala": (1000, 3000),
          "clareza": (3000, 6000), "brilho": (6000, 12000)}


def ff(*a):
    sp.run(["ffmpeg", "-v", "error", "-y", *map(str, a)], check=True)


def ler(f, sr=24000):
    """Mono em float, pelo ffmpeg (serve para wav, mp4, mkv...)."""
    r = sp.run(["ffmpeg", "-v", "error", "-i", str(f), "-vn", "-ac", "1", "-ar", str(sr),
                "-f", "f32le", "-"], capture_output=True, check=True)
    x = np.frombuffer(r.stdout, dtype=np.float32)
    if not len(x):
        raise SystemExit(f"ERRO: {f} não tem áudio")
    return x


def volume(f):
    """(LUFS, pico em dBFS) como se ouve: mono conta como dois canais iguais (dualmono)."""
    e = sp.run(["ffmpeg", "-hide_banner", "-nostats", "-i", str(f), "-vn", "-af",
                "ebur128=peak=true:dualmono=true", "-f", "null", "-"],
               capture_output=True, text=True).stderr.split("Summary")[-1]
    return float(re.search(r"I:\s+(\S+)", e)[1]), float(re.search(r"Peak:\s+(\S+)", e)[1])


def espectro(x, sr=24000):
    """Energia por banda (dB relativos ao total), só nos trechos com voz."""
    n, h = 2048, 512
    if len(x) < n:
        x = np.pad(x, (0, n - len(x)))
    q = np.lib.stride_tricks.sliding_window_view(x, n)[::h]
    rms = 20 * np.log10(np.sqrt((q ** 2).mean(1)) + 1e-9)
    q = q[rms > np.percentile(rms, 95) - 20]
    P = sum((np.abs(np.fft.rfft(b * np.hanning(n), axis=1)) ** 2).sum(0)
            for b in np.array_split(q, max(1, len(q) // 500)))
    F = np.fft.rfftfreq(n, 1 / sr)
    return {k: float(10 * np.log10(P[(F >= a) & (F < b)].sum() / P.sum() + 1e-12))
            for k, (a, b) in BANDAS.items()}


def piso(x, sr=24000):
    """Ruído nas pausas, em dB abaixo da voz. Ignora o silêncio digital, que esconderia o chiado."""
    h = sr // 50
    r = 20 * np.log10(np.sqrt((x[: len(x) // h * h].reshape(-1, h) ** 2).mean(1)) + 1e-9)
    r = r - np.percentile(r, 90)
    r = r[r > -100]
    return float(np.percentile(r, 5)) if len(r) else -100.0


def tom(x, sr=24000):
    import librosa
    f0, v, _ = librosa.pyin(x[: sr * 60], fmin=60, fmax=400, sr=sr, frame_length=2048)
    return float(np.median(f0[v])) if v.any() else 0.0


def medir(f, com_tom=True):
    x = ler(f)
    v, p = volume(f)
    return {"arquivo": str(f), "dur": len(x) / 24000, "lufs": v, "pico": p, **espectro(x),
            "piso": piso(x), "tom": tom(x) if com_tom else 0.0}
