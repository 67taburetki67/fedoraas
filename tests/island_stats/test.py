# Проверка карточек островов cpu и ram: раскрытие и сворачивание, отрисовка графика и текста, пустые и крайние данные.
# Нужен PySide6 (pip install PySide6-Essentials); без него tests/run.sh этот тест пропускает.
# Хочется посмотреть картинку: ISLAND_SHOT_DIR=/куда/сложить python3 tests/island_stats/test.py
import os, sys, shutil, tempfile
os.environ["QT_QPA_PLATFORM"] = "offscreen"; os.environ["QT_QUICK_BACKEND"] = "software"
from PySide6.QtCore import QObject, QUrl, qInstallMessageHandler
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest

here = os.path.dirname(os.path.abspath(__file__))
qs = os.path.join(here, "..", "..", "dotfiles", "config", "quickshell")
tmp = tempfile.mkdtemp()
shutil.copy(os.path.join(here, "main.qml"), tmp)
for f in ("IslandBlocks.qml", "IslandText.qml", "IslandFrame.qml", "IslandGraph.qml", "IslandCpu.qml", "IslandRam.qml"):
    shutil.copy(os.path.join(qs, f), tmp)

msgs = []
qInstallMessageHandler(lambda mode, ctx, msg: msgs.append(msg))
app = QGuiApplication(sys.argv)
v = QQuickView(); v.setSource(QUrl.fromLocalFile(os.path.join(tmp, "main.qml")))
assert v.status() == QQuickView.Ready, v.errors()
v.show(); QTest.qWait(300)
root = v.rootObject()
cpu, ram = root.findChild(QObject, "cpu"), root.findChild(QObject, "ram")   # property() с QML-типом новый PySide6 не отдаёт
fails = 0
def check(name, cond, extra=""):
    global fails
    print(("[ ok ] " if cond else "[FAIL] ") + name, extra)
    if not cond: fails += 1
def bright(img, x0, y0, w, h, thr=170):
    n = 0
    for y in range(y0, y0 + h):
        for x in range(x0, x0 + w):
            c = img.pixelColor(x, y)
            if c.red() > thr and c.green() > thr and c.blue() > thr: n += 1
    return n
def shot(name):
    d = os.environ.get("ISLAND_SHOT_DIR")
    img = v.grabWindow()
    if d:
        os.makedirs(d, exist_ok=True); img.save(os.path.join(d, name + ".png"))
    return img

hist = [10, 25, 40, 30, 70, 90, 60, 35, 20, 15] * 6
check("закрытые острова не рисуются", cpu.property("p") == 0 and ram.property("p") == 0 and not cpu.property("drawn") and not ram.property("drawn"))

# ---- cpu ----
cpu.setProperty("open", True); QTest.qWait(700)
check("cpu: раскрывается", abs(cpu.property("p") - 1) < 0.02 and cpu.property("drawn") is True, cpu.property("p"))
empty = shot("cpu-empty")
cpu.setProperty("pct", 37); cpu.setProperty("threads", 12); cpu.setProperty("model", "Intel Core i7-8550U")
cpu.setProperty("temp", 47); cpu.setProperty("freq", 3400); cpu.setProperty("load", "0.42 0.38 0.30")
cpu.setProperty("procs", 312); cpu.setProperty("procsRun", 2)
cpu.setProperty("cores", [5, 90, 20, 100, 0, 55, 12, 3, 77, 40, 8, 60])
cpu.setProperty("history", hist)
cpu.setProperty("topList", [{"name": "firefox", "v": 21.4}, {"name": "Web Content", "v": 6.0}, {"name": "gnome-shell", "v": 0.4}])
QTest.qWait(700)
full = shot("cpu-full")
check("cpu: рисуется график (в области графика есть яркая линия)", bright(full, 44, 122, 412, 56) > 40, bright(full, 44, 122, 412, 56))
check("cpu: данные меняют картинку", full != empty)
check("cpu: ярких пикселей в карточке заметно больше с данными", bright(full, 20, 10, 460, 374) > bright(empty, 20, 10, 460, 374) + 200)
cpu.setProperty("cores", list(range(0, 100, 2)) + [99] * 14)      # 64 потока: должны поместиться
cpu.setProperty("history", [])
cpu.setProperty("topList", [])
cpu.setProperty("temp", 0); cpu.setProperty("freq", 0); cpu.setProperty("load", ""); cpu.setProperty("model", "")
QTest.qWait(300)
shot("cpu-edge")
cpu.setProperty("open", False); QTest.qWait(700)
check("cpu: сворачивается и перестаёт рисоваться", cpu.property("p") < 0.02 and cpu.property("drawn") is False, cpu.property("p"))

# ---- ram ----
ram.setProperty("open", True); QTest.qWait(700)
check("ram: раскрывается", abs(ram.property("p") - 1) < 0.02 and ram.property("drawn") is True, ram.property("p"))
gib = 1048576
ram.setProperty("pct", 38); ram.setProperty("total", 16 * gib); ram.setProperty("used", 6 * gib)
ram.setProperty("cache", 6 * gib); ram.setProperty("free", 4 * gib)
ram.setProperty("swapTotal", 4 * gib); ram.setProperty("swapUsed", 1 * gib)
ram.setProperty("history", hist)
ram.setProperty("topList", [{"name": "firefox", "v": 2.5 * gib}, {"name": "Web Content", "v": 900 * 1024}, {"name": "foot", "v": 40 * 1024}])
QTest.qWait(700)
full = shot("ram-full")
check("ram: рисуется график", bright(full, 44, 152, 412, 56) > 40, bright(full, 44, 152, 412, 56))
ram.setProperty("swapTotal", 0); ram.setProperty("swapUsed", 0); ram.setProperty("topList", []); ram.setProperty("history", [])
QTest.qWait(300)
shot("ram-edge")
ram.setProperty("open", False); QTest.qWait(700)
check("ram: сворачивается и перестаёт рисоваться", ram.property("p") < 0.02 and ram.property("drawn") is False)

# переключение: пока один остров закрывается, другой открывается
cpu.setProperty("open", True); QTest.qWait(150)
cpu.setProperty("open", False); ram.setProperty("open", True); QTest.qWait(700)
check("переключение cpu на ram: открыт только ram", cpu.property("drawn") is False and ram.property("drawn") is True)

bad = [m for m in msgs if any(k in m for k in ("TypeError", "ReferenceError", "is not defined", "Cannot read", "Unable to assign", "non-existent"))]
check("в QML нет ошибок привязок и присваиваний", not bad, bad[:3])
print("провалено:", fails); sys.exit(1 if fails else 0)
