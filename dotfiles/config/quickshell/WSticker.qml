import QtQuick

Item {
  id: w
  property string src: ""
  property bool gif: false
  property bool active: true
  Image {
    anchors.fill: parent
    visible: !w.gif
    source: (!w.gif && w.src !== "") ? Util.fileUrl(w.src) : ""
    fillMode: Image.PreserveAspectFit
    asynchronous: true
    sourceSize.width: 1280
  }
  AnimatedImage {
    anchors.fill: parent
    visible: w.gif
    source: (w.gif && w.src !== "") ? Util.fileUrl(w.src) : ""
    fillMode: Image.PreserveAspectFit
    playing: w.active
    // тяжёлый GIF не держим в памяти целиком (см. AnimatedWall)
    onSourceChanged: cache = true
    onStatusChanged: if (status === Image.Ready && frameCount * implicitWidth * implicitHeight * 4 > 150e6) cache = false
    asynchronous: true
  }
}
