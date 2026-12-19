"""Gera o ícone do app Nobreak (1024 x 1024, sem transparência), no estilo do ícone do Rede:
fundo azul escuro com brilho verde-azulado e o desenho em branco. Desenho original: torre de
nobreak com um visor (onda da rede) e um raio.
Uso (Linux/macOS, precisa de: pip install cairocffi):
    python3 ferramentas/icone.py
Grava App/Assets.xcassets/AppIcon.appiconset/icone.png
"""
import math
from pathlib import Path

import cairocffi as cairo

N = 1024
sup = cairo.ImageSurface(cairo.FORMAT_RGB24, N, N)
c = cairo.Context(sup)


def rgb(r, g, b):
    return r / 255, g / 255, b / 255


# fundo: diagonal azul-marinho -> azul, e um brilho verde-azulado no canto de baixo
g = cairo.LinearGradient(0, 0, N, N)
g.add_color_stop_rgb(0.0, *rgb(9, 20, 42))
g.add_color_stop_rgb(0.55, *rgb(28, 82, 200))
g.add_color_stop_rgb(1.0, *rgb(46, 120, 230))
c.set_source(g)
c.paint()
r = cairo.RadialGradient(N * 0.98, N * 1.02, 0, N * 0.98, N * 1.02, N * 0.62)
r.add_color_stop_rgba(0.0, *rgb(24, 196, 170), 0.95)
r.add_color_stop_rgba(1.0, *rgb(24, 196, 170), 0.0)
c.set_source(r)
c.paint()


def retangulo(x0, y0, x1, y1, raio):
    c.new_sub_path()
    c.arc(x1 - raio, y0 + raio, raio, -math.pi / 2, 0)
    c.arc(x1 - raio, y1 - raio, raio, 0, math.pi / 2)
    c.arc(x0 + raio, y1 - raio, raio, math.pi / 2, math.pi)
    c.arc(x0 + raio, y0 + raio, raio, math.pi, 3 * math.pi / 2)
    c.close_path()


BRANCO = rgb(246, 249, 253)

# torre do nobreak
retangulo(318, 176, 706, 848, 78)
c.set_source_rgb(*BRANCO)
c.fill()

# visor escuro com a onda da rede
retangulo(378, 244, 646, 400, 30)
c.set_source_rgb(*rgb(13, 32, 66))
c.fill()
c.set_line_width(15)
c.set_line_cap(cairo.LINE_CAP_ROUND)
c.set_line_join(cairo.LINE_JOIN_ROUND)
c.set_source_rgb(*rgb(45, 214, 190))
x0, x1, ym, amp = 414, 610, 322, 34
for i in range(0, 201):
    t = i / 200
    x = x0 + (x1 - x0) * t
    y = ym - amp * math.sin(t * 2 * math.pi * 1.5)
    (c.move_to if i == 0 else c.line_to)(x, y)
c.stroke()

# raio (no azul do fundo, como um recorte)
raio = [(548, 448), (420, 640), (500, 640), (462, 800), (610, 586), (526, 586), (590, 448)]
c.move_to(*raio[0])
for p in raio[1:]:
    c.line_to(*p)
c.close_path()
c.set_source_rgb(*rgb(28, 82, 200))
c.fill()

out = Path(__file__).resolve().parent.parent / "App/Assets.xcassets/AppIcon.appiconset/icone.png"
out.parent.mkdir(parents=True, exist_ok=True)
sup.write_to_png(str(out))
print("gravado:", out)
