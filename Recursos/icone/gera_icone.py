"""Desenha o ícone do Video Editor Studio (linha do tempo com o cursor) e grava Estudio.icns ao lado deste arquivo."""
import subprocess, tempfile
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter
S = 4; N = 1024 * S
aqui = Path(__file__).parent
def r(d, x0, y0, x1, y1, raio, cor): d.rounded_rectangle([v * S for v in (x0, y0, x1, y1)], raio * S, fill=cor)
# grade da Apple: quadrado de 824 px, com margem de 100
masc = Image.new("L", (N, N), 0); r(ImageDraw.Draw(masc), 100, 100, 924, 924, 185, 255)
fundo = Image.new("RGB", (1, 256))
for y in range(256):
    t = y / 255; fundo.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip((24, 86, 148), (8, 32, 66))))
fundo = fundo.resize((N, N), Image.BICUBIC).convert("RGBA")
d = ImageDraw.Draw(fundo)
AZUL, LARANJA, CLARO, VERDE = (96, 176, 240, 255), (244, 146, 40, 255), (236, 243, 250, 255), (92, 200, 160, 255)
for y, blocos in ((290, [(180, 470, CLARO), (490, 844, AZUL)]), (450, [(180, 610, LARANJA), (630, 844, CLARO)]), (610, [(260, 760, VERDE)])):
    for a, b, c in blocos: r(d, a, y, b, y + 124, 26, c)
# cursor
r(d, 543, 230, 561, 800, 9, (255, 255, 255, 255))
d.polygon([(v[0] * S, v[1] * S) for v in ((500, 196), (604, 196), (604, 244), (552, 296), (500, 244))], fill=(255, 255, 255, 255))
im = Image.new("RGBA", (N, N), (0, 0, 0, 0))
sombra = Image.new("RGBA", (N, N), (0, 0, 0, 0)); sombra.paste((0, 0, 0, 90), (0, 10 * S), masc)
im = Image.alpha_composite(im, sombra.filter(ImageFilter.GaussianBlur(12 * S))); im.paste(fundo, (0, 0), masc)
im = im.resize((1024, 1024), Image.LANCZOS)
im.save(aqui / "Estudio.png")
with tempfile.TemporaryDirectory() as t:
    c = Path(t) / "Estudio.iconset"; c.mkdir()
    for n in (16, 32, 128, 256, 512):
        im.resize((n, n), Image.LANCZOS).save(c / f"icon_{n}x{n}.png"); im.resize((2 * n, 2 * n), Image.LANCZOS).save(c / f"icon_{n}x{n}@2x.png")
    subprocess.run(["iconutil", "-c", "icns", str(c), "-o", str(aqui / "Estudio.icns")], check=True)
