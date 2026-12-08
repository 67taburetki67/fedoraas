// Логика островов cpu и ram без Qt: функции достаются из QML-файлов и проверяются в node.
// Запуск: node tests/island_stats/logic.js
const fs = require("fs"), path = require("path"), assert = require("assert");
const qs = path.join(__dirname, "..", "..", "dotfiles", "config", "quickshell");
function grab(file, names) {
  const src = fs.readFileSync(path.join(qs, file), "utf8");
  return names.map(n => {
    const m = src.match(new RegExp("  function " + n + "\\(.*?\\n  \\}", "s"));
    if (!m) throw new Error("в " + file + " нет функции " + n);
    return m[0];
  }).join("\n");
}
const U = new Function(grab("Util.qml", ["parseKv", "parseList", "parseTop", "appendHist", "memModel", "parseApps", "gpuModel"]) +
  "\nreturn { parseKv, parseList, parseTop, appendHist, memModel, parseApps, gpuModel };")();
const F = new Function(grab("IslandFrame.qml", ["fmtKb", "plural"]) + "\nreturn { fmtKb, plural };")();
let fails = 0;
function t(name, fn) { try { fn(); console.log("[ ok ] " + name); } catch (e) { fails++; console.log("[FAIL] " + name + "\n       " + e.message.split("\n")[0]); } }

t("parseKv: значение с «=», пустое значение, мусор", () => {
  const m = U.parseKv("a=1\nb=x=y\n\nmusor\n=net\nc=");
  assert.strictEqual(m.a, "1"); assert.strictEqual(m.b, "x=y"); assert.strictEqual(m.c, "");
  assert.ok(!("musor" in m)); assert.deepStrictEqual(Object.keys(m).sort(), ["a", "b", "c"]);
});
t("parseList: ограничивает 0..100, мусор даёт 0, пусто даёт []", () => {
  assert.deepStrictEqual(U.parseList("12,3,x,400,-5"), [12, 3, 0, 100, 0]);
  assert.deepStrictEqual(U.parseList(""), []);
  assert.deepStrictEqual(U.parseList(undefined), []);
});
t("parseTop: имя с пробелами, скобками, «|» и «:» не ломается", () => {
  const m = { tc1: "Web Content\x1f20.0", tc2: "a (b) | c: d\x1f2.5", tc3: "без числа" };
  assert.deepStrictEqual(U.parseTop(m, "tc", 3), [{ name: "Web Content", v: 20 }, { name: "a (b) | c: d", v: 2.5 }]);
  assert.deepStrictEqual(U.parseTop({}, "tc", 3), []);
  assert.deepStrictEqual(U.parseTop({ tc1: "x\x1fNaN" }, "tc", 3), []);
});
t("appendHist: добавляет, обрезает до max, начинает заново после паузы", () => {
  assert.deepStrictEqual(U.appendHist([1, 2], 3, false, 5), [1, 2, 3]);
  assert.deepStrictEqual(U.appendHist([1, 2, 3, 4, 5], 6, false, 5), [2, 3, 4, 5, 6]);
  assert.deepStrictEqual(U.appendHist([1, 2], 3, true, 5), [3]);
  assert.deepStrictEqual(U.appendHist(undefined, 1, false, 5), [1]);
  const a = [1, 2]; U.appendHist(a, 3, false, 5); assert.deepStrictEqual(a, [1, 2], "исходный массив не меняется");
});
t("memModel: приложения + кэш + свободно = всего, проценты, swap", () => {
  const r = U.memModel({ memtotal: "16000000", memfree: "4000000", memavail: "10000000", swaptotal: "4000000", swapfree: "3000000" });
  assert.deepStrictEqual(r, { total: 16000000, used: 6000000, cache: 6000000, free: 4000000, pct: 38, swapTotal: 4000000, swapUsed: 1000000 });
  assert.strictEqual(r.used + r.cache + r.free, r.total);
});
t("memModel: пустые данные и абсурдные значения не дают NaN и минусов", () => {
  assert.deepStrictEqual(U.memModel({}), { total: 0, used: 0, cache: 0, free: 0, pct: 0, swapTotal: 0, swapUsed: 0 });
  const r = U.memModel({ memtotal: "1000", memfree: "400", memavail: "99999", swaptotal: "10", swapfree: "50" });
  assert.ok(r.used >= 0 && r.cache >= 0 && r.free >= 0 && r.swapUsed >= 0, JSON.stringify(r));
  assert.ok(r.used + r.cache + r.free <= 1000 + 1e-9, JSON.stringify(r));
});
t("fmtKb: КиБ, МиБ, ГиБ и плохой ввод", () => {
  assert.strictEqual(F.fmtKb(0), "0 КиБ"); assert.strictEqual(F.fmtKb(512), "512 КиБ");
  assert.strictEqual(F.fmtKb(1024), "1 МиБ"); assert.strictEqual(F.fmtKb(2048 + 300), "2 МиБ");
  assert.strictEqual(F.fmtKb(1572864), "1.5 ГиБ"); assert.strictEqual(F.fmtKb(undefined), "0 КиБ"); assert.strictEqual(F.fmtKb(-5), "0 КиБ");
});
t("plural: поток, потока, потоков", () => {
  const p = n => F.plural(n, "поток", "потока", "потоков");
  const want = { 1: "поток", 2: "потока", 4: "потока", 5: "потоков", 11: "потоков", 12: "потоков", 14: "потоков", 21: "поток", 22: "потока", 25: "потоков", 101: "поток", 111: "потоков", 0: "потоков" };
  for (const [n, w] of Object.entries(want)) assert.strictEqual(p(+n), w, n);
});
t("parseApps: имя с пробелами, mute, чат, лишнее после четырёх отбрасывается", () => {
  const m = U.parseKv("apps=5\napp1=52\x1fFirefox\x1f63\x1f0\x1f0\napp2=60\x1fDiscord\x1f100\x1f0\x1f1\napp3=70\x1fMy Game 2\x1f500\x1f1\x1f0\napp4=71\x1f\x1f10\x1f0\x1f0\napp5=80\x1fx\x1f1\x1f0\x1f0");
  const a = U.parseApps(m);
  assert.strictEqual(a.length, 4);
  assert.deepStrictEqual(a[0], { id: "52", name: "Firefox", vol: 63, mute: false, chat: false });
  assert.strictEqual(a[1].chat, true);
  assert.strictEqual(a[2].name, "My Game 2"); assert.strictEqual(a[2].vol, 150); assert.strictEqual(a[2].mute, true);
  assert.strictEqual(a[3].name, "приложение");
});
t("parseApps: пусто, мусор и обрезанные строки не роняют", () => {
  assert.deepStrictEqual(U.parseApps({}), []);
  assert.deepStrictEqual(U.parseApps({ apps: "2", app1: "мусор", app2: "" }), []);
});
t("gpuModel: NVIDIA с данными", () => {
  const g = U.gpuModel(U.parseKv("gpu_vendor=nvidia\ngpu_name=RTX 4060 8GB\ngpu_state=active\ngpu_hybrid=1\ngpu=37\ngtemp=52\nvram_used=1234\nvram_total=6144\ngpower=41\ngclock=1500\ngame=auto"));
  assert.deepStrictEqual(g, { vendor: "nvidia", name: "RTX 4060 8GB", state: "active", hybrid: true, pct: 37, temp: 52, vramUsed: 1234, vramTotal: 6144, power: 41, clock: 1500, game: "auto" });
});
t("gpuModel: пустые поля это -1, загрузка зажата в 0..100, карта спит", () => {
  const g = U.gpuModel(U.parseKv("gpu_vendor=nvidia\ngpu_state=asleep\ngpu_hybrid=1\ngpu=\ngtemp=\nvram_used=\ngame=off"));
  assert.strictEqual(g.state, "asleep"); assert.strictEqual(g.pct, -1); assert.strictEqual(g.temp, -1); assert.strictEqual(g.vramUsed, -1);
  assert.strictEqual(U.gpuModel({ gpu: "250" }).pct, 100);
  const n = U.gpuModel({});
  assert.strictEqual(n.vendor, "none"); assert.strictEqual(n.state, "nodata"); assert.strictEqual(n.hybrid, false); assert.strictEqual(n.game, "off");
});
console.log("провалено:", fails); process.exit(fails ? 1 : 0);
