import QtQuick
Item {
  width: 500; height: 400
  property alias cpu: cpuIsl
  property alias ram: ramIsl
  Rectangle { anchors.fill: parent; color: "#0d0d0e" }
  IslandCpu { id: cpuIsl; objectName: "cpu"; x: 20; y: 10 }
  IslandRam { id: ramIsl; objectName: "ram"; x: 20; y: 10 }
}
