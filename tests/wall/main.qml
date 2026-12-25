import QtQuick
Item {
  width: 320; height: 180
  property alias src: w.source
  property alias video: w.isVideo
  property alias paused: w.paused
  readonly property int frame: w.frame
  readonly property bool videoMissing: w.videoMissing
  readonly property bool playing: w.playing
  readonly property int decodedWidth: w.children[0].implicitWidth   // children[0]: статичная картинка, [1]: анимация
  readonly property bool gifCached: w.children[1].cache
  readonly property bool ready: w.ready
  AnimatedWall { id: w; anchors.fill: parent }
}
