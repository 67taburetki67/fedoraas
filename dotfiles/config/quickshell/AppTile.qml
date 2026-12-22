import QtQuick

// Плитка приложения: иконка в скруглённом квадрате и подпись. Чистый QtQuick (проверяется отдельно от Quickshell).
// Если иконки нет или она не загрузилась, показывается первая буква названия.
Item {
  id: t

  property string name: ""
  property string iconSource: ""
  property real size: 72
  property string fontFamily: "JetBrains Mono"
  property color cSurface2: "#222224"
  property color cLine: "#2a2a2c"
  property color cFaint: "#3a3a3d"
  property color cDim: "#8a8a8e"
  property color cBright: "#d0d0d2"
  signal clicked()

  width: size
  height: size

  readonly property real box: size * 0.58

  Rectangle {
    id: bg
    x: (t.width - width) / 2
    y: t.size * 0.04
    width: t.box
    height: t.box
    radius: t.box * 0.3
    antialiasing: true
    color: area.pressed ? t.cLine : (area.containsMouse ? t.cFaint : t.cSurface2)
    border.width: 1
    border.color: t.cLine
    scale: area.containsMouse ? 1.06 : 1.0
    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: 120 } }

    Image {
      id: img
      anchors.centerIn: parent
      width: t.box * 0.66
      height: width
      sourceSize.width: width * 2
      sourceSize.height: height * 2
      fillMode: Image.PreserveAspectFit
      smooth: true
      asynchronous: true
      source: t.iconSource
      visible: status === Image.Ready
    }
    Text {
      textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
      anchors.centerIn: parent
      visible: img.status !== Image.Ready
      text: t.name.charAt(0).toUpperCase()
      color: t.cBright
      font.family: t.fontFamily
      font.pixelSize: t.box * 0.46
      renderType: Text.NativeRendering
    }
  }

  Text {
    textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
    x: 0
    y: bg.y + bg.height + t.size * 0.08
    width: t.width
    horizontalAlignment: Text.AlignHCenter
    elide: Text.ElideRight
    text: t.name
    color: t.cDim
    font.family: t.fontFamily
    font.pixelSize: Math.max(9, t.size * 0.15)
    renderType: Text.NativeRendering
  }

  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: t.clicked()
  }
}
