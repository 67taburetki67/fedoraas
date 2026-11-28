import QtQuick
Item {
  width: 700; height: 1000
  property var apps: []
  property int launchedIdx: -1
  property string pickedName: ""
  property string customName: ""
  property string customCmd: ""
  property int customCount: 0
  property int closedCount: 0
  property alias gridW: grid.width
  property alias gridH: grid.height
  property var gridApps: []
  readonly property real tile: grid.tile
  readonly property real gm: grid.m
  readonly property real gtop: grid.contentTop
  readonly property real gAvailH: grid.availH
  readonly property int gRows: grid.rows
  readonly property int filteredCount: picker.filtered.length
  function focusPicker() { picker.focusSearch(); }
  function resetPicker() { picker.reset(); }

  AppGrid {
    id: grid
    x: 10; y: 10; width: 460; height: 140
    apps: parent.gridApps
    onLaunched: i => parent.launchedIdx = i
  }
  AppPickerView {
    id: picker
    x: 10; y: 200
    apps: [
      { name: "Firefox", sub: "web browser", icon: "", cmd: "firefox" },
      { name: "GIMP", sub: "image editor", icon: "", cmd: "gimp" },
      { name: "Калькулятор", sub: "", icon: "", cmd: "gnome-calculator" },
      { name: "Blender", sub: "3D", icon: "", cmd: "blender" }
    ]
    onPicked: app => parent.pickedName = app.name
    onCustomAdded: (n, c) => { parent.customName = n; parent.customCmd = c; parent.customCount++; }
    onClosed: parent.closedCount++
  }
}
