import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Саундпад (Ctrl+/, сочетание меняется в окне настроек): плитки звуков из папки ~/Sounds.
// Бросил звук в папку, открыл панель, нажал: звук уходит в виртуальный микрофон PWSP (pwsp-virtual-mic).
// Печатай, чтобы искать; стрелки двигают выбор, Enter играет, 1–9 играют первые девять (когда поиск пуст),
// Ctrl+S останавливает всё, Escape закрывает. Список и воспроизведение делает команда `sounds`,
// панель про папки и PWSP ничего не знает. Подпапки (на один уровень) показываются как подпись плитки.
Scope {
  id: sp

  property bool shown: false
  property var items: []
  property string query: ""
  property int sel: 0
  property string dir: ""
  property string state: "ok"
  property string note: ""
  property bool noteBad: false
  property var queue: []
  property var flags: ({})
  readonly property bool closeAfter: flags["sounds_close"] !== "0"
  readonly property string ff: "JetBrains Mono"
  readonly property string bin: Quickshell.env("HOME") + "/.local/bin/sounds"
  readonly property var results: {
    const q = query.trim().toLowerCase();
    if (q === "") return items;
    return items.filter(x => x.name.toLowerCase().indexOf(q) >= 0 || x.group.toLowerCase().indexOf(q) >= 0);
  }

  // «dir<TAB>папка<TAB>состояние», дальше «группа<TAB>имя<TAB>путь<TAB>бинд<TAB>громкость%»
  function parse(t) {
    const out = [];
    const lines = t.split("\n");
    // первая строка про папку, остальные про звуки (подпапка может называться и «dir»)
    const head = (lines[0] || "").split("\t");
    if (head[0] === "dir" && head.length >= 3) { sp.dir = head[1]; sp.state = head[2]; }
    lines.slice(1).forEach(line => {
      if (!line) return;
      const f = line.split("\t");
      if (f.length < 3) return;
      out.push({ group: f[0], name: f[1], path: f[2], bind: f[3] || "" });
    });
    items = out;
    if (sel >= results.length) sel = Math.max(0, results.length - 1);
  }
  // «CTRL + ALT + 1» в короткий вид «Ctrl+Alt+1» для плитки; клавиши цифрового блока приходят как code:NN
  function shortBind(b) {
    if (!b) return "";
    const sym = { slash: "/", backslash: "\\", comma: ",", period: ".", semicolon: ";", apostrophe: "'", minus: "-", equal: "=", bracketleft: "[", bracketright: "]", grave: "`", space: "Пробел" };
    const pad = { 79: "7", 80: "8", 81: "9", 83: "4", 84: "5", 85: "6", 87: "1", 88: "2", 89: "3", 90: "0" };
    return b.split(" + ").map(p => {
      if (p === "CTRL") return "Ctrl";
      if (p === "SUPER") return "Super";
      if (p === "ALT") return "Alt";
      if (p === "SHIFT") return "Shift";
      const m = /^code:(\d+)$/.exec(p);
      if (m) return pad[m[1]] ? "KP" + pad[m[1]] : "KP";
      return sym[p] || p;
    }).join("+");
  }
  function reload() { if (!lister.running) lister.running = true; }
  function go(i) {
    if (results.length === 0) return;
    sel = Math.max(0, Math.min(results.length - 1, i));
    grid.positionViewAtIndex(sel, GridView.Contain);
  }
  function play(i) {
    const it = results[i];
    if (!it) return;
    note = "▶ " + it.name;
    noteBad = false;
    queue.push(it.path);
    pump();
    if (closeAfter) shown = false;
  }
  function pump() {
    if (player.running || queue.length === 0) return;
    player.command = [bin, "play", queue.shift()];
    player.running = true;
  }
  function stopAll() {
    note = "остановлено";
    noteBad = false;
    queue = [];
    stopper.running = true;
  }
  onShownChanged: {
    if (shown) { query = ""; input.text = ""; sel = 0; note = ""; reload(); input.forceActiveFocus(); }
  }

  IpcHandler {
    target: "soundpad"
    function toggle(): void { sp.shown = !sp.shown }
    function show(): void { sp.shown = true }
    function hide(): void { sp.shown = false }
    function stop(): void { sp.stopAll() }
  }

  FileView {
    path: Quickshell.env("HOME") + "/.config/fedoraas/settings.conf"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: sp.flags = Util.parseKv(text())
    onLoadFailed: sp.flags = ({})
  }
  Process {
    id: lister
    command: [sp.bin, "list"]
    stdout: StdioCollector { onStreamFinished: sp.parse(text) }
  }
  Process {
    id: player
    stderr: StdioCollector {
      onStreamFinished: {
        const m = text.trim();
        if (m !== "") { sp.note = m.replace(/^sounds: /, ""); sp.noteBad = true; }
      }
    }
    onExited: sp.pump()
  }
  Process { id: stopper; command: [sp.bin, "stop"] }
  Process { id: opener; command: [sp.bin, "open"] }

  PanelWindow {
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    visible: sp.shown || card.opacity > 0.01
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "soundpad"
    WlrLayershell.keyboardFocus: sp.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Item {
      anchors.fill: parent

      Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.35)
        opacity: sp.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
      }
      MouseArea { anchors.fill: parent; onClicked: sp.shown = false }

      Rectangle {
        id: card
        width: Math.min(parent.width - 80, 820)
        height: 520
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * 0.14 + (sp.shown ? 0 : -26)
        radius: 26
        color: Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.93)
        border.color: Theme.line
        opacity: sp.shown ? 1 : 0
        scale: sp.shown ? 1 : 0.97
        Behavior on opacity { NumberAnimation { duration: 200 } }
        Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent }

        WTxt { x: 28; y: 20; text: "Звуки"; font.pixelSize: 24 }
        WTxt {
          anchors.right: parent.right
          anchors.rightMargin: 28
          y: 28
          width: parent.width - 220
          horizontalAlignment: Text.AlignRight
          elide: Text.ElideLeft
          font.pixelSize: 12
          color: sp.state === "ok" ? Theme.dim : Theme.bright
          text: sp.state === "no-pwsp" ? "PWSP не установлен" : (sp.state === "no-daemon" ? "демон PWSP запускается…" : sp.dir + "  ·  " + sp.items.length + " шт.")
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
            font.family: sp.ff
            font.pixelSize: 17
            clip: true
            onTextChanged: { sp.query = text; sp.sel = 0; }
            onAccepted: sp.play(sp.sel)
            Keys.onEscapePressed: sp.shown = false
            Keys.onLeftPressed: (e) => { if (text === "") sp.go(sp.sel - 1); else e.accepted = false; }
            Keys.onRightPressed: (e) => { if (text === "") sp.go(sp.sel + 1); else e.accepted = false; }
            Keys.onUpPressed: sp.go(sp.sel - grid.cols)
            Keys.onDownPressed: sp.go(sp.sel + grid.cols)
            Keys.onPressed: (e) => {
              if (e.key === Qt.Key_S && (e.modifiers & Qt.ControlModifier)) { sp.stopAll(); e.accepted = true; }
              else if (e.key === Qt.Key_Home && text === "") { sp.go(0); e.accepted = true; }
              else if (e.key === Qt.Key_End && text === "") { sp.go(sp.results.length - 1); e.accepted = true; }
              else if (text === "" && e.modifiers === Qt.NoModifier && e.key >= Qt.Key_1 && e.key <= Qt.Key_9) { sp.play(e.key - Qt.Key_1); e.accepted = true; }
            }
            WTxt {
              visible: input.text === ""
              anchors.verticalCenter: parent.verticalCenter
              text: "искать звук"
              font.pixelSize: 17
              color: Theme.muted
            }
          }
        }

        GridView {
          id: grid
          x: 20
          y: 126
          width: parent.width - 40
          height: 322
          clip: true
          cellWidth: Math.floor(width / cols)
          cellHeight: 76
          readonly property int cols: Math.max(1, Math.floor(width / 190))
          model: sp.results
          boundsBehavior: Flickable.StopAtBounds
          visible: sp.state !== "no-pwsp" && sp.results.length > 0

          delegate: Item {
            required property var modelData
            required property int index
            width: grid.cellWidth
            height: grid.cellHeight
            Rectangle {
              anchors.fill: parent
              anchors.margins: 4
              radius: 14
              color: index === sp.sel ? Theme.line : (ma.containsMouse ? Theme.surface : Theme.bg2)
              border.color: index === sp.sel ? Theme.bright : Theme.line
              border.width: index === sp.sel ? 2 : 1
              Behavior on color { ColorAnimation { duration: 120 } }
              WTxt {
                x: 14
                y: parent.height / 2 - (modelData.group !== "" ? 17 : 11)
                width: parent.width - 28 - (numBadge.visible ? 22 : 0)
                text: modelData.name
                elide: Text.ElideRight
                font.pixelSize: 15
              }
              WTxt {
                visible: modelData.group !== ""
                x: 14
                y: parent.height / 2 + 4
                width: parent.width - 28 - (modelData.bind !== "" ? 78 : 0)
                text: modelData.group
                elide: Text.ElideRight
                font.pixelSize: 11
                color: Theme.muted
              }
              WTxt {
                visible: modelData.bind !== ""
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 8
                text: sp.shortBind(modelData.bind)
                font.pixelSize: 10
                color: Theme.dim
              }
              WTxt {
                id: numBadge
                visible: sp.query === "" && index < 9
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.top: parent.top
                anchors.topMargin: 8
                text: String(index + 1)
                font.pixelSize: 11
                color: Theme.dim
              }
              MouseArea {
                id: ma
                anchors.fill: parent
                hoverEnabled: true
                onEntered: sp.sel = index
                onClicked: sp.play(index)
              }
            }
          }
        }

        // пустые состояния: нет PWSP, пустая папка, ничего не нашлось
        Column {
          x: 40
          y: 170
          width: parent.width - 80
          spacing: 12
          visible: !grid.visible
          WTxt {
            width: parent.width
            wrapMode: Text.WordWrap
            font.pixelSize: 15
            text: sp.state === "no-pwsp" ? "PWSP не установлен: из него состоит виртуальный микрофон."
              : (sp.items.length === 0 ? "В папке пока пусто. Положи сюда mp3, wav, ogg, flac, mp4 или aac, и они появятся здесь."
                 : "Ничего не нашлось.")
          }
          WTxt {
            visible: sp.state === "no-pwsp"
            width: parent.width
            wrapMode: Text.WordWrap
            font.pixelSize: 13
            color: Theme.dim
            text: "Поставить: ./install.sh --extras soundpad (или sudo dnf copr enable arabianq/pwsp && sudo dnf install pwsp)."
          }
          WPill {
            visible: sp.state !== "no-pwsp" && sp.items.length === 0
            label: "открыть папку"
            onClicked: opener.running = true
          }
        }

        Rectangle { x: 20; y: card.height - 62; width: parent.width - 40; height: 1; color: Theme.line }
        WTxt {
          x: 28
          y: card.height - 50
          width: parent.width - 220
          elide: Text.ElideRight
          font.pixelSize: 12
          color: sp.note !== "" ? (sp.noteBad ? Theme.bright : Theme.fg) : Theme.muted
          text: sp.note !== "" ? sp.note : "Enter играть · 1–9 быстро · Ctrl+S стоп · Esc закрыть · бинды на звуки и громкость: SUPER+\\ , «Звуки»"
        }
        WPill {
          anchors.right: parent.right
          anchors.rightMargin: 20
          y: card.height - 52
          u: 0.85
          label: "стоп всё"
          onClicked: sp.stopAll()
        }
      }
    }
  }
}
