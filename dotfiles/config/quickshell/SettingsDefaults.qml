import QtQuick
import Quickshell
import Quickshell.Io

// Страница «Приложения по умолчанию»: всё делает `rice-defaults`.
Flickable {
  id: pg
  property var info: ({})
  signal call(var args)
  property var rows: []
  property bool loaded: false
  property string msg: ""
  readonly property string bin: Quickshell.env("HOME") + "/.local/bin/rice-defaults"
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  function load() { if (!lister.running) lister.running = true; }
  function pick(key, id) {
    if (act.running) return;
    msg = "";
    act.command = [bin, "set", key, id];
    act.running = true;
  }
  onVisibleChanged: { if (visible) { msg = ""; load(); } }

  Process {
    id: lister
    command: [pg.bin, "list"]
    stdout: StdioCollector {
      onStreamFinished: {
        const out = [];
        let cur = null;
        text.split("\n").forEach(l => {
          const p = l.split("|");
          if (p[0] === "row" && p.length >= 5) {
            cur = { key: p[1], label: p[2], cur: p[3], curName: p.slice(4).join("|"), apps: [] };
            out.push(cur);
          } else if (p[0] === "app" && p.length >= 4 && cur && cur.key === p[1]) {
            cur.apps.push({ id: p[2], name: p.slice(3).join("|") });
          }
        });
        pg.rows = out;
        pg.loaded = true;
      }
    }
  }
  Process {
    id: act
    stdout: StdioCollector { id: actOut }
    stderr: StdioCollector { id: actErr }
    onExited: (code) => {
      const t = (code === 0 ? actOut.text : actErr.text + actOut.text).trim().split("\n");
      pg.msg = t[t.length - 1] || "";
      pg.load();
    }
  }

  Column {
    id: col
    width: parent.width
    spacing: 4

    WTxt {
      visible: !pg.loaded
      text: "читаю список программ…"
      font.pixelSize: 12
      color: Theme.muted
    }
    Repeater {
      model: pg.rows
      Column {
        id: row
        required property var modelData
        width: col.width
        spacing: 6
        WTxt { text: row.modelData.label; font.pixelSize: 14; color: Theme.fg; topPadding: 10 }
        WTxt {
          visible: row.modelData.apps.length === 0
          width: parent.width
          wrapMode: Text.WordWrap
          font.pixelSize: 11
          color: Theme.muted
          text: "Подходящих программ в меню не нашёл."
        }
        Flow {
          x: 0
          width: parent.width
          spacing: 6
          Repeater {
            model: row.modelData.apps
            WPill {
              required property var modelData
              label: modelData.name
              active: modelData.id === row.modelData.cur
              onClicked: pg.pick(row.modelData.key, modelData.id)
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
      topPadding: 10
      text: pg.msg
    }
    WTxt {
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      topPadding: 12
      text: "Выбор пишется в ~/.config/mimeapps.list, на Fedora KDE он общий с Plasma."
    }
    Item { width: 1; height: 8 }
  }
}
