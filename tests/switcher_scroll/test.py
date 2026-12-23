# Проверка прокрутки панели SUPER+Tab (Switcher.qml): плитки не остаются выше видимой области, если размер панели появился позже
# (так на первом показе карточка была нужного размера, но пустая, пока не нажмёшь Tab ещё раз), и выбранная плитка всегда видна.
# Функция ensureVisible и обработчики берутся из самого Switcher.qml, а не из копии. Нужен PySide6; без него tests/run.sh тест пропускает.
import os, re, sys, tempfile
os.environ["QT_QPA_PLATFORM"] = "offscreen"; os.environ["QT_QUICK_BACKEND"] = "software"
from PySide6.QtCore import QMetaObject, QObject, QUrl, qInstallMessageHandler
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest

here = os.path.dirname(os.path.abspath(__file__))
src_path = os.environ.get("SWITCHER_QML") or os.path.join(here, "..", "..", "dotfiles", "config", "quickshell", "Switcher.qml")
src = open(src_path, encoding="utf-8").read()
m = re.search(r"\n  function ensureVisible\(\) \{.*?\n  \}\n", src, re.S)
assert m, "в Switcher.qml нет функции ensureVisible"
func = m.group(0)
handlers = re.findall(r"^\s*(on(?:Height|ContentHeight)Changed: sw\.ensureVisible\(\))\s*$", src, re.M)
qml = """import QtQuick
Item {
  id: sw
  width: 800; height: 700
  property int idx: 0
  property int avail: 0
  property int count: 2
  readonly property int tileH: 176
  readonly property int gap: 12
  onIdxChanged: ensureVisible()
%s
  Flickable {
    id: sc
    objectName: "sc"
    width: 500
    height: Math.min(grid.height, sw.avail)
    contentWidth: grid.width
    contentHeight: grid.height
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    Behavior on contentY { NumberAnimation { duration: 60 } }
    %s
    Grid {
      id: grid
      columns: 2
      spacing: sw.gap
      Repeater { model: sw.count; Rectangle { width: 232; height: sw.tileH } }
    }
  }
}
""" % (func, "\n    ".join(handlers))
tmp = tempfile.mkdtemp()
open(os.path.join(tmp, "main.qml"), "w", encoding="utf-8").write(qml)
msgs = []
qInstallMessageHandler(lambda mode, ctx, msg: msgs.append(msg))
app = QGuiApplication(sys.argv)
v = QQuickView(); v.setSource(QUrl.fromLocalFile(os.path.join(tmp, "main.qml")))
assert v.status() == QQuickView.Ready, v.errors()
v.show(); QTest.qWait(100)
root = v.rootObject()
sc = root.findChild(QObject, "sc")
fails = 0
def check(name, cond, extra=""):
    global fails
    print(("[ ok ] " if cond else "[FAIL] ") + name, extra)
    if not cond: fails += 1
def wait(): QTest.qWait(300)

check("в Switcher.qml есть обработчики onHeightChanged и onContentHeightChanged", len(handlers) == 2, handlers)

# 1. панель показана, пока размера ещё нет (высота 0), потом размер появляется
root.setProperty("avail", 0); root.setProperty("idx", 0)
sc.setProperty("contentY", 0)
QTest.qWait(50)
QMetaObject.invokeMethod(root, "ensureVisible")
wait()
root.setProperty("avail", 500); wait()
check("размер появился позже: плитки на месте (contentY = 0)", abs(sc.property("contentY")) < 0.5, sc.property("contentY"))

# 2. много окон: выбранная плитка видна, возврат на первую возвращает наверх
root.setProperty("count", 20); root.setProperty("avail", 300); wait()
for i in (0, 3, 7, 12, 19, 5, 0):
    root.setProperty("idx", i); wait()
    top = (i // 2) * (176 + 12); y = sc.property("contentY"); h = sc.property("height")
    check("idx %d: плитка в видимой области" % i, y - 0.5 <= top and top + 176 <= y + h + 0.5, "contentY=%s h=%s top=%s" % (y, h, top))
check("контент не уходит за пределы", 0 <= sc.property("contentY") <= sc.property("contentHeight") - sc.property("height") + 0.5)

# 3. высота меньше плитки и пропавшие окна
root.setProperty("avail", 100); root.setProperty("idx", 5); wait()
check("низкая панель: contentY не отрицательный и не за содержимым", 0 <= sc.property("contentY") <= sc.property("contentHeight") - sc.property("height") + 0.5, sc.property("contentY"))
root.setProperty("count", 2); root.setProperty("idx", 0); root.setProperty("avail", 500); wait()
check("окон стало два: прокрутка сброшена", abs(sc.property("contentY")) < 0.5, sc.property("contentY"))

bad = [x for x in msgs if "ReferenceError" in x or "TypeError" in x]
check("в QML нет ошибок выполнения", not bad, bad[:2])
sys.exit(1 if fails else 0)
