import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Выбор обоев (SUPER+SHIFT+W): под панелью лента карточек из папки текущей темы, внизу «сейчас».
// Листают колесо мыши, стрелки и перетаскивание, Enter или клик применяют, Escape закрывает.
// Остальной экран не затемняется: новые обои растекаются кругом из угла прямо на глазах (Wallpaper.qml).
// Список и применение делает `theme wall list|set`, поэтому окно ничего не знает про папки.
Scope {
  id: wk

  property bool shown: false
  property var items: []
  property int sel: 0
  property string themeName: ""
  property string dir: ""
  property int pending: -1
  property bool postersTried: false
  property bool fresh: true       // после каждого открытия лента встаёт на текущие обои
  readonly property string ff: "JetBrains Mono"
  readonly property string theme: Quickshell.env("HOME") + "/.local/bin/theme"
  readonly property var badge: ({ still: "🖼", anim: "🎞", video: "🎬" })
  readonly property string currentName: {
    for (let i = 0; i < items.length; i++) if (items[i].current) return items[i].name;
    return "";
  }

  // «theme<TAB>тема<TAB>папка», дальше «текущие<TAB>вид<TAB>имя<TAB>превью или -»
  function parse(t) {
    const out = [];
    let miss = false;
    t.split("\n").forEach(line => {
      if (!line) return;
      const f = line.split("\t");
      if (f[0] === "theme") { wk.themeName = f[1] || ""; wk.dir = f[2] || ""; return; }
      if (f.length < 4) return;
      if (f[3] === "-") miss = true;
      out.push({ current: f[0] === "1", kind: f[1], name: f[2], thumb: f[3] });
    });
    items = out;
    if (fresh || sel >= out.length) {
      fresh = false;
      sel = Math.max(0, out.findIndex(x => x.current));
      // окно только что показано: размеры ленты и карточки появляются не сразу, поэтому центруем чуть позже
      centerT.restart();
    }
    // превью анимированных обоев делаются отдельно и не сразу: один раз просим, потом перечитываем
    if (miss && !postersTried) { postersTried = true; posters.running = true; }
  }
  function reload() { if (!lister.running) lister.running = true; }
  function apply(i) {
    if (i < 0 || i >= items.length) return;
    if (setter.running) { pending = i; return; }
    setter.command = [theme, "wall", "set", items[i].name];
    setter.running = true;
  }
  function go(i) {
    if (items.length === 0) return;
    sel = Math.max(0, Math.min(items.length - 1, i));
    strip.positionViewAtIndex(sel, ListView.Contain);
  }
  onShownChanged: { if (shown) { postersTried = false; fresh = true; reload(); } }
  Timer { id: centerT; interval: 80; onTriggered: strip.positionViewAtIndex(wk.sel, ListView.Center) }

  IpcHandler {
    target: "wallpick"
    function toggle(): void { wk.shown = !wk.shown }
    function reveal(): void { wk.shown = true }
    function hide(): void { wk.shown = false }
  }

  Process {
    id: lister
    command: [wk.theme, "wall", "list"]
    stdout: StdioCollector { onStreamFinished: wk.parse(text) }
  }
  Process {
    id: posters
    command: [wk.theme, "wall", "posters"]
    onExited: wk.reload()
  }
  Process {
    id: setter
    onExited: {
      wk.reload();
      if (wk.pending >= 0) { const p = wk.pending; wk.pending = -1; wk.apply(p); }
    }
  }

  PanelWindow {
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    visible: wk.shown || panel.opacity > 0.01
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "wallpick"
    WlrLayershell.keyboardFocus: wk.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Item {
      anchors.fill: parent
      focus: true
      Keys.onEscapePressed: wk.shown = false
      Keys.onLeftPressed: wk.go(wk.sel - 1)
      Keys.onRightPressed: wk.go(wk.sel + 1)
      Keys.onUpPressed: wk.go(wk.sel - 1)
      Keys.onDownPressed: wk.go(wk.sel + 1)
      Keys.onPressed: (e) => {
        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { wk.apply(wk.sel); e.accepted = true; }
        else if (e.key === Qt.Key_Home) { wk.go(0); e.accepted = true; }
        else if (e.key === Qt.Key_End) { wk.go(wk.items.length - 1); e.accepted = true; }
      }

      MouseArea { anchors.fill: parent; onClicked: wk.shown = false }

      Rectangle {
        id: panel
        width: Math.min(parent.width - 120, 1500)
        height: 340
        x: (parent.width - width) / 2
        y: 90
        radius: 26
        color: Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.9)
        border.color: Theme.line
        property real p: wk.shown ? 1 : 0
        Behavior on p { NumberAnimation { duration: Fx.dur(wk.shown); easing.type: Fx.ease(wk.shown) } }
        opacity: Fx.op(p, wk.shown)
        scale: Fx.sc(p, wk.shown)
        transform: Translate { x: Fx.dx(panel.p, wk.shown); y: Fx.dy(panel.p, wk.shown) }
        MouseArea { anchors.fill: parent }

        WheelHandler {
          target: null
          acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
          // одно «щёлканье» колеса (120) двигает ленту примерно на карточку; быстрые щелчки складываются
          onWheel: (e) => {
            const d = e.angleDelta.y !== 0 ? e.angleDelta.y : e.angleDelta.x;
            const base = strip.wheeling ? strip.wheelTarget : strip.contentX;
            strip.wheelTarget = Math.max(0, Math.min(Math.max(0, strip.contentWidth - strip.width), base - d * 2.5));
            strip.wheeling = true;
            wheelT.restart();
            strip.contentX = strip.wheelTarget;
          }
        }

        Text { textFormat: Text.PlainText; x: 28; y: 20; text: "Обои"; color: Theme.fg; font.family: wk.ff; font.pixelSize: 24 }
        Text {
          textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
          anchors.right: parent.right
          anchors.rightMargin: 28
          y: 28
          text: wk.themeName !== "" ? "тема " + wk.themeName + "  ·  " + wk.items.length + " шт." : ""
          color: Theme.dim
          font.family: wk.ff
          font.pixelSize: 13
        }

        ListView {
          id: strip
          x: 20
          y: 70
          width: parent.width - 40
          height: 200
          orientation: ListView.Horizontal
          spacing: 14
          clip: true
          model: wk.items
          boundsBehavior: Flickable.StopAtBounds
          property bool wheeling: false
          property real wheelTarget: 0
          // плавность только для колеса: перетаскивание и инерция двигают ленту сами
          Behavior on contentX { enabled: strip.wheeling && !strip.dragging && !strip.flicking; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
          Timer { id: wheelT; interval: 220; onTriggered: strip.wheeling = false }

          delegate: Item {
            required property var modelData
            required property int index
            width: 300
            height: 196

            Rectangle {
              anchors.fill: parent
              anchors.margins: 3
              radius: 16
              color: Theme.surface
              border.color: index === wk.sel ? Theme.bright : Theme.line
              border.width: index === wk.sel ? 2 : 1

              Image {
                anchors.fill: parent
                anchors.margins: 4
                source: modelData.thumb !== "-" ? Util.fileUrl(modelData.thumb) : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: 600
                smooth: true
              }
              Text {
                textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
                anchors.centerIn: parent
                visible: modelData.thumb === "-"
                text: wk.badge[modelData.kind] || ""
                font.pixelSize: 46
                opacity: 0.5
              }
              // вид обоев в углу карточки: 🖼 картинка, 🎞 GIF или WebP, 🎬 видео
              Rectangle {
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: 10
                width: badgeTxt.implicitWidth + 14
                height: 28
                radius: 14
                color: Qt.rgba(0, 0, 0, 0.62)
                Text { textFormat: Text.PlainText; id: badgeTxt; anchors.centerIn: parent; text: wk.badge[modelData.kind] || ""; font.pixelSize: 15 }
              }
              Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 4
                height: 30
                radius: 12
                color: Qt.rgba(0, 0, 0, 0.62)
                Text {
                  textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
                  anchors.fill: parent
                  anchors.leftMargin: 10
                  anchors.rightMargin: 10
                  verticalAlignment: Text.AlignVCenter
                  elide: Text.ElideMiddle
                  text: (modelData.current ? "✓ " : "") + modelData.name
                  color: modelData.current ? Theme.bright : Theme.dim
                  font.family: wk.ff
                  font.pixelSize: 12
                }
              }
              MouseArea {
                anchors.fill: parent
                onClicked: { wk.sel = index; wk.apply(index); }
              }
            }
          }
        }

        Text {
          textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
          anchors.centerIn: strip
          visible: wk.items.length === 0
          width: strip.width - 40
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.WordWrap
          color: Theme.muted
          font.family: wk.ff
          font.pixelSize: 14
          text: wk.dir !== "" ? "В папке пусто: положи картинки, GIF или видео в " + wk.dir : "Загружаю список…"
        }

        Text {
          textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
          x: 28
          y: parent.height - 46
          width: parent.width * 0.5
          elide: Text.ElideMiddle
          text: wk.currentName !== "" ? "сейчас: " + wk.currentName : ""
          color: Theme.fg
          font.family: wk.ff
          font.pixelSize: 15
        }
        Text {
          textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
          anchors.right: parent.right
          anchors.rightMargin: 28
          y: parent.height - 44
          text: "← → и колесо листают · Enter применяет · Esc закрывает"
          color: Theme.muted
          font.family: wk.ff
          font.pixelSize: 12
        }
      }
    }
  }
}
