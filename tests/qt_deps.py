#!/usr/bin/env python3
# Qt-тесты (tests/*/test.py) копируют в пустую папку только перечисленные .qml-файлы. Если компонент стал использовать
# другой компонент (например, острова стали брать IslandBlocks), а список в test.py не дополнили, тест падает с
# «X is not a type», но только там, где есть PySide6 (в CI). Эта проверка ловит такое без PySide6.
import os, re, sys, glob

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
qs = os.path.join(root, "dotfiles", "config", "quickshell")
comps = {os.path.basename(f)[:-4] for f in glob.glob(os.path.join(qs, "*.qml"))}

def strip(t):
    t = re.sub(r"/\*.*?\*/", "", t, flags=re.S)
    t = re.sub(r"//[^\n]*", "", t)
    return re.sub(r'"(?:\\.|[^"\\])*"', '""', t)

def deps(path):
    t = strip(open(path, encoding="utf-8").read())
    own = os.path.basename(path)[:-4]
    return {n for n in comps if n != own and re.search(r"\b" + n + r"\s*(\{|\.)", t)}

bad = 0
tests = sorted(glob.glob(os.path.join(root, "tests", "*", "test.py")))
for tp in tests:
    d = os.path.dirname(tp)
    if "shutil.copy" not in open(tp, encoding="utf-8").read():
        continue   # тест сам собирает QML (как launcher: вырезает блок из Launcher.qml), копировать нечего
    listed = {m[:-4] for m in re.findall(r'"([A-Za-z0-9_]+\.qml)"', open(tp, encoding="utf-8").read()) if m != "main.qml"}
    need, todo = set(), []
    main = os.path.join(d, "main.qml")
    if os.path.exists(main):
        todo += sorted(deps(main))
    todo += sorted(listed)
    while todo:
        n = todo.pop()
        if n in need: continue
        need.add(n)
        todo += sorted(deps(os.path.join(qs, n + ".qml")))
    missing = sorted(need - listed)
    name = os.path.basename(d)
    if missing:
        bad += 1
        print("[FAIL] tests/%s/test.py не копирует: %s" % (name, ", ".join(m + ".qml" for m in missing)))
    else:
        print("[ ok ] tests/%s/test.py: все нужные компоненты копируются (%d)" % (name, len(listed)))
sys.exit(1 if bad else 0)
