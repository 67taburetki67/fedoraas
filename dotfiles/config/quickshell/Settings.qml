import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Окно настроек (SUPER+\): раскладки, мышь и тачпад, окна (размытие и прозрачность), острова и их блоки, обои (смена), панель Waybar, автозапуск программ, Wi-Fi и Bluetooth (известные сети и устройства), питание (крышка, экран, ночной режим), звуки (саундпад), мониторы (разрешение, частота, масштаб, положение), здоровье системы, игровой режим, сведения о системе.
// Окно ничего не решает само: данные берёт у `rice-settings dump`, изменения отдаёт командам `rice-settings set|unset|bar|reset`.
// Так то же самое можно сделать из терминала, а логику проверяют обычные тесты.
Scope {
  id: st

  property bool shown: false
  property string page: "keyboard"
  property var info: ({})
  property var aboutInfo: ({})
  property string msg: ""
  property var queue: []
  readonly property string bin: Quickshell.env("HOME") + "/.local/bin/rice-settings"
  readonly property string ff: "JetBrains Mono"
  readonly property var pages: [
    { id: "keyboard", name: "Клавиатура" },
    { id: "mouse", name: "Мышь и тачпад" },
    { id: "windows", name: "Окна" },
    { id: "islands", name: "Острова" },
    { id: "wallpaper", name: "Обои" },
    { id: "bar", name: "Панель" },
    { id: "autostart", name: "Автозапуск" },
    { id: "defaults", name: "Приложения" },
    { id: "wifi", name: "Wi-Fi" },
    { id: "bluetooth", name: "Bluetooth" },
    { id: "power", name: "Питание" },
    { id: "games", name: "Игры" },
    { id: "sounds", name: "Звуки" },
    { id: "monitors", name: "Мониторы" },
    { id: "health", name: "Здоровье" },
    { id: "about", name: "О системе" }
  ]

  function reload() { if (!dump.running) dump.running = true; }
  // сведения о системе собираются дольше остальных (lspci, hyprctl), поэтому только при открытии страницы
  function loadAbout() { if (!aboutProc.running) aboutProc.running = true; }
  onPageChanged: { if (shown && page === "about") loadAbout(); }
  // команды выполняются по одной, по порядку; когда очередь пуста, настройки перечитываются
  function call(args) { queue.push(args); pump(); }
  function pump() {
    if (act.running || queue.length === 0) return;
    const a = queue.shift();
    msg = "";
    act.command = [bin].concat(a);
    act.running = true;
  }
  onShownChanged: { if (shown) { reload(); if (page === "about") loadAbout(); } }

  IpcHandler {
    target: "settings"
    function toggle(): void { st.shown = !st.shown }
    function reveal(): void { st.shown = true }
    function hide(): void { st.shown = false }
  }

  Process {
    id: dump
    command: [st.bin, "dump"]
    stdout: StdioCollector { onStreamFinished: st.info = Util.parseKv(text) }
  }
  Process {
    id: aboutProc
    command: [st.bin, "about"]
    stdout: StdioCollector { onStreamFinished: st.aboutInfo = Util.parseKv(text) }
  }
  Process {
    id: act
    stderr: StdioCollector { onStreamFinished: st.msg = text.trim() }
    onExited: { st.pump(); if (st.queue.length === 0) st.reload(); }
  }

  PanelWindow {
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    visible: st.shown || box.opacity > 0.01
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "settings"
    WlrLayershell.keyboardFocus: st.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Item {
      anchors.fill: parent
      focus: true
      Keys.onEscapePressed: st.shown = false

      Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.6)
        opacity: st.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Fx.dur(st.shown) } }
      }
      MouseArea { anchors.fill: parent; onClicked: st.shown = false }

      Rectangle {
        id: box
        anchors.centerIn: parent
        width: Math.min(parent.width - 80, 980)
        height: Math.min(parent.height - 80, 720)
        radius: 26
        color: Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.94)
        border.color: Theme.line
        property real p: st.shown ? 1 : 0
        Behavior on p { NumberAnimation { duration: Fx.dur(st.shown); easing.type: Fx.ease(st.shown) } }
        opacity: Fx.op(p, st.shown)
        scale: Fx.sc(p, st.shown)
        transform: Translate { x: Fx.dx(box.p, st.shown); y: Fx.dy(box.p, st.shown) }
        MouseArea { anchors.fill: parent }

        Text { textFormat: Text.PlainText; x: 28; y: 24; text: "настройки"; color: Theme.fg; font.family: st.ff; font.pixelSize: 20 }

        Column {
          x: 28
          y: 70
          spacing: 4
          Repeater {
            model: st.pages
            WPill {
              width: 150
              label: modelData.name
              active: st.page === modelData.id
              onClicked: st.page = modelData.id
            }
          }
        }

        Item {
          id: area
          x: 208
          y: 76
          width: box.width - 208 - 28
          height: box.height - 76 - 56
          SettingsKeyboard { anchors.fill: parent; visible: st.page === "keyboard"; info: st.info; onCall: (args) => st.call(args) }
          SettingsDefaults { anchors.fill: parent; visible: st.page === "defaults" }
          SettingsMouse { anchors.fill: parent; visible: st.page === "mouse"; info: st.info; onCall: (args) => st.call(args) }
          SettingsWindows { anchors.fill: parent; visible: st.page === "windows"; info: st.info; onCall: (args) => st.call(args); onRefresh: st.reload() }
          SettingsIslands { anchors.fill: parent; visible: st.page === "islands"; info: st.info; onCall: (args) => st.call(args) }
          SettingsWallpaper { anchors.fill: parent; visible: st.page === "wallpaper"; info: st.info; onCall: (args) => st.call(args) }
          SettingsBar { anchors.fill: parent; visible: st.page === "bar"; info: st.info; onCall: (args) => st.call(args) }
          SettingsAutostart { anchors.fill: parent; visible: st.page === "autostart"; info: st.info; onCall: (args) => st.call(args) }
          SettingsWifi { anchors.fill: parent; visible: st.page === "wifi"; info: st.info; onCall: (args) => st.call(args) }
          SettingsBluetooth { anchors.fill: parent; visible: st.page === "bluetooth"; info: st.info; onCall: (args) => st.call(args) }
          SettingsPower { anchors.fill: parent; visible: st.page === "power"; info: st.info; onCall: (args) => st.call(args) }
          SettingsGames { anchors.fill: parent; visible: st.page === "games"; info: st.info; onCall: (args) => st.call(args) }
          SettingsSounds { anchors.fill: parent; visible: st.page === "sounds"; info: st.info; onCall: (args) => st.call(args) }
          SettingsMonitors { anchors.fill: parent; visible: st.page === "monitors"; info: st.info; onCall: (args) => st.call(args) }
          SettingsHealth { anchors.fill: parent; visible: st.page === "health"; info: st.info; onCall: (args) => st.call(args) }
          SettingsAbout { anchors.fill: parent; visible: st.page === "about"; about: st.aboutInfo; onCall: (args) => st.call(args) }
        }

        WTxt {
          x: 208
          y: box.height - 40
          width: box.width - 208 - 28
          elide: Text.ElideRight
          font.pixelSize: 12
          color: st.msg !== "" ? Theme.bright : Theme.muted
          text: st.msg !== "" ? st.msg : "изменения применяются сразу · Esc закрывает · из терминала: rice-settings"
        }
      }
    }
  }
}
