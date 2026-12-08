import QtQuick
Item {
  width: 500; height: 400
  property alias cpu: cpuIsl
  property alias ram: ramIsl
  Rectangle { anchors.fill: parent; color: "#0d0d0e" }
  IslandCpu { id: cpuIsl; x: 20; y: 10 }
  IslandRam { id: ramIsl; x: 20; y: 10 }
}
