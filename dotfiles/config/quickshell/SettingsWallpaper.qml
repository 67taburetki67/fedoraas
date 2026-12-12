import QtQuick

// Страница «Обои»: как меняются обои. Сами обои выбирает окно на SUPER+SHIFT+W.
Flickable {
  id: pg
  property var info: ({})
  signal call(var args)
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  readonly property bool animOn: info.wall_anim !== "0"
  readonly property string corner: info.wall_corner || "tl"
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
      hint: "Новые обои растут кругом из угла экрана; видео и GIF играют уже во время смены. Лёгкий режим (SUPER+SHIFT+P) меняет обои сразу."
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

    WTxt {
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      topPadding: 12
      text: "Обои выбираются на SUPER+SHIFT+W из папки твоей темы (~/.config/themes/wallpapers/<тема>/): что положишь туда, то и листается. Первый раз выбор случайный, дальше тема всегда возвращается к обоям, которые выбрал ты. На виртуальной машине (программный рендер) обои меняются сразу."
    }
    WPill { label: "вернуть как после установки"; onClicked: pg.call(["reset", "wall"]) }
  }
}
