import QtQuick

// Страница «Обои»: как меняются обои и часы на рабочем столе (SUPER+W) и на экране блокировки. Сами обои выбирает окно на SUPER+SHIFT+W.
Flickable {
  id: pg
  property var info: ({})
  signal call(var args)
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  readonly property bool animOn: info.wall_anim !== "0"
  readonly property string corner: info.wall_corner || "tl"
  readonly property string clockStyle: info.clock_style || "thin"
  readonly property string lockStyle: info.lock_style || "thin"
  readonly property var clockStyles: [
    { id: "thin", name: "тонкие" }, { id: "bold", name: "жирные" }, { id: "stack", name: "столбиком" },
    { id: "seconds", name: "с секундами" }, { id: "blink", name: "мигающее двоеточие" }, { id: "flip", name: "карточки" },
    { id: "ring", name: "кольцо секунд" }, { id: "analog", name: "стрелки" }, { id: "wide", name: "разреженные" }
  ]
  readonly property var lockStyles: [
    { id: "thin", name: "тонкие" }, { id: "bold", name: "жирные" }, { id: "stack", name: "столбиком" },
    { id: "seconds", name: "с секундами" }, { id: "wide", name: "разреженные" }, { id: "date", name: "дата крупно" }
  ]
  // шрифты из подборки, которые стоят в системе; пустое значение: шрифт интерфейса (JetBrains Mono)
  readonly property var fonts: Util.csv(info.fonts_avail)
  readonly property var corners: [
    { id: "tl", name: "слева сверху" },
    { id: "tr", name: "справа сверху" },
    { id: "bl", name: "слева снизу" },
    { id: "br", name: "справа снизу" },
    { id: "random", name: "случайный" }
  ]

  Column {
    id: col
    width: parent.width
    spacing: 4

    WTxt { text: "смена обоев"; font.pixelSize: 13; color: Theme.dim; bottomPadding: 4 }
    SettingsRow {
      title: "Плавная смена"
      WPill { label: pg.animOn ? "включена" : "выключена"; active: pg.animOn; onClicked: pg.call(["set", "wall_anim", pg.animOn ? "0" : "1"]) }
    }

    WTxt { text: "угол, из которого растут новые обои"; font.pixelSize: 13; color: Theme.dim; topPadding: 12 }
    Flow {
      width: parent.width
      spacing: 8
      Repeater {
        model: pg.corners
        WPill { label: modelData.name; active: pg.corner === modelData.id; onClicked: pg.call(["set", "wall_corner", modelData.id]) }
      }
    }

    WTxt { text: "часы на рабочем столе (SUPER+W)"; font.pixelSize: 13; color: Theme.dim; topPadding: 16; bottomPadding: 4 }
    Flow {
      width: parent.width
      spacing: 8
      Repeater {
        model: pg.clockStyles
        WPill { label: modelData.name; active: pg.clockStyle === modelData.id; onClicked: pg.call(["set", "clock_style", modelData.id]) }
      }
    }
    WTxt { text: "шрифт часов на рабочем столе"; font.pixelSize: 12; color: Theme.muted; topPadding: 8; bottomPadding: 2 }
    Flow {
      width: parent.width
      spacing: 8
      WPill { label: "как в интерфейсе"; active: !info.clock_font; onClicked: pg.call(["unset", "clock_font"]) }
      Repeater {
        model: pg.fonts
        WPill { label: modelData; active: info.clock_font === modelData; onClicked: pg.call(["set", "clock_font", modelData]) }
      }
    }

    WTxt { text: "часы на экране блокировки"; font.pixelSize: 13; color: Theme.dim; topPadding: 16; bottomPadding: 4 }
    Flow {
      width: parent.width
      spacing: 8
      Repeater {
        model: pg.lockStyles
        WPill { label: modelData.name; active: pg.lockStyle === modelData.id; onClicked: pg.call(["set", "lock_style", modelData.id]) }
      }
    }
    WTxt { text: "шрифт часов на экране блокировки"; font.pixelSize: 12; color: Theme.muted; topPadding: 8; bottomPadding: 2 }
    Flow {
      width: parent.width
      spacing: 8
      WPill { label: "как в интерфейсе"; active: !info.lock_font; onClicked: pg.call(["unset", "lock_font"]) }
      Repeater {
        model: pg.fonts
        WPill { label: modelData; active: info.lock_font === modelData; onClicked: pg.call(["set", "lock_font", modelData]) }
      }
    }

    WTxt {
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      topPadding: 12
      text: "Свои обои клади в ~/.config/themes/wallpapers/<тема>/ · выбор SUPER+SHIFT+W"
    }
    WPill { label: "вернуть как после установки"; onClicked: pg.call(["reset", "wall"]) }
  }
}
