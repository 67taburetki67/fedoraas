import QtQuick
import Quickshell
import Quickshell.Io

// Страница «Звуки»: саундпад (панель на Ctrl+/ по умолчанию), микрофон, бинд и громкость на каждый звук. Сочетание
// записывается нажатием: «изменить», потом нужные клавиши (буквы на английской раскладке; клавиши цифрового блока
// тоже подходят, и без Ctrl). Всё остальное делает `rice-settings set sounds_*|snd_*`, панель читает файл сама.
Flickable {
  id: pg
  property var info: ({})
  property bool capturing: false
  property string capFor: ""
  property string capMsg: ""
  property string padState: ""
  property string micState: ""
  property bool capVolume: true
  property bool capMonitor: true
  property var sounds: []
  signal call(var args)
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  readonly property bool closeOn: info.sounds_close !== "0"
  readonly property bool overlapOn: info.sounds_overlap === "1"
  readonly property bool micOn: info.sounds_mic !== "0"
  readonly property string hear: info.sounds_hear || "0"

  // «dir<TAB>папка<TAB>состояние», дальше «группа<TAB>имя<TAB>путь<TAB>бинд<TAB>громкость%»
  function parseSounds(t) {
    const out = [];
    t.split("\n").slice(1).forEach(line => {
      if (!line) return;
      const f = line.split("\t");
      if (f.length < 3) return;
      const vol = parseInt(f[4]);
      out.push({ group: f[0], name: f[1], path: f[2], bind: f[3] || "", vol: isNaN(vol) ? 100 : vol, id: (f[0] !== "" ? f[0] + "/" : "") + f[1] });
    });
    sounds = out;
  }
  function reloadAll() {
    status.running = true;
    if (!lister.running) lister.running = true;
    if (!micp.running) micp.running = true;
    if (!capsp.running) capsp.running = true;
  }
  function setVol(it, delta) {
    const v = Math.max(5, Math.min(200, it.vol + delta));
    if (v === it.vol) return;
    pg.call(v === 100 ? ["unset", "snd_vol." + it.id] : ["set", "snd_vol." + it.id, String(v)]);
  }

  // «CTRL + slash» в привычный вид «Ctrl + /»
  function pretty(b) {
    if (!b) return "нет";
    const sym = { slash: "/", backslash: "\\", comma: ",", period: ".", semicolon: ";", apostrophe: "'", minus: "-", equal: "=", bracketleft: "[", bracketright: "]", grave: "`", space: "Пробел" };
    const pad = { 79: "7", 80: "8", 81: "9", 83: "4", 84: "5", 85: "6", 87: "1", 88: "2", 89: "3", 90: "0" };
    return b.split(" + ").map(p => {
      if (p === "CTRL") return "Ctrl";
      if (p === "SUPER") return "Super";
      if (p === "ALT") return "Alt";
      if (p === "SHIFT") return "Shift";
      const m = /^code:(\d+)$/.exec(p);
      if (m) return "цифровой блок " + (pad[m[1]] || "(код " + m[1] + ")");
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
    // клавиши цифрового блока: по коду клавиши, чтобы не зависеть от NumLock
    const pad = (e.modifiers & Qt.KeypadModifier) !== 0;
    const name = pad ? "code:" + e.nativeScanCode : keyName(e.key);
    if (name === "") { capMsg = "Эту клавишу назвать не получилось: переключи раскладку на английскую и нажми ещё раз."; return; }
    const mods = [];
    if (e.modifiers & Qt.MetaModifier) mods.push("SUPER");
    if (e.modifiers & Qt.ControlModifier) mods.push("CTRL");
    if (e.modifiers & Qt.AltModifier) mods.push("ALT");
    if (e.modifiers & Qt.ShiftModifier) mods.push("SHIFT");
    const isF = /^F([1-9]|1[0-2])$/.test(name);
    if (mods.length === 0 && !isF && !pad) { capMsg = "Нужна хотя бы одна из клавиш Ctrl, Alt, Shift, Super (без них можно только F1–F12 и цифровой блок)."; return; }
    const key = capFor;
    stopCapture();
    pg.call(["set", key, mods.concat([name]).join(" + ")]);
  }
  onVisibleChanged: {
    if (visible) { reloadAll(); } else { stopCapture(); }
  }
  onInfoChanged: {
    if (!folder.activeFocus) folder.text = info.sounds_dir || "";
    if (visible) reloadAll();
  }

  Process {
    id: status
    command: [Quickshell.env("HOME") + "/.local/bin/sounds", "status"]
    stdout: StdioCollector { onStreamFinished: pg.padState = text.trim() }
  }
  Process { id: opener; command: [Quickshell.env("HOME") + "/.local/bin/sounds", "open"] }
  Process {
    id: lister
    command: [Quickshell.env("HOME") + "/.local/bin/sounds", "list"]
    stdout: StdioCollector { onStreamFinished: pg.parseSounds(text) }
  }
  Process {
    id: micp
    command: [Quickshell.env("HOME") + "/.local/bin/sounds", "mic", "status"]
    stdout: StdioCollector { onStreamFinished: pg.micState = text.trim() }
  }
  Process {
    id: capsp
    command: [Quickshell.env("HOME") + "/.local/bin/sounds", "caps"]
    stdout: StdioCollector {
      onStreamFinished: { pg.capVolume = text.indexOf("volume=yes") >= 0; pg.capMonitor = text.indexOf("monitor=yes") >= 0; }
    }
  }
  // пробный звук: чтобы на слух подобрать громкость
  Process { id: tester }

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
      WPill { label: "проверить"; onClicked: pg.reloadAll() }
    }

    WTxt { text: "микрофон"; font.pixelSize: 13; color: Theme.dim; topPadding: 12; bottomPadding: 4 }
    SettingsRow {
      title: "Виртуальный микрофон по умолчанию"
      hint: pg.micState === "virtual" ? "Сейчас микрофон по умолчанию уже pwsp-virtual-mic: в нём твой голос и звуки вместе, в Discord и играх ничего переключать не надо."
        : (pg.micState === "no-source" ? "Виртуального микрофона пока нет: он появляется, когда запущен демон PWSP (при первом звуке или после входа в сеанс)."
           : (pg.micState === "real" ? "Сейчас микрофон по умолчанию настоящий. Включишь: станет pwsp-virtual-mic с твоим голосом и звуками; выключишь: вернётся настоящий. Mute микрофона глушит и звуки тоже."
              : "проверяю…"))
      WPill { label: pg.micOn ? "да" : "нет"; active: pg.micOn; onClicked: pg.call(["set", "sounds_mic", pg.micOn ? "0" : "1"]) }
    }
    SettingsRow {
      title: "Слышать звуки самому"
      hint: pg.capMonitor ? "Сколько звука идёт тебе в наушники (друзья слышат его в любом случае). По умолчанию ничего."
        : "Эта версия PWSP не умеет отдельную громкость в наушниках: обнови (sudo dnf upgrade pwsp), и здесь заработает выбор."
      WPill { label: "нет"; active: pg.hear === "0"; onClicked: pg.call(["set", "sounds_hear", "0"]) }
      WPill { label: "тихо"; active: pg.hear === "30"; onClicked: pg.call(["set", "sounds_hear", "30"]) }
      WPill { label: "как есть"; active: pg.hear === "100"; onClicked: pg.call(["set", "sounds_hear", "100"]) }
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

    WTxt { text: "звуки: бинд и громкость"; font.pixelSize: 13; color: Theme.dim; topPadding: 12; bottomPadding: 4 }
    WTxt {
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      text: "Бинд играет звук из любого окна, в том числе из игры, без панели. Подойдут Ctrl+Alt+цифра или клавиши цифрового блока (их игры почти не берут; тогда без Ctrl). Громкость идёт в виртуальный микрофон, шаг 10 %."
    }
    WTxt {
      visible: pg.capMsg !== "" && pg.capFor.indexOf("snd_bind.") === 0
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.bright
      text: pg.capMsg
    }
    WTxt {
      visible: pg.sounds.length === 0
      font.pixelSize: 13
      color: Theme.dim
      text: "В папке пока нет звуков."
    }
    Repeater {
      model: pg.sounds
      delegate: Item {
        required property var modelData
        width: col.width
        height: 52
        readonly property bool rec: pg.capturing && pg.capFor === "snd_bind." + modelData.id
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.line }
        Column {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          width: Math.max(80, parent.width - sndRow.width - 16)
          spacing: 2
          WTxt { text: modelData.name; font.pixelSize: 14; width: parent.width; elide: Text.ElideRight }
          WTxt {
            text: modelData.group !== "" ? modelData.group : " "
            font.pixelSize: 11
            color: Theme.muted
            width: parent.width
            elide: Text.ElideRight
          }
        }
        Row {
          id: sndRow
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: 6
          WTxt {
            anchors.verticalCenter: parent.verticalCenter
            text: rec ? "жду клавиши…" : (modelData.bind !== "" ? pg.pretty(modelData.bind) : "")
            font.pixelSize: 12
            color: rec ? Theme.bright : Theme.dim
          }
          WPill { u: 0.85; label: rec ? "Esc" : (modelData.bind !== "" ? "изменить" : "бинд"); active: rec; onClicked: pg.startCapture("snd_bind." + modelData.id) }
          WPill { u: 0.85; visible: modelData.bind !== "" && !rec; label: "×"; onClicked: pg.call(["unset", "snd_bind." + modelData.id]) }
          Item { width: 8; height: 1 }
          WPill { u: 0.85; visible: pg.capVolume; label: "−"; onClicked: pg.setVol(modelData, -10) }
          WTxt {
            visible: pg.capVolume
            anchors.verticalCenter: parent.verticalCenter
            width: 44
            horizontalAlignment: Text.AlignHCenter
            text: modelData.vol + "%"
            font.pixelSize: 12
            color: modelData.vol === 100 ? Theme.dim : Theme.fg
          }
          WPill { u: 0.85; visible: pg.capVolume; label: "+"; onClicked: pg.setVol(modelData, 10) }
          WPill {
            u: 0.85
            label: "▶"
            onClicked: { tester.command = [Quickshell.env("HOME") + "/.local/bin/sounds", "play", modelData.path]; tester.running = false; tester.running = true; }
          }
        }
      }
    }
    WTxt {
      visible: !pg.capVolume && pg.sounds.length > 0
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      topPadding: 4
      text: "Громкость отдельных звуков нужна версия PWSP с play --volume: обнови (sudo dnf upgrade pwsp)."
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
