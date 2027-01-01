"""Выращивает деревья: ветви трубками, листва карточками из tex.py, три подробности. Дальше собирает Godot (assemble.gd).
  python3 -I trees/build/grow.py <папка исходников>/mesh [birch broad …]
Вершина: место, нормаль, UV, UV2 (слой текстуры, радиус ветки | -1 у листвы), COLOR (фаза ветра, гибкость, затенение, тон ветки).
Числа для листвы берутся из своего ряда, чтобы ветви не зависели от густоты кроны: по стволам стоят столкновения и расстановка."""
import json, os, sys
import numpy as np

OUT = sys.argv[1]; os.makedirs(OUT, exist_ok=True)
LAYER = {"birch": 0, "broad": 1, "spruce": 2, "pine": 3}
UP = np.array([0., 1., 0.])
norm = lambda v: v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


class Tree:
    def __init__(s, kind):
        s.kind = kind; s.tubes = []; s.cards = []; s.std = (0, 1, 2)

    def tube(s, p, r, level, flex0=0.0, flex1=0.0, phase=0.0):
        s.tubes.append((np.asarray(p, float), np.asarray(r, float), level, np.linspace(flex0, flex1, len(p)), phase))

    def card(s, o, up, side, w, l, tile, hang=False, flex=0.5, phase=0.0, bend=0.0, imp=0.0, only=None, hue=0.5):
        """o — черенок, up — куда растёт, side — поперёк, bend — провис конца в долях длины."""
        s.cards.append((o, up, side, w, l, tile, hang, flex, phase, bend, imp, only or s.std, hue))


def frames(p):
    t = norm(np.gradient(p, axis=0)); a = np.cross(t[0], [0.123, 0.1, 0.98]); a /= np.linalg.norm(a)
    A = [a]
    for i in range(1, len(p)):
        a = a - t[i] * (a @ t[i]); a = a / np.linalg.norm(a); A.append(a)
    A = np.array(A); return t, A, np.cross(t, A)


def bark_mesh(tr, lod):
    P, N, U, U2, C, I = [], [], [], [], [], []; base = 0; L = LAYER[tr.kind]
    minr = (0.0, 0.012 if tr.kind != 'spruce' else 0.026, 0.04)[lod]
    for p, r, level, flex, ph in tr.tubes:
        if level and (r.max() < minr or (lod == 2 and tr.kind == 'spruce')): continue
        if lod and level:  # тонкий хвост в простой модели не нужен
            keep = max(int((r > minr * 0.35).sum()), 2); p, r, flex = p[:keep], r[:keep], flex[:keep]
        step = (1, 2, 4)[lod]
        if len(p) > step * 2:
            idx = np.unique(np.r_[np.arange(0, len(p), step), len(p) - 1]) if level or lod else np.arange(len(p))
            if level == 0 and lod: idx = np.unique(np.r_[0, 1, 2, 3, idx]) if lod == 1 else np.unique(np.r_[0, 2, idx])
            p, r, flex = p[idx], r[idx], flex[idx]
        R = r.max()
        n = ((18, 8, 5) if level == 0 else (10, 4, 3) if R > 0.05 and tr.kind != 'spruce' else ((6, 3, 2) if tr.kind != 'spruce' else (4, 2, 2)) if R > 0.018 else (3, 2, 2) if R > 0.0075 else (2, 2, 2))[lod]
        t, A, B = frames(p); ang = np.arange(n + 1) / n * 2 * np.pi
        ca, sa = np.cos(ang)[None, :, None], np.sin(ang)[None, :, None]
        d = A[:, None] * ca + B[:, None] * sa
        rr = r[:, None].repeat(n + 1, 1)
        if level == 0:  # корни
            h = p[:, 1:2]; k = np.exp(-np.maximum(h + 0.05, 0) / (1.6 * R))
            rr = rr * (1 + k * (0.45 + 0.42 * np.cos(ang * 5 + ph * 6)[None] + 0.2 * np.cos(ang * 3 + ph * 11)[None]))
            rr = rr * (1 + 0.03 * np.sin(ang * 2 + p[:, 1:2] * 1.7 + ph))
        v = p[:, None] + d * rr[..., None]
        s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]
        around = max(1, round(2 * np.pi * np.median(r) / (0.9 if level == 0 else 0.5))) if level < 2 else 1
        uv = np.stack(np.broadcast_arrays(ang[None] / (2 * np.pi) * around, -s[:, None] / 1.0 + ph * 7), -1)
        m = len(p)
        P.append(v.reshape(-1, 3)); N.append(np.broadcast_to(d, v.shape).reshape(-1, 3)); U.append(uv.reshape(-1, 2))
        U2.append(np.stack([np.full(rr.size, L), rr.ravel()], -1))
        shade = (1.0 if level == 0 else 0.85 if level == 1 else 0.75) * (0.5 if tr.kind == 'spruce' else 1)
        ao = np.full((m, n + 1), shade)
        if level == 0: ao *= 0.55 + 0.45 * np.clip(p[:, 1:2] / 0.6, 0, 1)
        C.append(np.stack([np.full(ao.size, ph % 1), np.clip(flex[:, None].repeat(n + 1, 1), 0, 1).ravel(), ao.ravel(), np.full(ao.size, 0.5)], -1))
        i, j = np.meshgrid(np.arange(m - 1), np.arange(n), indexing="ij"); a = (i * (n + 1) + j).ravel() + base; b = a + n + 1
        I.append(np.stack([a, a + 1, b, a + 1, b + 1, b], -1).ravel()); base += v.shape[0] * v.shape[1]
    return [np.concatenate(q) for q in (P, N, U, U2, C, I)]


_trim = {}


def trim(kind, tile, hang):
    """Карточка по силуэту: (t0, t1, левый край a+b·t, правый c+d·t), t — от черенка. Меньше пустых точек — дешевле листва."""
    if kind not in _trim: _trim[kind] = json.load(open(f"{OUT}/../out/{kind}_edges.json"))
    e = _trim[kind][tile]; e = e if hang else e[::-1]; n = len(e); on_ = [i for i in range(n) if e[i]]; t0, t1 = max(on_[0] / n - 0.02, 0), min((on_[-1] + 1) / n + 0.02, 1)
    def side(k, sg):
        q = [(t, sg * e[i][k]) for i in on_ for t in (i / n, (i + 1) / n)]; mid = (t0 + t1) / 2; best = (max(v for _, v in q), 0.0); cost = best[0]
        for i, (ta, va) in enumerate(q):
            for tb, vb in q[i + 1:]:
                if tb - ta < 0.12: continue
                b = (vb - va) / (tb - ta); a = va - b * ta
                if a + b * mid < cost and all(a + b * t >= v - 1e-6 for t, v in q): best, cost = (a, b), a + b * mid
        return sg * (best[0] + 0.02), sg * best[1]
    return t0, t1, side(0, -1), side(1, 1)


TRIM = {}


def depth(tr, at, centre):
    """Насколько точка закрыта листвой снаружи и сверху, 0..1: комья крон светлые поверху, тёмные внутри и снизу."""
    cards = [c for c in tr.cards if 0 in c[11]]; O = np.array([c[0] + c[1] * c[4] * 0.5 for c in cards]); area = np.array([c[3] * c[4] for c in cards]); size = np.sqrt(np.median(area))
    def hidden(Q):
        to = norm(norm(Q - centre(Q)) * 0.7 + UP * 0.8); out = np.zeros(len(Q))
        for i in range(0, len(Q), 500):
            d = O[None] - Q[i:i + 500, None]; far = np.linalg.norm(d, axis=2)
            out[i:i + 500] = (area * np.clip((d * to[i:i + 500, None]).sum(2) / np.maximum(far, 0.05), 0, 1) ** 2 * np.exp(-far / (2.2 * size)) * np.clip(far / size * 2 - 0.4, 0, 1)).sum(1)
        return out
    return np.clip(hidden(at) / np.percentile(hidden(O), 88), 0, 1)


def leaf_mesh(tr, lod, centre, ctr_k):
    """centre(p) — откуда расходится крона в этой точке; ctr_k — насколько нормаль смотрит наружу.
    Простые модели берут карточки через равный шаг и растят их от середины: комья кроны остаются на местах."""
    keep, grow = tr.lods[lod]
    P, N, U, U2, C, I = [], [], [], [], [], []; base = 0; L = LAYER[tr.kind]
    cards = [c for c in tr.cards if lod in c[11]]
    O = np.array([c[0] + c[1] * c[4] * 0.5 for c in cards]); out = O - centre(O)
    for q, (c0, up, side, w, l, tile, hang, flex, ph, bend, imp, only, hue) in enumerate(cards):
        if int((q + 1) * keep) == int(q * keep) and imp < 1: continue
        c0 = c0 - up * l * (grow - 1) * (0 if hang else 0.5); w, l = w * grow, l * grow
        ny, nx = ((3, 3) if not hang and tr.kind != 'spruce' else (3, 2)) if lod == 0 else (2, 2)
        key = (tr.kind, tile, hang); t0, t1, (la, lb), (ra, rb) = TRIM.get(key) or TRIM.setdefault(key, trim(*key))
        n = norm(np.cross(side, up)); sg = 1.0 if n @ out[q] >= 0 else -1.0
        for iy in range(ny):
            t = t0 + (t1 - t0) * iy / (ny - 1); lo, hi = max(la + lb * t, 0), min(ra + rb * t, 1)
            for ix in range(nx):
                u = lo + (hi - lo) * ix / (nx - 1)
                fold = (abs(u - 0.5) * 2) * w * 0.14 if nx == 3 else 0
                v = c0 + up * l * t * (1 - 0.3 * abs(bend) * t) + side * w * (u - 0.5) - UP * (bend * l * t * t) - n * fold * (1 if n[1] > 0 else -1)
                P.append(v)
                oo = v - centre(v[None])[0]
                N.append(norm(norm(oo) * ctr_k + n * sg * (1 - ctr_k) + side * (u - 0.5) * 0.5 * sg))
                U.append(((tile % 2 + 0.004 + 0.992 * u) / 2, (tile // 2 + 0.004 + 0.992 * (t if hang else 1 - t)) / 2))
                C.append((ph % 1, min(flex + 0.25 * t, 1), 0, hue))
        for iy in range(ny - 1):
            for ix in range(nx - 1):
                a = base + iy * nx + ix; I += [a, a + 1, a + nx, a + 1, a + nx + 1, a + nx]
        base += nx * ny
    P, C = np.array(P), np.array(C); C[:, 2] = 1 - (1 - tr.dark) * depth(tr, P, centre)
    return P, np.array(N), np.array(U), np.stack([np.full(len(P), L), np.full(len(P), -1.)], -1), C, np.array(I)


def spline(p, n):
    """Сгладить ломаную (Катмулл-Ром), n точек."""
    p = np.asarray(p, float); q = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]]); u = np.linspace(0, len(p) - 1.0001, n); i = u.astype(int); t = (u - i)[:, None]
    a, b, c, d = q[i], q[i + 1], q[i + 2], q[i + 3]
    return 0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t ** 2 + (3 * b - a - 3 * c + d) * t ** 3)


def trunk_line(r, h, lean, curve, n=34):
    k = 7; y = np.linspace(0, h, k); p = np.zeros((k, 3)); p[:, 1] = y; a = r.uniform(0, 6.28)
    p[:, 0] = np.cos(a) * lean * (y / h) ** 1.4 * h; p[:, 2] = np.sin(a) * lean * (y / h) ** 1.4 * h
    off = np.cumsum(r.normal(0, curve, (k, 2)), 0) * (y / h)[:, None]; p[:, [0, 2]] += off - off * 0.4
    q = spline(p, n)
    low = np.array([[q[0, 0], -0.7, q[0, 2]], [q[0, 0], -0.2, q[0, 2]], [q[0, 0], 0.02, q[0, 2]], [q[0, 0], 0.15, q[0, 2]], [q[0, 0], 0.35, q[0, 2]]])
    q = np.vstack([low, q[q[:, 1] > 0.5]])
    return q


def on(p, t):
    u = np.clip(t, 0, 1) * (len(p) - 1); i = min(int(u), len(p) - 2); return p[i] + (p[i + 1] - p[i]) * (u - i), norm(p[i + 1] - p[i])


def at_y(p, y):
    return np.array([np.interp(y, p[:, 1], p[:, k]) for k in range(3)])


def spruce(seed, h, base_r, low=0.35, dense=1.0, ragged=0.16):
    r = np.random.default_rng(seed); tr = Tree("spruce"); tr.std = (0, 1); tr.lods = ((1, 1), (0.5, 1.32), (1, 1)); tr.dark = 0.30
    p = trunk_line(r, h, r.uniform(0, 0.012), 0.03); R = 0.0135 * h + 0.02
    y = np.maximum(p[:, 1], 0) / h; tr.tube(p, R * (1 - y) ** 0.85 + 0.006, 0, 0, 0.6, seed * 0.37)
    H = low; k = 0
    bulge = lambda t: (1 - t) ** 1.06 * (0.72 + 0.28 * min(1, t / 0.12 + 0.2))
    while H < h * 0.985:
        t = H / h; n = r.integers(5, 8) if t < 0.9 else 4
        a0 = r.uniform(0, 6.28); gap = (0.30 + 0.2 * (1 - t)) * (h / 18) ** 0.4 / dense
        for i in range(n):
            a = a0 + i * 6.283 / n + r.normal(0, 0.22); y0 = H + r.uniform(-.5, .5) * gap
            L = base_r * bulge(t) * r.uniform(1 - 2.2 * ragged, 1 + ragged) * (0.62 if r.random() < 0.2 else 1) + 0.16
            if y0 > h * 0.985: continue
            d = np.array([np.cos(a), 0, np.sin(a)]); s = np.cross(d, UP)
            rise = np.interp(t, [0, 0.35, 0.75, 1], [-0.22, -0.05, 0.35, 1.1]); m = 7
            u = np.linspace(0, 1, m); o = at_y(p, y0)
            # вниз от ствола, конец лапы приподнят
            drop = -(0.30 * (1 - t) * L * u ** 1.3) + 0.20 * L * u ** 3 * (1 - t)
            q = o + d * (L * u)[:, None] + UP * (L * rise * u + drop)[:, None] + s * (r.normal(0, 0.06) * L * u ** 2)[:, None]
            ph = r.random(); tr.tube(q, np.linspace(0.010 + 0.0075 * L, 0.004, m), 1 if L > 1 else 2, 0.0, 0.5, ph)
            # лапы по обе стороны
            f = max(int(L / 0.21 * dense), 2)
            for j in range(f):
                g = 0.10 + 0.86 * (j + r.uniform(0.2, 0.8)) / f; c, dd = on(q, g)
                ln = np.clip((1 - g) * L * 0.62 + 0.42, 0.35, 1.05) * r.uniform(0.85, 1.15); sd = 1 if j % 2 else -1
                up = norm(dd * r.uniform(0.75, 1.1) + s * sd * r.uniform(0.55, 1.0) - UP * r.uniform(0.02, 0.35))
                nn = norm(UP + d * r.normal(0, 0.45) + s * r.normal(0, 0.55)); side = norm(np.cross(up, nn))
                tr.card(c, up, side, ln * r.uniform(0.78, 0.95), ln, int(r.integers(3)), flex=0.25 + 0.4 * g, phase=ph, bend=r.uniform(0.02, 0.2))
            c, dd = on(q, 0.9); ln = 0.30 + 0.24 * min(L, 1.6)
            tr.card(c, dd, norm(np.cross(dd, UP + s * r.normal(0, .3))), ln * 0.8, ln, 2, flex=0.6, phase=ph, imp=1, bend=-0.05)
            # висячее под лапой
            for j in range(int(L / 0.62)):
                g = 0.18 + 0.7 * (j + r.random()) / max(int(L / 0.62), 1); c, dd = on(q, g); w = r.uniform(0.75, 1.05)
                side = norm(dd + s * r.normal(0, 0.5)); side = norm(side - UP * side[1] * 0.4)
                tr.card(c + UP * 0.03, norm(-UP + d * r.uniform(0.0, 0.35) + s * r.normal(0, .15)), side, w, w * r.uniform(0.6, 0.85), 3, True, 0.35 + 0.3 * g, ph)
            # самая простая модель: одна большая лапа на ветку, часть с висячей
            c, dd = on(q, 0.02); e = q[-1] - q[0]; el = np.linalg.norm(e) + 0.3
            tr.card(c, norm(e), norm(np.cross(e, UP + s * r.normal(0, 0.8))), el * 0.62 + 0.25, el, int(r.integers(3)), flex=0.3, phase=ph, bend=0.02, imp=1, only=(2,))
            if L > 1.0:
                tr.card(q[0] + d * 0.1, norm(-UP + d * 0.1), norm(e), L * 1.0, min(0.85, L * 0.5), 3, True, 0.3, ph, imp=1, only=(2,))
                tr.cards[-1] = (q[0] + e * 0.55,) + tr.cards[-1][1:]
        H += gap
    for a in (0, 1.05, 2.1):  # макушка
        tr.card(p[-1] - UP * 0.55, UP, np.array([np.cos(a), 0, np.sin(a)]), 0.42, 0.85, 2, flex=0.7, imp=1, only=(0, 1, 2))
    return tr, lambda q: np.stack([np.interp(q[:, 1], p[:, 1], p[:, 0]), q[:, 1] - 0.35, np.interp(q[:, 1], p[:, 1], p[:, 2])], -1), 0.72


def birch(seed, h, leaf=1.0, spread=0.3, first=0.27, full=1.0):
    r = np.random.default_rng(seed); own_r = np.random.default_rng(seed + 500); tr = Tree("birch"); tr.lods = ((1, 1), (1, 1), (0.75, 1.12)); tr.dark = 0.35
    p = trunk_line(r, h, r.uniform(0.01, 0.05), 0.12, 40); R = 0.0072 * h + 0.022
    y = np.clip(p[:, 1] / h, 0, 1); tr.tube(p, R * (1 - y) ** 0.72 + 0.006, 0, 0, 0.7, seed * 0.31)
    n = int(23 * h / 16); ga = r.uniform(0, 6.28)

    def whips(q, L, ph, lush, d0, hue):
        """Плети вдоль ветки q: висят почти отвесно, крона полная, но просвечивает."""
        for j in range(max(int(L / 0.62), 1)):
            g = 0.25 + 0.75 * (j + r.random()) / max(int(L / 0.62), 1); c, dd = on(q, g); a = r.uniform(0, 6.28); side = np.array([np.cos(a), 0, np.sin(a)])
            if r.random() < 0.36 * lush * (0.5 + 0.7 * g): r.integers(2)  # лишнее число: ряд ветвей не сдвигать
            ln = r.uniform(1.3, 2.7) * (0.75 + 0.35 * g); dn = norm(-UP + dd * r.uniform(0.05, 0.5) + r.normal(0, .08, 3))
            z = np.linspace(0, 1, 5)[:, None]; own = c + ln * r.uniform(0.35, 0.72) * (-UP * z ** 1.25 + dd * [1, 0, 1] * r.uniform(0.1, 0.4) * (1 - (1 - z) ** 2.5)) + side * r.normal(0, 0.05) * ln * z ** 1.5 + np.cumsum(r.normal(0, 0.012, (5, 3)), 0) * ln * z  # сперва вбок, потом отвесно
            tr.tube(own, np.linspace(0.0045, 0.002, 5), 2, 0.6, 0.85, ph + j * .07)  # живой прут рядом с нарисованными
            w = ln * r.uniform(0.42, 0.62); hue2 = np.clip(hue + r.normal(0, .2), 0, 1)
            for b in range(1 + (own_r.random() < 0.4 * full)):  # вторая прядь поперёк первой
                x = own_r.random(); tile = int(own_r.integers(2)) if x < 0.45 * full else 2 if x < 0.85 * full else 3
                s2 = side if b == 0 else norm(np.cross(side, UP) + side * own_r.normal(0, 0.4)); o2 = c + UP * 0.03 + b * (dd * [1, 0, 1] * own_r.uniform(-.3, .3) - UP * own_r.uniform(0, 0.3))
                tr.card(o2, dn, s2, w, ln * (1 if b == 0 else 0.85), tile, True, 0.55 + 0.2 * g, ph + j * .07, hue=hue2)

    for i in range(n):
        t = first + (0.97 - first) * (max(i + r.uniform(-.4, .4), 0) / n) ** 0.85; ga += 2.4 + r.normal(0, 0.4)
        k = (t - first) / (1 - first)
        L = h * spread * (0.72 + 0.42 * np.sin(np.pi * np.clip(k * 0.95 + 0.12, 0, 1))) * r.uniform(0.6, 1.2) * (1 - 0.55 * k ** 1.5)
        o = at_y(p, t * h); d = np.array([np.cos(ga), 0, np.sin(ga)]); s = np.cross(d, UP)
        el = np.interp(k, [0, 0.4, 1], [0.55, 0.85, 1.25]) + r.normal(0, 0.15)
        m = 10; u = np.linspace(0, 1, m); droop = r.uniform(0.25, 0.6) * (1 - 0.3 * k)
        w = np.cumsum(r.normal(0, 0.04, (m, 3)), 0) * L * 0.6 * u[:, None]
        q = o + d * (L * np.cos(el) * u)[:, None] + UP * (L * (np.sin(el) * u - droop * 0.55 * u ** 3.2))[:, None] + s * (r.normal(0, .15) * L * u ** 2)[:, None] + w
        ph = r.random(); r0 = 0.010 + 0.0078 * L; tr.tube(q, np.linspace(r0, 0.0035, m), 1, 0, 0.45, ph); hue = r.random()
        lush = np.clip(r.normal(0.55, 0.42), 0.0, 1) * leaf  # одни ветви с листвой, другие голые
        c2 = max(int(L / 0.45), 3)
        for j in range(c2):
            g = 0.2 + 0.76 * (j + r.random()) / c2; c, dd = on(q, g); sd = 1 if j % 2 else -1
            l2 = (0.5 + 0.48 * (1 - g) * L) * r.uniform(0.6, 1.3); m2 = 5; v = np.linspace(0, 1, m2)
            d2 = norm(dd * r.uniform(0.6, 1.1) + s * sd * r.uniform(0.4, 0.9) + UP * r.uniform(-.05, .4))
            q2 = c + d2 * (l2 * v)[:, None] - UP * (l2 * r.uniform(0.3, 0.75) * v ** 2.2)[:, None] + np.cumsum(r.normal(0, 0.03, (m2, 3)), 0) * v[:, None]
            tr.tube(q2, np.linspace(0.0035 + r0 * 0.22, 0.0022, m2), 2, 0.2, 0.6, ph)
            whips(q2, l2, ph, lush, d2, hue)
        whips(q[int(m * 0.6):], L * 0.35, ph, lush, d, hue)
    return tr, lambda q: np.stack([np.interp(q[:, 1], p[:, 1], p[:, 0]), q[:, 1] * 0.75 + h * 0.12, np.interp(q[:, 1], p[:, 1], p[:, 2])], -1), 0.6


def colonize(start, pts, step, reach, kill, iters=260):
    """Ветви тянутся к точкам кроны (space colonization). start — ломаная ствола."""
    N = [q for q in start]; par = [-1] + list(range(len(start) - 1)); A = pts.copy()
    X = np.array(N); D = np.linalg.norm(A[:, None] - X[None], axis=2); near = D.argmin(1); nd = D.min(1)
    for _ in range(iters):
        ok = nd < reach
        if not ok.any(): ok = nd < nd.min() + step * 2
        new = []; X = np.array(N)
        for k in np.unique(near[ok]):
            v = norm(A[ok & (near == k)] - X[k]).sum(0); L = np.linalg.norm(v)
            if L < 1e-3: continue
            q = X[k] + v / L * step
            if np.linalg.norm(X - q, axis=1).min() < step * 0.35: continue
            new.append((q, k))
        if not new: break
        b = len(N); N += [q for q, _ in new]; par += [k for _, k in new]
        d = np.linalg.norm(A[:, None] - np.array([q for q, _ in new])[None], axis=2); j = d.argmin(1); dm = d.min(1)
        near = np.where(dm < nd, b + j, near); nd = np.minimum(dm, nd); live = nd > kill
        A, near, nd = A[live], near[live], nd[live]
        if len(A) < 3: break
    return np.array(N), np.array(par)


def skeleton(tr, r, N, par, tip, power, trunk_n, sag=0.0, rmax=None):
    n = len(N); kids = [[] for _ in range(n)]
    for i in range(1, n): kids[par[i]].append(i)
    a = np.zeros(n)
    for i in range(n - 1, -1, -1): a[i] = sum(a[k] for k in kids[i]) if kids[i] else tip ** power
    rad = a ** (1 / power); far = np.zeros(n)
    for i in range(1, n): far[i] = far[par[i]] + (np.linalg.norm(N[i] - N[par[i]]) if i >= trunk_n else 0)
    if rmax: rad = np.where(rad > 0.03, 0.03 + (rad - 0.03) * (rmax - 0.03) / max(rad.max() - 0.03, 1e-6), rad)
    N = N.copy(); N[:, 1] -= sag * far ** 2
    todo = [(0, -1, 0)]; tips = []
    while todo:
        i, prev, lv = todo.pop(); chain = [i]
        while kids[i]:
            ks = sorted(kids[i], key=lambda k: -a[k])
            for k in ks[1:]: todo.append((k, i, lv + 1))
            i = ks[0]; chain.append(i)
        full = ([prev] if prev >= 0 else []) + chain; pts = N[full].copy(); rr = rad[full].copy()
        if prev >= 0: rr[0] = min(rr[0], rr[1] * 1.15)
        for _ in range(2):  # сгладить
            if len(pts) > 2: pts[1:-1] = pts[1:-1] * 0.5 + (pts[2:] + pts[:-2]) * 0.25
        if len(pts) < 2: continue
        ph = r.random(); level = 0 if lv == 0 else 1 if rr.max() > 0.04 else 2
        if level == 0: rr[:4] = rr[4] if len(rr) > 4 else rr[0]
        m = max(len(pts), 3); q = spline(pts, m); rr = np.interp(np.linspace(0, 1, m), np.linspace(0, 1, len(rr)), rr); tr.tube(q, rr, level, min(far[full[0]] / 9, 0.4), min(far[full[-1]] / 7, 0.8), ph)
        tips.append((full, pts, ph))
    return N, rad, far, tips


def lobes(r, count, box, size, dens, y_flat=1.0):
    """Точки кроны комьями: (центр кома внутри эллипсоида box=(rx, y0, y1))."""
    rx, y0, y1 = box; out = []; C = []
    while len(C) < count:
        v = r.uniform(-1, 1, 3)
        if not 0.35 < np.linalg.norm(v) < 1: continue
        c = np.array([v[0] * rx, (y0 + y1) / 2 + v[1] * (y1 - y0) / 2, v[2] * rx])
        if C and min(np.linalg.norm(c - q) for q in C) < size * 1.05: continue_ = True
        else: continue_ = False
        if continue_ and r.random() < 0.85: continue
        C.append(c); R = size * r.uniform(0.7, 1.25); k = int(dens * R ** 3)
        w = r.normal(0, 1, (k, 3)); w = norm(w) * (r.random(k) ** (1 / 2.4))[:, None] * R; w[:, 1] *= y_flat
        out.append(c + w)
    return np.vstack(out), np.array(C)


def broad(seed, h, rx, y0, n_lobes, size, step, leaf=(0.9, 1.35), tip=0.0085, dens=17, thin=0.0, sag=0.010, rmax=None, gaps=0.05):
    r = np.random.default_rng(seed); tr = Tree("broad"); tr.lods = ((1, 1), (1, 1), (0.75, 1.12)); tr.dark = 0.25
    pts, C = lobes(r, n_lobes, (rx, y0, h - 0.4), size, dens)
    top = y0 + (h - y0) * 0.88; p = trunk_line(r, top, r.uniform(0.0, 0.05), 0.08 * h / 14, max(int(top / step), 6))
    for q in (pts, C):  # маковка куполом, а не обрубком
        k = np.clip((q[:, 1] - y0) / (h - y0) * 1.7 - 0.7, 0, 1); q[:, [0, 2]] *= (1 - 0.42 * k ** 1.5)[:, None]; q[:, 1] -= 0.10 * (h - y0) * np.clip(np.hypot(q[:, 0], q[:, 2]) / rx, 0, 1.3) ** 2 * k
    N, par = colonize(p, pts, step, size * 2.2, step * 1.6)
    N[len(p):] += r.normal(0, step * 0.13, (len(N) - len(p), 3))
    N, rad, far, tips = skeleton(tr, r, N, par, tip, 2.25, len(p), sag, rmax)
    if h > 9:  # нижние сучья: длинные, тёмные
        for i in range(8):
            t = r.uniform(0.17, 0.5); o = at_y(p, t * h) if t * h < p[-1, 1] else p[-1]; a = i * 2.4 + r.normal(0, 0.4); L = r.uniform(2.6, 5.2) * (1.1 - t * 0.6); u = np.linspace(0, 1, 11)
            d = np.array([np.cos(a), 0, np.sin(a)]); el = r.uniform(0.15, 0.75); w = np.cumsum(r.normal(0, 0.045, (11, 3)), 0) * L * 0.55 * u[:, None]
            q = o + d * (L * np.cos(el) * u)[:, None] + UP * (L * np.sin(el) * u - 0.14 * L * u ** 2 + 0.10 * L * u ** 4)[:, None] + w; ph = r.random()
            tr.tube(q, np.linspace(0.018 + 0.011 * L, 0.006, 11), 1, 0, 0.35, ph)
            for j in range(5):
                c, dd = on(q, r.uniform(0.3, 0.97)); l2 = r.uniform(0.6, 1.7); v = np.linspace(0, 1, 6); d2 = norm(dd + r.normal(0, 0.6, 3) + UP * 0.2)
                q2 = c + d2 * (l2 * v)[:, None] + np.cumsum(r.normal(0, 0.05, (6, 3)), 0) * v[:, None]; tr.tube(q2, np.linspace(0.013, 0.004, 6), 2, 0.2, 0.45, ph)
                if r.random() < 0.55:
                    ln = r.uniform(*leaf); tr.card(q2[-1], d2, norm(np.cross(d2, r.normal(0, 1, 3))), ln, ln, 2 if r.random() < 0.6 else 3, flex=0.5, phase=ph, hue=r.random())
    tint = r.random(len(C))
    for full, q, ph in tips:
        near = np.linalg.norm(C - q[-1], axis=1).argmin(); hue = tint[near]
        if r.random() < gaps: continue  # голые ветви
        for i in range(1, len(q)):
            k = full[i]
            if k < len(p) or rad[k] > tip * 3.2: continue
            end = i == len(q) - 1
            for b in range(2 if end else 1):
                if not end and r.random() < 0.15 + thin: continue
                d = norm(q[i] - q[i - 1]); up = norm(d * 0.7 + r.normal(0, 0.55, 3) + norm(q[i] - [0, q[i][1] - 1.0, 0]) * 0.45); side = norm(np.cross(up, r.normal(0, 1, 3)))
                ln = r.uniform(*leaf); tile = int(r.integers(4))
                tr.card(q[i] - up * 0.08 * ln, up, side, ln * r.uniform(0.85, 1.05), ln, tile, flex=0.3 + min(far[k] / 9, 0.45), phase=ph, bend=r.uniform(0, 0.25), hue=np.clip(hue + r.normal(0, .12), 0, 1))
    low = y0 + (h - y0) * 0.5; turn = r.uniform(0, 6.28)
    for c in N[:len(p)][p[:, 1] > low]:  # верх ствола одет короткими сучьями, к маковке короче: крона сходится куполом
        k = (c[1] - low) / (p[-1, 1] - low)
        for _ in range(2):
            turn += 2.4 + r.normal(0, 0.3); L = size * (1.55 - 1.15 * k) * r.uniform(0.7, 1.15); u = np.linspace(0, 1, 6)[:, None]; d = norm(np.array([np.cos(turn), 0.25 + 0.9 * k, np.sin(turn)]))
            q = c + d * L * u + UP * 0.12 * L * u ** 2 + np.cumsum(r.normal(0, 0.03, (6, 3)), 0) * L * u; ph = r.random(); hue = r.random(); tr.tube(q, np.linspace(tip * 2.2, tip * 0.6, 6), 2, 0.1, 0.5, ph)
            for g in (0.45, 0.7, 0.95, 1.0):
                o, dd = on(q, g); up = norm(dd * 0.8 + r.normal(0, 0.5, 3)); ln = r.uniform(*leaf)
                tr.card(o - up * 0.08 * ln, up, norm(np.cross(up, r.normal(0, 1, 3))), ln, ln, int(r.integers(4)), flex=0.3 + 0.3 * g, phase=ph, bend=r.uniform(0, 0.25), hue=np.clip(hue + r.normal(0, .12), 0, 1))
    def centre(q):  # нормаль — от середины своего кома и всей кроны
        d = np.linalg.norm(q[:, None] - C[None], axis=2); c = C[d.argmin(1)]; m = np.array([0, y0 + (h - y0) * 0.35, 0])
        return c * 0.55 + m * 0.45 - UP * size * 0.4
    deep = depth(tr, np.array([c[0] + c[1] * c[4] * 0.5 for c in tr.cards]), centre)  # в тёмной глубине листвы вдвое меньше: её не видно, а рисовать дорого
    tr.cards = [c for c, d in zip(tr.cards, deep) if d < 0.8 or r.random() < 0.5]
    return tr, centre, 0.68


def pine(seed, h, rx, crown, tiers):
    """Сосна: ярусы кривых сучьев, на концах редкие лапы, между ярусами небо."""
    r = np.random.default_rng(seed); tr = Tree("pine"); tr.lods = ((1, 1), (1, 1), (0.75, 1.12)); tr.dark = 0.4
    p = trunk_line(r, h * 0.95, r.uniform(0.02, 0.06), 0.16, int(h / 0.42)); R = 0.0095 * h + 0.02; y = np.clip(p[:, 1] / h, 0, 1)
    tr.tube(p, R * (1 - y) ** 0.62 + 0.012, 0, 0, 0.45, seed * 0.37); ends = []; ga = r.uniform(0, 6.28)

    def paw(c, d, ln, ph, flex):
        """Лапа лежит почти плоско, конец кверху."""
        up = norm(d + UP * r.uniform(0.15, 0.7) + r.normal(0, 0.16, 3)); nn = norm(UP + r.normal(0, 0.55, 3)); side = norm(np.cross(up, nn))
        tr.card(c - up * 0.12 * ln, up, side, ln, ln, int(r.integers(4)), flex=flex, phase=ph, bend=r.uniform(-.12, .08)); ends.append(c)

    for k in range(tiers):
        f = k / (tiers - 1); base = crown + (0.955 - crown) * f ** 0.9; m = int(r.integers(4, 6)) if f < 0.95 else 4
        for i in range(m):
            t = min(base + r.normal(0, 0.012), 0.95); ga += 6.283 / m + r.normal(0, 0.35); d = np.array([np.cos(ga), 0, np.sin(ga)]); s = np.cross(d, UP)
            L = rx * (0.55 + 0.55 * np.sin(np.pi * np.clip(0.22 + 0.62 * f, 0, 1)) - 0.62 * max(f - 0.55, 0) / 0.45) * r.uniform(0.55, 1.15)
            el = 0.05 + 0.58 * f + r.normal(0, 0.12); n = 11; u = np.linspace(0, 1, n); o = at_y(p, t * h); ph = r.random()
            w = np.cumsum(r.normal(0, 0.055, (n, 3)), 0) * L * 0.6 * u[:, None]
            q = o + d * (L * np.cos(el) * u)[:, None] + UP * (L * (np.sin(el) * u - 0.22 * u ** 1.5 + 0.30 * u ** 3))[:, None] + s * (r.normal(0, .2) * L * u ** 2)[:, None] + w
            r0 = 0.016 + 0.0125 * L; tr.tube(q, np.linspace(r0, 0.008, n), 1, 0, 0.35, ph); c2 = max(int(L / 0.36), 3)
            for j in range(c2):
                g = 0.30 + 0.62 * (j + r.random()) / c2; c, dd = on(q, g); l2 = (0.45 + 0.42 * (1 - g) * L) * r.uniform(0.7, 1.3); sd = 1 if j % 2 else -1; v = np.linspace(0, 1, 6)
                d2 = norm(dd * r.uniform(0.6, 1.1) + s * sd * r.uniform(0.5, 1.0) + UP * r.uniform(-0.05, 0.35))
                q2 = c + d2 * (l2 * v)[:, None] + UP * (0.18 * l2 * v ** 2.5)[:, None] + np.cumsum(r.normal(0, 0.05, (6, 3)), 0) * (l2 * v)[:, None]; tr.tube(q2, np.linspace(0.004 + r0 * 0.28, 0.004, 6), 2, 0.1, 0.45, ph)
                e = q2[-1] - q2[-2]; paw(q2[-1], norm(e), r.uniform(0.85, 1.2), ph, 0.45)
                if l2 > 0.55: paw(on(q2, 0.62)[0], norm(d2 + s * sd * r.uniform(-1, 1)), r.uniform(0.65, 0.95), ph, 0.4)
                if l2 > 1.1: paw(on(q2, 0.36)[0], norm(d2 - s * sd * r.uniform(0.3, 1)), r.uniform(0.6, 0.9), ph, 0.35)
            for g in (0.86, 0.99): paw(on(q, g)[0], norm(q[-1] - q[-2] + r.normal(0, 0.06, 3)), r.uniform(0.8, 1.1), ph, 0.45)
    for a in (0, 2.1, 4.2): paw(p[-1], norm(UP + 0.7 * np.array([np.cos(a), 0, np.sin(a)])), 0.95, 0.3, 0.4)
    for i in range(int(h * 0.7)):  # сухие сучки на голом стволе
        t = r.uniform(0.2, crown * 0.98); o = at_y(p, t * h); a = r.uniform(0, 6.28); L = r.uniform(0.25, 1.5); u = np.linspace(0, 1, 5)
        d = norm(np.array([np.cos(a), r.uniform(-.25, .25), np.sin(a)])); tr.tube(o + d * (L * u)[:, None] - UP * (0.2 * L * u ** 2)[:, None] + np.cumsum(r.normal(0, .03, (5, 3)), 0), np.linspace(0.008 + 0.012 * L, 0.003, 5), 1 if L > .7 else 2, 0, 0.2, 0.3)
    m = np.array([0, h * (crown + 0.25 * (1 - crown)), 0])
    return tr, lambda q: np.stack([q[:, 0] * 0.45, q[:, 1] * 0.55 + m[1] * 0.45 - 0.5, q[:, 2] * 0.45], -1), 0.7


ALL = [
    ("birch_a", lambda: birch(1, 16.5, 1.0, 0.34)), ("birch_b", lambda: birch(2, 14.5, 0.85, 0.36, 0.3)), ("birch_c", lambda: birch(3, 18, 0.9, 0.30, 0.32)),
    ("birch_bare", lambda: birch(4, 15.5, 0.28, 0.34, 0.26, 0.6)),
    ("broad_a", lambda: broad(11, 16, 4.7, 2.6, 20, 1.5, 0.42, rmax=0.26)), ("broad_b", lambda: broad(12, 13, 4.5, 2.4, 15, 1.45, 0.42, thin=0.1, rmax=0.21)),
    ("broad_c", lambda: broad(13, 18, 3.9, 3.4, 19, 1.45, 0.42, rmax=0.24)),
    ("young_a", lambda: broad(21, 4.6, 1.25, 0.9, 9, 0.62, 0.2, (0.5, 0.85), 0.0045, 260, sag=0.02, rmax=0.045)),
    ("young_b", lambda: broad(22, 3.4, 1.0, 0.6, 7, 0.55, 0.18, (0.45, 0.75), 0.0045, 300, 0.12, sag=0.02, rmax=0.036)),
    ("young_c", lambda: broad(23, 6.2, 1.5, 1.3, 11, 0.75, 0.24, (0.55, 0.95), 0.005, 170, sag=0.02, rmax=0.06)),
    ("spruce_a", lambda: spruce(31, 18, 4.3)), ("spruce_b", lambda: spruce(32, 15, 3.3, ragged=0.22)), ("spruce_c", lambda: spruce(33, 20.5, 4.0, 0.9, ragged=0.24)),
    ("spruce_young", lambda: spruce(34, 6, 1.95, 0.12, 1.0)),
    ("pine_a", lambda: pine(41, 15.5, 4.6, 0.50, 6)), ("pine_b", lambda: pine(42, 18.5, 3.8, 0.58, 6)),
]


def write(f, parts):
    P, N, U, U2, C, I = parts
    np.array([len(P), len(I)], "<u4").tofile(f)
    for a, t in ((P, "<f4"), (N, "<f4"), (U, "<f4"), (U2, "<f4"), (np.clip(C, 0, 1), "<f4"), (I, "<i4")): np.asarray(a, t).tofile(f)


info = json.load(open(f"{os.path.dirname(os.path.abspath(__file__))}/../data/trees.json")); at = {row["name"]: i for i, row in enumerate(info)}
for name, make in ALL:
    if len(sys.argv) > 2 and not any(q in name for q in sys.argv[2:]): continue
    tr, centre, k = make(); row = {"name": name, "tris": []}
    for lod in range(3):
        b, l = bark_mesh(tr, lod), leaf_mesh(tr, lod, centre, k)
        with open(f"{OUT}/{name}_{lod}.bin", "wb") as f: write(f, b); write(f, l)
        row["tris"].append((len(b[5]) // 3, len(l[5]) // 3))
        if lod == 0:
            al = np.vstack([b[0], l[0]]); row["height"] = round(float(al[:, 1].max()), 2); row["reach"] = round(float(np.hypot(al[:, 0], al[:, 2]).max()), 2)
            q, w = tr.tubes[0][0], tr.tubes[0][1]; row["trunk"] = round(float(np.interp(1.0, q[:, 1], w)), 3)
    print(row); info[at[name]] = row
json.dump(info, open(f"{OUT}/trees.json", "w"), indent=1)
