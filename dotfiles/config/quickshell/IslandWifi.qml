import QtQuick

// Остров «сеть»: к чему подключены (Wi-Fi или кабель), сигнал, скорость и графики за минуту, адреса и сети рядом.
// Чистый QtQuick: данные и цвета приходят снаружи, скорость считает вызывающий по счётчикам байтов (Island.qml, Util.netModel).
IslandFrame {
  id: root

  property var info: ({ radio: "none", dev: "", type: "none", ssid: "", signal: -1, rate: -1, freq: -1, sec: "", ip: "", gw: "", rxb: -1, txb: -1, nets: [] })
  property real rxSpeed: 0           // байт в секунду
  property real txSpeed: 0
  property var rxHist: []            // скорость за минуту, байт/с
  property var txHist: []

  signal radioToggle()
  signal openSettings()

  readonly property bool isWifi: info.type === "wifi"
  readonly property bool online: info.type !== "none" && info.dev !== ""
  readonly property string title: {
    if (info.type === "wifi") return info.ssid !== "" ? info.ssid : "скрытая сеть";
    if (info.type === "ethernet") return "кабель";
    if (info.type === "other") return info.dev;
    if (info.radio === "off") return "Wi-Fi выключен";
    if (info.radio === "none") return "нет данных о сети";
    return "нет подключения";
  }
  readonly property string subtitle: {
    const p = [];
    if (info.type === "wifi") {
      if (info.signal >= 0) p.push("сигнал " + info.signal + "%");
      if (info.rate > 0) p.push(info.rate + " Мбит/с");
      const b = root.band(info.freq);
      if (b !== "") p.push(b);
      p.push(info.sec !== "" ? info.sec : "без пароля");
    } else if (info.type === "ethernet" || info.type === "other") {
      p.push(info.dev);
    } else if (info.radio === "none") {
      p.push("NetworkManager не найден");
    }
    return p.join(" · ");
  }

  function peak(arr, floor) {
    let m = floor;
    const a = arr || [];
    for (let i = 0; i < a.length; i++) m = Math.max(m, Number(a[i]) || 0);
    return m;
  }

  expandedW: 460
  expandedH: 420 - bk.cut
  property var hidden: []          // ключи скрытых блоков (страница «Острова» окна настроек)
  IslandBlocks { id: bk; hidden: root.hidden; list: [{ k: "signal", h: 18 }, { k: "speed", h: 94 }, { k: "addr", h: 44 }, { k: "nearby", h: 130 }] }

  // шапка
  IslandText { x: 26; y: 16; text: "сеть"; color: root.cDim }
  IslandText {
    x: 24; y: 30
    width: root.expandedW - 48 - (root.info.radio !== "none" ? 150 : 0)
    elide: Text.ElideRight
    text: root.title
    color: root.online ? root.cBright : root.cDim
    font.pixelSize: 26
  }
  IslandText {
    x: 26; y: 68
    width: root.expandedW - 52
    elide: Text.ElideRight
    text: root.subtitle
    color: root.cDim
  }
  Rectangle {
    visible: root.info.radio !== "none"
    x: root.expandedW - 24 - width; y: 24
    width: 140; height: 30; radius: 15; antialiasing: true
    color: root.info.radio === "on" ? (toggleArea.containsMouse ? root.cFaint : root.cSurface2) : root.cBright
    border.width: 1; border.color: root.cLine
    IslandText {
      anchors.centerIn: parent
      text: root.info.radio === "on" ? "выключить Wi-Fi" : "включить Wi-Fi"
      color: root.info.radio === "on" ? root.cFg : root.cSurface
      font.pixelSize: 11
    }
    MouseArea { id: toggleArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.radioToggle() }
  }

  Item {
    y: -bk.shift("signal")
    visible: bk.shown("signal")
    // сила сигнала
    Rectangle {
      visible: root.isWifi && root.info.signal >= 0
      x: 24; y: 94; width: root.expandedW - 48; height: 6; radius: 3; antialiasing: true
      color: root.cFaint
      Rectangle {
        width: Math.max(0, Math.min(1, root.info.signal / 100)) * parent.width
        height: 6; radius: 3; antialiasing: true
        color: root.cFg
        Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
      }
    }
  }
  Item {
    y: -bk.shift("speed")
    visible: bk.shown("speed")
    // скорость: загрузка и отдача, графики за минуту
    Repeater {
      model: 2
      Item {
        id: col
        required property int index
        x: 24 + index * 216; y: 112
        width: 204; height: 84
        IslandText { y: 0; text: col.index === 0 ? "загрузка" : "отдача"; color: root.cMuted; font.pixelSize: 10 }
        IslandText { y: 12; text: root.fmtSpeed(col.index === 0 ? root.rxSpeed : root.txSpeed); color: root.cBright; font.pixelSize: 18 }
        IslandGraph {
          y: 40; width: col.width; height: 44
          values: col.index === 0 ? root.rxHist : root.txHist
          maxValue: root.peak(col.index === 0 ? root.rxHist : root.txHist, 102400)
          lineColor: root.cBright; fillColor: root.cFg; gridColor: root.cLine; dotColor: root.cBright
        }
      }
    }
  }
  Item {
    y: -bk.shift("addr")
    visible: bk.shown("addr")
    // адреса
    Repeater {
      model: [
        { l: "адрес", v: root.info.ip },
        { l: "шлюз", v: root.info.gw },
        { l: "интерфейс", v: root.info.dev }
      ]
      Item {
        required property int index
        required property var modelData
        x: 24 + index * 144; y: 206
        width: 136; height: 32
        IslandText { y: 0; text: modelData.l; color: root.cMuted; font.pixelSize: 10 }
        IslandText { y: 13; width: parent.width; elide: Text.ElideRight; text: modelData.v !== "" ? modelData.v : "—"; color: root.cFg }
      }
    }
  }
  Item {
    y: -bk.shift("nearby")
    visible: bk.shown("nearby")
    Rectangle { x: 24; y: 250; width: root.expandedW - 48; height: 1; color: root.cLine }

    // сети рядом (из списка, который уже собрал NetworkManager: радиоэфир ради этого не сканируется)
    IslandText { x: 26; y: 258; text: "сети рядом"; color: root.cMuted; font.pixelSize: 10 }
    IslandText {
      visible: root.info.nets.length === 0
      x: 24; y: 280
      text: root.info.radio === "off" ? "Wi-Fi выключен" : "список пуст"
      color: root.cMuted
    }
    Repeater {
      model: 4
      Item {
        id: row
        required property int index
        readonly property var e: (root.info.nets || [])[index]
        visible: e !== undefined
        x: 24; y: 274 + index * 24
        width: root.expandedW - 48; height: 24
        IslandText { y: 4; text: row.e && row.e.cur ? "●" : ""; color: root.cBright; font.pixelSize: 10 }
        IslandText { x: 14; y: 4; width: 190; elide: Text.ElideRight; text: row.e ? row.e.ssid : ""; color: row.e && row.e.cur ? root.cBright : root.cFg }
        IslandText { x: 208; y: 5; width: 90; elide: Text.ElideRight; text: row.e ? (row.e.sec !== "" ? "защищена" : "открытая") : ""; color: root.cMuted; font.pixelSize: 11 }
        Rectangle {
          x: 306; y: 9; width: 62; height: 6; radius: 3; antialiasing: true
          color: root.cFaint
          Rectangle {
            width: row.e ? Math.max(4, Math.min(1, row.e.signal / 100) * parent.width) : 0
            height: 6; radius: 3; antialiasing: true
            color: root.cFg
          }
        }
        IslandText { x: 372; y: 4; width: 40; horizontalAlignment: Text.AlignRight; text: row.e ? row.e.signal + "%" : ""; color: root.cBright }
      }
    }
  }
  Item {
    y: -bk.cut
    // быстрые настройки: там подключение к сети и пароли
    Rectangle {
      x: 24; y: 380
      width: 190; height: 28; radius: 14; antialiasing: true
      color: settingsArea.containsMouse ? root.cFaint : root.cSurface2
      border.width: 1; border.color: root.cLine
      IslandText { anchors.centerIn: parent; text: "подключиться к сети"; color: root.cFg; font.pixelSize: 11 }
      MouseArea { id: settingsArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openSettings() }
    }
  }
}
