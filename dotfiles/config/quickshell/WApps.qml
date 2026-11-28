import QtQuick

// Виджет «приложения»: плитки с иконками, клик запускает. Список редактируется в панели настройки.
Item {
  id: w
  property var sh

  // иконка: явное имя из настроек, иначе имя команды (firefox, foot, thunar совпадают с именами иконок)
  function iconFor(a) {
    const first = (a.cmd || "").trim().split(/\s+/)[0] || "";
    const n = a.icon || first.split("/").pop();
    if (!n) return "";
    if (n.charAt(0) === "/") return Util.fileUrl(n);
    return w.sh.iconUrl(n);
  }
  readonly property var mapped: {
    const out = [];
    const a = w.sh ? w.sh.cfg.apps : [];
    for (let i = 0; i < a.length; i++) out.push({ name: a[i].name, icon: w.iconFor(a[i]) });
    return out;
  }

  AppGrid {
    anchors.fill: parent
    apps: w.mapped
    cSurface2: Theme.surface2
    cLine: Theme.line
    cFaint: Theme.faint
    cMuted: Theme.muted
    cDim: Theme.dim
    cBright: Theme.bright
    onLaunched: i => w.sh.launch(w.sh.cfg.apps[i].cmd)
  }
}
