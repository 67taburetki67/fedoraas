import QtQuick

// Страница «Острова»: какие островки можно открывать. Выключенный остров не открывается ни кликом, ни клавишей.
Flickable {
  id: pg
  property var info: ({})
  signal call(var args)
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  readonly property var list: [
    { id: "clock", name: "Часы", hint: "SUPER+CTRL+1, клик по часам: дата, плеер, громкость" },
    { id: "cpu", name: "Процессор", hint: "SUPER+CTRL+2, клик по cpu: нагрузка, ядра, топ процессов" },
    { id: "ram", name: "Память", hint: "SUPER+CTRL+3, клик по ram: занято, кэш, swap, топ процессов" },
    { id: "game", name: "Игровой", hint: "SUPER+CTRL+4: режим, видеокарта, микшер" },
    { id: "wifi", name: "Сеть", hint: "SUPER+CTRL+5, клик по сети: сигнал, скорость, ближайшие сети" },
    { id: "battery", name: "Батарея", hint: "SUPER+CTRL+6, клик по батарее: заряд, мощность, профиль питания" }
  ]

  Column {
    id: col
    width: parent.width
    spacing: 4
    WTxt { text: "какие острова открываются"; font.pixelSize: 13; color: Theme.dim; bottomPadding: 4 }
    Repeater {
      model: pg.list
      SettingsRow {
        title: modelData.name
        hint: modelData.hint
        WPill {
          readonly property bool on: pg.info["island_" + modelData.id] !== "0"
          label: on ? "включён" : "выключен"
          active: on
          onClicked: pg.call(["set", "island_" + modelData.id, on ? "0" : "1"])
        }
      }
    }
    WTxt {
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      topPadding: 8
      text: "Какие блоки показывать внутри каждого острова, будет следующим шагом."
    }
    WPill { label: "включить все"; onClicked: pg.call(["reset", "islands"]) }
  }
}
