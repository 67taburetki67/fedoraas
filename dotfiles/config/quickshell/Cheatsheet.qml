import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "Lay.js" as Lay

Scope {
  id: cs

  property bool shown: false
  property var groups: []
  property string query: ""
  readonly property string ff: "JetBrains Mono"

  function hay(it) { return it.keys + " " + it.desc; }
  // как искать: набранное, другая раскладка или транслит, смотря что находится (см. Lay.js)
  readonly property var level: Lay.pick(groups.reduce((a, g) => a.concat(g.items), []), query.trim(), hay)
  function match(it) { return level.needle === "" || Lay.hit(level, hay(it)); }
  function count(g) { return g.items.filter(it => match(it)).length; }

  FileView {
    id: kbFile
    path: Quickshell.env("HOME") + "/.config/quickshell/keybinds.json"
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      try { cs.groups = JSON.parse(kbFile.text()); }
      catch (e) { cs.groups = [{ title: "ошибка в keybinds.json", items: [{ keys: "", desc: String(e) }] }]; }
    }
  }

  IpcHandler {
    target: "cheatsheet"
    function toggle(): void { cs.shown = !cs.shown }
    function reveal(): void { cs.shown = true }
    function hide(): void { cs.shown = false }
  }

  PanelWindow {
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    visible: cs.shown || box.opacity > 0.01
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "cheatsheet"
    WlrLayershell.keyboardFocus: cs.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Item {
      anchors.fill: parent
      focus: true
      Keys.onEscapePressed: cs.shown = false

      Connections {
        target: cs
        function onShownChanged() {
          if (cs.shown) { search.text = ""; search.forceActiveFocus(); }
        }
      }

      Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.6)
        opacity: cs.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Fx.dur(cs.shown) } }
      }
      MouseArea { anchors.fill: parent; onClicked: cs.shown = false }

      Rectangle {
        id: box
        anchors.centerIn: parent
        width: Math.min(parent.width - 80, 1000)
        height: Math.min(parent.height - 80, 680)
        radius: 26
        color: Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.92)
        border.color: Theme.line
        property real p: cs.shown ? 1 : 0
        Behavior on p { NumberAnimation { duration: Fx.dur(cs.shown); easing.type: Fx.ease(cs.shown) } }
        opacity: Fx.op(p, cs.shown)
        scale: Fx.sc(p, cs.shown)
        transform: Translate { x: Fx.dx(box.p, cs.shown); y: Fx.dy(box.p, cs.shown) }
        MouseArea { anchors.fill: parent }

        Text { textFormat: Text.PlainText; x: 28; y: 24; text: "шпаргалка клавиш"; color: Theme.fg; font.family: cs.ff; font.pixelSize: 20 }
        Rectangle {
          anchors.right: parent.right
          anchors.rightMargin: 28
          y: 18
          width: 260
          height: 36
          radius: 12
          color: Theme.bg2
          border.color: Theme.line
          TextInput {
            id: search
            anchors.fill: parent
            anchors.margins: 10
            verticalAlignment: TextInput.AlignVCenter
            color: Theme.fg
            font.family: cs.ff
            font.pixelSize: 13
            clip: true
            onTextChanged: cs.query = text
          }
          Text {
            textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
            anchors.fill: parent
            anchors.margins: 10
            verticalAlignment: Text.AlignVCenter
            text: "поиск…"
            color: Theme.muted
            font.family: cs.ff
            font.pixelSize: 12
            visible: search.text === ""
          }
        }

        Flickable {
          x: 28
          y: 72
          width: parent.width - 56
          height: parent.height - 72 - 24
          contentWidth: width
          contentHeight: flow.height
          clip: true
          Flow {
            id: flow
            width: parent.width
            spacing: 24
            Repeater {
              model: cs.groups
              Column {
                visible: cs.count(modelData) > 0
                width: (flow.width - 24) / 2
                spacing: 8
                Text { textFormat: Text.PlainText; text: modelData.title; color: Theme.dim; font.family: cs.ff; font.pixelSize: 13 }
                Repeater {
                  model: modelData.items
                  Row {
                    visible: cs.match(modelData)
                    width: parent.width
                    spacing: 12
                    Rectangle {
                      width: 200
                      height: 28
                      radius: 9
                      color: Theme.surface
                      border.color: Theme.line
                      Text { textFormat: Text.PlainText; anchors.centerIn: parent; text: modelData.keys; color: Theme.fg; font.family: cs.ff; font.pixelSize: 12 }
                    }
                    Text {
                      textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
                      width: parent.width - 212
                      height: 28
                      verticalAlignment: Text.AlignVCenter
                      elide: Text.ElideRight
                      text: modelData.desc
                      color: Theme.dim
                      font.family: cs.ff
                      font.pixelSize: 12
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
