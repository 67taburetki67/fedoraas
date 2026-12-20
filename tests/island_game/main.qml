import QtQuick
Item {
  width: 540; height: 560
  property alias game: g
  property int toggles: 0
  property int mics: 0
  property int ducks: 0
  property int masterLast: -1
  property string appLastId: ""
  property int appLast: -1
  property int appMutes: 0
  Rectangle { anchors.fill: parent; color: "#0d0d0e" }
  IslandGame {
    id: g; objectName: "game"; x: 20; y: 10
    onGameToggle: parent.toggles++
    onMicToggle: parent.mics++
    onDuckToggle: parent.ducks++
    onMasterSet: pct => parent.masterLast = pct
    onAppSet: (appId, pct) => { parent.appLastId = appId; parent.appLast = pct; }
    onAppMute: appId => parent.appMutes++
  }
}
