import QtQuick

// Строка настроек: слева название и пояснение, справа то, что положено внутрь (переключатель, ползунок)
Item {
  id: r
  property string title: ""
  property string hint: ""
  default property alias content: slot.data
  width: parent ? parent.width : 400
  height: Math.max(56, txt.implicitHeight + 16)

  Column {
    id: txt
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    width: Math.max(80, parent.width - slot.width - 20)
    spacing: 3
    WTxt { text: r.title; font.pixelSize: 14; width: parent.width; elide: Text.ElideRight }
    WTxt { text: r.hint; font.pixelSize: 11; color: Theme.muted; width: parent.width; wrapMode: Text.WordWrap; visible: r.hint !== "" }
  }
  Row {
    id: slot
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    spacing: 8
  }
}
