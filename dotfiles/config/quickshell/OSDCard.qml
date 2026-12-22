import QtQuick

// Карточка плашки громкости и яркости. Чистый QtQuick без Quickshell: так её можно отрисовать и проверить отдельно.
// Управление мышкой: тянуть ползунок, крутить колёсико (шаг 5%), клик по значку включает и выключает звук.
Item {
  id: root

  property string kind: "vol"   // vol, muted, bri, а также mic и game (просто «включено/выключено», level 1 или 0)
  property int level: 0         // 0..100
  property string fontFamily: "JetBrains Mono"
  property color cSurface: "#1a1a1c"
  property color cSurface2: "#222224"
  property color cLine: "#2a2a2c"
  property color cFaint: "#3a3a3d"
  property color cDim: "#8a8a8e"
  property color cFg: "#c4c4c6"
  property color cBright: "#d0d0d2"
  property bool forceActive: false   // для проверки внешнего вида: показать «наведённое» состояние

  readonly property bool notice: kind === "mic" || kind === "game"   // сообщение без ползунка
  readonly property bool muted: kind === "muted"
  readonly property bool dragging: slider.pressed
  readonly property bool hovered: hover.hovered
  readonly property bool active: hovered || dragging || forceActive
  readonly property string title: kind === "mic" ? "микрофон" : (kind === "game" ? "игровой режим" : (kind === "bri" ? "яркость" : (muted ? "без звука" : "громкость")))

  signal setLevel(int pct)
  signal toggleMute()

  implicitWidth: 380
  implicitHeight: 76

  function clampPct(v) { return Math.max(0, Math.min(100, Math.round(v))); }

  HoverHandler { id: hover }

  Rectangle {
    id: card
    anchors.fill: parent
    radius: 22
    antialiasing: true
    color: Qt.rgba(root.cSurface.r, root.cSurface.g, root.cSurface.b, 0.96)
    border.width: 1
    border.color: root.active ? root.cFaint : root.cLine
  }

  // колёсико над любой частью плашки
  MouseArea {
    anchors.fill: parent
    acceptedButtons: Qt.NoButton
    onWheel: wheel => {
      if (root.notice) { wheel.accepted = true; return; }   // у «микрофон» и «игровой режим» нет значения, которое можно крутить
      root.setLevel(root.clampPct(root.level + (wheel.angleDelta.y > 0 ? 5 : -5)));
      wheel.accepted = true;
    }
  }

  // значок слева: громкость это четыре столбика, яркость это солнце
  Rectangle {
    id: iconBtn
    x: 14
    anchors.verticalCenter: parent.verticalCenter
    width: 48
    height: 48
    radius: 24
    antialiasing: true
    color: (iconArea.containsMouse && root.kind !== "bri") ? root.cFaint : root.cSurface2
    border.width: 1
    border.color: root.cLine

    Text {
      textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
      visible: root.notice
      anchors.centerIn: parent
      text: root.kind === "mic" ? "mic" : "game"
      color: root.level > 0 ? root.cBright : root.cDim
      font.family: root.fontFamily
      font.pixelSize: 11
      renderType: Text.NativeRendering
    }

    Item {
      visible: root.kind !== "bri" && !root.notice
      anchors.centerIn: parent
      width: 29
      height: 22
      Repeater {
        model: 4
        Rectangle {
          required property int index
          x: index * 8
          anchors.bottom: parent.bottom
          width: 5
          height: 8 + index * 4
          radius: 2.5
          antialiasing: true
          color: (!root.muted && root.level > index * 25) ? root.cBright : root.cFaint
        }
      }
      Rectangle {   // перечёркивание при выключенном звуке
        visible: root.muted
        anchors.centerIn: parent
        width: 34
        height: 3
        radius: 1.5
        rotation: -40
        antialiasing: true
        color: root.cBright
      }
    }

    Item {
      visible: root.kind === "bri"
      anchors.centerIn: parent
      width: 30
      height: 30
      Rectangle {
        anchors.centerIn: parent
        width: 10 + 6 * root.level / 100
        height: width
        radius: width / 2
        antialiasing: true
        color: root.cBright
      }
      Repeater {
        model: 8
        Item {
          required property int index
          anchors.fill: parent
          rotation: index * 45
          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 0
            width: 2.5
            height: 5
            radius: 1.25
            antialiasing: true
            color: root.cDim
          }
        }
      }
    }

    MouseArea {
      id: iconArea
      anchors.fill: parent
      enabled: root.kind !== "bri" && !root.notice
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.toggleMute()
    }
  }

  Text {
    textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
    x: 76
    y: 15
    text: root.title
    color: root.cDim
    font.family: root.fontFamily
    font.pixelSize: 13
    renderType: Text.NativeRendering
  }

  // ползунок
  // для mic и game вместо ползунка крупное слово
  Text {
    textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
    visible: root.notice
    x: 76
    y: 34
    text: root.level > 0 ? "включён" : "выключен"
    color: root.level > 0 ? root.cBright : root.cDim
    font.family: root.fontFamily
    font.pixelSize: 22
    renderType: Text.NativeRendering
  }

  Item {
    id: slider
    visible: !root.notice
    x: 76
    y: 38
    width: 222
    height: 24
    readonly property bool pressed: sliderArea.pressed

    Rectangle {
      id: track
      width: parent.width
      height: 8
      radius: 4
      antialiasing: true
      anchors.verticalCenter: parent.verticalCenter
      color: root.cFaint
    }
    Rectangle {
      id: fill
      height: 8
      radius: 4
      antialiasing: true
      anchors.verticalCenter: parent.verticalCenter
      width: (root.muted || root.level <= 0) ? 0 : Math.max(8, track.width * root.level / 100)
      color: root.active ? root.cBright : root.cFg
      Behavior on width { enabled: !slider.pressed; NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
    }
    Rectangle {
      id: knob
      width: root.active ? 18 : 14
      height: width
      radius: width / 2
      antialiasing: true
      anchors.verticalCenter: parent.verticalCenter
      x: Math.max(0, Math.min(track.width - width, fill.width - width / 2))
      color: root.cBright
      border.width: 3
      border.color: Qt.rgba(root.cSurface.r, root.cSurface.g, root.cSurface.b, 1)
      Behavior on width { NumberAnimation { duration: 90 } }
    }
    MouseArea {
      id: sliderArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onPressed: mouse => root.setLevel(root.clampPct(mouse.x / width * 100))
      onPositionChanged: mouse => { if (pressed) root.setLevel(root.clampPct(mouse.x / width * 100)); }
    }
  }

  Text {
    textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
    visible: !root.notice
    x: root.width - 16 - 56
    width: 56
    anchors.verticalCenter: parent.verticalCenter
    horizontalAlignment: Text.AlignRight
    text: root.muted ? "—" : root.level + "%"
    color: root.muted ? root.cDim : root.cBright
    font.family: root.fontFamily
    font.pixelSize: 20
    renderType: Text.NativeRendering
  }
}
