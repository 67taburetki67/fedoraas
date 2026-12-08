import QtQuick

// Общая рамка островов cpu и ram: таблетка раскрывается в карточку, содержимое проявляется в конце.
// Устроена как IslandCard у часов, только растёт из правого верхнего угла (под модулями cpu и ram в Waybar).
// Содержимое кладётся прямо внутрь и рисуется в координатах карточки expandedW x expandedH.
// Чистый QtQuick: данные и цвета приходят снаружи, поэтому её можно проверять отдельно (tests/island_stats).
Item {
  id: root

  property bool open: false
  property real expandedW: 460
  property real expandedH: 360
  property real collapsedW: 74
  property real collapsedH: 32
  property bool fromRight: true
  property color cSurface: "#1a1a1c"
  property color cSurface2: "#222224"
  property color cLine: "#2a2a2c"
  property color cFaint: "#3a3a3d"
  property color cMuted: "#5a5a5e"
  property color cDim: "#8a8a8e"
  property color cFg: "#c4c4c6"
  property color cBright: "#d0d0d2"

  property real p: open ? 1 : 0
  readonly property real pc: Math.max(0, Math.min(1, p))   // OutBack на мгновение уходит за 1: для прозрачности ограничиваем
  readonly property bool drawn: card.visible   // нарисована ли карточка (для проверок)
  default property alias contentData: content.data

  width: expandedW
  height: expandedH

  Behavior on p { NumberAnimation { duration: 300; easing.type: Easing.OutBack; easing.overshoot: 0.7 } }

  // «1,5 ГиБ», «512 МиБ», «340 КиБ» из килобайт
  function fmtKb(kb) {
    const n = Math.max(0, Number(kb) || 0);
    if (n >= 1048576) return (n / 1048576).toFixed(1) + " ГиБ";
    if (n >= 1024) return Math.round(n / 1024) + " МиБ";
    return Math.round(n) + " КиБ";
  }

  // «1 поток, 2 потока, 5 потоков»
  function plural(n, one, few, many) {
    const a = Math.abs(n) % 100;
    const b = a % 10;
    if (a > 10 && a < 20) return many;
    if (b > 1 && b < 5) return few;
    if (b === 1) return one;
    return many;
  }

  Rectangle {
    id: card
    x: root.fromRight ? root.width - width : (root.width - width) / 2
    y: 0
    width: root.collapsedW + (root.expandedW - root.collapsedW) * root.p
    height: root.collapsedH + (root.expandedH - root.collapsedH) * root.p
    radius: 16 + 12 * root.pc
    antialiasing: true
    visible: root.p > 0.002          // закрытый остров не рисуется вовсе, иначе таблетка торчала бы поверх панели
    opacity: Math.min(1, root.pc * 4)
    color: Qt.rgba(root.cSurface.r, root.cSurface.g, root.cSurface.b, 0.97)
    border.width: 1
    border.color: root.cLine
    clip: true

    MouseArea { anchors.fill: parent }   // клики по пустому месту карточки не закрывают её

    // содержимое проявляется, когда остров почти раскрылся
    Item {
      id: content
      x: root.fromRight ? card.width - root.expandedW : (card.width - root.expandedW) / 2
      y: 0
      width: root.expandedW
      height: root.expandedH
      opacity: Math.max(0, (root.pc - 0.55) / 0.45)
      visible: opacity > 0.01
    }
  }
}
