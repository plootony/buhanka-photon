"""Рисует tools/textures/cabin_face.png — лицевые детали салона, которые видны крупно, —
и делает tools/textures/felt.jpg: серый войлок для кожуха мотора из dirty_carpet.jpg (Poly Haven, CC0).

    python3 tools/make_cabin_face.py

Нужен Pillow. Шрифт — DejaVu Sans (есть почти в любом Linux, иначе берётся встроенный).
Где что лежит на картинке (в пикселях, 1024×512), повторяет таблица FACE в tools/build_cabin.py:
щиток приборов, магнитола, кнопка аварийки, кнопки подогрева сидений, клавиши, регулятор печки, ступица руля.
Логотипов и марок нет намеренно: на ступице простой овал.
"""
import math, os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "textures", "cabin_face.png")
W = 1024
GREEN, RED, AMBER, BLUE = (95, 235, 110), (235, 45, 35), (250, 170, 30), (60, 140, 255)
img = Image.new("RGB", (W, W // 2), (8, 8, 9))
d = ImageDraw.Draw(img)


def font(size, bold=True):
    for name in ("DejaVuSans-Bold.ttf" if bold else "DejaVuSans.ttf",):
        for folder in ("/usr/share/fonts/truetype/dejavu", "/usr/share/fonts/TTF", "/usr/share/fonts/dejavu"):
            p = os.path.join(folder, name)
            if os.path.exists(p):
                return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def text(xy, s, size, fill, bold=True):
    d.text(xy, s, font=font(size, bold), fill=fill, anchor="mm")


def lamp(c, r, fill, kind):
    """Контрольная лампа: значок цветом лампы на тёмном."""
    x, y = c
    if kind == "brake":
        d.ellipse((x - r, y - r, x + r, y + r), outline=fill, width=4)
        text((x, y + 1), "!", int(r * 1.3), fill)
    elif kind == "park":
        d.ellipse((x - r, y - r, x + r, y + r), outline=fill, width=4)
        text((x, y + 1), "P", int(r * 1.2), fill)
    elif kind == "battery":
        d.rectangle((x - r, y - r * .6, x + r, y + r * .7), outline=fill, width=4)
        d.rectangle((x - r * .6, y - r * .85, x - r * .25, y - r * .6), fill=fill)
        d.rectangle((x + r * .25, y - r * .85, x + r * .6, y - r * .6), fill=fill)
        text((x - r * .45, y + 2), "−", int(r * .8), fill)
        text((x + r * .45, y + 2), "+", int(r * .8), fill)
    elif kind == "engine":
        d.polygon([(x - r, y - r * .3), (x - r * .4, y - r * .6), (x + r * .6, y - r * .6), (x + r, y - r * .1),
                   (x + r, y + r * .6), (x - r * .6, y + r * .6), (x - r, y + r * .2)], outline=fill, width=4)
    elif kind == "oil":
        d.polygon([(x - r, y + r * .5), (x + r * .3, y + r * .5), (x + r, y - r * .3), (x - r * .3, y - r * .2)], fill=fill)
        d.line((x + r, y - r * .3, x + r * 1.3, y - r * .1), fill=fill, width=4)
    elif kind == "fuel":
        d.rectangle((x - r * .7, y - r, x + r * .2, y + r), outline=fill, width=4)
        d.rectangle((x - r * .5, y - r * .7, x, y - r * .2), fill=fill)
        d.line((x + r * .2, y - r * .3, x + r * .7, y + r * .2, x + r * .7, y - r * .7), fill=fill, width=4)
    elif kind == "temp":
        d.line((x, y - r, x, y + r * .4), fill=fill, width=6)
        d.ellipse((x - r * .35, y + r * .2, x + r * .35, y + r * .9), fill=fill)
        for k in range(3):
            d.line((x + 4, y - r * .7 + k * r * .35, x + r * .6, y - r * .7 + k * r * .35), fill=fill, width=3)
    elif kind == "beam":
        d.chord((x - r * .3, y - r * .8, x + r * .9, y + r * .8), 90, 270, outline=fill, width=4)
        for k in range(4):
            yy = y - r * .6 + k * r * .4
            d.line((x - r * 1.1, yy, x - r * .45, yy), fill=fill, width=4)


# ---------------------------------------------------------------- Щиток приборов (0, 0)–(640, 512)
CX, CY, R = 320, 256, 232
grad = Image.new("L", (640, 512))
gd = ImageDraw.Draw(grad)
for k in range(260, 0, -4):                                  # чуть светлее к центру, как подсвеченное стекло
    gd.ellipse((CX - k * 1.2, CY - k, CX + k * 1.2, CY + k), fill=int(14 + (260 - k) * .05))
img.paste(Image.merge("RGB", (grad, grad, grad)), (0, 0))
glow = Image.new("RGB", (640, 512), (0, 0, 0))
g = ImageDraw.Draw(glow)
for v in range(0, 161, 5):
    a = math.radians(225 - 270 * v / 160)                    # 0 — слева внизу, 160 — справа внизу
    big = v % 20 == 0
    r0, r1 = R - (40 if big else 22), R - 6
    g.line((CX + r0 * math.cos(a), CY - r0 * math.sin(a), CX + r1 * math.cos(a), CY - r1 * math.sin(a)),
           fill=GREEN, width=9 if big else 5)
    if big:
        rr = R - 78
        g.text((CX + rr * math.cos(a), CY - rr * math.sin(a)), str(v), font=font(38), fill=GREEN, anchor="mm")
g.text((CX, CY - 92), "km/h", font=font(24, False), fill=(200, 205, 200), anchor="mm")
img.paste(Image.composite(glow, img.crop((0, 0, 640, 512)), glow.convert("L").point(lambda q: 255 if q > 8 else 0)), (0, 0))
lamp((CX - 34, CY - 48), 17, RED, "brake")
lamp((CX + 34, CY - 48), 17, RED, "park")
lamp((CX - 100, CY - 10), 20, AMBER, "engine")
lamp((CX + 110, CY - 12), 18, RED, "battery")
lamp((CX - 86, CY + 70), 20, RED, "oil")
lamp((CX + 205, CY - 128), 20, GREEN, "beam")
lamp((CX - 200, CY + 205), 22, AMBER, "fuel")
lamp((CX + 205, CY + 205), 22, RED, "temp")
d.rounded_rectangle((CX - 62, CY + 112, CX + 62, CY + 196), 10, fill=(70, 160, 60), outline=(25, 40, 25), width=4)   # дисплей пробега
text((CX, CY + 140), "0835", 40, (15, 35, 15))
text((CX, CY + 176), "6...", 22, (15, 35, 15), False)
d.ellipse((CX - 26, CY - 26, CX + 26, CY + 26), fill=(18, 18, 18), outline=(45, 45, 45), width=3)   # колпачок стрелки

# ---------------------------------------------------------------- Магнитола (640, 0)–(1024, 107)
d.rectangle((640, 0, 1023, 106), fill=(16, 16, 17))
d.rectangle((640, 0, 1023, 106), outline=(40, 40, 42), width=3)
d.ellipse((652, 14, 730, 92), fill=(28, 28, 30), outline=(70, 70, 72), width=4)                 # ручка громкости
d.ellipse((676, 38, 706, 68), fill=(45, 45, 48))
d.rectangle((746, 16, 940, 62), fill=(25, 45, 60), outline=(60, 60, 62), width=2)               # дисплей
text((843, 40), "FM1  101.5", 26, (140, 200, 235))
for k in range(6):
    x = 748 + k * 32
    d.rounded_rectangle((x, 70, x + 26, 94), 4, fill=(30, 30, 32), outline=(65, 65, 68), width=2)
    text((x + 13, 82), str(k + 1), 14, (150, 150, 150))
d.rounded_rectangle((952, 16, 1012, 94), 6, fill=(26, 26, 28), outline=(65, 65, 68), width=2)
text((982, 56), "USB", 16, (150, 150, 150))

# ---------------------------------------------------------------- Аварийка (640, 128)–(704, 192)
d.rounded_rectangle((640, 128, 703, 191), 8, fill=(22, 22, 24), outline=(55, 55, 58), width=3)
d.polygon([(671, 140), (692, 178), (650, 178)], outline=RED, width=5)

# ---------------------------------------------------------------- Подогрев сидений: две кнопки (704, 128)–(800, 224)
for k in range(2):
    x = 704 + k * 48
    d.rounded_rectangle((x, 128, x + 47, 223), 10, fill=(22, 22, 24), outline=(55, 55, 58), width=3)
    d.line((x + 14, 160, x + 18, 196, x + 34, 196), fill=GREEN, width=5)                           # сиденье
    d.line((x + 14, 160, x + 12, 146), fill=GREEN, width=5)
    for j in range(3):
        d.line((x + 22 + j * 6, 186, x + 24 + j * 6, 172), fill=GREEN, width=3)

# ---------------------------------------------------------------- Клавиши: шесть (640, 256)–(1024, 352)
ICONS = ("light", "", "", "fog", "rear", "glass")
for k, ic in enumerate(ICONS):
    x = 640 + k * 64
    d.rounded_rectangle((x + 2, 256, x + 61, 351), 8, fill=(20, 20, 22), outline=(50, 50, 53), width=3)
    d.line((x + 8, 300, x + 55, 300), fill=(40, 40, 42), width=3)                                  # перелом клавиши
    cx, cy = x + 32, 276
    if ic == "light":
        d.ellipse((cx - 9, cy - 9, cx + 9, cy + 9), outline=(200, 200, 200), width=3)
        for a in range(0, 360, 45):
            d.line((cx + 12 * math.cos(math.radians(a)), cy + 12 * math.sin(math.radians(a)),
                    cx + 17 * math.cos(math.radians(a)), cy + 17 * math.sin(math.radians(a))), fill=(200, 200, 200), width=3)
    elif ic in ("fog", "rear"):
        col = GREEN if ic == "fog" else AMBER
        d.chord((cx - 4, cy - 12, cx + 16, cy + 12), 270, 90, outline=col, width=3)
        for j in range(3):
            d.line((cx - 18, cy - 8 + j * 8, cx - 6, cy - 8 + j * 8), fill=col, width=3)
        d.line((cx - 16, cy - 14, cx - 14, cy + 14), fill=col, width=2)
    elif ic == "glass":                                        # обогрев стекла
        d.rectangle((cx - 16, cy - 12, cx + 16, cy + 12), outline=AMBER, width=3)
        for j in (-8, 0, 8):
            d.line([(cx + j + 3 * math.sin(q * 1.2), cy - 8 + q * 2) for q in range(9)], fill=AMBER, width=2)

# ---------------------------------------------------------------- Регулятор печки (640, 384)–(768, 512)
d.rounded_rectangle((640, 384, 767, 511), 10, fill=(20, 20, 22), outline=(50, 50, 53), width=3)
for k in range(24):
    a = math.radians(225 - 270 * k / 23)
    t = k / 23
    col = (int(60 + 190 * t), int(120 - 70 * t), int(250 - 220 * t))
    r0, r1 = 46, 58
    d.line((704 + r0 * math.cos(a), 448 - r0 * math.sin(a), 704 + r1 * math.cos(a), 448 - r1 * math.sin(a)), fill=col, width=5)

# ---------------------------------------------------------------- Ступица руля (768, 384)–(1024, 512): овал без логотипа
d.rectangle((768, 384, 1023, 511), fill=(24, 24, 25))
d.ellipse((790, 400, 1002, 496), fill=(30, 30, 32), outline=(55, 55, 58), width=6)
d.ellipse((806, 412, 986, 484), outline=(40, 40, 43), width=3)

img = img.filter(ImageFilter.SMOOTH)
img.save(OUT, optimize=True)
print("saved", OUT, img.size)

# Войлок: у образца жёлтые волокна, на фото кожух серый. Обесцвечиваем и чуть темним.
carpet = Image.open(os.path.join(os.path.dirname(OUT), "dirty_carpet.jpg")).convert("L")
felt = Image.merge("RGB", [carpet.point(lambda q, k=k: int(q * k)) for k in (.86, .86, .9)])
felt.save(os.path.join(os.path.dirname(OUT), "felt.jpg"), quality=90)
print("saved felt.jpg", felt.size)
