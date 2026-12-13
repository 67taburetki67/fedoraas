import QtQuick
import Quickshell
import Quickshell.Io

// Страница «Bluetooth»: известные (сопряжённые) устройства: подключить, автоподключение, переименовать, забыть.
// Поиск новых устройств и сопряжение: быстрые настройки (SUPER+N, Bluetooth). Работает через `rice-net bt …` и `bt.sh`.
Flickable {
  id: pg
  property var info: ({})
  signal call(var args)
  property var devs: []
  property bool loaded: false
  property string powered: ""
  property string msg: ""
  property string confirm: ""
  property string renaming: ""
  property string renameName: ""
  property var queue: []
  readonly property string net: Quickshell.env("HOME") + "/.local/bin/rice-net"
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  function load() {
    if (!lister.running) lister.running = true;
    if (!pow.running) pow.running = true;
  }
  function run(args) { queue.push(args); pump(); }
  function pump() {
    if (act.running || queue.length === 0) return;
    const a = queue.shift();
    act.command = a[0] === "sh" ? a : [net].concat(a);
    act.running = true;
  }
  onVisibleChanged: { if (visible) { msg = ""; renaming = ""; load(); } else { confirm = ""; renaming = ""; } }

  Timer { id: confirmTimer; interval: 3000; onTriggered: pg.confirm = "" }
  Process {
    id: lister
    command: ["bash", Quickshell.env("HOME") + "/.config/quickshell/scripts/bt.sh"]
    stdout: StdioCollector {
      onStreamFinished: {
        const out = [];
        // mac|connected|paired|icon|trusted|rssi|named|name
        text.split("\n").forEach(l => {
          const p = l.split("|");
          if (p.length >= 8 && p[0] && p[2] === "yes") out.push({ mac: p[0], connected: p[1] === "yes", trusted: p[4] === "yes", name: p.slice(7).join("|") });
        });
        out.sort((a, b) => (b.connected - a.connected) || a.name.localeCompare(b.name));
        pg.devs = out;
        pg.loaded = true;
      }
    }
  }
  Process {
    id: pow
    command: ["sh", "-c", "bluetoothctl show 2>/dev/null | awk '/Powered:/{print $2; exit}'"]
    stdout: StdioCollector { onStreamFinished: pg.powered = text.trim() }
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

    WTxt { text: "адаптер"; font.pixelSize: 13; color: Theme.dim; bottomPadding: 4 }
    SettingsRow {
      title: "Bluetooth"
      hint: pg.powered === "yes" ? "Включён." : (pg.powered === "no" ? "Выключен: устройства не видны и не подключаются." : "Адаптера нет или bluetoothctl не отвечает (rfkill list).")
      WPill {
        label: pg.powered === "yes" ? "выключить" : "включить"
        active: pg.powered === "yes"
        onClicked: pg.run(["bt", "power", pg.powered === "yes" ? "off" : "on"])
      }
    }

    WTxt { text: "известные устройства"; font.pixelSize: 13; color: Theme.dim; topPadding: 12; bottomPadding: 4 }
    WTxt {
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      bottomPadding: 6
      text: "«Автоподключение»: устройство подключается само, когда оказывается рядом (в BlueZ это «доверенное»). «Забыть» удаляет сопряжение: потом устройство нужно заново сопрягать. Искать новые устройства: SUPER+N, Bluetooth, «поиск»."
    }
    Rectangle {
      visible: pg.renaming !== ""
      width: parent.width
      height: 44
      radius: 10
      color: Theme.surface
      border.color: nameIn.activeFocus ? Theme.bright : Theme.line
      WTxt {
        id: renLbl
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        text: "новое имя (пусто: вернуть настоящее):"
        font.pixelSize: 12
        color: Theme.dim
      }
      TextInput {
        id: nameIn
        anchors.left: renLbl.right
        anchors.leftMargin: 10
        anchors.right: saveRen.left
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        color: Theme.fg
        font.family: "JetBrains Mono"
        font.pixelSize: 13
        clip: true
        maximumLength: 64
        text: pg.renameName
        onTextChanged: pg.renameName = text
        onAccepted: { pg.run(["bt", "rename", pg.renaming, text]); pg.renaming = ""; }
        Keys.onEscapePressed: pg.renaming = ""
        onVisibleChanged: if (visible) { forceActiveFocus(); selectAll(); }
      }
      WPill {
        id: saveRen
        u: 0.85
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        label: "сохранить"
        onClicked: { pg.run(["bt", "rename", pg.renaming, nameIn.text]); pg.renaming = ""; }
      }
    }
    WTxt {
      visible: pg.loaded && pg.devs.length === 0
      font.pixelSize: 13
      color: Theme.dim
      text: "Сопряжённых устройств нет."
    }
    Repeater {
      model: pg.devs
      delegate: Item {
        required property var modelData
        width: col.width
        height: 52
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.line }
        Column {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          width: Math.max(80, parent.width - devRow.width - 16)
          spacing: 2
          WTxt { text: modelData.name; font.pixelSize: 14; width: parent.width; elide: Text.ElideRight }
          WTxt { text: modelData.connected ? "подключено" : modelData.mac; font.pixelSize: 11; color: Theme.muted; width: parent.width }
        }
        Row {
          id: devRow
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: 6
          WPill {
            u: 0.85
            label: modelData.connected ? "отключить" : "подключить"
            active: modelData.connected
            onClicked: pg.run(["bt", modelData.connected ? "disconnect" : "connect", modelData.mac])
          }
          WPill {
            u: 0.85
            label: modelData.trusted ? "авто: да" : "авто: нет"
            active: modelData.trusted
            onClicked: pg.run(["bt", "trust", modelData.mac, modelData.trusted ? "off" : "on"])
          }
          WPill {
            u: 0.85
            label: "имя"
            onClicked: { pg.renameName = modelData.name; pg.renaming = modelData.mac; }
          }
          WPill {
            u: 0.85
            label: pg.confirm === modelData.mac ? "точно забыть?" : "забыть"
            active: pg.confirm === modelData.mac
            onClicked: {
              if (pg.confirm === modelData.mac) { pg.confirm = ""; pg.run(["bt", "forget", modelData.mac]); }
              else { pg.confirm = modelData.mac; confirmTimer.restart(); }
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
