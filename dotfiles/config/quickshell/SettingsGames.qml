import QtQuick

// Страница «Игры»: из чего состоит игровой режим (SUPER+G и сам при запуске игры). Каждую часть можно выключить.
// Сама ничего не делает: шлёт `rice-settings set game_…`, а тот зовёт `game refresh`, если режим уже включён.
Flickable {
  id: pg
  property var info: ({})
  signal call(var args)
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  readonly property var parts: [
    { key: "game_lite", title: "Лёгкий режим" },
    { key: "game_perf", title: "Производительность" },
    { key: "game_vrr", title: "VRR в полноэкранных играх" },
    { key: "game_dnd", title: "Не беспокоить" },
    { key: "game_awake", title: "Не гасить экран" }
  ]

  Column {
    id: col
    width: parent.width
    spacing: 4

    WTxt { text: "когда включать"; font.pixelSize: 13; color: Theme.dim; bottomPadding: 4 }
    SettingsRow {
      id: auto
      readonly property bool on: pg.info.game_auto !== "0"
      title: "Сам, когда открыта игра"
      WPill { label: auto.on ? "включено" : "выключено"; active: auto.on; onClicked: pg.call(["set", "game_auto", auto.on ? "0" : "1"]) }
    }

    WTxt { text: "что делает режим"; font.pixelSize: 13; color: Theme.dim; topPadding: 12; bottomPadding: 4 }
    Repeater {
      model: pg.parts
      SettingsRow {
        id: line
        readonly property bool on: pg.info[modelData.key] !== "0"
        title: modelData.title
        WPill { label: line.on ? "включено" : "выключено"; active: line.on; onClicked: pg.call(["set", modelData.key, line.on ? "0" : "1"]) }
      }
    }
  }
}
