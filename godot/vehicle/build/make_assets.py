"""Картинки и звуки машины: пятна фар, номер, ёлочка, звуки реле, шин и ветра.
Запуск из папки godot: python3 vehicle/build/make_assets.py [beams plate pine sounds]"""
import subprocess, sys, wave
import numpy as np

FONT = "/usr/share/fonts/TTF/OpenSans-CondensedBold.ttf"
RATE = 44100
T = np.tan(np.radians(38))      # половина угла прожектора, как spot_angle в car_lights.gd


def save(path, a):
    a = np.clip(a * 255 + .5, 0, 255).astype(np.uint8)
    h, w = a.shape[:2]
    fmt = "gray" if a.ndim == 2 else "rgb24"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", fmt, "-s", f"{w}x{h}", "-i", "-", "-pix_fmt", "rgb24", path], input=a.tobytes(), check=True)


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def beams():
    n = 1024
    x, y = np.meshgrid((np.arange(n) + .5) / n * 2 - 1, 1 - (np.arange(n) + .5) / n * 2)
    x, y = x * T, y * T
    ribs = 1 + .05 * np.sin(x * 95) + .04 * np.sin(x * 41 + 1)                 # вертикальные полосы от рифлёного стекла
    # ближний: резкая верхняя граница, справа поднимается к обочине
    cut = -.012 + np.clip(x, 0, .20) * .14
    under = smooth(.006, -.010, y - cut)
    far = np.clip(.045 / np.maximum(cut - y + .040, .01), 0, 1) ** 1.25         # дальше по дороге — ярче, у бампера слабее
    low = under * far * (.72 * np.exp(-((x - .03) / .20) ** 2) + .28 * np.exp(-(x / .46) ** 2)) * ribs
    low += .006 * np.exp(-(x / .4) ** 2 - ((y - .05) / .18) ** 2)               # рассеянный свет над границей
    # дальний: пятно на уровне горизонта поверх широкого низа
    high = .80 * np.exp(-(x / .15) ** 2 - ((y - .006) / .060) ** 2) + .16 * np.exp(-(x / .34) ** 2 - ((y + .02) / .14) ** 2) + .40 * low
    edge = smooth(1, .82, np.hypot(x, y) / T)
    save("vehicle/lights/beam_low.png", np.clip(low * edge, 0, 1) ** (1 / 2.2))
    save("vehicle/lights/beam_high.png", np.clip(high * edge * ribs, 0, 1) ** (1 / 2.2))


def plate():
    """Номер по образцу ГОСТа, буквы и цифры свои."""
    dt = lambda s, size, x, y: f"drawtext=fontfile={FONT}:text='{s}':fontsize={size}:fontcolor=0x0c0c0c:x={x}:y={y}"
    f = ["color=c=0xd9d4c0:s=1040x224", "drawbox=x=10:y=10:w=1020:h=204:color=0x0c0c0c:t=7", "drawbox=x=776:y=10:w=7:h=204:color=0x0c0c0c:t=fill",
         dt("У", 176, 62, "(h-text_h)/2+14"), dt("452", 216, 180, "(h-text_h)/2-2"), dt("АХ", 176, 520, "(h-text_h)/2+14"), dt("73", 142, 838, 30), dt("RUS", 56, 822, 158),
         "drawbox=x=930:y=160:w=62:h=13:color=0xe8e8e8:t=fill", "drawbox=x=930:y=173:w=62:h=13:color=0x28407c:t=fill", "drawbox=x=930:y=186:w=62:h=13:color=0x9c2424:t=fill"]
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", ",".join(f), "-frames:v", "1", "vehicle/lights/plate.png"], check=True)


def pine():
    """Картон ёлочки: тёмная зелень, светлая полоса с нашей надписью."""
    f = ["color=c=0x14421f:s=256x374", "noise=alls=14:allf=t", "drawbox=x=0:y=214:w=256:h=3:color=0x9fae8a:t=fill", "drawbox=x=0:y=268:w=256:h=3:color=0x9fae8a:t=fill",
         f"drawtext=fontfile={FONT}:text='D2L':fontsize=52:fontcolor=0xb9c4a2:x=(w-text_w)/2:y=222"]
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", ",".join(f), "-frames:v", "1", "-pix_fmt", "rgb24", "vehicle/lights/pine.png"], check=True)


def wav(name, s):
    s = np.clip(s, -1, 1)
    with wave.open(f"audio/{name}.wav", "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes((s * 32000).astype("<i2").tobytes())


def noise(seconds, curve, rnd):
    """Шум с заданным спектром; петля без шва, потому что собран из целых периодов."""
    n = int(RATE * seconds)
    f = np.fft.rfftfreq(n, 1 / RATE)
    s = np.fft.irfft(curve(np.maximum(f, 1)) * np.exp(2j * np.pi * rnd.random(len(f))), n)
    return s / np.abs(s).max()


def sounds():
    rnd = np.random.default_rng(452)
    band = lambda lo, hi, k: lambda f: (f / lo) ** 1.5 / (1 + (f / lo) ** (1.5 + k)) / (1 + (f / hi) ** 4)
    sec, n = 4.0, int(RATE * 4)
    t = np.arange(n) / RATE
    slow = lambda k: noise(sec, lambda f: (f < 6) / f ** .5, rnd) * k + 1
    wav("tires_wet", .8 * (noise(sec, band(900, 6500, .5), rnd) * slow(.25) * .75 + noise(sec, band(110, 500, 1.4), rnd) * .35))
    wav("wind", .8 * noise(sec, band(160, 900, 1.6), rnd) * slow(.45) / 1.4)
    t = np.arange(int(RATE * .06)) / RATE
    for name, pitch, gain in (("relay_on", 1.0, .8), ("relay_off", .82, .55)):
        s = np.zeros_like(t)
        for at, g in ((0, 1), (.0035, .5), (.009, .22)):                        # контакт дребезжит
            q = np.maximum(t - at, 0)
            for hz, d, a in ((2350, .004, .8), (4100, .0025, .6), (980, .008, .5)):
                s += (t >= at) * g * a * np.sin(2 * np.pi * hz * pitch * q) * np.exp(-q / d)
        s += rnd.normal(0, 1, len(t)) * np.exp(-t / .0015) * .3
        wav(name, s / np.abs(s).max() * gain)


if __name__ == "__main__":
    for job in sys.argv[1:] or ["beams", "plate", "pine", "sounds"]:
        globals()[job]()
