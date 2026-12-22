import QtQuick

// «Остров»: быстрая выплывашка по клику на часы. Растёт из таблетки часов в карточку, как динамический остров на iPhone:
// время и дата, переключатели, что играет и громкость. Чистый QtQuick, данные приходят снаружи.
Item {
  id: root

  property bool open: false
  property string timeText: "00:00"
  property string dateText: ""
  property bool hasPlayer: false
  property bool playing: false
  property string title: ""
  property string artist: ""
  property int volume: 0
  property bool muted: false
  property bool dnd: false
  property bool lite: false
  property string fontFamily: "JetBrains Mono"
  property color cSurface: "#1a1a1c"
  property color cSurface2: "#222224"
  property color cLine: "#2a2a2c"
  property color cFaint: "#3a3a3d"
  property color cMuted: "#5a5a5e"
  property color cDim: "#8a8a8e"
  property color cFg: "#c4c4c6"
  property color cBright: "#d0d0d2"

  readonly property bool dragging: volArea.pressed
  readonly property real collapsedW: 74
  readonly property real collapsedH: 32
  readonly property real expandedW: 440
  readonly property real expandedH: 214 - bk.cut
  property var hidden: []          // ключи скрытых блоков (страница «Острова» окна настроек)
  IslandBlocks { id: bk; hidden: root.hidden; list: [{ k: "player", h: 64 }, { k: "volume", h: 46 }] }
  property real p: open ? 1 : 0
  readonly property real pc: Math.max(0, Math.min(1, p))   // OutBack на мгновение уходит за 1: для прозрачности ограничиваем

  signal playPause()
  signal previous()
  signal next()
  signal volumeSet(int pct)
  signal muteToggle()
  signal dndToggle()
  signal liteToggle()

  width: expandedW
  height: expandedH

  // движение раскрытия; Island.qml задаёт его из выбора в настройках (Fx.qml), сам остров от Fx не зависит
  property int animDur: 300
  property int animEase: Easing.OutBack
  property real animOver: 0.7
  Behavior on p { NumberAnimation { duration: root.animDur; easing.type: root.animEase; easing.overshoot: root.animOver } }

  function clampPct(v) { return Math.max(0, Math.min(100, Math.round(v))); }

  Rectangle {
    id: card
    anchors.top: parent.top
    anchors.horizontalCenter: parent.horizontalCenter
    width: root.collapsedW + (root.expandedW - root.collapsedW) * root.p
    height: root.collapsedH + (root.expandedH - root.collapsedH) * root.p
    radius: 16 + 12 * root.pc
    antialiasing: true
    visible: root.p > 0.002   // пока открыт другой остров, свёрнутая таблетка часов не рисуется поверх панели
    color: Qt.rgba(root.cSurface.r, root.cSurface.g, root.cSurface.b, 0.97)
    border.width: 1
    border.color: root.cLine
    clip: true

    MouseArea { anchors.fill: parent }   // клики по пустому месту карточки не закрывают её

    // содержимое проявляется, когда остров почти раскрылся
    Item {
      id: content
      x: (card.width - root.expandedW) / 2
      y: 0
      width: root.expandedW
      height: root.expandedH
      opacity: Math.max(0, (root.pc - 0.55) / 0.45)
      visible: opacity > 0.01

      Text {
        textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
        x: 24; y: 14
        text: root.timeText
        color: root.cBright
        font.family: root.fontFamily
        font.pixelSize: 44
        renderType: Text.NativeRendering
      }
      Text {
        textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
        x: 26; y: 70
        width: 200
        elide: Text.ElideRight
        text: root.dateText
        color: root.cDim
        font.family: root.fontFamily
        font.pixelSize: 13
        renderType: Text.NativeRendering
      }

      // переключатели
      Row {
        x: root.expandedW - 24 - width
        y: 22
        spacing: 8
        Rectangle {
          width: 126; height: 32; radius: 16; antialiasing: true
          color: root.dnd ? root.cBright : (dndArea.containsMouse ? root.cFaint : root.cSurface2)
          border.width: 1; border.color: root.cLine
          Text { textFormat: Text.PlainText; anchors.centerIn: parent; text: "не беспокоить"; color: root.dnd ? root.cSurface : root.cFg; font.family: root.fontFamily; font.pixelSize: 11; renderType: Text.NativeRendering }
          MouseArea { id: dndArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.dndToggle() }
        }
        Rectangle {
          width: 112; height: 32; radius: 16; antialiasing: true
          color: root.lite ? root.cBright : (liteArea.containsMouse ? root.cFaint : root.cSurface2)
          border.width: 1; border.color: root.cLine
          Text { textFormat: Text.PlainText; anchors.centerIn: parent; text: "лёгкий режим"; color: root.lite ? root.cSurface : root.cFg; font.family: root.fontFamily; font.pixelSize: 11; renderType: Text.NativeRendering }
          MouseArea { id: liteArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.liteToggle() }
        }
      }

      Item {
        y: -bk.shift("player")
        visible: bk.shown("player")
        Rectangle { x: 24; y: 104; width: root.expandedW - 48; height: 1; color: root.cLine }

        // что играет
        Text {
          textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
          x: 24; y: 118
          width: 250
          elide: Text.ElideRight
          text: root.hasPlayer ? (root.title !== "" ? root.title : "без названия") : "ничего не играет"
          color: root.hasPlayer ? root.cFg : root.cMuted
          font.family: root.fontFamily
          font.pixelSize: 14
          renderType: Text.NativeRendering
        }
        Text {
          textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
          x: 24; y: 140
          width: 250
          visible: root.hasPlayer
          elide: Text.ElideRight
          text: root.artist
          color: root.cDim
          font.family: root.fontFamily
          font.pixelSize: 12
          renderType: Text.NativeRendering
        }
        Row {
          x: root.expandedW - 24 - width
          y: 118
          spacing: 8
          visible: root.hasPlayer
          Repeater {
            model: [
              { t: "◀◀", s: "prev" },
              { t: root.playing ? "||" : "▶", s: "play" },
              { t: "▶▶", s: "next" }
            ]
            Rectangle {
              required property var modelData
              width: 44; height: 34; radius: 17; antialiasing: true
              color: modelData.s === "play" ? (ma.containsMouse ? "#ffffff" : root.cBright) : (ma.containsMouse ? root.cFaint : root.cSurface2)
              border.width: 1; border.color: root.cLine
              Text { textFormat: Text.PlainText; anchors.centerIn: parent; text: modelData.t; color: modelData.s === "play" ? root.cSurface : root.cFg; font.family: root.fontFamily; font.pixelSize: 12; renderType: Text.NativeRendering }
              MouseArea {
                id: ma
                anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: { if (modelData.s === "prev") root.previous(); else if (modelData.s === "next") root.next(); else root.playPause(); }
              }
            }
          }
        }
      }
      Item {
        y: -bk.shift("volume")
        visible: bk.shown("volume")
        // громкость
        Rectangle {
          x: 24; y: 168
          width: 34; height: 34; radius: 17; antialiasing: true
          color: muteArea.containsMouse ? root.cFaint : root.cSurface2
          border.width: 1; border.color: root.cLine
          Repeater {
            model: 4
            Rectangle {
              required property int index
              x: 9 + index * 4.5; width: 3; height: 5 + index * 3; radius: 1.5
              y: 24 - height
              antialiasing: true
              color: (!root.muted && root.volume > index * 25) ? root.cBright : root.cFaint
            }
          }
          Rectangle { visible: root.muted; anchors.centerIn: parent; width: 24; height: 2.5; radius: 1.2; rotation: -40; color: root.cBright; antialiasing: true }
          MouseArea { id: muteArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.muteToggle() }
        }
        Item {
          id: volSlider
          x: 70; y: 168
          width: root.expandedW - 70 - 24 - 52
          height: 34
          Rectangle { id: vtrack; width: parent.width; height: 8; radius: 4; antialiasing: true; anchors.verticalCenter: parent.verticalCenter; color: root.cFaint }
          Rectangle {
            height: 8; radius: 4; antialiasing: true; anchors.verticalCenter: parent.verticalCenter
            width: (root.muted || root.volume <= 0) ? 0 : Math.max(8, vtrack.width * root.volume / 100)
            color: volArea.pressed || volArea.containsMouse ? root.cBright : root.cFg
          }
          Rectangle {
            width: volArea.pressed || volArea.containsMouse ? 18 : 14; height: width; radius: width / 2; antialiasing: true
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(vtrack.width - width, (root.muted ? 0 : vtrack.width * root.volume / 100) - width / 2))
            color: root.cBright
            border.width: 3; border.color: Qt.rgba(root.cSurface.r, root.cSurface.g, root.cSurface.b, 1)
          }
          MouseArea {
            id: volArea
            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onPressed: mouse => root.volumeSet(root.clampPct(mouse.x / width * 100))
            onPositionChanged: mouse => { if (pressed) root.volumeSet(root.clampPct(mouse.x / width * 100)); }
          }
        }
        Text {
          textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
          x: root.expandedW - 24 - 44; y: 168; width: 44; height: 34
          horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter
          text: root.muted ? "—" : root.volume + "%"
          color: root.muted ? root.cDim : root.cBright
          font.family: root.fontFamily; font.pixelSize: 14
          renderType: Text.NativeRendering
        }
      }
    }
  }
}
