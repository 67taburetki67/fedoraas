import QtQuick
import Quickshell
import Quickshell.Io

// Страница «Здоровье»: место на диске, температуры, драйвер NVIDIA после обновления ядра, нужна ли перезагрузка, упавшие службы,
// износ батареи, службы райса. Данные даёт `rice-health status` (только чтение, права root не нужны), обновляется раз в 10 секунд,
// пока страница открыта. Кнопки: проверка обновлений Fedora (`rice-health updates`, нужна сеть) и проверка самого райса (`rice-check`).
Flickable {
  id: pg
  property var info: ({})
  signal call(var args)
  property var lines: []
  property bool loaded: false
  property string updMsg: ""
  property bool updBusy: false
  property var checkLines: []
  property string checkSum: ""
  property bool checkBusy: false
  property bool repBusy: false
  property string repMsg: ""
  readonly property string home: Quickshell.env("HOME") + "/.local/bin/"
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  function load() { if (!status.running) status.running = true; }
  function mark(st) { return st === "bad" ? "✖" : (st === "warn" ? "▲" : "●"); }
  onVisibleChanged: { if (visible) load(); }

  Timer { interval: 10000; repeat: true; running: pg.visible; onTriggered: pg.load() }

  Process {
    id: status
    command: [pg.home + "rice-health", "status"]
    stdout: StdioCollector {
      onStreamFinished: {
        const out = [];
        text.split("\n").forEach(l => {
          if (l.startsWith("== ")) { out.push({ head: true, text: l.slice(3) }); return; }
          const p = l.split("|");
          if (p.length >= 3) out.push({ head: false, state: p[0], label: p[1], text: p.slice(2).join("|") });
        });
        pg.lines = out;
        pg.loaded = true;
      }
    }
  }
  Process {
    id: upd
    command: [pg.home + "rice-health", "updates"]
    stdout: StdioCollector { id: updOut }
    stderr: StdioCollector { id: updErr }
    onExited: (code) => {
      pg.updBusy = false;
      pg.updMsg = ((code === 0 ? updOut.text : updErr.text + updOut.text).trim().split("\n")[0]) || "нет ответа";
    }
  }
  Process {
    id: chk
    command: [pg.home + "rice-check"]
    stdout: StdioCollector {
      onStreamFinished: {
        let ok = 0, warn = 0, bad = 0;
        const rest = [];
        text.split("\n").forEach(l => {
          if (l.indexOf("[ ok ]") === 0 || l.indexOf(" [ ok ]") === 0) ok++;
          else if (l.indexOf("[warn]") >= 0) { warn++; rest.push(l.trim()); }
          else if (l.indexOf("[FAIL]") >= 0) { bad++; rest.push(l.trim()); }
        });
        pg.checkLines = rest.slice(0, 14);
        pg.checkSum = "проверок пройдено: " + ok + ", предупреждений: " + warn + ", ошибок: " + bad;
      }
    }
    onExited: pg.checkBusy = false
  }
  // отчёт для разбора бага: файл ~/rice-report.txt и копия в буфере обмена
  Process {
    id: rep
    command: [pg.home + "rice-report", "--copy"]
    stdout: StdioCollector { id: repOut }
    stderr: StdioCollector { id: repErr }
    onExited: (code) => {
      pg.repBusy = false;
      const t = (repOut.text + repErr.text).trim().split("\n");
      pg.repMsg = code === 0 ? (t[t.length - 1] || "отчёт готов") : (t[t.length - 1] || "отчёт не собрался");
    }
  }

  Column {
    id: col
    width: parent.width
    spacing: 0

    WTxt { text: "что с системой прямо сейчас"; font.pixelSize: 13; color: Theme.dim; bottomPadding: 6 }
    WTxt {
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      bottomPadding: 6
      text: "● в порядке  ▲ обрати внимание  ✖ надо исправить. Страница только смотрит и ничего не меняет. Видеокарту NVIDIA ради температуры не бужу: пока она спит, цифры нет."
    }
    WTxt { visible: !pg.loaded; text: "считываю…"; color: Theme.muted; font.pixelSize: 13 }
    Repeater {
      model: pg.lines
      delegate: Item {
        required property var modelData
        width: col.width
        height: modelData.head ? 34 : Math.max(28, val.implicitHeight + 8)
        WTxt {
          visible: modelData.head
          anchors.bottom: parent.bottom
          anchors.bottomMargin: 4
          text: modelData.head ? modelData.text : ""
          font.pixelSize: 12
          color: Theme.dim
        }
        Rectangle { visible: modelData.head; anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.line }
        WTxt {
          visible: !modelData.head
          x: 2
          anchors.verticalCenter: parent.verticalCenter
          text: modelData.head ? "" : pg.mark(modelData.state)
          font.pixelSize: 12
          color: modelData.head || modelData.state === "ok" || modelData.state === "info" ? Theme.muted : Theme.bright
        }
        WTxt {
          visible: !modelData.head
          x: 24
          width: 190
          anchors.verticalCenter: parent.verticalCenter
          text: modelData.head ? "" : modelData.label
          font.pixelSize: 13
          color: Theme.dim
          elide: Text.ElideRight
        }
        WTxt {
          id: val
          visible: !modelData.head
          x: 222
          width: parent.width - 222
          anchors.verticalCenter: parent.verticalCenter
          text: modelData.head ? "" : modelData.text
          font.pixelSize: 13
          wrapMode: Text.WordWrap
          color: !modelData.head && (modelData.state === "warn" || modelData.state === "bad") ? Theme.bright : Theme.fg
        }
      }
    }

    Item { width: 1; height: 14 }
    Flow {
      width: parent.width
      spacing: 8
      WPill { label: "обновить"; onClicked: pg.load() }
      WPill {
        label: pg.updBusy ? "проверяю обновления…" : "проверить обновления системы"
        active: pg.updBusy
        onClicked: { if (!pg.updBusy) { pg.updBusy = true; pg.updMsg = ""; upd.running = true; } }
      }
      WPill {
        label: pg.checkBusy ? "проверяю райс…" : "проверить райс"
        active: pg.checkBusy
        onClicked: { if (!pg.checkBusy) { pg.checkBusy = true; pg.checkSum = ""; pg.checkLines = []; chk.running = true; } }
      }
      WPill {
        label: pg.repBusy ? "собираю отчёт…" : "отчёт для разбора бага"
        active: pg.repBusy
        onClicked: { if (!pg.repBusy) { pg.repBusy = true; pg.repMsg = ""; rep.running = true; } }
      }
    }
    WTxt {
      visible: pg.updMsg !== ""
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 12
      color: Theme.bright
      topPadding: 8
      text: pg.updMsg
    }
    WTxt {
      visible: pg.repMsg !== ""
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 12
      color: Theme.bright
      topPadding: 8
      text: pg.repMsg
    }
    WTxt {
      visible: pg.checkSum !== ""
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 12
      color: Theme.bright
      topPadding: 8
      text: pg.checkSum
    }
    Repeater {
      model: pg.checkLines
      WTxt {
        required property var modelData
        width: col.width
        wrapMode: Text.WordWrap
        font.pixelSize: 11
        color: Theme.dim
        text: modelData
      }
    }
  }
}
