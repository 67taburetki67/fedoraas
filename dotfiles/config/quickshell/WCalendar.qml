import QtQuick

// Календарь. Стрелки листают месяцы, клик по названию возвращает на сегодня, клик по дню выбирает его.
// Под сеткой: поле «событие на выбранный день» (Enter добавляет), список событий выбранного дня
// (если день не выбран, то ближайшие три); × удаляет событие. События лежат в ~/.config/quickshell/events.txt,
// строка «ГГГГ-ММ-ДД текст»; руками править файл тоже можно (чужие строки и комментарии не трогаются).
Item {
  id: w
  property var sh
  property int mo: 0          // сдвиг показываемого месяца относительно текущего
  property string selKey: ""  // выбранный день «ГГГГ-ММ-ДД» или пусто
  readonly property real u: Math.max(0.5, Math.min(width / 310, height / 400))
  readonly property real m: 16 * u
  readonly property real evH: height > 300 ? 112 * u : 0
  readonly property real gridY: m + 46 * u
  readonly property real rowH: Math.max(14, (height - gridY - evH - m) / 6)
  readonly property real cw: (width - 2 * m) / 7
  readonly property date view: new Date(sh.now.getFullYear(), sh.now.getMonth() + mo, 1)
  readonly property int firstDay: (view.getDay() + 6) % 7
  readonly property int dim: new Date(view.getFullYear(), view.getMonth() + 1, 0).getDate()
  readonly property string ym: view.getFullYear() + "-" + (view.getMonth() < 9 ? "0" : "") + (view.getMonth() + 1) + "-"
  readonly property string todayKey: sh.now.getFullYear() + "-" + (sh.now.getMonth() < 9 ? "0" : "") + (sh.now.getMonth() + 1) + "-" + (sh.now.getDate() < 10 ? "0" : "") + sh.now.getDate()
  readonly property var shownEvents: selKey !== "" ? sh.events.filter(e => e.date === selKey) : sh.upcoming
  function nice(key) { return key.slice(8, 10) + "." + key.slice(5, 7); }
  function dayKey(d) { return ym + (d < 10 ? "0" + d : d); }

  WTxt {
    id: title
    x: w.m
    y: w.m
    text: w.sh.months[w.view.getMonth()] + " " + w.view.getFullYear()
    font.pixelSize: 16 * w.u
    MouseArea { anchors.fill: parent; anchors.margins: -4; onClicked: { w.mo = 0; w.selKey = ""; } }
  }
  WTxt {
    id: prevM
    anchors.right: nextM.left
    anchors.rightMargin: 10 * w.u
    y: w.m - 2 * w.u
    text: "‹"
    color: Theme.dim
    font.pixelSize: 20 * w.u
    MouseArea { anchors.fill: parent; anchors.margins: -8; onClicked: w.mo -= 1 }
  }
  WTxt {
    id: nextM
    x: w.width - w.m - width
    y: w.m - 2 * w.u
    text: "›"
    color: Theme.dim
    font.pixelSize: 20 * w.u
    MouseArea { anchors.fill: parent; anchors.margins: -8; onClicked: w.mo += 1 }
  }
  Repeater {
    model: w.sh.weekdays
    WTxt {
      x: w.m + index * w.cw
      y: w.m + 26 * w.u
      width: w.cw
      horizontalAlignment: Text.AlignHCenter
      text: modelData
      color: Theme.muted
      font.pixelSize: 12 * w.u
    }
  }
  Repeater {
    model: 42
    Item {
      x: w.m + (index % 7) * w.cw
      y: w.gridY + Math.floor(index / 7) * w.rowH
      width: w.cw
      height: w.rowH
      readonly property int d: index - w.firstDay + 1
      readonly property bool valid: d >= 1 && d <= w.dim
      readonly property string key: valid ? w.dayKey(d) : ""
      readonly property bool isToday: valid && key === w.todayKey
      readonly property bool isSel: valid && key === w.selKey
      readonly property bool hasEv: valid && w.sh.evKeys[key] === true
      Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height) * 0.82
        height: width
        radius: width / 2
        color: Theme.fg
        visible: parent.isToday
      }
      Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height) * 0.82
        height: width
        radius: width / 2
        color: "transparent"
        border.color: Theme.dim
        border.width: 1.5
        visible: parent.isSel && !parent.isToday
      }
      WTxt {
        anchors.centerIn: parent
        text: parent.valid ? parent.d : ""
        color: parent.isToday ? Theme.bg : (parent.isSel ? Theme.fg : Theme.dim)
        font.pixelSize: Math.max(8, Math.min(parent.width, parent.height) * 0.42)
      }
      Rectangle {
        visible: parent.hasEv
        width: 5 * w.u
        height: width
        radius: width / 2
        color: parent.isToday ? Theme.bg : Theme.fg
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 2
      }
      MouseArea {
        anchors.fill: parent
        enabled: parent.valid
        onClicked: { w.selKey = parent.isSel ? "" : parent.key; evIn.text = ""; }
      }
    }
  }

  Column {
    visible: w.evH > 0
    x: w.m
    y: w.height - w.evH - w.m + 6 * w.u
    width: w.width - 2 * w.m
    spacing: 3 * w.u
    WTxt {
      text: w.selKey !== "" ? (w.shownEvents.length > 0 ? w.nice(w.selKey) + ":" : w.nice(w.selKey) + ": событий нет") : (w.sh.upcoming.length > 0 ? "ближайшее" : "событий нет")
      color: Theme.muted
      font.pixelSize: 11 * w.u
    }
    Rectangle {
      width: parent.width
      height: 26 * w.u
      radius: 10 * w.u
      color: Theme.bg2
      border.color: evIn.activeFocus ? Theme.dim : Theme.line
      TextInput {
        id: evIn
        anchors.fill: parent
        anchors.leftMargin: 9 * w.u
        anchors.rightMargin: 9 * w.u
        verticalAlignment: TextInput.AlignVCenter
        color: Theme.fg
        font.family: "JetBrains Mono"
        font.pixelSize: 12 * w.u
        clip: true
        maximumLength: 120
        onAccepted: {
          const key = w.selKey !== "" ? w.selKey : w.todayKey;
          if (w.sh.addEvent(key, text)) { text = ""; if (w.selKey === "") w.selKey = key; }
        }
      }
      WTxt {
        anchors.fill: parent
        anchors.leftMargin: 9 * w.u
        verticalAlignment: Text.AlignVCenter
        text: "новое событие на " + w.nice(w.selKey !== "" ? w.selKey : w.todayKey) + ", Enter"
        color: Theme.muted
        font.pixelSize: 11 * w.u
        visible: evIn.text === "" && !evIn.activeFocus
      }
    }
    Repeater {
      model: w.shownEvents.slice(0, 3)
      Item {
        width: parent.width
        height: 15 * w.u
        WTxt {
          width: parent.width - 20 * w.u
          elide: Text.ElideRight
          text: w.nice(modelData.date) + "  " + modelData.text
          color: Theme.dim
          font.pixelSize: 12 * w.u
        }
        WTxt {
          anchors.right: parent.right
          text: "×"
          color: Theme.muted
          font.pixelSize: 15 * w.u
          MouseArea { anchors.fill: parent; anchors.margins: -5; onClicked: w.sh.delEvent(modelData.date, modelData.text) }
        }
      }
    }
  }
}
