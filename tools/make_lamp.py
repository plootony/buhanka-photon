"""Рисунок фары для tools/build_body.py: что видно сквозь рифлёное стекло — грани отражателя, рёбра, лампа за голубоватым стеклом.

    python3 tools/make_lamp.py            (нужны numpy и ffmpeg)

lamp_in.png   кладётся на чашу отражателя прямо спереди; круг во всю картинку, радиус — U.HEADLAMP["r"]. Надписей не рисуем.
"""
import numpy as np
import uaz452 as U
from make_trim_face import save, srgb, step

R = U.HEADLAMP["r"]


def lamp(w):
    x, y = np.meshgrid(((np.arange(w) + .5) / w * 2 - 1) * R, (1 - (np.arange(w) + .5) / w * 2) * R)
    mm, r, a = 2 * R / w, np.hypot(x, y) / R, np.arctan2(y, x)
    rnd = np.random.default_rng(452)
    cell = lambda u, v, n=64: rnd.uniform(-1, 1, (n, n))[np.floor(u).astype(int) % n, np.floor(v).astype(int) % n]
    line = lambda d, h: 1 - step(np.abs(d), h, h + mm * 1.5)
    wide = 6.6
    rib = np.abs((x / wide) % 1 * 2 - 1)                      # рёбра стекла: 0 — середина валика
    v = .44 + .13 * cell(a / (2 * np.pi) * 18, r * 5 + .4) + .06 * cell(x / wide, y / 11 + 30)
    v += .11 * (1 - rib) ** 2 - .10 * step(rib, .75, 1)
    v *= 1 - .24 * step(-y, 14, 70) - .16 * step(np.abs(x), 55, 90)
    low = step(-y, 13, 15)                                    # ниже середины рёбра идут наискось веером
    fan = np.abs(((x + .55 * np.abs(y + 14) * np.sign(x)) / 8.5) % 1 * 2 - 1)
    v = v * (1 - low) + low * (v * .84 + .08 * (1 - fan) - .07 * step(fan, .7, 1))
    v -= .20 * line(y + 14, 1.0) * (np.abs(x) < 62) + .10 * line(y - 34, .6) * (np.abs(x) < 50)
    v += .16 * line(y - 52, 2.2) * step(np.cos(x * .62), .1, .7) * (np.abs(x) < 48)       # блики граней сверху
    col = np.clip(v, .05, .85)[..., None] * np.array((.97, 1.0, .985))
    # лампа и цоколь за стеклом: размытый голубовато-зелёный квадрат, рёбра режут его на полосы
    box = (1 - step(np.abs(x), 19, 27)) * (1 - step(np.abs(y + 1), 17, 24))
    tone = np.array((.20, .36, .36)) * (.75 + .75 * (1 - rib) + .25 * cell(x / wide, y / 6 + 9))[..., None]
    col += (tone - col) * (.80 * box)[..., None]
    halo = np.exp(-((x / 40) ** 2 + (y / 34) ** 2))
    col *= 1 - halo[..., None] * np.array((.34, .16, .16))
    col *= (1 - .55 * step(r, .93, .985))[..., None]          # у ободка темнее
    return srgb(col)


if __name__ == "__main__":
    save("lamp_in.png", lamp(256))
