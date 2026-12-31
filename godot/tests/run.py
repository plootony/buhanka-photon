#!/usr/bin/env python3
"""Запуск тестов. Гоняет только те, у которых что-то изменилось с последнего успешного прогона.

  python3 godot/tests/run.py               только нужные
  python3 godot/tests/run.py --list        показать, что запустится и почему, без запуска
  python3 godot/tests/run.py --all         все (перед коммитом)
  python3 godot/tests/run.py road look     эти, даже если ничего не менялось
  python3 godot/tests/run.py --deps road   от каких файлов зависит тест

От чего зависит тест, показывает он сам: Godot с ключом --verbose пишет каждый загруженный файл. К ним скрипт добавляет то,
чего там нет: классы, которые используют загруженные скрипты, скрипты сцен, вставки шейдеров, json и настройки проекта.
Класс, названный только типом (var x: Atmosphere), не в счёт: если объект правда создан, его скрипт виден и без того.
Память о прогонах — .godot/tests.json, журналы — .godot/tests/. В git не попадают; сотрёте — запустятся все.
"""
import concurrent.futures as cf
import hashlib
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MEMORY = ROOT / ".godot/tests.json"
LOGS = ROOT / ".godot/tests"
JOBS = min(6, max(1, (os.cpu_count() or 4) // 2))
TIMEOUT = 300
REAL_TIME = {"controls", "view"}  # без --fixed-fps: считают настоящее время
GOOD = "ИТОГ: все проверки пройдены"
WRONG = re.compile("SCRIPT ERROR|SHADER ERROR|Parse Error|Не уложился")

LOADED = re.compile(r"^Loading resource: res://(.+?)(?: remapped: .*)?$", re.M)
UNSEEN = re.compile(r'"res://([^"]+\.(?:gd|json|bin|txt|npz|cfg))"')  # в журнал не попадают: уже в памяти или читаются мимо загрузчика
SCRIPT = re.compile(rb"res://([^\x00-\x1f\"]+\.gd)\b")
TYPE_ONLY = re.compile(r"(?::|->|\bas|\bis(?:\s+not)?|\b(?:Array|Dictionary)\[(?:\w+\s*,)?)\s*[A-Z]\w*(?![\w.(])")
WORD = re.compile(r"\b[A-Z]\w*\b")
INCLUDE = re.compile(r'^\s*#include\s+"([^"]+)"', re.M)


class Files:
    def __init__(self):
        self.all = {}
        for at, dirs, names in os.walk(ROOT):
            dirs[:] = [d for d in dirs if d not in (".godot", "__pycache__")]
            self.all |= {Path(at, n).relative_to(ROOT).as_posix(): Path(at, n) for n in names}
        self.classes = {}
        for f in self.all:
            if f.endswith(".gd") and (m := re.search(r"^class_name\s+(\w+)", self.read(f), re.M)):
                self.classes[m[1]] = f
        block = self.read("project.godot").partition("[autoload]")[2].partition("\n[")[0]
        auto = dict(re.findall(r'^(\w+)="\*?res://([^"]+)"', block, re.M))
        self.classes |= auto
        # Действуют на любой тест: настройки, выбранная графика, автозагрузка, сетевой плагин
        self.always = {"project.godot", "override.cfg", *auto.values(), *(f for f in self.all if f.startswith("addons/"))}

    def read(self, f):
        return self.all[f].read_text("utf8", "replace")

    def used(self, f):
        if f.endswith(".gd"):
            code = re.sub(r"^\s*#.*$", "", self.read(f), flags=re.M)
            bare = TYPE_ONLY.sub("", re.sub(r'"[^"\n]*"', '""', code))  # имена узлов в кавычках — не классы
            return {self.classes[w] for w in WORD.findall(bare) if w in self.classes} | set(UNSEEN.findall(code))
        if f.endswith((".tscn", ".tres", ".res", ".scn")):  # скрипт, уже поднятый по имени класса, Godot в журнал не пишет
            return {p.decode() for p in SCRIPT.findall(self.all[f].read_bytes())}
        if f.endswith((".gdshader", ".gdshaderinc", ".glsl")):
            return {p[6:] if p.startswith("res://") else os.path.normpath(os.path.join(os.path.dirname(f), p)) for p in INCLUDE.findall(self.read(f))}
        return set()

    def of_test(self, scene, log):
        """Всё, от чего зависит тест, судя по его журналу."""
        queue = [f for f in {scene, *self.always, *LOADED.findall(log)} if f in self.all]
        out = set(queue)
        while queue:
            for g in self.used(queue.pop()):
                if g in self.all and g not in out:
                    out.add(g)
                    queue.append(g)
        return out | {f + ".import" for f in out if f + ".import" in self.all}


class Marks:
    """Отпечатки содержимого. Не изменились время и размер файла — второй раз не читаем."""

    def __init__(self, seen):
        self.seen = seen

    def of(self, f):
        try:
            st = (ROOT / f).stat()
        except OSError:
            return None
        old = self.seen.get(f)
        if not old or old[:2] != [st.st_mtime_ns, st.st_size]:
            with open(ROOT / f, "rb") as h:
                old = self.seen[f] = [st.st_mtime_ns, st.st_size, hashlib.file_digest(h, "sha1").hexdigest()[:16]]
        return old[2]


def main():
    flags = {a for a in sys.argv[1:] if a.startswith("-")}
    names = [a for a in sys.argv[1:] if not a.startswith("-")]
    if flags - {"--all", "--list", "--deps"}:
        sys.exit(__doc__)
    files = Files()
    tests = {Path(f).stem.removesuffix("_test"): f for f in sorted(files.all) if f.endswith("_test.tscn")}
    if unknown := [n for n in names if n not in tests]:
        sys.exit(f"Нет таких тестов: {', '.join(unknown)}. Есть: {' '.join(tests)}")
    try:
        memory = json.loads(MEMORY.read_text("utf8"))
    except (OSError, ValueError):
        memory = {}
    marks, passed, took = Marks(memory.get("files", {})), memory.get("passed", {}), memory.get("took", {})
    if "--deps" in flags:
        for n in names or tests:
            print(f"{n}: файлов {len(passed[n]['files'])}" if n in passed else f"{n}: успешного прогона ещё не было")
            if names and n in passed:
                print("\n".join("  " + f for f in sorted(passed[n]["files"])))
        return

    engine = subprocess.run(["godot", "--version"], capture_output=True, text=True).stdout.strip()
    todo = {}
    for n in tests:
        if names:
            if n in names:
                todo[n] = "по имени"
        elif "--all" in flags:
            todo[n] = "все"
        elif n not in passed:
            todo[n] = "успешного прогона ещё не было"
        elif passed[n]["godot"] != engine:
            todo[n] = "другая версия Godot"
        elif changed := sorted(f for f, was in passed[n]["files"].items() if marks.of(f) != was):
            todo[n] = "изменилось: " + ", ".join(changed[:3]) + (f" и ещё {len(changed) - 3}" if len(changed) > 3 else "")
    for n, why in todo.items():
        print(f"  {n:9} {why}")
    if not names and (rest := [n for n in tests if n not in todo]):
        print("  без изменений: " + " ".join(rest))
    if not todo:
        print("Запускать нечего: с последнего успешного прогона ничего не изменилось.")
    if "--list" in flags or not todo:
        return

    # Импорт один раз на всех: иначе новые текстуры и классы тесты увидят старыми
    if code := subprocess.run(["godot", "--headless", "--path", str(ROOT), "--import"], capture_output=True, timeout=TIMEOUT).returncode:
        print(f"ВНИМАНИЕ: импорт закончился с кодом {code}, тесты могут упасть из-за него", flush=True)
    LOGS.mkdir(parents=True, exist_ok=True)
    jobs = []
    for n in todo:
        # Езда долгая: её группы идут порознь
        jobs += [(n, g) for g in re.findall(r'"(\w+)": \[', files.read("tests/drive_test.gd").partition("const GROUPS")[2].partition("\n}")[0])] if n == "drive" else [(n, "")]
    jobs.sort(key=lambda j: -took.get("_".join(j), 1000))

    def run(job):
        n, g = job
        cmd = ["godot", "--headless", "--verbose", *([] if n in REAL_TIME else ["--fixed-fps", "120"]), "--path", str(ROOT), tests[n], *(["--", g] if g else [])]
        began = time.time()
        try:
            r = subprocess.run(cmd, capture_output=True, timeout=TIMEOUT)
            code, text = r.returncode, (r.stdout + r.stderr).decode("utf8", "replace")
        except subprocess.TimeoutExpired as e:
            code, text = -1, (e.stdout or b"").decode("utf8", "replace") + f"\nНе уложился в {TIMEOUT} с"
        took["_".join(job)] = round(time.time() - began, 1)
        (LOGS / f"{'_'.join(job).strip('_')}.log").write_text(text, "utf8")
        return n, g, code == 0 and GOOD in text and not WRONG.search(text), text

    start, left, need, bad = time.time(), {n: sum(j[0] == n for j in jobs) for n in todo}, {n: set() for n in todo}, []
    with cf.ThreadPoolExecutor(JOBS) as pool:
        for work in cf.as_completed([pool.submit(run, j) for j in jobs]):
            n, g, ok, text = work.result()
            left[n] -= 1
            need[n] |= files.of_test(tests[n], text)
            if not ok:
                bad.append(n)
                print(f"[НЕТ] {n} {g}  журнал: {LOGS / ('_'.join((n, g)).strip('_') + '.log')}")
                print("\n".join("      " + s for s in [s for s in text.splitlines() if s.startswith("[НЕТ]") or WRONG.search(s)][:8]), flush=True)
            if left[n]:
                continue
            passed.pop(n, None)
            if n not in bad:
                print(f"[ok]  {n}", flush=True)
                # Файл, который правили во время прогона, считаем непроверенным
                passed[n] = {"godot": engine, "files": {f: m if marks.seen[f][0] < start * 1e9 else "?" for f in need[n] if (m := marks.of(f))}}
            tmp = MEMORY.with_suffix(".tmp")
            tmp.write_text(json.dumps({"files": marks.seen, "passed": passed, "took": took}, ensure_ascii=False), "utf8")
            tmp.replace(MEMORY)
    bad = list(dict.fromkeys(bad))
    print(f"ИТОГ: прошло {len(todo) - len(bad)} из {len(todo)} за {time.time() - start:.0f} с" + (f", не прошли: {' '.join(bad)}" if bad else ""))
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()
