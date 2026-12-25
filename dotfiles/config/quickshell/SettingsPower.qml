import QtQuick
import Quickshell
import Quickshell.Io

// Страница «Питание»: только выбор, службы (rice-lid, hypridle) перезапускает `rice-settings`.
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
      hint: !pg.hasLid ? "Датчик крышки не найден."
        : (pg.lid === "logout" ? "Выход из сеанса через 3 секунды: окна закроются."
          : (pg.lid === "lock" ? (pg.hasLock ? "" : "hyprlock не установлен: ./install.sh --with-lock") : ""))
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
      hint: !pg.hasIdle ? "hypridle не установлен: ./install.sh --with-lock" : ""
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
      hint: "Изменить: sudo sh -c 'echo 80 > /sys/class/power_supply/BAT0/charge_control_end_threshold'"
    }

    WTxt { text: "ночной режим"; font.pixelSize: 13; color: Theme.dim; topPadding: 12; bottomPadding: 4 }
    SettingsRow {
      title: "Тёплый экран"
      hint: pg.night === "no-gammastep" ? "Нужен пакет gammastep." : pg.nightMsg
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
