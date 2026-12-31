"""Панельные дома: секция (подъезд) собирается из панелей, окон, балконов. Подробность: 0 — вблизи, 1 — от 45 м, 2 — от 130 м."""
from kit import *

F0, H = 0.85, 2.8  # пол первого этажа и высота этажа
BAYS5 = [3.2, 3.2, 2.6, 3.2, 3.2]
BAYS9 = [3.6, 3.0, 2.8, 3.0, 3.6]
D5, D9 = 11.4, 12.6
BOARD = [(.15, .20, .235), (.115, .175, .135), (.27, .205, .11), (.16, .075, .05), (.34, .335, .31), (.20, .20, .195), (.22, .17, .12)]  # краска ограждений
FRAME = [0.0, 0.0, 0.0, 0.5, 0.5, 1.0]  # белые старые, коричневые, новый пластик
FTINT = {0.0: (.36, .345, .31), 0.5: (.13, .075, .045), 1.0: (.58, .58, .57)}
ZINC = (.20, .205, .21)


def plan_facade(rng, bays, floors, balc, stair, nine):
    """Что за каждым проёмом: решается один раз для всех подробностей."""
    P = {}
    for i in range(floors):
        for j in range(len(bays)):
            if j == stair: continue
            t = "balc" if j in balc and (i > 0 or nine) else "win"
            P[i, j] = dict(t=t, frame=FRAME[rng.integers(6)], seeds=rng.random(3), seeds2=rng.random(3), glaz=rng.random() < (0.5 if not nine else 0.55), style=int(rng.choice([0, 0, 1, 1, 2])), tint=BOARD[rng.integers(len(BOARD))], dirt=rng.random(),
                           ac=rng.random() < 0.10, dish=rng.random() < 0.15, bars=i == 0 and rng.random() < 0.55, cloth=rng.random() < 0.55, junk=rng.random(), seed=rng.random(), swap=rng.random() < 0.5, slide=rng.random(3))
    return P


def wall_cells(m, W, HH, holes, lay, tint, uv, at=(0, 0, 0), cut=1, extra=0.0):
    """Панель W×HH с проёмами [(x0, y0, x1, y1)] в плоскости XY; под проёмами — потёки."""
    xs, ys = sorted({0, W, *[h[0] for h in holes], *[h[2] for h in holes]}), sorted({0, HH, *[h[1] for h in holes], *[h[3] for h in holes]})

    def dirt(x, y):
        g = 0.12 + extra + 0 * x
        for a, b, c, d in holes: g = np.maximum(g, np.where((x > a - 0.01) & (x < c + 0.01) & (y < b + 0.01), 0.30 + 0.7 * np.exp(-(b - y) / 0.9), 0))
        return g
    for x0, x1 in zip(xs[:-1], xs[1:]):
        for y0, y1 in zip(ys[:-1], ys[1:]):
            cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
            if any(a < cx < c and b < cy < d for a, b, c, d in holes): continue
            n = (max(1, round((x1 - x0) / 0.5)), max(1, round((y1 - y0) / 0.5))) if cut > 1 else 1
            m.quad((at[0] + x0, at[1] + y0, at[2]), X, Y, x1 - x0, y1 - y0, lay, tint, (uv[0] + x0, uv[1] + y0), (x0, y0, W, HH), lambda x, y, x0=x0, y0=y0: dirt(x + x0, y + y0), n)


def window(m, x, y, w, h, lod, kind=0, frame=0.0, mull=0.62, seeds=None, room=(0.8, 3.0), deep=0.13, sill=True, tint=(.27, .265, .25), z=0.0):
    """Окно в проёме: стекло утоплено, откосы, рама, отлив."""
    if lod == 2:
        m.pane((x, y, z + 0.02), X, Y, w, h, kind, room, frame, mull, seeds); return
    m.pane((x, y, z - deep), X, Y, w, h, kind, room, frame, mull, seeds)
    r = tuple(t * 0.95 for t in tint)
    m.quad((x, y, z), -Z, Y, deep, h, PLASTER, r); m.quad((x + w, y, z - deep), Z, Y, deep, h, PLASTER, r); m.quad((x, y + h, z - deep), X, Z, w, deep, PLASTER, r)
    m.quad((x, y, z), X, -Z, w, deep, METAL, ZINC, grime=0.5)
    if lod: return
    if sill: m.box((x - 0.04, y - 0.035, z - 0.01), (x + w + 0.04, y - 0.005, z + 0.065), METAL, ZINC, "xXyYZ", 0.6)
    t, c = 0.055, FTINT[frame]; k = z - deep
    def bar(x0, y0, x1, y1, d=0.035): m.box((x + x0, y + y0, k), (x + x1, y + y1, k + d), METAL if frame == 1.0 else PEEL, c, "xXyYZ", 0.3)
    bar(0, 0, t, h); bar(w - t, 0, w, h); bar(t, 0, w - t, t); bar(t, h - t, w - t, h)
    if mull > 0:
        q = mull * w; bar(q - t * 0.8, t, q + t * 0.8, h - t, 0.045)
        if frame < 1.0 and h > 1.1: bar(q + t * 0.8, h * 0.72 - t * 0.5, w - t, h * 0.72 + t * 0.5, 0.04)


def dish(m, lod):
    """Спутниковая тарелка раструбом к +Z."""
    t = np.linspace(0, 2 * math.pi, 15); pos = np.vstack([[[0, 0, 0]], np.stack([0.36 * np.cos(t), 0.4 * np.sin(t), 0 * t + 0.09], -1)]); k = np.arange(1, 15); f = np.stack([0 * k, k + 1, k], -1); m.raw(pos, Z, X, pos[:, :2], np.vstack([f, f[:, ::-1]]).ravel(), METAL, (.33, .33, .32))
    if lod: return
    m.tube([(0, 0, 0), (0, -0.1, -0.35)], 0.015, METAL, (.2, .2, .2), 5); m.tube([(0, -0.35, 0.05), (0, 0, 0.4)], 0.008, METAL, (.2, .2, .2), 4)


def balcony(m, x, y, w, c, lod, deep, rng_seed):
    """Плита, ограждение, иногда остекление. x, y — левый нижний угол плиты у стены."""
    t = c["tint"]; con = (.23, .225, .21); hi = 1.02; e = 0.04
    m.box((x, y - 0.13, 0), (x + w, y, deep), CONC, con, "xXyYZ" if lod < 2 else "yYZ", 0.7)
    top = c["glaz"]; style = c["style"]; lay = [METAL, IRON, WOOD][style]
    if top or style != 1 or lod == 2 or c["dirt"] < 0.35:
        F = "xXZz" if lod == 0 else "xXZ"
        m.box((x, y - 0.05, deep - e), (x + w, y + hi, deep), lay, t, "xXZz" if lod < 2 else "Z", 0.55); m.box((x, y - 0.05, 0), (x + e, y + hi, deep - e), lay, t, "xX" if lod < 2 else "x", 0.5); m.box((x + w - e, y - 0.05, 0), (x + w, y + hi, deep - e), lay, t, "xX" if lod < 2 else "X", 0.5)
        if lod == 0: m.box((x - 0.02, y + hi, deep - 0.07), (x + w + 0.02, y + hi + 0.04, deep + 0.02), WOOD if style else METAL, t, "xXyYZz", 0.3, "x")
    else:  # прутья
        n = 22 if lod == 0 else 9; r = 0.008 if lod == 0 else 0.017; c2 = tuple(q * 0.8 for q in t)
        for k in range(n + 1):
            u = x + 0.02 + (w - 0.04) * k / n
            if lod == 0: m.box((u - r, y, deep - 0.03 - r), (u + r, y + hi, deep - 0.03 + r), METAL, c2, "xXzZ", 0.6)
            else: m.two((u - r, y, deep - 0.03), X, Y, 2 * r, hi, METAL, c2)
        for s in (x + 0.02, x + w - 0.02):
            for k in range(1, 7 if lod == 0 else 4):
                q = deep * k / (7 if lod == 0 else 4)
                if lod == 0: m.box((s - r, y, q - r), (s + r, y + hi, q + r), METAL, c2, "xXzZ", 0.6)
                else: m.two((s, y, q - r), Z, Y, 2 * r, hi, METAL, c2)
            m.box((s - 0.02, y + hi - 0.02, 0), (s + 0.02, y + hi + 0.02, deep), METAL, c2, "xXyY")
        m.box((x, y + hi - 0.02, deep - 0.05), (x + w, y + hi + 0.02, deep - 0.01), METAL, c2, "yYzZ"); m.box((x, y + 0.08, deep - 0.045), (x + w, y + 0.11, deep - 0.015), METAL, c2, "yYzZ")
        if c["junk"] > 0.4 and lod < 2:  # хлам
            q = c["junk"]; m.box((x + 0.2 + q, y, 0.25), (x + 0.75 + q, y + 0.3 + q * 0.5, 0.7), WOOD, (.12, .09, .065), "xXYZ"); m.box((x + 0.12, y, 0.2), (x + 0.5, y + 0.95, 0.5), METAL, (.26, .25, .235), "xXYZ")
    if c["dish"] and lod < 2:
        with m.push((x + w * .8, y + hi + .25, deep + .2), rot_y(30) @ rot_x(-25)): dish(m, lod)
    if top:
        z0 = y + hi + 0.03; z1 = y + H - 0.16; n = 4; fr = c["frame"]; s = c["seeds"]
        if lod < 2:
            m.pane((x, z0, deep - 0.02), X, Y, w, z1 - z0, 3, (0, w), fr, 0.25, s); m.pane((x, z0, 0), Z, Y, deep - 0.02, z1 - z0, 3, (0, deep), fr, 0.0, s); m.pane((x + w, z0, deep - 0.02), -Z, Y, deep - 0.02, z1 - z0, 3, (0, deep), fr, 0.0, s)
        else: m.pane((x, z0, deep), X, Y, w, z1 - z0, 3, (0, w), fr, 0.25, s)
        if lod == 0:
            for k in range(n + 1): u = x + (w - 0.05) * k / n; m.box((u, z0, deep - 0.05), (u + 0.05, z1, deep), WOOD if fr < 1 else METAL, FTINT[fr], "xXzZ", 0.3, "y")
            for b in (z0, z1 - 0.05): m.box((x, b, deep - 0.05), (x + w, b + 0.05, deep), WOOD if fr < 1 else METAL, FTINT[fr], "yYzZ", 0.3)
        m.box((x - 0.03, z1, 0), (x + w + 0.03, z1 + 0.05, deep + 0.06), IRON if c["swap"] else CONC, (.17, .165, .16), "xXyYZ", 0.6)
    elif c["cloth"] and lod < 2:  # бельё на верёвке
        q = x + 0.3
        for k, s in enumerate(c["slide"]):
            ww = 0.35 + 0.5 * s; hh = 0.5 + 0.45 * c["slide"][k - 1]
            if q + ww > x + w - 0.2: break
            g = 0.30 + 0.12 * s; m.two((q, y + 2.1 - hh, deep * 0.72), X, Y, ww, hh, PEEL, [(g, g, g * 0.97), (g * 0.6, g * 0.68, g * 0.8), (g * 0.75, g * 0.5, g * 0.42)][k], grime=0.0); q += ww + 0.12
        m.box((x, y + 2.1, deep * 0.72 - 0.004), (x + w, y + 2.108, deep * 0.72 + 0.004), METAL, (.1, .1, .1), "yYzZ")


def entrance(m, W, lod, lay, tint, lit, door, base):
    """Низ подъезда: панель с дверью до 2,6 м, козырёк, крыльцо, лавки."""
    x0 = (W - 1.35) / 2; holes = [(x0, 0.16, x0 + 1.35, 2.3)]
    wall_cells(m, W, 2.6, holes if lod < 2 else [], PLASTER, base, (0, 0), cut=2 if lod == 0 else 1)
    if lod == 2: m.quad((x0, 0.16, 0.02), X, Y, 1.35, 2.14, METAL, door)
    else:
        z = -0.22
        for o, a in (((x0, 0.16, 0), -Z), ((x0 + 1.35, 0.16, z), Z)): m.quad(o, a, Y, 0.22, 2.14, PLASTER, base, cut=(1, 4))
        m.quad((x0, 2.3, z), X, Z, 1.35, 0.22, PLASTER, base); m.quad((x0, 0.16, 0), X, -Z, 1.35, 0.22, CONC, (.2, .2, .19))
        m.quad((x0, 0.16, z), X, Y, 0.9, 2.14, METAL, door, cut=(2, 4)); m.quad((x0 + 0.9, 0.16, z - 0.02), X, Y, 0.45, 2.14, METAL, door, cut=(1, 4))
        if lod == 0:
            m.box((x0 + 0.78, 1.1, z), (x0 + 0.81, 1.35, z + 0.05), METAL, (.18, .18, .18)); m.box((x0 + 0.03, 0.2, z), (x0 + 0.86, 0.28, z + 0.015), METAL, (.06, .055, .05)); m.sign((x0 + 0.15, 1.35, z + 0.012), X, Y, 0.34, 0.34, "board"); m.sign((x0 - 0.62, 1.25, 0.012), X, Y, 0.46, 0.46, "board")
            m.box((x0 + 1.42, 1.3, 0), (x0 + 1.52, 1.55, 0.03), METAL, (.12, .13, .14))
    c = (.24, .235, .22)
    m.box((-0.15, 2.52, 0), (W + 0.15, 2.66, 1.65), CONC, c, "xXyYZ", 0.8)
    m.box((-0.05, 0, 0), (W + 0.05, 0.15, 1.7), CONC, (.2, .195, .185), "xXYZ", 0.6)
    if lod < 2:
        m.quad((-0.15, 2.665, 1.65), X, -Z, W + 0.3, 1.65, BITUM, (.05, .052, .048))
        for x in (0.05, W - 0.05): m.tube([(x, 0.15, 1.5), (x, 2.52, 1.5)], 0.035, METAL, (.15, .16, .15), 6 if lod == 0 else 4)
        m.box((-0.62, 0, 0.9), (W + 0.05 - W, 0.1, 1.7), CONC, (.19, .185, .175), "xXYZ")
    lamp = v3(W / 2 + 0.0, 2.40, 0.42)
    m.box(lamp - (0.09, 0, 0.09), lamp + (0.09, 0.12, 0.09), METAL, (.1, .1, .1), "xXzZ" if lod == 0 else "")
    if lit:
        s = (lit, 0.5, 0.5)
        m.pane(lamp + (-0.08, -0.04, 0.08), X, Y, 0.16, 0.08, 4, seeds=s); m.pane(lamp + (-0.08, -0.04, -0.08), X, Z, 0.16, 0.16, 4, seeds=s); m.pane(lamp + (0.08, -0.04, 0.08), -Z, Y, 0.16, 0.08, 4, seeds=s); m.pane(lamp + (-0.08, -0.04, -0.08), Z, Y, 0.16, 0.08, 4, seeds=s)
        m.lamps.append((m.R @ (lamp - (0, 0.06, 0)) + m.t, 2.6 * lit))


def facade(m, P, bays, floors, stair, look, lod, nine=False, lit=1.0, door=(.09, .05, .035), num=0, plate=None):
    """Фасад в плоскости XY, наружу +Z, от x=0."""
    lay, tint, base = look["lay"], np.array(look["tint"]), look["base"]; x = 0.0; deep = 0.95
    top = F0 + floors * H; accent = np.array(look.get("accent", look["tint"]))
    for j, W in enumerate(bays):
        if j == stair:
            m.seed = (j * 0.37 + 0.2) % 1
            with m.push((x, 0, 0)):
                entrance(m, W, lod, lay, tint, lit, door, base)
                if lod == 0:
                    m.sign((W / 2 + .78, 1.95, 0.012), X, Y, .42, .13, f"ent{num % 4}"); m.ads((W / 2 - 1.2, .95, 0.004), X, .3, .75, 5, num * 7 + floors); m.patch((-2.4, F0 + .25, 0.004), X, 1.6, .65, np.array(look["tint"]) * .82, num + 3)
                if plate and num == 0 and lod < 2: m.sign((W + .5, 3.36, 0.02), X, Y, 1.3, .33, plate)
                for k in range(floors - 1):
                    y = 2.6 + k * H; w, h = 1.35, 0.95; a = (W - w) / 2; m.seed = (k * 0.61 + j * 0.3) % 1
                    wall_cells(m, W, H, [(a, 0.95, a + w, 1.9)] if lod < 2 else [], lay, accent, (x, y), (0, y, 0)); window(m, a, y + 0.95, w, h, lod, 1, 0.0, 0.5, (lit * 0.9 + 0.05, (k * 0.31) % 1, 0.5), (0.6, 2.4), tint=accent)
                y = 2.6 + (floors - 1) * H; wall_cells(m, W, top - y, [], lay, accent, (x, y), (0, y, 0))
            x += W; continue
        # цоколь с продухом
        vent = [(W / 2 - 0.3, 0.3, W / 2 + 0.3, 0.6)] if lod == 0 else []
        m.seed = (j * 0.23 + 0.1) % 1; wall_cells(m, W, F0, vent, PLASTER, base, (x, 0), (x, 0, 0.05), extra=0.3); m.quad((x, F0, 0.05), X, -Z, W, 0.05, CONC, base)
        if vent: m.quad((x + W / 2 - 0.3, 0.3, -0.12), X, Y, 0.6, 0.3, METAL, (.02, .02, .02)); [m.box((x + W / 2 - 0.3 + 0.11 * q, 0.3, -0.02), (x + W / 2 - 0.285 + 0.11 * q, 0.6, 0.0), METAL, (.1, .08, .07), "xXZ") for q in range(1, 6)]
        for i in range(floors):
            c = P[i, j]; y = F0 + i * H; m.seed = c["seed"]; rm = ((W - 3.0) / 2 + 0.7, W - 0.3); col = tint * (1 + 0.10 * (c["dirt"] - 0.5))
            if c["t"] == "balc":
                glaz = c["glaz"]; bx, bw = 0.12, W - 0.24
                if nine:  # лоджия: ниша 1,2 м
                    z = -1.2
                    if glaz: wall_cells(m, W, H, [(0.12, 0.0, W - 0.12, H - 0.12)], lay, col, (x, y), (x, y, 0))
                    else:
                        wall_cells(m, W, H, [(0.12, 0.0, W - 0.12, H - 0.12)], lay, col, (x, y), (x, y, 0)); wall_cells(m, W, H, [], PLASTER, base, (x, y), (x, y, z))
                        window(m, x + 0.5, y + 0.9, 1.4, 1.45, 2, 0, c["frame"], 0.6, c["seeds"], rm, z=z); window(m, x + 1.9, y + 0.1, 0.75, 2.25, 2, 0, c["frame"], 0.0, c["seeds"], rm, z=z)
                        m.quad((x + 0.12, y, 0), -Z, Y, 1.2, H, PLASTER, base); m.quad((x + W - 0.12, y, z), Z, Y, 1.2, H, PLASTER, base); m.quad((x, y + H - 0.12, z), X, Z, W, 1.2, CONC, base); m.quad((x, y, 0), X, -Z, W, 1.2, CONC, base)
                    m.box((x + 0.12, y - 0.05, -0.06), (x + W - 0.12, y + 1.0, 0.02), [METAL, IRON, WOOD][c["style"]] if c["dirt"] > 0.4 else lay, c["tint"], "ZYz", 0.6)
                    if glaz: m.pane((x + 0.12, y + 1.0, -0.03), X, Y, W - 0.24, H - 1.12, 3, (0, W), c["frame"], 0.25, c["seeds"])
                    continue
                w1, w2 = 1.35, 0.72; a = (W - w1 - w2) / 2; d = a if c["swap"] else a + w1; q = a + w2 if c["swap"] else a
                if glaz and lod: wall_cells(m, W, H, [], lay, col, (x, y), (x, y, 0))
                else:
                    wall_cells(m, W, H, [(q, 0.95, q + w1, 2.4), (d, 0.1, d + w2, 2.4)] if lod < 2 else [], lay, col, (x, y), (x, y, 0))
                    window(m, x + q, y + 0.95, w1, 1.45, lod, 0, c["frame"], 0.6, c["seeds"], (rm[0] + q - a, rm[1]), tint=tint); window(m, x + d, y + 0.1, w2, 2.3, lod, 0, c["frame"], 0.0, c["seeds"], (rm[0] + d - a, rm[1]), sill=False, tint=tint)
                with m.push((x + bx, y + 0.08, 0)): balcony(m, 0, 0, bw, c, lod, deep, 0)
                if i == floors - 1 and not glaz and c["dirt"] > 0.45: m.box((x + bx, y + H - 0.2, 0), (x + bx + bw, y + H - 0.1, deep + 0.05), CONC, (.2, .2, .19), "xXyYZ", 0.7)
            else:
                w = 1.5 if W > 2.9 else 1.3; a = (W - w) / 2; wall_cells(m, W, H, [(a, 0.95, a + w, 2.4)] if lod < 2 else [], lay, col, (x, y), (x, y, 0))
                window(m, x + a, y + 0.95, w, 1.45, lod, 0, c["frame"], 0.62 if c["swap"] else 0.45, c["seeds"], rm, tint=tint)
                if lod == 0 and c["bars"]:
                    for k in range(9): u = x + a + 0.03 + (w - 0.06) * k / 8; m.box((u - 0.006, y + 0.95, 0.0), (u + 0.006, y + 2.4, 0.012), METAL, (.09, .085, .08), "xXZz", 0.6)
                    for k in (1.0, 1.65, 2.35): m.box((x + a, y + k, 0.0), (x + a + w, y + k + 0.02, 0.014), METAL, (.09, .085, .08), "yYZz", 0.6)
                if c["ac"] and lod < 2: u = x + a + (0.05 if c["swap"] else w - 0.85); m.box((u, y + 0.3, 0.12), (u + 0.8, y + 0.85, 0.42), METAL, (.34, .335, .31), "xXyYZ", 0.7); m.quad((u + 0.08, y + 0.35, 0.425), X, Y, 0.45, 0.45, METAL, (.05, .05, .05))
                if c["dish"] and lod < 2:
                    with m.push((x + W - 0.4, y + 1.5, 0.35), rot_y(35) @ rot_x(-25)):
                        dish(m, lod)
        x += W
    m.seed = 0.5


def section(rng, look, lod, first, last, P, floors=5, nine=False, lit=1.0, plate=None, ladder=False, num=0):
    """Подъезд целиком, x от 0 до длины, середина глубины z=0. Парадная сторона +Z."""
    m = Mesh(); bays = BAYS9 if nine else BAYS5; L = sum(bays); D = D9 if nine else D5; top = F0 + floors * H
    lay, tint, base = look["lay"], look["tint"], look["base"]
    with m.push((0, 0, D / 2)): facade(m, P[0], bays, floors, 2, look, lod, nine, lit, look["door"], num, plate)
    with m.push((L, 0, -D / 2), rot_y(180)): facade(m, P[1], bays, floors, -1, look, lod, nine)
    ends = ([(rot_y(-90), (0, 0, -D / 2))] if first else []) + ([(rot_y(90), (L, 0, D / 2))] if last else [])
    for k, (R, at) in enumerate(ends):
        with m.push(at, R):
            m.quad((0, 0, 0.05), X, Y, D, F0, PLASTER, base, grime=0.5); m.quad((0, F0, 0.05), X, -Z, D, 0.05, CONC, base)
            for i in range(floors):
                for j in range(2): m.seed = (i * 0.37 + j * 0.51 + k * 0.2) % 1; m.quad((j * D / 2, F0 + i * H, 0), X, Y, D / 2, H, lay, np.array(look.get("end", tint)) * (0.95 + 0.1 * m.seed), (j * D / 2, F0 + i * H), (0, 0, D / 2, H), lambda x, y, i=i: 0.2 + 0.5 * (i == floors - 1) * (y > 1) + 0 * x)
            if lod < 2:
                m.tube([(D - 0.35, 0.3, 0.13), (D - 0.35, top, 0.13)], 0.06, METAL, (.16, .165, .165), 8 if lod == 0 else 5, grime=0.7); m.tube([(D - 0.35, 0.3, 0.13), (D - 0.35, 0.12, 0.32)], 0.06, METAL, (.16, .165, .165), 6)
                if plate: m.sign((0.5, 3.0, 0.02), X, Y, 1.3, 0.33, plate)
                m.patch((2.2, .95, 0.004), X, 4.2, 1.35, np.array(look.get("end", tint)) * (.80 if k else 1.18), 11 + k + floors, off=.008); m.patch((7.0, .4, .054), X, 1.8, 1.0, np.array(base) * 1.25, 5 + k, off=.008)
            if ladder and lod < 2:
                for s in (3.0, 3.55): m.box((s, 2.4, 0.18), (s + 0.04, top + 1.0, 0.22), METAL, (.12, .10, .085), "xXzZ", 0.6)
                for q in range(int((top - 1.6) / (0.35 if lod == 0 else 0.7))): y = 2.5 + q * (0.35 if lod == 0 else 0.7); m.box((3.04, y, 0.19), (3.55, y + 0.02, 0.21), METAL, (.12, .10, .085), "yYzZ" if lod == 0 else "zZ", 0.6)
    m.seed = 0.4
    # крыша: карниз, ковёр, вентиляция, выход, антенны
    o = 0.32; a, b = (-o if first else 0), (L + o if last else L); c = (.21, .205, .195); F = "yZz" + ("x" if first else "") + ("X" if last else "")
    m.box((a, top, -D / 2 - o), (b, top + 0.28, D / 2 + o), CONC, c, F, 0.8); m.quad((a, top + 0.28, D / 2 + o), X, -Z, b - a, D + 2 * o, BITUM, (.045, .046, .044))
    r = top + 0.28
    for vx in (3.2, L - 3.2 - 0.9):
        m.box((vx, r, -0.6), (vx + 0.9, r + 1.1, 0.1), BRICK if look.get("vent") else CONC, (.18, .165, .15), "xXzZ", 0.5); m.box((vx - 0.1, r + 1.1, -0.7), (vx + 1.0, r + 1.18, 0.2), CONC, (.18, .175, .165), "xXyYzZ", 0.6)
    w = L / 2
    if nine: m.box((w - 2.6, r, -2.6), (w + 2.6, r + 2.9, 2.4), lay, tint, "xXzZ", 0.6); m.box((w - 2.8, r + 2.9, -2.8), (w + 2.8, r + 3.1, 2.6), CONC, c, "xXyYzZ", 0.6)
    else: m.box((w - 1.3, r, 0.6), (w + 1.3, r + 1.9, 3.2), CONC, (.19, .185, .175), "xXzZ", 0.6); m.box((w - 1.45, r + 1.9, 0.45), (w + 1.45, r + 2.02, 3.35), CONC, c, "xXyYzZ", 0.6)
    q = np.random.default_rng(int(L * 100) + floors + first * 7 + last * 13 + int(P[0][0, 0]["seed"] * 1e6))
    for k in range(3):
        ax, az, h = q.uniform(1, L - 1), q.uniform(-3, 3), q.uniform(2.2, 4.0); t = 0.02 if lod == 0 else 0.03
        m.box((ax - t, r, az - t), (ax + t, r + h, az + t), METAL, (.09, .09, .09), "xXzZ")
        if lod < 2:
            with m.push((ax, r + h * 0.93, az), rot_y(q.uniform(0, 180))):
                m.box((-0.7, -0.012, -0.012), (0.7, 0.012, 0.012), METAL, (.09, .09, .09), "yYzZ")
                for u in range(6): s = 0.42 - 0.035 * u; e = -0.65 + u * 0.26; m.box((e - 0.007, -0.007, -s), (e + 0.007, 0.007, s), METAL, (.09, .09, .09), "xXyY")
    if lod == 0 and not nine:  # газовая труба по фасаду
        y = F0 + H + 0.12; z = D / 2 + 0.09; m.tube([(0.02, y, z), (6.35, y, z)], 0.028, METAL, (.27, .20, .055), 6, grime=0.4); m.tube([(9.05, y, z), (L - 0.02, y, z)], 0.028, METAL, (.27, .20, .055), 6, grime=0.4)
        for u in (1.6, 4.8, 10.6, 13.8): m.tube([(u - 1.25, y, z), (u - 1.25, y - 1.2, z), (u - 1.25, y - 1.2, z - 0.1)], 0.014, METAL, (.27, .20, .055), 5)
    return m
