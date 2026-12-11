import QtQuick

// Страница «Панель»: модули Waybar. Стрелки двигают модуль внутри своей части панели, «−» убирает,
// «+ лево / центр / право» добавляет из списка внизу. Перетаскивание мышью будет позже.
Flickable {
  id: pg
  property var info: ({})
  signal call(var args)
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  readonly property var zones: [
    { id: "left", name: "слева" },
    { id: "center", name: "по центру" },
    { id: "right", name: "справа" }
  ]
  function modName(id) { return info["mod." + id] || id; }

  Column {
    id: col
    width: parent.width
    spacing: 8

    Repeater {
      model: pg.zones
      Column {
        id: zone
        width: col.width
        spacing: 6
        readonly property var mods: Util.csv(pg.info["bar_" + modelData.id])
        WTxt { text: modelData.name; font.pixelSize: 13; color: Theme.dim }
        WTxt { text: "пусто"; font.pixelSize: 11; color: Theme.muted; visible: zone.mods.length === 0 }
        Flow {
          width: parent.width
          spacing: 8
          Repeater {
            model: zone.mods
            Rectangle {
              width: chip.implicitWidth + 12
              height: 38
              radius: 12
              color: Theme.surface
              border.color: Theme.line
              Row {
                id: chip
                anchors.centerIn: parent
                spacing: 4
                WPill { u: 0.8; label: "‹"; onClicked: pg.call(["bar", "shift", modelData, "-1"]) }
                WTxt { text: pg.modName(modelData); font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
                WPill { u: 0.8; label: "›"; onClicked: pg.call(["bar", "shift", modelData, "+1"]) }
                WPill { u: 0.8; label: "−"; onClicked: pg.call(["bar", "rm", modelData]) }
              }
            }
          }
        }
      }
    }

    WTxt { text: "не на панели"; font.pixelSize: 13; color: Theme.dim; topPadding: 8 }
    WTxt { text: "всё уже на панели"; font.pixelSize: 11; color: Theme.muted; visible: Util.csv(pg.info.bar_off).length === 0 }
    Flow {
      width: parent.width
      spacing: 8
      Repeater {
        model: Util.csv(pg.info.bar_off)
        Rectangle {
          width: offRow.implicitWidth + 12
          height: 38
          radius: 12
          color: Theme.surface
          border.color: Theme.line
          Row {
            id: offRow
            anchors.centerIn: parent
            spacing: 4
            WTxt { text: pg.modName(modelData); font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter; rightPadding: 4 }
            WPill { u: 0.8; label: "+ слева"; onClicked: pg.call(["bar", "add", modelData, "left"]) }
            WPill { u: 0.8; label: "+ центр"; onClicked: pg.call(["bar", "add", modelData, "center"]) }
            WPill { u: 0.8; label: "+ справа"; onClicked: pg.call(["bar", "add", modelData, "right"]) }
          }
        }
      }
    }
    WTxt {
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      topPadding: 6
      text: "После каждого изменения панель перезапускается на секунду. Звук: колесо меняет громкость, правый клик глушит. Яркость: колесо меняет яркость. Трей: значки программ вроде Steam и Discord."
    }
    WPill { label: "вернуть панель как после установки"; onClicked: pg.call(["reset", "bar"]) }
  }
}
