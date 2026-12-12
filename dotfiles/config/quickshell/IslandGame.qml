import QtQuick

// Игровой остров: состояние игрового режима, cpu, видеокарта и её память, ram, графики за минуту и микшер:
// общая громкость, громкость каждого приложения, микрофон и приглушение. Чистый QtQuick: данные и цвета приходят снаружи.
IslandFrame {
  id: root

  property string gameMode: "off"        // off, manual или auto
  property int cpuPct: 0
  property int cpuTemp: 0
  property var cpuHist: []
  property var gpu: ({ vendor: "none", name: "", state: "nodata", hybrid: false, pct: -1, temp: -1, vramUsed: -1, vramTotal: -1, power: -1, clock: -1 })
  property var gpuHist: []
  property int ramPct: 0
  property real ramTotal: 0              // КБ
  property real ramUsed: 0               // КБ
  // звук
  property int masterVol: 0
  property bool masterMuted: false
  property string mic: "none"            // on, muted или none
  property bool duck: false
  property var apps: []                  // [{ id, name, vol, mute, chat }]
  readonly property bool dragging: sliderActive
  property bool sliderActive: false

  signal gameToggle()
  signal micToggle()
  signal duckToggle()
  signal masterSet(int pct)
  signal masterMute()
  signal appSet(string appId, int pct)
  signal appMute(string appId)

  readonly property bool gameOn: gameMode !== "off"
  readonly property bool gpuAsleep: gpu.state === "asleep"
  // игра идёт, а дискретная видеокарта спит: значит, игра на встроенной графике
  readonly property bool wrongGpu: gameOn && gpu.hybrid && gpuAsleep
  readonly property string gpuLine: {
    if (wrongGpu) return "дискретная видеокарта спит: игра, похоже, идёт на встроенной. В параметрах запуска игры в Steam: prime-run %command%";
    if (gpu.state === "asleep") return "видеокарта спит (экономит батарею), пока ей нечего делать";
    if (gpu.name === "") return "";
    return gpu.name + (gpu.clock > 0 ? " · " + gpu.clock + " МГц" : "");
  }

  function clampPct(v) { return Math.max(0, Math.min(100, Math.round(v))); }
  function gib(mib) { return (mib / 1024).toFixed(1) + " ГиБ"; }

  // четыре показателя: подпись, крупное значение, доля для полоски, пояснение справа
  readonly property var blocks: [
    { l: "cpu", v: cpuPct + "%", f: cpuPct / 100, s: cpuTemp > 0 ? cpuTemp + " °C" : "" },
    { l: "gpu",
      v: gpuAsleep ? "спит" : (gpu.pct >= 0 ? gpu.pct + "%" : "—"),
      f: gpu.pct >= 0 ? gpu.pct / 100 : 0,
      s: [gpu.temp > 0 ? gpu.temp + " °C" : "", gpu.power > 0 ? gpu.power + " Вт" : ""].filter(x => x !== "").join(" · ") },
    { l: "видеопамять",
      v: gpu.vramUsed >= 0 ? gib(gpu.vramUsed) : "—",
      f: (gpu.vramUsed >= 0 && gpu.vramTotal > 0) ? Math.min(1, gpu.vramUsed / gpu.vramTotal) : 0,
      s: gpu.vramTotal > 0 ? "из " + gib(gpu.vramTotal) : "" },
    { l: "ram",
      v: ramPct + "%",
      f: ramPct / 100,
      s: ramTotal > 0 ? fmtKb(ramUsed) + " из " + fmtKb(ramTotal) : "" }
  ]

  expandedW: 468
  expandedH: 532 - bk.cut
  property var hidden: []          // ключи скрытых блоков (страница «Острова» окна настроек)
  IslandBlocks { id: bk; hidden: root.hidden; list: [{ k: "metrics", h: 146 }, { k: "graphs", h: 88 }, { k: "sound", h: 194 }] }

  // шапка
  IslandText { x: 26; y: 16; text: "игровой режим"; color: root.cDim }
  IslandText { x: 24; y: 32; text: root.gameOn ? "включён" : "выключен"; color: root.gameOn ? root.cBright : root.cDim; font.pixelSize: 30 }
  IslandText {
    x: 26; y: 74
    width: root.expandedW - 52
    elide: Text.ElideRight
    text: root.gameMode === "auto" ? "включился сам: открыта игра" : (root.gameMode === "manual" ? "включён вручную (SUPER+G выключит)" : "SUPER+G или сам, когда запустится игра из Steam")
    color: root.cMuted
    font.pixelSize: 11
  }
  Rectangle {
    x: root.expandedW - 24 - width; y: 26
    width: 124; height: 34; radius: 17; antialiasing: true
    color: root.gameOn ? root.cBright : (gameArea.containsMouse ? root.cFaint : root.cSurface2)
    border.width: 1; border.color: root.cLine
    IslandText { anchors.centerIn: parent; text: root.gameOn ? "выключить" : "включить"; color: root.gameOn ? root.cSurface : root.cFg }
    MouseArea { id: gameArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.gameToggle() }
  }

  Item {
    y: -bk.shift("metrics")
    visible: bk.shown("metrics")
    // показатели: два в ряд
    Repeater {
      model: 4
      Item {
        id: blk
        required property int index
        readonly property var b: root.blocks[index]
        x: 24 + (index % 2) * 216
        y: 104 + Math.floor(index / 2) * 70
        width: 204; height: 62
        IslandText { y: 0; text: blk.b.l; color: root.cMuted; font.pixelSize: 10 }
        IslandText { y: 12; text: blk.b.v; color: root.cBright; font.pixelSize: 22 }
        IslandText {
          y: 20; width: blk.width
          horizontalAlignment: Text.AlignRight
          elide: Text.ElideLeft
          text: blk.b.s
          color: root.cDim; font.pixelSize: 11
        }
        Rectangle {
          y: 48; width: blk.width; height: 6; radius: 3; antialiasing: true
          color: root.cFaint
          Rectangle {
            width: Math.max(0, Math.min(1, blk.b.f)) * parent.width
            height: 6; radius: 3; antialiasing: true
            color: root.cFg
            Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
          }
        }
      }
    }
  }
  Item {
    y: -bk.shift("graphs")
    visible: bk.shown("graphs")
    // графики за минуту
    IslandGraph {
      x: 24; y: 250; width: 204; height: 44
      values: root.cpuHist
      lineColor: root.cBright; fillColor: root.cFg; gridColor: root.cLine; dotColor: root.cBright
    }
    IslandText { x: 30; y: 252; text: "cpu · 60 с"; color: root.cMuted; font.pixelSize: 10 }
    IslandGraph {
      x: 240; y: 250; width: 204; height: 44
      values: root.gpuHist
      lineColor: root.cBright; fillColor: root.cFg; gridColor: root.cLine; dotColor: root.cBright
    }
    IslandText { x: 246; y: 252; text: "gpu · 60 с"; color: root.cMuted; font.pixelSize: 10 }

    // подсказка про видеокарту
    IslandText {
      x: 26; y: 302
      width: root.expandedW - 52; height: 30
      wrapMode: Text.WordWrap
      maximumLineCount: 2
      elide: Text.ElideRight
      text: root.gpuLine
      color: root.wrongGpu ? root.cBright : root.cMuted
      font.pixelSize: 11
    }
  }
  Item {
    y: -bk.shift("sound")
    visible: bk.shown("sound")
    Rectangle { x: 24; y: 338; width: root.expandedW - 48; height: 1; color: root.cLine }

    // звук
    IslandText { x: 26; y: 352; text: "звук"; color: root.cMuted; font.pixelSize: 10 }
    Row {
      x: root.expandedW - 24 - width; y: 344
      spacing: 8
      Rectangle {
        width: 150; height: 28; radius: 14; antialiasing: true
        color: root.mic === "muted" ? root.cBright : (micArea.containsMouse ? root.cFaint : root.cSurface2)
        border.width: 1; border.color: root.cLine
        opacity: root.mic === "none" ? 0.5 : 1
        IslandText {
          anchors.centerIn: parent
          text: root.mic === "muted" ? "микрофон выключен" : (root.mic === "on" ? "микрофон включён" : "нет микрофона")
          color: root.mic === "muted" ? root.cSurface : root.cFg
          font.pixelSize: 11
        }
        MouseArea { id: micArea; anchors.fill: parent; enabled: root.mic !== "none"; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.micToggle() }
      }
      Rectangle {
        width: 112; height: 28; radius: 14; antialiasing: true
        color: root.duck ? root.cBright : (duckArea.containsMouse ? root.cFaint : root.cSurface2)
        border.width: 1; border.color: root.cLine
        IslandText { anchors.centerIn: parent; text: "приглушить"; color: root.duck ? root.cSurface : root.cFg; font.pixelSize: 11 }
        MouseArea { id: duckArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.duckToggle() }
      }
    }

    // строки микшера: 0 это общая громкость, 1..4 приложения
    Repeater {
      model: 5
      Item {
        id: row
        required property int index
        readonly property var d: index === 0
          ? ({ id: "", name: "общая", vol: root.masterVol, mute: root.masterMuted, chat: false })
          : (root.apps[index - 1] !== undefined ? root.apps[index - 1] : null)
        property int dragVal: -1
        readonly property int shown: dragVal >= 0 ? dragVal : (d !== null ? d.vol : 0)
        readonly property bool dead: d !== null && d.mute
        x: 24; y: 384 + index * 28
        width: root.expandedW - 48; height: 28
        visible: d !== null

        IslandText {
          y: 6; width: 110
          elide: Text.ElideRight
          text: row.d !== null ? row.d.name : ""
          color: row.dead ? root.cMuted : (nameArea.containsMouse ? root.cBright : root.cFg)
          font.strikeout: row.dead
          MouseArea {
            id: nameArea
            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: { if (row.index === 0) root.masterMute(); else root.appMute(row.d.id); }
          }
        }
        Item {
          id: track
          x: 122; width: parent.width - 122 - 48; height: 28
          Rectangle { id: trk; width: parent.width; height: 6; radius: 3; antialiasing: true; anchors.verticalCenter: parent.verticalCenter; color: root.cFaint }
          Rectangle {
            height: 6; radius: 3; antialiasing: true; anchors.verticalCenter: parent.verticalCenter
            width: (row.dead || row.shown <= 0) ? 0 : Math.max(6, trk.width * Math.min(100, row.shown) / 100)
            color: (sl.pressed || sl.containsMouse) ? root.cBright : root.cFg
          }
          Rectangle {
            width: (sl.pressed || sl.containsMouse) ? 14 : 10; height: width; radius: width / 2; antialiasing: true
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(trk.width - width, (row.dead ? 0 : trk.width * Math.min(100, row.shown) / 100) - width / 2))
            color: root.cBright
            border.width: 2; border.color: Qt.rgba(root.cSurface.r, root.cSurface.g, root.cSurface.b, 1)
          }
          MouseArea {
            id: sl
            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            function put(mx) {
              const v = root.clampPct(mx / width * 100);
              row.dragVal = v;
              if (row.index === 0) root.masterSet(v); else root.appSet(row.d.id, v);
            }
            onPressed: mouse => { root.sliderActive = true; put(mouse.x); }
            onPositionChanged: mouse => { if (pressed) put(mouse.x); }
            onReleased: { root.sliderActive = false; row.dragVal = -1; }
            onCanceled: { root.sliderActive = false; row.dragVal = -1; }
          }
        }
        IslandText {
          x: parent.width - 44; y: 6; width: 44
          horizontalAlignment: Text.AlignRight
          text: row.dead ? "—" : row.shown + "%"
          color: row.dead ? root.cMuted : root.cBright
        }
      }
    }
    IslandText {
      visible: root.apps.length === 0
      x: 26; y: 418
      text: "ни одно приложение сейчас не играет звук"
      color: root.cMuted; font.pixelSize: 11
    }
  }
}
