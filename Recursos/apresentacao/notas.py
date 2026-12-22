#!/usr/bin/env python3
"""Lê a ordem dos slides, os títulos e as notas de um .pptx. Só biblioteca padrão. Saída: JSON."""
import json, posixpath, re, sys, zipfile
import xml.etree.ElementTree as ET
A = "{http://schemas.openxmlformats.org/drawingml/2006/main}"
P = "{http://schemas.openxmlformats.org/presentationml/2006/main}"
R = "{http://schemas.openxmlformats.org/officeDocument/2006/relationships}"


def rels(z, parte):
    d, n = posixpath.split(parte)
    f = f"{d}/_rels/{n}.rels"
    if f not in z.namelist():
        return {}
    return {r.get("Id"): (r.get("Type").rsplit("/", 1)[-1], posixpath.normpath(posixpath.join(d, r.get("Target"))) if not r.get("Target").startswith("/") else r.get("Target")[1:])
            for r in ET.fromstring(z.read(f)) if r.get("TargetMode") != "External"}


def texto(z, parte, tipos):
    """Texto das caixas dos tipos dados (título, corpo das notas), um parágrafo por linha."""
    linhas = []
    for sp in ET.fromstring(z.read(parte)).iter(P + "sp"):
        ph = sp.find(f"{P}nvSpPr/{P}nvPr/{P}ph")
        if ph is None or ph.get("type", "obj") not in tipos or sp.find(P + "txBody") is None:
            continue
        for p in sp.find(P + "txBody").iter(A + "p"):
            t = "".join("\n" if e.tag == A + "br" else (e.findtext(A + "t") or "") for e in p if e.tag in (A + "r", A + "br", A + "fld"))
            linhas += [re.sub(r"[ \t\xa0]+", " ", x).strip() for x in re.split(r"[\n\v]", t)]
    return "\n".join(x for x in linhas if x)


def main():
    with zipfile.ZipFile(sys.argv[1]) as z:
        pr = rels(z, "ppt/presentation.xml"); r = []
        for s in ET.fromstring(z.read("ppt/presentation.xml")).iter(P + "sldId"):
            parte = pr[s.get(R + "id")][1]
            notas = next((a for t, a in rels(z, parte).values() if t == "notesSlide"), None)
            r.append({"id": int(s.get("id")), "titulo": texto(z, parte, ("title", "ctrTitle")).replace("\n", " "), "oculto": ET.fromstring(z.read(parte)).get("show") == "0",
                      "texto": " ".join(e.text or "" for e in ET.fromstring(z.read(parte)).iter(A + "t"))[:2000],
                      "notas": texto(z, notas, ("body",)) if notas else ""})
    print(json.dumps(r, ensure_ascii=False))


if __name__ == "__main__":
    main()
