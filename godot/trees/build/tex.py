"""Текстуры деревьев: хвоя и кора — из снимков (Poly Haven, ambientCG), листья рисуются здесь же.
  python3 -I trees/build/tex.py <папка с исходниками> <куда сложить *.raw> [spruce pine birch broad barks]
Для birch и broad исходники не нужны. Лист серый, средней светлоты: цвет каждому дереву даёт tree.gdshaderinc: hue().
Каждый файл — RGBA8 с полной цепочкой уменьшений; у листвы в уменьшениях сохранена доля закрытого."""
import os, subprocess, sys
import json
import numpy as np

SRC, OUT = sys.argv[1], sys.argv[2]
os.makedirs(OUT, exist_ok=True)
only = sys.argv[3:]


def load(path, size, gray=False):
    f, n = ("gray", 1) if gray else ("rgb24", 3)
    b = subprocess.run(["ffmpeg", "-v", "error", "-i", f"{SRC}/{path}", "-vf", f"scale={size}:{size}:flags=area", "-f", "rawvideo", "-pix_fmt", f, "-"], capture_output=True, check=True).stdout
    a = np.frombuffer(b, np.uint8).reshape(size, size, n).astype(np.float32) / 255
    return a[..., 0] if gray else a


def save_png(path, a):
    a = (np.clip(a, 0, 1) * 255).astype(np.uint8)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba" if a.shape[2] == 4 else "rgb24", "-s", f"{a.shape[1]}x{a.shape[0]}", "-i", "-", path], input=a.tobytes(), check=True)


def half(a):
    return (a[::2, ::2] + a[1::2, ::2] + a[::2, 1::2] + a[1::2, 1::2]) * 0.25


def up(a):
    return a.repeat(2, 0).repeat(2, 1)


def parts(alpha, min_area=60):
    """Отдельные пятна маски: (маска 0..1 в полный размер, прямоугольник)."""
    n = alpha.shape[0]; k = 4
    low = alpha.reshape(n // k, k, n // k, k).mean((1, 3)) > 0.12
    seen = np.zeros_like(low); out = []
    m = n // k
    for y0, x0 in zip(*np.nonzero(low)):
        if seen[y0, x0]: continue
        stack = [(y0, x0)]; seen[y0, x0] = True; pts = []
        while stack:
            y, x = stack.pop(); pts.append((y, x))
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    v, u = y + dy, x + dx
                    if 0 <= v < m and 0 <= u < m and low[v, u] and not seen[v, u]:
                        seen[v, u] = True; stack.append((v, u))
        p = np.array(pts)
        if len(p) < min_area: continue
        mask = np.zeros_like(low); mask[p[:, 0], p[:, 1]] = True
        g = mask.copy()
        g[1:] |= mask[:-1]; g[:-1] |= mask[1:]; g[:, 1:] |= mask[:, :-1]; g[:, :-1] |= mask[:, 1:]
        y1, x1 = p.min(0) * k; y2, x2 = (p.max(0) + 1) * k
        out.append((g.repeat(k, 0).repeat(k, 1), (max(y1 - 4, 0), min(y2 + 4, n), max(x1 - 4, 0), min(x2 + 4, n))))
    return out


class Sprite:
    """Кусочек снимка: низ — черенок. pre — цвет, умноженный на прозрачность."""
    def __init__(s, col, nor, alpha, stem="down", root=None):
        k = {"down": 0, "left": 1, "right": 3, "up": 2}[stem]
        n = nor * 2 - 1
        for _ in range(k):  # поворот против часовой: левый край уходит вниз
            col, alpha = np.rot90(col), np.rot90(alpha)
            n = np.rot90(n); n = np.stack([-n[..., 1], n[..., 0], n[..., 2]], -1)
        s.lv = []
        d = np.concatenate([col * alpha[..., None], n * alpha[..., None], alpha[..., None]], -1)
        while True:
            h, w = d.shape[:2]
            s.lv.append(d)
            if min(h, w) < 12: break
            d = half(d[:h // 2 * 2, :w // 2 * 2])
        h, w = alpha.shape
        if root is None:
            row = alpha[int(h * 0.955):int(h * 0.985)].sum(0)
            root = ((row * np.arange(w)).sum() / max(row.sum(), 1e-3) / w, 0.985)
        s.root = root; s.h, s.w = h, w


class Canvas:
    """Рисуем снизу вверх: каждое следующее ложится поверх. Каналы: цвет ×a, нормаль ×a, a."""
    def __init__(s, n, wide=1.0):
        """wide — во сколько раз растянуть листья поперёк: карточка потом сожмётся во столько же."""
        s.n = n; s.d = np.zeros((n, n, 7), np.float32); s.wide = wide

    def stamp(s, sp, x, y, ang, length, tint=(1, 1, 1), squash=1.0, tilt=(0, 0), flip=False):
        """x, y — куда черенок (доли полотна, y вниз), ang — куда смотрит верх (0 — вверх, по часовой), length — длина в долях."""
        n = s.n; L = length * n
        k = 0
        while k + 1 < len(sp.lv) and sp.lv[k + 1].shape[0] >= L * 0.95: k += 1
        t = sp.lv[k]; h, w = t.shape[:2]; sc = L / h
        ca, sa = np.cos(ang), np.sin(ang)
        rx, ry = sp.root[0] * w, sp.root[1] * h
        cor = np.array([(a, b) for a in (-rx, w - rx) for b in (-ry, h - ry)]) * sc
        cor[:, 0] *= squash * (-1 if flip else 1)
        X = x * n + (cor[:, 0] * ca - cor[:, 1] * sa) * s.wide; Y = y * n + cor[:, 0] * sa + cor[:, 1] * ca
        x0, x1, y0, y1 = max(int(X.min()), 0), min(int(X.max()) + 2, n), max(int(Y.min()), 0), min(int(Y.max()) + 2, n)
        if x1 <= x0 or y1 <= y0: return
        px, py = np.meshgrid(np.arange(x0, x1) + 0.5 - x * n, np.arange(y0, y1) + 0.5 - y * n)
        px = px / s.wide
        u = (px * ca + py * sa) / (sc * squash * (-1 if flip else 1)) + rx - 0.5
        v = (-px * sa + py * ca) / sc + ry - 0.5
        ok = (u >= 0) & (v >= 0) & (u < w - 1.001) & (v < h - 1.001)
        if not ok.any(): return
        u, v = u[ok], v[ok]
        i, j = u.astype(int), v.astype(int); f, g = (u - i)[:, None], (v - j)[:, None]
        c = (t[j, i] * (1 - f) + t[j, i + 1] * f) * (1 - g) + (t[j + 1, i] * (1 - f) + t[j + 1, i + 1] * f) * g
        a = c[:, 6:7]
        nx = c[:, 3:4] * (-1 if flip else 1) + a * tilt[0]; ny = c[:, 4:5] + a * tilt[1]
        # нормаль: y вверх; поворот по часовой на ang
        nn = np.concatenate([nx * ca + ny * sa, -nx * sa + ny * ca, c[:, 5:6]], 1)
        new = np.concatenate([c[:, :3] * np.asarray(tint, np.float32), nn, a], 1)
        area = s.d[y0:y1, x0:x1]
        area[ok] = area[ok] * (1 - a) + new

    def line(s, pts, r0, r1, col, main=False):
        """Веточка: ломаная в долях полотна, толщина в долях. main — не терять вдали."""
        if main: s.__dict__.setdefault("main", []).append((pts, r0, r1, col))
        n = s.n; pts = np.asarray(pts, float) * n
        m = len(pts) - 1
        for q in range(m):
            a, b = pts[q], pts[q + 1]
            ra, rb = (r0 + (r1 - r0) * q / m) * n, (r0 + (r1 - r0) * (q + 1) / m) * n
            R = max(ra, rb) + 1.5
            x0, x1 = max(int(min(a[0], b[0]) - R), 0), min(int(max(a[0], b[0]) + R) + 1, n)
            y0, y1 = max(int(min(a[1], b[1]) - R), 0), min(int(max(a[1], b[1]) + R) + 1, n)
            if x1 <= x0 or y1 <= y0: continue
            px, py = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
            d = b - a; L2 = max(d @ d, 1e-6); L = np.sqrt(L2)
            t = np.clip(((px - a[0]) * d[0] + (py - a[1]) * d[1]) / L2, 0, 1)
            off = ((px - a[0]) * d[1] - (py - a[1]) * d[0]) / L
            dist = np.hypot(px - a[0] - d[0] * t, py - a[1] - d[1] * t)
            rr = ra + (rb - ra) * t
            al = np.clip(rr - dist + 0.5, 0, 1)[..., None]
            side = np.clip(off / np.maximum(rr, 0.7), -0.9, 0.9)
            N = np.stack([side * d[1] / L, side * d[0] / L, np.sqrt(1 - side ** 2)], -1)
            c = np.asarray(col, np.float32) * (0.85 + 0.25 * side[..., None])
            area = s.d[y0:y1, x0:x1]
            area[:] = area * (1 - al) + np.concatenate([c * al, N * al, al], -1)

    def shade(s, k):
        s.d[..., :3] *= k

    def under(s, top, k, wide=0.03):
        """Положить поверх слой top. Нижний темнеет только под листвой: край ветки, за которым небо, остаётся светлым."""
        a = top.d[..., 6:7]; low = a
        while low.shape[0] > 4 / wide: low = half(low)
        for _ in range(2): low = (low + np.roll(low, 1, 0) + np.roll(low, -1, 0) + np.roll(low, 1, 1) + np.roll(low, -1, 1)) / 5
        while low.shape[0] < s.n: low = up(low)
        s.d[..., :3] *= 1 - k * np.clip(low * 1.3, 0, 1); s.d = s.d * (1 - a) + top.d
        s.__dict__.setdefault("main", []).extend(getattr(top, "main", []))


def fill(rgb_pre, a):
    """Цвет за краем листа: растянуть соседний, чтобы не было каймы."""
    stack = [(rgb_pre, a)]
    while stack[-1][0].shape[0] > 1:
        c, w = stack[-1]; stack.append((half(c), half(w)))
    c, w = stack[-1]; cur = c / np.maximum(w, 1e-4)
    for c, w in reversed(stack[:-1]):
        cur = up(cur); k = np.clip(w * 4, 0, 1)
        cur = c / np.maximum(w, 1e-4) * k + cur * (1 - k)
    return cur


def chain(name, tiles, tr, sharp=True):
    """Собрать 4 карточки 2×2 и записать цвет+маску и нормаль(xy)+просвет+шероховатость."""
    n = tiles[0].n
    d = np.concatenate([np.concatenate([tiles[0].d, tiles[1].d], 1), np.concatenate([tiles[2].d, tiles[3].d], 1)], 0)
    while d.shape[0] > 2048: d = half(d)
    N = d.shape[0]
    a0 = d[..., 6:7]
    q = [half_to(a0, N // 2, i) for i in range(4)]
    cover = [(t > 0.5).mean() for t in q]
    raw_c, raw_n = b"", b""; level = 0
    edges = []  # очертания: по 32 полосам сверху вниз крайние столбцы, 0..1; по ним grow.py обрезает карточки
    for t in q:
        b = (t[..., 0] > 0.25).reshape(32, t.shape[0] // 32, -1).any(1); edges.append([[float(v.argmax()) / len(v), 1 - float(v[::-1].argmax()) / len(v)] if v.any() else None for v in b])
    json.dump(edges, open(f"{OUT}/{name}_edges.json", "w"))
    full = fill(d[..., :6], a0); a = a0; pre = full * 1.0
    while True:
        m = a.shape[0]
        al = a * 1.0; rgb = pre[..., :3] * 1.0; k = m // 2
        if level and k >= 4:  # закрыто столько же, сколько вблизи: край режем по 0,5 на любом расстоянии
            for i in range(4):
                t = half_to(al, k, i); want = min(max(int(cover[i] * k * k), 1), k * k - 1)
                edge = max(np.partition(t.ravel(), k * k - want)[k * k - want], 0.02); t[:] = np.clip(t * 0.5 / edge, 0, 1)
                if k < 48: continue
                thin = Canvas(k)  # прутья не уже точки
                for pts, r0, r1, col in getattr(tiles[i], "main", []): thin.line(pts, max(r0, 0.56 / k), max(r1, 0.46 / k), col)
                w = thin.d[..., 6:7]; half_to(rgb, k, i)[:] = half_to(rgb, k, i) * (1 - w * (t < 0.5)) + thin.d[..., :3] * (t < 0.5); t[:] = np.maximum(t, w)
        nn = pre[..., 3:6]; nn = nn / np.maximum(np.linalg.norm(nn, axis=-1, keepdims=True), 1e-4)
        c = np.concatenate([np.clip(rgb, 0, 1), np.clip(al, 0, 1)], -1)
        lum = pre[..., :3].mean(-1, keepdims=True)
        w = np.concatenate([nn[..., :2] * 0.5 + 0.5, np.clip(tr(rgb), 0, 1), np.clip(lum * 2, 0, 1)], -1)
        if m == N: save_png(f"{OUT}/{name}.png", c); save_png(f"{OUT}/{name}_n.png", w[..., :3])
        raw_c += (c * 255 + 0.5).astype(np.uint8).tobytes(); raw_n += (w * 255 + 0.5).astype(np.uint8).tobytes()
        if m == 1: break
        level += 1
        # цвет усредняем с весом маски, чтобы вдали не темнело
        wgt = a + 1e-3
        pre = half(pre * wgt) / half(wgt); a = half(a)
    open(f"{OUT}/{name}_c.raw", "wb").write(raw_c); open(f"{OUT}/{name}_n.raw", "wb").write(raw_n)
    print(name, "закрыто", [round(float(x), 2) for x in cover])


def half_to(a, k, i):
    y, x = (i // 2) * k, (i % 2) * k
    return a[y:y + k, x:x + k]


def bark(name, rgb, nor, rough):
    c = np.concatenate([rgb, rough[..., None]], -1); w = np.concatenate([nor, np.ones_like(rough)[..., None]], -1)
    save_png(f"{OUT}/{name}.png", c[..., :3])
    rc, rn = b"", b""
    while True:
        rc += (np.clip(c, 0, 1) * 255 + 0.5).astype(np.uint8).tobytes(); rn += (np.clip(w, 0, 1) * 255 + 0.5).astype(np.uint8).tobytes()
        if c.shape[0] == 1: break
        c, w = half(c), half(w)
    open(f"{OUT}/{name}_c.raw", "wb").write(rc); open(f"{OUT}/{name}_n.raw", "wb").write(rn)


def grey(c, k):  # k — сколько цвета оставить
    l = c @ np.array([.3, .59, .11], np.float32)
    return l[..., None] + (c - l[..., None]) * k


def wobble(r, x, y, ang, length, m, bend, jit=0.05):
    """Ломаная от (x, y) под углом ang (0 — вверх), bend — поворот к концу."""
    p = [(x, y)]; j = 0
    for i in range(m):
        j = j * 0.6 + r.normal(0, jit)
        t = ang + bend * (i + 1) / m + j
        x += np.sin(t) * length / m; y -= np.cos(t) * length / m
        p.append((x, y))
    return p


def along(p, t):
    p = np.asarray(p); u = t * (len(p) - 1); i = min(int(u), len(p) - 2)
    d = p[i + 1] - p[i]
    return p[i] + d * (u - i), np.arctan2(d[0], -d[1])


T = 2048  # одна карточка, потом уменьшается вдвое


def fir_sprites():
    c, n, a = load("ph/fir_tree_01_twig_diff_2k.jpg", 2048), load("ph/fir_tree_01_twig_nor_gl_2k.jpg", 2048), load("ph/fir_tree_01_twig_alpha_2k.png", 2048, True)
    a = a.copy(); a[:, :340] = 0; a[1560:, 1000:] = np.where(np.arange(2048 - 1000) > 700, 0, a[1560:, 1000:]); a[1720:] = 0
    s = []
    for m, (y1, y2, x1, x2) in parts(a):
        q = (a * m)[y1:y2, x1:x2]
        s.append(Sprite(c[y1:y2, x1:x2], n[y1:y2, x1:x2], q))
    s.sort(key=lambda q: -q.h)
    print("еловых веточек", [(q.h, q.w) for q in s])
    return s


def spruce():
    s = fir_sprites(); big = s[:3]; mid = s[3:5] if len(s) > 4 else s[:3]
    r = np.random.default_rng(5); tiles = []
    wood = (0.17, 0.13, 0.10)
    def tint(k): g = r.uniform(0.82, 1.12) * k; return (g * r.uniform(0.92, 1.08), g, g * r.uniform(0.9, 1.05))
    # лапа: сбоку веточки вперёд и вниз, на конце светлее
    for v in range(3):
        c = Canvas(T); L = 0.93 if v < 2 else 0.95
        ax = wobble(r, 0.5, 0.995, 0, L * 0.86, 10, r.normal(0, 0.12), 0.03)
        for layer in range(2):
            m = 13
            for i in range(m):
                t = (i + 0.4) / m
                (x, y), d = along(ax, t)
                ln = (0.50 if v < 2 else 0.40) * (1 - 0.62 * t) * (0.55 + 0.45 * min(1, t * 5 + 0.3)) * r.uniform(0.8, 1.12)
                sd = 1 if (i + layer) % 2 else -1
                c.stamp(big[r.integers(len(big))], x, y, d + sd * r.uniform(0.75, 1.1), ln, tint(0.7 + 0.3 * layer), r.uniform(0.7, 1.0), (r.normal(0, .25), r.normal(0, .25)), r.random() < .5)
            if layer == 0: c.shade(0.62)
        c.line(ax, 0.0065, 0.002, wood)
        for i in range(9):  # поверх стержня
            (x, y), d = along(ax, (i + 0.5) / 9)
            c.stamp(mid[r.integers(len(mid))], x, y, d + r.normal(0, 0.45), 0.17 * r.uniform(0.8, 1.2), tint(1.0), r.uniform(0.6, 1), (r.normal(0, .3), 0), r.random() < .5)
        (x, y), d = along(ax, 0.93)
        c.stamp(big[0], x, y, d, 0.2, tint(1.1))
        tiles.append(c)
    # висячие веточки под лапой: от верхнего края вниз
    c = Canvas(T)
    for layer in range(3):
        for i in range(9):
            x = 0.09 + 0.82 * (i + r.uniform(-.3, .3)) / 8; ln = r.uniform(0.35, 0.72) * (1 - 0.5 * abs(x - 0.5))
            p = wobble(r, x, 0.02, np.pi + (0.5 - x) * -0.5, ln, 6, r.normal(0, 0.25), 0.05)
            c.line(p, 0.003, 0.0015, wood)
            for k in range(5):
                (u, v), d = along(p, (k + 0.3) / 5)
                c.stamp(big[r.integers(len(big))], u, v, d + (1 if k % 2 else -1) * r.uniform(0.15, 0.6), 0.23 * r.uniform(0.8, 1.15), tint(0.75 + 0.12 * layer), r.uniform(0.5, 0.9), (r.normal(0, .3), r.normal(0, .3)), r.random() < .5)
        if layer < 2: c.shade(0.75)
    tiles.append(c)
    for c in tiles:  # тёмная сизая хвоя
        a = c.d[..., 6:7]; rgb = c.d[..., :3] / np.maximum(a, 1e-3)
        c.d[..., :3] = np.clip(grey(rgb, 0.62) * np.array([0.78, 0.86, 0.80]), 0, 1) * a
    chain("spruce", tiles, lambda c: np.clip(c.mean(-1, keepdims=True) * 1.2, 0, 0.35))


def pine():
    c0, n0, a0 = load("ph/pine_tree_01_twig_diff_2k.jpg", 2048), load("ph/pine_tree_01_twig_nor_gl_2k.jpg", 2048), load("ph/pine_tree_01_twig_alpha_2k.png", 2048, True)
    y1, y2, x1, x2 = 40, 900, 50, 460
    one = np.zeros_like(a0); one[y1:y2, x1:x2] = a0[y1:y2, x1:x2]
    one = one * max(parts(one), key=lambda q: q[0].sum())[0]  # без обрезков соседей
    tuft = Sprite(c0[y1:y2, x1:x2], n0[y1:y2, x1:x2], one[y1:y2, x1:x2])
    r = np.random.default_rng(9); tiles = []
    wood = (0.24, 0.17, 0.12)
    def tint(k): g = r.uniform(0.8, 1.15) * k; return (g * r.uniform(0.92, 1.08), g, g * r.uniform(0.9, 1.05))
    def brush(c, p, k):
        """Пучок длинной хвои на конце веточки: иглы веером, под ними снимок побега."""
        (x, y), d = along(p, 0.93); c.stamp(tuft, x, y, d, r.uniform(0.17, 0.22), tint(k * 0.85), r.uniform(0.8, 1.1), (r.normal(0, .3), r.normal(0, .3)), r.random() < .5)
        for i in range(46):
            t = 0.55 + 0.45 * r.random() ** 0.6; (x, y), d = along(p, min(t, 0.999)); a = d + r.normal(0, 0.75) * (1.25 - 0.55 * t); g = np.array(tint(k)) * NEEDLE * r.uniform(0.7, 1.35)
            ln = r.uniform(0.07, 0.115); q = wobble(r, x, y, a, ln, 2, (d - a) * 0.25, 0.03); c.line(q, 0.0017, 0.0009, tuple(g))
    NEEDLE = np.array([0.30, 0.36, 0.22])
    for v in range(4):  # редкая лапа: сук и несколько пучков, между ними небо
        c = Canvas(T); cnt = (6, 7, 5, 8)[v]
        for layer in range(2):
            ax = wobble(r, 0.5, 0.99, r.normal(0, 0.10), r.uniform(0.66, 0.76), 9, r.normal(0, 0.35), 0.10); twigs = []
            for i in range(cnt):
                t = 0.22 + 0.74 * (i + r.random()) / cnt; (x, y), d0 = along(ax, t); a = d0 + (1 if (i + layer) % 2 else -1) * r.uniform(0.55, 1.15)
                twigs.append(wobble(r, x, y, a, r.uniform(0.18, 0.36) * (1.15 - 0.6 * t), 6, -(a - d0) * 0.6, 0.08))
            twigs.append(ax[-4:])
            for p in twigs[:-1]: c.line(p, 0.0048, 0.0028, wood, True)
            c.line(ax, 0.0085, 0.0035, wood, True)
            for p in twigs: brush(c, p, 0.74 + 0.26 * layer)
            if layer == 0: c.shade(0.72)
        tiles.append(c)
    for c in tiles:
        a = c.d[..., 6:7]; rgb = c.d[..., :3] / np.maximum(a, 1e-3)
        c.d[..., :3] = np.clip(grey(rgb, 0.7) * np.array([0.86, 0.95, 0.84]), 0, 1) * a
    chain("pine", tiles, lambda c: np.clip(c.mean(-1, keepdims=True) * 1.2, 0, 0.35))


def leaf(r, lobed):
    """Нарисованный лист, черенком вниз: берёзовый (зубчатый, с острым концом) или дубовый (лопастной)."""
    n = 256; v, u = np.mgrid[0:n, 0:n].astype(np.float32); t = 1 - (v + 0.5) / n; x = (u + 0.5) / n * 2 - 1
    x = x - r.normal(0, 0.10) * np.sin(np.pi * t)  # лист чуть изогнут
    k = np.clip((t - 0.14) / 0.85, 0, 1); near = np.abs(x)
    if lobed:
        f = r.uniform(4.2, 5.4); wave = np.sin((k * f - near * 0.35 + 0.1 * np.sign(x) * r.uniform(-1, 1)) * 2 * np.pi - 1.6)
        w = 0.66 * np.clip(np.sin(np.pi * k ** 1.35), 0, 1) ** 0.75 * (0.80 + 0.24 * wave)
    else:
        w = 0.72 * np.clip(np.sin(np.pi * k ** 0.62), 0, 1) ** 0.95 * (1 - 0.35 * k); w = w * (1 - 0.13 * ((k * 13 + near * 2) % 1))
    a = np.clip((w - near) * n / 2 + 0.5, 0, 1) * (k > 0) * (k < 1)
    a = np.maximum(a, np.clip((0.022 - near) * n / 2 + 0.5, 0, 1) * (t < 0.2) * (t > 0.015))  # черенок
    side = (k * 6.5 - near * 1.7) % 1; vein = np.exp(-(np.minimum(side, 1 - side) / 0.07) ** 2) * 0.6 + np.exp(-(near / 0.035) ** 2)
    blot = lattice(n, 5, 5, int(r.integers(1 << 30))) - 0.5
    l = 0.90 + 0.16 * np.clip(vein, 0, 1) + 0.28 * blot + 0.10 * (0.5 - side)
    warm = np.clip(near / np.maximum(w, 0.05), 0, 1) ** 4 * r.uniform(0, 0.16) + np.clip(blot - 0.25, 0, 1) * 0.6  # край и пятна желтее
    col = np.stack([l * (1 + warm), l * (1 + warm * 0.3), l * (1 - warm)], -1) * 0.62
    nx = np.sign(x) * 0.28 * np.clip(near / 0.05, 0, 1) + 0.25 * (side - 0.5); ny = 0.30 * (side - 0.5) + r.normal(0, 0.1)
    nor = np.stack([nx, ny, np.sqrt(np.clip(1 - nx ** 2 - ny ** 2, 0, 1))], -1) * 0.5 + 0.5
    return Sprite(col, nor, a.astype(np.float32), root=(0.5, 0.985))


def leafy(c, r, sprites, p, cnt, size, k, start=0.05, droop=0.0, spread=1.0):
    """Листья вдоль веточки p; k — светлота слоя."""
    for i in range(cnt):
        t = start + (1 - start) * (i + r.random()) / cnt
        (x, y), d = along(p, min(t, 0.999))
        a = d + (1 if i % 2 else -1) * r.uniform(0.2, 1.4) * spread
        a = a + droop * np.sin(np.pi - a)  # лист свисает
        g = r.uniform(0.74, 1.16) * k; y_ = max(r.normal(0, 0.07), -0.06)  # лист к листу: светлее, желтее
        c.stamp(sprites[r.integers(len(sprites))], x, y, a, size * r.uniform(0.7, 1.2), (g * (1 + y_), g, g * (1 - y_)), r.uniform(0.4, 1.0), (r.normal(0, .35), r.normal(0, .35)), r.random() < .5)


def thin_leaf(c):  # просвет: светлее лист — тоньше
    return np.clip(c.mean(-1, keepdims=True) * 1.25, 0, 1)


def birch():
    r = np.random.default_rng(21); s = [leaf(r, False) for _ in range(8)]; tiles = []
    wood = (0.20, 0.155, 0.13); size = 0.040  # прядь около двух метров, лист 7–8 см
    # пряди сверху вниз: две полные, пореже и редкая
    for st, cnt in ((4, 30), (5, 26), (4, 24), (4, 17)):
        c = Canvas(T, 2.7)
        for layer in range(2):
            top = Canvas(T, 2.7)
            for i in range(st):
                x = 2 * (i + r.uniform(0.15, .85)) / st - 1
                ln = r.uniform(0.40, 0.97) * (1 - 0.2 * abs(x))
                p = wobble(r, 0.5 + x * 0.33, 0.01, np.pi - x * 0.35, ln, 12, x * 0.35, 0.06)
                top.line(p, 0.0042, 0.0022, wood, True)
                for b in range(3):  # тонкие боковые
                    (u, w), d = along(p, r.uniform(0.05, 0.75))
                    q = wobble(r, u, w, d + r.choice([-1, 1]) * r.uniform(0.25, 0.7), r.uniform(0.08, 0.2), 5, 0, 0.08)
                    top.line(q, 0.0026, 0.0016, wood); leafy(top, r, s, q, cnt // 4, size, 0.86 + 0.12 * layer, 0.1, 0.7)
                leafy(top, r, s, p, cnt, size, 0.86 + 0.12 * layer, 0.01, 0.7)
            c.under(top, 0.40)
        tiles.append(c)
    chain("birch", tiles, thin_leaf)


def broad():
    r = np.random.default_rng(33); s = [leaf(r, True) for _ in range(8)]; tiles = []
    wood = (0.17, 0.135, 0.115)
    # веточка: побеги в стороны, на них пучки листьев, между пучками небо; последняя самая редкая
    for side, cnt, size in ((7, 7, 0.150), (8, 6, 0.145), (6, 8, 0.155), (5, 6, 0.160)):
        c = Canvas(T)
        for layer in range(2):
            top = Canvas(T)
            ax = wobble(r, 0.5, 0.99, r.normal(0, 0.08), r.uniform(0.70, 0.78), 10, r.normal(0, 0.25), 0.07)
            top.line(ax, 0.0055, 0.0022, wood, True); ends = [ax[-4:]]
            for i in range(side):
                g = 0.10 + 0.82 * (i + r.uniform(0.2, 0.8)) / side; (x, y), d0 = along(ax, g)
                a = d0 + (1 if (i + layer) % 2 else -1) * r.uniform(0.65, 1.15); ln = r.uniform(0.26, 0.44) * (1.15 - 0.6 * g)
                p = wobble(r, x, y, a, ln, 8, -(a - d0) * 0.4, 0.09); top.line(p, 0.0036, 0.0018, wood, True); ends.append(p)
            for p in ends:
                leafy(top, r, s, p, cnt, size, 0.86 + 0.14 * layer, 0.34, 0.25)
                (x, y), d = along(p, 0.97); leafy(top, r, s, [(x, y), (x + 0.01 * np.sin(d), y - 0.01 * np.cos(d))], 2, size, 0.95 + 0.1 * layer, 0.2, 0.2, 0.5)
            c.under(top, 0.42)
        tiles.append(c)
    chain("broad", tiles, thin_leaf)


def lattice(n, cx, cy, seed):
    """Плавный шум без шва, cx × cy клеток."""
    g = np.random.default_rng(seed).random((cy, cx)).astype(np.float32)
    x, y = np.arange(n) / n * cx, np.arange(n) / n * cy
    i, j = x.astype(int), y.astype(int); f, h = x - i, y - j
    f, h = (f * f * (3 - 2 * f))[None], (h * h * (3 - 2 * h))[:, None]
    i2, j2 = (i + 1) % cx, (j + 1) % cy
    return (g[np.ix_(j, i)] * (1 - f) + g[np.ix_(j, i2)] * f) * (1 - h) + (g[np.ix_(j2, i)] * (1 - f) + g[np.ix_(j2, i2)] * f) * h


def barks():
    n = 1024
    def acg(k): b = f"acg/{k}/{k}_2K-JPG_"; return load(b + "Color.jpg", n), load(b + "NormalGL.jpg", n), load(b + "Roughness.jpg", n, True)
    # берёза: гладкая белёсая береста, поперёк чёрточки, местами чёрные ромбы-трещины
    c, nn, ro = acg("Bark009")
    l = c.mean(-1); l = (l - l.mean()) / l.std()
    base = np.array([0.74, 0.72, 0.685]) * (1 + 0.07 * l[..., None]) * (0.86 + 0.28 * lattice(n, 5, 9, 1))[..., None]
    base = base * (1 - 0.16 * lattice(n, 4, 60, 2)[..., None])  # кольца
    d = np.zeros((n, n)); r = np.random.default_rng(3); yy, xx = np.mgrid[0:n, 0:n]
    for _ in range(230):  # чечевички
        x, y, w, h = r.integers(n), r.integers(n), r.uniform(10, 62), r.uniform(1.3, 3.8)
        dx = (xx[0] - x + n / 2) % n - n / 2; dy = (yy[:, 0] - y + n / 2) % n - n / 2
        ex = np.exp(-(dx / w) ** 4)[None]; ey = np.exp(-(dy / h) ** 2)[:, None]
        d = np.maximum(d, ex * ey * r.uniform(0.35, 0.95))
    wob = (lattice(n, 40, 40, 4) - 0.5) * 60 + (lattice(n, 12, 12, 5) - 0.5) * 60
    for _ in range(13):  # чёрные трещины
        x, y, w, h = r.integers(n), r.integers(n), r.uniform(50, 130), r.uniform(26, 75)
        dx = (xx - x + n / 2) % n - n / 2 + wob; dy = (yy - y + n / 2) % n - n / 2 + wob.T * 0.6
        q = np.abs(dx) / w + np.abs(dy) / h
        d = np.maximum(d, np.clip((1.05 - q) * 3, 0, 1) * (0.72 + 0.28 * lattice(n, 90, 60, 6)))
    dark = np.array([0.075, 0.066, 0.06]) * (0.7 + 0.8 * lattice(n, 70, 110, 7))[..., None]
    col = base * (1 - d[..., None]) + dark * d[..., None]
    gy, gx = np.gradient(-d * 6); N = nn * 2 - 1; N[..., :2] *= 0.6; N[..., 0] -= gx; N[..., 1] += gy
    N /= np.linalg.norm(N, axis=-1, keepdims=True)
    bark("bark_birch", col, N * 0.5 + 0.5, 0.72 + 0.2 * d)
    c = load("ph/fir_tree_01_bark_diff_2k.jpg", n); m = load("ph/fir_tree_01_bark_nor_gl_2k.jpg", n)
    bark("bark_spruce", grey(c, 0.7) * 1.15, m, np.full((n, n), 0.9, np.float32))
    c, nn, ro = acg("Bark004")
    bark("bark_pine", grey(c, 0.9) * np.array([0.52, 0.46, 0.42]), nn, np.maximum(ro, 0.75))
    c, nn, ro = acg("Bark012")
    bark("bark_broad", grey(c, 0.45) * np.array([0.40, 0.375, 0.37]), nn, np.maximum(ro, 0.8))


for f in (spruce, pine, birch, broad, barks):
    if not only or f.__name__ in only: f()
