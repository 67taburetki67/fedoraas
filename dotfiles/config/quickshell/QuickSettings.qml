import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
  id: qk

  property bool shown: false
  property string page: "main"
  property string askSsid: ""
  property string msg: ""
  property string confirm: ""
  property bool wifiOn: false
  property string ssid: ""
  property bool btOn: false
  property string btDev: ""
  property int vol: 0
  property bool muted: false
  property int bri: -1
  property string profile: "none"
  property bool airplane: false
  property bool dndOn: false
  property bool isVm: false
  property bool hasLock: false
  property int wsig: 0
  property string wrate: ""
  property real rxb: 0
  property real txb: 0
  property real rxSpeed: 0
  property real txSpeed: 0
  property real lastT: 0
  property bool nightOn: false
  property bool nightMissing: false      // нет gammastep: ночной режим не включить
  property int nightTemp: 3500
  property int mic: 0
  property bool micMuted: false
  property bool hasMic: false
  property string audioTab: "out"        // страница «Звук»: out | mic | apps
  property var sources: []
  property string defSource: ""
  property var apps: []
  property string btNote: ""             // итог последнего поиска Bluetooth: остаётся на экране, пока не начнут новый
  property string btScanErr: ""
  property bool btAfterScan: false
  property bool btAgain: false
  property int micTarget: 0
  property int micSent: -1
  property var appPend: null
  property var nets: []
  property var btList: []
  property bool btScan: false
  property bool btShowUnnamed: false   // устройства без имени (BlueZ пишет вместо имени MAC) по умолчанию скрыты
  readonly property int btUnnamedCount: btList.filter(d => !d.named).length
  readonly property var btShown: btShowUnnamed ? btList : btList.filter(d => d.named)
  property var sinks: []
  property string defSink: ""
  property int volTarget: 0
  property int volSent: -1
  property int briTarget: 0
  property int briSent: -1
  property var queue: []
  property bool actTimedOut: false
  function openNotifs() {
    shown = false;
    run(["sh", "-c", "sleep 0.4; swaync-client -op -sw || swaync-client -t -sw"]);
  }
  function fmtSpeed(b) {
    if (b >= 1048576) return (b / 1048576).toFixed(1) + " MB/s";
    if (b >= 1024) return Math.round(b / 1024) + " KB/s";
    return Math.round(b) + " B/s";
  }
  // ночной режим: команда nightlight (gammastep), та же, что на странице «Питание» в настройках; сам не включается
  function setNight(on, temp) {
    nightTemp = temp;
    const nl = Quickshell.env("HOME") + "/.local/bin/nightlight";
    if (on) run([nl, "on", String(temp)], "ночной режим " + temp + "K");
    else run([nl, "off"]);
  }
  readonly property string ff: "JetBrains Mono"
  readonly property string scripts: Quickshell.env("HOME") + "/.config/quickshell/scripts"
  readonly property var profiles: ["power-saver", "balanced", "performance"]
  readonly property var profileNames: ({ "power-saver": "экономия", "balanced": "баланс", "performance": "мощность", "none": "нет данных" })

  onShownChanged: {
    if (!shown) { page = "main"; audioTab = "out"; askSsid = ""; confirm = ""; msg = ""; btNote = ""; pwIn.text = ""; }
  }
  onMsgChanged: { if (msg !== "") msgTimer.restart() }

  function refresh() { if (!statProc.running) statProc.running = true }
  function loadWifi() { if (!wifiProc.running) wifiProc.running = true }
  // если список уже читается, прочесть ещё раз сразу после него (иначе итог поиска мог бы опираться на устаревший список)
  function loadBt() { if (btProc.running) btAgain = true; else btProc.running = true }
  function loadAudio() {
    if (!audioProc.running) audioProc.running = true;
    loadApps();
  }
  function loadApps() { if (!appsProc.running) appsProc.running = true }
  function openPage(p) {
    page = p; askSsid = ""; msg = "";
    if (p === "bt") btNote = "";
    if (p === "audio") audioTab = "out";
    if (p === "wifi") loadWifi();
    else if (p === "bt") loadBt();
    else if (p === "audio") loadAudio();
  }
  // env: переменные окружения только для этой команды (так передаём пароль, а не через аргументы)
  function run(cmd, note, env) {
    queue.push({ cmd: cmd, note: note || "", env: env || ({}) });
    pump();
  }
  function pump() {
    if (act.running || queue.length === 0) return;
    const it = queue.shift();
    msg = it.note;
    act.environment = it.env;
    act.command = it.cmd;
    actTimedOut = false;
    act.running = true;
    actWatch.restart();
  }
  function setVol(v) { volTarget = Math.round(v * 100); if (!volAct.running) applyVol(); }
  function applyVol() {
    volSent = volTarget;
    volAct.command = ["wpctl", "set-volume", "-l", "1", "@DEFAULT_AUDIO_SINK@", volSent + "%"];
    volAct.running = true;
  }
  // колесо мыши на плитке или ползунке: шаг 5 %
  function stepVol(dir) {
    const cur = volAct.running ? volTarget : vol;
    setVol(Math.max(0, Math.min(100, cur + dir * 5)) / 100);
  }
  function setMic(v) { micTarget = Math.round(v * 100); if (!micAct.running) applyMic(); }
  function applyMic() {
    micSent = micTarget;
    micAct.command = ["wpctl", "set-volume", "-l", "1", "@DEFAULT_AUDIO_SOURCE@", micSent + "%"];
    micAct.running = true;
  }
  // громкость отдельного приложения: команды идут по одной, берётся последнее положение ползунка
  function setAppVol(id, v) { appPend = { id: id, pct: Math.round(v * 100) }; if (!appAct.running) applyApp(); }
  function applyApp() {
    const a = appPend; appPend = null;
    if (!a) return;
    appAct.command = ["bash", scripts + "/mixer.sh", "vol", String(a.id), String(a.pct)];
    appAct.running = true;
  }
  function startBtScan() {
    if (btScan || !btOn) return;
    btScan = true; btNote = ""; btScanErr = "";
    msg = "ищу устройства 12 секунд… переведи наушники в режим сопряжения";
    btScanProc.running = true;
  }
  // итог поиска словами: нашёл или не нашёл, и что делать
  function scanSummary() {
    if (btScanErr !== "") return "поиск не удался: " + btScanErr;
    const near = btList.filter(d => !d.paired);
    const named = near.filter(d => d.named).length;
    const un = near.length - named;
    if (near.length === 0) return "поиск закончен: новых устройств рядом не нашёл. Проверь, что устройство включено и в режиме сопряжения (у наушников обычно держат кнопку питания), и нажми «поиск» ещё раз";
    if (named === 0) return "поиск закончен: нашёл только устройства без имени (" + un + "), они под кнопкой «безымянные»";
    return "поиск закончен: найдено новых устройств: " + named + (un > 0 ? " (ещё без имени: " + un + ")" : "");
  }
  function btStatus() {
    if (!btOn) return "Bluetooth выключен";
    if (btScan) return btShown.length === 0 ? "ищу…" : "ищу… найдено: " + btShown.length;
    if (btNote !== "") return btNote;
    if (btShown.length === 0) return btUnnamedCount > 0 ? "устройств с именем нет, без имени рядом: " + btUnnamedCount + " (кнопка выше)" : "устройств нет, нажми «поиск»";
    return "устройства" + (btUnnamedCount > 0 && !btShowUnnamed ? " (без имени скрыто: " + btUnnamedCount + ")" : "");
  }
  function setBri(v) { briTarget = Math.max(1, Math.round(v * 100)); if (!briAct.running) applyBri(); }
  function applyBri() {
    briSent = briTarget;
    briAct.command = ["brightnessctl", "set", briSent + "%"];
    briAct.running = true;
  }
  function connectWifi(name, pw) {
    const note = "подключаю " + name + "…";
    const net = nets.find(n => n.ssid === name);
    if (pw) {
      // пароль уходит через окружение и stdin, а не через аргументы (аргументы видны всем в ps и /proc)
      run(["sh", "-c", 'printf "%s\\n" "$QS_WIFI_PW" | nmcli --ask dev wifi connect "$QS_WIFI_SSID"'], note, { QS_WIFI_PW: pw, QS_WIFI_SSID: name });
    } else if (net && net.uuid) {
      // сохранённая сеть: поднимаем профиль по uuid (имя профиля может не совпадать с SSID)
      run(["nmcli", "connection", "up", "uuid", net.uuid], note);
    } else {
      run(["nmcli", "dev", "wifi", "connect", name], note);
    }
    askSsid = "";
    pwIn.text = "";
  }
  function disconnectWifi() {
    run(["sh", "-c", "dev=$(nmcli -t -f DEVICE,TYPE dev | awk -F: '$2==\"wifi\"{print $1; exit}'); [ -n \"$dev\" ] && nmcli dev disconnect \"$dev\"" ], "отключаю…");
  }
  function cycleProfile() {
    const i = profiles.indexOf(profile);
    run(["bash", scripts + "/power.sh", "set", profiles[(i + 1) % profiles.length]]);
  }
  function confirmed(key, cmd) {
    if (confirm === key) { confirm = ""; run(cmd); }
    else { confirm = key; confirmTimer.restart(); }
  }

  IpcHandler {
    target: "quicksettings"
    function toggle(): void { qk.shown = !qk.shown }
    function reveal(): void { qk.shown = true }
    function wifi(): void { qk.shown = true; qk.openPage("wifi") }   // из острова сети: сразу страница Wi-Fi
    function hide(): void { qk.shown = false }
  }

  Timer {
    id: poll
    interval: 3000; running: qk.shown; repeat: true; triggeredOnStart: true
    onTriggered: qk.refresh()
  }
  Timer { id: confirmTimer; interval: 3000; onTriggered: qk.confirm = "" }
  Timer { id: msgTimer; interval: 6000; onTriggered: qk.msg = "" }
  // пока идёт поиск, список обновляется сам, и найденные наушники появляются сразу
  Timer { interval: 2000; repeat: true; running: qk.page === "bt" && qk.btScan; onTriggered: qk.loadBt() }
  // команды не должны зависать навсегда и блокировать очередь
  Timer { id: actWatch; interval: 45000; onTriggered: { if (act.running) { qk.actTimedOut = true; act.running = false; } } }

  Process {
    id: act
    stdout: StdioCollector { id: actOut }
    stderr: StdioCollector { id: actErr }
    onExited: (code, status) => {
      actWatch.stop();
      const out = actOut.text.trim();
      const err = actErr.text.trim();
      let m = (code === 0 ? (out || err) : (err || out)).split("\n")[0];
      if (qk.actTimedOut) m = "команда не ответила за 45 секунд";
      else if (code !== 0) m = "ошибка (код " + code + ")" + (m !== "" ? ": " + m : "");
      qk.msg = m;
      qk.refresh();
      if (qk.page === "wifi") qk.loadWifi();
      if (qk.page === "bt") qk.loadBt();
      if (qk.page === "audio") qk.loadAudio();
      qk.pump();
    }
  }
  Process {
    id: volAct
    onExited: { if (qk.volTarget !== qk.volSent) qk.applyVol(); else qk.refresh(); }
  }
  Process {
    id: micAct
    onExited: { if (qk.micTarget !== qk.micSent) qk.applyMic(); else qk.refresh(); }
  }
  Process {
    id: appAct
    onExited: { if (qk.appPend) qk.applyApp(); else appReload.restart(); }
  }
  // список приложений перечитывается не сразу, чтобы не сбить ползунок посреди движения
  Timer { id: appReload; interval: 700; onTriggered: qk.loadApps() }
  Timer { id: btRetry; interval: 150; onTriggered: qk.loadBt() }
  Process {
    id: btScanProc
    command: ["bash", qk.scripts + "/btscan.sh", "12"]
    stdout: StdioCollector { id: bsOut }
    stderr: StdioCollector { id: bsErr }
    onExited: (code) => {
      const m = (bsOut.text + "\n" + bsErr.text).trim().split("\n")[0];
      qk.btScan = false;
      qk.btScanErr = code === 0 ? "" : (m || "bluetoothctl не ответил");
      qk.msg = "";
      qk.btAfterScan = true;
      qk.loadBt();
    }
  }
  Process {
    id: appsProc
    command: ["bash", qk.scripts + "/mixer.sh", "list"]
    stdout: StdioCollector {
      onStreamFinished: {
        const out = [];
        text.split("\n").forEach(l => {
          const p = l.split("\u001f");
          if (p.length >= 5 && p[0]) out.push({ id: p[0], name: p[1], vol: parseInt(p[2]) || 0, mute: p[3] === "1", chat: p[4] === "1" });
        });
        qk.apps = out;
      }
    }
  }
  Process {
    id: briAct
    onExited: { if (qk.briTarget !== qk.briSent) qk.applyBri(); else qk.refresh(); }
  }

  Process {
    id: statProc
    command: ["bash", qk.scripts + "/status.sh"]
    stdout: StdioCollector {
      onStreamFinished: {
        const m = {};
        text.split("\n").forEach(l => {
          const i = l.indexOf("=");
          if (i > 0) m[l.slice(0, i)] = l.slice(i + 1);
        });
        qk.wifiOn = m.wifi === "on";
        qk.ssid = m.ssid || "";
        qk.btOn = m.bt === "on";
        qk.btDev = m.btdev || "";
        qk.vol = parseInt(m.vol) || 0;
        qk.muted = m.muted === "yes";
        const b = parseInt(m.bri);
        qk.bri = isNaN(b) ? -1 : b;
        qk.profile = m.profile || "none";
        qk.airplane = m.airplane === "yes";
        qk.dndOn = m.dnd === "true";
        qk.isVm = m.vm === "yes";
        qk.hasLock = m.haslock === "yes";
        qk.wsig = parseInt(m.wsig) || 0;
        qk.wrate = m.wrate || "";
        const now = Date.now();
        const rx = parseFloat(m.rxb);
        const tx = parseFloat(m.txb);
        if (!isNaN(rx) && !isNaN(tx) && qk.lastT > 0 && qk.rxb > 0 && now > qk.lastT) {
          const dt = (now - qk.lastT) / 1000;
          qk.rxSpeed = Math.max(0, (rx - qk.rxb) / dt);
          qk.txSpeed = Math.max(0, (tx - qk.txb) / dt);
        }
        if (!isNaN(rx)) { qk.rxb = rx; qk.txb = isNaN(tx) ? 0 : tx; qk.lastT = now; }
        qk.nightOn = m.night === "on";
        qk.nightMissing = m.night === "missing";
        if (m.nighttemp) qk.nightTemp = parseInt(m.nighttemp) || qk.nightTemp;
        qk.hasMic = m.hasmic === "yes";
        qk.mic = parseInt(m.mic) || 0;
        qk.micMuted = m.micmuted === "yes";
      }
    }
  }
  Process {
    id: wifiProc
    command: ["bash", qk.scripts + "/wifi.sh"]
    stdout: StdioCollector {
      onStreamFinished: {
        const saved = Object.create(null);
        const nets = Object.create(null);
        let sec = "";
        text.split("\n").forEach(l => {
          if (l === "##saved") { sec = "s"; return; }
          if (l === "##nets") { sec = "n"; return; }
          if (!l) return;
          if (sec === "s") {
            const f = l.split("\t");
            if (f.length >= 2 && f[1]) saved[f[1]] = f[0];
            return;
          }
          const p = l.split(":");
          if (p.length < 4) return;
          const inuse = p[0] === "*";
          const security = p[p.length - 1];
          const signal = parseInt(p[p.length - 2]) || 0;
          const name = p.slice(1, p.length - 2).join(":");
          if (!name) return;
          const cur = nets[name];
          if (!cur || signal > cur.signal || inuse) {
            nets[name] = { ssid: name, signal: signal, sec: security, inuse: inuse || (cur ? cur.inuse : false), saved: saved[name] !== undefined, uuid: saved[name] || "" };
          }
        });
        const arr = Object.keys(nets).map(k => nets[k]);
        arr.sort((a, b) => (b.inuse - a.inuse) || (b.signal - a.signal));
        qk.nets = arr;
      }
    }
  }
  Process {
    id: btProc
    command: ["bash", qk.scripts + "/bt.sh"]
    stdout: StdioCollector {
      onStreamFinished: {
        const arr = [];
        text.split("\n").forEach(l => {
          const p = l.split("|");
          // mac|connected|paired|icon|trusted|rssi|named|name (имя последним: в нём может быть «|»)
          if (p.length >= 8 && p[0]) arr.push({ mac: p[0], connected: p[1] === "yes", paired: p[2] === "yes", icon: p[3], trusted: p[4] === "yes", rssi: p[5] === "" ? null : parseInt(p[5]), named: p[6] === "yes", name: p.slice(7).join("|") });
        });
        // сначала подключённые, потом сопряжённые, потом найденные рядом: ближние (сильнее сигнал) выше; внутри группы по имени
        arr.sort((a, b) => (b.connected - a.connected) || (b.paired - a.paired) || ((b.rssi === null ? -999 : b.rssi) - (a.rssi === null ? -999 : a.rssi)) || a.name.localeCompare(b.name));
        qk.btList = arr;
        if (qk.btAgain) { qk.btAgain = false; btRetry.restart(); return; }
        if (qk.btAfterScan) { qk.btAfterScan = false; qk.btNote = qk.scanSummary(); }
      }
    }
  }
  Process {
    id: audioProc
    command: ["bash", qk.scripts + "/audio.sh"]
    stdout: StdioCollector {
      onStreamFinished: {
        // вывод: JSON устройств, ##default, имя; ##sources, JSON устройств ввода, ##defsource, имя
        const parts = {};
        let cur = "sinks";
        let buf = [];
        text.split("\n").forEach(l => {
          if (l.indexOf("##") === 0) { parts[cur] = buf.join("\n"); cur = l.slice(2); buf = []; }
          else buf.push(l);
        });
        parts[cur] = buf.join("\n");
        const list = (t) => { try { return JSON.parse(t); } catch (e) { return []; } };
        qk.sinks = list(parts.sinks).map(s => ({ name: s.name, desc: s.description || s.name }));
        qk.defSink = (parts["default"] || "").trim();
        // мониторы выходов (звук, который играет сейчас) — не микрофоны
        qk.sources = list(parts.sources).filter(s => String(s.name).indexOf(".monitor") < 0).map(s => ({ name: s.name, desc: s.description || s.name }));
        qk.defSource = (parts.defsource || "").trim();
      }
    }
  }

  component Txt: Text {
    textFormat: Text.PlainText   // текст из сети, окон и файлов не должен разбираться как HTML
    color: Theme.fg
    font.family: qk.ff
  }

  component Pill: Rectangle {
    id: pill
    property string label: ""
    property bool active: false
    signal clicked()
    width: lbl.implicitWidth + 24
    height: 32
    radius: 12
    color: active ? Theme.fg : (pma.containsMouse ? Theme.line : Theme.surface)
    border.color: Theme.line
    Behavior on color { ColorAnimation { duration: 150 } }
    Txt {
      id: lbl
      anchors.centerIn: parent
      text: pill.label
      font.pixelSize: 13
      color: pill.active ? Theme.bg : Theme.fg
    }
    MouseArea { id: pma; anchors.fill: parent; hoverEnabled: true; onClicked: pill.clicked() }
  }

  component Tile: Rectangle {
    id: t
    property string title: ""
    property string sub: ""
    property bool active: false
    property bool arrow: false
    signal toggled()
    signal opened()
    signal scrolled(int dir)
    width: 177
    height: 64
    radius: 16
    color: active ? Theme.fg : Theme.surface
    border.color: Theme.line
    Behavior on color { ColorAnimation { duration: 150 } }
    MouseArea {
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: t.arrow ? parent.width - 40 : parent.width
      onClicked: t.toggled()
      onWheel: (w) => t.scrolled(w.angleDelta.y > 0 ? 1 : -1)
    }
    Column {
      anchors.left: parent.left
      anchors.leftMargin: 14
      anchors.verticalCenter: parent.verticalCenter
      spacing: 3
      Txt { text: t.title; font.pixelSize: 14; color: t.active ? Theme.bg : Theme.fg }
      Txt { text: t.sub; width: 112; elide: Text.ElideRight; font.pixelSize: 11; color: t.active ? Theme.faint : Theme.dim }
    }
    Rectangle {
      visible: t.arrow
      anchors.right: parent.right
      anchors.rightMargin: 40
      anchors.verticalCenter: parent.verticalCenter
      width: 1
      height: 34
      color: t.active ? Theme.dim : Theme.line
    }
    MouseArea {
      visible: t.arrow
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: 40
      onClicked: t.opened()
      Txt { anchors.centerIn: parent; text: "›"; font.pixelSize: 22; color: t.active ? Theme.bg : Theme.fg }
    }
  }

  component Entry: Rectangle {
    id: en
    property string title: ""
    property string rtext: ""
    property bool active: false
    signal clicked()
    height: 44
    radius: 12
    color: active ? Theme.line : (ema.containsMouse ? Theme.surface2 : Theme.surface)
    border.color: active ? Theme.fg : Theme.line
    Behavior on color { ColorAnimation { duration: 150 } }
    Txt {
      anchors.left: parent.left
      anchors.leftMargin: 14
      anchors.right: rt.left
      anchors.rightMargin: 8
      anchors.verticalCenter: parent.verticalCenter
      text: en.title
      elide: Text.ElideRight
      font.pixelSize: 13
    }
    Txt {
      id: rt
      anchors.right: parent.right
      anchors.rightMargin: 14
      anchors.verticalCenter: parent.verticalCenter
      text: en.rtext
      color: Theme.dim
      font.pixelSize: 11
    }
    MouseArea { id: ema; anchors.fill: parent; hoverEnabled: true; onClicked: en.clicked() }
  }

  component Sld: Item {
    id: s
    property real source: 0
    property real value: source
    signal moved(real v)
    height: 28
    onSourceChanged: { if (!sma.pressed) value = source }
    Rectangle {
      id: track
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width
      height: 8
      radius: 4
      color: Theme.line
      Rectangle { width: track.width * s.value; height: track.height; radius: 4; color: Theme.fg }
    }
    Rectangle {
      x: Math.max(0, Math.min(s.width - width, s.width * s.value - width / 2))
      anchors.verticalCenter: parent.verticalCenter
      width: 18
      height: 18
      radius: 9
      color: Theme.bright
    }
    Timer { id: thr; interval: 120; onTriggered: s.moved(s.value) }
    WheelHandler {
      acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
      onWheel: (e) => { s.value = Math.max(0, Math.min(1, s.value + (e.angleDelta.y > 0 ? 0.05 : -0.05))); thr.restart(); }
    }
    MouseArea {
      id: sma
      anchors.fill: parent
      function setFrom(mx) { s.value = Math.max(0, Math.min(1, mx / s.width)) }
      onPressed: (m) => { setFrom(m.x); thr.start() }
      onPositionChanged: (m) => { if (pressed) { setFrom(m.x); if (!thr.running) thr.start() } }
      onReleased: { thr.stop(); s.moved(s.value) }
    }
  }

  PanelWindow {
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    visible: qk.shown || panel.opacity > 0.01
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quick-settings"
    WlrLayershell.keyboardFocus: qk.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Item {
      anchors.fill: parent
      focus: true
      Keys.onEscapePressed: {
        if (qk.askSsid !== "") qk.askSsid = "";
        else if (qk.page !== "main") qk.page = "main";
        else qk.shown = false;
      }
      MouseArea { anchors.fill: parent; onClicked: qk.shown = false }

      Rectangle {
        id: panel
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: 54
        anchors.rightMargin: 12
        width: 400
        height: contentH + 36
        radius: 22
        color: Qt.rgba(Theme.bg.r, Theme.bg.g, Theme.bg.b, 0.82)
        border.color: Theme.line
        transformOrigin: Item.TopRight
        property real p: qk.shown ? 1 : 0
        Behavior on p { NumberAnimation { duration: Fx.dur(qk.shown); easing.type: Fx.ease(qk.shown) } }
        opacity: Fx.op(p, qk.shown)
        scale: Fx.sc(p, qk.shown)
        transform: Translate { x: Fx.dx(panel.p, qk.shown); y: Fx.dy(panel.p, qk.shown) }
        property real contentH: qk.page === "main" ? mainCol.implicitHeight
          : qk.page === "wifi" ? wifiCol.implicitHeight
          : qk.page === "bt" ? btCol.implicitHeight
          : qk.page === "audio" ? audioCol.implicitHeight
          : qk.page === "night" ? nightCol.implicitHeight
          : powerCol.implicitHeight
        Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent }

        // ---------- главная ----------
        Column {
          id: mainCol
          visible: qk.page === "main"
          x: 18
          y: 18
          width: parent.width - 36
          spacing: 12

          Txt { text: "быстрые настройки"; color: Theme.dim; font.pixelSize: 13 }
          Grid {
            columns: 2
            spacing: 10
            Tile {
              title: "Wi-Fi"
              sub: qk.wifiOn ? (qk.ssid ? qk.ssid + " · " + qk.wsig + "%" : "включён") : "выключен"
              active: qk.wifiOn
              arrow: true
              onToggled: qk.run(["nmcli", "radio", "wifi", qk.wifiOn ? "off" : "on"])
              onOpened: qk.openPage("wifi")
            }
            Tile {
              title: "Bluetooth"
              sub: qk.btOn ? (qk.btDev || "включён") : "выключен"
              active: qk.btOn
              arrow: true
              onToggled: qk.run(["bluetoothctl", "power", qk.btOn ? "off" : "on"])
              onOpened: qk.openPage("bt")
            }
            Tile {
              title: "Звук"
              sub: qk.muted ? "без звука" : qk.vol + "%"
              active: !qk.muted
              arrow: true
              onToggled: qk.run(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
              onScrolled: (dir) => qk.stepVol(dir)
              onOpened: qk.openPage("audio")
            }
            Tile {
              title: "Питание"
              sub: qk.profileNames[qk.profile] || qk.profile
              active: qk.profile === "performance"
              arrow: true
              onToggled: qk.cycleProfile()
              onOpened: qk.openPage("power")
            }
            Tile {
              title: "Ночной режим"
              sub: qk.nightMissing ? "нет gammastep" : (qk.nightOn ? qk.nightTemp + "K" : "выключен")
              active: qk.nightOn
              arrow: true
              onToggled: qk.setNight(!qk.nightOn, qk.nightTemp)
              onOpened: qk.openPage("night")
            }
            Tile {
              title: "Режим полёта"
              sub: qk.airplane ? "включён" : "выключен"
              active: qk.airplane
              onToggled: qk.run(["rfkill", qk.airplane ? "unblock" : "block", "all"])
            }
            Tile {
              title: "Не беспокоить"
              sub: qk.dndOn ? "включено" : "выключено"
              active: qk.dndOn
              onToggled: qk.run(["swaync-client", "-d", "-sw"])
            }
            Tile {
              title: "Уведомления"
              sub: "история и очистка"
              arrow: true
              onOpened: qk.openNotifs()
              onToggled: { qk.shown = false; qk.run(["sh", "-c", "sleep 0.4; swaync-client -op -sw || swaync-client -t -sw"]); }
            }
          }
          Row {
            width: parent.width
            spacing: 10
            Txt { text: "звук"; width: 64; height: 28; verticalAlignment: Text.AlignVCenter; color: Theme.dim; font.pixelSize: 13 }
            Sld { width: parent.width - 120; source: qk.vol / 100; onMoved: v => qk.setVol(v) }
            Txt { text: qk.muted ? "mute" : qk.vol + "%"; width: 36; height: 28; horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter; color: qk.muted ? Theme.dim : Theme.fg; font.pixelSize: 12 }
          }
          Row {
            visible: qk.bri >= 0
            width: parent.width
            spacing: 10
            Txt { text: "яркость"; width: 64; height: 28; verticalAlignment: Text.AlignVCenter; color: Theme.dim; font.pixelSize: 13 }
            Sld { width: parent.width - 74; source: qk.bri / 100; onMoved: v => qk.setBri(v) }
          }
          Txt { visible: qk.msg !== ""; text: qk.msg; width: parent.width; wrapMode: Text.Wrap; color: Theme.dim; font.pixelSize: 11 }
        }

        // ---------- Wi-Fi ----------
        Column {
          id: wifiCol
          visible: qk.page === "wifi"
          x: 18
          y: 18
          width: parent.width - 36
          spacing: 10

          Row {
            spacing: 8
            Pill { label: "‹ назад"; onClicked: qk.page = "main" }
            Pill { label: qk.wifiOn ? "выключить" : "включить"; active: qk.wifiOn; onClicked: qk.run(["nmcli", "radio", "wifi", qk.wifiOn ? "off" : "on"]) }
            Pill { label: "обновить"; onClicked: qk.loadWifi() }
          }
          Txt { text: !qk.wifiOn ? "Wi-Fi выключен" : (qk.nets.length === 0 ? "сетей не найдено" : "доступные сети"); color: Theme.dim; font.pixelSize: 12 }
          Txt { visible: qk.ssid !== ""; width: parent.width; wrapMode: Text.Wrap; color: Theme.fg; font.pixelSize: 12; text: "сигнал " + qk.wsig + "% · канал " + (qk.wrate || "—") + " · ↓ " + qk.fmtSpeed(qk.rxSpeed) + "  ↑ " + qk.fmtSpeed(qk.txSpeed) }
          ListView {
            id: wifiList
            width: parent.width
            height: Math.min(280, contentHeight)
            clip: true
            spacing: 6
            model: qk.nets
            delegate: Entry {
              width: wifiList.width
              title: modelData.ssid
              rtext: modelData.inuse ? "подключено" : (modelData.signal + "%" + (modelData.sec ? " · " + modelData.sec : ""))
              active: modelData.inuse
              onClicked: {
                if (modelData.inuse) qk.disconnectWifi();
                else if (modelData.saved || modelData.sec === "") qk.connectWifi(modelData.ssid, "");
                else qk.askSsid = modelData.ssid;
              }
            }
          }
          Rectangle {
            visible: qk.askSsid !== ""
            width: parent.width
            height: 44
            radius: 12
            color: Theme.surface
            border.color: Theme.fg
            TextInput {
              id: pwIn
              anchors.left: parent.left
              anchors.leftMargin: 12
              anchors.right: goBtn.left
              anchors.rightMargin: 8
              anchors.verticalCenter: parent.verticalCenter
              echoMode: TextInput.Password
              color: Theme.fg
              font.family: qk.ff
              font.pixelSize: 13
              clip: true
              onAccepted: qk.connectWifi(qk.askSsid, text)
            }
            Txt {
              anchors.fill: pwIn
              verticalAlignment: Text.AlignVCenter
              text: "пароль для " + qk.askSsid
              color: Theme.muted
              font.pixelSize: 12
              visible: pwIn.text === ""
            }
            Pill {
              id: goBtn
              anchors.right: parent.right
              anchors.rightMargin: 6
              anchors.verticalCenter: parent.verticalCenter
              label: "ок"
              onClicked: qk.connectWifi(qk.askSsid, pwIn.text)
            }
            Connections {
              target: qk
              function onAskSsidChanged() {
                if (qk.askSsid !== "") { pwIn.text = ""; pwIn.forceActiveFocus(); }
              }
            }
          }
          Txt { visible: qk.msg !== ""; text: qk.msg; width: parent.width; wrapMode: Text.Wrap; color: Theme.dim; font.pixelSize: 11 }
        }

        // ---------- Bluetooth ----------
        Column {
          id: btCol
          visible: qk.page === "bt"
          x: 18
          y: 18
          width: parent.width - 36
          spacing: 10

          Row {
            spacing: 8
            Pill { label: "‹ назад"; onClicked: qk.page = "main" }
            Pill { label: qk.btOn ? "выключить" : "включить"; active: qk.btOn; onClicked: qk.run(["bluetoothctl", "power", qk.btOn ? "off" : "on"]) }
            Pill {
              label: qk.btScan ? "ищу…" : "поиск"
              active: qk.btScan
              onClicked: qk.startBtScan()
            }
            Pill {
              visible: qk.btOn && qk.btUnnamedCount > 0
              label: (qk.btShowUnnamed ? "скрыть безымянные" : "безымянные: " + qk.btUnnamedCount)
              active: qk.btShowUnnamed
              onClicked: qk.btShowUnnamed = !qk.btShowUnnamed
            }
          }
          Txt {
            width: parent.width
            wrapMode: Text.Wrap
            text: qk.btStatus()
            color: qk.btNote !== "" && !qk.btScan ? Theme.fg : Theme.dim
            font.pixelSize: 12
          }
          ListView {
            id: btList
            width: parent.width
            height: Math.min(280, contentHeight)
            clip: true
            spacing: 6
            model: qk.btShown
            delegate: Entry {
              width: btList.width
              title: modelData.name
              rtext: modelData.connected ? "подключено" : ((modelData.paired ? "подключить" : "сопрячь") + (modelData.rssi !== null && !modelData.paired ? "  " + modelData.rssi + " дБм" : ""))
              active: modelData.connected
              onClicked: {
                if (modelData.connected) qk.run(["bluetoothctl", "disconnect", modelData.mac], "отключаю…");
                else qk.run(["sh", "-c", "m=$1; if ! bluetoothctl info \"$m\" 2>/dev/null | grep -q 'Paired: yes'; then timeout 30 bluetoothctl pair \"$m\" >/dev/null 2>&1 || { echo 'не удалось сопрячь: переведи устройство в режим сопряжения и повтори'; exit 1; }; fi; bluetoothctl trust \"$m\" >/dev/null 2>&1; if timeout 20 bluetoothctl connect \"$m\" >/dev/null 2>&1; then echo 'подключено'; else echo 'не удалось подключить'; exit 1; fi", "sh", modelData.mac], "подключаю " + modelData.name + "…");
              }
            }
          }
          Txt { visible: qk.msg !== ""; text: qk.msg; width: parent.width; wrapMode: Text.Wrap; color: Theme.dim; font.pixelSize: 11 }
        }

        // ---------- звук ----------
        Column {
          id: audioCol
          visible: qk.page === "audio"
          x: 18
          y: 18
          width: parent.width - 36
          spacing: 10

          Flow {
            width: parent.width
            spacing: 8
            Pill { label: "‹ назад"; onClicked: qk.page = "main" }
            Pill { label: "вывод"; active: qk.audioTab === "out"; onClicked: qk.audioTab = "out" }
            Pill { label: "микрофон"; active: qk.audioTab === "mic"; onClicked: qk.audioTab = "mic" }
            Pill { label: "приложения"; active: qk.audioTab === "apps"; onClicked: qk.audioTab = "apps" }
          }

          // --- вывод: куда играет звук и общая громкость ---
          Column {
            visible: qk.audioTab === "out"
            width: parent.width
            spacing: 10
            Pill { label: qk.muted ? "включить звук" : "выключить звук"; active: !qk.muted; onClicked: qk.run(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]) }
            Txt { text: qk.sinks.length === 0 ? "устройств вывода нет" : "устройство вывода"; color: Theme.dim; font.pixelSize: 12 }
            ListView {
              id: sinkList
              width: parent.width
              height: Math.min(220, contentHeight)
              clip: true
              spacing: 6
              model: qk.sinks
              delegate: Entry {
                width: sinkList.width
                title: modelData.desc
                rtext: modelData.name === qk.defSink ? "выбрано" : ""
                active: modelData.name === qk.defSink
                onClicked: qk.run(["pactl", "set-default-sink", modelData.name])
              }
            }
            Row {
              width: parent.width
              spacing: 10
              Txt { text: "громкость"; width: 86; height: 28; verticalAlignment: Text.AlignVCenter; color: Theme.dim; font.pixelSize: 13 }
              Sld { width: parent.width - 142; source: qk.vol / 100; onMoved: v => qk.setVol(v) }
              Txt { text: qk.muted ? "mute" : qk.vol + "%"; width: 36; height: 28; horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter; color: qk.muted ? Theme.dim : Theme.fg; font.pixelSize: 12 }
            }
          }

          // --- микрофон: громкость, выключение, выбор устройства ввода ---
          Column {
            visible: qk.audioTab === "mic"
            width: parent.width
            spacing: 10
            Txt { visible: !qk.hasMic; width: parent.width; wrapMode: Text.Wrap; color: Theme.dim; font.pixelSize: 12; text: "микрофона нет (или PipeWire не отвечает)" }
            Pill { visible: qk.hasMic; label: qk.micMuted ? "включить микрофон" : "выключить микрофон"; active: !qk.micMuted; onClicked: qk.run(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"]) }
            Row {
              visible: qk.hasMic
              width: parent.width
              spacing: 10
              Txt { text: "микрофон"; width: 86; height: 28; verticalAlignment: Text.AlignVCenter; color: Theme.dim; font.pixelSize: 13 }
              Sld { width: parent.width - 142; source: qk.mic / 100; onMoved: v => qk.setMic(v) }
              Txt { text: qk.micMuted ? "mute" : qk.mic + "%"; width: 36; height: 28; horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter; color: qk.micMuted ? Theme.dim : Theme.fg; font.pixelSize: 12 }
            }
            Txt { visible: qk.hasMic; text: qk.sources.length === 0 ? "устройств ввода нет" : "устройство ввода"; color: Theme.dim; font.pixelSize: 12 }
            ListView {
              id: srcList
              visible: qk.hasMic
              width: parent.width
              height: Math.min(200, contentHeight)
              clip: true
              spacing: 6
              model: qk.sources
              delegate: Entry {
                width: srcList.width
                title: modelData.desc
                rtext: modelData.name === qk.defSource ? "выбрано" : ""
                active: modelData.name === qk.defSource
                onClicked: qk.run(["pactl", "set-default-source", modelData.name])
              }
            }
            Txt {
              visible: qk.defSource.indexOf("pwsp") >= 0
              width: parent.width
              wrapMode: Text.Wrap
              color: Theme.dim
              font.pixelSize: 11
              text: "по умолчанию стоит виртуальный микрофон саундпада: он подмешивает твой голос и звуки. Если выключить микрофон здесь, замолчат и звуки."
            }
          }

          // --- приложения: громкость каждого ---
          Column {
            visible: qk.audioTab === "apps"
            width: parent.width
            spacing: 10
            Txt { text: qk.apps.length === 0 ? "сейчас ничего не играет" : "громкость приложений"; color: Theme.dim; font.pixelSize: 12 }
            ListView {
              id: appList
              width: parent.width
              height: Math.min(300, contentHeight)
              clip: true
              spacing: 6
              model: qk.apps
              delegate: Item {
                width: appList.width
                height: 64
                Txt { x: 0; y: 2; width: parent.width - 84; text: modelData.name + (modelData.chat ? "  (чат)" : ""); elide: Text.ElideRight; font.pixelSize: 13; color: modelData.mute ? Theme.dim : Theme.fg }
                Pill { anchors.right: parent.right; y: -2; label: modelData.mute ? "вернуть" : "без звука"; active: modelData.mute; onClicked: qk.run(["bash", qk.scripts + "/mixer.sh", "mute", modelData.id]) }
                Row {
                  y: 34
                  width: parent.width
                  spacing: 10
                  Sld { width: parent.width - 46; source: modelData.vol / 100; onMoved: v => qk.setAppVol(modelData.id, v) }
                  Txt { text: modelData.vol + "%"; width: 36; height: 28; horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter; font.pixelSize: 12 }
                }
              }
            }
          }
          Txt { visible: qk.msg !== ""; text: qk.msg; width: parent.width; wrapMode: Text.Wrap; color: Theme.dim; font.pixelSize: 11 }
        }

        // ---------- питание ----------

        Column {
          id: nightCol
          visible: qk.page === "night"
          x: 18
          y: 18
          width: parent.width - 36
          spacing: 12

          Row {
            spacing: 8
            Pill { label: "‹ назад"; onClicked: qk.page = "main" }
            Pill { label: qk.nightOn ? "выключить" : "включить"; active: qk.nightOn; onClicked: qk.setNight(!qk.nightOn, qk.nightTemp) }
          }
          Txt { text: "температура: " + qk.nightTemp + "K (чем ниже, тем теплее)"; color: Theme.dim; font.pixelSize: 12 }
          Txt { visible: qk.nightMissing; width: parent.width; wrapMode: Text.Wrap; color: Theme.fg; font.pixelSize: 12; text: "нужен пакет gammastep: sudo dnf install gammastep. Режим включается только вручную и сам не запускается." }
          Row {
            spacing: 8
            Repeater {
              model: [4500, 3500, 2700]
              Pill { label: modelData + "K"; active: qk.nightOn && qk.nightTemp === modelData; onClicked: qk.setNight(true, modelData) }
            }
          }
          Txt { visible: qk.msg !== ""; text: qk.msg; width: parent.width; wrapMode: Text.Wrap; color: Theme.dim; font.pixelSize: 11 }
        }
        Column {
          id: powerCol
          visible: qk.page === "power"
          x: 18
          y: 18
          width: parent.width - 36
          spacing: 12

          Row {
            spacing: 8
            Pill { label: "‹ назад"; onClicked: qk.page = "main" }
            Pill { label: qk.airplane ? "режим полёта: вкл" : "режим полёта: выкл"; active: qk.airplane; onClicked: qk.run(["rfkill", qk.airplane ? "unblock" : "block", "all"]) }
          }
          Txt { text: "профиль производительности"; color: Theme.dim; font.pixelSize: 12 }
          Row {
            spacing: 8
            Repeater {
              model: qk.profiles
              Pill {
                label: qk.profileNames[modelData]
                active: qk.profile === modelData
                onClicked: qk.run(["bash", qk.scripts + "/power.sh", "set", modelData])
              }
            }
          }
          Txt { text: "сеанс"; color: Theme.dim; font.pixelSize: 12 }
          Flow {
            width: parent.width
            spacing: 8
            Pill { label: "заблокировать"; visible: qk.hasLock; onClicked: { qk.shown = false; qk.run([Quickshell.env("HOME") + "/.local/bin/rice-lock"]); } }
            Pill { label: "сон"; visible: !qk.isVm; onClicked: { qk.shown = false; qk.run(["systemctl", "suspend"]); } }
            Pill { label: "выйти"; onClicked: qk.run(["hyprctl", "dispatch", "hl.dsp.exit()"]) }
            Pill { label: qk.confirm === "reboot" ? "точно?" : "перезагрузка"; active: qk.confirm === "reboot"; onClicked: qk.confirmed("reboot", ["systemctl", "reboot"]) }
            Pill { label: qk.confirm === "off" ? "точно?" : "выключить"; active: qk.confirm === "off"; onClicked: qk.confirmed("off", ["systemctl", "poweroff"]) }
          }
          Txt { visible: qk.msg !== ""; text: qk.msg; width: parent.width; wrapMode: Text.Wrap; color: Theme.dim; font.pixelSize: 11 }
        }
      }
    }
  }
}
