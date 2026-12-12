import QtQuick

// Страница «Острова»: какие островки открываются и какие блоки в них показывать. Выключенный остров не открывается
// ни кликом, ни клавишей; скрытый блок исчезает, остров становится ниже.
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
  // «graph:График,top:Топ» в [{ id, name }]
  function blocksOf(island) {
    return Util.csv(info["blk." + island]).map(p => {
      const i = p.indexOf(":");
      return { id: p.slice(0, i), name: p.slice(i + 1) };
    });
  }
  function toggleBlock(island, block) {
    const hid = Util.csv(info["hide_" + island]);
    const i = hid.indexOf(block);
    if (i >= 0) hid.splice(i, 1); else hid.push(block);
    call(["set", "hide_" + island, hid.join(",")]);
  }

  Column {
    id: col
    width: parent.width
    spacing: 2
    WTxt { text: "какие острова открываются и что в них показывать"; font.pixelSize: 13; color: Theme.dim; bottomPadding: 4 }
    Repeater {
      model: pg.list
      Column {
        id: isl
        required property var modelData
        width: col.width
        spacing: 0
        readonly property bool on: pg.info["island_" + modelData.id] !== "0"
        readonly property var hid: Util.csv(pg.info["hide_" + modelData.id])
        SettingsRow {
          title: isl.modelData.name
          hint: isl.modelData.hint
          WPill {
            label: isl.on ? "включён" : "выключен"
            active: isl.on
            onClicked: pg.call(["set", "island_" + isl.modelData.id, isl.on ? "0" : "1"])
          }
        }
        Flow {
          width: parent.width - 16
          x: 16
          spacing: 6
          opacity: isl.on ? 1 : 0.4
          bottomPadding: 10
          Repeater {
            model: pg.blocksOf(isl.modelData.id)
            WPill {
              u: 0.85
              label: modelData.name
              active: isl.hid.indexOf(modelData.id) < 0
              onClicked: pg.toggleBlock(isl.modelData.id, modelData.id)
            }
          }
        }
      }
    }
    WTxt {
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      topPadding: 4
      text: "Подсвеченный блок показывается, нажатие скрывает его, и всё ниже поднимается. Шапка острова (число, переключатели) всегда на месте."
    }
    WPill { label: "показывать всё"; onClicked: pg.call(["reset", "islands"]) }
  }
}
