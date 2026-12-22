import QtQuick

// Сетка плиток приложений для виджета. Размер плиток подбирается так, чтобы все приложения поместились
// в доступную область виджета: чем больше виджет, тем крупнее плитки. Чистый QtQuick.
Item {
  id: g

  property var apps: []     // [{ name, icon (url) }]
  property string fontFamily: "JetBrains Mono"
  property color cSurface2: "#222224"
  property color cLine: "#2a2a2c"
  property color cFaint: "#3a3a3d"
  property color cMuted: "#5a5a5e"
  property color cDim: "#8a8a8e"
  property color cBright: "#d0d0d2"
  signal launched(int index)

  readonly property real u: Math.max(0.55, Math.min(width / 360, height / 150))
  readonly property real m: 16 * u
  readonly property real contentTop: m + 24 * u
  readonly property real availW: Math.max(0, width - 2 * m)
  readonly property real availH: Math.max(0, height - contentTop - m * 0.5)
  readonly property real tile: pick(apps.length)
  readonly property int rows: apps.length === 0 ? 0 : Math.ceil(apps.length / cols(tile))

  function cols(s) { return Math.max(1, Math.floor((availW + s * 0.1) / (s * 1.1))); }
  function pick(n) {
    if (n <= 0) return 64;
    for (let s = 92; s >= 44; s -= 4) {
      const r = Math.ceil(n / cols(s));
      if (r * s * 1.1 - s * 0.1 <= availH) return s;
    }
    return 44;   // не помещаются даже мелкие: виджет нужно увеличить
  }

  Text {
    textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
    x: g.m; y: g.m
    text: "приложения"
    color: g.cDim
    font.family: g.fontFamily
    font.pixelSize: 13 * g.u
    renderType: Text.NativeRendering
  }

  Flow {
    x: g.m
    y: g.contentTop
    width: g.availW
    spacing: g.tile * 0.1
    Repeater {
      model: g.apps
      AppTile {
        required property int index
        required property var modelData
        size: g.tile
        name: modelData.name
        iconSource: modelData.icon || ""
        fontFamily: g.fontFamily
        cSurface2: g.cSurface2
        cLine: g.cLine
        cFaint: g.cFaint
        cDim: g.cDim
        cBright: g.cBright
        onClicked: g.launched(index)
      }
    }
  }

  Text {
    textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
    visible: g.apps.length === 0
    x: g.m; y: g.contentTop
    width: g.availW
    wrapMode: Text.Wrap
    text: "пусто: нажми «настроить» и добавь приложения"
    color: g.cMuted
    font.family: g.fontFamily
    font.pixelSize: 12 * g.u
    renderType: Text.NativeRendering
  }
}
