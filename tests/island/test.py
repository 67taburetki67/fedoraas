# Проверка «острова» (быстрой выплывашки по клику на часы): раскрытие, переключатели, плеер, громкость.
# Нужен PySide6 (pip install PySide6-Essentials); без него tests/run.sh этот тест пропускает.
import os, sys, shutil, tempfile
os.environ["QT_QPA_PLATFORM"] = "offscreen"; os.environ["QT_QUICK_BACKEND"] = "software"
from PySide6.QtCore import QUrl, QPoint, Qt
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest

here = os.path.dirname(os.path.abspath(__file__))
tmp = tempfile.mkdtemp()
shutil.copy(os.path.join(here, "main.qml"), tmp)
for f in ("IslandBlocks.qml", "IslandCard.qml"): shutil.copy(os.path.join(here, "..", "..", "dotfiles", "config", "quickshell", f), tmp)
app = QGuiApplication(sys.argv)
v = QQuickView(); v.setSource(QUrl.fromLocalFile(os.path.join(tmp, "main.qml")))
assert v.status() == QQuickView.Ready, v.errors()
v.show(); QTest.qWait(200)
root = v.rootObject()
X0, Y0 = 10, 10
fails = 0
def check(n, c, e=""):
    global fails; print(("[ ok ] " if c else "[FAIL] ") + n, e); fails += (not c)
def click(x, y): QTest.mouseClick(v, Qt.LeftButton, Qt.NoModifier, QPoint(X0 + x, Y0 + y)); QTest.qWait(40)
def log(): return root.property("log")
def reset(): root.setProperty("log", ""); root.setProperty("lastVol", -1)

check("закрытый остров свёрнут (прогресс 0)", root.property("prog") == 0)
root.setProperty("open", True); QTest.qWait(600)
check("после открытия остров раскрыт полностью (прогресс 1)", abs(root.property("prog") - 1) < 0.01, root.property("prog"))
root.setProperty("open", False); QTest.qWait(600)
check("после закрытия снова свёрнут", abs(root.property("prog")) < 0.01, root.property("prog"))
root.setProperty("open", True); QTest.qWait(600)

# переключатели
reset(); click(170 + 60, 22 + 16); check("«не беспокоить»", log() == "dnd,", log())
reset(); click(304 + 50, 22 + 16); check("«лёгкий режим»", log() == "lite,", log())

# плеер скрыт, пока ничего не играет
reset(); click(268 + 22, 118 + 17); click(320 + 22, 118 + 17); click(372 + 22, 118 + 17)
check("без плеера кнопки управления не нажимаются", log() == "", log())
root.setProperty("hasPlayer", True); QTest.qWait(80)
reset(); click(268 + 22, 118 + 17); check("плеер: назад", log() == "prev,", log())
reset(); click(320 + 22, 118 + 17); check("плеер: пауза или пуск", log() == "play,", log())
reset(); click(372 + 22, 118 + 17); check("плеер: вперёд", log() == "next,", log())

# громкость
reset(); click(24 + 17, 168 + 17); check("значок громкости: без звука", log() == "mute,", log())
reset(); click(70 + 147, 168 + 17)
check("клик в середину ползунка: громкость около 50%", abs(root.property("lastVol") - 50) <= 1, root.property("lastVol"))
reset(); QTest.mousePress(v, Qt.LeftButton, Qt.NoModifier, QPoint(X0 + 70 + 29, Y0 + 168 + 17))
for x in range(100, 70 + 270, 25): QTest.mouseMove(v, QPoint(X0 + x, Y0 + 168 + 17)); QTest.qWait(5)
dragging = root.property("dragging"); QTest.mouseRelease(v, Qt.LeftButton, Qt.NoModifier, QPoint(X0 + 70 + 270, Y0 + 168 + 17)); QTest.qWait(40)
check("перетаскивание ползунка: dragging и значение выросло", dragging is True and root.property("lastVol") > 80, (dragging, root.property("lastVol")))

# клик по пустому месту карточки ничего не включает
reset(); click(30, 96); click(220, 60)
check("клик по пустому месту карточки не вызывает действий", log() == "", log())
print("провалено:", fails); sys.exit(1 if fails else 0)
