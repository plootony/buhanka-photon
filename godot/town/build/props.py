"""Мелочь городка. Каждая функция возвращает сетку у начала координат, лицом к +Z; lod 0 — вблизи, 1 — подальше."""
from kit import *

con = (.22, .215, .20); steel = (.13, .135, .135); rust = (.12, .075, .05)


def lamp(lod):
    """Фонарный столб: бетонная стойка, труба, плоская «кобра». Голова в (0, 8.35, 2.1)."""
    m = Mesh(); n = 8 if lod == 0 else 5
    m.tube([(0, 0, 0), (0, 3, 0), (0, 7.6, 0)], 0.10, CONC, (.20, .195, .185), n, grime=0.5); m.box((-.13, 0, -.13), (.13, 0.25, .13), CONC, con, "xXYzZ", .8) if lod == 0 else None
    m.tube([(0, 7.0, 0.09), (0, 7.95, 0.12), (0, 8.28, 0.5), (0, 8.42, 1.5)], 0.032, METAL, steel, 6 if lod == 0 else 4)
    if lod == 0: [m.box((-.115, y, -.115), (.115, y + .05, .125), METAL, steel, "xXyYzZ") for y in (7.05, 7.5)]; m.box((-.09, 1.0, .09), (.09, 1.35, .125), METAL, (.12, .125, .12), "xXyYZ")
    with m.push((0, 8.42, 1.45), rot_x(-6)):
        for a, b, w0, w1, h0, h1 in ((0, .25, .06, .13, .05, .09), (.25, .75, .13, .13, .09, .07)):
            P = [(-w0, 0, a), (w0, 0, a), (w1, 0, b), (-w1, 0, b), (-w0 * .6, h0, a), (w0 * .6, h0, a), (w1 * .6, h1, b), (-w1 * .6, h1, b)]; c = (.16, .165, .165)
            for f in ((4, 7, 6, 5), (0, 4, 5, 1)[::-1], (1, 5, 6, 2)[::-1], (3, 2, 6, 7), (0, 3, 7, 4), (0, 1, 2, 3)):
                q = [np.array(P[i], float) for i in f]; nn = np.cross(q[1] - q[0], q[2] - q[1]); L = np.linalg.norm(nn)
                m.raw(q, nn / L, X, [(p[0], p[2]) for p in q], [0, 2, 1, 0, 3, 2], METAL, c)
        m.pane((-.09, -.012, .32), X, Z, .18, .38, 5, seeds=(.5, .5, .5))
    return m


def lock(m, x, y, z):
    """Накладка и навесной замок, лицом к +Z."""
    m.box((x - .11, y, z), (x + .11, y + .045, z + .012), METAL, rust, "xXyYZ"); m.box((x - .04, y - .10, z + .012), (x + .04, y - .02, z + .045), METAL, (.16, .155, .14), "xXyYZ"); m.tube([(x - .025, y - .03, z + .028), (x - .02, y + .03, z + .028), (x + .02, y + .03, z + .028), (x + .025, y - .03, z + .028)], .007, METAL, (.2, .2, .2), 4)


def sack(m, x, z, r, tint, y=0.0):
    """Мешок с мусором."""
    m.loft([(x, y - .02, z), (x + .02, y + r * .35, z), (x, y + r * .9, z + .02), (x + .03, y + r * 1.35, z), (x + .05, y + r * 1.65, z)], [r * .75, r, r * .72, r * .14, r * .22], PLASTER, tint, 9, .3)


def kiosk(lod, open_):
    """3,2 × 2,4 × 2,7 м; витрина на +Z."""
    m = Mesh(); W, D, HH = 3.2, 2.4, 2.6; x0 = -W / 2; body = (.115, .165, .175) if open_ else (.20, .185, .135); low = 0.95
    m.box((x0 - .05, 0, -D / 2 - .05), (x0 + W + .05, .14, D / 2 + .05), CONC, con, "xXYzZ", .8)
    m.box((x0, .14, -D / 2), (x0 + W, HH, D / 2), METAL, body, "xXz", .5); m.quad((x0, .14, D / 2), X, Y, W, low - .14, METAL, body, grime=lambda x, y: .8 - .4 * y)
    for x in (x0, x0 + W - .10): m.quad((x, low, D / 2), X, Y, .10, HH - low, METAL, body)
    m.quad((x0 + .1, 2.15, D / 2), X, Y, W - .2, HH - 2.15, METAL, body)
    if lod == 0:
        for x in np.arange(x0, x0 + W + .01, W / 4): m.box((x - .02, .14, D / 2 - .01), (x + .02, low, D / 2 + .018), METAL, tuple(q * .8 for q in body), "xXZ"); m.box((x - .02, .14, -D / 2 - .018), (x + .02, HH, -D / 2 + .01), METAL, tuple(q * .8 for q in body), "xXz")
    if open_:
        m.pane((x0 + .1, low, D / 2 - .05), X, Y, W - .2, 1.2, 2, (0, W), 1.0, 0.0, (0, .3, .5)); m.quad((x0 + .1, low, D / 2), X, -Z, W - .2, .05, METAL, body)
        if lod == 0:
            for x in np.linspace(x0 + .1, x0 + W - .1, 13): m.box((x - .008, low, D / 2 + .01), (x + .008, 2.15, D / 2 + .026), METAL, (.10, .10, .095), "xXzZ")
            for y in (low + .02, 1.55, 2.12): m.box((x0 + .1, y, D / 2 + .008), (x0 + W - .1, y + .02, D / 2 + .024), METAL, (.10, .10, .095), "yYzZ")
            m.box((.35, low - .05, D / 2), (1.05, low - .01, D / 2 + .28), METAL, (.2, .2, .2), "xXyYZ"); m.sign((-1.3, low + .1, D / 2 + .03), X, Y, .26, .4, "times"); m.sign((x0 + W + .012, 1.1, .5), -Z, Y, .7, .7, "board")
    else:
        m.quad((x0 + .1, low, D / 2 + .01), X, Y, W - .2, 1.2, IRON, (.15, .155, .15), grime=.7)
        if lod == 0: m.box((x0 + .1, 1.5, D / 2 + .01), (x0 + W - .1, 1.56, D / 2 + .04), METAL, rust, "yYZ"); m.box((-.05, 1.44, D / 2 + .02), (.05, 1.56, D / 2 + .07), METAL, (.05, .05, .05)); m.sign((.4, 1.15, D / 2 + .035), X, Y, .5, .5, "board")
        if lod == 0:
            for y in np.arange(low + .1, 2.1, .115): m.box((x0 + .12, y, D / 2 + .01), (x0 + W - .12, y + .022, D / 2 + .026), IRON, (.135, .14, .135), "yYZ", .6)  # рёбра роллеты
            lock(m, 0, 1.44, D / 2 + .045); m.ads((x0 + .2, .3, D / 2), X, 2.4, .4, 7, 4); m.patch((x0 + W, .5, .9), -Z, 1.6, 1.2, (.17, .175, .16), 9); m.ads((x0 + W, 1.0, -.2), -Z, .5, .6, 3, 8)
            m.box((x0 + W, 1.7, .55), (x0 + W + .16, 2.15, .9), METAL, (.16, .17, .165), "XyYzZ", .6); m.tube([(x0 + W + .05, 2.15, .72), (x0 + W + .05, HH, .72)], .014, METAL, (.05, .05, .05), 5)
            m.box((x0 - .55, 0, .35), (x0 - .1, .32, .8), WOOD, (.13, .105, .075), "xXYzZ", .6); m.box((x0 - .5, .32, .4), (x0 - .12, .6, .74), WOOD, (.11, .09, .065), "xXYzZ", .5); sack(m, x0 + W + .35, -.5, .28, (.035, .035, .04))
    m.box((x0 - .25, HH, -D / 2 - .15), (x0 + W + .25, HH + .1, D / 2 + .55), METAL, tuple(q * .7 for q in body), "xXyzZ", .6); m.quad((x0 - .25, HH + .1, D / 2 + .55), X, -Z, W + .5, D + .7, BITUM, (.05, .05, .048))
    s = "food" if open_ else "shoes"; m.box((x0 + .1, HH + .1, D / 2 + .35), (x0 + W - .1, HH + .56, D / 2 + .45), METAL, (.12, .12, .115), "xXYzZ"); m.sign((x0 + .16, HH + .13, D / 2 + .462), X, Y, W - .32, .40, s)
    if lod == 0: m.box((x0 - .02, .14, -.6), (x0 + .0, 2.1, .2), METAL, tuple(q * .7 for q in body), "xzZY"); m.box((x0 - .5, 0, -.6), (x0 - .02, .12, .2), CONC, con, "xYzZ")
    if open_: m.lamps += [(v3(0, 2.35, D / 2 + .5), 1.5), (v3(0, HH + .75, D / 2 + 1.0), 1.0)]  # полка и вывеска
    return m


def stop(lod):
    """Остановка: бетонные стены с мозаикой, толстая плита, лавка."""
    m = Mesh(); W, D = 5.2, 2.0; x0 = -W / 2; c = (.23, .225, .21); t = .16
    m.box((x0 - .4, 0, -D / 2 - .3), (x0 + W + .4, .12, D / 2 + .7), CONC, con, "xXYzZ", .6)
    m.box((x0, .12, -D / 2), (x0 + W, 2.35, -D / 2 + t), CONC, c, "xXz", .5); m.sign((x0 + t, .55, -D / 2 + t), X, Y, W - 2 * t, 1.75, (0, 0, 1024, 420), lay=MOSAIC); m.quad((x0 + t, .12, -D / 2 + t), X, Y, W - 2 * t, .43, CONC, c, grime=.8); m.quad((x0 + t, 2.3, -D / 2 + t), X, Y, W - 2 * t, .05, CONC, c)
    for s in (-1, 1):  # боковые стены со скошенным краем
        for f in (-1, 1):
            x = s * (W / 2) if f == s else s * (W / 2 - t); z1 = D / 2 - .15; z0 = -D / 2; q = [(x, .12, z0), (x, .12, z1), (x, 2.35, z1 - .5), (x, 2.35, z0)]
            if f < 0: q = [q[i] for i in (0, 1, 2, 3)]
            else: q = [q[i] for i in (1, 0, 3, 2)]
            uv = [((p[2] - z0) * .45 * (1 if f < 0 else -1), -1 + p[1] * .2) for p in q]
            m.raw(q, (f, 0, 0), (0, 0, 1 if f < 0 else -1), uv if f != s else [(p[2], p[1]) for p in q], [0, 2, 1, 0, 3, 2], MOSAIC if f != s else CONC, (1, 1, 1) if f != s else c, None, .3)
        a, b = sorted((s * W / 2, s * (W / 2 - t))); q = [(a, .12, z1), (b, .12, z1), (b, 2.35, z1 - .5), (a, 2.35, z1 - .5)]; m.raw(q, (0, .219, .976), X, [(p[0], p[1]) for p in q], [0, 2, 1, 0, 3, 2], CONC, c)
    # крыша с уклоном назад, выступает вперёд
    with m.push((0, 2.35, 0), rot_x(-5)): m.box((x0 - .35, 0.02, -D / 2 - .25), (x0 + W + .35, .24, D / 2 + .55), CONC, (.215, .21, .195), "xXyzZ", .85); m.quad((x0 - .35, .24, D / 2 + .55), X, -Z, W + .7, D + .8, BITUM, (.05, .054, .046))
    with m.push((0, 2.35, 0), rot_x(-5)): m.sign((-1.0, .26, D / 2 + .5), X, Y, 2.0, .5, "stop"); m.box((-1.02, .24, D / 2 + .44), (1.02, .78, D / 2 + .49), METAL, (.15, .15, .145), "xXYz")
    if lod == 0:
        for z in (-.62, -.47, -.32): m.box((-1.9, .52, z), (1.1, .56, z + .12), WOOD, (.13, .10, .07), "xXyYzZ", .3)
        for x in (-1.7, -.4, .9): m.box((x - .06, .12, -.62), (x + .06, .52, -.22), CONC, con, "xXzZ", .6)
    else: m.box((-1.9, .5, -.62), (1.1, .56, -.2), WOOD, (.13, .10, .07), "xXyYzZ")
    m.sign((x0 + W - t - .006, 1.0, .1), -Z, Y, .55, .82, "times"); urn(m, 2.0, 1.15, lod)
    if lod == 0:
        m.ads((x0 + .02, 1.0, D / 2 - .42), X, .06, .8, 3, 2); m.ads((x0, .9, .3), -Z * -1, .8, .7, 6, 3); m.patch((x0 + W, .5, .5), -Z, 1.1, 1.1, (.19, .19, .175), 6)
        r = np.random.default_rng(6)
        for k in range(16): x, z = r.uniform(-2.3, 2.3), r.uniform(-.75, .9); m.push((x, .122, z), rot_y(r.uniform(0, 180))); m.box((0, 0, 0), (r.uniform(.03, .16), .006 + .02 * (k % 5 == 0), r.uniform(.02, .11)), PEEL, [(.26, .255, .24), (.12, .06, .04), (.07, .09, .12), (.17, .14, .09)][k % 4], "xXYzZ", 0); m.pop()
        for x, z in ((1.62, -.55), (1.7, -.5), (-2.1, -.6)): m.tube([(x, .12, z), (x, .27, z), (x, .31, z), (x, .38, z)], .028, METAL, (.05, .075, .045), 7)
    return m


def urn(m, x, z, lod=0, y=.0):
    n = 10 if lod == 0 else 6
    m.tube([(x, y + .08, z), (x, y + .62, z)], .19, CONC, (.24, .235, .22), n, grime=.6); m.tube([(x, y + .0, z), (x, y + .09, z)], .13, CONC, con, n)
    if lod == 0: m.tube([(x, y + .62, z), (x, y + .3, z)], .15, CONC, (.05, .05, .05), n)


def bus_sign(lod):
    m = Mesh(); m.tube([(0, 0, 0), (0, 2.9, 0)], .035, METAL, (.22, .22, .21), 7 if lod == 0 else 4); m.box((-.24, 2.1, .035), (.24, 2.82, .055), METAL, (.2, .2, .2), "xXyYz"); m.sign((-.24, 2.1, .058), X, Y, .48, .72, "bus"); return m


def garage(lod, i):
    """Гараж-ракушка: гнутый профлист."""
    m = Mesh(); W, D = 3.0, 5.6; tint = [(.19, .195, .20), (.13, .16, .135), (.205, .16, .115)][i % 3]
    prof = [(-1.5, 0), (-1.5, .9), (-1.36, 1.55), (-.98, 1.98), (-.45, 2.16), (.45, 2.16), (.98, 1.98), (1.36, 1.55), (1.5, .9), (1.5, 0)]
    if lod: prof = [prof[k] for k in (0, 1, 3, 4, 5, 6, 8, 9)]
    l = 0; pos, nrm, uv = [], [], []
    for k, p in enumerate(prof):
        a, b = np.array(prof[max(k - 1, 0)]), np.array(prof[min(k + 1, len(prof) - 1)]); d = (b - a) / np.linalg.norm(b - a); n = (-d[1], d[0], 0); l += np.linalg.norm(np.array(p) - prof[max(k - 1, 0)])
        for z in (D / 2, -D / 2): pos.append((p[0], p[1], z)); nrm.append(n); uv.append((z, l))
    k = np.arange(len(prof) - 1)[:, None] * 2; m.raw(pos, nrm, (0, 0, 1), uv, (k + np.array([0, 1, 3, 0, 3, 2])).ravel(), IRON, tint, None, .55)
    for z, s in ((D / 2 - .06, 1), (-D / 2 + .03, -1)):  # торцы: веер
        pos = [(p[0] * s, p[1], z) for p in prof]; n = len(prof); j = np.arange(1, n - 1); m.raw(pos, (0, 0, s), (s, 0, 0), [(p[1], p[0]) for p in prof], np.stack([0 * j, j, j + 1], -1).ravel(), IRON if s > 0 else METAL, tuple(q * .85 for q in tint), None, .6)
    if lod == 0:
        z = D / 2 - .06; f = tuple(q * .62 for q in tint); g = [(1.30, 1.55), (.85, 2.0), (0, 2.1)]
        for x in (-1.3, -.85, 0, .85, 1.3): h = dict(g)[abs(x)]; m.box((x - .03, .03, z), (x + .03, h, z + .035), METAL, f, "xXZ", .7)
        for y, w in ((.08, 1.46), (.92, 1.46), (1.5, 1.34)): m.box((-w, y, z), (w, y + .06, z + .03), METAL, f, "yYZ", .7)
        for k in range(len(prof) - 1): m.tube([(prof[k][0] * .985, prof[k][1] * .985, D / 2), (prof[k + 1][0] * .985, prof[k + 1][1] * .985, D / 2)], .035, METAL, f, 5)
        lock(m, .16, .78, z + .035); m.box((-.35, .60, z + .03), (-.12, .63, z + .07), METAL, rust, "xXyYZ"); m.sign((.32, 1.12, z + .012), X, Y, .34, .17, f"d{i + 3}")
        m.box((-1.4, 0, D / 2), (1.4, .05, D / 2 + .7), CONC, con, "xXYZ", .8); m.box((.9, .05, D / 2 + .1), (1.3, .24, D / 2 + .3), SILIC, (.2, .19, .175), "xXYzZ", .6)
        if i % 2: m.patch((-1.1, .25, z + .004), X, 1.5, .55, tuple(q * 1.25 for q in tint), i, off=.004)
        m.box((-1.56, 0, D / 2 - .1), (-1.48, .95, D / 2 + .01), METAL, steel, "xXYZ"); m.box((1.48, 0, D / 2 - .1), (1.56, .95, D / 2 + .01), METAL, steel, "xXYZ")
    return m


def brick_garages(rng, n, lod):
    """Ряд кирпичных гаражей воротами к +Z, x от 0."""
    m = Mesh(); W, D, HH = 3.4, 6.0, 2.75; L = n * W; c = (.20, .19, .175)
    m.quad((L, 0, -D / 2), -X, Y, L, HH, SILIC, c, grime=lambda x, y: .8 - .25 * y, cut=(n, 1)); m.quad((0, 0, -D / 2), Z, Y, D, HH, SILIC, c, grime=.5); m.quad((L, 0, D / 2), -Z, Y, D, HH, SILIC, c, grime=.5)
    for i in range(n):
        x = i * W; m.seed = (i * .37) % 1; br = SILIC if rng.random() < .7 else BRICK; q = c if br == SILIC else (.17, .09, .065); h = HH + (0 if rng.random() < .7 else .25); t = [(.085, .12, .095), (.13, .055, .04), (.10, .12, .14), (.13, .125, .115), (.075, .06, .05)][rng.integers(5)]
        for a, b, y0, y1 in ((0, .4, 0, h), (3.0, 3.4, 0, h), (.4, 3.0, 2.25, h)): m.quad((x + a, y0, D / 2), X, Y, b - a, y1 - y0, br, q, (a + x, y0), grime=.5)
        if h > HH: m.box((x, HH, -D / 2), (x + W, h, D / 2), br, q, "xXz")
        z = D / 2 - .14; m.quad((x + .4, 0, z), X, Y, 2.6, 2.25, METAL, t, grime=lambda x, y: .9 - .3 * y)
        for a, o in ((x + .4, X), (x + 3.0, -X)): m.quad((a, 0, D / 2 if o is X else z), -Z if o is X else Z, Y, .14, 2.25, br, q)
        m.quad((x + .4, 2.25, z), X, Z, 2.6, .14, CONC, con); m.quad((x, h, D / 2 + .12), X, -Z, W, D + .24, BITUM, (.046, .048, .044)); m.box((x, h - .14, D / 2), (x + W, h, D / 2 + .12), CONC, con, "xXyZ", .8)
        if lod == 0:
            for a in (.42, 1.68, 1.72, 2.94): m.box((x + a, .05, z), (x + a + .045, 2.2, z + .03), METAL, tuple(k * .8 for k in t), "xXZ")
            for b in (.35, 1.9): m.box((x + .42, b, z), (x + 2.98, b + .05, z + .028), METAL, tuple(k * .8 for k in t), "yYZ")
            m.box((x + 1.55, 1.0, z + .02), (x + 1.85, 1.09, z + .05), METAL, rust, "xXyYZ")
            lock(m, x + 1.7, 1.2, z + .03); m.sign((x + 2.2, 1.5, z + .032), X, Y, .36, .18, f"d{i}")
            for b in (.35, 1.9):
                for a in (.40, 2.9): m.box((x + a, b - .02, z + .02), (x + a + .1, b + .08, z + .06), METAL, rust, "xXyYZ")
            if rng.random() < .5: m.tube([(x + 2.6, h, -1), (x + 2.6, h + .7, -1)], .06, METAL, rust, 6)
    return m


def garage_back(lod):
    """Тыл кирпичного ряда на 10 боксов: столбы, закраски, продухи, прислонённый хлам. Лицо к +Z, x от 0."""
    m = Mesh(); W, HH = 3.4, 2.75; c = (.20, .19, .175); r = np.random.default_rng(21)
    for i in range(11): m.box((i * W - .2, 0, 0), (i * W + .2, HH - .12, .13), SILIC, tuple(q * r.uniform(.85, 1.05) for q in c), "xXYZ", .7)
    m.box((-.1, HH - .14, 0), (10 * W + .1, HH + .02, .2), CONC, con, "xXyYZ", .9)
    for i in (0, 2, 3, 5, 8, 9): m.patch((i * W + .45, .5, 0), X, 2.4, 1.5, [(.205, .20, .18), (.16, .165, .16), (.185, .16, .13)][i % 3], i + 30, off=.012)
    if lod: return m
    for i in range(10): x = i * W + 1.5; m.box((x, 2.15, 0), (x + .28, 2.4, .02), METAL, (.05, .05, .048), "xXyYZ"); [m.box((x, 2.17 + k * .06, .02), (x + .28, 2.19 + k * .06, .035), METAL, rust, "yYZ") for k in range(4)]
    for i in (1, 6): m.push((i * W + .6, 0, .75), rot_x(-17)); m.box((0, 0, -.03), (1.1, 2.0, .01), IRON, (.14, .12, .10), "xXYzZ", .7); m.box((.5, 0, .03), (1.75, 1.75, .06), IRON, (.12, .125, .12), "xXYzZ", .7); m.pop()
    for k in range(5): m.push((4 * W + .5 + k * .16, 0, .8 + .05 * k), rot_x(-20)); m.box((0, 0, -.02), (.13, 2.5 - k * .2, .02), WOOD, (.12, .10, .075), "xXYzZ", .5, "y"); m.pop()
    for k in range(4): y = .02 + k * .19; m.tube([(7 * W + .8 + .29 * math.cos(a) + .03 * (k % 2), y + .09, .5 + .29 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 13)], .095, PLASTER, (.032, .032, .034), 7, grime=.5)
    for k in range(9): m.box((9 * W + .4 + (k % 3) * .27, (k // 3) * .13, .3), (9 * W + .65 + (k % 3) * .27, .12 + (k // 3) * .13, .42 + .05 * (k % 2)), SILIC, c, "xXYzZ", .6)
    return m


def fence(lod, i=0):
    """ПО-2: плита 3 × 2,4 м, ромбы. От x=0 вдоль X, лицо с обеих сторон."""
    m = Mesh(); W, HH = 2.98, 2.35; c = (.225, .22, .205); m.seed = [.2, .5, .8][i]
    for s in (1, -1):
        z = .05 * s; o = np.array([0 if s > 0 else W, 0, z]); a = X * s
        rim = .14
        if lod: m.quad(o + a * 0, a, Y, W, HH, CONC, tuple(q * .92 for q in c), grime=lambda x, y: .75 - .2 * y); continue
        for u, v, w, h in ((0, 0, W, .25), (0, HH - rim, W, rim), (0, .25, rim, HH - .25 - rim), (W - rim, .25, rim, HH - .25 - rim)): m.quad(o + a * u + Y * v, a, Y, w, h, CONC, c, (u, v), grime=.75 - .2 * v)
        nx, ny = 6, 4; dx, dy = (W - 2 * rim) / nx, (HH - .25 - rim) / ny; n = np.cross(a, Y)
        P = lambda u, v, d: o + a * (rim + u) + Y * (.25 + v) + n * d
        for p in range(nx):
            for q in range(ny):  # ромб-пирамидка в каждой клетке, углы на нуле
                C = P((p + .5) * dx, (q + .5) * dy, .045); K = [P((p + .5) * dx, q * dy, 0), P((p + 1) * dx, (q + .5) * dy, 0), P((p + .5) * dx, (q + 1) * dy, 0), P(p * dx, (q + .5) * dy, 0)]; Q = [P(p * dx, q * dy, .02), P((p + 1) * dx, q * dy, .02), P((p + 1) * dx, (q + 1) * dy, .02), P(p * dx, (q + 1) * dy, .02)]
                for e in range(4):
                    for t in ((K[e], K[(e + 1) % 4], C), (K[e - 1], Q[e], K[e])):
                        nn = np.cross(t[1] - t[0], t[2] - t[0]); nn /= np.linalg.norm(nn); y = t[0][1]; m.raw(t, nn, a, [((k - o) @ a, k[1]) for k in t], [0, 2, 1], CONC, c, None, max(.2, .75 - .25 * y))
    m.box((0, 0, -.05), (W, HH, .05), CONC, c, "xXY", .7); m.box((-.12, -.1, -.22), (.14, .28, .22), CONC, con, "xXYzZ", .9)
    return m


def hut(lod):
    """Трансформаторная будка 4,4 × 4,2 × 4 м."""
    m = Mesh(); W, D, HH = 4.4, 4.2, 3.9; a = W / 2; b = D / 2; c = (.19, .18, .165)
    m.box((-a, .3, -b), (a, HH, b), SILIC, c, "xXzZ", .4); m.box((-a - .06, 0, -b - .06), (a + .06, .3, b + .06), CONC, con, "xXYzZ", .8); m.box((-a - .25, HH, -b - .25), (a + .25, HH + .18, b + .25), CONC, con, "xXyzZ", .8); m.quad((-a - .25, HH + .18, b + .25), X, -Z, W + .5, D + .5, BITUM, (.05, .05, .046))
    for x, t in ((-1.9, (.10, .115, .12)), (.3, (.11, .10, .085))):
        m.box((x, .3, b), (x + 1.6, 2.5, b + .05), METAL, t, "xXYZ", .6); m.sign((x + .62, 1.6, b + .055), X, Y, .34, .34, "volt")
        if lod == 0: m.box((x + .78, .35, b + .05), (x + .82, 2.45, b + .065), METAL, (.05, .05, .05), "xXZ"); [m.box((x + .15, .5 + k * .09, b + .05), (x + .65, .54 + k * .09, b + .075), METAL, tuple(q * .8 for q in t), "yYZ") for k in range(6)]
    m.sign((a + .012, 2.2, .3), -Z, Y, .6, .6, "four"); m.patch((-a, .6, -1.6), Z, 2.6, 1.6, (.15, .16, .15), 3, off=.012); m.patch((a, .5, -.1), -Z, 1.6, 1.3, (.215, .20, .17), 4, off=.012)
    m.box((-a - .02, 2.75, -b - .02), (a + .02, 2.95, b + .02), SILIC, (.15, .10, .08), "xXzZ", .5)
    for s in (-1, 1):  # жалюзи сбоку
        x = s * a; q = sorted((x, x + s * .03)); m.box((q[0], 3.1, -.6), (q[1], 3.6, .6), METAL, (.05, .05, .048), "xXyYzZ")
        for k in range(6 if lod == 0 else 0): q = sorted((x + s * .03, x + s * .06)); m.box((q[0], 3.13 + k * .08, -.6), (q[1], 3.16 + k * .08, .6), METAL, (.13, .13, .12), "xXyYzZ", .7)
    if lod == 0:
        lock(m, -1.1, 1.35, b + .065); lock(m, 1.1, 1.35, b + .065); m.box((-2.1, 0, b + .06), (2.1, .16, b + 1.0), CONC, con, "xXYZ", .8); m.ads((-.25, 1.0, b), X, .2, .9, 5, 12); m.tube([(a + .05, 0, -1.5), (a + .05, 3.4, -1.5)], .04, METAL, (.12, .125, .12), 6); m.box((-a - .3, HH - .02, b + .2), (a + .3, HH + .05, b + .33), METAL, (.15, .15, .145), "xXyYZ", .8); m.tube([(-a - .1, HH, b + .2), (-a - .06, .3, b + .1), (-a - .06, .1, b + .3)], .05, METAL, (.15, .15, .145), 7)
    for x in (-1, 0, 1): m.tube([(x, HH - .4, -b), (x, HH - .4, -b - .35), (x, HH - .2, -b - .35)], .05, CONC, (.24, .2, .17), 6)
    return m


def pipes(lod, path):
    """Теплотрасса: две трубы в обмотке по точкам (x, y, z), опоры каждые 5 м."""
    m = Mesh(); P = [v3(*p) for p in path]
    for k, off in enumerate((-.36, .36)):
        Q = []
        for i, p in enumerate(P):
            d = (P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)]) * (1, 0, 1); d /= max(np.linalg.norm(d), 1e-6); Q.append(p + np.array([-d[2], 0, d[0]]) * off)
        S = []
        for p, q in zip(Q[:-1], Q[1:]):
            n = max(1, int(np.linalg.norm(q - p) / (2.2 if lod == 0 else 9))); S += [p + (q - p) * i / n for i in range(n)]
        S.append(Q[-1]); rng = np.random.default_rng(5 + k)
        for i in range(len(S) - 1):
            m.seed = rng.random(); g = rng.random(); t = (.235, .235, .225) if g < .72 else (.15, .12, .09) if g < .9 else (.075, .055, .045); r = .27 if g < .9 else .17
            m.tube([S[i], S[i + 1]], r, METAL if g < .72 else PLASTER, t, 12 if lod == 0 else 7, True, grime=.55)
            if lod == 0:
                d = (S[i + 1] - S[i]); L = np.linalg.norm(d)
                for u in (.03, .5): m.tube([S[i] + d * u, S[i] + d * (u + .045 / L)], r + .012, METAL, (.10, .09, .08), 12, True)
    if lod == 0:  # задвижки и лохмотья обмотки
        r = np.random.default_rng(9)
        for j, (p, q) in enumerate(zip(P[:-1], P[1:])):
            L = np.linalg.norm(q - p)
            if abs(p[1] - q[1]) > .3 or L < 12 or p[1] > 2: continue
            d = (q - p) / L; yaw = math.degrees(math.atan2(-d[2], d[0]))
            for off in (-.36, .36):
                with m.push(p + d * (L * .5 + off * 1.5), rot_y(yaw)):
                    with m.push((0, 0, off)):
                        for x in (-.32, .26): m.tube([(x, 0, 0), (x + .06, 0, 0)], .36, METAL, rust, 12, True)
                        m.box((-.16, -.2, -.2), (.16, .52, .2), METAL, (.11, .08, .06), "xXYzZ"); m.tube([(0, .5, 0), (0, 1.0, 0)], .025, METAL, steel, 6); m.tube([(.2 * math.cos(a), .92, .2 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 11)], .018, METAL, (.17, .06, .04), 5); m.box((-.2, .91, -.012), (.2, .93, .012), METAL, (.17, .06, .04)); m.box((-.012, .91, -.2), (.012, .93, .2), METAL, (.17, .06, .04))
            for k in range(int(L / 3)):
                with m.push(p + d * r.uniform(1, L - 1), rot_y(yaw)):
                    z = .36 * r.choice([-1, 1]) + .2; g = r.uniform(.15, .24); w = r.uniform(.12, .4); h = r.uniform(.2, .55); m.push((0, -.12, z), rot_x(r.uniform(-15, 15))); m.two((0, -h, .02), X, Y, w, h, PLASTER, (g, g, g * .95), grime=.6); m.pop()
    for p, q in zip(P[:-1], P[1:]):
        if abs(p[1] - q[1]) > .3: continue
        n = max(1, int(np.linalg.norm(q - p) / 5)); d = (q - p) / np.linalg.norm(q - p)
        for i in range(n):
            c = p + (q - p) * (i + .5) / n; yaw = math.degrees(math.atan2(-d[2], d[0]))
            with m.push((c[0], 0, c[2]), rot_y(yaw)):
                if c[1] < 2: m.box((-.18, -.2, -.75), (.18, c[1] - .27, .75), CONC, con, "xXYzZ", .8)
                else: m.box((-.12, -.2, -.62), (.12, c[1] - .27, -.38), METAL, rust, "xXzZ", .6); m.box((-.12, -.2, .38), (.12, c[1] - .27, .62), METAL, rust, "xXzZ", .6); m.box((-.1, c[1] - .45, -.7), (.1, c[1] - .27, .7), METAL, rust, "xXyYzZ")
    return m


def bench(lod):
    m = Mesh(); w = (.13, .115, .08)
    for z in ((-.2, -.05, .1) if lod == 0 else (-.2,)): m.box((-.95, .42, z), (.95, .46, z + (.12 if lod == 0 else .42)), WOOD, w, "xXyYzZ", .3)
    for y in ((.62, .78) if lod == 0 else (.62,)): m.box((-.95, y, -.28), (.95, y + (.11 if lod == 0 else .27), -.25), WOOD, w, "xXyYzZ", .3)
    for x in (-.75, .75): m.box((x - .05, 0, -.24), (x + .05, .42, .2), CONC, con, "xXzZ", .7); m.box((x - .02, .4, -.3), (x + .02, .9, -.28), METAL, steel, "xXzZ")
    return m


def bins(lod):
    """Площадка: три контейнера в кирпичной загородке."""
    m = Mesh(); m.box((-3, 0, -1.3), (3, .08, 1.3), CONC, con, "xXYzZ", .9); m.box((-3, .08, -1.3), (3, 1.4, -1.18), IRON, (.12, .10, .085), "xXYzZ", .7); m.box((-3, .08, -1.18), (-2.9, 1.4, .9), IRON, (.12, .10, .085), "xXYzZ", .7); m.box((2.9, .08, -1.18), (3, 1.4, .9), IRON, (.12, .10, .085), "xXYzZ", .7)
    for i, x in enumerate((-1.9, -.1, 1.75)):
        with m.push((x, .08, -.2 + .15 * i), rot_y((8, -4, 14)[i])):
            c = [(.075, .115, .085), (.085, .10, .115), (.075, .115, .085)][i]; a, b, h = .5, .42, 1.05; k = 1.22; B = [(-a, .1, b), (a, .1, b), (a, .1, -b), (-a, .1, -b)]; T = [(p[0] * k, h, p[2] * k) for p in B]
            for e in range(4):
                q = [v3(*B[e]), v3(*B[(e + 1) % 4]), v3(*T[(e + 1) % 4]), v3(*T[e])]; n = np.cross(q[1] - q[0], q[2] - q[0]); n /= np.linalg.norm(n); t = q[1] - q[0]; t /= np.linalg.norm(t); m.raw(q, n, t, [(0, 0), (1, 0), (1.1, 1), (-.1, 1)], [0, 2, 1, 0, 3, 2], METAL, c, None, .7); m.raw([p - n * .03 for p in q[::-1]], -n, -t, [(0, 0), (1, 0), (1.1, 1), (-.1, 1)], [0, 2, 1, 0, 3, 2], METAL, tuple(z * .4 for z in c), None, .7)
            for s in (-1, 1): m.box((-a * k - .03, h - .04, s * b * k - .03), (a * k + .03, h + .02, s * b * k + .03), METAL, c); m.box((s * a * k - .03, h - .04, -b * k), (s * a * k + .03, h + .02, b * k), METAL, c)
            m.quad((-a * 1.1, .72 - .1 * i, b * 1.1), X, -Z, 2 * a * 1.1, 2 * b * 1.1, PLASTER, (.05, .045, .04))
            if lod == 0: r = np.random.default_rng(i); [m.box(v3(u, .65 - .1 * i, w), v3(u + .28, .85 - .1 * i + .1 * r.random(), w + .25), PEEL, [(.03, .03, .032), (.25, .25, .24), (.14, .10, .06), (.06, .09, .13)][r.integers(4)]) for u, w in r.uniform((-.45, -.35), (.15, .05), (5, 2))]
    if lod == 0:
        for x, z, k, t in ((-2.45, 1.0, .3, (.035, .035, .04)), (-2.0, 1.15, .24, (.05, .06, .085)), (.75, .95, .27, (.035, .035, .04)), (3.4, .3, .3, (.12, .12, .115)), (3.55, .85, .22, (.035, .035, .04))): sack(m, x, z, k, t, .08 if abs(x) < 3 else 0)
        m.push((-4.2, 0, -.3), rot_y(24)); m.box((-1, .1, -.4), (1, .42, .4), PLASTER, (.16, .09, .06), "xXYzZ", .7); m.box((-1, .4, -.42), (1, .88, -.2), PLASTER, (.15, .085, .055), "xXYzZ", .6); [m.box((x, .1, -.42), (x + .18, .62, .42), PLASTER, (.13, .075, .05), "xXYzZ", .6) for x in (-1.1, .92)]; m.pop()  # выброшенный диван
        m.box((2.2, .08, .6), (2.75, .5, 1.0), WOOD, (.14, .11, .075)); m.box((-2.6, .08, .7), (-2.2, .3, 1.15), PEEL, (.035, .035, .038))
    return m


def rocket(lod):
    """Лазалка-ракета из гнутых труб."""
    m = Mesh(); R = [(0, .75), (1.2, .9), (2.4, .85), (3.4, .6), (4.2, .28), (4.8, .02)]; n = 8 if lod == 0 else 6; T = [(.20, .075, .05), (.10, .15, .19), (.24, .20, .10)]
    for k in range(n): a = 2 * math.pi * k / n; m.tube([(r * math.cos(a), y, r * math.sin(a)) for y, r in R], .022, METAL, T[k % 3], 6 if lod == 0 else 4)
    for y, r in ((.5, .81), (1.2, .9), (1.9, .88), (2.5, .83), (3.1, .69), (3.7, .48)): t = np.linspace(0, 2 * math.pi, 13 if lod == 0 else 7); m.tube([(r * math.cos(a), y, r * math.sin(a)) for a in t], .018, METAL, T[int(y * 2) % 3], 5 if lod == 0 else 4)
    for k in range(3):
        a = 2 * math.pi * k / 3 + .3; c, s = math.cos(a), math.sin(a); q = [v3(.85 * c, .2, .85 * s), v3(1.45 * c, 0, 1.45 * s), v3(1.4 * c, .5, 1.4 * s), v3(.88 * c, 1.4, .88 * s)]
        for f in (1, -1): p = q if f > 0 else q[::-1]; nn = np.cross(p[1] - p[0], p[2] - p[0]); nn /= np.linalg.norm(nn); m.raw(p, nn, Y, [(0, 0), (1, 0), (1, 1), (0, 1)], [0, 2, 1, 0, 3, 2], METAL, T[0], None, .6)
    return m


def slide(lod):
    m = Mesh(); c = (.12, .15, .17); d = (.19, .19, .185)
    for x in (-.35, .35): m.tube([(x, 0, -1.7), (x, 1.9, -.75)], .025, METAL, c, 6); m.tube([(x, 0, .3), (x, 1.9, -.1)], .025, METAL, c, 6); m.tube([(x, 1.9, -.75), (x, 2.7, -.75), (x, 2.7, -.1), (x, 1.9, -.1)], .02, METAL, (.2, .08, .05), 5)
    for k in range(7): m.box((-.35, .25 + k * .25, -1.58 + k * .125), (.35, .28 + k * .25, -1.46 + k * .125), METAL, c)
    m.box((-.38, 1.88, -.78), (.38, 1.92, -.08), METAL, c)
    P = [v3(0, 1.92, -.08), v3(0, 1.75, .15), v3(0, .55, 1.75), v3(0, .32, 2.2), v3(0, .3, 2.6)]
    for p, q in zip(P[:-1], P[1:]):
        L = np.linalg.norm(q - p); b = (q - p) / L; m.quad(p + (.27, 0, 0), -X, b, .54, L, METAL, d, grime=.1); m.quad(p + (-.27, -.012, 0), X, b, .54, L, METAL, c)
        for s in (-1, 1): m.two(p + (s * .27, -.02, 0), b, np.cross(X, b) * -1, L, .16, METAL, c)
    for x in (-.25, .25): m.tube([(x, 0, 2.45), (x, .3, 2.45)], .02, METAL, c, 5)
    return m


def swing(lod):
    m = Mesh(); c = (.20, .16, .07); n = 6 if lod == 0 else 4
    for x in (-1.5, 1.5): m.tube([(x, 0, -.8), (x, 2.3, 0), (x, 0, .8)], .03, METAL, c, n)
    m.tube([(-1.5, 2.3, 0), (1.5, 2.3, 0)], .03, METAL, c, n)
    for x, a in ((-.7, 4), (.7, -7)):
        with m.push((x, 2.3, 0), rot_x(a)):
            for s in (-.24, .24): m.tube([(s, 0, 0), (s, -1.75, 0)], .009, METAL, steel, 4)
            m.box((-.28, -1.79, -.12), (.28, -1.75, .12), WOOD, (.16, .10, .06))
    return m


def bars(lod):
    """Турник и ковровыбивалка."""
    m = Mesh(); c = (.115, .13, .125); n = 6 if lod == 0 else 4
    for x, h in ((-1.6, 2.4), (-.2, 2.4), (1.2, 1.7)): m.tube([(x, 0, 0), (x, h, 0)], .035, METAL, c, n)
    m.tube([(-1.6, 2.3, 0), (-.2, 2.3, 0)], .018, METAL, steel, n); m.tube([(-.2, 1.65, 0), (1.2, 1.65, 0)], .018, METAL, steel, n)
    for x in (-1.5, .3): m.tube([(x, 0, 2.2), (x, 1.75, 2.2)], .03, METAL, c, n)
    for z, y in ((2.2, 1.75), (2.2, 1.2)): m.tube([(-1.5, y, z), (.3, y, z)], .03, METAL, c, n)
    return m


def sandbox(lod):
    m = Mesh(); w = (.17, .11, .07)
    for x0, z0, x1, z1 in ((-1.5, -1.5, 1.5, -1.35), (-1.5, 1.35, 1.5, 1.5), (-1.5, -1.35, -1.35, 1.35), (1.35, -1.35, 1.5, 1.35)): m.box((x0, 0, z0), (x1, .3, z1), WOOD, w, "xXYzZ", .5)
    m.quad((-1.35, .12, 1.35), X, -Z, 2.7, 2.7, GRAVEL, (.17, .14, .10)); m.tube([(0, 0, 0), (0, 2.0, 0)], .04, METAL, (.2, .08, .05), 6)
    t = np.linspace(0, 2 * math.pi, 9)
    for e in range(8):
        q = [v3(1.2 * math.cos(t[e]), 1.85, 1.2 * math.sin(t[e])), v3(1.2 * math.cos(t[e + 1]), 1.85, 1.2 * math.sin(t[e + 1])), v3(0, 2.35, 0)]
        for f in (q, q[::-1]): nn = np.cross(f[1] - f[0], f[2] - f[0]); nn /= np.linalg.norm(nn); m.raw(f, nn, X, [(p[0], p[2]) for p in f], [0, 2, 1], METAL, [(.20, .075, .05), (.27, .26, .22)][e % 2], None, .5)
    return m


def tyre(lod):
    """Врытая крашеная шина."""
    m = Mesh(); t = np.linspace(0, math.pi, 9 if lod == 0 else 6); c = (.24, .235, .215)
    m.tube([(.3 * math.cos(a), .3 * math.sin(a) - .02, 0) for a in t], .09, METAL, c, 7 if lod == 0 else 5, grime=.5); return m


def laundry(lod):
    """Сушилка: два столба, верёвки, бельё."""
    m = Mesh(); L = 5.0
    for x in (0, L): m.tube([(x, 0, 0), (x, 2.0, 0)], .04, METAL, rust, 6); m.box((x - .03, 1.95, -.7), (x + .03, 2.0, .7), METAL, rust)
    r = np.random.default_rng(3)
    for z in (-.6, -.2, .2, .6):
        m.box((0, 1.97, z - .004), (L, 1.978, z + .004), METAL, (.12, .12, .12), "yYzZ"); x = .4 + r.random()
        while x < L - 1 and z in (-.6, .2):
            w, h = r.uniform(.4, 1.3), r.uniform(.5, 1.1); g = r.uniform(.24, .4); m.two((x, 1.97 - h, z), X, Y, w, h, PEEL, [(g, g, g), (g * .55, g * .65, g * .8), (g * .8, g * .62, g * .5)][r.integers(3)], grime=0); x += w + r.uniform(.1, .9)
    return m


def board(lod):
    m = Mesh()
    for x in (-.7, .7): m.box((x - .04, 0, -.04), (x + .04, 1.9, .04), WOOD, (.12, .10, .075), "xXYzZ", .5, "y")
    m.box((-.8, .85, -.03), (.8, 1.95, .03), WOOD, (.11, .09, .07), "xXyYzZ"); m.sign((-.74, .9, .035), X, Y, 1.48, 1.0, "board"); m.box((-.9, 1.95, -.12), (.9, 2.0, .16), METAL, (.10, .12, .115)); return m


def curb(lod, white=False):
    m = Mesh(); c = (.215, .21, .20) if not white else (.34, .335, .31); m.box((0, -.25, -.075), (.985, .11, .075), CONC, c, "xXYzZ", .5); return m


def carousel(lod):
    """Карусель: диск, поручни."""
    m = Mesh(); n = 14 if lod == 0 else 8; t = np.linspace(0, 2 * math.pi, 7)[:-1]; m.tube([(0, .28, 0), (0, .33, 0)], 1.1, WOOD, (.13, .105, .075), n, True, .5); m.tube([(0, 0, 0), (0, .95, 0)], .06, METAL, steel, 6)
    for k, a in enumerate(t):
        c, s = math.cos(a), math.sin(a); m.tube([(1.0 * c, .33, 1.0 * s), (1.0 * c, .9, 1.0 * s), (.05 * c, .9, .05 * s)], .02, METAL, [(.20, .075, .05), (.24, .20, .10), (.10, .15, .19)][k % 3], 5)
        if lod == 0: d = a + .52; m.push((.72 * math.cos(d), .55, .72 * math.sin(d)), rot_y(-math.degrees(d) + 90)); m.box((-.3, 0, -.1), (.3, .035, .1), WOOD, (.15, .10, .06)); m.pop()
    return m


def arc(lod):
    """Лестница-дуга."""
    m = Mesh(); P = [(1.7 * math.cos(a), 1.75 * math.sin(a)) for a in np.linspace(0, math.pi, 13 if lod == 0 else 8)]; c = (.10, .15, .19)
    for z in (-.35, .35): m.tube([(x, y, z) for x, y in P], .025, METAL, c, 6 if lod == 0 else 4)
    for x, y in P[1:-1]: m.tube([(x, y, -.35), (x, y, .35)], .016, METAL, (.24, .20, .10), 5 if lod == 0 else 3)
    return m


def hatch(lod):
    """Чугунный люк в бетонном кольце."""
    m = Mesh(); t = np.linspace(0, 2 * math.pi, 19); q = np.stack([np.cos(t), 0 * t, np.sin(t)], -1); k = np.arange(18)[:, None]
    for r0, r1, y0, y1, lay, c in ((.0, .30, .018, .018, METAL, (.075, .066, .058)), (.30, .315, .018, .004, METAL, (.03, .028, .026)), (.315, .43, .012, -.02, CONC, (.17, .165, .15))):
        pos = np.vstack([q * r0 + (0, y0, 0), q * r1 + (0, y1, 0)]); m.raw(pos, Y, X, pos[:, [0, 2]], (k + np.array([0, 1, 20, 0, 20, 19])).ravel(), lay, c, None, .3)
    for x in np.arange(-.24, .25, .08): w = math.sqrt(.27 ** 2 - x * x); m.box((x - .012, .018, -w), (x + .012, .026, w), METAL, (.095, .082, .07), "xXY"); m.box((-w, .018, x - .012), (w, .025, x + .012), METAL, (.09, .078, .066), "YzZ")
    return m


def crow(lod):
    """Ворона на проводе, клювом к +Z."""
    m = Mesh(); c = (.022, .022, .025); n = 7 if lod == 0 else 4
    m.loft([(0, .05, -.13), (0, .10, -.05), (0, .17, .03), (0, .235, .07), (0, .27, .085), (0, .30, .09)], [.02, .062, .068, .04, .042, .008], PLASTER, c, n, 0); m.box((-.028, -.03, -.24), (.028, .06, -.10), PLASTER, c, "xXyYzZ", 0); m.loft([(0, .268, .115), (0, .262, .18)], [.014, .002], PLASTER, (.05, .05, .05), 4, 0)
    if lod == 0: [m.box((x - .005, -.01, .0), (x + .005, .09, .01), METAL, (.03, .03, .03), "xXzZ") for x in (-.025, .025)]
    return m


def wire(lod, span, drop, sag=1.4, n=1):
    """Провод провисом от (0,0,0) вдоль X, конец ниже на drop."""
    m = Mesh(); u = np.linspace(0, 1, 25 if lod == 0 else 11)
    for k in range(n): m.tube([(span * t, -drop * t - 4 * sag * (1 + .15 * k) * t * (1 - t), .25 * k) for t in u], .011 if lod == 0 else .02, METAL, (.03, .03, .032), 4 if lod == 0 else 3)
    return m


def bollard(lod):
    m = Mesh(); m.box((-.14, 0, -.14), (.14, .45, .14), CONC, con, "xXYzZ", .7); return m


def slab(lod):
    """Забытая плита."""
    m = Mesh(); m.box((-1.4, -.1, -.7), (1.4, .16, .7), CONC, (.2, .195, .18), "xXYzZ", .8); m.push((.3, .16, .1), rot_y(17) @ rot_z(3)); m.box((-1.3, 0, -.6), (1.3, .2, .6), CONC, (.19, .185, .17), "xXYyzZ", .8); m.pop(); return m


def grave_fence(lod):
    """Низкая сварная оградка палисадника, 2 м вдоль X."""
    m = Mesh(); c = (.10, .125, .10)
    for y in (.14, .5): m.box((0, y, -.012), (2, y + .025, .012), METAL, c, "yYzZ")
    for x in np.arange(0, 1.99, .2 if lod == 0 else .5): t = .01 if lod == 0 else .02; m.box((x - t, 0 if abs(x % 1) < .01 else .14, -t), (x + t, .62, t), METAL, c, "xXzZ")
    return m


def boiler(lod):
    """Котельная: кирпичный корпус 12 × 9 м, труба 27 м на растяжках."""
    m = Mesh(); a, b, h = 6.0, 4.5, 5.4; c = (.17, .095, .07); g = lambda x, y: .75 - .1 * y
    for o, t, w in (((-a, 0, b), X, 12), ((a, 0, -b), -X, 12), ((a, 0, b), -Z, 9), ((-a, 0, -b), Z, 9)): m.quad(o, t, Y, w, h, BRICK, c, grime=g, cut=(4, 2))
    m.box((-a - .2, h, -b - .2), (a + .2, h + .3, b + .2), CONC, con, "xXyzZ", .9); m.quad((-a - .2, h + .3, b + .2), X, -Z, 12.4, 9.4, BITUM, (.045, .046, .043)); m.box((-a - .06, 0, -b - .06), (a + .06, .5, b + .06), PLASTER, (.14, .135, .125), "xXYzZ", .9)
    for x in (-4.6, -1.9, .8): m.pane((x, 2.6, b + .02), X, Y, 1.8, 1.7, 0, (.8, 3.4), .5, .5, ((.02, .6, .2) if x > 0 else (.9, .3, .1))); m.box((x - .1, 2.5, b), (x + 1.9, 2.6, b + .1), CONC, con, "xXyYZ", .7)
    m.box((3.4, 0, b), (5.2, 2.6, b + .05), METAL, (.09, .10, .095), "xXYZ", .8); m.box((3.2, 2.75, b), (5.4, 2.85, b + 1.1), CONC, con, "xXyYZ", .8)
    n = 14 if lod == 0 else 8; k = 4.0; m.tube([(k, 0, -b - 1.4), (k, 14, -b - 1.4), (k, 27, -b - 1.4)], .42, METAL, (.13, .10, .085), n, grime=.8); m.box((k - .8, 0, -b - 2.2), (k + .8, 1.2, -b - .6), BRICK, c, "xXYzZ", .8)
    m.tube([(k, 3.2, -b - 1.4), (k, 3.2, -b + .1)], .35, METAL, (.12, .10, .09), n)
    for y in (9, 18, 26.6): m.tube([(k, y, -b - 1.4), (k, y + .25, -b - 1.4)], .47, METAL, (.10, .08, .07), n)
    for q in range(3): t = 2 * math.pi * q / 3 + .4; m.tube([(k, 18, -b - 1.4), (k + 11 * math.cos(t), 0, -b - 1.4 + 11 * math.sin(t))], .015 if lod == 0 else .03, METAL, (.08, .08, .08), 4)
    if lod == 0:
        for y in np.arange(1.5, 26, .4): m.box((k - .22, y, -b - .98), (k + .22, y + .03, -b - .94), METAL, rust, "yYzZ")
    for x in (-a, -2.6, .35, a - .4): m.box((x, .5, b), (x + .4 if x < 0 or x > 1 else x + .25, h, b + .1), BRICK, tuple(q * .92 for q in c), "xXyZ", .6)
    m.sign((2.9, 3.25, b + .02), X, Y, 2.6, .49, "boiler")
    for s in (-1, 1):  # торцы: высокие окна со стеклоблоками, столбы, закраска
        with m.push((s * a, 0, 0), rot_y(90 * s)):
            for x in (-b, -1.6, 1.2, b - .4): m.box((x, .5, 0), (x + .4, h, .1), BRICK, tuple(q * .92 for q in c), "xXyZ", .6)
            for x in (-3.6, -.7, 2.0): m.pane((x, 2.7, .02), X, Y, 1.6, 1.5, 0, (.8, 3.4), .5, .5, (.95, .4, .1)); m.box((x - .08, 2.6, 0), (x + 1.68, 2.69, .1), CONC, con, "xXyYZ", .7); m.box((x - .1, 4.2, 0), (x + 1.7, 4.38, .06), CONC, con, "xXyYZ", .6)
            m.patch((-3.4, .75, 0), X, 2.6, 1.4, [(.16, .13, .11), (.13, .14, .135)][s > 0], 40 + s, off=.012); m.quad((1.7, .7, .014), X, Y, 1.3, 1.3, PLASTER, (.17, .165, .15), grime=.4)
            m.tube([(-b + .7, h + .1, .16), (-b + .7, .4, .16), (-b + .7, .15, .4)], .06, METAL, (.15, .155, .15), 7 if lod == 0 else 5, grime=.7)
            if lod == 0: m.box((.5, 1.2, 0), (1.0, 1.9, .2), METAL, (.13, .14, .135), "xXyYZ", .6); m.tube([(.75, 1.9, .06), (.75, h, .06)], .02, METAL, (.05, .05, .05), 5)
    m.box((3.4, 1.28, b + .05), (5.2, 1.34, b + .07), METAL, rust, "yYZ"); m.box((4.28, .02, b + .05), (4.32, 2.58, b + .07), METAL, (.05, .05, .05), "xXZ")
    if lod == 0: lock(m, 4.3, 1.3, b + .07); m.box((3.2, 0, b), (5.4, .12, b + 1.2), CONC, con, "xXYZ", .8); m.box((4.2, 2.62, b + .7), (4.4, 2.72, b + .9), METAL, steel); sack(m, 2.7, b + .5, .27, (.035, .035, .04))
    r = np.random.default_rng(2); m.loft([(-3.6, -.05, b + 2.6), (-3.5, .35, b + 2.5), (-3.7, .8, b + 2.6), (-3.6, 1.0, b + 2.6)], [2.0, 1.45, .55, .05], GRAVEL, (.035, .034, .034), 14 if lod == 0 else 8, .2)  # куча угля
    m.box((-5.4, h + .3, -2), (-3.8, h + 1.5, -.4), METAL, (.16, .165, .165), "xXYzZ", .6)
    m.lamps.append((v3(4.3, 2.6, b + .8), 2.0)); return m


def shed(lod, i=0):
    """Дровяной сарай: доски, односкатная крыша."""
    m = Mesh(); w = [(.12, .10, .08), (.10, .095, .085), (.135, .10, .07)][i % 3]; m.seed = .3 * i
    m.box((-1.6, 0, -1.4), (1.6, 2.0, 1.4), WOOD, w, "xXzZ", .6, "y")
    with m.push((0, 2.0, 0), rot_x(6)): m.box((-1.8, 0, -1.7), (1.8, .08, 1.8), IRON, (.14, .115, .10), "xXyYzZ", .7)
    d = [(.075, .10, .085), (.15, .075, .05), (.085, .10, .12), (.13, .12, .10)][i % 4]; m.box((-.5, .08, 1.4), (.45, 1.85, 1.45), WOOD, d, "xXYZ", .6, "y")
    if lod: return m
    for x in (-.56, .45): m.box((x, .04, 1.4), (x + .06, 1.92, 1.475), WOOD, tuple(q * .7 for q in w), "xXYZ", .5, "y")
    m.box((-.56, 1.86, 1.4), (.51, 1.93, 1.475), WOOD, tuple(q * .7 for q in w), "xXyYZ", .5)
    for y in (.35, 1.5): m.box((-.5, y, 1.45), (.42, y + .11, 1.475), WOOD, tuple(q * .8 for q in d), "yYZX", .5); m.box((-.55, y + .03, 1.475), (-.2, y + .075, 1.487), METAL, rust, "xXyYZ")
    lock(m, .38, 1.0, 1.475); m.sign((-.2, 1.25, 1.453), X, Y, .24, .12, f"d{(i * 5 + 1) % 12}")
    for k, x in enumerate(np.arange(-1.55, 1.6, .31)):
        if not -.75 < x < .5: m.box((x, .02, 1.4), (x + .045, 2.0, 1.425), WOOD, tuple(q * .75 for q in w), "xXZ", .5, "y")
    m.box((.8, 1.2, 1.4), (1.3, 1.55, 1.42), METAL, (.03, .03, .032), "Z"); [m.box((.8 + a, 1.2, 1.42), (.83 + a, 1.55, 1.435), WOOD, w, "xXZ") for a in (0, .235, .47)]
    if i % 2: [m.box((-1.5 + .02 * k, .14 * k, 1.5), (-.85 - .03 * k, .14 * k + .13, 1.9), WOOD, (.13, .105, .07), "xXYzZ", .5) for k in range(5)]
    else: m.push((1.2, 2.2, 0), rot_y(20)); m.box((-.3, 0, -.5), (.1, .12, .4), WOOD, (.11, .09, .07)); m.pop(); m.box((.6, 0, 1.55), (1.4, .28, 1.95), SILIC, (.19, .18, .165), "xXYzZ", .7)
    return m
