import QtQuick

// Анимированные обои: GIF и WebP через AnimatedImage, видео (webm, mp4 и др.) через VideoWall.
// Чистый QtQuick: путь и тип приходят снаружи, поэтому компонент проверяется отдельно от Quickshell.
Item {
  id: w

  property string source: ""        // url файла (file://...)
  property bool isVideo: false
  property bool paused: false
  readonly property bool videoMissing: vl.status === Loader.Error   // нет QtMultimedia
  // кадр загружен и его можно показывать (для видео: плеер создан, первый кадр придёт чуть позже)
  readonly property bool ready: source !== "" && (isVideo ? vl.status === Loader.Ready : still.status === Image.Ready)
  readonly property int frame: still.currentFrame
  readonly property bool playing: isVideo ? (vl.item ? vl.item.playing : false) : (still.playing && still.status === Image.Ready)

  AnimatedImage {
    id: still
    anchors.fill: parent
    visible: !w.isVideo && w.source !== ""
    source: w.isVideo ? "" : w.source
    fillMode: Image.PreserveAspectCrop
    asynchronous: true
    smooth: true
    playing: !w.paused
  }

  Loader {
    id: vl
    anchors.fill: parent
    active: w.isVideo && w.source !== ""
    source: "VideoWall.qml"
    onLoaded: {
      item.source = Qt.binding(() => w.source);
      item.paused = Qt.binding(() => w.paused);
    }
  }
}
