# Проверка списка приложений в лаунчере: блок списка вырезается из настоящего Launcher.qml и запускается отдельно.
# Проверяется: на экране не больше девяти строк, остальное прокручивается колёсиком, клик выбирает нужную строку.
# Нужен PySide6 (pip install PySide6-Essentials); без него tests/run.sh этот тест пропускает.
import os, sys, tempfile
os.environ["QT_QPA_PLATFORM"] = "offscreen"; os.environ["QT_QUICK_BACKEND"] = "software"
from PySide6.QtCore import QUrl, QPoint, QPointF, Qt, QCoreApplication
from PySide6.QtGui import QGuiApplication, QWheelEvent
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest

here = os.path.dirname(os.path.abspath(__file__))
src = open(os.path.join(here, "..", "..", "dotfiles", "config", "quickshell", "Launcher.qml")).read()
a = src.index("          // весь список приложений прокручивается")
b = src.index('          Txt {\n            visible: ln.query === ""')
block = src[a:b].replace("onEntered: ln.sel = index", "onEntered: { ln.sel = index; root.hoveredIdx = index; }")
qml = '''import QtQuick
Item {
  id: root
  width: 700; height: 700
  readonly property real listHeight: list.height
  readonly property real listContent: list.contentHeight
  property alias contentY: list.contentY
  property int hoveredIdx: -1
  property int activatedIdx: -1
  QtObject { id: theme
    property color bg: "#1a1a1c"; property color bg2: "#1c1c1e"; property color fg: "#c4c4c6"; property color dim: "#8a8a8e"
    property color line: "#2a2a2c"; property color faint: "#3a3a3d"; property color surface: "#222224"; property color muted: "#5a5a5e" }
  QtObject { id: ln
    property int sel: 0
    property string ff: "JetBrains Mono"
    property var results: { const a = []; for (let i = 0; i < 40; i++) a.push({ kind: "app", title: "App " + i, sub: "sub " + i, icon: "", score: 0 }); return a; }
    function activate(r) { root.activatedIdx = parseInt(r.title.split(" ")[1]); } }
  component Txt: Text { color: theme.fg; font.family: ln.ff }
  Column {
    id: col
    x: 10; y: 10; width: 640
    spacing: 10
''' + block.replace("Theme.", "theme.") + '''
  }
}
'''
tmp = tempfile.mkdtemp()
open(os.path.join(tmp, "main.qml"), "w").write(qml)
app = QGuiApplication(sys.argv)
v = QQuickView(); v.setSource(QUrl.fromLocalFile(os.path.join(tmp, "main.qml")))
assert v.status() == QQuickView.Ready, v.errors()
v.show(); QTest.qWait(300)
root = v.rootObject()
fails = 0
def check(n, c, e=""):
    global fails; print(("[ ok ] " if c else "[FAIL] ") + n, e); fails += (not c)
h, ch = root.property("listHeight"), root.property("listContent")
check("в списке 40 строк, на экране не больше девяти (482 px)", ch > h and h <= 482.1, (h, ch))
QTest.mouseMove(v, QPoint(300, 70)); QTest.qWait(80)
QTest.mouseClick(v, Qt.LeftButton, Qt.NoModifier, QPoint(300, 70)); QTest.qWait(80)
check("клик по второй строке выбирает именно её", root.property("activatedIdx") == 1, root.property("activatedIdx"))
QTest.qWait(300)
y0 = root.property("contentY")
p = QPointF(200, 200); ev = QWheelEvent(p, p, QPoint(0, 0), QPoint(0, -360), Qt.NoButton, Qt.NoModifier, Qt.NoScrollPhase, False)
QCoreApplication.sendEvent(v, ev); QTest.qWait(250)
check("колесо мыши прокручивает список", root.property("contentY") > y0 + 50, (y0, root.property("contentY")))
print("провалено:", fails); sys.exit(1 if fails else 0)
