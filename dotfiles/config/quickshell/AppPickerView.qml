import QtQuick

// Окно выбора приложения: поиск по установленным приложениям и ввод своей команды.
// Чистый QtQuick: список приложений приходит снаружи (apps), выбор уходит сигналами.
Item {
  id: v

  property var apps: []     // [{ name, sub, icon (url), cmd }]
  property string fontFamily: "JetBrains Mono"
  property color cSurface: "#1a1a1c"
  property color cSurface2: "#222224"
  property color cLine: "#2a2a2c"
  property color cFaint: "#3a3a3d"
  property color cMuted: "#5a5a5e"
  property color cDim: "#8a8a8e"
  property color cFg: "#c4c4c6"
  property color cBright: "#d0d0d2"

  readonly property var filtered: {
    const q = search.text.trim().toLowerCase();
    const out = [];
    for (let i = 0; i < v.apps.length && out.length < 300; i++) {
      const a = v.apps[i];
      if (q === "" || a.name.toLowerCase().indexOf(q) >= 0 || (a.sub || "").toLowerCase().indexOf(q) >= 0) out.push(a);
    }
    return out;
  }

  signal picked(var app)
  signal customAdded(string name, string cmd)
  signal closed()

  implicitWidth: 520
  implicitHeight: 540
  width: implicitWidth
  height: implicitHeight

  function reset() { search.text = ""; nameIn.text = ""; cmdIn.text = ""; list.positionViewAtBeginning(); }
  function focusSearch() { search.forceActiveFocus(); }
  function submitCustom() {
    const n = nameIn.text.trim(), c = cmdIn.text.trim();
    if (n === "" || c === "") return;
    v.customAdded(n, c);
    nameIn.text = "";
    cmdIn.text = "";
  }

  Keys.onEscapePressed: event => { v.closed(); event.accepted = true; }

  Rectangle {
    anchors.fill: parent
    radius: 22
    antialiasing: true
    color: Qt.rgba(v.cSurface.r, v.cSurface.g, v.cSurface.b, 0.98)
    border.width: 1
    border.color: v.cFaint
  }

  MouseArea { anchors.fill: parent }   // клики по пустому месту окна не должны закрывать его через подложку

  Text {
    textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
    x: 24; y: 20
    text: "добавить приложение"
    color: v.cBright
    font.family: v.fontFamily
    font.pixelSize: 16
    renderType: Text.NativeRendering
  }
  Rectangle {   // закрыть
    x: v.width - 24 - 28; y: 16
    width: 28; height: 28; radius: 14
    antialiasing: true
    color: closeArea.containsMouse ? v.cFaint : v.cSurface2
    Rectangle { anchors.centerIn: parent; width: 12; height: 2; radius: 1; rotation: 45; color: v.cBright; antialiasing: true }
    Rectangle { anchors.centerIn: parent; width: 12; height: 2; radius: 1; rotation: -45; color: v.cBright; antialiasing: true }
    MouseArea { id: closeArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: v.closed() }
  }

  Rectangle {   // поиск
    x: 24; y: 60
    width: v.width - 48; height: 40; radius: 12
    antialiasing: true
    color: v.cSurface2
    border.width: 1
    border.color: search.activeFocus ? v.cFaint : v.cLine
    TextInput {
      id: search
      anchors.fill: parent
      anchors.margins: 12
      verticalAlignment: TextInput.AlignVCenter
      color: v.cFg
      font.family: v.fontFamily
      font.pixelSize: 14
      clip: true
      selectByMouse: true
      onAccepted: if (v.filtered.length > 0) v.picked(v.filtered[0])
    }
    Text {
      textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
      anchors.fill: parent
      anchors.margins: 12
      verticalAlignment: Text.AlignVCenter
      visible: search.text === ""
      text: "поиск по установленным (Enter выбирает первое)"
      color: v.cMuted
      font.family: v.fontFamily
      font.pixelSize: 13
      renderType: Text.NativeRendering
    }
  }

  ListView {
    id: list
    x: 24; y: 112
    width: v.width - 48; height: 326
    clip: true
    spacing: 4
    model: v.filtered
    boundsBehavior: Flickable.StopAtBounds
    delegate: Rectangle {
      required property var modelData
      width: list.width
      height: 48
      radius: 12
      antialiasing: true
      color: rowArea.containsMouse ? v.cSurface2 : "transparent"
      Rectangle {
        x: 8; anchors.verticalCenter: parent.verticalCenter
        width: 32; height: 32; radius: 9
        antialiasing: true
        color: v.cSurface2
        border.width: 1
        border.color: v.cLine
        Image {
          id: rowIcon
          anchors.centerIn: parent
          width: 22; height: 22
          sourceSize.width: 44; sourceSize.height: 44
          fillMode: Image.PreserveAspectFit
          smooth: true
          asynchronous: true
          source: modelData.icon || ""
          visible: status === Image.Ready
        }
        Text {
          textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
          anchors.centerIn: parent
          visible: rowIcon.status !== Image.Ready
          text: modelData.name.charAt(0).toUpperCase()
          color: v.cBright
          font.family: v.fontFamily
          font.pixelSize: 15
          renderType: Text.NativeRendering
        }
      }
      Text {
        textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
        x: 52
        y: modelData.sub ? 6 : 14
        width: parent.width - 64
        elide: Text.ElideRight
        text: modelData.name
        color: v.cFg
        font.family: v.fontFamily
        font.pixelSize: 14
        renderType: Text.NativeRendering
      }
      Text {
        textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
        x: 52; y: 26
        width: parent.width - 64
        visible: !!modelData.sub
        elide: Text.ElideRight
        text: modelData.sub || ""
        color: v.cDim
        font.family: v.fontFamily
        font.pixelSize: 11
        renderType: Text.NativeRendering
      }
      MouseArea {
        id: rowArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: v.picked(modelData)
      }
    }
    Text {
      textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
      anchors.centerIn: parent
      visible: v.filtered.length === 0
      text: "ничего не найдено: добавь свою команду ниже"
      color: v.cMuted
      font.family: v.fontFamily
      font.pixelSize: 13
      renderType: Text.NativeRendering
    }
  }

  // своя команда
  Text {
    textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
    x: 24; y: 452
    text: "или своя команда"
    color: v.cDim
    font.family: v.fontFamily
    font.pixelSize: 12
    renderType: Text.NativeRendering
  }
  Rectangle {
    x: 24; y: 474
    width: 130; height: 36; radius: 12
    antialiasing: true
    color: v.cSurface2
    border.width: 1
    border.color: nameIn.activeFocus ? v.cFaint : v.cLine
    TextInput {
      id: nameIn
      anchors.fill: parent; anchors.margins: 10
      verticalAlignment: TextInput.AlignVCenter
      color: v.cFg; font.family: v.fontFamily; font.pixelSize: 13
      clip: true; selectByMouse: true
      onAccepted: cmdIn.forceActiveFocus()
    }
    Text {
      textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
      anchors.fill: parent; anchors.margins: 10
      verticalAlignment: Text.AlignVCenter
      visible: nameIn.text === ""
      text: "название"
      color: v.cMuted; font.family: v.fontFamily; font.pixelSize: 13
      renderType: Text.NativeRendering
    }
  }
  Rectangle {
    x: 164; y: 474
    width: v.width - 164 - 24 - 96 - 8; height: 36; radius: 12
    antialiasing: true
    color: v.cSurface2
    border.width: 1
    border.color: cmdIn.activeFocus ? v.cFaint : v.cLine
    TextInput {
      id: cmdIn
      anchors.fill: parent; anchors.margins: 10
      verticalAlignment: TextInput.AlignVCenter
      color: v.cFg; font.family: v.fontFamily; font.pixelSize: 13
      clip: true; selectByMouse: true
      onAccepted: v.submitCustom()
    }
    Text {
      textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
      anchors.fill: parent; anchors.margins: 10
      verticalAlignment: Text.AlignVCenter
      visible: cmdIn.text === ""
      text: "команда, например: gimp"
      color: v.cMuted; font.family: v.fontFamily; font.pixelSize: 13
      renderType: Text.NativeRendering
    }
  }
  Rectangle {
    x: v.width - 24 - 96; y: 474
    width: 96; height: 36; radius: 12
    antialiasing: true
    color: addArea.containsMouse ? v.cBright : v.cFg
    Text {
      textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
      anchors.centerIn: parent
      text: "добавить"
      color: v.cSurface
      font.family: v.fontFamily
      font.pixelSize: 13
      renderType: Text.NativeRendering
    }
    MouseArea { id: addArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: v.submitCustom() }
  }
}
