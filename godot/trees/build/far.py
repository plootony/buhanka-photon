"""Дальние картинки: съёмку assemble.gd (shoot) уменьшает вчетверо и складывает в лист 16 сторон × 16 пород.
  python3 -I trees/build/far.py <папка исходников>"""
import sys, subprocess
import numpy as np
S = sys.argv[1]; C, K = 1024, 256
def half(a): return (a[::2, ::2] + a[1::2, ::2] + a[::2, 1::2] + a[1::2, 1::2]) * 0.25
col, nor, al = np.zeros((4096, 4096, 3)), np.zeros((4096, 4096, 4)), np.zeros((4096, 4096, 1))
for v in range(16):
    for q in range(16):
        c = np.frombuffer(open(f"{S}/shoot/{v}_1_{q}.raw", "rb").read(), np.uint8).reshape(C, C, 4) / 255.
        n = np.frombuffer(open(f"{S}/shoot/{v}_2_{q}.raw", "rb").read(), np.uint8).reshape(C, C, 4) / 255.
        t = np.frombuffer(open(f"{S}/shoot/{v}_3_{q}.raw", "rb").read(), np.uint8).reshape(C, C, 4) / 255.
        n = np.concatenate([n[..., :3], t[..., :1]], -1); n = np.where(n < 0.04045, n / 12.92, ((n + 0.055) / 1.055) ** 2.4)  # снимок в sRGB, а это числа
        a = (c[..., 3:] > 0.5) * 1.0; p, m = c[..., :3] * a, n * a
        p, m, a = (half(half(t)) for t in (p, m, a))
        y, x = v * K, q * K
        al[y:y + K, x:x + K] = a; w = np.maximum(a, 1e-4); p, m = p / w, m / w
        # за краем — соседний цвет
        mean = lambda t: (t * a).sum((0, 1)) / a.sum()
        pyr = [(p * a, a, m * a)]
        while pyr[-1][0].shape[0] > 2: pyr.append(tuple(half(t) for t in pyr[-1]))
        cp, cm = np.broadcast_to(mean(p), (2, 2, 3)), np.broadcast_to(mean(m), (2, 2, 4))
        for pp, aa, mm in reversed(pyr):
            if cp.shape[0] < pp.shape[0]: cp, cm = (t.repeat(2, 0).repeat(2, 1) for t in (cp, cm))
            k = np.clip(aa * 4, 0, 1); d = np.maximum(aa, 1e-4)
            cp, cm = pp / d * k + cp * (1 - k), mm / d * k + cm * (1 - k)
        col[y:y + K, x:x + K], nor[y:y + K, x:x + K] = cp, cm
c, n, a = col, nor, al
b8 = lambda t: (np.clip(t, 0, 1) * 255 + .5).astype(np.uint8)
subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "4096x4096", "-i", "-", f"{S}/out/far.png"], input=b8(np.concatenate([c, a], -1)).tobytes(), check=True)
rc, rn = [], []
while True:
    rc.append(b8(np.concatenate([c, a], -1)).tobytes()); rn.append(b8(n).tobytes())
    if c.shape[0] == 1: break
    w = a + 1e-3; c, n = half(c * w) / half(w), half(n * w) / half(w); a = half(a)
open(f"{S}/out/far_c.raw", "wb").write(b"".join(rc)); open(f"{S}/out/far_n.raw", "wb").write(b"".join(rn))
