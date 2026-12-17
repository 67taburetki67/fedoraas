import QtQuick
import Quickshell
import Quickshell.Io

// Страница «Мониторы»: разрешение и частота, масштаб, поворот, адаптивная синхронизация (VRR), положение экранов друг
// относительно друга, дублирование, выключение экрана. Всё делает `rice-monitors` (список из `hyprctl monitors`, выбор хранится в
// settings.conf и попадает в hl.monitor). Любая смена идёт с откатом: 15 секунд на «оставить», иначе прежнее возвращается само
// (откат делает фоновый процесс, поэтому он сработает, даже если экран погас и нажать нечем).
Flickable {
  id: pg
  property var info: ({})
  signal call(var args)
  property var mons: []
  property bool loaded: false
  property string err: ""
  property string msg: ""
  property int pending: 0
  property var queue: []
  readonly property string bin: Quickshell.env("HOME") + "/.local/bin/rice-monitors"
  readonly property string recAudio: info.rec_audio || "system"
  readonly property var recChoices: [
    { v: "none", name: "без звука" }, { v: "system", name: "что играет" },
    { v: "mic", name: "микрофон" }, { v: "both", name: "и то и другое" }
  ]
  readonly property var rotations: [
    { v: "0", name: "0°" }, { v: "1", name: "90°" }, { v: "2", name: "180°" }, { v: "3", name: "270°" }
  ]
  readonly property var vrrModes: [
    { v: "0", name: "выключена" }, { v: "1", name: "включена" }, { v: "2", name: "только в играх" }
  ]
  readonly property var sides: [
    { id: "right-of", name: "справа от" }, { id: "left-of", name: "слева от" },
    { id: "above", name: "сверху от" }, { id: "below", name: "снизу от" }
  ]
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  readonly property int enabledCount: mons.filter(m => m.enabled).length
  readonly property bool anySaved: mons.some(m => Object.keys(m.saved || {}).length > 0)

  function load() { if (!lister.running) lister.running = true; }
  function run(args) { queue.push(args); pump(); }
  function pump() {
    if (act.running || queue.length === 0) return;
    const a = queue.shift();
    act.args = a;
    act.command = [bin].concat(a);
    act.running = true;
  }
  function setf(name, kv) { run(["set", name].concat(kv)); }
  function fmtRate(r) { return String(Math.round(parseFloat(r) * 100) / 100); }
  function fmtScale(s) { return Math.round(parseFloat(s) * 100) + " %"; }
  function modeOf(m, res) {
    for (let i = 0; i < m.modes.length; i++) if (m.modes[i].res === res) return m.modes[i];
    return null;
  }
  // при смене разрешения частота остаётся прежней, если экран её умеет на новом разрешении, иначе берётся самая высокая
  function rateFor(m, res) {
    const md = modeOf(m, res);
    if (!md || md.rates.length === 0) return "";
    return md.rates.indexOf(m.rate) >= 0 ? m.rate : md.rates[0];
  }
  function logical(m) {
    const p = String(m.res).split("x");
    let w = parseInt(p[0]), h = parseInt(p[1]);
    if (m.rotate % 2 === 1) { const t = w; w = h; h = t; }
    const s = parseFloat(m.scale) || 1;
    return { w: w / s, h: h / s };
  }
  // как экран m стоит относительно экрана o: right-of, left-of, above, below или ""
  function relOf(m, o) {
    const lm = logical(m), lo = logical(o);
    if (m.y === o.y && m.x === o.x + Math.round(lo.w)) return "right-of";
    if (m.y === o.y && m.x === o.x - Math.round(lm.w)) return "left-of";
    if (m.x === o.x && m.y === o.y - Math.round(lm.h)) return "above";
    if (m.x === o.x && m.y === o.y + Math.round(lo.h)) return "below";
    return "";
  }

  onVisibleChanged: { if (visible) { msg = ""; load(); } }

  Timer { id: relistT; interval: 1300; onTriggered: pg.load() }
  Timer {
    interval: 1000
    repeat: true
    running: pg.pending > 0
    onTriggered: {
      pg.pending = pg.pending - 1;
      if (pg.pending <= 0) { pg.msg = "время вышло: прежние настройки возвращены"; relistT.restart(); }
    }
  }

  Process {
    id: lister
    command: [pg.bin, "list"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const d = JSON.parse(text);
          pg.err = d.ok ? "" : (d.error || "нет ответа");
          pg.mons = d.ok ? d.monitors : [];
          // сервер знает точно, сколько осталось до отката
          if (d.ok) pg.pending = d.pending || 0;
        } catch (e) {
          pg.err = "не разобрал ответ rice-monitors";
          pg.mons = [];
        }
        pg.loaded = true;
      }
    }
  }
  Process {
    id: act
    property var args: []
    stdout: StdioCollector { id: actOut }
    stderr: StdioCollector { id: actErr }
    onExited: (code) => {
      const first = (code === 0 ? actOut.text : actErr.text).trim().split("\n")[0];
      if (code !== 0) pg.msg = first || ("ошибка (код " + code + ")");
      else if (args[0] === "keep") { pg.pending = 0; pg.msg = "оставлено"; }
      else if (args[0] === "revert") { pg.pending = 0; pg.msg = "прежние настройки возвращены"; }
      else {
        const m = /^ok (\d+)/.exec(first);
        if (m) { pg.pending = parseInt(m[1]); pg.msg = ""; }
      }
      relistT.restart();
      pg.pump();
    }
  }

  Column {
    id: col
    width: parent.width
    spacing: 4

    Rectangle {
      visible: pg.pending > 0
      width: parent.width
      height: 56
      radius: 12
      color: Theme.surface
      border.color: Theme.bright
      WTxt {
        anchors.left: parent.left
        anchors.leftMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        text: "Оставить эти настройки? Прежние вернутся через " + pg.pending + " с."
        font.pixelSize: 13
        color: Theme.bright
      }
      Row {
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8
        WPill { label: "оставить"; active: true; onClicked: pg.run(["keep"]) }
        WPill { label: "вернуть сейчас"; onClicked: pg.run(["revert"]) }
      }
    }

    WTxt { text: "экраны"; font.pixelSize: 13; color: Theme.dim; bottomPadding: 4; topPadding: pg.pending > 0 ? 8 : 0 }
    WTxt {
      visible: pg.err !== ""
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 12
      color: Theme.muted
      text: pg.err
    }
    WTxt {
      visible: pg.err === "" && pg.loaded && pg.mons.length === 0
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 12
      color: Theme.muted
      text: "Экранов не видно."
    }

    Repeater {
      model: pg.mons
      Column {
        id: card
        required property var modelData
        readonly property var mo: modelData
        readonly property var curMode: pg.modeOf(mo, mo.res)
        readonly property var others: pg.mons.filter(x => x.name !== mo.name && x.enabled)
        width: col.width
        spacing: 2

        SettingsRow {
          title: card.mo.name
          hint: card.mo.desc + (card.mo.enabled ? "  ·  " + card.mo.res + " @ " + pg.fmtRate(card.mo.rate) + " Гц, масштаб " + pg.fmtScale(card.mo.scale) : "  ·  выключен")
          WPill {
            label: card.mo.enabled ? "включён" : "выключен"
            active: card.mo.enabled
            onClicked: pg.setf(card.mo.name, ["on=" + (card.mo.enabled ? "0" : "1")])
          }
        }
        WTxt {
          visible: card.mo.userlua === true
          width: parent.width
          wrapMode: Text.WordWrap
          font.pixelSize: 11
          color: Theme.bright
          text: "В ~/.config/hypr/user.lua есть своя строка hl.monitor для этого экрана: она сильнее настроек. Правь её там или удали, тогда экран подчинится этой странице."
        }

        Column {
          width: parent.width
          spacing: 2
          enabled: card.mo.userlua !== true
          opacity: card.mo.userlua === true ? 0.4 : 1
          visible: card.mo.enabled

          WTxt { text: "разрешение"; font.pixelSize: 12; color: Theme.dim; topPadding: 6 }
          Flow {
            width: parent.width
            spacing: 6
            Repeater {
              model: card.mo.modes
              WPill {
                u: 0.9
                label: modelData.res + (index === 0 ? "  ★" : "")
                active: card.mo.res === modelData.res
                onClicked: pg.setf(card.mo.name, ["mode=" + modelData.res + "@" + pg.rateFor(card.mo, modelData.res)])
              }
            }
          }
          WTxt { text: "частота, Гц"; font.pixelSize: 12; color: Theme.dim; topPadding: 6; visible: card.curMode !== null }
          Flow {
            width: parent.width
            spacing: 6
            visible: card.curMode !== null
            Repeater {
              model: card.curMode ? card.curMode.rates : []
              WPill {
                u: 0.9
                label: pg.fmtRate(modelData)
                active: card.mo.rate === modelData
                onClicked: pg.setf(card.mo.name, ["mode=" + card.mo.res + "@" + modelData])
              }
            }
          }
          WTxt { text: "масштаб"; font.pixelSize: 12; color: Theme.dim; topPadding: 6 }
          Flow {
            width: parent.width
            spacing: 6
            WPill {
              u: 0.9
              label: "авто"
              active: (card.mo.saved || {}).scale === "auto"
              onClicked: pg.setf(card.mo.name, ["scale=auto"])
            }
            Repeater {
              model: card.curMode ? card.curMode.scales : ["1"]
              WPill {
                u: 0.9
                label: pg.fmtScale(modelData)
                active: (card.mo.saved || {}).scale !== "auto" && Math.abs(parseFloat(card.mo.scale) - parseFloat(modelData)) < 0.01
                onClicked: pg.setf(card.mo.name, ["scale=" + modelData])
              }
            }
          }
          WTxt { text: "поворот"; font.pixelSize: 12; color: Theme.dim; topPadding: 6 }
          Flow {
            width: parent.width
            spacing: 6
            Repeater {
              model: pg.rotations
              WPill {
                u: 0.9
                label: modelData.name
                active: String(card.mo.rotate) === modelData.v
                onClicked: pg.setf(card.mo.name, ["rotate=" + modelData.v])
              }
            }
          }
          WTxt { text: "адаптивная синхронизация (VRR)"; font.pixelSize: 12; color: Theme.dim; topPadding: 6 }
          Flow {
            width: parent.width
            spacing: 6
            Repeater {
              model: pg.vrrModes
              WPill {
                u: 0.9
                label: modelData.name
                active: String(card.mo.vrr) === modelData.v
                onClicked: pg.setf(card.mo.name, ["vrr=" + modelData.v])
              }
            }
          }
          WTxt {
            width: parent.width
            wrapMode: Text.WordWrap
            font.pixelSize: 11
            color: Theme.muted
            text: "Убирает разрывы картинки в играх, если экран это умеет. Если на гибридной графике появились мерцание или артефакты, верни «выключена»."
          }

          Repeater {
            model: card.others
            Column {
              id: oc
              required property var modelData
              width: col.width
              spacing: 2
              WTxt { text: "положение относительно " + oc.modelData.name; font.pixelSize: 12; color: Theme.dim; topPadding: 6 }
              Flow {
                width: parent.width
                spacing: 6
                Repeater {
                  model: pg.sides
                  WPill {
                    u: 0.9
                    label: modelData.name + " " + oc.modelData.name
                    active: card.mo.mirror === "" && pg.relOf(card.mo, oc.modelData) === modelData.id
                    onClicked: pg.setf(card.mo.name, ["mirror=none", "pos=" + modelData.id + ":" + oc.modelData.name])
                  }
                }
                WPill {
                  u: 0.9
                  label: "дублировать " + oc.modelData.name
                  active: card.mo.mirror === oc.modelData.name
                  onClicked: pg.setf(card.mo.name, ["mirror=" + oc.modelData.name])
                }
              }
            }
          }
          WPill {
            visible: card.mo.mirror !== ""
            u: 0.9
            label: "не дублировать"
            onClicked: pg.setf(card.mo.name, ["mirror=none"])
          }
          WPill {
            visible: Object.keys(card.mo.saved || {}).length > 0
            u: 0.9
            label: "вернуть умолчание для " + card.mo.name
            onClicked: pg.run(["reset", card.mo.name])
          }
          Item { width: 1; height: 8 }
        }
      }
    }

    WTxt {
      visible: pg.msg !== ""
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 12
      color: Theme.bright
      topPadding: 6
      text: pg.msg
    }
    WTxt { text: "запись экрана"; font.pixelSize: 13; color: Theme.dim; topPadding: 16; bottomPadding: 4 }
    SettingsRow {
      title: "Звук в записи"
      hint: "Запись: SUPER+ALT+R (область) и SUPER+ALT+SHIFT+R (весь экран), ещё раз то же сочетание останавливает. Ролики лежат в ~/Videos/Recordings. Нужен пакет wf-recorder (rice deps)."
    }
    Flow {
      x: 16
      width: parent.width - 16
      spacing: 6
      bottomPadding: 8
      Repeater {
        model: pg.recChoices
        WPill {
          u: 0.9
          label: modelData.name
          active: pg.recAudio === modelData.v
          onClicked: pg.call(["set", "rec_audio", modelData.v])
        }
      }
    }
    WTxt {
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      topPadding: 10
      text: "★ рекомендуемое разрешение экрана. Любая смена идёт с откатом: 15 секунд на «оставить», иначе возвращается прежнее. Выбор сохраняется после перезагрузки. Единственный включённый экран выключить нельзя. Выключенный экран возвращается кнопкой «включён» на его строке."
    }
    WPill {
      visible: pg.anySaved
      label: "вернуть умолчания всем экранам"
      onClicked: pg.run(["reset"])
    }
  }
}
