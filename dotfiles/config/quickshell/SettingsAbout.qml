import QtQuick

// Страница «О системе»: версия райса, система, железо, версии оболочки. Данные даёт `rice-settings about`
// (пустые строки не показываются). Кнопка копирует то же самым текстом в буфер обмена, чтобы вставить его в вопрос на GitHub.
Flickable {
  id: pg
  property var about: ({})
  signal call(var args)
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  readonly property var rows: {
    const out = [];
    Util.csv(about["about_order"]).forEach(k => {
      const v = about["about." + k];
      if (v !== undefined && v !== "") out.push({ label: about["about_label." + k] || k, value: v });
    });
    return out;
  }

  Column {
    id: col
    width: parent.width
    spacing: 0
    WTxt { text: "что у тебя стоит: пригодится, когда пишешь про проблему"; font.pixelSize: 13; color: Theme.dim; bottomPadding: 10 }
    WTxt {
      visible: pg.rows.length === 0
      text: "считываю…"
      color: Theme.muted
      font.pixelSize: 13
    }
    Repeater {
      model: pg.rows
      Item {
        required property var modelData
        width: col.width
        height: Math.max(30, val.implicitHeight + 10)
        WTxt { x: 0; width: 170; anchors.verticalCenter: parent.verticalCenter; text: modelData.label; font.pixelSize: 13; color: Theme.dim; elide: Text.ElideRight }
        WTxt {
          id: val
          x: 180
          width: parent.width - 180
          anchors.verticalCenter: parent.verticalCenter
          text: modelData.value
          font.pixelSize: 13
          wrapMode: Text.WordWrap
        }
      }
    }
    Item { width: 1; height: 14 }
    WPill { label: "скопировать отчёт"; onClicked: pg.call(["about", "--copy"]) }
  }
}
