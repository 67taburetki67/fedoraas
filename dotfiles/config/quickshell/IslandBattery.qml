import QtQuick

// Остров «батарея»: заряд, статус и оставшееся время, мощность за минуту, износ и циклы, профиль питания.
// Чистый QtQuick: данные и цвета приходят снаружи (Island.qml, Util.batModel). Без батареи (ПК, виртуалка) остаются питание и профиль.
IslandFrame {
  id: root

  property var bat: ({ present: false, pct: 0, status: "Unknown", mw: 0, now: 0, full: 0, design: 0, health: 0, eta: -1, cycles: -1, mv: -1, limit: -1, tech: "", model: "", mfr: "", ac: false, profile: "none" })
  property var powerHist: []         // мощность за минуту, Вт

  signal profileSet(string name)
  signal openSettings()

  readonly property string statusText: {
    if (!bat.present) return "батареи нет";
    if (bat.status === "Charging") return "заряжается";
    if (bat.status === "Discharging") return "разряжается";
    if (bat.status === "Full") return "заряжена";
    if (bat.status === "Not charging") return bat.ac ? "подключена, не заряжается" : "не заряжается";
    return "статус неизвестен";
  }
  readonly property string etaText: {
    if (!bat.present) return "питание от сети";
    if (bat.status === "Discharging" && bat.eta >= 0) return "осталось " + root.fmtEta(bat.eta);
    if (bat.status === "Charging" && bat.eta >= 0) return "до полной " + root.fmtEta(bat.eta);
    if (bat.status === "Full") return "полностью заряжена";
    return "";
  }
  readonly property string wattText: (bat.mw / 1000).toFixed(1).replace(".", ",") + " Вт"

  function peak(arr, floor) {
    let m = floor;
    const a = arr || [];
    for (let i = 0; i < a.length; i++) m = Math.max(m, Number(a[i]) || 0);
    return m;
  }

  expandedW: 460
  expandedH: 412 - bk.cut
  property var hidden: []          // ключи скрытых блоков (страница «Острова» окна настроек)
  IslandBlocks { id: bk; hidden: root.hidden; list: [{ k: "charge", h: 46 }, { k: "power", h: 72 }, { k: "state", h: 94 }, { k: "profile", h: 70 }] }

  // шапка
  IslandText { x: 26; y: 16; text: "батарея"; color: root.cDim }
  IslandText { x: 24; y: 30; text: root.bat.present ? root.bat.pct + "%" : "—"; color: root.cBright; font.pixelSize: 44 }
  IslandText {
    x: root.expandedW - 24 - 270; y: 36; width: 270
    horizontalAlignment: Text.AlignRight
    elide: Text.ElideLeft
    text: root.statusText
    color: root.cBright; font.pixelSize: 16
  }
  IslandText {
    x: root.expandedW - 24 - 270; y: 60; width: 270
    horizontalAlignment: Text.AlignRight
    elide: Text.ElideLeft
    text: root.etaText
    color: root.cDim
  }

  Item {
    y: -bk.shift("charge")
    visible: bk.shown("charge")
    // заряд; чёрточка отмечает ограничение заряда, если оно задано
    Rectangle {
      visible: root.bat.present
      x: 24; y: 92; width: root.expandedW - 48; height: 14; radius: 7; antialiasing: true
      color: root.cFaint
      clip: true
      Rectangle {
        width: parent.width * root.bat.pct / 100; height: parent.height
        color: root.bat.status === "Charging" ? root.cBright : root.cFg
        Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
      }
    }
    Rectangle {
      visible: root.bat.present && root.bat.limit > 0 && root.bat.limit < 100
      x: 24 + (root.expandedW - 48) * root.bat.limit / 100 - 1; y: 89; width: 2; height: 20
      color: root.cBright
    }
    IslandText {
      visible: root.bat.present
      x: 26; y: 112
      text: root.bat.limit > 0 && root.bat.limit < 100 ? "ограничение заряда " + root.bat.limit + "%" : ""
      color: root.cMuted; font.pixelSize: 11
    }
    IslandText {
      x: root.expandedW - 24 - 200; y: 112; width: 200
      horizontalAlignment: Text.AlignRight
      text: root.bat.ac ? "питание от сети" : "питание от батареи"
      color: root.cMuted; font.pixelSize: 11
    }
  }
  Item {
    y: -bk.shift("power")
    visible: bk.shown("power")
    // мощность за минуту
    IslandGraph {
      visible: root.bat.present
      x: 24; y: 138; width: root.expandedW - 48; height: 56
      values: root.powerHist
      maxValue: root.peak(root.powerHist, 20)
      lineColor: root.cBright; fillColor: root.cFg; gridColor: root.cLine; dotColor: root.cBright
    }
    IslandText { visible: root.bat.present; x: 32; y: 142; text: "мощность · 60 с"; color: root.cMuted; font.pixelSize: 10 }
    IslandText {
      visible: root.bat.present
      x: root.expandedW - 24 - 120 - 8; y: 142; width: 120
      horizontalAlignment: Text.AlignRight
      text: root.wattText
      color: root.cBright; font.pixelSize: 11
    }
    IslandText {
      visible: !root.bat.present
      x: 26; y: 140; width: root.expandedW - 52
      wrapMode: Text.WordWrap
      text: "Батарея не найдена: компьютер работает от сети. Профиль питания можно сменить ниже."
      color: root.cMuted
    }
  }
  Item {
    y: -bk.shift("state")
    visible: bk.shown("state")
    // состояние батареи
    Repeater {
      model: root.bat.present ? [
        { l: "ёмкость", v: root.bat.design > 0 ? root.bat.health + "% · " + root.fmtWh(root.bat.full) + " из " + root.fmtWh(root.bat.design) : (root.bat.full > 0 ? root.fmtWh(root.bat.full) : "") },
        { l: "циклы заряда", v: root.bat.cycles >= 0 ? String(root.bat.cycles) : "" },
        { l: "напряжение", v: root.bat.mv > 0 ? (root.bat.mv / 1000).toFixed(2).replace(".", ",") + " В" : "" },
        { l: "модель", v: [root.bat.mfr, root.bat.model, root.bat.tech].filter(x => x !== "").join(" ") }
      ] : []
      Item {
        required property int index
        required property var modelData
        x: 24 + (index % 2) * 216; y: 210 + Math.floor(index / 2) * 44
        width: 204; height: 40
        IslandText { y: 0; text: modelData.l; color: root.cMuted; font.pixelSize: 10 }
        IslandText { y: 14; width: parent.width; elide: Text.ElideRight; text: modelData.v !== "" ? modelData.v : "—"; color: root.cFg }
      }
    }
  }
  Item {
    y: -bk.shift("profile")
    visible: bk.shown("profile")
    Rectangle { x: 24; y: 304; width: root.expandedW - 48; height: 1; color: root.cLine }

    // профиль питания (power-profiles-daemon или tuned-ppd)
    IslandText { x: 26; y: 312; text: "профиль питания"; color: root.cMuted; font.pixelSize: 10 }
    IslandText {
      visible: root.bat.profile === "none"
      x: root.expandedW - 24 - 260; y: 312; width: 260
      horizontalAlignment: Text.AlignRight
      text: "служба профилей не найдена"
      color: root.cMuted; font.pixelSize: 10
    }
    Repeater {
      model: [
        { id: "power-saver", l: "экономия" },
        { id: "balanced", l: "баланс" },
        { id: "performance", l: "мощность" }
      ]
      Rectangle {
        id: pill
        required property int index
        required property var modelData
        readonly property bool cur: root.bat.profile === modelData.id
        x: 24 + index * 140; y: 330
        width: 132; height: 28; radius: 14; antialiasing: true
        opacity: root.bat.profile === "none" ? 0.5 : 1
        color: cur ? root.cBright : (pillArea.containsMouse ? root.cFaint : root.cSurface2)
        border.width: 1; border.color: root.cLine
        IslandText { anchors.centerIn: parent; text: pill.modelData.l; color: pill.cur ? root.cSurface : root.cFg; font.pixelSize: 11 }
        MouseArea {
          id: pillArea
          anchors.fill: parent; enabled: root.bat.profile !== "none"; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
          onClicked: root.profileSet(pill.modelData.id)
        }
      }
    }
  }
  Item {
    y: -bk.cut
    // остальное: яркость, Wi-Fi, Bluetooth — в быстрых настройках
    Rectangle {
      x: 24; y: 374
      width: 170; height: 28; radius: 14; antialiasing: true
      color: settingsArea.containsMouse ? root.cFaint : root.cSurface2
      border.width: 1; border.color: root.cLine
      IslandText { anchors.centerIn: parent; text: "быстрые настройки"; color: root.cFg; font.pixelSize: 11 }
      MouseArea { id: settingsArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openSettings() }
    }
  }
}
