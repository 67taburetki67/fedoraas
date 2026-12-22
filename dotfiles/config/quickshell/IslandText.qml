import QtQuick

// Текст островов: шрифт интерфейса и чёткая отрисовка (как в IslandCard)
Text {
  textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
  font.family: "JetBrains Mono"
  font.pixelSize: 12
  color: "#c4c4c6"
  renderType: Text.NativeRendering
}
