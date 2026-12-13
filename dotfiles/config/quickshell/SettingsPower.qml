import QtQuick
import Quickshell
import Quickshell.Io

// Страница «Питание»: что делает закрытая крышка, когда гаснет экран, ограничение заряда (если ядро его умеет).
// Службы (`rice-lid`, hypridle) запускает и перезапускает `rice-settings`, здесь только выбор. Блокировки экрана тут нет:
// она ручная (быстрые настройки SUPER+N или лаунчер), поэтому экран гаснет, но не запирается.
Flickable {
  id: pg
  property var info: ({})
  signal call(var args)
  contentWidth: width
  contentHeight: col.height + 24
  clip: true

  readonly property string lid: info.power_lid || "logout"
  readonly property string off: info.power_screen_off || "5"
  readonly property bool hasLid: info.power_has_lid === "yes"
  readonly property bool hasIdle: info.power_has_idle === "yes"
  readonly property bool hasLock: info.power_has_lock === "yes"
  readonly property string charge: info.power_charge_limit || ""
  readonly property var lidChoices: [
    { id: "logout", name: "выйти из сеанса" },
    { id: "lock", name: "заблокировать" },
    { id: "system", name: "решает система" }
  ]
  readonly property var offChoices: ["0", "3", "5", "10", "15", "30"]
  // ночной режим: только вручную (команда `nightlight`, gammastep), сам не включается ни по времени, ни при входе
  property string night: "off"
  property string nightMsg: ""
  readonly property string nightBin: Quickshell.env("HOME") + "/.local/bin/nightlight"
  readonly property var nightChoices: ["4500", "3500", "2700"]
  function nightRun(args) { nightMsg = ""; nl.command = [nightBin].concat(args); nl.running = false; nl.running = true; }
  onVisibleChanged: { if (visible && !nlStat.running) nlStat.running = true; }
  Process {
    id: nlStat
    command: [pg.nightBin, "status"]
    stdout: StdioCollector { onStreamFinished: pg.night = text.trim() }
  }
  Process {
    id: nl
    stdout: StdioCollector { id: nlOut }
    stderr: StdioCollector { id: nlErr }
    onExited: (code) => {
      pg.nightMsg = (code === 0 ? "" : nlErr.text.trim().split("\n")[0]);
      nlStat.running = true;
    }
  }

  Column {
    id: col
    width: parent.width
    spacing: 4

    WTxt { text: "крышка ноутбука"; font.pixelSize: 13; color: Theme.dim; bottomPadding: 4 }
    SettingsRow {
      title: "При закрытии крышки"
      hint: !pg.hasLid ? "Датчика крышки нет: это не ноутбук или ядро его не показывает (ls /proc/acpi/button/lid)."
        : (pg.lid === "logout" ? "Уведомление и 3 секунды, чтобы открыть обратно, потом выход из сеанса: окна закроются. С внешним монитором крышка ничего не делает."
          : (pg.lid === "lock" ? (pg.hasLock ? "Экран блокируется, работа продолжается. С внешним монитором крышка ничего не делает." : "hyprlock не установлен: ./install.sh --with-lock")
            : "Райс не вмешивается: решает systemd-logind (обычно сон)."))
    }
    Flow {
      x: 16
      width: parent.width - 16
      spacing: 6
      bottomPadding: 8
      Repeater {
        model: pg.lidChoices
        WPill {
          u: 0.9
          label: modelData.name
          active: pg.lid === modelData.id
          onClicked: pg.call(["set", "power_lid", modelData.id])
        }
      }
    }

    WTxt { text: "экран"; font.pixelSize: 13; color: Theme.dim; topPadding: 12; bottomPadding: 4 }
    SettingsRow {
      title: "Гасить экран при простое"
      hint: !pg.hasIdle ? "hypridle не установлен: ./install.sh --with-lock (поставит и hyprlock). Блокировки нет, экран только гаснет."
        : "Через сколько минут без движений мыши и клавиш. Видео и игры экран не гасят. Блокировки нет, экран только гаснет."
    }
    Flow {
      x: 16
      width: parent.width - 16
      spacing: 6
      bottomPadding: 8
      Repeater {
        model: pg.offChoices
        WPill {
          u: 0.9
          label: modelData === "0" ? "не гасить" : modelData + " мин"
          active: pg.off === modelData
          onClicked: pg.call(["set", "power_screen_off", modelData])
        }
      }
    }

    WTxt { visible: pg.charge !== ""; text: "батарея"; font.pixelSize: 13; color: Theme.dim; topPadding: 12; bottomPadding: 4 }
    SettingsRow {
      visible: pg.charge !== ""
      title: "Ограничение заряда: " + pg.charge + "%"
      hint: "Ядро это умеет. Изменить нужны права администратора: sudo sh -c 'echo 80 > /sys/class/power_supply/BAT0/charge_control_end_threshold' (путь у тебя может отличаться, после перезагрузки сбрасывается)."
    }

    WTxt { text: "ночной режим"; font.pixelSize: 13; color: Theme.dim; topPadding: 12; bottomPadding: 4 }
    SettingsRow {
      title: "Тёплый экран"
      hint: pg.night === "no-gammastep" ? "Нужен пакет gammastep: sudo dnf install gammastep. Включается только вручную, по расписанию и при входе не включается."
        : (pg.nightMsg !== "" ? pg.nightMsg : "Включается только вручную, по расписанию и при входе не включается; после перезагрузки выключен. Из терминала: nightlight on 3500 | off.")
    }
    Flow {
      x: 16
      width: parent.width - 16
      spacing: 6
      bottomPadding: 8
      WPill { u: 0.9; label: "выкл"; active: pg.night === "off"; onClicked: pg.nightRun(["off"]) }
      Repeater {
        model: pg.nightChoices
        WPill {
          u: 0.9
          label: modelData + " К"
          active: pg.night === "on " + modelData
          onClicked: pg.nightRun(["on", modelData])
        }
      }
    }

    Item { width: 1; height: 8 }
    WPill { label: "вернуть по умолчанию"; onClicked: pg.call(["reset", "power"]) }
  }
}
