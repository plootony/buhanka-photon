"""Кирпичики городка: сетка из четырёхугольников с атрибутами материала, запекание затенения и света подъездных ламп (лучами Blender).
Оси Godot: Y вверх. Лицо четырёхугольника — туда, куда смотрит a × b."""
import math, struct
import numpy as np

# слои атласа (textures.py)
CONC, GRAVEL, PLASTER, PEEL, SILIC, BRICK, IRON, METAL, WOOD, BITUM, SIGN, MOSAIC = range(12)
# вывески: x, y, w, h на листе 1024
SIGNS = dict(food=(0, 0, 1024, 160), stop=(0, 160, 512, 128), shoes=(512, 160, 512, 128), times=(0, 288, 256, 384), board=(256, 288, 256, 256), bus=(768, 288, 192, 288), volt=(256, 544, 128, 128), four=(384, 544, 128, 128),
             **{f"no{i}": (512, 288 + i * 64, 256, 64) for i in range(6)}, **{f"ent{i}": (768 + i % 2 * 128, 576 + i // 2 * 40, 128, 40) for i in range(4)}, boiler=(768, 656, 256, 48), **{f"d{i}": (i * 64, 672, 64, 32) for i in range(12)},
             **{f"ad{i}": q for i, q in enumerate(((268, 300, 84, 116), (362, 296, 70, 98), (440, 310, 62, 88), (274, 428, 96, 66), (380, 408, 60, 84), (446, 412, 56, 118)))})
X, Y, Z = np.eye(3)
v3 = lambda *a: np.array(a, float)


def rot_y(deg):
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg)); return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def rot_x(deg):
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg)); return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])


def rot_z(deg):
    c, s = math.cos(math.radians(deg)), math.sin(math.radians(deg)); return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


class Mesh:
    def __init__(self):
        self.wall, self.glass = [], []  # куски: (pos, nrm, tan, uv, color, c0, c1, idx)
        self.R, self.t, self.stack = np.eye(3), np.zeros(3), []
        self.lamps = []  # точки света подъездов: положение, сила
        self.seed = 0.5

    # --- система координат
    def push(self, t=(0, 0, 0), R=None):
        self.stack.append((self.R, self.t)); self.t = self.R @ v3(*t) + self.t
        if R is not None: self.R = self.R @ R
        return self

    def pop(self): self.R, self.t = self.stack.pop()

    def __enter__(self): return self
    def __exit__(self, *a): self.pop()

    # --- стенка
    def raw(self, pos, nrm, tan, uv, idx, lay, tint, panel=None, grime=0.15, to=None):
        n = len(pos); pos = np.asarray(pos, float) @ self.R.T + self.t
        nrm = np.broadcast_to(np.asarray(nrm, float), (n, 3)) @ self.R.T; tan = np.broadcast_to(np.asarray(tan, float), (n, 3)) @ self.R.T
        col = np.empty((n, 4)); col[:, :3] = tint; col[:, 3] = lay / 255
        c0 = np.zeros((n, 4)) if panel is None else np.asarray(panel, float)
        c1 = np.zeros((n, 4)); c1[:, 0] = grime; c1[:, 1] = 1; c1[:, 2] = self.seed
        (self.wall if to is None else to).append([pos, nrm, tan, np.asarray(uv, float), col, c0, c1, np.asarray(idx, int)])

    def quad(self, o, a, b, w, h, lay, tint, uv=(0.0, 0.0), panel=None, grime=0.15, cut=1):
        """panel=(x, y, W, H) — место левого нижнего угла в панели и её размер; grime — число или функция (x, y) от угла."""
        o, a, b = np.asarray(o, float), np.asarray(a, float), np.asarray(b, float)
        nx, ny = (cut if isinstance(cut, tuple) else (cut, cut))
        x, y = np.meshgrid(np.linspace(0, w, nx + 1), np.linspace(0, h, ny + 1)); x, y = x.ravel(), y.ravel()
        pos = o + x[:, None] * a + y[:, None] * b
        i = (np.arange(ny)[:, None] * (nx + 1) + np.arange(nx)).ravel()[:, None]
        idx = (i + np.array([0, nx + 2, 1, 0, nx + 1, nx + 2])).ravel()
        g = grime(x, y) if callable(grime) else grime
        p = None if panel is None else np.stack([panel[0] + x, panel[1] + y, 0 * x + panel[2], 0 * x + panel[3]], -1)
        self.raw(pos, np.cross(a, b), a, np.stack([uv[0] + x, uv[1] + y], -1), idx, lay, tint, p, g)

    def two(self, o, a, b, w, h, lay, tint, **k):
        self.quad(o, a, b, w, h, lay, tint, **k); o = np.asarray(o, float); a = np.asarray(a, float)
        self.quad(o + a * w, -a, b, w, h, lay, tint, **k)

    def sign(self, o, a, b, w, h, name, tint=(1, 1, 1), lay=SIGN):
        x, y, sw, sh = SIGNS[name] if isinstance(name, str) else name
        o, a, b = (np.asarray(q, float) for q in (o, a, b)); u0, u1, v0, v1 = x / 1024, (x + sw) / 1024, (y + sh) / 1024, y / 1024
        self.raw([o, o + a * w, o + a * w + b * h, o + b * h], np.cross(a, b), a, [(u0, -v0), (u1, -v0), (u1, -v1), (u0, -v1)], [0, 2, 1, 0, 3, 2], lay, np.asarray(tint) , None, 0.05)

    def box(self, lo, hi, lay, tint, faces="xXyYzZ", grime=0.2, along=None):
        """along: 'x','y','z' — вдоль чего идёт текстура (доски)."""
        lo, hi = np.asarray(lo, float), np.asarray(hi, float); s = hi - lo; u = (lo[0] + lo[2]) * 0.71
        F = dict(Z=((lo[0], lo[1], hi[2]), X, Y, s[0], s[1]), z=((hi[0], lo[1], lo[2]), -X, Y, s[0], s[1]), X=((hi[0], lo[1], hi[2]), -Z, Y, s[2], s[1]), x=((lo[0], lo[1], lo[2]), Z, Y, s[2], s[1]),
                 Y=((lo[0], hi[1], hi[2]), X, -Z, s[0], s[2]), y=((lo[0], lo[1], lo[2]), X, Z, s[0], s[2]))
        for f in faces:
            o, a, b, w, h = F[f]
            if along and abs(np.dot(a, dict(x=X, y=Y, z=Z)[along])) < 0.5 and abs(np.dot(b, dict(x=X, y=Y, z=Z)[along])) > 0.5:  # повернуть текстуру
                o = np.asarray(o, float); pos = [o, o + a * w, o + a * w + b * h, o + b * h]; k = u + lo[1]
                self.raw(pos, np.cross(a, b), b, [(k, 0), (k, -w), (k + h, -w), (k + h, 0)], [0, 2, 1, 0, 3, 2], lay, tint, None, grime)
            else: self.quad(o, a, b, w, h, lay, tint, (u, lo[1]), None, grime)

    def tube(self, path, r, lay, tint, n=8, caps=False, grime=0.2):
        """Труба по точкам."""
        P = [np.asarray(p, float) for p in path]; rings = []; L = 0; d0 = None; side = None
        for i, p in enumerate(P):
            d = (P[min(i + 1, len(P) - 1)] - p); e = p - P[max(i - 1, 0)]
            d = (d / max(np.linalg.norm(d), 1e-6)) + (e / max(np.linalg.norm(e), 1e-6)); d /= np.linalg.norm(d)
            if side is None: side = np.cross(d, Y if abs(d[1]) < 0.9 else X)
            side = side - d * np.dot(side, d); side /= np.linalg.norm(side); up = np.cross(side, d)
            if i: L += np.linalg.norm(p - P[i - 1])
            k = 1.0
            if 0 < i < len(P) - 1: k = 1 / max(np.dot(d, e / np.linalg.norm(e)), 0.5)
            rings.append((p, side * k, up * k, d, L))
        t = np.linspace(0, 2 * math.pi, n + 1); pos, nrm, tan, uv = [], [], [], []
        for p, a, b, d, l in rings:
            q = np.cos(t)[:, None] * a + np.sin(t)[:, None] * b; pos.append(p + q * r); nrm.append(q / np.linalg.norm(q, axis=1, keepdims=True)); tan.append(np.broadcast_to(d, (n + 1, 3))); uv.append(np.stack([0 * t + l, t * r], -1))
        i = (np.arange(len(P) - 1)[:, None] * (n + 1) + np.arange(n)).ravel()[:, None]; idx = (i + np.array([0, 1, n + 2, 0, n + 2, n + 1])).ravel()
        self.raw(np.vstack(pos), np.vstack(nrm), np.vstack(tan), np.vstack(uv), idx, lay, tint, None, grime)
        if caps:
            for (p, a, b, d, l), s in ((rings[0], -1), (rings[-1], 1)):
                q = p + (np.cos(t[:-1])[:, None] * a + np.sin(t[:-1])[:, None] * b) * r; j = np.arange(1, n - 1); tri = np.stack([0 * j, j, j + 1], -1) if s < 0 else np.stack([0 * j, j + 1, j], -1)
                self.raw(q, d * s, a, np.stack([np.cos(t[:-1]) * r, np.sin(t[:-1]) * r], -1), tri.ravel(), lay, tint, None, grime)

    def loft(self, path, radii, lay, tint, n=6, grime=0.2):
        """Тело по кольцам разного радиуса (мешок, птица)."""
        P = np.asarray(path, float); d = P[-1] - P[0]; d /= np.linalg.norm(d); a = np.cross(d, Y if abs(d[1]) < .9 else X); a /= np.linalg.norm(a); b = np.cross(a, d); t = np.linspace(0, 2 * math.pi, n + 1); q = np.cos(t)[:, None] * a + np.sin(t)[:, None] * b
        r = np.asarray(radii, float); L = np.linalg.norm(P - P[0], axis=1); k = -np.gradient(r, L); nrm = [(q + d * z) / math.hypot(1, z) for z in np.clip(k, -4, 4)]
        i = (np.arange(len(P) - 1)[:, None] * (n + 1) + np.arange(n)).ravel()[:, None]; self.raw(np.vstack([c + q * w for c, w in zip(P, r)]), np.vstack(nrm), d, np.vstack([np.stack([0 * t + l, t * .1], -1) for l in L]), (i + np.array([0, 1, n + 2, 0, n + 2, n + 1])).ravel(), lay, tint, None, grime)

    def patch(self, o, a, w, h, tint, seed=0, lay=PLASTER, off=.006):
        """Закрашенная надпись: несколько прямоугольников валиком внахлёст."""
        r = np.random.default_rng(seed); o, a = np.asarray(o, float), np.asarray(a, float); n = np.cross(a, Y)
        for k in range(3): x, y = r.uniform(0, w * .35), r.uniform(0, h * .3); self.quad(o + a * x + Y * y + n * (off + .003 * k), a, Y, w * r.uniform(.45, .65), h * r.uniform(.5, .7), lay, np.asarray(tint) * .86 * r.uniform(.88, 1.12), (x + seed, y), grime=r.uniform(.05, .3))

    def ads(self, o, a, w, h, count, seed=0):
        """Объявления вразнобой."""
        r = np.random.default_rng(seed); o, a = np.asarray(o, float), np.asarray(a, float); n = np.cross(a, Y)
        for k in range(count):
            i = int(r.integers(6)); q = SIGNS[f"ad{i}"]; z = r.uniform(.0021, .003); t = math.radians(r.normal(0, 3)); u = a * math.cos(t) + Y * math.sin(t); self.sign(o + a * r.uniform(0, w) + Y * r.uniform(0, h) + n * (.004 + .002 * k), u, np.cross(n, u), q[2] * z, q[3] * z, f"ad{i}", (.95, .95, .92))

    # --- стекло
    def pane(self, o, a, b, w, h, kind, room=(0.8, 3.0), frame=0.0, mull=0.0, seeds=None, rng=None):
        """kind: 0 комната, 1 лестница, 2 киоск, 3 балкон, 4 лампа. room=(отступ окна от левой стены, ширина). mull — доля ширины до стойки."""
        o, a, b = (np.asarray(q, float) for q in (o, a, b)); s = seeds if seeds is not None else rng.random(3)
        n = 4; c0 = np.tile([w, h, room[0], room[1]], (n, 1)); keep = self.seed
        self.raw([o, o + a * w, o + a * w + b * h, o + b * h], np.cross(a, b), a, [(0, 0), (w, 0), (w, h), (0, h)], [0, 2, 1, 0, 3, 2], kind * 16, s, c0, 0, self.glass)
        self.glass[-1][6][:] = (frame, 1, keep, mull)

    def add(self, m):
        for src, dst in ((m.wall, self.wall), (m.glass, self.glass)):
            for p in src:
                q = [np.array(k) for k in p]; q[0] = q[0] @ self.R.T + self.t; q[1] = q[1] @ self.R.T; q[2] = q[2] @ self.R.T; dst.append(q)
        for p, k in m.lamps: self.lamps.append((self.R @ p + self.t, k))

    # --- готовое
    @staticmethod
    def merge(parts):
        n = 0; I = []
        for p in parts: I.append(p[7] + n); n += len(p[0])
        return [np.vstack([p[k] for p in parts]) for k in range(7)] + [np.concatenate(I)]

    def tris(self): return sum(len(p[7]) for p in self.wall + self.glass) // 3

    def bake(self, ground=0.0, rays=32, reach=3.5, extra=(), floor=True):
        """Затенение вершин и свет ламп у подъездов: лучи по самой сетке."""
        from mathutils.bvhtree import BVHTree
        from mathutils import Vector
        if not self.wall: return
        src = self.wall + self.glass + [p for m in extra for p in m.wall]
        V, F, n = [], [], 0
        for p in src: V.append(p[0]); F.append(p[7].reshape(-1, 3) + n); n += len(p[0])
        if floor: V.append(np.array([[-200, ground, -200], [200, ground, -200], [200, ground, 200], [-200, ground, 200]], float)); F.append(np.array([[0, 1, 2], [0, 2, 3]]) + n)
        tree = BVHTree.FromPolygons(np.vstack(V).tolist(), np.vstack(F).tolist())
        r = np.random.default_rng(1); u = (np.arange(rays) + 0.5) / rays; ph = np.arange(rays) * 2.39996; sr = np.sqrt(u); loc = np.stack([sr * np.cos(ph), sr * np.sin(ph), np.sqrt(1 - u)], -1)
        for num, p in enumerate(self.wall + self.glass):
            c = p[0].mean(0); seen = {}
            s0 = (c - p[0]) * 0.10; P = p[0] + s0 - p[1] * (s0 * p[1]).sum(1, keepdims=True) + p[1] * 0.015
            for i in range(len(P)):
                key = tuple(np.round(np.r_[P[i], p[1][i]], 2))
                if key not in seen:
                    def free(q):
                        return sum(1.0 if h is None else min(h / reach, 1.0) ** 0.7 for h in (tree.ray_cast(q, Vector(d), reach)[3] for d in D)) / rays
                    nn = p[1][i]; tt = p[2][i] - nn * np.dot(p[2][i], nn); tt /= max(np.linalg.norm(tt), 1e-6); D = loc @ np.stack([tt, np.cross(nn, tt), nn]); s = free(Vector(P[i]))
                    if s < .4: s = max(s, .85 * free(Vector(P[i] + nn * .2)))  # угол стены попал под столб или накладку
                    seen[key] = s
                p[6][i, 1] = seen[key]
            if num >= len(self.wall): continue
            for L, k in self.lamps:
                d = L - P; q = np.linalg.norm(d, axis=1)
                if q.min() > 9: continue
                e = k * np.clip((d * p[1]).sum(1) / np.maximum(q, 0.05), 0, 1) / (q * q + 0.35)
                for i in np.nonzero(e > 0.004)[0]:
                    if tree.ray_cast(Vector(P[i]), Vector(d[i] / q[i]), max(q[i] - 0.12, 0.01))[3] is not None: e[i] = 0
                p[6][:, 3] = np.maximum(p[6][:, 3], np.sqrt(np.clip(e / 4, 0, 1)))

    def write(self, path):
        sets = [(k, self.merge(q)) for k, q in ((0, self.wall), (1, self.glass)) if q]
        with open(path, "wb") as f:
            f.write(struct.pack("<I", len(sets)))
            for k, m in sets:
                f.write(struct.pack("<III", k, len(m[0]), len(m[7]))); u8 = lambda a: (np.clip(a, 0, 1) * 255 + 0.5).astype("u1").tobytes()
                f.write(m[0].astype("<f4").tobytes()); f.write(m[1].astype("<f4").tobytes()); f.write(np.column_stack([m[2], np.ones(len(m[2]))]).astype("<f4").tobytes()); f.write(m[3].astype("<f4").tobytes())
                f.write(m[4].astype("<f4").tobytes()); f.write(m[5].astype("<f2").tobytes()); f.write(u8(m[6])); f.write(m[7].astype("<u4").tobytes())
        return self.tris()


def write_shadow(path, boxes):
    """Коробки для теней: (центр x, y, z, размеры, поворот°)."""
    V, I = [], []
    for c, s, yaw in boxes:
        q = np.array([[x, y, z] for x in (-.5, .5) for y in (-.5, .5) for z in (-.5, .5)]) * s @ rot_y(yaw).T + c
        I.append(np.array([0, 1, 3, 0, 3, 2, 4, 6, 7, 4, 7, 5, 0, 4, 5, 0, 5, 1, 2, 3, 7, 2, 7, 6, 0, 2, 6, 0, 6, 4, 1, 5, 7, 1, 7, 3]) + len(V) * 8); V.append(q)
    V, I = np.vstack(V), np.concatenate(I)
    open(path, "wb").write(struct.pack("<IIII", 1, 2, len(V), len(I)) + V.astype("<f4").tobytes() + I.astype("<u4").tobytes())
