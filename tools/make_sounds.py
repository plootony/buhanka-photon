#!/usr/bin/env python3
"""Звуки машины: godot/audio/*.wav, моно, 16 бит. Всё считается, ничего не записано и не скачано.
Кроме tires_wet, wind и relay_*: их делает godot/vehicle/build/make_assets.py sounds.

    python3 tools/make_sounds.py

Зерно постоянное, поэтому файлы получаются одинаковые. Петли строятся по кругу (свёртка через FFT на всю длину),
поэтому стыка в них нет; точки петли записаны в кусок smpl, по нему Godot сам включает повтор.
В конце печатается проверка: пик, среднее, скачок на стыке, частота вспышек.
Обороты, на которых сделаны петли, повторены в godot/vehicle/engine_sound.gd.
"""
import struct
import sys
from pathlib import Path

import numpy as np

RATE = 32000
OUT = Path(__file__).resolve().parent.parent / "godot" / "audio"
LOW_RPM, HIGH_RPM, KNOCK_RPM = 800, 2400, 1500
PEAK = 0.8


def seconds(t):
    return int(round(t * RATE))


def around(x, kernel):
    """Свёртка по кругу: хвост из конца петли попадает в её начало."""
    k = np.zeros(len(x))
    np.add.at(k, np.arange(len(kernel)) % len(x), kernel)
    return np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(k), len(x))


def band(rng, n, low, high):
    """Шум в полосе частот, тоже без стыка."""
    f = np.fft.rfftfreq(n, 1 / RATE)
    s = np.fft.rfft(rng.standard_normal(n))
    s *= 1 / (1 + (low / np.maximum(f, 1e-3)) ** 4) / (1 + (f / high) ** 4)
    x = np.fft.irfft(s, n)
    return x / np.sqrt(np.mean(x ** 2))


def ring(modes, length):
    """Затухающий звон: (частота, затухание 1/с, громкость)."""
    t = np.arange(seconds(length)) / RATE
    return sum(a * np.exp(-d * t) * np.sin(2 * np.pi * f * t) for f, d, a in modes)


def level(x, peak=PEAK, drive=0.0):
    x = x - np.mean(x)
    x = x / np.max(np.abs(x))
    if drive:
        x = np.tanh(x * drive)
    return x * peak / np.max(np.abs(x))


def fade(x, start, end):
    x = x.copy()
    a, b = seconds(start), seconds(end)
    x[:a] *= np.linspace(0, 1, a)
    x[-b:] *= np.linspace(1, 0, b) ** 2
    return x


# Хлопок выпуска: толчок давления, гул трубы и глушителя
def bang():
    t = np.arange(seconds(0.09)) / RATE
    push = (1 - np.exp(-t / 0.0006)) * np.exp(-t / 0.0065)
    return push * 1.3 + ring(((92, 45, .8), (178, 60, .7), (310, 90, .5), (520, 140, .32), (940, 260, .16)), 0.09)


def engine(rng, rpm, cycles, rough, noise, ticks):
    """Четыре вспышки за два оборота. Цилиндры тянут неодинаково, вспышки чуть гуляют: старый карбюраторный мотор."""
    fire = RATE * 30 / rpm
    n = int(round(fire * 4 * cycles))
    hits, puffs, valves = np.zeros(n), np.zeros(n), np.zeros(n)
    cylinder = np.array([1.0, 0.84, 0.95, 0.78])
    for i in range(4 * cycles):
        at = int(round((i + rng.normal(0, rough * 0.22)) * fire)) % n
        power = cylinder[i % 4] * (1 + rng.normal(0, rough))
        hits[at] += power
        puffs[at] += power
        for v in (0.31, 0.78):  # впускной и выпускной клапаны
            valves[int(round((i + v) * fire)) % n] += 0.7 + 0.3 * rng.random()
    t = np.arange(seconds(0.05)) / RATE
    x = around(hits, bang())
    x /= np.sqrt(np.mean(x ** 2))
    puff = around(puffs, np.exp(-t / 0.011) * (1 - np.exp(-t / 0.001)))
    x += noise * band(rng, n, 160, 1500) * puff / np.mean(puff)
    clatter = around(valves, ring(((2300, 900, 1), (3700, 1200, .7), (5200, 1600, .4)), 0.012))
    x += ticks * clatter / np.max(np.abs(clatter))
    return level(x, drive=1.5)


def starter(rng):
    """Щелчок втягивающего, вой шестерён, четыре сжатия и подхват."""
    n = seconds(0.95)  # последние 0,25 с — поверх подхватившего мотора
    t = np.arange(n) / RATE
    press = 0.5 - 0.5 * np.cos(2 * np.pi * 6.2 * t)  # сжатие тормозит стартер
    speed = np.clip(t / 0.06, 0, 1) * (1 - 0.16 * press) + 0.35 * np.clip((t - 0.62) / 0.15, 0, 1)
    phase = 2 * np.pi * np.cumsum(430 * speed) / RATE
    whine = sum(a * np.sin(k * phase + k) for k, a in ((1, 1), (2, .6), (3, .45), (5, .2), (0.5, .5)))
    x = whine * (0.45 + 0.55 * press) + 0.35 * band(rng, n, 300, 3000) * (0.3 + press)
    for i in range(5):
        at = seconds(0.08 + i / 6.2)
        k = bang()[:n - at]
        x[at:at + len(k)] += 1.6 * k
    x[:seconds(0.03)] *= 0.2
    k = click(rng)
    x[:len(k)] += 2.5 * k
    return fade(level(x, drive=1.3), 0.001, 0.25)


def click(rng):
    """Реле втягивает и отпускает: аккумулятору не хватило сил."""
    x = np.zeros(seconds(0.2))
    for at, power in ((0.002, 1.0), (0.085, 0.55)):
        k = ring(((620, 130, .8), (1450, 260, .8), (2900, 420, .6), (4700, 700, .4)), 0.07) * power
        a = seconds(at)
        x[a:a + len(k)] += k
    x += 0.03 * band(rng, len(x), 500, 5000) * np.exp(-np.arange(len(x)) / RATE / 0.03)
    return fade(level(x), 0.0005, 0.03)


def stall(rng):
    """Последние вспышки всё реже и слабее, мотор дёргается на подушках."""
    n = seconds(0.9)
    x = np.zeros(n)
    at, gap, power = 0.0, 0.042, 1.0
    shake = ring(((38, 14, 1), (66, 20, .6), (240, 60, .25)), 0.3)
    while gap < 0.2:
        for k, a in ((bang(), power), (shake, 0.8 * power)):
            i = seconds(at)
            k = k[:n - i]
            x[i:i + len(k)] += a * k
        at, gap, power = at + gap, gap * 1.38, power * 0.86
    x += 0.12 * band(rng, n, 200, 1400) * np.exp(-np.arange(n) / RATE / 0.16)
    return fade(level(x, drive=1.2), 0.001, 0.2)


def belt(rng):
    """Свист проскальзывающего ремня: тон с обертонами, дрожит вместе со шкивом."""
    n = seconds(1.5)
    t = np.arange(n) / RATE
    wobble = 0.9 * np.sin(2 * np.pi * 14 * t) + 1.6 * np.sin(2 * np.pi * 4 * t + 1) + 0.5 * np.sin(2 * np.pi * 26 * t)
    phase = 2 * np.pi * 1780 * t + wobble
    x = np.sin(phase) + 0.45 * np.sin(2 * phase + 1) + 0.25 * np.sin(3 * phase + 2) + 0.1 * np.sin(4 * phase)
    x *= 0.8 + 0.2 * np.sin(2 * np.pi * 14 * t + 2)
    return level(x + 0.25 * band(rng, n, 1200, 4500), peak=0.6)


def knock(rng):
    """Шатун стучит раз за оборот, через раз сильнее."""
    turn, turns = RATE * 60 // KNOCK_RPM, 24
    hits = np.zeros(turn * turns)
    for i in range(turns):
        hits[(i * turn + int(rng.normal(0, turn * 0.012))) % len(hits)] = (1.0, 0.62)[i % 2] * (1 + rng.normal(0, 0.1))
    return level(around(hits, ring(((170, 70, 1), (430, 120, .7), (980, 210, .8), (1730, 320, .5), (2850, 500, .3)), 0.05)))


def boil(rng):
    """Бульканье и шипение пара."""
    n = seconds(3.0)
    x = np.zeros(n)
    for _ in range(150):
        length = rng.uniform(0.02, 0.07)
        t = np.arange(seconds(length)) / RATE
        f = rng.uniform(180, 620)
        k = np.sin(2 * np.pi * (f * t + f * 0.9 * t * t / length)) * np.sin(np.pi * t / length) ** 2 * rng.uniform(0.2, 1) ** 2
        np.add.at(x, (rng.integers(n) + np.arange(len(k))) % n, k)
    slow = band(rng, n, 0.7, 4)
    return level(x + 0.13 * band(rng, n, 1800, 7000) * (1 + 0.25 * np.clip(slow, -2, 2)))


def drips(rng, n, count, low, high, when):
    """Капли и пузырьки: короткий писк, у пузырька тон ползёт вверх. when — место каждого, с; ложатся по кругу."""
    x = np.zeros(n)
    for _ in range(count):
        length = rng.uniform(0.006, 0.03)
        t = np.arange(seconds(length)) / RATE
        f = low * (high / low) ** rng.random()
        k = np.sin(2 * np.pi * (f * t + f * rng.uniform(0, 0.5) * t * t / length)) * np.exp(-4 * t / length) * np.sin(np.pi * t / length)
        np.add.at(x, (seconds(when()) + np.arange(len(k))) % n, k * rng.uniform(0.15, 1) ** 2)
    return x / np.max(np.abs(x))


def splash(rng, length):
    """Колесо вошло в воду: глухой удар, плотный шум вытесненной воды, шипящий веер и падающие капли."""
    n = seconds(length)
    t = np.arange(n) / RATE
    hit = np.sin(2 * np.pi * (62 * t + 1.7 * (1 - np.exp(-t / 0.03)))) * np.exp(-t / 0.055)
    hit += 0.5 * band(rng, n, 70, 380) * np.exp(-t / 0.07)
    torn = 1 + 0.45 * np.clip(band(rng, n, 12, 60), -2, 2)  # вода рвётся клочьями
    body = band(rng, n, 220, 1500) * (1 - np.exp(-t / 0.012)) * np.exp(-t / rng.uniform(0.11, 0.15))
    fan = band(rng, n, 1100, 5200) * (1 - np.exp(-t / 0.045)) ** 2 * np.exp(-t / rng.uniform(0.15, 0.2))
    rain = band(rng, n, 1800, 6500) * torn * np.clip((t - 0.1) / 0.15, 0, 1) * np.exp(-t / 0.22)
    x = 2.6 * hit + (0.75 * body + 0.27 * fan) * torn + 0.1 * rain
    x += 0.35 * drips(rng, n, 45, 500, 2600, lambda: min(0.12 + rng.exponential(0.16), length - 0.1))
    return fade(level(x, drive=1.4), 0.002, 0.2)


def water_roll(rng):
    """Колесо катится по воде: ровное шипение, плеск клочьями и бульканье под протектором."""
    n = seconds(3.0)
    slow = np.clip(band(rng, n, 3, 14), -2, 2)
    torn = np.clip(band(rng, n, 25, 90), -2, 2)
    x = 0.55 * band(rng, n, 180, 1100) * (1 + 0.3 * slow) + 0.42 * band(rng, n, 900, 5200) * (1 + 0.22 * slow + 0.25 * torn)
    x += 1.1 * drips(rng, n, 260, 260, 1500, lambda: rng.uniform(0, 3.0))
    return level(x, drive=1.3)


def save(name, x, loop):
    data = np.round(x * 32767).astype("<i2").tobytes()
    chunks = b"fmt " + struct.pack("<IHHIIHH", 16, 1, 1, RATE, RATE * 2, 2, 16) + b"data" + struct.pack("<I", len(data)) + data
    if loop:
        chunks += b"smpl" + struct.pack("<I9I6I", 60, 0, 0, 10 ** 9 // RATE, 60, 0, 0, 0, 1, 0, 0, 0, 0, len(x) - 1, 0, 0)
    (OUT / (name + ".wav")).write_bytes(b"RIFF" + struct.pack("<I", 4 + len(chunks)) + b"WAVE" + chunks)


def report(name, x, loop, fire):
    text = "%-12s %5.2f с  пик %.2f  среднее %.3f" % (name, len(x) / RATE, np.max(np.abs(x)), np.sqrt(np.mean(x ** 2)))
    if loop:
        steps = np.abs(np.diff(x))
        text += "  стык %.4f при обычном шаге до %.4f" % (abs(x[0] - x[-1]), np.max(steps))
        assert abs(x[0] - x[-1]) <= np.max(steps), name + ": щелчок на стыке"
    else:
        assert max(abs(x[0]), abs(x[-1])) < 0.01, name + ": обрыв на краю"
    if fire:
        spectrum = np.abs(np.fft.rfft(x)) ** 2
        f = np.fft.rfftfreq(len(x), 1 / RATE)
        near = np.zeros(len(f), bool)
        for k in range(1, 16):
            near |= np.abs(f - k * fire) <= 1.0
        low = f < fire * 15.5
        text += "  вспышки %.1f Гц: на их гармониках %d %% силы" % (fire, 100 * spectrum[near].sum() / spectrum[low].sum())
    print(text)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    sounds = (
        ("engine_low", lambda r: engine(r, LOW_RPM, 16, 0.07, 0.35, 0.5), True, LOW_RPM / 30),
        ("engine_high", lambda r: engine(r, HIGH_RPM, 40, 0.05, 0.5, 0.4), True, HIGH_RPM / 30),
        ("starter", starter, False, 0),
        ("click", click, False, 0),
        ("stall", stall, False, 0),
        ("belt", belt, True, 0),
        ("knock", knock, True, KNOCK_RPM / 60),
        ("boil", boil, True, 0),
        ("splash_1", lambda r: splash(r, 0.75), False, 0),
        ("splash_2", lambda r: splash(r, 0.65), False, 0),
        ("splash_3", lambda r: splash(r, 0.85), False, 0),
        ("water_roll", water_roll, True, 0),
    )
    for i, (name, make, loop, fire) in enumerate(sounds):
        x = make(np.random.default_rng(452 + i))
        save(name, x, loop)
        report(name, x, loop, fire)


if __name__ == "__main__":
    sys.exit(main())
