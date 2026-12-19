import QtQuick

// Текст часов: шрифт и насыщенность задаёт WClock (выбор в настройках, страница «Обои»)
WTxt {
  property string fam: "JetBrains Mono"
  property bool heavy: false
  font.family: fam
  font.weight: heavy ? Font.Bold : Font.Light
}
