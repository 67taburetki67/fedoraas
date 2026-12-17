import QtQuick

// Страница «Мышь и тачпад»: скорость и ускорение мыши, прокрутка, левая рука, жесты и клики тачпада.
// Всё решает `rice-settings` (ключи mouse_*, scroll_speed, tp_*): здесь только выбор, настройки применяются сразу.
// Чего не выбрано, то умолчание Hyprland; строки в ~/.config/hypr/user.lua по-прежнему сильнее.
Flickable {
  id: pg
  property var info: ({})
  signal call(var args)
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  readonly property string speed: info.mouse_speed || "0"
  readonly property string accel: info.mouse_accel || "adaptive"
  readonly property string scrollv: info.scroll_speed || "1"
  readonly property bool hasPad: info.input_has_touchpad === "yes"
  readonly property var speedChoices: [
    { id: "-0.5", name: "медленно" },
    { id: "-0.25", name: "чуть медленнее" },
    { id: "0", name: "как есть" },
    { id: "0.25", name: "чуть быстрее" },
    { id: "0.5", name: "быстро" }
  ]
  readonly property var scrollChoices: [
    { id: "0.5", name: "0.5×" },
    { id: "1", name: "1× как есть" },
    { id: "1.5", name: "1.5×" },
    { id: "2", name: "2×" },
    { id: "3", name: "3×" }
  ]
  function on(k) { return info[k] === "1"; }
  function flip(k) { call(["set", k, on(k) ? "0" : "1"]); }
  // число из настроек может прийти как «0.50»: сравниваем как числа
  function same(a, b) { return Math.abs(parseFloat(a) - parseFloat(b)) < 0.001; }

  Column {
    id: col
    width: parent.width
    spacing: 4

    WTxt { text: "мышь"; font.pixelSize: 13; color: Theme.dim; bottomPadding: 4 }
    SettingsRow {
      title: "Скорость курсора"
      hint: "Сдвиг от привычной скорости: минус медленнее, плюс быстрее."
    }
    Flow {
      x: 16
      width: parent.width - 16
      spacing: 6
      bottomPadding: 8
      Repeater {
        model: pg.speedChoices
        WPill {
          u: 0.9
          label: modelData.name
          active: pg.same(pg.speed, modelData.id)
          onClicked: pg.call(["set", "mouse_speed", modelData.id])
        }
      }
    }
    SettingsRow {
      title: "Ускорение курсора"
      hint: pg.accel === "flat" ? "Плоская: курсор идёт ровно за рукой, как нужно в играх."
        : "Как в системе: чем быстрее двигаешь мышь, тем дальше уходит курсор."
      WPill { label: "как в системе"; active: pg.accel !== "flat"; onClicked: pg.call(["set", "mouse_accel", "adaptive"]) }
      WPill { label: "плоская"; active: pg.accel === "flat"; onClicked: pg.call(["set", "mouse_accel", "flat"]) }
    }
    SettingsRow {
      title: "Левая рука"
      hint: "Левая и правая кнопки меняются местами (у мыши и у тачпада)."
      WPill { label: pg.on("mouse_left") ? "включено" : "выключено"; active: pg.on("mouse_left"); onClicked: pg.flip("mouse_left") }
    }

    WTxt { text: "прокрутка"; font.pixelSize: 13; color: Theme.dim; topPadding: 12; bottomPadding: 4 }
    SettingsRow {
      title: "Скорость прокрутки"
      hint: "Множитель для колеса мыши и двух пальцев на тачпаде."
    }
    Flow {
      x: 16
      width: parent.width - 16
      spacing: 6
      bottomPadding: 8
      Repeater {
        model: pg.scrollChoices
        WPill {
          u: 0.9
          label: modelData.name
          active: pg.same(pg.scrollv, modelData.id)
          onClicked: pg.call(["set", "scroll_speed", modelData.id])
        }
      }
    }

    WTxt { text: "тачпад"; font.pixelSize: 13; color: Theme.dim; topPadding: 12; bottomPadding: 4 }
    WTxt {
      visible: !pg.hasPad
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      bottomPadding: 6
      text: "Тачпада в системе не видно (это стационарный компьютер или ядро его не показывает). Настройки всё равно сохранятся."
    }
    SettingsRow {
      title: "Прокрутка как на телефоне"
      hint: "Два пальца вниз двигают страницу вверх (натуральная прокрутка)."
      WPill { label: pg.on("tp_natural") ? "включено" : "выключено"; active: pg.on("tp_natural"); onClicked: pg.flip("tp_natural") }
    }
    SettingsRow {
      title: "Касание как клик"
      hint: "Лёгкое касание тачпада работает как нажатие."
      WPill { label: pg.on("tp_tap") ? "включено" : "выключено"; active: pg.on("tp_tap"); onClicked: pg.flip("tp_tap") }
    }
    SettingsRow {
      title: "Клик двумя и тремя пальцами"
      hint: "Нажатие двумя пальцами — правая кнопка, тремя — средняя, где бы ни нажал на тачпад."
      WPill { label: pg.on("tp_clickfinger") ? "включено" : "выключено"; active: pg.on("tp_clickfinger"); onClicked: pg.flip("tp_clickfinger") }
    }
    SettingsRow {
      title: "Отключать при печати"
      hint: "Пока печатаешь, тачпад не реагирует: ладонь не сдвинет курсор."
      WPill { label: pg.on("tp_dwt") ? "включено" : "выключено"; active: pg.on("tp_dwt"); onClicked: pg.flip("tp_dwt") }
    }
    SettingsRow {
      title: "Три пальца влево и вправо: стол"
      hint: "Листает рабочие столы. Жест новый и на живом железе не проверялся: не заработал, выключи, остальное это не затронет."
      WPill { label: pg.on("tp_gesture") ? "включено" : "выключено"; active: pg.on("tp_gesture"); onClicked: pg.flip("tp_gesture") }
    }

    WTxt {
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: Theme.muted
      topPadding: 8
      text: "Что не выбрано здесь, остаётся как в Hyprland. Свои строки в ~/.config/hypr/user.lua сильнее этих настроек. Из терминала: rice-settings set tp_natural 1."
    }
    Item { width: 1; height: 8 }
    WPill { label: "вернуть по умолчанию"; onClicked: pg.call(["reset", "input"]) }
  }
}
