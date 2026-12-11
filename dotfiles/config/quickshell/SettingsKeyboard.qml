import QtQuick

// Страница «Клавиатура»: какие раскладки есть и чем переключаться. Данные приходят от rice-settings dump,
// действия уходят сигналом call(["set", ключ, значение]) наружу.
Flickable {
  id: pg
  property var info: ({})
  signal call(var args)
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  readonly property var chosen: Util.csv(info.kb_layouts)
  readonly property var order: {
    const o = Util.csv(info.lay_order);
    chosen.forEach(c => { if (o.indexOf(c) < 0) o.push(c); });
    return o;
  }
  function toggleLayout(id) {
    const l = chosen.slice();
    const i = l.indexOf(id);
    if (i >= 0) { if (l.length <= 1) return; l.splice(i, 1); }
    else { if (l.length >= 4) return; l.push(id); }
    call(["set", "kb_layouts", l.join(",")]);
  }

  Column {
    id: col
    width: parent.width
    spacing: 10

    WTxt { text: "раскладки"; font.pixelSize: 13; color: Theme.dim }
    Flow {
      width: parent.width
      spacing: 8
      Repeater {
        model: pg.order
        WPill {
          label: modelData + "  " + (pg.info["lay." + modelData] || "")
          active: pg.chosen.indexOf(modelData) >= 0
          onClicked: pg.toggleLayout(modelData)
        }
      }
    }
    WTxt {
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      text: "Сейчас: " + pg.chosen.join(" → ") + ". Первая раскладка включена по умолчанию, порядок — как нажимал. От одной до четырёх. Нужной нет в списке: rice-settings set kb_layouts us,ru,код"
    }

    WTxt { text: "чем переключать"; font.pixelSize: 13; color: Theme.dim; topPadding: 10 }
    Flow {
      width: parent.width
      spacing: 8
      Repeater {
        model: Util.csv(pg.info.toggle_order)
        WPill {
          label: pg.info["toggle." + modelData] || modelData
          active: pg.info.kb_toggle === modelData
          onClicked: pg.call(["set", "kb_toggle", modelData])
        }
      }
    }
    WTxt {
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      text: "Shift в играх нужен для бега, поэтому его сочетание можно сменить на Super + Пробел. Caps Lock в этом режиме переключает язык, а не включает заглавные. Кликом по значку языка в Waybar переключается всегда."
    }
    WPill { label: "вернуть как после установки"; onClicked: pg.call(["reset", "kb"]) }
  }
}
