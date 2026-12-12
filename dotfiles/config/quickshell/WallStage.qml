import QtQuick

// Обои на весь экран со сменой «растеканием»: новые обои растут кругом из угла поверх старых. Если новые обои
// видео или GIF, они играют уже во время растекания. Чистый QtQuick (круг рисует WallMask через Loader),
// путь и настройки приходят снаружи.
//
// Два слота: пока идёт растекание, новые обои лежат в «входящем» слоте, а потом он просто становится основным
// (без перезагрузки, иначе видео прыгнуло бы в начало). Старый слот освобождается.
Item {
  id: st

  property string source: ""        // путь к файлу обоев (не url)
  property bool paused: false       // лёгкий режим: ничего не играет и обои меняются сразу
  property bool reveal: true        // играть растекание
  property bool canReveal: true     // есть ли чем рисовать маску (на программном рендере нет)
  property string corner: "tl"      // tl, tr, bl, br или random
  property int duration: 900

  property string pathA: ""
  property string pathB: ""
  property bool topIsB: false       // какой слот сейчас основной
  property bool waiting: false      // входящие обои грузятся
  property bool revealing: false    // круг растёт
  property real rad: 0
  property real cx: 0
  property real cy: 0

  readonly property Item incomingItem: topIsB ? a : b
  readonly property string incomingPath: topIsB ? pathA : pathB
  readonly property bool incomingReady: incomingItem.ready
  readonly property bool busy: waiting || revealing

  function isVid(p) { return /\.(mp4|webm|mkv|mov|avi)$/i.test(p); }
  function topPath() { return topIsB ? pathB : pathA; }
  function setTop(p) { if (topIsB) pathB = p; else pathA = p; }
  function setBot(p) { if (topIsB) pathA = p; else pathB = p; }
  function cancelWait() { waiting = false; waitTimer.stop(); readyTimer.stop(); }

  // доводит идущее растекание до конца: входящие обои становятся основными
  function finish() {
    if (!revealing) return;
    anim.stop();
    revealing = false;
    setTop("");           // освобождаем прежний слот
    topIsB = !topIsB;
  }

  function change() {
    if (revealing) finish();
    if (source === topPath()) {
      if (waiting) { cancelWait(); setBot(""); }   // вернулись к тем же обоям, пока новые грузились
      return;
    }
    const can = reveal && canReveal && !paused && topPath() !== "" && source !== "" && width > 0 && height > 0
                && ml.status === Loader.Ready;
    if (!can) { cancelWait(); setTop(source); setBot(""); return; }
    setBot(source);
    waiting = true;
    waitTimer.restart();
    if (incomingReady) readyTimer.restart();
  }

  function start() {
    if (!waiting) return;
    cancelWait();
    const c = corner === "random" ? ["tl", "tr", "bl", "br"][Math.floor(Math.random() * 4)] : corner;
    cx = (c === "tr" || c === "br") ? width : 0;
    cy = (c === "bl" || c === "br") ? height : 0;
    rad = 0;
    revealing = true;
    anim.restart();
  }

  onSourceChanged: change()
  Component.onCompleted: change()
  onIncomingReadyChanged: { if (waiting && incomingReady) readyTimer.restart(); }

  // видео показывает первый кадр не сразу после загрузки плеера: даём ему немного времени
  Timer { id: readyTimer; interval: st.isVid(st.incomingPath) ? 400 : 30; onTriggered: st.start() }
  // не дождались загрузки (огромный файл, битое видео): растекаемся всё равно, чтобы не зависнуть на старых обоях
  Timer { id: waitTimer; interval: 2500; onTriggered: st.start() }

  NumberAnimation {
    id: anim
    target: st
    property: "rad"
    from: 0
    to: Math.sqrt(st.width * st.width + st.height * st.height)
    duration: st.duration
    easing.type: Easing.InOutCubic
    onFinished: st.finish()
  }

  AnimatedWall {
    id: a
    anchors.fill: parent
    source: st.pathA !== "" ? Util.fileUrl(st.pathA) : ""
    isVideo: st.isVid(st.pathA)
    paused: st.paused
    visible: st.pathA !== "" && !(st.busy && st.topIsB)
    layer.enabled: st.revealing && st.topIsB
  }
  AnimatedWall {
    id: b
    anchors.fill: parent
    source: st.pathB !== "" ? Util.fileUrl(st.pathB) : ""
    isVideo: st.isVid(st.pathB)
    paused: st.paused
    visible: st.pathB !== "" && !(st.busy && !st.topIsB)
    layer.enabled: st.revealing && !st.topIsB
  }

  Loader {
    id: ml
    anchors.fill: parent
    active: st.reveal && st.canReveal
    source: "WallMask.qml"
    visible: st.revealing
    onLoaded: {
      item.content = Qt.binding(() => st.incomingItem);
      item.cx = Qt.binding(() => st.cx);
      item.cy = Qt.binding(() => st.cy);
      item.radius = Qt.binding(() => st.rad);
    }
  }
}
