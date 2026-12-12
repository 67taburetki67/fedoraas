import QtQuick

// Остров «cpu»: загрузка, график за минуту, нагрузка каждого потока, частота, температура и три самых жадных процесса.
// Показывает то, чего нет в виджетах SUPER+W (там только общий процент и график). Чистый QtQuick: данные приходят снаружи.
IslandFrame {
  id: root

  property int pct: 0
  property var cores: []           // загрузка каждого потока, 0..100
  property int threads: 0
  property string model: ""
  property int temp: 0             // °C, 0 если датчика нет
  property int freq: 0             // МГц, 0 если неизвестна
  property string load: ""         // «0.42 0.38 0.30»
  property int procs: 0
  property int procsRun: 0
  property var history: []         // общая загрузка за последнюю минуту
  property var topList: []         // [{ name, v }]: v это доля от всего процессора, %

  readonly property real histAvg: {
    const h = history || [];
    if (h.length === 0) return 0;
    let s = 0;
    for (let i = 0; i < h.length; i++) s += h[i];
    return s / h.length;
  }
  readonly property real histMax: {
    const h = history || [];
    let m = 0;
    for (let i = 0; i < h.length; i++) m = Math.max(m, h[i]);
    return m;
  }
  // длина полосок в топе считается от лидера, но не короче, чем от 10 %: на тихой системе они не должны казаться полными
  readonly property real topScale: {
    const t = topList || [];
    let m = 10;
    for (let i = 0; i < t.length; i++) m = Math.max(m, t[i].v);
    return m;
  }

  expandedW: 460
  expandedH: 374 - bk.cut
  property var hidden: []          // ключи скрытых блоков (страница «Острова» окна настроек)
  IslandBlocks { id: bk; hidden: root.hidden; list: [{ k: "graph", h: 64 }, { k: "cores", h: 52 }, { k: "stats", h: 40 }, { k: "top", h: 106 }] }

  // шапка
  IslandText { x: 26; y: 16; text: "cpu"; color: root.cDim }
  IslandText { x: 24; y: 30; text: root.pct + "%"; color: root.cBright; font.pixelSize: 44 }
  Row {
    x: root.expandedW - 24 - width
    y: 24
    spacing: 8
    Rectangle {
      width: 84; height: 32; radius: 16; antialiasing: true
      color: root.cSurface2; border.width: 1; border.color: root.cLine
      IslandText { anchors.centerIn: parent; text: root.temp > 0 ? root.temp + " °C" : "— °C"; color: root.cFg; font.pixelSize: 12 }
    }
    Rectangle {
      width: 104; height: 32; radius: 16; antialiasing: true
      color: root.cSurface2; border.width: 1; border.color: root.cLine
      IslandText { anchors.centerIn: parent; text: root.freq > 0 ? (root.freq / 1000).toFixed(1) + " GHz" : "— GHz"; color: root.cFg; font.pixelSize: 12 }
    }
  }
  IslandText {
    x: 26; y: 88
    width: root.expandedW - 52
    elide: Text.ElideRight
    text: (root.model !== "" ? root.model : "процессор") + (root.threads > 0 ? " · " + root.threads + " " + root.plural(root.threads, "поток", "потока", "потоков") : "")
    color: root.cDim
  }

  Item {
    y: -bk.shift("graph")
    visible: bk.shown("graph")
    // график за минуту
    IslandGraph {
      x: 24; y: 112
      width: root.expandedW - 48
      height: 56
      values: root.history
      lineColor: root.cBright
      fillColor: root.cFg
      gridColor: root.cLine
      dotColor: root.cBright
    }
    IslandText { x: 32; y: 116; text: "60 с"; color: root.cMuted; font.pixelSize: 10 }
  }
  Item {
    y: -bk.shift("cores")
    visible: bk.shown("cores")
    // нагрузка каждого потока: чем выше и ярче столбик, тем больше занят поток
    IslandText { x: 26; y: 176; text: "по потокам"; color: root.cMuted; font.pixelSize: 10 }
    Item {
      id: coreBars
      x: 24; y: 192
      width: root.expandedW - 48
      height: 24
      readonly property int n: Math.min(64, (root.cores || []).length)
      readonly property real gap: n > 32 ? 2 : 3
      readonly property real bw: n > 0 ? Math.max(2, Math.min(26, (width - (n - 1) * gap) / n)) : 0
      Repeater {
        model: coreBars.n
        Rectangle {
          id: bar
          required property int index
          readonly property real v: (root.cores || [])[index] || 0
          x: index * (coreBars.bw + coreBars.gap)
          width: coreBars.bw
          height: coreBars.height
          radius: Math.min(3, width / 2)
          antialiasing: true
          color: root.cSurface2
          Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: bar.v > 0 ? Math.max(2, parent.height * bar.v / 100) : 0
            radius: parent.radius
            antialiasing: true
            color: Qt.rgba(root.cFg.r, root.cFg.g, root.cFg.b, 0.4 + 0.6 * bar.v / 100)
            Behavior on height { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
          }
        }
      }
    }
  }
  Item {
    y: -bk.shift("stats")
    visible: bk.shown("stats")
    // три показателя в ряд
    Repeater {
      model: [
        { l: "нагрузка", t: root.load !== "" ? root.load : "—" },
        { l: "процессы", t: root.procs > 0 ? root.procs + " (" + root.procsRun + " активн.)" : "—" },
        { l: "за 60 с", t: root.history.length > 1 ? "ср " + Math.round(root.histAvg) + "% · пик " + Math.round(root.histMax) + "%" : "—" }
      ]
      Item {
        required property int index
        required property var modelData
        x: 24 + index * 141; y: 228
        width: 134; height: 30
        IslandText { y: 0; text: modelData.l; color: root.cMuted; font.pixelSize: 10 }
        IslandText { y: 14; width: parent.width; elide: Text.ElideRight; text: modelData.t; color: root.cFg; font.pixelSize: 12 }
      }
    }
  }
  Item {
    y: -bk.shift("top")
    visible: bk.shown("top")
    Rectangle { x: 24; y: 268; width: root.expandedW - 48; height: 1; color: root.cLine }

    // три самых жадных процесса
    IslandText { x: 26; y: 274; text: "топ процессов"; color: root.cMuted; font.pixelSize: 10 }
    IslandText { visible: root.topList.length === 0; x: 24; y: 296; text: "процессор простаивает"; color: root.cMuted }
    Repeater {
      model: 3
      Item {
        required property int index
        readonly property var e: (root.topList || [])[index]
        visible: e !== undefined
        x: 24; y: 290 + index * 24
        width: root.expandedW - 48; height: 24
        IslandText { y: 4; width: 150; elide: Text.ElideRight; text: e ? e.name : ""; color: root.cFg }
        Rectangle {
          x: 160; y: 9; width: 184; height: 6; radius: 3; antialiasing: true
          color: root.cFaint
          Rectangle {
            width: e ? Math.max(6, Math.min(parent.width, parent.width * e.v / root.topScale)) : 0
            height: 6; radius: 3; antialiasing: true
            color: root.cFg
          }
        }
        IslandText {
          x: 352; y: 4; width: 60
          horizontalAlignment: Text.AlignRight
          text: e ? (e.v >= 10 ? Math.round(e.v) + "%" : e.v.toFixed(1) + "%") : ""
          color: root.cBright
        }
      }
    }
  }
}
