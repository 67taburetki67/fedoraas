import QtQuick

// Страница «Окна»: размытие и прозрачность. Размытие терминала не зависит от лёгкого режима (SUPER+SHIFT+P).
Flickable {
  id: pg
  property var info: ({})
  signal call(var args)
  signal refresh()
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  readonly property bool blurOn: info.blur !== "0"
  readonly property bool termBlur: info.blur_terminal !== "0"
  // «класс:значение,…» — окна, которым уже задана своя прозрачность
  readonly property var saved: {
    const m = {};
    Util.csv(info.apps).forEach(p => {
      const i = p.lastIndexOf(":");
      if (i > 0) m[p.slice(0, i)] = parseFloat(p.slice(i + 1));
    });
    return m;
  }
  // открытые сейчас окна плюс те, что уже настроены
  readonly property var names: {
    const set = {};
    Object.keys(saved).forEach(k => { set[k] = 1; });
    Util.csv(info.clients).forEach(k => { set[k] = 1; });
    return Object.keys(set).sort();
  }

  Column {
    id: col
    width: parent.width
    spacing: 4

    WTxt { text: "размытие"; font.pixelSize: 13; color: Theme.dim; bottomPadding: 4 }
    SettingsRow {
      title: "Размытие окон и панелей"
      hint: "Лёгкий режим (SUPER+SHIFT+P) выключает его на время, но выбранное здесь не меняет."
      WPill { label: pg.blurOn ? "включено" : "выключено"; active: pg.blurOn; onClicked: pg.call(["set", "blur", pg.blurOn ? "0" : "1"]) }
    }
    SettingsRow {
      title: "Размытие под терминалом"
      hint: "Отдельно от лёгкого режима: терминал остаётся полупрозрачным, но без размытия под ним. Нужно размытие вообще."
      WPill { label: pg.termBlur ? "включено" : "выключено"; active: pg.termBlur; onClicked: pg.call(["set", "blur_terminal", pg.termBlur ? "0" : "1"]) }
    }

    WTxt { text: "прозрачность"; font.pixelSize: 13; color: Theme.dim; topPadding: 12; bottomPadding: 4 }
    SettingsRow {
      title: "Активное окно"
      hint: "Общая для всех окон. Игры и видео на весь экран остаются непрозрачными."
      SettingsSlider { value: parseFloat(pg.info.opacity_active) || 0.96; onCommitted: (v) => pg.call(["set", "opacity_active", String(v)]) }
    }
    SettingsRow {
      title: "Неактивные окна"
      SettingsSlider { value: parseFloat(pg.info.opacity_inactive) || 0.88; onCommitted: (v) => pg.call(["set", "opacity_inactive", String(v)]) }
    }

    WTxt { text: "по приложениям"; font.pixelSize: 13; color: Theme.dim; topPadding: 12 }
    WTxt {
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      text: "100% — как у остальных окон, меньше — прозрачнее. Это множитель к общей прозрачности. Появляются открытые сейчас окна: открой нужное приложение и нажми «обновить»."
    }
    Repeater {
      model: pg.names
      SettingsRow {
        title: modelData
        SettingsSlider {
          value: pg.saved[modelData] !== undefined ? pg.saved[modelData] : 1
          onCommitted: (v) => { if (v >= 0.995) pg.call(["unset", "app." + modelData]); else pg.call(["set", "app." + modelData, String(v)]); }
        }
        WPill { label: "×"; visible: pg.saved[modelData] !== undefined; onClicked: pg.call(["unset", "app." + modelData]) }
      }
    }
    Row {
      spacing: 8
      topPadding: 6
      WPill { label: "обновить список окон"; onClicked: pg.refresh() }
      WPill { label: "сбросить окна"; onClicked: pg.call(["reset", "win"]) }
    }
  }
}
