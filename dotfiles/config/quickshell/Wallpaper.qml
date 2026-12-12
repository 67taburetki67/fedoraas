import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Обои на весь экран: картинки, GIF, WebP и видео. Окно лежит на слое Bottom: выше статичных обоев swaybg
// и ниже окон и панелей. Если оболочка не запущена (или этот файл не загрузился), остаётся статичная картинка от swaybg.
// Что показывать, решает команда theme: она пишет путь в ~/.config/themes/current-wall. Новые обои растекаются
// кругом из угла (WallStage); настройки wall_anim и wall_corner лежат в ~/.config/fedoraas/settings.conf (SUPER+\).
// Пауза включается вместе с лёгким режимом (SUPER+SHIFT+P) и командой theme wall pause; на паузе обои меняются сразу.
Scope {
  id: wp

  property string path: ""
  property bool paused: false
  property var flags: ({})
  readonly property string listFile: Quickshell.env("HOME") + "/.config/themes/current-wall"
  // на программном рендере шейдерных эффектов нет: без них вместо растекания была бы пустота, поэтому там обои меняются сразу
  readonly property bool canReveal: Quickshell.env("QT_QUICK_BACKEND") !== "software"
  readonly property string liteFlag: Quickshell.env("XDG_RUNTIME_DIR") + "/perf-lite"
  readonly property bool isVideo: /\.(mp4|webm|mkv|mov|avi)$/i.test(path)
  property bool warned: false

  // на программном рендере (QT_QUICK_BACKEND=software, так оболочка запускается в виртуальной машине) видео не играет
  onPathChanged: {
    if (isVideo && !warned && Quickshell.env("QT_QUICK_BACKEND") === "software") {
      warned = true;
      softwareWarn.running = true;
    }
  }
  Process {
    id: softwareWarn
    command: ["notify-send", "Видео-обои не играют", "Оболочка запущена на программном рендере. В терминале выполни: rice render auto"]
  }

  FileView {
    path: Quickshell.env("HOME") + "/.config/fedoraas/settings.conf"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: wp.flags = Util.parseKv(text())
    onLoadFailed: wp.flags = ({})
  }

  FileView {
    id: src
    path: wp.listFile
    printErrors: false
    watchChanges: true
    onLoaded: wp.path = text().trim()
    onLoadFailed: wp.path = ""
    onFileChanged: reload()
  }

  // файла могло не быть при запуске, а слежение за отсутствующим файлом не срабатывает: перечитываем изредка
  Timer { interval: 3000; running: true; repeat: true; onTriggered: src.reload() }

  // при запуске оболочки: лёгкий режим уже включён, значит обои сразу на паузе
  Process {
    command: ["sh", "-c", '[ -e "$1" ]', "_", wp.liteFlag]
    running: true
    onExited: (code, status) => { wp.paused = (code === 0); }
  }

  IpcHandler {
    target: "wall"
    function refresh(): void { src.reload(); }
    function pause(): void { wp.paused = true; }
    function resume(): void { wp.paused = false; }
    function toggle(): void { wp.paused = !wp.paused; }
  }

  Variants {
    model: wp.path !== "" ? Quickshell.screens : []

    PanelWindow {
      required property var modelData
      screen: modelData
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"   // пока кадр не загрузился, виден статичный кадр-заставка
      mask: Region { }       // клики проходят насквозь
      WlrLayershell.layer: WlrLayer.Bottom
      WlrLayershell.namespace: "wallpaper-anim"

      WallStage {
        anchors.fill: parent
        source: wp.path
        paused: wp.paused
        reveal: wp.flags["wall_anim"] !== "0"
        canReveal: wp.canReveal
        corner: wp.flags["wall_corner"] || "tl"
      }
    }
  }
}
