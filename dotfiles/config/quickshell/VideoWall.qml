import QtQuick
import QtMultimedia

// Видео как обои: по кругу, без звука. Нужен пакет qt6-qtmultimedia; без него AnimatedWall остаётся без видео.
Item {
  id: v

  property string source: ""
  property bool paused: false
  readonly property bool playing: player.playbackState === MediaPlayer.PlayingState

  MediaPlayer {
    id: player
    source: v.source
    loops: MediaPlayer.Infinite
    videoOutput: out
    onMediaStatusChanged: if (mediaStatus === MediaPlayer.LoadedMedia && !v.paused) play()
    onErrorOccurred: (error, errorString) => console.log("видео-обои: " + errorString)
  }

  VideoOutput {
    id: out
    anchors.fill: parent
    fillMode: VideoOutput.PreserveAspectCrop
  }

  onPausedChanged: { if (paused) player.pause(); else player.play(); }
}
