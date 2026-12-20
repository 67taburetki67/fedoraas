# Проверка игрового острова: раскрытие, данные, подсказка про видеокарту, клики и ползунки микшера.
# Нужен PySide6 (pip install PySide6-Essentials); без него tests/run.sh этот тест пропускает.
# Посмотреть картинку: ISLAND_SHOT_DIR=/куда/сложить python3 tests/island_game/test.py
import os, sys, shutil, tempfile
os.environ["QT_QPA_PLATFORM"] = "offscreen"; os.environ["QT_QUICK_BACKEND"] = "software"
from PySide6.QtCore import QObject, QUrl, QPoint, Qt, qInstallMessageHandler
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest

here = os.path.dirname(os.path.abspath(__file__))
qs = os.path.join(here, "..", "..", "dotfiles", "config", "quickshell")
tmp = tempfile.mkdtemp()
shutil.copy(os.path.join(here, "main.qml"), tmp)
for f in ("IslandBlocks.qml", "IslandText.qml", "IslandFrame.qml", "IslandGraph.qml", "IslandGame.qml"):
    shutil.copy(os.path.join(qs, f), tmp)

msgs = []
qInstallMessageHandler(lambda mode, ctx, msg: msgs.append(msg))
app = QGuiApplication(sys.argv)
v = QQuickView(); v.setSource(QUrl.fromLocalFile(os.path.join(tmp, "main.qml")))
assert v.status() == QQuickView.Ready, v.errors()
v.show(); QTest.qWait(300)
root = v.rootObject(); g = root.findChild(QObject, "game")
X0, Y0 = 20, 10        # положение острова в окне
fails = 0
def check(name, cond, extra=""):
    global fails
    print(("[ ok ] " if cond else "[FAIL] ") + name, extra)
    if not cond: fails += 1
def pt(x, y): return QPoint(X0 + x, Y0 + y)
def shot(name):
    d = os.environ.get("ISLAND_SHOT_DIR")
    img = v.grabWindow()
    if d:
        os.makedirs(d, exist_ok=True); img.save(os.path.join(d, name + ".png"))
    return img
def bright(img, x0, y0, w, h, thr=170):
    n = 0
    for y in range(y0, y0 + h):
        for x in range(x0, x0 + w):
            c = img.pixelColor(x, y)
            if c.red() > thr and c.green() > thr and c.blue() > thr: n += 1
    return n

check("закрытый остров не рисуется", g.property("p") == 0 and not g.property("drawn"))
g.setProperty("open", True); QTest.qWait(700)
check("раскрывается", abs(g.property("p") - 1) < 0.02 and g.property("drawn") is True, g.property("p"))
empty = shot("game-empty")

hist = [10, 25, 40, 30, 70, 90, 60, 35, 20, 15] * 6
g.setProperty("gameMode", "auto")
g.setProperty("cpuPct", 37); g.setProperty("cpuTemp", 61); g.setProperty("cpuHist", hist)
g.setProperty("gpu", {"vendor": "nvidia", "name": "RTX 4060 8GB", "state": "active", "hybrid": True, "pct": 82, "temp": 71,
                       "vramUsed": 4200, "vramTotal": 6144, "power": 78, "clock": 1700})
g.setProperty("gpuHist", hist)
g.setProperty("ramPct", 55); g.setProperty("ramTotal", 16 * 1048576); g.setProperty("ramUsed", 9 * 1048576)
g.setProperty("masterVol", 43); g.setProperty("mic", "on")
g.setProperty("apps", [{"id": "52", "name": "Firefox", "vol": 63, "mute": False, "chat": False},
                       {"id": "60", "name": "Discord", "vol": 100, "mute": False, "chat": True},
                       {"id": "70", "name": "hl2_linux", "vol": 50, "mute": True, "chat": False}])
QTest.qWait(700)
full = shot("game-full")
check("данные меняют картинку", full != empty)
check("рисуется график cpu и gpu", bright(full, 44, 260, 190, 44) > 20 and bright(full, 260, 260, 190, 44) > 20)
check("подсказка про видеокарту не показывается, когда она работает", g.property("wrongGpu") is False)

# карта спит, а игра идёт: игра на встроенной графике
g.setProperty("gpu", {"vendor": "nvidia", "name": "NVIDIA", "state": "asleep", "hybrid": True, "pct": -1, "temp": -1,
                       "vramUsed": -1, "vramTotal": -1, "power": -1, "clock": -1})
QTest.qWait(100)
check("игра идёт, дискретная карта спит: подсказка про prime-run", g.property("wrongGpu") is True and "prime-run" in g.property("gpuLine"))
shot("game-wrong-gpu")
g.setProperty("gameMode", "off"); QTest.qWait(100)
check("игры нет, карта спит: подсказки про prime-run нет", g.property("wrongGpu") is False and "prime-run" not in g.property("gpuLine"))
g.setProperty("gpu", {"vendor": "nvidia", "name": "RTX 4060 8GB", "state": "active", "hybrid": True, "pct": 82, "temp": 71,
                       "vramUsed": 4200, "vramTotal": 6144, "power": 78, "clock": 1700})
g.setProperty("gameMode", "auto"); QTest.qWait(100)

# клики
def click(x, y): QTest.mouseClick(v, Qt.LeftButton, Qt.NoModifier, pt(x, y)); QTest.qWait(30)
click(468 - 24 - 62, 43);  check("кнопка режима", root.property("toggles") == 1, root.property("toggles"))
click(468 - 24 - 112 - 8 - 75, 358); check("кнопка микрофона", root.property("mics") == 1, root.property("mics"))
click(468 - 24 - 56, 358); check("кнопка «приглушить»", root.property("ducks") == 1, root.property("ducks"))
# ползунок общей громкости: строка 0, дорожка x=24+122 .. ширина 468-48-122-48=250
click(24 + 122 + 125, 384 + 14); check("ползунок общей громкости: клик в середину ~50%", abs(root.property("masterLast") - 50) <= 2, root.property("masterLast"))
# ползунок приложения: строка 1 (Firefox, id 52)
click(24 + 122 + 249, 384 + 28 + 14); check("ползунок приложения передаёт id и 100%", root.property("appLastId") == "52" and root.property("appLast") == 100, (root.property("appLastId"), root.property("appLast")))
# перетаскивание: dragging=true, пока кнопка зажата
QTest.mousePress(v, Qt.LeftButton, Qt.NoModifier, pt(24 + 122 + 50, 384 + 28 * 2 + 14)); QTest.mouseMove(v, pt(24 + 122 + 100, 384 + 28 * 2 + 14)); QTest.qWait(30)
drag = g.property("dragging"); last = root.property("appLast"); aid = root.property("appLastId")
QTest.mouseRelease(v, Qt.LeftButton, Qt.NoModifier, pt(24 + 122 + 100, 384 + 28 * 2 + 14)); QTest.qWait(30)
check("при перетаскивании dragging=true, после отпускания false", drag is True and g.property("dragging") is False, (drag, g.property("dragging")))
check("перетаскивание: id Discord и ~40%", aid == "60" and abs(last - 40) <= 2, (aid, last))
# имя приложения: клик глушит
click(24 + 40, 384 + 28 * 3 + 14); check("клик по имени приложения: mute", root.property("appMutes") == 1, root.property("appMutes"))
# пустые и крайние данные
g.setProperty("apps", []); g.setProperty("mic", "none"); g.setProperty("gpu", {"vendor": "none", "name": "", "state": "nodata", "hybrid": False, "pct": -1, "temp": -1, "vramUsed": -1, "vramTotal": -1, "power": -1, "clock": -1})
g.setProperty("gpuHist", []); g.setProperty("cpuHist", []); g.setProperty("ramTotal", 0); g.setProperty("gameMode", "off")
QTest.qWait(300); shot("game-edge")
g.setProperty("open", False); QTest.qWait(700)
check("сворачивается и перестаёт рисоваться", g.property("p") < 0.02 and g.property("drawn") is False)
bad = [m for m in msgs if any(k in m for k in ("TypeError", "ReferenceError", "is not defined", "Cannot read", "Unable to assign", "non-existent"))]
check("в QML нет ошибок привязок и присваиваний", not bad, bad[:3])
print("провалено:", fails); sys.exit(1 if fails else 0)
