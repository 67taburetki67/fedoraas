import QtQuick

// Ползунок со значением от lo до hi. Значение уходит наружу не на каждое движение, а когда мышь постояла
// (каждое изменение прозрачности пересобирает настройки Hyprland, поэтому частить нельзя).
Item {
  id: ss
  property real value: 1
  property real lo: 0.3
  property real hi: 1
  property real pending: -1
  signal committed(real v)
  width: 260
  height: 28

  WSld {
    id: sld
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    width: parent.width - 52
    source: Math.max(0, Math.min(1, (ss.value - ss.lo) / (ss.hi - ss.lo)))
    onMoved: (v) => { ss.pending = v; deb.restart(); }
  }
  WTxt {
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    text: Math.round((ss.lo + (ss.hi - ss.lo) * sld.value) * 100) + "%"
    font.pixelSize: 13
    color: Theme.dim
  }
  Timer {
    id: deb
    interval: 450
    onTriggered: {
      if (ss.pending < 0) return;
      const v = Math.round((ss.lo + (ss.hi - ss.lo) * ss.pending) * 100) / 100;
      ss.pending = -1;
      ss.committed(v);
    }
  }
}
