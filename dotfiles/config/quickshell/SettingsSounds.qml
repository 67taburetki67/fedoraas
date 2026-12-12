import QtQuick
import Quickshell
import Quickshell.Io

// Страница «Звуки»: саундпад (панель на Ctrl+/ по умолчанию). Сочетание записывается нажатием: «изменить», потом
// нажми нужные клавиши на английской раскладке. Всё остальное делает `rice-settings set sounds_*`, панель читает файл сама.
Flickable {
  id: pg
  property var info: ({})
  property bool capturing: false
  property string capFor: ""
  property string capMsg: ""
  property string padState: ""
  signal call(var args)
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  readonly property bool closeOn: info.sounds_close !== "0"
  readonly property bool overlapOn: info.sounds_overlap === "1"

  // «CTRL + slash» в привычный вид «Ctrl + /»
  function pretty(b) {
    if (!b) return "нет";
    const sym = { slash: "/", backslash: "\\", comma: ",", period: ".", semicolon: ";", apostrophe: "'", minus: "-", equal: "=", bracketleft: "[", bracketright: "]", grave: "`", space: "Пробел" };
    return b.split(" + ").map(p => {
      if (p === "CTRL") return "Ctrl";
      if (p === "SUPER") return "Super";
      if (p === "ALT") return "Alt";
      if (p === "SHIFT") return "Shift";
      return sym[p] || p;
    }).join(" + ");
  }
  // клавиша события в имя Hyprland; пусто, если такой не знаем (например, русская буква)
  function keyName(k) {
    if ((k >= Qt.Key_A && k <= Qt.Key_Z) || (k >= Qt.Key_0 && k <= Qt.Key_9)) return String.fromCharCode(k);
    if (k >= Qt.Key_F1 && k <= Qt.Key_F12) return "F" + (k - Qt.Key_F1 + 1);
    const m = {};
    m[Qt.Key_Slash] = "slash"; m[Qt.Key_Question] = "slash";
    m[Qt.Key_Backslash] = "backslash"; m[Qt.Key_Bar] = "backslash";
    m[Qt.Key_Comma] = "comma"; m[Qt.Key_Less] = "comma";
    m[Qt.Key_Period] = "period"; m[Qt.Key_Greater] = "period";
    m[Qt.Key_Semicolon] = "semicolon"; m[Qt.Key_Colon] = "semicolon";
    m[Qt.Key_Apostrophe] = "apostrophe"; m[Qt.Key_QuoteDbl] = "apostrophe";
    m[Qt.Key_Minus] = "minus"; m[Qt.Key_Underscore] = "minus";
    m[Qt.Key_Equal] = "equal"; m[Qt.Key_Plus] = "equal";
    m[Qt.Key_BracketLeft] = "bracketleft"; m[Qt.Key_BraceLeft] = "bracketleft";
    m[Qt.Key_BracketRight] = "bracketright"; m[Qt.Key_BraceRight] = "bracketright";
    m[Qt.Key_QuoteLeft] = "grave"; m[Qt.Key_AsciiTilde] = "grave";
    m[Qt.Key_Exclam] = "1"; m[Qt.Key_At] = "2"; m[Qt.Key_NumberSign] = "3"; m[Qt.Key_Dollar] = "4"; m[Qt.Key_Percent] = "5";
    m[Qt.Key_AsciiCircum] = "6"; m[Qt.Key_Ampersand] = "7"; m[Qt.Key_Asterisk] = "8"; m[Qt.Key_ParenLeft] = "9"; m[Qt.Key_ParenRight] = "0";
    m[Qt.Key_Space] = "space"; m[Qt.Key_Left] = "left"; m[Qt.Key_Right] = "right"; m[Qt.Key_Up] = "up"; m[Qt.Key_Down] = "down";
    m[Qt.Key_Home] = "Home"; m[Qt.Key_End] = "End"; m[Qt.Key_Insert] = "Insert"; m[Qt.Key_Delete] = "Delete"; m[Qt.Key_Print] = "Print";
    return m[k] || "";
  }
  function isModifier(k) {
    return k === Qt.Key_Control || k === Qt.Key_Shift || k === Qt.Key_Alt || k === Qt.Key_Meta || k === Qt.Key_Super_L || k === Qt.Key_Super_R || k === Qt.Key_AltGr || k === Qt.Key_CapsLock;
  }
  function startCapture(key) {
    capFor = key;
    capMsg = "";
    capturing = true;
    cap.forceActiveFocus();
  }
  function stopCapture() { capturing = false; capFor = ""; }
  function onCapKey(e) {
    // записи нет: клавиши не наши (иначе Esc больше не закрывал бы окно настроек)
    if (!capturing) { e.accepted = false; return; }
    e.accepted = true;
    if (e.key === Qt.Key_Escape) { stopCapture(); return; }
    if (isModifier(e.key)) return;
    const name = keyName(e.key);
    if (name === "") { capMsg = "Эту клавишу назвать не получилось: переключи раскладку на английскую и нажми ещё раз."; return; }
    const mods = [];
    if (e.modifiers & Qt.MetaModifier) mods.push("SUPER");
    if (e.modifiers & Qt.ControlModifier) mods.push("CTRL");
    if (e.modifiers & Qt.AltModifier) mods.push("ALT");
    if (e.modifiers & Qt.ShiftModifier) mods.push("SHIFT");
    const isF = /^F([1-9]|1[0-2])$/.test(name);
    if (mods.length === 0 && !isF) { capMsg = "Нужна хотя бы одна из клавиш Ctrl, Alt, Shift, Super (без них можно только F1–F12)."; return; }
    const key = capFor;
    stopCapture();
    pg.call(["set", key, mods.concat([name]).join(" + ")]);
  }
  onVisibleChanged: {
    if (visible) { status.running = true; } else { stopCapture(); }
  }
  onInfoChanged: { if (!folder.activeFocus) folder.text = info.sounds_dir || ""; }

  Process {
    id: status
    command: [Quickshell.env("HOME") + "/.local/bin/sounds", "status"]
    stdout: StdioCollector { onStreamFinished: pg.padState = text.trim() }
  }
  Process { id: opener; command: [Quickshell.env("HOME") + "/.local/bin/sounds", "open"] }

  // ловит клавиши, пока записывается сочетание
  Item {
    id: cap
    Keys.onPressed: (e) => pg.onCapKey(e)
  }

  Column {
    id: col
    width: parent.width
    spacing: 4

    WTxt { text: "бросил звук в папку и пользуйся"; font.pixelSize: 13; color: Theme.dim; bottomPadding: 4 }
    SettingsRow {
      title: "Состояние"
      hint: pg.padState === "ok" ? "PWSP работает. В Discord и играх выбери микрофоном pwsp-virtual-mic."
        : (pg.padState === "no-daemon" ? "PWSP стоит, но демон не запущен: он запустится при первом звуке (или systemctl --user enable --now pwsp-daemon)."
           : (pg.padState === "no-pwsp" ? "PWSP не установлен: ./install.sh --extras soundpad или sudo dnf copr enable arabianq/pwsp && sudo dnf install pwsp." : "проверяю…"))
      WPill { label: "проверить"; onClicked: status.running = true }
    }

    WTxt { text: "клавиши"; font.pixelSize: 13; color: Theme.dim; topPadding: 12; bottomPadding: 4 }
    SettingsRow {
      title: "Открыть панель звуков"
      hint: pg.capturing && pg.capFor === "sounds_bind" ? "Нажми сочетание (Esc отменяет)…"
        : (pg.capMsg !== "" && pg.capFor === "sounds_bind" ? pg.capMsg : "Сейчас: " + pg.pretty(pg.info.sounds_bind))
      WPill {
        label: pg.capturing && pg.capFor === "sounds_bind" ? "жду клавиши…" : "изменить"
        active: pg.capturing && pg.capFor === "sounds_bind"
        onClicked: pg.startCapture("sounds_bind")
      }
      WPill { label: "по умолчанию"; onClicked: pg.call(["unset", "sounds_bind"]) }
    }
    SettingsRow {
      title: "Остановить все звуки"
      hint: pg.capturing && pg.capFor === "sounds_stop_bind" ? "Нажми сочетание (Esc отменяет)…"
        : "Сейчас: " + pg.pretty(pg.info.sounds_stop_bind) + ". Остановить можно и в панели: кнопка или Ctrl+S."
      WPill {
        label: pg.capturing && pg.capFor === "sounds_stop_bind" ? "жду клавиши…" : "задать"
        active: pg.capturing && pg.capFor === "sounds_stop_bind"
        onClicked: pg.startCapture("sounds_stop_bind")
      }
      WPill { label: "убрать"; onClicked: pg.call(["set", "sounds_stop_bind", ""]) }
    }
    WTxt {
      visible: pg.capMsg !== "" && pg.capFor === "sounds_stop_bind"
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.bright
      text: pg.capMsg
    }

    WTxt { text: "папка и поведение"; font.pixelSize: 13; color: Theme.dim; topPadding: 12; bottomPadding: 4 }
    SettingsRow {
      title: "Папка со звуками"
      hint: "mp3, wav, ogg, flac, mp4, aac; подпапки (на один уровень) становятся подписями плиток. Список читается при каждом открытии панели."
      Rectangle {
        width: 260
        height: 32
        radius: 12
        color: Theme.bg2
        border.color: folder.activeFocus ? Theme.bright : Theme.line
        TextInput {
          id: folder
          anchors.fill: parent
          anchors.leftMargin: 12
          anchors.rightMargin: 12
          verticalAlignment: TextInput.AlignVCenter
          color: Theme.fg
          font.family: "JetBrains Mono"
          font.pixelSize: 13
          clip: true
          text: pg.info.sounds_dir || ""
          onAccepted: { pg.call(["set", "sounds_dir", text]); focus = false; }
        }
      }
      WPill { label: "открыть"; onClicked: opener.running = true }
    }
    SettingsRow {
      title: "Закрывать панель после выбора"
      hint: "В игре удобно: нажал звук, панель сразу ушла и управление вернулось игре."
      WPill { label: pg.closeOn ? "да" : "нет"; active: pg.closeOn; onClicked: pg.call(["set", "sounds_close", pg.closeOn ? "0" : "1"]) }
    }
    SettingsRow {
      title: "Играть поверх уже играющих"
      hint: "Выключено: новый звук обрывает прежний. Включено: звуки накладываются."
      WPill { label: pg.overlapOn ? "да" : "нет"; active: pg.overlapOn; onClicked: pg.call(["set", "sounds_overlap", pg.overlapOn ? "0" : "1"]) }
    }
    Item { width: 1; height: 8 }
    WPill { label: "вернуть всё по умолчанию"; onClicked: pg.call(["reset", "sounds"]) }
  }
}
