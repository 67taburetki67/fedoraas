import QtQuick
import Quickshell
import Quickshell.Io

// Часы виджета SUPER+W. Стиль и шрифт выбираются в настройках (SUPER+\, страница «Обои»): ключи clock_style и clock_font
// в ~/.config/fedoraas/settings.conf. Стили: thin (тонкие, по умолчанию), bold (жирные), stack (часы над минутами), seconds (с секундами),
// blink (мигающее двоеточие), flip (карточки), ring (кольцо секунд), analog (стрелки), wide (разреженные).
Item {
  id: w
  property var sh
  property var flags: ({})
  readonly property var styles: ["thin", "bold", "stack", "seconds", "blink", "flip", "ring", "analog", "wide"]
  readonly property string style: styles.indexOf(flags["clock_style"]) >= 0 ? flags["clock_style"] : "thin"
  readonly property string fam: flags["clock_font"] ? flags["clock_font"] : "JetBrains Mono"
  readonly property real fs: Math.max(20, Math.min(height * 0.58, width * 0.2))
  readonly property date t: sh.now
  readonly property string hh: Qt.formatDateTime(t, "HH")
  readonly property string mm: Qt.formatDateTime(t, "mm")
  readonly property string ss: Qt.formatDateTime(t, "ss")
  readonly property bool colonOn: style !== "blink" || t.getSeconds() % 2 === 0
  readonly property string dateText: sh.weekdays[(t.getDay() + 6) % 7] + ", " + t.getDate() + " " + sh.monthsGen[t.getMonth()]
  readonly property bool digital: style === "thin" || style === "bold" || style === "seconds" || style === "blink" || style === "wide"

  FileView {
    path: Quickshell.env("HOME") + "/.config/fedoraas/settings.conf"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: w.flags = Util.parseKv(text())
    onLoadFailed: w.flags = ({})
  }

  // thin, bold, seconds, blink, wide: одна строка часов
  Column {
    visible: w.digital
    anchors.centerIn: parent
    spacing: w.fs * 0.02
    Row {
      anchors.horizontalCenter: parent.horizontalCenter
      ClockTxt { fam: w.fam; heavy: w.style === "bold"; text: w.hh; font.pixelSize: w.style === "seconds" ? w.fs * 0.82 : w.fs; font.letterSpacing: w.style === "wide" ? w.fs * 0.28 : 0 }
      ClockTxt { fam: w.fam; heavy: w.style === "bold"; text: ":"; opacity: w.colonOn ? 1 : 0; font.pixelSize: w.style === "seconds" ? w.fs * 0.82 : w.fs; font.letterSpacing: w.style === "wide" ? w.fs * 0.28 : 0 }
      ClockTxt { fam: w.fam; heavy: w.style === "bold"; text: w.mm; font.pixelSize: w.style === "seconds" ? w.fs * 0.82 : w.fs; font.letterSpacing: w.style === "wide" ? w.fs * 0.28 : 0 }
      ClockTxt { fam: w.fam; heavy: w.style === "bold"; visible: w.style === "seconds"; text: ":"; font.pixelSize: w.fs * 0.82 }
      ClockTxt { fam: w.fam; heavy: w.style === "bold"; visible: w.style === "seconds"; text: w.ss; font.pixelSize: w.fs * 0.82; color: Theme.dim }
    }
    ClockTxt { anchors.horizontalCenter: parent.horizontalCenter; fam: w.fam; text: w.dateText; color: Theme.dim; font.pixelSize: Math.max(10, w.fs * 0.17) }
  }

  // stack: часы над минутами
  Column {
    visible: w.style === "stack"
    anchors.centerIn: parent
    spacing: 0
    ClockTxt { fam: w.fam; heavy: w.style === "bold"; anchors.horizontalCenter: parent.horizontalCenter; text: w.hh; font.pixelSize: w.fs * 0.9; font.weight: Font.DemiBold }
    ClockTxt { fam: w.fam; heavy: w.style === "bold"; anchors.horizontalCenter: parent.horizontalCenter; text: w.mm; font.pixelSize: w.fs * 0.9; color: Theme.dim }
    ClockTxt { anchors.horizontalCenter: parent.horizontalCenter; fam: w.fam; text: w.dateText; color: Theme.dim; font.pixelSize: Math.max(10, w.fs * 0.17); topPadding: w.fs * 0.1 }
  }

  // flip: две карточки
  Column {
    visible: w.style === "flip"
    anchors.centerIn: parent
    spacing: w.fs * 0.12
    Row {
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: w.fs * 0.1
      Repeater {
        model: [w.hh, w.mm]
        Rectangle {
          required property string modelData
          width: w.fs * 1.0
          height: w.fs * 1.3
          radius: w.fs * 0.14
          color: Theme.surface
          border.color: Theme.line
          ClockTxt { fam: w.fam; heavy: w.style === "bold"; anchors.centerIn: parent; text: modelData; font.pixelSize: w.fs * 0.9; font.weight: Font.DemiBold }
          Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 2; color: Theme.bg }
        }
      }
    }
    ClockTxt { anchors.horizontalCenter: parent.horizontalCenter; fam: w.fam; text: w.dateText; color: Theme.dim; font.pixelSize: Math.max(10, w.fs * 0.17) }
  }

  // ring и analog рисуются на холсте
  Canvas {
    id: cv
    visible: w.style === "ring" || w.style === "analog"
    readonly property real d: Math.max(40, Math.min(w.height * (w.style === "analog" ? 0.78 : 0.92), w.width * 0.5))
    width: d
    height: d
    anchors.centerIn: parent
    anchors.verticalCenterOffset: w.style === "analog" ? -w.fs * 0.12 : 0
    renderStrategy: Canvas.Cooperative
    onPaint: {
      const c = getContext("2d");
      c.reset();
      const r = d / 2, cx = r, cy = r;
      const ring = w.style === "ring";
      const s = w.t.getSeconds(), m = w.t.getMinutes(), h = w.t.getHours() % 12;
      c.lineCap = "round";
      c.strokeStyle = Theme.line;
      c.lineWidth = Math.max(2, d * 0.025);
      c.beginPath(); c.arc(cx, cy, r - c.lineWidth, 0, Math.PI * 2); c.stroke();
      if (ring) {
        c.strokeStyle = Theme.bright;
        c.lineWidth = Math.max(3, d * 0.035);
        c.beginPath(); c.arc(cx, cy, r - c.lineWidth, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * (s === 0 ? 0.002 : s / 60)); c.stroke();
      } else {
        c.strokeStyle = Theme.faint;
        c.lineWidth = Math.max(1, d * 0.012);
        for (let i = 0; i < 12; i++) {
          const a = i * Math.PI / 6, r1 = r * (i % 3 === 0 ? 0.80 : 0.88), r2 = r * 0.93;
          c.beginPath(); c.moveTo(cx + Math.sin(a) * r1, cy - Math.cos(a) * r1); c.lineTo(cx + Math.sin(a) * r2, cy - Math.cos(a) * r2); c.stroke();
        }
        const hand = (ang, len, wd, col) => {
          c.strokeStyle = col; c.lineWidth = wd;
          c.beginPath(); c.moveTo(cx - Math.sin(ang) * r * 0.08, cy + Math.cos(ang) * r * 0.08);
          c.lineTo(cx + Math.sin(ang) * r * len, cy - Math.cos(ang) * r * len); c.stroke();
        };
        hand((h + m / 60) * Math.PI / 6, 0.5, Math.max(3, d * 0.04), Theme.fg);
        hand((m + s / 60) * Math.PI / 30, 0.74, Math.max(2, d * 0.028), Theme.bright);
        hand(s * Math.PI / 30, 0.82, Math.max(1, d * 0.012), Theme.dim);
        c.fillStyle = Theme.bright;
        c.beginPath(); c.arc(cx, cy, Math.max(3, d * 0.03), 0, Math.PI * 2); c.fill();
      }
    }
    Connections {
      target: w
      function onTChanged() { cv.requestPaint(); }
      function onStyleChanged() { cv.requestPaint(); }
    }
    Connections {
      target: Theme
      function onFgChanged() { cv.requestPaint(); }
    }
    onWidthChanged: requestPaint()
    Column {
      visible: w.style === "ring"
      anchors.centerIn: parent
      ClockTxt { fam: w.fam; heavy: w.style === "bold"; anchors.horizontalCenter: parent.horizontalCenter; text: w.hh + ":" + w.mm; font.pixelSize: cv.d * 0.24 }
      ClockTxt { anchors.horizontalCenter: parent.horizontalCenter; fam: w.fam; text: w.dateText; color: Theme.dim; font.pixelSize: Math.max(10, cv.d * 0.07) }
    }
  }
  // под стрелками дата
  ClockTxt {
    visible: w.style === "analog"
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.top: cv.bottom
    anchors.topMargin: 4
    fam: w.fam
    text: w.dateText
    color: Theme.dim
    font.pixelSize: Math.max(10, w.fs * 0.2)
  }
}
