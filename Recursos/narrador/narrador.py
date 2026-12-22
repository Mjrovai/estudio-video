#!/usr/bin/env python3
"""Transforma texto em voz para o Estúdio, com o OmniVoice deste Mac. Nada sai para a internet.

Fica aberto lendo pedidos (um JSON por linha na entrada) para carregar o modelo uma vez só; sai sozinho
quando a entrada fecha ou depois de um tempo parado. Respostas: linhas que começam com "@@".

Pedido: {"saida": pasta, "lingua": "pt", "voz": {"ref": caminho sem extensão, "instruct": "", "passos": 32, "perfil": "narracao"},
         "tomadas": 3, "trocas": {"IA": "iá"}, "itens": [{"id": "x", "texto": "..."}]}
Cada item vira <saida>/<id>.wav (48 kHz) e a lista de palavras do texto com os tempos.
"""
import difflib, json, os, re, select, subprocess as sp, sys, tempfile, unicodedata
from pathlib import Path

os.environ["HF_HUB_OFFLINE"] = "1"
AQUI = Path(__file__).resolve().parent
sys.path.insert(0, str(AQUI))
import numpy as np
from comum import piso
from numeros import numeros

SR = 24000
PARADO = 120          # segundos sem pedido até sair e liberar a memória
PY_OUVIR = Path.home() / "miniconda3/bin/python"
OUVIR = """
import sys, json, mlx_whisper
r = {}
for f in sys.argv[2:]:
    x = mlx_whisper.transcribe(f, path_or_hf_repo="mlx-community/whisper-large-v3-turbo", language=sys.argv[1], word_timestamps=True, condition_on_previous_text=False)
    r[f] = [[w["word"].strip(), float(w["start"]), float(w["end"])] for s in x["segments"] for w in s.get("words", [])]
print("@@" + json.dumps(r))
"""


def diz(**k):
    print("@@" + json.dumps(k, ensure_ascii=False), flush=True)


def limpa(t):
    t = unicodedata.normalize("NFD", t.lower())
    return "".join(c for c in t if unicodedata.category(c) != "Mn")


def norm(t, lg):
    return numeros(re.findall(r"[a-z0-9]+", limpa(t)), lg)


def frases_de(t):
    """[(frase, pausa depois)]: uma tomada por frase; linha nova é pausa maior."""
    r = []
    for linha in [x.strip() for x in t.split("\n") if x.strip()]:
        fs = [f.strip() for f in re.split(r"(?<=[.?!…])\s+(?=[^a-z])", linha) if re.search(r"\w", f)]
        for f in fs:
            while len(f) > 260:      # comprida demais para uma tomada boa: divide numa vírgula perto do meio
                c = [m.end() for m in re.finditer(r"[,;:]\s", f)]
                if not c:
                    break
                k = min(c, key=lambda p: abs(p - min(len(f) / 2, 200)))
                r.append((f[:k].strip(), 0.12)); f = f[k:].strip()
            r.append((f, 0.5 if f.endswith("?") else 0.32))
        if r:
            r[-1] = (r[-1][0], 0.7)
    return r


def trocar(t, trocas):
    for a, b in sorted(trocas.items(), key=lambda x: -len(x[0])):
        if a.strip():
            t = re.sub(r"(?<!\w)" + re.escape(a) + r"(?!\w)", lambda _: b, t)
    return t


def aparar(x):
    """Tira o silêncio das pontas, deixando uma folga curta."""
    h = SR // 100
    n = len(x) // h
    if n < 5:
        return x
    r = np.sqrt((x[:n * h].reshape(-1, h) ** 2).mean(1))
    v = np.nonzero(r > max(0.0018, np.percentile(r, 95) * 0.02))[0]
    if not len(v):
        return x
    y = x[max(0, v[0] - 8) * h:min(n, v[-1] + 16) * h].copy()
    k = min(len(y) // 2, SR // 100)
    y[:k] *= np.linspace(0, 1, k); y[-k:] *= np.linspace(1, 0, k)
    return y


def parecido(refs, ws, lg):
    o = norm(" ".join(w[0] for w in ws), lg)
    junto = "".join(o)
    r = 0
    for t in refs:
        a = norm(t, lg)
        # também sem espaços: "MJ Robot" e "MJRoBot" são a mesma coisa
        r = max(r, difflib.SequenceMatcher(None, a, o).ratio(), difflib.SequenceMatcher(None, "".join(a), junto).ratio())
    return r


def nota(sim, ws, dur, fala):
    """Como no simulator-video: fidelidade menos pausas longas, palavras esticadas e ritmo estranho."""
    buraco = max([b[1] - a[2] for a, b in zip(ws, ws[1:])] or [0])
    longa = max([(e - s) / max(3, len(w.strip(".,;:!?"))) for w, s, e in ws] or [1])
    return sim * 15 - max(0, buraco - 0.55) * 6 - max(0, longa - 0.16) * 25 - abs(len(fala) / max(dur, .1) - 15) * 0.15


def tempos(texto, ws, dur, lg):
    """Dá tempo às palavras do TEXTO ESCRITO, casando-as com as que o Whisper ouviu; as que não casam são repartidas pelas letras."""
    ps = texto.split()
    a = ["".join(re.findall(r"[a-z0-9]+", limpa(p))) for p in ps]
    b = ["".join(re.findall(r"[a-z0-9]+", limpa(w[0]))) for w in ws]
    t = [None] * len(ps)
    for i, j, n in difflib.SequenceMatcher(None, a, b, autojunk=False).get_matching_blocks():
        for k in range(n):
            if a[i + k]:
                t[i + k] = [ws[j + k][1], ws[j + k][2]]
    ini, fim = (ws[0][1], ws[-1][2]) if ws else (0.05, dur - 0.1)
    i = 0
    while i < len(ps):
        if t[i]:
            i += 1; continue
        j = i
        while j < len(ps) and not t[j]:
            j += 1
        p = t[i - 1][1] if i else ini
        q = max(p, t[j][0] if j < len(ps) else fim)
        L = [len(x) + 1 for x in ps[i:j]]; s = sum(L); c = p
        for k in range(i, j):
            d = (q - p) * L[k - i] / s; t[k] = [c, c + d]; c += d
        i = j
    r, antes = [], 0.0
    for p, (x, y) in zip(ps, t):
        x = min(max(x, antes), dur); y = min(max(y, x), dur); antes = y; r.append([p, x, y])
    return r


class Motor:
    m = None

    def fazer(self, ped):
        import torch, soundfile as sf
        if self.m is None:
            diz(etapa="abrindo a voz", p=0.02)
            from omnivoice import OmniVoice
            Motor.m = OmniVoice.from_pretrained("k2-fsa/OmniVoice", device_map="mps", dtype=torch.float16)
        lg, v, nt = ped["lingua"], ped["voz"], ped.get("tomadas", 3)
        ref = os.path.expanduser(v["ref"]); ref_txt = Path(ref + ".txt").read_text(encoding="utf-8").strip()
        saida = Path(ped["saida"]); saida.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix="estudio-voz-") as tmp:
            tmp = Path(tmp); (tmp / "cru").mkdir(); feitas = {}; planos = []
            for i, it in enumerate(ped["itens"]):
                fs = [(f, trocar(f, ped.get("trocas", {})), p) for f, p in frases_de(it["texto"])]
                if not fs:
                    raise ValueError("um dos textos está vazio")
                planos.append(fs)
            total = sum(len(f) for f in planos) * nt; n = 0
            for i, fs in enumerate(planos):
                for k, (_, fala, _) in enumerate(fs):
                    for t in range(nt):
                        torch.manual_seed(1000 * k + t + 1 + ped.get("semente", 0))
                        kw = {"instruct": v["instruct"]} if v.get("instruct") else {}
                        x = self.m.generate(text=fala, language=lg, ref_audio=ref + ".wav", ref_text=ref_txt, num_step=v.get("passos", 32), **kw)[0]
                        x = aparar(np.asarray(x, dtype=np.float32).reshape(-1)); f = tmp / f"{i}_{k}_{t}.wav"; sf.write(f, x, SR)
                        feitas[i, k, t] = (f, x); n += 1
                        diz(etapa="gravando a voz", p=0.05 + 0.75 * n / total)
            diz(etapa="conferindo o que foi dito", p=0.82)
            amb = dict(os.environ, HF_HUB_OFFLINE="1"); amb.pop("PYTHONPATH", None)
            r = sp.run([str(PY_OUVIR), "-c", OUVIR, lg, *[str(f) for f, _ in feitas.values()]], capture_output=True, text=True, env=amb)
            if "@@" not in r.stdout:
                raise RuntimeError("o Whisper não respondeu: " + (r.stderr.strip().splitlines() or ["?"])[-1])
            ouviu = json.loads(r.stdout.split("@@")[1]); res = []; crus = []
            for i, (it, fs) in enumerate(zip(ped["itens"], planos)):
                partes, pal, t0, duvidas = [], [], 0.0, []
                for k, (escrita, fala, pausa) in enumerate(fs):
                    ops = []
                    for t in range(nt):
                        f, x = feitas[i, k, t]; ws = ouviu[str(f)]; sim = parecido([escrita, fala], ws, lg)
                        ops.append((nota(sim, ws, len(x) / SR, fala) - max(0, piso(x) + 38) * 0.15, sim, ws, x))   # evita tomada com chiado
                    _, sim, ws, x = max(ops, key=lambda o: o[0]); d = len(x) / SR
                    if sim < 0.8:
                        duvidas.append({"texto": escrita, "ouvi": " ".join(w[0] for w in ws)})
                    pal += [[p, a + t0, b + t0] for p, a, b in tempos(escrita, ws, d, lg)]
                    partes.append(x); t0 += d
                    if k < len(fs) - 1:
                        partes.append(np.zeros(int(pausa * SR), dtype=np.float32)); t0 += int(pausa * SR) / SR
                crus.append(partes)
                res.append({"id": it["id"], "arquivo": str(saida / f"{it['id']}.wav"), "duracao": t0, "palavras": pal, "duvidas": duvidas})
            diz(etapa="acertando o volume", p=0.95)
            # uma frase às vezes sai mais baixa que a outra: ganho simples (não muda o timbre) até a mediana
            forca = lambda x: 20 * np.log10(np.percentile(np.sqrt((x[:len(x) // 480 * 480].reshape(-1, 480) ** 2).mean(1)), 80) + 1e-9)
            alvo = np.median([forca(x) for p in crus for x in p if len(x) >= 4800 and x.any()])
            for it, p in zip(ped["itens"], crus):
                y = np.concatenate([x * 10 ** (np.clip(alvo - forca(x), -6, 6) / 20) if len(x) >= 4800 and x.any() else x for x in p])
                sf.write(tmp / "cru" / f"{it['id']}.wav", y * min(1, 0.98 / max(1e-6, np.abs(y).max())), SR, subtype="FLOAT")
            # todos juntos: mesmo filtro e um ganho só, para o volume não pular de uma fala para outra
            t = sp.run([sys.executable, str(AQUI / "tratar.py"), "--perfil", v.get("perfil", "narracao"), "--saida", str(saida),
                        *[str(tmp / "cru" / f"{it['id']}.wav") for it in ped["itens"]]], capture_output=True, text=True)
            if t.returncode:
                raise RuntimeError("tratamento do som: " + (t.stderr.strip().splitlines() or ["?"])[-1])
        return res


def main():
    m = Motor(); resto = b""
    while True:
        while b"\n" not in resto:
            if not select.select([0], [], [], PARADO)[0]:
                return
            d = os.read(0, 65536)
            if not d:
                return
            resto += d
        linha, resto = resto.split(b"\n", 1)
        try:
            diz(pronto=m.fazer(json.loads(linha)))
        except Exception as e:
            diz(erro=str(e) or type(e).__name__)


if __name__ == "__main__":
    main()
