#!/usr/bin/env python3
"""Статическая проверка QML без Qt и Quickshell (запускается везде, где есть python3).

Не заменяет настоящий запуск, но ловит самые обидные ошибки, из-за которых оболочка не загрузится:
  1. скобки () {} [] сходятся в каждом файле;
  2. каждый файл *.qml есть в qmldir (иначе Quickshell напишет «X is not a type»);
  3. в файле нет повторяющихся id;
  4. имена своих типов Island* в коде написаны так же, как в qmldir;
  5. «корневойid.имя» (например isl.cpuPct, root.cMuted) ссылается на объявленное свойство, сигнал или функцию;
  6. свойства и обработчики, которые задаются у своих типов (IslandCpu { pct: ... onPlayPause: ... }), у этих типов существуют.
Использование: qmlcheck.py [папка с qml]
"""
import os, re, sys

QS = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "dotfiles", "config", "quickshell")
QS = os.path.normpath(QS)
SKIP_QMLDIR = {"shell", "VideoWall"}          # shell.qml это точка входа, VideoWall грузится по пути
ITEM_PROPS = set("""x y z width height implicitWidth implicitHeight visible opacity scale rotation clip enabled focus
antialiasing smooth objectName parent children data resources state states transitions activeFocus
requestPaint getContext text color radius""".split())
fails = 0


def fail(msg):
    global fails
    fails += 1
    print("[FAIL] " + msg)


def strip(src):
    """Комментарии и строки заменяются пробелами (переводы строк остаются), чтобы скобки внутри них не мешали."""
    src = re.sub(r"(?<=[(,=:])[ \t]*/(?:\\.|[^/\n\\*])(?:\\.|[^/\n\\])*/[gimsuy]*", lambda m: " " * len(m.group()), src)
    out, i, n = [], 0, len(src)
    while i < n:
        c = src[i]
        if src.startswith("//", i):
            j = src.find("\n", i)
            j = n if j < 0 else j
            out.append(" " * (j - i)); i = j
        elif src.startswith("/*", i):
            j = src.find("*/", i + 2)
            j = n if j < 0 else j + 2
            out.append(re.sub(r"[^\n]", " ", src[i:j])); i = j
        elif c in "\"'":
            j = i + 1
            while j < n and src[j] != c:
                j += 2 if src[j] == "\\" else 1
            j = min(n, j + 1)
            out.append(c + re.sub(r"[^\n]", " ", src[i + 1:j - 1]) + c if j - i >= 2 else c); i = j
        else:
            out.append(c); i += 1
    return "".join(out)


files = sorted(f for f in os.listdir(QS) if f.endswith(".qml"))
stems = [f[:-4] for f in files]
text = {f: open(os.path.join(QS, f), encoding="utf-8").read() for f in files}
clean = {f: strip(t) for f, t in text.items()}

# 1. скобки
for f in files:
    for o, c in ("()", "{}", "[]"):
        if clean[f].count(o) != clean[f].count(c):
            fail("%s: скобки %s%s не сходятся (%d и %d)" % (f, o, c, clean[f].count(o), clean[f].count(c)))

# 2. qmldir
qmldir = open(os.path.join(QS, "qmldir"), encoding="utf-8").read().split("\n")
listed = {}
for l in qmldir:
    m = re.match(r"^(?:singleton\s+)?(\w+)\s+[\d.]+\s+(\S+\.qml)\s*$", l.strip())
    if m: listed[m.group(1)] = m.group(2)
for s in stems:
    if s in SKIP_QMLDIR: continue
    if s not in listed: fail("%s.qml нет в qmldir" % s)
    elif listed[s] != s + ".qml": fail("qmldir: %s указывает на %s" % (s, listed[s]))
for name, f in listed.items():
    if f not in files: fail("qmldir: файл %s не существует" % f)
dups = [l for l in set(qmldir) if l.strip() and qmldir.count(l) > 1]
if dups: fail("qmldir: повторы %s" % dups)

# 3. повторяющиеся id
for f in files:
    ids = re.findall(r"(?:^|;)[ \t]*id\s*:\s*(\w+)", clean[f], re.M)
    d = sorted({i for i in ids if ids.count(i) > 1})
    if d: fail("%s: повторяющиеся id %s" % (f, d))

# 4. имена своих типов Island*
for f in files:
    for name in set(re.findall(r"\b(Island\w*)\s*\{", clean[f])):
        if name not in listed: fail("%s: тип %s не объявлен в qmldir" % (f, name))


# --- объявленные имена файла: свойства, сигналы, функции (с учётом родителя из своих типов) ---
def own_names(f):
    c = clean[f]
    names = set(re.findall(r"\bproperty\s+(?:alias\s+)?[\w<>.]+\s+(\w+)", c))
    names |= set(re.findall(r"\bproperty\s+alias\s+(\w+)", c))
    names |= set(re.findall(r"\bsignal\s+(\w+)", c))
    names |= set(re.findall(r"\bfunction\s+(\w+)\s*\(", c))
    return names


def root_type(f):
    m = re.search(r"^\s*([A-Z]\w*)\s*\{", clean[f], re.M)
    return m.group(1) if m else None


def opaque(f, seen=()):
    """True, если цепочка корней заканчивается встроенным типом кроме Item: его свойств мы не знаем."""
    rt = root_type(f)
    if rt in stems and rt + ".qml" != f and rt + ".qml" not in seen:
        return opaque(rt + ".qml", seen + (f,))
    return rt not in ("Item", None)


def all_names(f, seen=()):
    names = set(own_names(f)) | ITEM_PROPS
    rt = root_type(f)
    if rt in stems and rt + ".qml" not in seen and rt + ".qml" != f:
        names |= all_names(rt + ".qml", seen + (f,))
    return names


# 5. «корневойid.имя»
for f in files:
    if f == "shell.qml": continue    # там root это ShellRoot со своими свойствами, его проверяет сама оболочка
    m = re.search(r"(?:^|;)[ \t]*id\s*:\s*(\w+)", clean[f], re.M)   # только настоящий «id: имя», не ключ { id: x } в JS
    if not m: continue
    rid = m.group(1)
    declared = all_names(f)
    for use in sorted(set(re.findall(r"\b%s\.(\w+)" % re.escape(rid), clean[f]))):
        if use not in declared:
            fail("%s: %s.%s, но такого свойства, сигнала или функции нет" % (f, rid, use))


# 6. свойства и обработчики у экземпляров своих типов
def body_at(c, start):
    depth, i = 0, start
    while i < len(c):
        if c[i] == "{": depth += 1
        elif c[i] == "}":
            depth -= 1
            if depth == 0: return c[start + 1:i]
        i += 1
    return c[start + 1:]


def top_level(body):
    """Часть тела без вложенных {...}: здесь лежат присваивания свойств самого объекта."""
    out, depth = [], 0
    for ch in body:
        if ch == "{": depth += 1; out.append(" ")
        elif ch == "}": depth -= 1; out.append(" ")
        else: out.append(ch if depth == 0 else (ch if ch == "\n" else " "))
    return "".join(out)


for f in files:
    for tname in sorted(set(stems)):
        if tname + ".qml" == f or tname in ("Theme", "Util") or tname + ".qml" not in files: continue
        if opaque(tname + ".qml"): continue
        for m in re.finditer(r"\b%s\s*\{" % tname, clean[f]):
            tl = top_level(body_at(clean[f], m.end() - 1))
            declared = all_names(tname + ".qml")
            for a in re.finditer(r"(?:^|;)\s*([A-Za-z_][\w.]*)\s*:", tl, re.M):
                key = a.group(1)
                if "." in key or key == "id": continue
                if key.startswith("on") and len(key) > 2 and key[2].isupper():
                    h = key[2].lower() + key[3:]
                    ok = (h[:-7] in declared) if h.endswith("Changed") else (h in declared)
                    if not ok: fail("%s: у %s нет сигнала или свойства для обработчика %s" % (f, tname, key))
                elif key not in declared:
                    fail("%s: у %s нет свойства %s" % (f, tname, key))

print("qmlcheck: проверено файлов %d, ошибок %d" % (len(files), fails))
sys.exit(1 if fails else 0)
