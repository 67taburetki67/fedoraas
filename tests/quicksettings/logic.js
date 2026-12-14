// Логика быстрых настроек (SUPER+N) без Quickshell: куски кода достаются прямо из QuickSettings.qml и выполняются в node.
// Проверяется то, что легко сломать незаметно: итог поиска Bluetooth словами, разбор вывода audio.sh и список приложений.
const fs = require("fs");
const path = require("path");
const assert = require("assert");
const file = process.argv[2] || path.join(__dirname, "..", "..", "dotfiles", "config", "quickshell", "QuickSettings.qml");
const src = fs.readFileSync(file, "utf8");

// от открывающей скобки с позиции i до парной закрывающей (строки и комментарии здесь простые)
function block(from) {
  const i = src.indexOf("{", from);
  let depth = 0, inStr = null;
  for (let k = i; k < src.length; k++) {
    const c = src[k];
    if (inStr) { if (c === "\\") k++; else if (c === inStr) inStr = null; continue; }
    if (c === '"' || c === "'" || c === "`") { inStr = c; continue; }
    if (c === "{") depth++;
    else if (c === "}" && --depth === 0) return src.slice(i + 1, k);
  }
  throw new Error("нет парной скобки");
}
function fn(name) {
  const at = src.indexOf("  function " + name + "(");
  if (at < 0) throw new Error("нет функции " + name);
  const args = src.slice(src.indexOf("(", at) + 1, src.indexOf(")", at));
  return new Function("ctx", "with (ctx) { return (function(" + args + ") {" + block(at) + "}); }");
}
function handler(processId) {
  const at = src.indexOf("id: " + processId);
  if (at < 0) throw new Error("нет Process " + processId);
  const h = src.indexOf("onStreamFinished", at);
  return new Function("text", "qk", block(h));
}
const mk = (o) => Object.assign({ btOn: true, btScan: false, btNote: "", btScanErr: "", btList: [], btShowUnnamed: false }, o);
function ctxOf(o) {
  const c = mk(o);
  Object.defineProperty(c, "btShown", { get() { return c.btShowUnnamed ? c.btList : c.btList.filter(d => d.named); } });
  Object.defineProperty(c, "btUnnamedCount", { get() { return c.btList.filter(d => !d.named).length; } });
  return c;
}
const dev = (name, paired, named = true) => ({ mac: "AA:" + name, name, paired, named, connected: false, rssi: -50 });
function summary(o) { const c = ctxOf(o); c.scanSummary = fn("scanSummary")(c); return c.scanSummary(); }
function status(o) { const c = ctxOf(o); c.scanSummary = fn("scanSummary")(c); return fn("btStatus")(c)(); }

// итог поиска
assert.match(summary({ btList: [] }), /новых устройств рядом не нашёл/);
assert.match(summary({ btList: [dev("mine", true)] }), /новых устройств рядом не нашёл/, "сопряжённые не считаются найденными");
assert.match(summary({ btScanErr: "Bluetooth заблокирован: rfkill unblock bluetooth" }), /^поиск не удался: Bluetooth заблокирован/);
assert.match(summary({ btList: [dev("x", false, false), dev("y", false, false)] }), /только устройства без имени \(2\)/);
assert.match(summary({ btList: [dev("Buds", false), dev("z", false, false)] }), /найдено новых устройств: 1 \(ещё без имени: 1\)/);
assert.match(summary({ btList: [dev("Buds", false), dev("Mouse", false)] }), /найдено новых устройств: 2$/);
// строка состояния на странице: выключено, идёт поиск, итог поиска, пусто
assert.strictEqual(status({ btOn: false }), "Bluetooth выключен");
assert.strictEqual(status({ btScan: true }), "ищу…");
assert.strictEqual(status({ btScan: true, btList: [dev("Buds", false)] }), "ищу… найдено: 1");
assert.strictEqual(status({ btNote: "поиск закончен: x", btList: [dev("a", true)] }), "поиск закончен: x");
assert.match(status({ btList: [] }), /нажми «поиск»/);
assert.match(status({ btList: [dev("x", false, false)] }), /без имени рядом: 1/);
assert.strictEqual(status({ btScan: true, btNote: "старый итог" }), "ищу…", "во время поиска старый итог не показывается");

// разбор вывода audio.sh
const audio = handler("audioProc");
const sinks = JSON.stringify([{ name: "out1", description: "Динамики" }, { name: "out2" }]);
const srcs = JSON.stringify([{ name: "alsa_input.mic", description: "Микрофон" }, { name: "out1.monitor", description: "Monitor of Динамики" }, { name: "pwsp-virtual-mic" }]);
const q = {};
audio(sinks + "\n##default\nout1\n##sources\n" + srcs + "\n##defsource\npwsp-virtual-mic\n", q);
assert.deepStrictEqual(q.sinks, [{ name: "out1", desc: "Динамики" }, { name: "out2", desc: "out2" }]);
assert.strictEqual(q.defSink, "out1");
assert.deepStrictEqual(q.sources.map(s => s.name), ["alsa_input.mic", "pwsp-virtual-mic"], "мониторы выходов не микрофоны");
assert.strictEqual(q.defSource, "pwsp-virtual-mic");
const q2 = {};
audio("\n##default\n##sources\n\n##defsource\n", q2);   // PipeWire молчит
assert.deepStrictEqual([q2.sinks, q2.sources, q2.defSink, q2.defSource], [[], [], "", ""]);

// список приложений (mixer.sh list)
const apps = handler("appsProc");
const q3 = {};
apps("52\x1fFirefox\x1f63\x1f0\x1f0\n60\x1fDiscord\x1f100\x1f1\x1f1\n\nмусор\n", q3);
assert.deepStrictEqual(q3.apps, [{ id: "52", name: "Firefox", vol: 63, mute: false, chat: false }, { id: "60", name: "Discord", vol: 100, mute: true, chat: true }]);
console.log("ok");
