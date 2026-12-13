import QtQuick
import Quickshell
import Quickshell.Io

// Страница «Автозапуск»: какие программы стартуют при входе в Hyprland. Программы берутся из меню приложений (файлы .desktop);
// у каждой есть выключатель, задержка и (для Steam, Discord и Telegram) запуск свёрнутым в трей. Работает через `autostart …`,
// список хранится в ~/.config/fedoraas/autostart.conf. Запуск при входе делает `rice up` один раз за сеанс Hyprland.
Flickable {
  id: pg
  property var info: ({})
  signal call(var args)
  property var items: []
  property var apps: []
  property bool loaded: false
  property bool picking: false
  property string filter: ""
  property string msg: ""
  property var queue: []
  readonly property string bin: Quickshell.env("HOME") + "/.local/bin/autostart"
  readonly property var delays: [0, 3, 5, 10, 20, 30, 60]
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  function load() { if (!lister.running) lister.running = true; }
  function run(args) { queue.push(args); pump(); }
  function pump() {
    if (act.running || queue.length === 0) return;
    act.command = [bin].concat(queue.shift());
    act.running = true;
  }
  // следующая задержка по кругу: 0, 3, 5, 10, 20, 30, 60 секунд
  function nextDelay(d) {
    for (let i = 0; i < delays.length; i++) if (delays[i] > d) return delays[i];
    return 0;
  }
  function delayLabel(d) { return d === 0 ? "без задержки" : "задержка " + d + " с"; }
  // программы, которых ещё нет в списке автозапуска, по строке поиска
  function filtered() {
    const f = filter.trim().toLowerCase();
    const have = {};
    items.forEach(i => { have[i.id] = true; });
    return apps.filter(a => !have[a.id] && (f === "" || a.name.toLowerCase().indexOf(f) >= 0));
  }
  function openPicker() {
    filter = "";
    picking = true;
    if (!appLister.running) appLister.running = true;
  }
  onVisibleChanged: { if (visible) { msg = ""; load(); } else { picking = false; } }

  Process {
    id: lister
    command: [pg.bin, "list"]
    stdout: StdioCollector {
      onStreamFinished: {
        const out = [];
        text.split("\n").forEach(l => {
          const p = l.split("|");
          if (p.length >= 7 && p[0]) out.push({
            id: p[0], on: p[1] === "on", delay: parseInt(p[2]) || 0, quiet: p[3] === "on",
            known: p[4] === "yes", present: p[5] === "yes", name: p.slice(6).join("|")
          });
        });
        pg.items = out;
        pg.loaded = true;
      }
    }
  }
  Process {
    id: appLister
    command: [pg.bin, "apps"]
    stdout: StdioCollector {
      onStreamFinished: {
        const out = [];
        text.split("\n").forEach(l => {
          const p = l.split("|");
          if (p.length >= 2 && p[0]) out.push({ id: p[0], name: p.slice(1).join("|") });
        });
        pg.apps = out;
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

    WTxt { text: "запускать при входе"; font.pixelSize: 13; color: Theme.dim; bottomPadding: 4 }
    WTxt {
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      bottomPadding: 6
      text: "Программы стартуют один раз при входе в Hyprland, после панели. «Задержка» откладывает запуск (например, Discord через 10 с, чтобы не тормозить вход). «Свёрнутым» запускает Steam, Discord и Telegram сразу в трей, без окна. Галочки «запускать при входе» внутри самих Steam, Discord и Telegram в Hyprland не работают: они пишут в ~/.config/autostart, а его Hyprland не читает, поэтому нужные программы добавляй здесь."
    }
    WTxt {
      visible: pg.loaded && pg.items.length === 0
      font.pixelSize: 13
      color: Theme.dim
      text: "Пока ничего не добавлено."
    }
    Repeater {
      model: pg.items
      delegate: Item {
        required property var modelData
        width: col.width
        height: 56
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.line }
        Column {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          width: Math.max(80, parent.width - rowCtl.width - 16)
          spacing: 2
          WTxt {
            text: modelData.name
            font.pixelSize: 14
            width: parent.width
            elide: Text.ElideRight
            color: modelData.present ? Theme.fg : Theme.muted
          }
          WTxt {
            text: modelData.present ? modelData.id : "программа удалена или не найдена, при входе пропускается"
            font.pixelSize: 11
            color: Theme.muted
            width: parent.width
            elide: Text.ElideRight
          }
        }
        Row {
          id: rowCtl
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: 6
          WPill {
            u: 0.85
            label: modelData.on ? "включено" : "выключено"
            active: modelData.on
            onClicked: pg.run([modelData.on ? "off" : "on", modelData.id])
          }
          WPill {
            u: 0.85
            label: pg.delayLabel(modelData.delay)
            onClicked: pg.run(["delay", modelData.id, String(pg.nextDelay(modelData.delay))])
          }
          WPill {
            visible: modelData.known
            u: 0.85
            label: modelData.quiet ? "свёрнутым: да" : "свёрнутым: нет"
            active: modelData.quiet
            onClicked: pg.run(["quiet", modelData.id, modelData.quiet ? "off" : "on"])
          }
          WPill {
            u: 0.85
            label: "убрать"
            onClicked: pg.run(["remove", modelData.id])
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
    WPill {
      label: pg.picking ? "закрыть список" : "+ добавить программу"
      active: pg.picking
      onClicked: { if (pg.picking) pg.picking = false; else pg.openPicker(); }
    }

    // выбор программы: поиск по названию, клик добавляет
    Column {
      visible: pg.picking
      width: parent.width
      spacing: 4
      topPadding: 8

      Rectangle {
        width: parent.width
        height: 38
        radius: 12
        color: Theme.surface
        border.color: Theme.line
        TextInput {
          id: searchIn
          anchors.fill: parent
          anchors.leftMargin: 12
          anchors.rightMargin: 12
          verticalAlignment: TextInput.AlignVCenter
          color: Theme.fg
          font.family: "JetBrains Mono"
          font.pixelSize: 13
          clip: true
          onTextChanged: pg.filter = text
          Keys.onEscapePressed: (event) => { pg.picking = false; event.accepted = true; }
          onVisibleChanged: { if (visible) { text = ""; forceActiveFocus(); } }
        }
        WTxt {
          anchors.left: parent.left
          anchors.leftMargin: 12
          anchors.verticalCenter: parent.verticalCenter
          visible: searchIn.text === ""
          text: "название программы…"
          font.pixelSize: 13
          color: Theme.muted
        }
      }
      Repeater {
        model: pg.filtered().slice(0, 10)
        delegate: Item {
          required property var modelData
          width: col.width
          height: 36
          Rectangle { anchors.fill: parent; radius: 10; color: Theme.line; opacity: addMa.containsMouse ? 0.7 : 0 }
          WTxt {
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            text: modelData.name
            font.pixelSize: 13
            elide: Text.ElideRight
          }
          MouseArea {
            id: addMa
            anchors.fill: parent
            hoverEnabled: true
            onClicked: { pg.run(["add", modelData.id]); pg.picking = false; }
          }
        }
      }
      WTxt {
        visible: pg.filtered().length === 0
        font.pixelSize: 12
        color: Theme.dim
        text: pg.apps.length === 0 ? "список программ загружается или пуст" : "ничего не нашлось"
      }
      WTxt {
        visible: pg.filtered().length > 10
        font.pixelSize: 11
        color: Theme.muted
        text: "показаны первые 10 из " + pg.filtered().length + ", уточни поиск"
      }
    }
  }
}
