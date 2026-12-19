import QtQuick

// Страница «Окна»: размытие, прозрачность и анимации (окон Hyprland и панелей райса). Размытие терминала не зависит от лёгкого режима (SUPER+SHIFT+P).
Flickable {
  id: pg
  property var info: ({})
  signal call(var args)
  signal refresh()
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  readonly property var openOpts: [
    { id: "pop", name: "всплытие" }, { id: "bounce", name: "с отскоком" }, { id: "zoom", name: "приближение" },
    { id: "fade", name: "плавно" }, { id: "slide", name: "скольжение" }, { id: "gnome", name: "как в GNOME" }, { id: "none", name: "без анимации" }
  ]
  readonly property var closeOpts: [
    { id: "pop", name: "сжатие" }, { id: "zoom", name: "приближение" }, { id: "fade", name: "плавно" },
    { id: "slide", name: "скольжение" }, { id: "gnome", name: "как в GNOME" }, { id: "none", name: "без анимации" }
  ]
  readonly property var wsOpts: [
    { id: "slidefade", name: "скольжение с затуханием" }, { id: "slide", name: "скольжение" }, { id: "slidevert", name: "по вертикали" },
    { id: "fade", name: "плавно" }, { id: "none", name: "без анимации" }
  ]
  readonly property var riceOpts: [
    { id: "pop", name: "всплытие" }, { id: "drop", name: "сверху" }, { id: "rise", name: "снизу" }, { id: "slide", name: "справа" },
    { id: "zoom", name: "приближение" }, { id: "bounce", name: "с отскоком" }, { id: "fade", name: "плавно" }, { id: "none", name: "без анимации" }
  ]
  readonly property var speedOpts: [{ id: "slow", name: "медленно" }, { id: "normal", name: "обычно" }, { id: "fast", name: "быстро" }]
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

    WTxt { text: "анимации окон"; font.pixelSize: 13; color: Theme.dim; topPadding: 12; bottomPadding: 4 }
    WTxt { text: "как окно появляется"; font.pixelSize: 12; color: Theme.muted; bottomPadding: 2 }
    Flow {
      width: parent.width
      spacing: 8
      Repeater {
        model: pg.openOpts
        WPill { label: modelData.name; active: (pg.info.anim_open || "pop") === modelData.id; onClicked: pg.call(["set", "anim_open", modelData.id]) }
      }
    }
    WTxt { text: "как окно закрывается"; font.pixelSize: 12; color: Theme.muted; topPadding: 8; bottomPadding: 2 }
    Flow {
      width: parent.width
      spacing: 8
      Repeater {
        model: pg.closeOpts
        WPill { label: modelData.name; active: (pg.info.anim_close || "pop") === modelData.id; onClicked: pg.call(["set", "anim_close", modelData.id]) }
      }
    }
    WTxt { text: "смена рабочего стола"; font.pixelSize: 12; color: Theme.muted; topPadding: 8; bottomPadding: 2 }
    Flow {
      width: parent.width
      spacing: 8
      Repeater {
        model: pg.wsOpts
        WPill { label: modelData.name; active: (pg.info.anim_ws || "slidefade") === modelData.id; onClicked: pg.call(["set", "anim_ws", modelData.id]) }
      }
    }

    WTxt { text: "анимации панелей и островов райса"; font.pixelSize: 13; color: Theme.dim; topPadding: 16; bottomPadding: 4 }
    WTxt { text: "как панель появляется"; font.pixelSize: 12; color: Theme.muted; bottomPadding: 2 }
    Flow {
      width: parent.width
      spacing: 8
      Repeater {
        model: pg.riceOpts
        WPill { label: modelData.name; active: (pg.info.anim_rice_open || "pop") === modelData.id; onClicked: pg.call(["set", "anim_rice_open", modelData.id]) }
      }
    }
    WTxt { text: "как панель исчезает"; font.pixelSize: 12; color: Theme.muted; topPadding: 8; bottomPadding: 2 }
    Flow {
      width: parent.width
      spacing: 8
      Repeater {
        model: pg.riceOpts
        WPill { label: modelData.name; active: (pg.info.anim_rice_close || "pop") === modelData.id; onClicked: pg.call(["set", "anim_rice_close", modelData.id]) }
      }
    }
    WTxt {
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      topPadding: 6
      text: "Быстрые настройки, лаунчер, шпаргалка, настройки, заметки, буфер, звуки, переключатель окон и выбор обоев двигаются выбранным способом. Острова растут из таблетки, поэтому для них стиль меняет характер: «всплытие» с лёгким отскоком, «с отскоком» с сильным, «приближение» быстрее, остальные плавно без отскока. Плеер и плашки громкости двигаются по-своему. Уведомления берут стиль при следующем входе в Hyprland."
    }
    WTxt { text: "скорость всех анимаций"; font.pixelSize: 12; color: Theme.muted; topPadding: 8; bottomPadding: 2 }
    Flow {
      width: parent.width
      spacing: 8
      Repeater {
        model: pg.speedOpts
        WPill { label: modelData.name; active: (pg.info.anim_speed || "normal") === modelData.id; onClicked: pg.call(["set", "anim_speed", modelData.id]) }
      }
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
