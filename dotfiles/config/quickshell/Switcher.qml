import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland

// Переключатель окон (SUPER+Tab). Быстрое нажатие прыгает на предыдущее окно, как раньше. Пока держишь SUPER и жмёшь Tab ещё,
// открывается эта панель: плитки всех окон с живыми превью (недавние первыми, окна скрытых столов Telegram и Discord тоже).
// Tab и Shift+Tab листают, отпустить SUPER значит перейти на выбранное окно, клик по плитке тоже, Escape возвращает, откуда начал.
// Логику (список окон, переход, состояние) ведёт `rice-switch`, панель только рисует; бинды в monochrome.lua.
// Если превью окна получить нельзя (окно на другом столе, старый композитор), плитка показывает значок приложения.
Scope {
  id: sw

  property bool shown: false
  // Quickshell.Hyprland нигде больше не подключён, а его объект создаётся при первом обращении. Если дотронуться до него только при
  // первом показе панели, список окон и сопоставление окон Hyprland с окнами Wayland (нужное для превью) собираются уже после показа,
  // и плитки остаются без картинок. Поэтому поднимаем его при запуске оболочки, а не при первом SUPER+Tab.
  Component.onCompleted: {
    try { Hyprland.refreshToplevels(); } catch (e) {}
    try { Hyprland.toplevels.values.length; } catch (e) {}
  }
  // плитки (и захват превью) существуют, только пока панель показана и ещё миг после закрытия: при открытии они создаются
  // уже с готовым списком окон, а закрытая панель не держит захваты экрана
  property bool tiles: false
  // захват превью включается чуть позже самих плиток: плитки (значок, название) рисуются сразу и не зависят от захвата экрана
  property bool previews: false
  property var items: []
  property string itemsKey: ""
  property bool again: false
  property int idx: 0
  readonly property string bin: Quickshell.env("HOME") + "/.local/bin/rice-switch"
  readonly property int tileW: 232
  readonly property int tileH: 176
  readonly property int gap: 12

  function parse(t) {
    let d = null;
    try { d = JSON.parse(t); } catch (e) { d = null; }
    if (!d || !d.ok) { shown = false; return; }
    // список меняем, только если он изменился: иначе каждый Tab пересоздаёт все плитки и заново снимает превью
    const key = JSON.stringify(d.items);
    if (key !== itemsKey) { itemsKey = key; items = d.items; }
    idx = d.idx;
    if (d.open && !shown) { try { Hyprland.refreshToplevels(); } catch (e) {} }
    shown = d.open === true;
  }
  // вызов во время чтения состояния не теряем: после выхода читаем ещё раз
  function refresh() { if (stater.running) again = true; else stater.running = true; }
  function run(args) { Quickshell.execDetached([bin].concat(args)); }
  function tab(back) { run(back ? ["tab", "back"] : ["tab"]); }

  // адрес в Hyprland приходит с 0x или без, как отдаст версия: сравниваем без приставки
  function norm(a) { return String(a || "").toLowerCase().replace(/^0x/, ""); }
  function topFor(addr) {
    const want = norm(addr);
    let list = [];
    try { list = Hyprland.toplevels.values; } catch (e) { return null; }
    for (let i = 0; i < list.length; i++) {
      if (norm(list[i].address) === want) return list[i].wayland;
    }
    return null;
  }
  function iconFor(cls) {
    if (!cls) return "";
    let name = String(cls).toLowerCase();
    try {
      const e = DesktopEntries.heuristicLookup(cls);
      if (e && e.icon) name = e.icon;
    } catch (e) {}
    try {
      const p = Quickshell.iconPath(name, true);
      return p ? p : "";
    } catch (e) {
      return "";
    }
  }
  function where(w) {
    if (w.special) return "скрытый стол " + w.ws.slice(8);
    if (/^[0-9]+$/.test(w.ws)) return "стол " + w.ws;
    return w.ws;
  }
  // Показать плитку выбранного окна. Пока у панели нет размера (окно только создано, высота ещё 0), ничего не прокручиваем:
  // раньше здесь contentY становился равным высоте плитки, и когда размер появлялся, плитки оставались выше видимой области
  // (карточка нужного размера, но пустая) до следующего Tab. Прокрутку держим в пределах содержимого.
  function ensureVisible() {
    if (grid.columns < 1 || sc.height <= 0) return;
    const maxY = Math.max(0, sc.contentHeight - sc.height);
    const row = Math.floor(idx / grid.columns);
    const top = row * (tileH + gap);
    let y = sc.contentY;
    if (top < y) y = top;
    else if (top + tileH > y + sc.height) y = top + tileH - sc.height;
    sc.contentY = Math.max(0, Math.min(maxY, y));
  }
  onIdxChanged: ensureVisible()
  onShownChanged: {
    if (shown) { diag.restart(); prevOn.restart(); tilesOff.stop(); tiles = true; sc.contentY = 0; keys.forceActiveFocus(); Qt.callLater(ensureVisible); }
    else { prevOn.stop(); previews = false; tilesOff.restart(); }
  }
  Timer { id: prevOn; interval: 140; onTriggered: { if (sw.shown) sw.previews = true; } }
  // Одна строка состояния в журнал (rice logs quickshell) через 0,7 с после показа: по ней видно, что рисуется, если панель пустая.
  Timer {
    id: diag
    interval: 700
    onTriggered: {
      if (!sw.shown) return;
      const t = rep.itemAt(0);
      console.log("switcher: окон " + sw.items.length + ", плитки " + sw.tiles + ", создано " + rep.count + ", окно " + Math.round(keys.width) + "x" + Math.round(keys.height)
        + ", карточка " + Math.round(card.width) + "x" + Math.round(card.height) + " прозр. " + card.opacity.toFixed(2) + " масштаб " + card.scale.toFixed(2)
        + ", прокрутка " + Math.round(sc.contentY) + " в " + Math.round(sc.height) + ", сетка " + Math.round(grid.width) + "x" + Math.round(grid.height)
        + (t ? ", плитка 0: " + Math.round(t.x) + "," + Math.round(t.y) + " " + Math.round(t.width) + "x" + Math.round(t.height) + " видна " + t.visible + " прозр. " + t.opacity.toFixed(2) : ", плитки 0 нет"));
    }
  }
  Timer { id: tilesOff; interval: Fx.dur(false) + 160; onTriggered: { if (!sw.shown) sw.tiles = false; } }

  IpcHandler {
    target: "switcher"
    function reveal(): void { sw.refresh() }
    function dismiss(): void { sw.shown = false }
  }

  Process {
    id: stater
    command: [sw.bin, "state"]
    stdout: StdioCollector { onStreamFinished: sw.parse(text) }
    onExited: { if (sw.again) { sw.again = false; stater.running = true; } }
  }

  PanelWindow {
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    visible: sw.shown || card.opacity > 0.01
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "switcher"
    WlrLayershell.keyboardFocus: sw.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Item {
      id: keys
      anchors.fill: parent
      focus: sw.shown

      Keys.onPressed: (e) => {
        if (e.key === Qt.Key_Escape) { sw.run(["cancel"]); e.accepted = true; }
        else if (e.key === Qt.Key_Tab && !(e.modifiers & Qt.ShiftModifier)) { sw.tab(false); e.accepted = true; }
        else if (e.key === Qt.Key_Backtab || e.key === Qt.Key_Tab) { sw.tab(true); e.accepted = true; }
        else if (e.key === Qt.Key_Right || e.key === Qt.Key_Down) { sw.tab(false); e.accepted = true; }
        else if (e.key === Qt.Key_Left || e.key === Qt.Key_Up) { sw.tab(true); e.accepted = true; }
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { sw.run(["commit"]); e.accepted = true; }
      }
      // отпустили SUPER: перейти на выбранное окно (то же делает и бинд на отпускание в Hyprland, повтор безвреден)
      Keys.onReleased: (e) => {
        if (e.isAutoRepeat) return;
        if (e.key === Qt.Key_Super_L || e.key === Qt.Key_Super_R || e.key === Qt.Key_Meta) { sw.run(["commit"]); e.accepted = true; }
      }

      Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.45)
        opacity: sw.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }
      }
      MouseArea { anchors.fill: parent; onClicked: sw.run(["cancel"]) }

      Rectangle {
        id: card
        readonly property int maxCols: Math.max(1, Math.floor((parent.width - 120 - 40 + sw.gap) / (sw.tileW + sw.gap)))
        readonly property int cols: Math.max(1, Math.min(sw.items.length, maxCols))
        width: cols * (sw.tileW + sw.gap) - sw.gap + 40
        height: 62 + sc.height + 62
        anchors.centerIn: parent
        radius: 26
        color: Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.93)
        border.color: Theme.line
        property real p: sw.shown ? 1 : 0
        Behavior on p { NumberAnimation { duration: Fx.dur(sw.shown); easing.type: Fx.ease(sw.shown) } }
        opacity: Fx.op(p, sw.shown)
        scale: Fx.sc(p, sw.shown)
        transform: Translate { x: Fx.dx(card.p, sw.shown); y: Fx.dy(card.p, sw.shown) }
        MouseArea { anchors.fill: parent }

        WTxt { x: 24; y: 18; text: "Окна"; font.pixelSize: 22 }
        WTxt {
          anchors.right: parent.right
          anchors.rightMargin: 24
          y: 26
          font.pixelSize: 12
          color: Theme.dim
          text: sw.items.length + " шт."
        }

        Flickable {
          id: sc
          x: 20
          y: 62
          width: grid.width
          height: Math.min(grid.height, card.parent.height - 62 - 62 - 140)
          contentWidth: grid.width
          contentHeight: grid.height
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          onHeightChanged: sw.ensureVisible()
          onContentHeightChanged: sw.ensureVisible()
          Behavior on contentY { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

          Grid {
            id: grid
            columns: card.cols
            spacing: sw.gap

            Repeater {
              id: rep
              model: sw.tiles ? sw.items : []
              delegate: Rectangle {
                id: tile
                required property var modelData
                required property int index
                readonly property bool cur: index === sw.idx
                readonly property bool hasPrev: scrL.item ? scrL.item.hasContent : false
                width: sw.tileW
                height: sw.tileH
                radius: 16
                color: cur ? Theme.line : (ma.containsMouse ? Theme.surface : Theme.bg2)
                border.color: cur ? Theme.bright : Theme.line
                border.width: cur ? 2 : 1
                Behavior on color { ColorAnimation { duration: 100 } }

                Item {
                  id: pv
                  x: 10
                  y: 10
                  width: parent.width - 20
                  height: 112
                  clip: true
                  Rectangle { anchors.fill: parent; radius: 10; color: Theme.bg }
                  Image {
                    anchors.centerIn: parent
                    width: 48
                    height: 48
                    visible: !tile.hasPrev
                    source: sw.iconFor(modelData.class)
                    sourceSize.width: 96
                    sourceSize.height: 96
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                  }
                  WTxt {
                    anchors.centerIn: parent
                    visible: !tile.hasPrev && sw.iconFor(modelData.class) === ""
                    text: (modelData.class || "?").slice(0, 1).toUpperCase()
                    font.pixelSize: 34
                    color: Theme.dim
                  }
                  Loader {
                    id: scrL
                    anchors.centerIn: parent
                    active: sw.previews
                    sourceComponent: Component {
                        ScreencopyView {
                          id: scr
                          readonly property real ar: hasContent && sourceSize.height > 0 ? sourceSize.width / sourceSize.height : 1.6
                          width: Math.min(pv.width, pv.height * ar)
                          height: width / ar
                          live: sw.shown
                          captureSource: (sw.shown && !scr.retrying) ? sw.topFor(modelData.address) : null
                          // превью не пришло (окно Hyprland ещё не сопоставлено с окном Wayland, захват не начался): пробуем заново, до пяти раз
                          property bool retrying: false
                          property int tries: 0
                          Connections { target: sw; function onShownChanged() { if (sw.shown) scr.tries = 0; } }
                          Timer {
                            interval: 350
                            repeat: true
                            running: sw.shown && !scr.hasContent && scr.tries < 5
                            onTriggered: {
                              scr.tries++;
                              if (scr.tries >= 5) console.warn("switcher: нет превью для " + modelData.class + ": окно Wayland "
                                + (sw.topFor(modelData.address) ? "найдено, но кадр не пришёл" : "не сопоставлено с окном Hyprland"));
                              scr.retrying = true; Qt.callLater(() => { scr.retrying = false; }); }
                          }
                        }
                    }
                  }
                }
                WTxt {
                  x: 12
                  y: 128
                  width: parent.width - 24
                  elide: Text.ElideRight
                  font.pixelSize: 13
                  text: modelData.title !== "" ? modelData.title : modelData.class
                }
                WTxt {
                  x: 12
                  y: 150
                  width: parent.width - 24
                  elide: Text.ElideRight
                  font.pixelSize: 10
                  color: Theme.muted
                  text: modelData.class + "  ·  " + sw.where(modelData)
                }
                MouseArea {
                  id: ma
                  anchors.fill: parent
                  hoverEnabled: true
                  onClicked: sw.run(["pick", String(index)])
                }
              }
            }
          }
        }

        Rectangle { x: 20; y: card.height - 52; width: parent.width - 40; height: 1; color: Theme.line }
        WTxt {
          x: 24
          y: card.height - 40
          width: parent.width - 48
          elide: Text.ElideRight
          font.pixelSize: 12
          color: Theme.muted
          text: "Tab дальше · Shift+Tab назад · отпусти SUPER, чтобы перейти · клик по окну · Esc отмена"
        }
      }
    }
  }
}
