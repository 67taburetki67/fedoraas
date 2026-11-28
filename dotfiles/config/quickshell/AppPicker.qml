import QtQuick
import Quickshell

// Выбор приложения из установленных (с поиском) или своя команда. Показывается поверх панели настройки виджетов.
Item {
  id: ap

  property var sh
  property bool open: false
  property var apps: []
  readonly property string terminal: "foot"

  visible: open
  z: 40

  function shq(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'"; }

  // установленные приложения; команда собирается из desktop-файла (так же, как в лаунчере)
  function load() {
    const out = [];
    const vals = DesktopEntries.applications.values;
    for (let i = 0; i < vals.length; i++) {
      const e = vals[i];
      if (!e || !e.name || !e.command || e.command.length === 0) continue;
      let cmd = Array.prototype.map.call(e.command, ap.shq).join(" ");
      if (e.runInTerminal) cmd = ap.terminal + " -e " + cmd;
      out.push({ name: e.name, sub: e.genericName || e.comment || "", icon: sh.iconUrl(e.icon || ""), iconName: e.icon || "", cmd: cmd });
    }
    out.sort((a, b) => a.name.localeCompare(b.name));
    return out;
  }

  onOpenChanged: {
    if (!open) return;
    apps = load();
    view.reset();
    Qt.callLater(view.focusSearch);
  }

  Rectangle {   // затемнение: клик вне окна закрывает
    anchors.fill: parent
    color: Qt.rgba(0, 0, 0, 0.55)
    MouseArea { anchors.fill: parent; onClicked: ap.open = false }
  }

  AppPickerView {
    id: view
    anchors.centerIn: parent
    apps: ap.apps
    cSurface: Theme.surface
    cSurface2: Theme.surface2
    cLine: Theme.line
    cFaint: Theme.faint
    cMuted: Theme.muted
    cDim: Theme.dim
    cFg: Theme.fg
    cBright: Theme.bright
    onPicked: app => { ap.sh.addApp({ name: app.name, cmd: app.cmd, icon: app.iconName }); ap.open = false; }
    onCustomAdded: (name, cmd) => { ap.sh.addApp({ name: name, cmd: cmd, icon: "" }); ap.open = false; }
    onClosed: ap.open = false
  }
}
