import QtQuick
Item {
  width: 420; height: 120
  property int lastSet: -1
  property int sets: 0
  property int mutes: 0
  property bool cardDragging: c.dragging
  property bool cardHovered: c.hovered
  property string kind: "vol"
  OSDCard { id: c; x: 20; y: 20; kind: parent.kind; level: 30
    onSetLevel: pct => { parent.lastSet = pct; parent.sets++; }
    onToggleMute: parent.mutes++
  }
}
