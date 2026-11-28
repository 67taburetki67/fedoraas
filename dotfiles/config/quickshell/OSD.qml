import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Плашка громкости и яркости. Появляется по клавишам (osd.sh) и управляется мышкой:
// ползунок тянется, колёсико меняет значение на 5%, клик по значку включает и выключает звук.
Scope {
  id: osd

  property bool shown: false
  property string kind: "vol"
  property int level: 0
  property int pendingSet: -1
  readonly property string script: Quickshell.env("HOME") + "/.config/quickshell/scripts/osd.sh"

  IpcHandler {
    target: "osd"
    // не "show": это имя подкоманды самого quickshell ipc, и вызов `ipc call osd show ...` ломался
    function display(k: string, v: int): void {
      if (card.dragging) return;   // пока человек тянет ползунок, внешние обновления не мешают
      osd.kind = k;
      osd.level = v;
      osd.shown = true;
      hideTimer.restart();
    }
  }

  // плашка не пропадает, пока на неё наведена мышка или тянут ползунок
  Timer { id: hideTimer; interval: 1800; onTriggered: if (!card.hovered && !card.dragging) osd.shown = false }

  // значение, выбранное мышкой, отправляется не чаще чем раз в 50 мс, всегда последнее
  Timer {
    id: setTimer
    interval: 50
    onTriggered: {
      if (osd.pendingSet < 0) return;
      if (setProc.running) { setTimer.start(); return; }
      const p = osd.pendingSet;
      osd.pendingSet = -1;
      setProc.command = ["bash", osd.script, osd.kind === "bri" ? "briset" : "volset", String(p)];
      setProc.running = true;
    }
  }
  Process { id: setProc }
  Process { id: muteProc; command: ["bash", osd.script, "mute"] }

  PanelWindow {
    anchors { bottom: true }
    margins { bottom: 90 }
    implicitWidth: 380
    implicitHeight: 76
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    visible: osd.shown || card.opacity > 0.01
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "osd"

    OSDCard {
      id: card
      anchors.fill: parent
      kind: osd.kind
      level: osd.level
      cSurface: Theme.surface
      cSurface2: Theme.surface2
      cLine: Theme.line
      cFaint: Theme.faint
      cDim: Theme.dim
      cFg: Theme.fg
      cBright: Theme.bright
      opacity: osd.shown ? 1 : 0
      Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

      onSetLevel: pct => {
        if (osd.kind === "muted") osd.kind = "vol";   // потянули ползунок: звук включается
        osd.level = pct;
        osd.pendingSet = pct;
        if (!setTimer.running) setTimer.start();
        hideTimer.restart();
      }
      onToggleMute: { hideTimer.restart(); muteProc.running = true; }
      onHoveredChanged: if (!hovered) hideTimer.restart()
    }
  }
}
