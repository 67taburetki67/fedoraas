# Проверка виджета «приложения»: подбор размера плиток, клики, поиск и добавление своей команды в окне выбора.
# Нужен PySide6 (pip install PySide6-Essentials); без него tests/run.sh этот тест пропускает.
import os, sys, shutil, tempfile
os.environ["QT_QPA_PLATFORM"] = "offscreen"; os.environ["QT_QUICK_BACKEND"] = "software"
from PySide6.QtCore import QUrl, QPoint, Qt, QMetaObject
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest

here = os.path.dirname(os.path.abspath(__file__))
qs = os.path.join(here, "..", "..", "dotfiles", "config", "quickshell")
tmp = tempfile.mkdtemp()
shutil.copy(os.path.join(here, "main.qml"), tmp)
for f in ("AppGrid.qml", "AppTile.qml", "AppPickerView.qml", "Lay.js"): shutil.copy(os.path.join(qs, f), tmp)
app = QGuiApplication(sys.argv)
v = QQuickView(); v.setSource(QUrl.fromLocalFile(os.path.join(tmp, "main.qml")))
assert v.status() == QQuickView.Ready, v.errors()
v.show(); QTest.qWait(300)
root = v.rootObject()
fails = 0
def check(name, cond, extra=""):
    global fails
    print(("[ ok ] " if cond else "[FAIL] ") + name, extra)
    if not cond: fails += 1
def typ(text):
    for ch in text: QTest.keyClick(v, ch)
def apps(n): return [{"name": "Прил%d" % i, "icon": ""} for i in range(n)]
def setgrid(w, h, n):
    root.setProperty("gridW", w); root.setProperty("gridH", h); root.setProperty("gridApps", apps(n)); QTest.qWait(80)

# 1. размер плиток подстраивается под виджет
setgrid(460, 140, 3); t_std = root.property("tile")
check("3 приложения в виджете 460x140: плитки не мельче 56", t_std >= 56, t_std)
check("и помещаются по высоте", root.property("gRows") * t_std * 1.1 - t_std * 0.1 <= root.property("gAvailH") + 0.01)
setgrid(300, 110, 3); t_small = root.property("tile")
check("в маленьком виджете плитки мельче", t_small < t_std, "%s < %s" % (t_small, t_std))
setgrid(760, 320, 3); t_big = root.property("tile")
check("в большом виджете плитки крупнее маленького", t_big > t_small, "%s > %s" % (t_big, t_small))
setgrid(460, 140, 12); t_many = root.property("tile")
check("12 приложений в виджете 460x140: плитки мельче, но не меньше 44", 44 <= t_many <= t_std, t_many)
setgrid(760, 320, 12); check("12 приложений в большом виджете помещаются", root.property("gRows") * root.property("tile") * 1.1 - root.property("tile") * 0.1 <= root.property("gAvailH") + 0.01)
setgrid(460, 140, 0); check("пустой список не ломает сетку", root.property("gRows") == 0)

# 2. клик по плитке даёт её номер
setgrid(460, 140, 3); root.setProperty("launchedIdx", -1)
t, m, top = root.property("tile"), root.property("gm"), root.property("gtop")
step = t * 1.1
for i in range(3):
    root.setProperty("launchedIdx", -1)
    QTest.mouseClick(v, Qt.LeftButton, Qt.NoModifier, QPoint(int(10 + m + i * step + t / 2), int(10 + top + t / 2))); QTest.qWait(30)
    check("клик по плитке %d" % i, root.property("launchedIdx") == i, root.property("launchedIdx"))

# 3. окно выбора: поиск, Enter, клик по строке, своя команда, закрытие
PX, PY = 10, 200
QMetaObject.invokeMethod(root, "focusPicker"); QTest.qWait(50)
check("без запроса видны все 4 приложения", root.property("filteredCount") == 4, root.property("filteredCount"))
typ("gi"); QTest.qWait(50)
check("запрос «gi» оставляет одно приложение", root.property("filteredCount") == 1, root.property("filteredCount"))
QTest.keyClick(v, Qt.Key_Return); QTest.qWait(30)
check("Enter выбирает первое найденное (GIMP)", root.property("pickedName") == "GIMP", root.property("pickedName"))
QMetaObject.invokeMethod(root, "resetPicker"); QTest.qWait(50)
check("после сброса снова все 4", root.property("filteredCount") == 4)
root.setProperty("pickedName", "")
QTest.mouseClick(v, Qt.LeftButton, Qt.NoModifier, QPoint(PX + 200, PY + 112 + 24 + 52)); QTest.qWait(30)   # вторая строка списка
check("клик по строке выбирает приложение (GIMP)", root.property("pickedName") == "GIMP", root.property("pickedName"))
QMetaObject.invokeMethod(root, "resetPicker")
# поиск по подписи
QMetaObject.invokeMethod(root, "focusPicker"); typ("browser"); QTest.qWait(50)
check("поиск ищет и по подписи", root.property("filteredCount") == 1, root.property("filteredCount"))
QMetaObject.invokeMethod(root, "resetPicker")
# неверная раскладка: «rfkmr» это «кальк»
QMetaObject.invokeMethod(root, "focusPicker"); typ("rfkmr"); QTest.qWait(50)
check("поиск понимает неверную раскладку (rfkmr находит Калькулятор)", root.property("filteredCount") == 1, root.property("filteredCount"))
QMetaObject.invokeMethod(root, "resetPicker")
# своя команда: пустое название не добавляется
QTest.mouseClick(v, Qt.LeftButton, Qt.NoModifier, QPoint(PX + 100, PY + 474 + 18)); typ("MyGimp")
QTest.mouseClick(v, Qt.LeftButton, Qt.NoModifier, QPoint(PX + 164 + 100, PY + 474 + 18)); typ("gimp --new-instance"); QTest.qWait(30)
QTest.mouseClick(v, Qt.LeftButton, Qt.NoModifier, QPoint(PX + 520 - 24 - 48, PY + 474 + 18)); QTest.qWait(30)
check("своя команда: название и команда переданы", root.property("customName") == "MyGimp" and root.property("customCmd") == "gimp --new-instance", (root.property("customName"), root.property("customCmd")))
QTest.mouseClick(v, Qt.LeftButton, Qt.NoModifier, QPoint(PX + 520 - 24 - 48, PY + 474 + 18)); QTest.qWait(30)
check("пустые поля повторно не добавляются", root.property("customCount") == 1, root.property("customCount"))
# закрытие
root.setProperty("closedCount", 0)
QTest.mouseClick(v, Qt.LeftButton, Qt.NoModifier, QPoint(PX + 520 - 24 - 14, PY + 16 + 14)); QTest.qWait(30)
check("кнопка × закрывает окно", root.property("closedCount") == 1, root.property("closedCount"))
QMetaObject.invokeMethod(root, "focusPicker"); QTest.keyClick(v, Qt.Key_Escape); QTest.qWait(30)
check("Escape закрывает окно", root.property("closedCount") == 2, root.property("closedCount"))
print("провалено:", fails); sys.exit(1 if fails else 0)
