# Проверка управления плашкой мышкой: настоящие события Qt на программном рендере (как в виртуальной машине).
# Нужен PySide6 (pip install PySide6-Essentials); без него tests/run.sh этот тест пропускает.
import os, sys
os.environ["QT_QPA_PLATFORM"] = "offscreen"; os.environ["QT_QUICK_BACKEND"] = "software"
from PySide6.QtCore import QUrl, QPoint, QPointF, Qt, QCoreApplication
from PySide6.QtGui import QGuiApplication, QWheelEvent
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest
import shutil, tempfile
here = os.path.dirname(os.path.abspath(__file__))
tmp = tempfile.mkdtemp()
shutil.copy(os.path.join(here, "main.qml"), tmp)
shutil.copy(os.path.join(here, "..", "..", "dotfiles", "config", "quickshell", "OSDCard.qml"), tmp)
app = QGuiApplication(sys.argv)
v = QQuickView(); v.setSource(QUrl.fromLocalFile(os.path.join(tmp, "main.qml")))
assert v.status() == QQuickView.Ready, v.errors()
v.show(); QTest.qWait(300)
root = v.rootObject()
X0, Y0 = 20, 20        # положение карточки в окне
fails = 0
def check(name, cond, extra=""):
    global fails
    print(("[ ok ] " if cond else "[FAIL] ") + name, extra)
    if not cond: fails += 1
def reset(): root.setProperty("lastSet", -1); root.setProperty("sets", 0); root.setProperty("mutes", 0)
def pt(x, y): return QPoint(X0 + x, Y0 + y)

# 1. клик по ползунку: середина дорожки (x=76..298) -> 50%
reset(); QTest.mouseClick(v, Qt.LeftButton, Qt.NoModifier, pt(76 + 111, 50)); QTest.qWait(50)
check("клик в середину ползунка даёт ~50%", abs(root.property("lastSet") - 50) <= 1, root.property("lastSet"))

# 2. перетаскивание: от ~10% к ~90%, итог ~90, и значение менялось по пути
reset(); QTest.mousePress(v, Qt.LeftButton, Qt.NoModifier, pt(76 + 22, 50))
for x in range(98, 76 + 200, 12): QTest.mouseMove(v, pt(x, 50)); QTest.qWait(5)
QTest.mouseMove(v, pt(76 + 200, 50)); QTest.qWait(20)
dragging = root.property("cardDragging")
QTest.mouseRelease(v, Qt.LeftButton, Qt.NoModifier, pt(76 + 200, 50)); QTest.qWait(20)
check("при перетаскивании dragging=true", dragging is True)
check("после перетаскивания ~90%", abs(root.property("lastSet") - 90) <= 1, root.property("lastSet"))
check("значение менялось на каждом шаге (событий > 5)", root.property("sets") > 5, root.property("sets"))

# 3. за пределами дорожки значение зажимается в 0..100
reset(); QTest.mousePress(v, Qt.LeftButton, Qt.NoModifier, pt(76 + 100, 50)); QTest.mouseMove(v, pt(76 + 400, 50)); QTest.qWait(20)
hi = root.property("lastSet"); QTest.mouseMove(v, pt(76 - 60, 50)); QTest.qWait(20); lo = root.property("lastSet")
QTest.mouseRelease(v, Qt.LeftButton, Qt.NoModifier, pt(76 - 60, 50))
check("справа за краем: 100", hi == 100, hi); check("слева за краем: 0", lo == 0, lo)

# 4. колёсико: вверх +5, вниз -5 от текущего уровня (30)
def wheel(dy):
    p = QPointF(X0 + 150, Y0 + 40)
    ev = QWheelEvent(p, p, QPoint(0, 0), QPoint(0, dy), Qt.NoButton, Qt.NoModifier, Qt.NoScrollPhase, False)
    QCoreApplication.sendEvent(v, ev); QTest.qWait(20)
reset(); wheel(120); check("колёсико вверх: 35", root.property("lastSet") == 35, root.property("lastSet"))
reset(); wheel(-120); check("колёсико вниз: 25", root.property("lastSet") == 25, root.property("lastSet"))

# 5. значок: клик включает/выключает звук (громкость), для яркости не работает
reset(); QTest.mouseClick(v, Qt.LeftButton, Qt.NoModifier, pt(14 + 24, 38)); QTest.qWait(20)
check("клик по значку громкости: mute", root.property("mutes") == 1, root.property("mutes"))
root.setProperty("kind", "bri"); QTest.qWait(50); reset()
QTest.mouseClick(v, Qt.LeftButton, Qt.NoModifier, pt(14 + 24, 38)); QTest.qWait(20)
check("клик по значку яркости ничего не делает", root.property("mutes") == 0)

# 6. наведение
QTest.mouseMove(v, pt(200, 38)); QTest.qWait(50)
check("наведение: hovered=true", root.property("cardHovered") is True)
QTest.mouseMove(v, QPoint(X0 + 400, Y0 + 100)); QTest.qWait(50)
check("увели курсор: hovered=false", root.property("cardHovered") is False)
# 7. плашки «микрофон» и «игровой режим»: без ползунка, колёсико и клики ничего не меняют
for k in ("mic", "game"):
    root.setProperty("kind", k); QTest.qWait(50); reset()
    wheel(120); QTest.mouseClick(v, Qt.LeftButton, Qt.NoModifier, pt(76 + 111, 50)); QTest.mouseClick(v, Qt.LeftButton, Qt.NoModifier, pt(14 + 24, 38)); QTest.qWait(20)
    check("плашка " + k + ": колёсико, клик по месту ползунка и значку ничего не меняют", root.property("sets") == 0 and root.property("mutes") == 0, (root.property("sets"), root.property("mutes")))
print("провалено:", fails); sys.exit(1 if fails else 0)
