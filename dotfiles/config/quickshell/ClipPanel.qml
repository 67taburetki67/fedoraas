import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// История буфера обмена (SUPER+SHIFT+V): текст и картинки, которые ты копировал. Список собирает и хранит команда `rice-clip`
// (служба `rice up clip`), панель только показывает его. Печатай, чтобы искать; стрелки двигают выбор,
// Enter или клик вставляют запись в окно, которое было активным (Shift+Enter: только положить в буфер),
// Delete удаляет запись, Escape закрывает. Что программа пометила как пароль, в историю не попадает.
// История живёт в памяти: при выходе из сеанса и перезагрузке стирается.
Scope {
  id: cp

  property bool shown: false
  property var items: []
  property bool paused: false
  property string query: ""
  property int sel: 0
  property bool loaded: false
  readonly property string ff: "JetBrains Mono"
  readonly property string bin: Quickshell.env("HOME") + "/.local/bin/rice-clip"
  readonly property var results: {
    const q = query.trim().toLowerCase();
    if (q === "") return items;
    return items.filter(x => x.hay.indexOf(q) >= 0);
  }

  function parse(t) {
    let d = null;
    try { d = JSON.parse(t); } catch (e) { d = null; }
    loaded = true;
    if (!d || !d.ok) { items = []; return; }
    items = d.items;
    paused = d.paused === true;
    if (sel >= results.length) sel = Math.max(0, results.length - 1);
  }
  function reload() { if (!lister.running) lister.running = true; }
  function go(i) {
    if (results.length === 0) return;
    sel = Math.max(0, Math.min(results.length - 1, i));
    list.positionViewAtIndex(sel, ListView.Contain);
  }
  // keep: только положить в буфер, ничего не вставляя
  function use(i, keep) {
    const it = results[i];
    if (!it) return;
    shown = false;
    Quickshell.execDetached([bin, keep ? "copy" : "paste", it.id]);
  }
  function remove(i) {
    const it = results[i];
    if (!it) return;
    items = items.filter(x => x.id !== it.id);
    if (sel >= results.length) sel = Math.max(0, results.length - 1);
    acts.push([bin, "delete", it.id]);
    pump();
  }
  property var acts: []
  function pump() {
    if (actor.running || acts.length === 0) return;
    actor.command = acts.shift();
    actor.running = true;
  }
  function clearAll() { acts.push([bin, "clear"]); items = []; sel = 0; pump(); }
  function togglePause() { acts.push([bin, paused ? "resume" : "pause"]); paused = !paused; pump(); }
  function ago(ts) {
    const s = Math.max(0, Math.floor(Date.now() / 1000) - ts);
    if (s < 60) return "только что";
    if (s < 3600) return Math.floor(s / 60) + " мин назад";
    if (s < 86400) return Math.floor(s / 3600) + " ч назад";
    return Math.floor(s / 86400) + " дн назад";
  }
  function sizeText(b) { return b < 1024 ? b + " Б" : (b < 1048576 ? Math.round(b / 1024) + " КБ" : (b / 1048576).toFixed(1) + " МБ"); }
  onShownChanged: {
    if (shown) { query = ""; input.text = ""; sel = 0; loaded = false; reload(); input.forceActiveFocus(); }
  }

  IpcHandler {
    target: "clip"
    function toggle(): void { cp.shown = !cp.shown }
    function show(): void { cp.shown = true }
    function hide(): void { cp.shown = false }
  }

  Process {
    id: lister
    command: [cp.bin, "list"]
    stdout: StdioCollector { onStreamFinished: cp.parse(text) }
    onExited: (code) => { if (code !== 0) { cp.loaded = true; cp.items = []; } }
  }
  Process {
    id: actor
    onExited: cp.pump()
  }

  PanelWindow {
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    visible: cp.shown || card.opacity > 0.01
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "clip"
    WlrLayershell.keyboardFocus: cp.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Item {
      anchors.fill: parent

      Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.35)
        opacity: cp.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
      }
      MouseArea { anchors.fill: parent; onClicked: cp.shown = false }

      Rectangle {
        id: card
        width: Math.min(parent.width - 80, 720)
        height: Math.min(parent.height - 120, 600)
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.1 + (cp.shown ? 0 : -26)
        radius: 26
        color: Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.93)
        border.color: Theme.line
        opacity: cp.shown ? 1 : 0
        scale: cp.shown ? 1 : 0.97
        Behavior on opacity { NumberAnimation { duration: 200 } }
        Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent }

        WTxt { x: 28; y: 20; text: "Буфер обмена"; font.pixelSize: 24 }
        WTxt {
          anchors.right: parent.right
          anchors.rightMargin: 28
          y: 28
          font.pixelSize: 12
          color: cp.paused ? Theme.bright : Theme.dim
          text: cp.paused ? "запись приостановлена" : (cp.items.length + " шт.")
        }

        Rectangle {
          id: search
          x: 20
          y: 66
          width: parent.width - 40
          height: 48
          radius: 16
          color: Theme.bg2
          border.color: Theme.line
          WTxt { x: 18; anchors.verticalCenter: parent.verticalCenter; text: "›"; font.pixelSize: 24; color: Theme.dim }
          TextInput {
            id: input
            x: 46
            width: parent.width - 64
            height: parent.height
            verticalAlignment: TextInput.AlignVCenter
            color: Theme.fg
            font.family: cp.ff
            font.pixelSize: 17
            clip: true
            onTextChanged: { cp.query = text; cp.sel = 0; }
            onAccepted: cp.use(cp.sel, false)
            Keys.onEscapePressed: cp.shown = false
            Keys.onUpPressed: cp.go(cp.sel - 1)
            Keys.onDownPressed: cp.go(cp.sel + 1)
            Keys.onPressed: (e) => {
              if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ShiftModifier)) { cp.use(cp.sel, true); e.accepted = true; }
              else if (e.key === Qt.Key_Delete) { cp.remove(cp.sel); e.accepted = true; }
              else if (e.key === Qt.Key_PageDown) { cp.go(cp.sel + 5); e.accepted = true; }
              else if (e.key === Qt.Key_PageUp) { cp.go(cp.sel - 5); e.accepted = true; }
            }
            WTxt {
              visible: input.text === ""
              anchors.verticalCenter: parent.verticalCenter
              text: "искать в истории"
              font.pixelSize: 17
              color: Theme.muted
            }
          }
        }

        ListView {
          id: list
          x: 20
          y: 126
          width: parent.width - 40
          height: card.height - 126 - 70
          clip: true
          spacing: 6
          model: cp.results
          boundsBehavior: Flickable.StopAtBounds
          visible: cp.results.length > 0

          delegate: Item {
            required property var modelData
            required property int index
            readonly property bool isImg: modelData.kind === "image"
            width: list.width
            height: isImg ? 112 : 66
            Rectangle {
              anchors.fill: parent
              radius: 14
              color: index === cp.sel ? Theme.line : (ma.containsMouse ? Theme.surface : Theme.bg2)
              border.color: index === cp.sel ? Theme.bright : Theme.line
              border.width: index === cp.sel ? 2 : 1
              Behavior on color { ColorAnimation { duration: 120 } }

              Image {
                visible: isImg
                x: 12
                y: 10
                width: 120
                height: parent.height - 20
                source: isImg ? "file://" + modelData.path : ""
                sourceSize.height: 192
                fillMode: Image.PreserveAspectFit
                horizontalAlignment: Image.AlignLeft
                asynchronous: true
                cache: false
              }
              WTxt {
                visible: !isImg
                x: 16
                y: 8
                width: parent.width - 32 - 70
                height: parent.height - 24
                text: modelData.text
                maximumLineCount: 2
                wrapMode: Text.WrapAnywhere
                elide: Text.ElideRight
                font.pixelSize: 14
              }
              WTxt {
                visible: isImg
                x: 150
                anchors.verticalCenter: parent.verticalCenter
                text: "изображение" + (modelData.w > 0 ? "  " + modelData.w + "×" + modelData.h : "") + "  ·  " + cp.sizeText(modelData.size)
                font.pixelSize: 14
              }
              WTxt {
                x: 16
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 7
                visible: !isImg
                text: cp.ago(modelData.ts) + "  ·  " + (modelData.lines > 1 ? modelData.lines + " строк" : modelData.chars + " симв.")
                font.pixelSize: 10
                color: Theme.muted
              }
              WTxt {
                visible: isImg
                x: 150
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 9
                text: cp.ago(modelData.ts)
                font.pixelSize: 10
                color: Theme.muted
              }
              WTxt {
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.top: parent.top
                anchors.topMargin: 8
                visible: index === cp.sel
                text: "⏎"
                font.pixelSize: 12
                color: Theme.dim
              }
              MouseArea {
                id: ma
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onEntered: cp.sel = index
                onClicked: (m) => { if (m.button === Qt.RightButton) cp.remove(index); else cp.use(index, false); }
              }
              // крестик: удалить одну запись
              Rectangle {
                visible: ma.containsMouse
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 8
                width: 22
                height: 22
                radius: 8
                color: xma.containsMouse ? Theme.fg : Theme.surface
                border.color: Theme.line
                WTxt { anchors.centerIn: parent; text: "×"; font.pixelSize: 14; color: xma.containsMouse ? Theme.bg : Theme.dim }
                MouseArea { id: xma; anchors.fill: parent; hoverEnabled: true; onClicked: cp.remove(index) }
              }
            }
          }
        }

        Column {
          x: 40
          y: 170
          width: parent.width - 80
          spacing: 10
          visible: !list.visible
          WTxt {
            width: parent.width
            wrapMode: Text.WordWrap
            font.pixelSize: 15
            text: !cp.loaded ? "…"
              : (cp.items.length === 0 ? (cp.paused ? "Запись приостановлена, история пуста." : "Пока пусто. Скопируй что-нибудь, и оно появится здесь.")
                 : "Ничего не нашлось.")
          }
          WTxt {
            visible: cp.loaded && cp.items.length === 0 && !cp.paused
            width: parent.width
            wrapMode: Text.WordWrap
            font.pixelSize: 13
            color: Theme.dim
            text: "Если и после копирования пусто, служба не запущена: rice up clip (или перезайди в сеанс). Проверить: rice status."
          }
        }

        Rectangle { x: 20; y: card.height - 62; width: parent.width - 40; height: 1; color: Theme.line }
        WTxt {
          x: 28
          y: card.height - 50
          width: parent.width - 280
          elide: Text.ElideRight
          font.pixelSize: 12
          color: Theme.muted
          text: "Enter вставить · Shift+Enter только скопировать · Delete или ПКМ удалить · Esc закрыть"
        }
        WPill {
          anchors.right: clearBtn.left
          anchors.rightMargin: 8
          y: card.height - 52
          u: 0.85
          label: cp.paused ? "запоминать снова" : "пауза"
          onClicked: cp.togglePause()
        }
        WPill {
          id: clearBtn
          anchors.right: parent.right
          anchors.rightMargin: 20
          y: card.height - 52
          u: 0.85
          label: "очистить всё"
          onClicked: cp.clearAll()
        }
      }
    }
  }
}
