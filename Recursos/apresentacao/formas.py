#!/usr/bin/env python3
"""Formas dos slides de um .pptx, para animar. Só biblioteca padrão.

  formas.py ler deck.pptx                      -> JSON {id do slide: {w, h, formas: [...]}}
  formas.py etapas deck.pptx pedidos.json saida.pptx
      pedidos: [[id do slide, [ids de formas a esconder]], ...]: um slide por pedido, sem essas formas
"""
import json, posixpath, re, sys, zipfile
import xml.etree.ElementTree as ET
sys.path[:0] = [posixpath.dirname(__file__) or "."]
from notas import A, P, R, rels

TIPOS = {"sp": "forma", "pic": "imagem", "cxnSp": "linha", "grpSp": "grupo", "graphicFrame": "quadro"}


def nome(e):
    return e.tag.rsplit("}", 1)[-1]


def paragrafos(e):
    return [t for t in ("".join(x.text or "" for x in p.iter(A + "t")).strip() for p in e.iter(A + "p")) if t]


def caixa(e):
    x = next((f for f in (e.find(P + "spPr/" + A + "xfrm"), e.find(P + "grpSpPr/" + A + "xfrm"), e.find(P + "xfrm")) if f is not None), None)
    if x is None or x.find(A + "off") is None or x.find(A + "ext") is None:
        return None
    o, t = x.find(A + "off"), x.find(A + "ext")
    return [int(o.get("x")), int(o.get("y")), int(t.get("cx")), int(t.get("cy")), x.get("flipH") == "1", x.get("flipV") == "1", int(x.get("rot", 0)) / 60000]


def herdada(z, parte, ph):
    """Lugar de uma caixa de texto do modelo que não diz o seu."""
    for t, a in rels(z, parte).values():
        if t in ("slideLayout", "slideMaster"):
            for sp in ET.fromstring(z.read(a)).iter(P + "sp"):
                q = sp.find(f"{P}nvSpPr/{P}nvPr/{P}ph")
                if q is not None and (q.get("idx", "0") == ph.get("idx", "0") if t == "slideLayout" else q.get("type", "obj") == ph.get("type", "obj")) and caixa(sp):
                    return caixa(sp)
            return herdada(z, a, ph)
    return None


def slides(z):
    pr = rels(z, "ppt/presentation.xml")
    return {int(s.get("id")): pr[s.get(R + "id")][1] for s in ET.fromstring(z.read("ppt/presentation.xml")).iter(P + "sldId")}


def dentro(e, m):
    """(elemento, caixa) das formas de uma árvore; um grupo grande abre-se nas suas partes."""
    for x in e:
        if nome(x) == "AlternateContent":
            x = next((c for c in x.iter() if nome(c) in TIPOS), x)
        if nome(x) not in TIPOS:
            continue
        c = caixa(x)
        if c:
            c[0], c[1], c[2], c[3] = m[0] + c[0] * m[2], m[1] + c[1] * m[3], c[2] * m[2], c[3] * m[3]
        if nome(x) == "grpSp" and c and not c[6] and not c[4] and not c[5] and c[2] * c[3] > 0.12 * m[4]:
            f = x.find(P + "grpSpPr/" + A + "xfrm"); o, t = f.find(A + "chOff"), f.find(A + "chExt")
            if o is not None and t is not None and int(t.get("cx")) and int(t.get("cy")):
                sx, sy = c[2] / int(t.get("cx")), c[3] / int(t.get("cy"))
                yield from dentro(x, (c[0] - int(o.get("x")) * sx, c[1] - int(o.get("y")) * sy, sx, sy, m[4]))
                continue
        yield x, c


def ler(z):
    raiz = ET.fromstring(z.read("ppt/presentation.xml")); tam = raiz.find(P + "sldSz"); W, H = int(tam.get("cx")), int(tam.get("cy")); r = {}
    for n, parte in slides(z).items():
        fs = []
        for e, c in dentro(ET.fromstring(z.read(parte)).find(P + "cSld/" + P + "spTree"), (0, 0, 1, 1, W * H)):
            nv = next(x for x in e.iter() if nome(x) == "cNvPr"); ph = e.find(f"{P}nvSpPr/{P}nvPr/{P}ph")
            c = c or (herdada(z, parte, ph) if ph is not None else None)
            if c is None or nv.get("hidden") == "1":
                continue
            if 45 < c[6] % 180 < 135:      # girada de lado: a caixa na tela troca de medidas
                c[0], c[1], c[2], c[3] = c[0] + (c[2] - c[3]) / 2, c[1] + (c[3] - c[2]) / 2, c[3], c[2]
            geo = e.find(P + "spPr/" + A + "prstGeom"); g = geo.get("prst") if geo is not None else ""
            ln = e.find(P + "spPr/" + A + "ln"); pontas = [x is not None and x.get("type", "none") != "none" for x in ((ln.find(A + "headEnd"), ln.find(A + "tailEnd")) if ln is not None else (None, None))]
            sp = e.find(P + "spPr")
            # véu: uma forma transparente sem texto por cima do conteúdo, para o apagar um pouco. Não é uma parte: fica sempre.
            v = sp.find(f"{A}solidFill/*/{A}alpha") if sp is not None else None
            if v is not None and int(v.get("val", 100000)) < 95000 and not paragrafos(e) and c[2] * c[3] > 0.04 * W * H:
                continue
            fs.append({"id": int(nv.get("id")), "tipo": "linha" if g in ("line", "straightConnector1") or nome(e) == "cxnSp" else TIPOS[nome(e)], "geo": g, "ph": ph.get("type", "obj") if ph is not None else "",
                       "x": c[0] / W, "y": c[1] / H, "w": c[2] / W, "h": c[3] / H, "fh": c[4], "fv": c[5], "rot": c[6], "pontas": pontas,
                       "cheia": sp is not None and any(sp.find(A + q) is not None for q in ("solidFill", "gradFill", "blipFill")) or (ln is not None and ln.find(A + "solidFill") is not None and g not in ("line", "")),
                       "texto": paragrafos(e)})
        r[n] = fs
    m = fixas(r)
    return [{"id": k, "oculto": ET.fromstring(z.read(p)).get("show") == "0", **blocos(r[k], m)} for k, p in slides(z).items()]


def chave(f):
    return (f["tipo"], *(round(f[k], 2) for k in "xywh"))


def fixas(r):
    """Formas que se repetem no mesmo lugar em muitos slides: são o modelo, não o conteúdo."""
    c = {}
    for fs in r.values():
        for k in {chave(f) for f in fs}:
            c[k] = c.get(k, 0) + 1
    return {k for k, n in c.items() if n >= max(4, 0.3 * len(r))}


def contem(a, b, folga=0.006):
    return a["x"] - folga <= b["x"] and a["y"] - folga <= b["y"] and a["x"] + a["w"] + folga >= b["x"] + b["w"] and a["y"] + a["h"] + folga >= b["y"] + b["h"]


def uniao(fs):
    x, y = min(f["x"] for f in fs), min(f["y"] for f in fs)
    return {"x": x, "y": y, "w": max(f["x"] + f["w"] for f in fs) - x, "h": max(f["y"] + f["h"] for f in fs) - y}


def blocos(fs, modelo):
    """Junta as formas em blocos (caixa + ícone + texto) e separa as setas."""
    livres, setas = [], []
    for f in fs:
        area = f["w"] * f["h"]; meio = f["y"] + f["h"] / 2
        if chave(f) in modelo or f["ph"] in ("title", "ctrTitle", "sldNum", "dt", "ftr") or area > 0.8 or meio > 0.95 or (meio > 0.9 and f["h"] < 0.06) or f["x"] + f["w"] / 2 > 0.965 or (f["texto"] and meio < 0.165 and f["h"] < 0.2):
            continue
        if f["tipo"] != "linha" and not f["texto"] and min(f["w"] * 16 / 9, f["h"]) < 0.008:
            continue        # filete de enfeite: fica sempre
        if f["tipo"] == "linha" or "Arrow" in f["geo"] and area < 0.03 and not f["texto"]:
            setas.append(f)
        else:
            livres.append(f)
    livres.sort(key=lambda f: -f["w"] * f["h"])
    # cada forma no menor recipiente que a contém
    pai = {}
    for i, f in enumerate(livres):
        c = [j for j in range(i) if contem(livres[j], f) ]
        if c:
            pai[i] = min(c, key=lambda j: livres[j]["w"] * livres[j]["h"])
    filhos = {}
    for i, j in pai.items():
        filhos.setdefault(j, []).append(i)

    def cartao(i):
        """Caixa com conteúdo próprio, que merece entrar sozinha."""
        f = livres[i]
        return f["w"] * f["h"] > 0.006 and (f["cheia"] and (bool(filhos.get(i)) or bool(f["texto"])) or f["tipo"] in ("imagem", "quadro", "grupo") and f["w"] * f["h"] > 0.03)

    grupos, dono = [], {}

    def junta(i, g):
        grupos[g]["f"].append(i); dono[i] = g
        cs = [c for c in filhos.get(i, []) if cartao(c)]
        separa = len(cs) >= 2
        for c in filhos.get(i, []):
            if separa and c in cs:
                grupos.append({"f": [], "pai": g}); junta(c, len(grupos) - 1)
            else:
                junta(c, g)

    for i in range(len(livres)):
        if i not in pai:
            grupos.append({"f": [], "pai": None}); junta(i, len(grupos) - 1)
    # soltos empilhados na mesma coluna (ponto, ano e texto de uma linha do tempo) andam juntos
    def cheio(q):
        return any(cartao(i) for i in grupos[q]["f"])      # caixa cheia ou figura grande: cada uma entra sozinha

    def tem_texto(q):
        return any(livres[i]["texto"] for i in grupos[q]["f"])

    def custo(a, b, deitado):
        """Quão bem dois grupos soltos combinam; None = não são do mesmo bloco."""
        if not grupos[a]["f"] or not grupos[b]["f"] or grupos[a]["pai"] != grupos[b]["pai"] or cheio(a) and cheio(b):
            return None
        ua, ub = uniao([livres[i] for i in grupos[a]["f"]]), uniao([livres[i] for i in grupos[b]["f"]])
        peq = min(ua["w"] * ua["h"], ub["w"] * ub["h"]) < 0.012
        if deitado:      # ícone ao lado do seu texto
            sob = min(ua["y"] + ua["h"], ub["y"] + ub["h"]) - max(ua["y"], ub["y"]); vao = max(ua["x"], ub["x"]) - min(ua["x"] + ua["w"], ub["x"] + ub["w"])
            ok = peq and tem_texto(a) != tem_texto(b) and sob > 0.6 * min(ua["h"], ub["h"]) and vao < 0.04
            return max(0, vao) if ok else None
        ponto = any(not livres[i]["texto"] and livres[i]["w"] < 0.03 for q in (a, b) for i in grupos[q]["f"])
        sob = min(ua["x"] + ua["w"], ub["x"] + ub["w"]) - max(ua["x"], ub["x"]); vao = max(ua["y"], ub["y"]) - min(ua["y"] + ua["h"], ub["y"] + ub["h"])
        larg = min(ua["w"], ub["w"]) / max(ua["w"], ub["w"], 1e-6)
        desvio = min(abs(ua["x"] - ub["x"]), abs(ua["x"] + ua["w"] / 2 - ub["x"] - ub["w"] / 2))
        ok = sob > 0.6 * min(ua["w"], ub["w"]) and vao < (0.075 if ponto else 0.035) and (larg > 0.45 or peq) and ua["w"] < 0.5 and ub["w"] < 0.5 and desvio < 0.05
        return max(0, vao) + 3 * desvio if ok else None

    for deitado in (False, True):
        while True:
            c = [(k, a, b) for a in range(len(grupos)) for b in range(a + 1, len(grupos)) if (k := custo(a, b, deitado)) is not None]
            if not c:
                break
            _, a, b = min(c)
            grupos[a]["f"] += grupos[b]["f"]; grupos[b]["f"] = []
            for g in grupos:
                if g["pai"] == b:
                    g["pai"] = a
    bs, novo = [], {}
    for g, x in enumerate(grupos):
        if x["f"]:
            novo[g] = len(bs); f = [livres[i] for i in sorted(x["f"], key=lambda i: (round(livres[i]["y"], 2), livres[i]["x"]))]
            pt = [q for q in f if not q["texto"] and q["w"] < 0.03 and q["h"] < 0.05 and q["tipo"] == "forma"]
            bs.append({"ponto": [pt[0]["x"] + pt[0]["w"] / 2, pt[0]["y"] + pt[0]["h"] / 2] if len(pt) == 1 else None, "ids": [q["id"] for q in f], "pai": x["pai"], "tipo": f[0]["tipo"] if len(f) == 1 else "bloco", "texto": " / ".join(t for q in f for t in q["texto"]), **uniao(f)})
    for b in bs:
        b["pai"] = novo.get(b["pai"])
    ordem = sorted(range(len(bs)), key=lambda i: (round(bs[i]["y"] * 8), bs[i]["x"])); para = {v: k for k, v in enumerate(ordem)}
    bs = [bs[i] for i in ordem]
    for b in bs:
        b["pai"] = para.get(b["pai"])

    def perto(x, y, fora=None):
        def d(b):
            dx, dy = max(b["x"] - x, 0, x - b["x"] - b["w"]), max(b["y"] - y, 0, y - b["y"] - b["h"])
            return ((dx * 16 / 9) ** 2 + dy ** 2) ** 0.5
        c = [(d(b), b["w"] * b["h"], i) for i, b in enumerate(bs) if i != fora]
        c = [q for q in c if q[0] < 0.07]
        return min(c)[2] if c else None

    ss = []
    for f in setas:
        # traço dentro de um bloco (parte de um ícone ou desenho): vai com ele
        d = [i for i, b in enumerate(bs) if contem(b, f, 0.004)]
        if d and f["tipo"] == "linha":
            bs[min(d, key=lambda i: bs[i]["w"] * bs[i]["h"])]["ids"].append(f["id"]); continue
        x0, y0, x1, y1 = f["x"], f["y"], f["x"] + f["w"], f["y"] + f["h"]
        if "Arrow" in f["geo"] and f["tipo"] != "linha":
            g = f["geo"]; mx, my = (x0 + x1) / 2, (y0 + y1) / 2
            a, b = ((x0, my), (x1, my)) if f["w"] * 16 / 9 >= f["h"] else ((mx, y0), (mx, y1))
            if g.startswith(("left", "up")) != (f["fh"] or f["fv"] or 135 < f["rot"] % 360 < 225): a, b = b, a
            seta = True
        else:
            a, b = (x1 if f["fh"] else x0, y1 if f["fv"] else y0), (x0 if f["fh"] else x1, y0 if f["fv"] else y1)
            if 135 < f["rot"] % 360 < 225: a, b = b, a
            if f["pontas"][0] and not f["pontas"][1]: a, b = b, a
            seta = any(f["pontas"])
        de = perto(*a); para_ = perto(*b, fora=de)
        ss.append({"id": f["id"], "de": de, "para": para_, "seta": seta, "pontos": [a, b], "cotovelo": f["geo"].startswith("bentConnector")})
    return {"blocos": bs, "setas": ss}


def etapas(z, pedidos, saida):
    pres, rel, tipos = (z.read(n).decode() for n in ("ppt/presentation.xml", "ppt/_rels/presentation.xml.rels", "[Content_Types].xml"))
    onde = slides(z); novos, lista, rr, ct = {}, "", "", ""
    for k, (n, esconder) in enumerate(pedidos):
        xml = z.read(onde[n]).decode()
        for p, u in re.findall(r'xmlns:(\w+)="([^"]+)"', xml):
            if not re.match(r"ns\d+$", p):
                ET.register_namespace(p, u)
        raiz = ET.fromstring(xml)

        def tira(arv):
            for e in list(arv):
                if nome(e) not in (*TIPOS, "AlternateContent"):
                    continue
                nv = next((x for x in e.iter() if nome(x) == "cNvPr"), None)
                if nv is not None and int(nv.get("id")) in esconder:
                    arv.remove(e)
                elif nome(e) == "grpSp":
                    tira(e)
        tira(raiz.find(P + "cSld/" + P + "spTree"))
        raiz.attrib.pop("show", None)
        # o número do slide mudaria de página para página: fica o que está escrito
        for r in raiz.iter(A + "fld"):
            r.tag = A + "r"; r.attrib.clear()
            for x in r.findall(A + "pPr"):
                r.remove(x)
        d, b = posixpath.split(onde[n]); f = f"{d}/etapa{k}.xml"
        # prefixos citados em mc:Ignorable têm de estar declarados
        for i in [a for a in raiz.attrib if a.endswith("}Ignorable")]:
            raiz.attrib.pop(i)
        novos[f] = ET.tostring(raiz, encoding="UTF-8", xml_declaration=True)
        if f"{d}/_rels/{b}.rels" in z.namelist():
            novos[f"{d}/_rels/etapa{k}.xml.rels"] = z.read(f"{d}/_rels/{b}.rels")
        lista += f'<p:sldId id="{100000 + k}" r:id="rIdEtapa{k}"/>'
        rr += f'<Relationship Id="rIdEtapa{k}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/etapa{k}.xml"/>'
        ct += f'<Override PartName="/{f}" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>'
    pres = re.sub(r"<p:sldIdLst>.*?</p:sldIdLst>", f"<p:sldIdLst>{lista}</p:sldIdLst>", pres, flags=re.S)
    pres = re.sub(r"<p:extLst>.*?</p:extLst>\s*(?=</p:presentation>)", "", pres, flags=re.S)
    novos["ppt/presentation.xml"] = pres.encode(); novos["ppt/_rels/presentation.xml.rels"] = rel.replace("</Relationships>", rr + "</Relationships>").encode()
    novos["[Content_Types].xml"] = tipos.replace("</Types>", ct + "</Types>").encode()
    with zipfile.ZipFile(saida, "w", zipfile.ZIP_STORED) as o:
        for n in z.namelist():
            if n not in novos:
                o.writestr(n, z.read(n))
        for n, b in novos.items():
            o.writestr(n, b)


if __name__ == "__main__":
    with zipfile.ZipFile(sys.argv[2]) as z:
        if sys.argv[1] == "ler":
            print(json.dumps(ler(z), ensure_ascii=False))
        else:
            etapas(z, json.load(open(sys.argv[3])), sys.argv[4])
