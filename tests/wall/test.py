# Проверка анимированных обоев: GIF меняет кадры, пауза останавливает, видео запускается (если есть QtMultimedia).
# Нужен PySide6 (pip install PySide6-Essentials; для видео ещё PySide6-Addons) и ImageMagick; без них tests/run.sh пропускает.
import os, sys, shutil, subprocess, tempfile
os.environ["QT_QPA_PLATFORM"] = "offscreen"; os.environ["QT_QUICK_BACKEND"] = "software"
from PySide6.QtCore import QUrl
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest

here = os.path.dirname(os.path.abspath(__file__))
qs = os.path.join(here, "..", "..", "dotfiles", "config", "quickshell")
tmp = tempfile.mkdtemp()
for f in ("AnimatedWall.qml", "VideoWall.qml"): shutil.copy(os.path.join(qs, f), tmp)
shutil.copy(os.path.join(here, "main.qml"), tmp)
magick = shutil.which("magick") or shutil.which("convert")
gif = os.path.join(tmp, "a.gif")
subprocess.run([magick, "-size", "160x90", "xc:red", "xc:green", "xc:blue", "-set", "delay", "8", "-loop", "0", gif], check=True)

app = QGuiApplication(sys.argv)
v = QQuickView(); v.setSource(QUrl.fromLocalFile(os.path.join(tmp, "main.qml")))
assert v.status() == QQuickView.Ready, v.errors()
v.show(); QTest.qWait(200)
root = v.rootObject()
fails = 0
def check(name, cond, extra=""):
    global fails
    print(("[ ok ] " if cond else "[FAIL] ") + name, extra)
    if not cond: fails += 1

root.setProperty("src", QUrl.fromLocalFile(gif).toString()); QTest.qWait(600)
seen = set()
for _ in range(25): seen.add(root.property("frame")); QTest.qWait(40)
check("GIF: кадры меняются (виден не один кадр)", len(seen) >= 2, sorted(seen))
check("GIF: воспроизводится", root.property("playing") is True)
root.setProperty("paused", True); QTest.qWait(150)
f1 = root.property("frame"); QTest.qWait(400); f2 = root.property("frame")
check("пауза останавливает анимацию", f1 == f2 and root.property("playing") is False, (f1, f2))
root.setProperty("paused", False); QTest.qWait(150)
seen2 = set()
for _ in range(25): seen2.add(root.property("frame")); QTest.qWait(40)
check("после паузы анимация продолжается", len(seen2) >= 2, sorted(seen2))
check("для GIF видео-загрузчик не нужен", root.property("videoMissing") is False)

check("небольшой GIF держит кадры в памяти", root.property("gifCached") is True)
big = os.path.join(tmp, "big.png")
subprocess.run([magick, "-size", "3200x1800", "xc:blue", big], check=True)
root.setProperty("src", QUrl.fromLocalFile(big).toString()); QTest.qWait(500)
check("большая картинка декодируется под размер окна, а не целиком", root.property("ready") is True and 0 < root.property("decodedWidth") <= 700, root.property("decodedWidth"))
huge = os.path.join(tmp, "huge.gif")
subprocess.run([magick, "-size", "1600x900", "-delay", "8"] + ["xc:red", "xc:green", "xc:blue"] * 10 + ["-loop", "0", huge], check=True)
root.setProperty("src", QUrl.fromLocalFile(huge).toString()); QTest.qWait(700)
check("тяжёлый GIF не держит все кадры в памяти", root.property("gifCached") is False and root.property("playing") is True)
root.setProperty("src", "")
# видео: только если есть ffmpeg и QtMultimedia
try:
    import PySide6.QtMultimedia  # noqa: F401
    have_mm = True
except ImportError:
    have_mm = False
ff = shutil.which("ffmpeg")
if have_mm and ff:
    webm = os.path.join(tmp, "c.webm")
    subprocess.run([ff, "-y", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc=size=320x180:rate=15", "-t", "2", "-c:v", "libvpx-vp9", "-b:v", "200k", webm], check=True)
    root.setProperty("src", ""); root.setProperty("video", True); QTest.qWait(100)
    root.setProperty("src", QUrl.fromLocalFile(webm).toString())
    for _ in range(60):
        if root.property("playing"): break
        QTest.qWait(100)
    check("видео (webm) запускается", root.property("playing") is True)
    check("видео: QtMultimedia найден", root.property("videoMissing") is False)
    root.setProperty("paused", True); QTest.qWait(300)
    check("видео: пауза работает", root.property("playing") is False)
else:
    print(" [skip] видео: нет QtMultimedia или ffmpeg")
# без QtMultimedia: подменяем VideoWall модулем, которого нет. Видео не играет, но ничего не падает, GIF работает
tmp2 = tempfile.mkdtemp()
shutil.copy(os.path.join(qs, "AnimatedWall.qml"), tmp2); shutil.copy(os.path.join(here, "main.qml"), tmp2)
open(os.path.join(tmp2, "VideoWall.qml"), "w").write("import QtQuick\nimport QtNoSuchModule\nItem {}\n")
v2 = QQuickView(); v2.setSource(QUrl.fromLocalFile(os.path.join(tmp2, "main.qml")))
v2.show(); QTest.qWait(100)
r2 = v2.rootObject()
r2.setProperty("video", True); r2.setProperty("src", "file:///tmp/nothing.webm"); QTest.qWait(200)
check("без QtMultimedia: videoMissing=true и без падения", r2.property("videoMissing") is True)
r2.setProperty("video", False); r2.setProperty("src", QUrl.fromLocalFile(gif).toString()); QTest.qWait(500)
check("без QtMultimedia GIF по-прежнему играет", r2.property("playing") is True)
print("провалено:", fails); sys.exit(1 if fails else 0)
