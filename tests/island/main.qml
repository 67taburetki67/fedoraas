import QtQuick
Item {
  width: 480; height: 260
  property alias open: isl.open
  property alias hasPlayer: isl.hasPlayer
  property alias playing: isl.playing
  readonly property real prog: isl.p
  readonly property bool dragging: isl.dragging
  property string log: ""
  property int lastVol: -1
  function note(s) { log = log + s + ","; }
  IslandCard {
    id: isl
    x: 10; y: 10
    volume: 30
    onPlayPause: note("play")
    onPrevious: note("prev")
    onNext: note("next")
    onMuteToggle: note("mute")
    onDndToggle: note("dnd")
    onLiteToggle: note("lite")
    onVolumeSet: pct => { lastVol = pct; note("vol"); }
  }
}
