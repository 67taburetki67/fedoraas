import QtQuick

// Анимированные обои: GIF и WebP через AnimatedImage, видео (webm, mp4 и др.) через VideoWall.
// Чистый QtQuick: путь и тип приходят снаружи, поэтому компонент проверяется отдельно от Quickshell.
Item {
  id: w

  property string source: ""        // url файла (file://...)
  property bool isVideo: false
  property bool paused: false
  readonly property bool videoMissing: vl.status === Loader.Error   // нет QtMultimedia
  readonly property bool animated: /\.(gif|webp)$/i.test(source)
  // кадр загружен и его можно показывать (для видео: плеер создан, первый кадр придёт чуть позже)
  readonly property bool ready: source !== "" && (isVideo ? vl.status === Loader.Ready : (animated ? moving.status : still.status) === Image.Ready)
  readonly property int frame: moving.currentFrame
  readonly property bool playing: isVideo ? (vl.item ? vl.item.playing : false) : (animated && moving.playing && moving.status === Image.Ready)

  // картинка декодируется под размер экрана, а не целиком: фото 6000x4000 иначе занимает почти 100 МБ
  Image {
    id: still
    anchors.fill: parent
    visible: !w.isVideo && !w.animated && w.source !== ""
    source: (w.isVideo || w.animated || w.width <= 0 || w.height <= 0) ? "" : w.source
    sourceSize: Qt.size(Math.ceil(w.width * Screen.devicePixelRatio), Math.ceil(w.height * Screen.devicePixelRatio))
    fillMode: Image.PreserveAspectCrop
    asynchronous: true
    smooth: true
  }

  AnimatedImage {
    id: moving
    anchors.fill: parent
    visible: !w.isVideo && w.animated && w.source !== ""
    source: (w.isVideo || !w.animated) ? "" : w.source
    // все кадры в памяти только у небольших анимаций (до ~150 МБ); крупные декодируются на ходу: дороже процессору
    onSourceChanged: cache = true
    // не привязкой: смена cache перечитывает файл, и привязка зацикливалась бы
    onStatusChanged: if (status === Image.Ready && frameCount * implicitWidth * implicitHeight * 4 > 150e6) cache = false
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
