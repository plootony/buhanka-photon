"""Рисует tools/textures/cabin_face.png — лицевые детали салона, которые видны крупно: шкалу щитка, горящие лампы,
магнитолу, значки клавиш, надписи корректора фар, ступицу руля.

    python3 tools/make_cabin_face.py            (нужны rsvg-convert и шрифт Liberation Sans)
    python3 tools/make_cabin_face.py felt       (ещё и tools/textures/felt.jpg: серый войлок из dirty_carpet.jpg, нужен ffmpeg)

Где что лежит — tools/face_map.py. Щиток, магнитола и ступица непрозрачные, у значков и ламп фон прозрачный:
они ложатся прямо на пластик и на шкалу. Размеры шкалы и значков сняты с фото 9.jpg и 12.jpg, миллиметры от оси стрелки.
Марок нет намеренно: на магнитоле только общие надписи, на ступице пустой овал.
"""
import math, os, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import face_map as M

TEX = os.path.join(os.path.dirname(os.path.abspath(__file__)), "textures")
OUT = os.path.join(TEX, "cabin_face.png")
GREEN, RED, AMBER, CYAN, WHITE = "#8cff8c", "#ff2f45", "#ffb21e", "#35e8c0", "#c9ccd0"
OFF = "#1b1b1d"                                             # погашенный значок на шкале: виден только вблизи, как на настоящей
FACE = "#0a0a0b"


def text(x, y, s, size, fill, squeeze=.88, weight="normal", anchor="middle"):
    """Надпись; y — середина прописных букв."""
    return ('<text transform="translate(%.3f %.3f) scale(%.3f 1)" font-family="Liberation Sans" font-weight="%s" font-size="%.3f" '
            'text-anchor="%s" fill="%s">%s</text>' % (x, y + size * .358, squeeze, weight, size, anchor, fill, s))


def path(d, col, w=0.0, fill="none"):
    return '<path d="%s" fill="%s" stroke="%s" stroke-width="%.3f" stroke-linecap="round" stroke-linejoin="round"/>' % (d, fill, col if w else "none", w)


def arc(r, a, b):
    """Дуга радиусом r вокруг нуля от угла a до b, градусы (0 — вправо, против часовой)."""
    p = [(r * math.cos(math.radians(q)), -r * math.sin(math.radians(q))) for q in (a, b)]
    return "M%.3f %.3f A%.3f %.3f 0 0 0 %.3f %.3f" % (*p[0], r, r, *p[1])


def icon(kind, c, thin=1.0):
    """Значок вокруг нуля, мм (y вниз); thin — во сколько раз тоньше линии габаритов."""
    if kind in ("brake", "park"):
        mark = path("M0 -1.5 V.35", c, .75) + '<circle cy="1.45" r=".42" fill="%s"/>' % c if kind == "brake" else text(0, 0, "P", 4.0, c, 1, "bold")
        return '<circle r="2.75" fill="none" stroke="%s" stroke-width=".55"/>' % c + mark + path(arc(4.1, 140, 220) + arc(4.1, -40, 40), c, .6)
    if kind == "engine":
        return path("M-2.9 -1.9 H-1.1 L-.6 -2.5 H1.5 L2.2 -1.6 H3.2 V-.7 H4.1 V2 H3.2 V1.2 L2.2 2.6 H-1.6 L-2.7 1.4 H-3.4 V-.9 H-2.9 Z", c, .62) + \
            path("M-4.4 -1 V1.6 M-1.2 -3.3 H1.6 M.2 -3.3 V-2.6", c, .62)
    if kind == "oil":
        return path("M-2.6 -.5 H1.5 L4.3 -1.6 L1.7 1.9 H-2.6 Z", c, .6) + path("M-2.6 .1 L-4.4 -.9 L-4 -1.7 L-2.4 -.6 M-1 -.7 V-1.7 M-2 -1.8 H0", c, .55) + \
            path("M4.7 -.2 C5.3 .7 5.2 1.2 4.7 1.2 C4.2 1.2 4.1 .7 4.7 -.2 Z", c, .1, c)
    if kind == "battery":
        return path("M-3.9 -1.9 H3.9 V2.7 H-3.9 Z M-2.9 -1.9 V-2.8 H-1.4 V-1.9 M1.4 -1.9 V-2.8 H2.9 V-1.9 M-2.7 .4 H-1.1 M1.1 .4 H2.7 M1.9 -.4 V1.2", c, .58)
    if kind == "side":
        half = path("M1.3 -1.9 C3 -1.9 3.4 -.9 3.4 0 C3.4 .9 3 1.9 1.3 1.9 C.7 .8 .7 -.8 1.3 -1.9 Z M4.2 -1.2 L5.9 -1.9 M4.3 0 H6 M4.2 1.2 L5.9 1.9", c, .55 * thin)
        return '<g transform="scale(.86)">%s<g transform="scale(-1 1)">%s</g></g>' % (half, half)
    if kind == "fuel":
        return path("M-2.6 3.6 V-3 Q-2.6 -3.6 -2 -3.6 H.5 Q1.1 -3.6 1.1 -3 V3.6 Z", c, .3, c) + path("M-1.7 -2.6 H.2 V-.6 H-1.7 Z", "none", 0, FACE) + \
            path("M1.2 .3 H1.8 Q2.2 .3 2.2 .9 V2.3 Q2.3 3 2.9 3 Q3.5 3 3.5 2.3 V-1.1 L1.9 -2.9", c, .55) + path("M-3.1 3.8 H1.6", c, .55)
    if kind == "temp":
        return path("M0 -3.7 V.7", c, 1.1) + '<circle cy="1.3" r="1.25" fill="%s"/>' % c + path("M.6 -3.1 H2.1 M.6 -1.8 H2.1 M.6 -.5 H2.1", c, .55) + \
            path("M-3.9 1.7 Q-3.1 .9 -2.3 1.7 M2.3 1.7 Q3.1 .9 3.9 1.7 M-3.9 3.3 Q-2.9 2.4 -1.95 3.3 T0 3.3 T1.95 3.3 T3.9 3.3", c, .55)
    if kind == "hazard":
        return path("M0 -3.4 L3.7 3 H-3.7 Z", c, .75) + path("M0 -.9 L1.45 1.6 H-1.45 Z", c, .55)
    if kind == "seat":                                         # сиденье в профиль, спинка справа; над подушкой три волнистые стрелки
        return path("M2 1.3 L2.7 -2.7 Q2.9 -3.4 3.5 -3.3 Q4.1 -3.2 4 -2.5 L3.1 2.3 Q2.9 3.1 2.1 3.1 H-3 Q-3.7 3.1 -3.7 2.4 Q-3.7 1.7 -3 1.7 H1.5 Q1.9 1.7 2 1.3 Z", c, .42) + "".join(
            path("M%.2f .8 q-.55 -.7 0 -1.4 t0 -1.5 m-.6 .55 l.6 -.75 l.6 .75" % q, c, .38) for q in (-2.8, -1.05, .7))
    if kind == "light":
        rays = "".join("M%.2f %.2f L%.2f %.2f" % (2.5 * math.cos(q), 2.5 * math.sin(q), 3.7 * math.cos(q), 3.7 * math.sin(q))
                       for q in (math.radians(a) for a in (0, 45, 90, 135, 180, 225, 315)))
        return path("M-.75 -1.6 A1.8 1.8 0 1 0 .75 -1.6 V-3 H-.75 Z " + rays, c, .42)
    if kind == "fog":
        return path("M-1.2 -2.7 C-3.6 -2.7 -4 -1.2 -4 0 C-4 1.2 -3.6 2.7 -1.2 2.7 C-.5 1.1 -.5 -1.1 -1.2 -2.7 Z", c, .62) + \
            path("M.6 -1.9 H3.9 M.6 0 H3.9 M.6 1.9 H3.9 M2.2 -3.1 Q3.1 -1.6 2.2 0 T2.2 3.1", c, .6)
    if kind == "fan":
        blades = "".join('<ellipse transform="translate(-2.1 0) rotate(%d) translate(0 -1.35)" rx=".72" ry="1.15" fill="%s"/>' % (a, c) for a in (45, 135, 225, 315))
        return blades + "".join(path("M.5 %.1f Q1.3 %.1f 2.1 %.1f T3.9 %.1f" % (q, q - .9, q, q), c, .5) for q in (-1.9, 0, 1.9))
    raise KeyError(kind)


def speedo():
    k = ['<rect width="1536" height="1208" fill="%s"/>' % FACE,
         '<g transform="translate(768 %.1f) scale(%s)">' % (604 - M.HUB_UP * M.MM, M.MM)]
    for v in range(0, 161, 5):
        a = math.radians(195 - 210 * v / 160)                 # 0 — слева под осью, 80 — вверху, 160 — справа под осью
        big = v % 20 == 0
        r0, r1 = 42.4 if big else 43.9, 49.4
        k.append(path("M%.3f %.3f L%.3f %.3f" % (r0 * math.cos(a), -r0 * math.sin(a), r1 * math.cos(a), -r1 * math.sin(a)), GREEN, 0).replace(
            'stroke="none" stroke-width="0.000" stroke-linecap="round"', 'stroke="%s" stroke-width="%s"' % (GREEN, .95 if big else .6)))
    for v, x, y in ((0, -39.2, -10.0), (20, -37.6, 7.1), (40, -30.6, 23.4), (60, -17.6, 33.4), (80, 0, 38.0),
                    (100, 16.4, 33.0), (120, 27.6, 23.0), (140, 33.2, 6.6), (160, 31.6, -11.3)):
        k.append(text(x, -y, str(v), 7.2, GREEN))
    k.append(text(0, -31.4, "km/h", 4.3, GREEN))
    for kind, x, y in M.LAMPS.values():
        k.append('<g transform="translate(%.2f %.2f)">%s</g>' % (x, -y, icon(kind, OFF)))
    x, y, w, h = M.SCREEN                                      # рамка экрана
    k.append('<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" rx=".8" fill="#050505" stroke="#161617" stroke-width=".4"/>' % (x - w / 2 - .7, -y - h / 2 - .7, w + 1.4, h + 1.4))
    return "".join(k) + "</g>"


def poly(p, fill, edge="none", w=0.0):
    return path("M" + " L".join("%.2f %.2f" % q for q in p) + " Z", edge, w, fill)


def radio():
    """Точки — как на вырезке 9.jpg, увеличенной вдвое (690 × 205 — вся лицевая часть). Круг слева (73, 125), радиус 67 — под ручкой."""
    k = ['<g transform="scale(%.5f)"><rect width="690" height="205" rx="9" fill="#050506"/>' % (1536 / 690)]
    k.append(path("M20 3 H670 Q679 3 681 12 Q692 102 681 193 Q679 202 670 202 H20 Q11 202 9 193 Q-2 102 9 12 Q11 3 20 3 Z", "#3c3d43", 1.4, "url(#glass)"))
    k.append('<rect x="16" y="10" width="658" height="17" rx="3" fill="#010101"/>' + path("M18 28 H672", "#5d5f66", 1.1) + path("M16 39 H48", "#6d6f76", 1.2))      # щель диска
    # клавиши-крылья: верхняя, SRC и нижняя сходятся остриём вправо
    k.append(poly(((96, 57), (178, 59), (230, 83), (242, 122), (230, 161), (178, 185), (96, 187)), "#070708"))
    for m in ("", ' transform="translate(0 244) scale(1 -1)"'):
        k.append("<g%s>" % m + poly(((112, 66), (176, 66), (229, 86), (236, 114), (220, 117), (174, 100), (130, 100)), "url(#wing)", "#8d8f96", 1.1) +
                 poly(((112, 66), (176, 66), (229, 86), (227, 91), (175, 73), (118, 73)), "#6b6d74") + path("M182 78 L176 99 M187 80 L181 102", "#0a0a0b", 1.5) + "</g>")
    k.append(poly(((130, 106), (174, 106), (226, 122), (174, 138), (130, 138)), "#0b0b0c", "#8d8f96", .9))
    k.append(poly(((134, 109), (173, 109), (192, 122), (173, 135), (134, 135)), "url(#wing)", "#8d8f96", 1.1) + text(160, 122, "SRC", 13, "#c3c5ca", .95, "bold"))
    k.append(text(156, 157, "DISP", 9, "#a9abb0", 1, "bold"))
    k.append('<rect x="262" y="93" width="346" height="54" rx="2" fill="#1d1c22"/><rect x="262" y="93" width="346" height="15" rx="2" fill="#2a2930"/>')             # погашенный экран
    k.append('<rect x="415" y="62" width="73" height="20" fill="#d3264a"/>' + text(465, 72, "USB", 19, "#fff", .9, "bold") + path("M420 72 H441 M427 72 L432 67 H435 M431 72 L436 77 H438", "#fff", 1.7))
    k.append('<rect x="488" y="62" width="120" height="20" fill="#dfe3df"/><circle cx="496" cy="72" r="5" fill="#6fae2a"/>' + text(554.5, 72, "Smartphone Compatible", 14, "#101010", .63, "bold"))
    # кнопка «открыть»: стоячая, с бликом по стеклу
    k.append('<rect x="624" y="70" width="46" height="82" rx="4" fill="#060607" stroke="#3a3b41" stroke-width="1.4"/><rect x="629" y="74" width="36" height="74" rx="3" fill="url(#wing)"/>'
             '<rect x="631" y="76" width="3" height="70" rx="1.5" fill="#8d8f96"/><rect x="658" y="76" width="4.5" height="70" rx="2" fill="#c4c6cc"/>' + poly(((651, 105), (640, 111), (651, 117)), "#8d8f96"))
    # восемь скошенных клавиш парами: низ плоский, верх поднимается к соседней
    k.append(path("M205 197 H604", "#4a4b51", 1.2))
    for n, (x0, x1, x2, x3) in enumerate(((217, 268, 273, 324), (341, 373, 379, 411), (427, 459, 465, 497), (517, 549, 555, 587))):
        for a, b, s in ((x0, x1, "◂◂1" if n == 0 else str(2 * n + 1)), (x3, x2, "2▸▸" if n == 0 else str(2 * n + 2))):
            q = 1 if b > a else -1
            k.append(poly(((a, 194), (b, 194), (b, 173), (b - 13 * q, 173), (a, 188)), "url(#chrome)", "#d8dade", .7) + text(b - (14 if n == 0 else 9) * q, 185, s, 12, "#0c0c0d", 1, "bold"))
        k.append(text((x1 + x2) / 2, 163, ("— TRACK —", "∧ — ∨", "MIX — RPT", "BAND — ESC")[n], 9.5, "#a9abb0", 1))
    k.append('<circle cx="625" cy="183" r="10" fill="#050505" stroke="#8d8f96" stroke-width="2.5"/><circle cx="625" cy="183" r="4" fill="#000"/>')
    return "".join(k) + "</g>"


def knob():
    """Ручка магнитолы: солнечный шлиф — четыре светлых луча, тёмное кольцо и тонкий ободок."""
    k = ['<g transform="translate(176 176)"><circle r="172" fill="#262626"/>']
    for n in range(72):
        a, b = math.radians(5 * n), math.radians(5 * n + 5.4)      # внахлёст, чтобы не просвечивали швы
        v = round(0x26 + 0x40 * (.5 + .5 * math.cos(4 * (a - math.radians(27)))) ** 3)
        k.append(poly(((0, 0), (170 * math.cos(a), 170 * math.sin(a)), (170 * math.cos(b), 170 * math.sin(b))), "#%02x%02x%02x" % (v, v, v)))
    return "".join(k) + '<circle r="167" fill="none" stroke="#0a0a0b" stroke-width="6"/><circle r="171" fill="none" stroke="#a4a6ac" stroke-width="2"/></g>'


def level():
    """Корректор фар, 68 × 51 мм: риски 1 и 0, значок фары."""
    fan = path("M3 -3 C.4 -3 0 -1.4 0 0 C0 1.4 .4 3 3 3 C3.8 1.2 3.8 -1.2 3 -3 Z", WHITE, .55) + path("M-1.2 -2.4 L-4 -1.4 M-1.2 -.8 L-4 .2 M-1.2 .8 L-4 1.8 M-1.2 2.4 L-4 3.4 M-4.9 -1.4 V3.6", WHITE, .5)
    return '<g transform="scale(%.4f) translate(34 25.5)">' % (448 / 68) + path("M-19.5 -15.5 L-16.8 -12.6 M15 -13 L18 -15.6", WHITE, .8) + text(-16.6, -18.3, "1", 5.6, WHITE, 1) + \
        text(21.8, -15.6, "0", 5.6, WHITE, 1) + '<g transform="translate(-21 18)">%s</g></g>' % fan


def badge():
    return ('<rect width="512" height="256" fill="#18181a"/><ellipse cx="256" cy="128" rx="212" ry="96" fill="#1e1e20" stroke="#37373a" stroke-width="12"/>'
            '<ellipse cx="256" cy="128" rx="180" ry="72" fill="none" stroke="#28282b" stroke-width="6"/>')


def at(name, body, scale=0.0):
    x0, y0, x1, y1 = M.FACE_PX[name]
    if scale:                                                  # значок посередине области, scale — точек на миллиметр
        body = '<g transform="translate(%.1f %.1f) scale(%.3f)">%s</g>' % ((x1 - x0) / 2, (y1 - y0) / 2, scale, body)
    return '<svg x="%d" y="%d" width="%d" height="%d" viewBox="0 0 %d %d">%s</svg>' % (x0, y0, x1 - x0, y1 - y0, x1 - x0, y1 - y0, body)


parts = [at("speedo", speedo()), at("radio", radio()), at("level", level()), at("badge", badge()), at("knob", knob())]
for kind, _, _ in M.LAMPS.values():                            # горящие: значок и мягкое свечение вокруг
    col = AMBER if kind in ("fuel", "engine") else "#7dff7d" if kind == "side" else RED
    glow, thin = (.3, .82) if kind == "side" else (.6, 1)      # габариты горят чётче остальных
    parts.append(at(kind, '<g filter="url(#glow)" opacity="%s">%s</g>%s' % (glow, icon(kind, col, thin), icon(kind, col, thin)), 192 / M.LAMP_W))
for kind, col in (("hazard", "#ff3b3b"), ("seat", "#28e890"), ("light", WHITE), ("fog", "#b8f040"), ("fan", CYAN)):
    parts.append(at(kind, icon(kind, col), 192 / 9.6))
grads = "".join('<linearGradient id="%s" x2="0" y2="1"><stop stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient>' % g for g in (
    ("chrome", "#8c8f95", "#303136"), ("wing", "#3a3b40", "#141416"), ("glass", "#08080a", "#141417")))
svg = ('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d"><defs><filter id="glow" x="-40%%" y="-40%%" width="180%%" height="180%%">'
       '<feGaussianBlur stdDeviation=".45"/></filter>%s</defs>%s</svg>' % (M.SIZE, M.SIZE, grads, "".join(parts)))
subprocess.run(["rsvg-convert", "-o", OUT], input=svg.encode(), check=True)
print("saved", OUT, os.path.getsize(OUT) // 1024, "KB")

if "felt" in sys.argv:                                         # у образца жёлтые волокна, на фото кожух серый: обесцвечиваем и чуть темним
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", os.path.join(TEX, "dirty_carpet.jpg"), "-vf",
                    "format=gray,format=rgb24,colorchannelmixer=rr=.86:gg=.86:bb=.9", "-q:v", "3", os.path.join(TEX, "felt.jpg")], check=True)
    print("saved felt.jpg")
