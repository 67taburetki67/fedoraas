import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// «Острова»: быстрые выплывашки поверх окон. Их шесть: часы (клик по часам в Waybar или SUPER+CTRL+1),
// cpu (клик по cpu или SUPER+CTRL+2), ram (клик по ram или SUPER+CTRL+3) игровой (SUPER+CTRL+4 или клик по «game» в Waybar),
// сеть (SUPER+CTRL+5 или клик по сети в Waybar) и батарея (SUPER+CTRL+6 или клик по батарее).
// Открыт всегда не больше одного: другой остров заменяет открытый, повторное нажатие закрывает.
// Закрывается кликом мимо или Escape. Данные собираются только пока остров открыт.
Scope {
  id: isl

  property string kind: ""       // какой остров открыт: "" (никакой), "clock", "cpu", "ram", "game", "wifi", "battery"
  readonly property bool open: kind !== ""
  property bool shown: false     // окно живёт, пока играет анимация закрытия
  property var now: new Date()
  property bool hasPlayer: false
  property bool playing: false
  property string pTitle: ""
  property string pArtist: ""
  property int vol: 0
  property bool muted: false
  property bool dnd: false
  property bool lite: false
  property int pendingVol: -1
  // cpu
  property int cpuPct: 0
  property var cpuCores: []
  property int cpuThreads: 0
  property string cpuModel: ""
  property int cpuTemp: 0
  property int cpuFreq: 0
  property string cpuLoad: ""
  property int procsTotal: 0
  property int procsRun: 0
  property var topCpu: []
  property var cpuHist: []
  property real cpuAt: 0
  // ram
  property var mem: ({ total: 0, used: 0, cache: 0, free: 0, pct: 0, swapTotal: 0, swapUsed: 0 })
  property var topMem: []
  property var memHist: []
  property real memAt: 0
  // игровой остров
  property var gpuInfo: ({ vendor: "none", name: "", state: "nodata", hybrid: false, pct: -1, temp: -1, vramUsed: -1, vramTotal: -1, power: -1, clock: -1 })
  property var gpuHist: []
  property real gpuAt: 0
  property string gameMode: "off"
  property int mixVol: 0
  property bool mixMuted: false
  property string micState: "none"
  property bool duckOn: false
  property var mixApps: []
  property string pendingAppId: ""
  property int pendingAppPct: -1
  // сеть: счётчики байтов приходят от stats.sh net, скорость считаем здесь по разности замеров
  property var netInfo: Util.netModel({})
  property real rxSpeed: 0
  property real txSpeed: 0
  property var rxHist: []
  property var txHist: []
  property real netAt: 0
  property real prevRx: -1
  property real prevTx: -1
  // батарея
  property var batInfo: Util.batModel({})
  property var powerHist: []
  property real batAt: 0
  readonly property string scripts: Quickshell.env("HOME") + "/.config/quickshell/scripts"

  function setKind(k) {
    if (k === "") {
      kind = "";
      closeTimer.restart();
      return;
    }
    shown = true;
    now = new Date();
    kind = k;
    refresh();
  }
  // какие острова включены: настройки (SUPER+\) лежат в ~/.config/fedoraas/settings.conf, ключ island_<имя>=0 выключает остров
  property var flags: ({})
  function enabled(k) { return flags["island_" + k] !== "0"; }
  FileView {
    path: Quickshell.env("HOME") + "/.config/fedoraas/settings.conf"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: isl.flags = Util.parseKv(text())
    onLoadFailed: isl.flags = ({})
  }
  // какие блоки острова k скрыты: ключ hide_<имя>=блок,блок
  function hideOf(k) {
    const v = flags["hide_" + k];
    return v ? String(v).split(",").filter(x => x !== "") : [];
  }
  // выключенный остров не открывается; уже открытый можно закрыть
  function toggleKind(k) {
    if (kind !== k && !enabled(k)) return;
    setKind(kind === k ? "" : k);
  }
  function setOpen(v) { setKind(v ? "clock" : ""); }
  function refresh() {
    if (kind === "clock") {
      if (!dataProc.running) dataProc.running = true;
    } else if (kind === "cpu") {
      if (!cpuProc.running) cpuProc.running = true;
    } else if (kind === "ram") {
      if (!ramProc.running) ramProc.running = true;
    } else if (kind === "wifi") {
      if (!netProc.running) netProc.running = true;
    } else if (kind === "battery") {
      if (!batProc.running) batProc.running = true;
    } else if (kind === "game") {
      if (!cpuProc.running) cpuProc.running = true;
      if (!ramProc.running) ramProc.running = true;
      if (!gpuProc.running) gpuProc.running = true;
      if (!mixProc.running) mixProc.running = true;
    }
  }

  IpcHandler {
    target: "island"
    function toggle(): void { isl.toggleKind("clock"); }   // как раньше: остров часов
    function clock(): void { isl.toggleKind("clock"); }
    function cpu(): void { isl.toggleKind("cpu"); }
    function ram(): void { isl.toggleKind("ram"); }
    function game(): void { isl.toggleKind("game"); }
    function wifi(): void { isl.toggleKind("wifi"); }
    function battery(): void { isl.toggleKind("battery"); }
    function dismiss(): void { isl.setKind(""); }
  }

  Timer { id: closeTimer; interval: Math.max(Fx.islandDur(true), Fx.islandDur(false)) + 60; onTriggered: { if (!isl.open) isl.shown = false; } }
  Timer { interval: 1000; running: isl.kind === "clock"; repeat: true; onTriggered: isl.now = new Date() }
  Timer { interval: isl.kind === "clock" ? 1500 : 1000; running: isl.open; repeat: true; onTriggered: isl.refresh() }

  Process {
    id: dataProc
    command: ["bash", isl.scripts + "/island.sh"]
    stdout: StdioCollector {
      onStreamFinished: {
        const m = {};
        text.split("\n").forEach(l => {
          const i = l.indexOf("=");
          if (i > 0) m[l.slice(0, i)] = l.slice(i + 1);
        });
        const st = m.pstatus || "none";
        isl.hasPlayer = st !== "none";
        isl.playing = st === "Playing";
        isl.pTitle = m.title || "";
        isl.pArtist = m.artist || "";
        if (!card.dragging) {
          isl.vol = parseInt(m.vol) || 0;
          isl.muted = m.muted === "yes";
        }
        isl.dnd = m.dnd === "true";
        isl.lite = m.lite === "yes";
      }
    }
  }

  // cpu и ram собирает один скрипт, у каждого острова свой процесс: переключение не ждёт чужого замера
  Process {
    id: cpuProc
    command: ["bash", isl.scripts + "/stats.sh", "cpu"]
    stdout: StdioCollector { onStreamFinished: isl.applyStats(text) }
  }
  Process {
    id: ramProc
    command: ["bash", isl.scripts + "/stats.sh", "ram"]
    stdout: StdioCollector { onStreamFinished: isl.applyStats(text) }
  }

  Process {
    id: netProc
    command: ["bash", isl.scripts + "/stats.sh", "net"]
    stdout: StdioCollector { onStreamFinished: isl.applyStats(text) }
  }
  Process {
    id: batProc
    command: ["bash", isl.scripts + "/stats.sh", "bat"]
    stdout: StdioCollector { onStreamFinished: isl.applyStats(text) }
  }
  Process {
    id: gpuProc
    command: ["bash", isl.scripts + "/stats.sh", "gpu"]
    stdout: StdioCollector { onStreamFinished: isl.applyStats(text) }
  }
  Process {
    id: mixProc
    command: ["bash", isl.scripts + "/mixer.sh", "state"]
    stdout: StdioCollector { onStreamFinished: isl.applyStats(text) }
  }

  function applyStats(txt) {
    const m = Util.parseKv(txt);
    const t = Date.now();
    if (m.mode === "cpu") {
      cpuPct = Math.max(0, Math.min(100, parseInt(m.cpu) || 0));
      cpuCores = Util.parseList(m.percore);
      cpuThreads = parseInt(m.cores) || cpuCores.length;
      cpuModel = m.model || "";
      cpuTemp = parseInt(m.temp) || 0;
      cpuFreq = parseInt(m.freq) || 0;
      cpuLoad = m.load || "";
      procsTotal = parseInt(m.procs) || 0;
      procsRun = parseInt(m.running) || 0;
      topCpu = Util.parseTop(m, "tc", 3);
      cpuHist = Util.appendHist(cpuHist, cpuPct, t - cpuAt > 8000, 60);
      cpuAt = t;
    } else if (m.mode === "ram") {
      mem = Util.memModel(m);
      topMem = Util.parseTop(m, "tm", 3);
      memHist = Util.appendHist(memHist, mem.pct, t - memAt > 8000, 60);
      memAt = t;
    } else if (m.mode === "net") {
      netInfo = Util.netModel(m);
      const dt = t - netAt;
      const rx = Util.speedOf(prevRx, netInfo.rxb, dt);
      const tx = Util.speedOf(prevTx, netInfo.txb, dt);
      if (rx >= 0 && tx >= 0) {
        rxSpeed = rx;
        txSpeed = tx;
        rxHist = Util.appendHist(rxHist, rx, false, 60);
        txHist = Util.appendHist(txHist, tx, false, 60);
      } else {                         // первый замер после открытия, смена сети или сброс счётчика: график начинается заново
        rxSpeed = 0;
        txSpeed = 0;
        rxHist = [];
        txHist = [];
      }
      prevRx = netInfo.rxb;
      prevTx = netInfo.txb;
      netAt = t;
    } else if (m.mode === "bat") {
      batInfo = Util.batModel(m);
      powerHist = Util.appendHist(powerHist, batInfo.mw / 1000, t - batAt > 8000, 60);
      batAt = t;
    } else if (m.mode === "gpu") {
      gpuInfo = Util.gpuModel(m);
      gameMode = gpuInfo.game;
      if (gpuInfo.pct >= 0 || gpuInfo.state === "asleep") {
        gpuHist = Util.appendHist(gpuHist, Math.max(0, gpuInfo.pct), t - gpuAt > 8000, 60);
        gpuAt = t;
      }
    } else if (m.mode === "mixer") {
      if (!gameCard.dragging) {          // пока тянут ползунок, значения с сервера звука его не двигают
        mixVol = parseInt(m.vol) || 0;
        mixMuted = m.muted === "yes";
        mixApps = Util.parseApps(m);
      }
      micState = m.mic || "none";
      duckOn = m.duck === "yes";
    }
  }

  // действия: после каждого сразу перечитываем состояние
  Process { id: act; onExited: isl.refresh() }
  function run(cmd) { if (act.running) return; act.command = cmd; act.running = true; }

  // громкость мышкой: не чаще раза в 50 мс, всегда последнее значение
  Timer {
    id: volTimer
    interval: 50
    onTriggered: {
      if (isl.pendingVol < 0) return;
      if (volProc.running) { volTimer.start(); return; }
      const p = isl.pendingVol;
      isl.pendingVol = -1;
      volProc.command = ["bash", isl.scripts + "/osd.sh", "volset", String(p)];
      volProc.running = true;
    }
  }
  Process { id: volProc }

  // громкость приложения мышкой: так же не чаще раза в 60 мс и только последнее значение
  Timer {
    id: appTimer
    interval: 60
    onTriggered: {
      if (isl.pendingAppPct < 0) return;
      if (appProc.running) { appTimer.start(); return; }
      const id = isl.pendingAppId;
      const p = isl.pendingAppPct;
      isl.pendingAppPct = -1;
      appProc.command = ["bash", isl.scripts + "/mixer.sh", "vol", id, String(p)];
      appProc.running = true;
    }
  }
  Process { id: appProc }

  PanelWindow {
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    visible: isl.shown
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "island"
    WlrLayershell.keyboardFocus: isl.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Item {
      anchors.fill: parent
      focus: true
      Keys.onEscapePressed: isl.setKind("")

      MouseArea { anchors.fill: parent; onClicked: isl.setKind("") }   // клик мимо закрывает

      IslandCard {
        animDur: Fx.islandDur(open)
        animEase: Fx.islandEase(open)
        animOver: Fx.islandOver(open)
        id: card
        anchors.top: parent.top
        anchors.topMargin: 8
        anchors.horizontalCenter: parent.horizontalCenter
        hidden: isl.hideOf("clock")
        open: isl.kind === "clock"
        timeText: Qt.formatTime(isl.now, "HH:mm")
        dateText: Qt.formatDate(isl.now, "dddd, d MMMM")
        hasPlayer: isl.hasPlayer
        playing: isl.playing
        title: isl.pTitle
        artist: isl.pArtist
        volume: isl.vol
        muted: isl.muted
        dnd: isl.dnd
        lite: isl.lite
        cSurface: Theme.surface
        cSurface2: Theme.surface2
        cLine: Theme.line
        cFaint: Theme.faint
        cMuted: Theme.muted
        cDim: Theme.dim
        cFg: Theme.fg
        cBright: Theme.bright
        onPlayPause: isl.run(["playerctl", "play-pause"])
        onPrevious: isl.run(["playerctl", "previous"])
        onNext: isl.run(["playerctl", "next"])
        onMuteToggle: isl.run(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
        onDndToggle: isl.run(["timeout", "2", "swaync-client", "-d", "-sw"])
        onLiteToggle: isl.run([Quickshell.env("HOME") + "/.local/bin/perf", "toggle"])
        onVolumeSet: pct => {
          isl.vol = pct;
          isl.muted = false;
          isl.pendingVol = pct;
          if (!volTimer.running) volTimer.start();
        }
      }

      // cpu и ram растут из правого верхнего угла, под модулями панели (у Waybar отступы сверху 8 и справа 12)
      IslandCpu {
        animDur: Fx.islandDur(open)
        animEase: Fx.islandEase(open)
        animOver: Fx.islandOver(open)
        anchors.top: parent.top
        anchors.topMargin: 8
        anchors.right: parent.right
        anchors.rightMargin: 12
        hidden: isl.hideOf("cpu")
        open: isl.kind === "cpu"
        pct: isl.cpuPct
        cores: isl.cpuCores
        threads: isl.cpuThreads
        model: isl.cpuModel
        temp: isl.cpuTemp
        freq: isl.cpuFreq
        load: isl.cpuLoad
        procs: isl.procsTotal
        procsRun: isl.procsRun
        history: isl.cpuHist
        topList: isl.topCpu
        cSurface: Theme.surface
        cSurface2: Theme.surface2
        cLine: Theme.line
        cFaint: Theme.faint
        cMuted: Theme.muted
        cDim: Theme.dim
        cFg: Theme.fg
        cBright: Theme.bright
      }
      IslandWifi {
        animDur: Fx.islandDur(open)
        animEase: Fx.islandEase(open)
        animOver: Fx.islandOver(open)
        anchors.top: parent.top
        anchors.topMargin: 8
        anchors.right: parent.right
        anchors.rightMargin: 12
        hidden: isl.hideOf("wifi")
        open: isl.kind === "wifi"
        info: isl.netInfo
        rxSpeed: isl.rxSpeed
        txSpeed: isl.txSpeed
        rxHist: isl.rxHist
        txHist: isl.txHist
        cSurface: Theme.surface
        cSurface2: Theme.surface2
        cLine: Theme.line
        cFaint: Theme.faint
        cMuted: Theme.muted
        cDim: Theme.dim
        cFg: Theme.fg
        cBright: Theme.bright
        onRadioToggle: isl.run(["nmcli", "radio", "wifi", isl.netInfo.radio === "on" ? "off" : "on"])
        onOpenSettings: {
          isl.setKind("");
          isl.run(["quickshell", "ipc", "call", "quicksettings", "wifi"]);
        }
      }
      IslandBattery {
        animDur: Fx.islandDur(open)
        animEase: Fx.islandEase(open)
        animOver: Fx.islandOver(open)
        anchors.top: parent.top
        anchors.topMargin: 8
        anchors.right: parent.right
        anchors.rightMargin: 12
        hidden: isl.hideOf("battery")
        open: isl.kind === "battery"
        bat: isl.batInfo
        powerHist: isl.powerHist
        cSurface: Theme.surface
        cSurface2: Theme.surface2
        cLine: Theme.line
        cFaint: Theme.faint
        cMuted: Theme.muted
        cDim: Theme.dim
        cFg: Theme.fg
        cBright: Theme.bright
        onProfileSet: name => isl.run(["bash", isl.scripts + "/power.sh", "set", name])
        onOpenSettings: {
          isl.setKind("");
          isl.run(["quickshell", "ipc", "call", "quicksettings", "reveal"]);
        }
      }
      IslandGame {
        animDur: Fx.islandDur(open)
        animEase: Fx.islandEase(open)
        animOver: Fx.islandOver(open)
        id: gameCard
        anchors.top: parent.top
        anchors.topMargin: 8
        anchors.horizontalCenter: parent.horizontalCenter
        fromRight: false
        hidden: isl.hideOf("game")
        open: isl.kind === "game"
        gameMode: isl.gameMode
        cpuPct: isl.cpuPct
        cpuTemp: isl.cpuTemp
        cpuHist: isl.cpuHist
        gpu: isl.gpuInfo
        gpuHist: isl.gpuHist
        ramPct: isl.mem.pct
        ramTotal: isl.mem.total
        ramUsed: isl.mem.used
        masterVol: isl.mixVol
        masterMuted: isl.mixMuted
        mic: isl.micState
        duck: isl.duckOn
        apps: isl.mixApps
        cSurface: Theme.surface
        cSurface2: Theme.surface2
        cLine: Theme.line
        cFaint: Theme.faint
        cMuted: Theme.muted
        cDim: Theme.dim
        cFg: Theme.fg
        cBright: Theme.bright
        onGameToggle: isl.run([Quickshell.env("HOME") + "/.local/bin/game", "toggle"])
        onMicToggle: isl.run(["bash", isl.scripts + "/mixer.sh", "mic"])
        onDuckToggle: isl.run(["bash", isl.scripts + "/mixer.sh", "duck"])
        onMasterMute: isl.run(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
        onAppMute: appId => isl.run(["bash", isl.scripts + "/mixer.sh", "mute", appId])
        onMasterSet: pct => {
          isl.mixVol = pct;
          isl.mixMuted = false;
          isl.pendingVol = pct;
          if (!volTimer.running) volTimer.start();
        }
        onAppSet: (appId, pct) => {
          isl.pendingAppId = appId;
          isl.pendingAppPct = pct;
          if (!appTimer.running) appTimer.start();
        }
      }
      IslandRam {
        animDur: Fx.islandDur(open)
        animEase: Fx.islandEase(open)
        animOver: Fx.islandOver(open)
        anchors.top: parent.top
        anchors.topMargin: 8
        anchors.right: parent.right
        anchors.rightMargin: 12
        hidden: isl.hideOf("ram")
        open: isl.kind === "ram"
        pct: isl.mem.pct
        total: isl.mem.total
        used: isl.mem.used
        cache: isl.mem.cache
        free: isl.mem.free
        swapTotal: isl.mem.swapTotal
        swapUsed: isl.mem.swapUsed
        history: isl.memHist
        topList: isl.topMem
        cSurface: Theme.surface
        cSurface2: Theme.surface2
        cLine: Theme.line
        cFaint: Theme.faint
        cMuted: Theme.muted
        cDim: Theme.dim
        cFg: Theme.fg
        cBright: Theme.bright
      }
    }
  }
}
