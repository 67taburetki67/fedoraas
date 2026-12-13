import QtQuick
import Quickshell
import Quickshell.Io

// Страница «Wi-Fi»: сохранённые сети (забыть, автоподключение). Подключиться к новой сети можно в быстрых настройках
// (SUPER+N) или в острове сети; пароли здесь не показываются и не читаются. Работает через `rice-net wifi …`.
Flickable {
  id: pg
  property var info: ({})
  signal call(var args)
  property var nets: []
  property bool loaded: false
  property string msg: ""
  property string confirm: ""
  property var queue: []
  readonly property string net: Quickshell.env("HOME") + "/.local/bin/rice-net"
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  function load() { if (!lister.running) lister.running = true; }
  function run(args) { queue.push(args); pump(); }
  function pump() {
    if (act.running || queue.length === 0) return;
    act.command = [net].concat(queue.shift());
    act.running = true;
  }
  onVisibleChanged: { if (visible) { msg = ""; load(); } else { confirm = ""; } }

  Timer { id: confirmTimer; interval: 3000; onTriggered: pg.confirm = "" }
  Process {
    id: lister
    command: [pg.net, "wifi", "list"]
    stdout: StdioCollector {
      onStreamFinished: {
        const out = [];
        text.split("\n").forEach(l => {
          const p = l.split("|");
          if (p.length >= 4 && p[0]) out.push({ uuid: p[0], auto: p[1] !== "no", active: p[2] === "yes", name: p.slice(3).join("|") });
        });
        out.sort((a, b) => (b.active - a.active) || a.name.localeCompare(b.name));
        pg.nets = out;
        pg.loaded = true;
      }
    }
  }
  Process {
    id: act
    stdout: StdioCollector { id: actOut }
    stderr: StdioCollector { id: actErr }
    onExited: (code) => {
      pg.msg = ((code === 0 ? actOut.text : actErr.text).trim().split("\n")[0]) || (code === 0 ? "" : "ошибка (код " + code + ")");
      pg.load();
      pg.pump();
    }
  }

  Column {
    id: col
    width: parent.width
    spacing: 4

    WTxt { text: "сохранённые сети"; font.pixelSize: 13; color: Theme.dim; bottomPadding: 4 }
    WTxt {
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      bottomPadding: 6
      text: "«Автоподключение»: подключаться к сети самому, когда она рядом. «Забыть» удаляет сеть вместе с паролем (потом придётся ввести его заново). Новую сеть добавляй в быстрых настройках (SUPER+N) или в острове сети."
    }
    WTxt {
      visible: pg.loaded && pg.nets.length === 0
      font.pixelSize: 13
      color: Theme.dim
      text: "Сохранённых сетей Wi-Fi нет."
    }
    Repeater {
      model: pg.nets
      delegate: Item {
        required property var modelData
        width: col.width
        height: 52
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.line }
        Column {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          width: Math.max(80, parent.width - netRow.width - 16)
          spacing: 2
          WTxt { text: modelData.name; font.pixelSize: 14; width: parent.width; elide: Text.ElideRight }
          WTxt {
            text: modelData.active ? "подключена сейчас" : " "
            font.pixelSize: 11
            color: Theme.muted
            width: parent.width
          }
        }
        Row {
          id: netRow
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: 6
          WPill {
            u: 0.85
            label: modelData.auto ? "автоподключение: да" : "автоподключение: нет"
            active: modelData.auto
            onClicked: pg.run(["wifi", "auto", modelData.uuid, modelData.auto ? "off" : "on"])
          }
          WPill {
            u: 0.85
            label: pg.confirm === modelData.uuid ? "точно забыть?" : "забыть"
            active: pg.confirm === modelData.uuid
            onClicked: {
              if (pg.confirm === modelData.uuid) { pg.confirm = ""; pg.run(["wifi", "forget", modelData.uuid]); }
              else { pg.confirm = modelData.uuid; confirmTimer.restart(); }
            }
          }
        }
      }
    }
    WTxt {
      visible: pg.msg !== ""
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 12
      color: Theme.bright
      topPadding: 8
      text: pg.msg
    }
    Item { width: 1; height: 8 }
    WPill { label: "обновить"; onClicked: pg.load() }
  }
}
