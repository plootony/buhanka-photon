"""Перекрасить запечённую картинку кузова: зелёная краска завода становится вишнёвой, металл, резина и ткань не меняются.

Запускать после build_body.py и импорта (Godot достаёт картинки из .glb зелёными), потом импортировать ещё раз. Повторный запуск ничего не портит:
    python3 tools/repaint.py godot/vehicle/model/bukhanka_body_color.png godot/vehicle/model_ultra/bukhanka_body_color.png
Нужны numpy и ffmpeg. Цвета самих материалов — PAINT в godot/tools/extract_model.gd.
"""
import subprocess
import sys

import numpy as np

# Во сколько раз меняются R, G, B: краска снаружи (G почти равен R) и чистая эмаль внутри (зеленее)
COAT = np.array([0.947, 0.503, 0.827])
CLEAN = np.array([1.02, 0.188, 1.013])


def load(path):
    size = subprocess.check_output(["ffprobe", "-v", "error", "-show_entries", "stream=width,height", "-of", "csv=p=0", path])
    w, h = (int(v) for v in size.decode().strip().split(",")[:2])
    raw = subprocess.check_output(["ffmpeg", "-v", "error", "-i", path, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"])
    return np.frombuffer(raw, np.uint8).reshape(h, w, 3)


def save(path, img):
    h, w, _ = img.shape
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{w}x{h}", "-i", "-", path], input=img.tobytes(), check=True)


def ramp(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def light(img):
    """Лёгкая (model): вся зелёная краска."""
    green = (img[..., 1] >= img[..., 0]) & (img[..., 1] > 12)
    c = img[green].astype(np.float32)
    weight = np.clip(((c[:, 1] - c[:, 2]) / c[:, 1] - 0.12) / 0.10, 0, 1)[:, None]  # края надписей и сколов — наполовину
    clean = np.clip((c[:, 1] / np.maximum(c[:, 0], 1) - 1.03) / 0.07, 0, 1)[:, None]
    new = c * (COAT + (CLEAN - COAT) * clean)
    out = img.copy()
    out[green] = np.clip(c + (new - c) * weight + 0.5, 0, 255).astype(np.uint8)
    return out


def full(img):
    """Полная (model_ultra): только хаки на рамках, петлях и козырьках, саму краску кладёт paint.gdshader. Железо и чёрное не трогаем."""
    a = img.astype(np.float32) / 255
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    khaki = (ramp(.10, .28, (g - b) / np.maximum(g, .02)) * ramp(-.02, .04, (g - r) / np.maximum(g, .02)) * ramp(.06, .10, g))[..., None]
    a = a * (1 - khaki) + khaki * (g / .40)[..., None] * np.array([.36, .075, .185], np.float32)
    return np.clip(a * 255 + .5, 0, 255).astype(np.uint8)


for path in sys.argv[1:]:
    img = load(path)
    out = (full if "model_ultra" in path else light)(img)
    print(path, "перекрашено", round(float((out != img).any(2).mean()) * 100, 2), "%")
    if (out != img).any():
        save(path, out)
