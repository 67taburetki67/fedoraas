import QtQuick
import QtQuick.Effects

// Круг, который растёт из угла и открывает новые обои. Это отдельный файл, потому что QtQuick.Effects (Qt 6.5+)
// может не оказаться на системе: WallStage грузит его через Loader и без него просто меняет обои сразу.
Item {
  id: m

  property Item content            // слот с новыми обоями: сам невидим, рисуется через слой
  property real cx: 0              // центр круга (угол экрана)
  property real cy: 0
  property real radius: 0

  Item {
    id: maskItem
    anchors.fill: parent
    visible: false
    layer.enabled: true
    Rectangle {
      x: m.cx - m.radius
      y: m.cy - m.radius
      width: m.radius * 2
      height: m.radius * 2
      radius: m.radius
      color: "white"
    }
  }

  MultiEffect {
    anchors.fill: parent
    source: m.content
    maskEnabled: true
    maskSource: maskItem
    maskThresholdMin: 0.5
    maskSpreadAtMin: 1.0
  }
}
