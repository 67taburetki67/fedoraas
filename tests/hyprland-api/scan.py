#!/usr/bin/env python3
"""Статическая сверка: каждое имя hl.* и hl.dsp.* в наших файлах (конфиги, скрипты, QML, установщик) есть в Hyprland.
Ловит то, что Lua-заглушка не видит: вызовы из строк (`hyprctl dispatch 'hl.dsp...'`, `hyprctl eval`) и ветки, которые не выполняются.
Запуск: python3 -B -I tests/hyprland-api/scan.py КОРЕНЬ_РЕПО"""
import os
import re
import sys

root = sys.argv[1]
api = open(os.path.join(root, "tests/hyprland-api/api.lua"), encoding="utf-8").read()


def names(label):
    m = re.search(label + r" = set\(\{ (.*?) \}\)", api, re.S)
    return set(re.findall(r'"([^"]+)"', m.group(1)))


top = names("hl_top")
dsp_top = names("dsp_top")
groups = {}
for g in re.finditer(r"^\s+(\w+) = set\(\{ (.*?) \}\),$", api, re.M):
    if g.group(1) in ("cursor", "group", "window", "workspace"):
        groups[g.group(1)] = set(re.findall(r'"([^"]+)"', g.group(2)))
assert len(top) > 40 and len(groups) == 4 and dsp_top, "разбор api.lua сломан"

bad = []
seen = 0
for base, _, files in os.walk(root):
    if "/.git" in base or "/tests" in base:
        continue
    for f in files:
        p = os.path.join(base, f)
        try:
            text = open(p, encoding="utf-8").read()
        except (UnicodeDecodeError, OSError):
            continue
        for n, line in enumerate(text.splitlines(), 1):
            for m in re.finditer(r"(?<![\w.])hl\.([a-z_]+)(?:\.([a-z_]+))?", line):
                seen += 1
                a, b = m.group(1), m.group(2)
                rel = os.path.relpath(p, root)
                if a not in top:
                    bad.append("%s:%d: hl.%s: такой функции в Hyprland нет" % (rel, n, a))
                elif a == "dsp" and b:
                    if b in groups:
                        sub = re.match(r"(?<![\w.])hl\.dsp\.%s\.([a-z_]+)" % b, line[m.start():])
                        if sub and sub.group(1) not in groups[b]:
                            bad.append("%s:%d: hl.dsp.%s.%s: такого диспетчера нет" % (rel, n, b, sub.group(1)))
                    elif b not in dsp_top:
                        bad.append("%s:%d: hl.dsp.%s: такого диспетчера нет" % (rel, n, b))
print("имён hl.* просмотрено: %d" % seen)
for b in bad[:20]:
    print("ОШИБКА:", b)
sys.exit(1 if bad else 0)
