# Атлас опавших листьев из LeafSet006/007/008 (ambientcg, CC0): 4 × 4 клетки 256 × 128, лист вдоль X.  python3 leaf_atlas.py <папка dl> <куда.png>
import subprocess, sys, numpy as np
src, out = sys.argv[1:3]
def load(p, fmt, ch):
    b = subprocess.run(["ffmpeg", "-v", "error", "-i", p, "-f", "rawvideo", "-pix_fmt", fmt, "-"], capture_output=True).stdout
    return np.frombuffer(b, np.uint8).reshape(1024, 1024, ch).astype(np.float32) / 255
cells = []
for name, keep in (("007", range(6)), ("008", range(6)), ("006", (1, 2, 4, 5))):
    c = load(f"{src}/leaf{name}/LeafSet{name}_1K-JPG_Color.jpg", "rgb24", 3)
    a = load(f"{src}/leaf{name}/LeafSet{name}_1K-JPG_Opacity.jpg", "gray", 1)[..., 0]
    for i in keep:
        y0, x0 = i // 2 * 341, i % 2 * 512
        A = a[y0:y0 + 341, x0:x0 + 512]; C = c[y0:y0 + 341, x0:x0 + 512]
        # только главное пятно: строки и столбцы, где листа заметно много
        ys = np.where((A > .5).sum(1) > 6)[0]; xs = np.where((A > .5).sum(0) > 2)[0]
        A = A[ys[0]:ys[-1] + 1, xs[0]:xs[-1] + 1]; C = C[ys[0]:ys[-1] + 1, xs[0]:xs[-1] + 1]
        h, w = A.shape; H, W = 128, 256; k = min((W - 8) / w, (H - 8) / h); nh, nw = int(h * k), int(w * k)
        o = np.zeros((H, W, 4), np.float32); mean = C[A > .9].mean(0); o[..., :3] = mean
        yy, xx = np.mgrid[0:nh, 0:nw]
        acc = np.zeros((nh, nw, 4), np.float32)
        for sy in (.25, .75):
            for sx in (.25, .75):
                Y = np.minimum(((yy + sy) / k).astype(int), h - 1); X = np.minimum(((xx + sx) / k).astype(int), w - 1)
                al = A[Y, X][..., None]; acc += np.concatenate([C[Y, X] * al, al], 2) / 4
        t, l = (H - nh) // 2, (W - nw) // 2
        al = acc[..., 3:]; o[t:t + nh, l:l + nw, :3] = np.where(al > .3, acc[..., :3] / np.maximum(al, 1e-3), mean); o[t:t + nh, l:l + nw, 3:] = al
        cells.append(o)
img = np.concatenate([np.concatenate(cells[r * 4:r * 4 + 4], 1) for r in range(4)], 0)
img = (np.clip(img, 0, 1) * 255).astype(np.uint8)
subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", f"{img.shape[1]}x{img.shape[0]}", "-i", "-", out], input=img.tobytes())
