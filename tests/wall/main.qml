import QtQuick
Item {
  width: 320; height: 180
  property alias src: w.source
  property alias video: w.isVideo
  property alias paused: w.paused
  readonly property int frame: w.frame
  readonly property bool videoMissing: w.videoMissing
  readonly property bool playing: w.playing
  AnimatedWall { id: w; anchors.fill: parent }
}
