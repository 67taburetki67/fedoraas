import QtQuick

// Остров «ram»: сколько памяти занято, из чего она складывается, график за минуту, swap и три самых прожорливых процесса.
// Чистый QtQuick: данные приходят снаружи, размеры в килобайтах.
IslandFrame {
  id: root

  property int pct: 0
  property real total: 0           // КБ
  property real used: 0            // приложения
  property real cache: 0           // кэш, который система отдаст по первому требованию
  property real free: 0
  property real swapTotal: 0
  property real swapUsed: 0
  property var history: []         // занятость за последнюю минуту, %
  property var topList: []         // [{ name, v }]: v это резидентная память процесса, КБ

  // длина полосок в топе считается от лидера, но не короче, чем от 5 % всей памяти
  readonly property real topScale: {
    const t = topList || [];
    let m = total * 0.05;
    for (let i = 0; i < t.length; i++) m = Math.max(m, t[i].v);
    return Math.max(1, m);
  }
  readonly property real avail: cache + free

  expandedW: 460
  expandedH: 346 - bk.cut
  property var hidden: []          // ключи скрытых блоков (страница «Острова» окна настроек)
  IslandBlocks { id: bk; hidden: root.hidden; list: [{ k: "mix", h: 50 }, { k: "graph", h: 68 }, { k: "swap", h: 30 }, { k: "top", h: 106 }] }

  // шапка
  IslandText { x: 26; y: 16; text: "ram"; color: root.cDim }
  IslandText { x: 24; y: 30; text: root.pct + "%"; color: root.cBright; font.pixelSize: 44 }
  IslandText {
    x: root.expandedW - 24 - 250; y: 36; width: 250
    horizontalAlignment: Text.AlignRight
    text: root.total > 0 ? root.fmtKb(root.used) + " / " + root.fmtKb(root.total) : "—"
    color: root.cBright; font.pixelSize: 16
  }
  IslandText {
    x: root.expandedW - 24 - 250; y: 60; width: 250
    horizontalAlignment: Text.AlignRight
    text: root.total > 0 ? "доступно " + root.fmtKb(root.avail) : ""
    color: root.cDim
  }

  Item {
    y: -bk.shift("mix")
    visible: bk.shown("mix")
    // из чего складывается память: приложения, кэш, свободно
    Rectangle {
      id: comp
      x: 24; y: 92
      width: root.expandedW - 48; height: 14; radius: 7; antialiasing: true
      color: root.cFaint
      clip: true
      Rectangle {
        id: segUsed
        x: 0; width: root.total > 0 ? comp.width * root.used / root.total : 0; height: parent.height
        color: root.cBright
        Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
      }
      Rectangle {
        x: segUsed.width; width: root.total > 0 ? comp.width * root.cache / root.total : 0; height: parent.height
        color: root.cDim
        Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
      }
    }
    Repeater {
      model: [
        { c: root.cBright, l: "приложения", v: root.used },
        { c: root.cDim, l: "кэш", v: root.cache },
        { c: root.cFaint, l: "свободно", v: root.free }
      ]
      Item {
        required property int index
        required property var modelData
        x: 24 + index * 141; y: 114
        width: 134; height: 16
        Rectangle { x: 0; y: 4; width: 8; height: 8; radius: 4; antialiasing: true; color: modelData.c }
        IslandText { x: 14; y: 1; width: parent.width - 14; elide: Text.ElideRight; text: modelData.l + " " + root.fmtKb(modelData.v); color: root.cFg; font.pixelSize: 11 }
      }
    }
  }
  Item {
    y: -bk.shift("graph")
    visible: bk.shown("graph")
    // график за минуту
    IslandGraph {
      x: 24; y: 142
      width: root.expandedW - 48
      height: 56
      values: root.history
      lineColor: root.cBright
      fillColor: root.cFg
      gridColor: root.cLine
      dotColor: root.cBright
    }
    IslandText { x: 32; y: 146; text: "60 с"; color: root.cMuted; font.pixelSize: 10 }
  }
  Item {
    y: -bk.shift("swap")
    visible: bk.shown("swap")
    // swap
    IslandText { x: 26; y: 210; text: "swap"; color: root.cDim }
    Rectangle {
      x: 78; y: 215; width: 230; height: 6; radius: 3; antialiasing: true
      color: root.cFaint
      Rectangle {
        width: root.swapTotal > 0 ? Math.min(parent.width, Math.max(root.swapUsed > 0 ? 6 : 0, parent.width * root.swapUsed / root.swapTotal)) : 0
        height: 6; radius: 3; antialiasing: true
        color: root.cFg
        Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
      }
    }
    IslandText {
      x: 316; y: 210; width: 120
      horizontalAlignment: Text.AlignRight
      text: root.swapTotal > 0 ? root.fmtKb(root.swapUsed) + " / " + root.fmtKb(root.swapTotal) : "нет"
      color: root.swapTotal > 0 ? root.cFg : root.cMuted
    }
  }
  Item {
    y: -bk.shift("top")
    visible: bk.shown("top")
    Rectangle { x: 24; y: 240; width: root.expandedW - 48; height: 1; color: root.cLine }

    // три самых прожорливых процесса
    IslandText { x: 26; y: 246; text: "топ процессов"; color: root.cMuted; font.pixelSize: 10 }
    IslandText { visible: root.topList.length === 0; x: 24; y: 268; text: "данных пока нет"; color: root.cMuted }
    Repeater {
      model: 3
      Item {
        required property int index
        readonly property var e: (root.topList || [])[index]
        visible: e !== undefined
        x: 24; y: 262 + index * 24
        width: root.expandedW - 48; height: 24
        IslandText { y: 4; width: 150; elide: Text.ElideRight; text: e ? e.name : ""; color: root.cFg }
        Rectangle {
          x: 160; y: 9; width: 170; height: 6; radius: 3; antialiasing: true
          color: root.cFaint
          Rectangle {
            width: e ? Math.max(6, Math.min(parent.width, parent.width * e.v / root.topScale)) : 0
            height: 6; radius: 3; antialiasing: true
            color: root.cFg
          }
        }
        IslandText {
          x: 338; y: 4; width: 74
          horizontalAlignment: Text.AlignRight
          text: e ? root.fmtKb(e.v) : ""
          color: root.cBright
        }
      }
    }
  }
}
