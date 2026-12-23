// Поиск с неверной раскладкой (Lay.js) и то, что он подключён во всех полях поиска. Без Qt: код достаётся из QML.
// Запуск: node tests/layout/logic.js
const fs = require("fs"), path = require("path"), assert = require("assert");
const qs = path.join(__dirname, "..", "..", "dotfiles", "config", "quickshell");
const read = f => fs.readFileSync(path.join(qs, f), "utf8");

const laySrc = read("Lay.js").replace(/^\.pragma library$/m, "");
const Lay = new Function(laySrc + "\nreturn { fold, swap, variants, key, levels, hit, rough, pick, filter, EN, RU };")();

let fails = 0;
function t(name, fn) { try { fn(); console.log("[ ok ] " + name); } catch (e) { fails++; console.log("[FAIL] " + name + "\n       " + e.message.split("\n")[0]); } }

// тело «{ … }», начинающееся сразу после head (до «\n  }» с тем же отступом)
function body(file, head) {
  const src = read(file), a = src.indexOf(head);
  if (a < 0) throw new Error("в " + file + " нет: " + head);
  const b = src.indexOf("\n  }", a);
  return src.slice(a + head.length, b);
}

t("таблицы клавиш одной длины", () => assert.strictEqual(Lay.EN.length, Lay.RU.length));
t("сркщьшгь это chromium, ашкуащч это firefox", () => {
  assert(Lay.variants("сркщьшгь").includes("chromium"));
  assert(Lay.variants("Ашкуащч").includes("firefox"));
});
t("ntktuhfv это телеграм; знаки на буквенных клавишах тоже переводятся", () => {
  assert(Lay.variants("ntktuhfv").includes("телеграм"));
  assert(Lay.variants(",j;hf").includes("божра"));
  assert(Lay.variants("{jhjij}").includes("хорошоъ"));
});
t("первым всегда набранное; повторов нет; пустое и null не ломают", () => {
  assert.strictEqual(Lay.variants("Firefox")[0], "firefox");
  assert.deepStrictEqual(Lay.variants("12 "), ["12 "]);
  assert.deepStrictEqual(Lay.variants(""), [""]);
  assert.deepStrictEqual(Lay.variants(null), [""]);
});
t("ё и е считаются одной буквой", () => {
  assert.strictEqual(Lay.filter(["Ещё", "мёд"], "еще", x => x).length, 1);
  assert.strictEqual(Lay.filter(["мед"], "мёд", x => x).length, 1);
  assert.strictEqual(Lay.filter(["мёд"], "v`l", x => x).length, 1);
});
t("набранное как есть важнее: пока оно что-то находит, другая раскладка не подмешивается", () => {
  const items = ["news", "тусовка", "Chromium"];
  assert.deepStrictEqual(Lay.filter(items, "ne", x => x), ["news"]);
  assert.deepStrictEqual(Lay.filter(items, "ne".replace("n", "т").replace("e", "у"), x => x), ["тусовка"]);
  assert.deepStrictEqual(Lay.filter(items, "сркщ", x => x), ["Chromium"]);
  assert.deepStrictEqual(Lay.filter(items, "zzz", x => x), []);
});
t("filter с пустым запросом отдаёт всё новой копией", () => {
  const items = [2, 1], out = Lay.filter(items, "", x => x);
  assert.deepStrictEqual(out, items); assert.notStrictEqual(out, items);
});

t("транслит: телеграм это telegram, дискорд это discord, стим это steam", () => {
  const names = ["Telegram Desktop", "Discord", "Steam", "Google Chrome", "YouTube", "Obsidian", "Yandex Browser", "Visual Studio Code", "LibreOffice"];
  const find = q => Lay.filter(names, q, x => x);
  for (const [q, name] of [["телеграм", 0], ["дискорд", 1], ["стим", 2], ["хром", 3], ["ютуб", 4], ["обсидиан", 5], ["яндекс", 6], ["код", 7], ["либреофис", 8]])
    assert.deepStrictEqual(find(q), [names[name]], q);
});
t("транслит в обратную сторону в списках: privet находит «привет»", () => {
  assert.deepStrictEqual(Lay.filter(["привет мир", "пока"], "privet", x => x), ["привет мир"]);
});
t("транслит последняя ступень: раскладка и набранное важнее, одна буква не транслитерируется", () => {
  assert.deepStrictEqual(Lay.filter(["стим как он есть", "Steam"], "стим", x => x), ["стим как он есть"]);
  assert.strictEqual(Lay.levels("сьь").length, Lay.variants("сьь").length);
  assert.deepStrictEqual(Lay.filter(["Steam"], "zzz", x => x), []);
});

const APPS = ["Firefox", "Spotify", "Skype", "Viber", "Wine", "Telegram Desktop", "Thunderbird", "KDE Connect", "Inkscape", "Files"];
t("грубая ступень: фаерфокс, спотифай, скайп, вайбер, вайн, телега, тандерберд находятся", () => {
  for (const [q, name] of [["фаерфокс", 0], ["файрфокс", 0], ["спотифай", 1], ["скайп", 2], ["вайбер", 3], ["вайн", 4], ["телега", 5], ["тандерберд", 6], ["кдеконнект", 7], ["инкскейп", 8]])
    assert.deepStrictEqual(Lay.filter(APPS, q, x => x), [APPS[name]], q);
});
t("грубая ступень: не для коротких и не для латиницы, и только когда иначе ничего нет", () => {
  assert.strictEqual(Lay.rough("вин"), null);
  assert.strictEqual(Lay.rough("skaip"), null);
  assert.deepStrictEqual(Lay.filter(APPS, "skaip", x => x), []);
  assert.deepStrictEqual(Lay.filter(["System Monitor", "Steam"], "стим", x => x), ["Steam"]);
});

t("буфер обмена: поиск в чужой раскладке", () => {
  const f = new Function("Lay", "query", "items", body("ClipPanel.qml", "readonly property var results: {"));
  const items = [{ hay: "chromium --incognito" }, { hay: "привет мир" }];
  assert.strictEqual(f(Lay, " сркщь ", items)[0], items[0]);
  assert.strictEqual(f(Lay, "Ghbdtn", items)[0], items[1]);
  assert.strictEqual(f(Lay, "", items), items);
});
t("звуки: поиск по имени и по группе", () => {
  const f = new Function("Lay", "query", "items", body("SoundPad.qml", "readonly property var results: {"));
  const items = [{ name: "Bruh", group: "memes" }, { name: "Гудок", group: "Авто" }];
  assert.deepStrictEqual(f(Lay, "икгр", items), [items[0]]);
  assert.deepStrictEqual(f(Lay, "fdnj", items), [items[1]]);
});
t("заметки: поиск по названию и пунктам, закреплённые сверху", () => {
  const f = new Function("Lay", "query", "boards", "rev", body("NotesView.qml", "readonly property var sorted: {"));
  const boards = [{ title: "a", items: [{ text: "docker compose" }], updated: 2 }, { title: "b", items: [{ text: "docker" }], updated: 1, pinned: true }];
  assert.deepStrictEqual(f(Lay, "вщслук", boards, 0).map(b => b.title), ["b", "a"]);
  assert.strictEqual(boards[0].title, "a");
});
t("автозапуск: уже добавленное не предлагается, раскладка любая", () => {
  const f = new Function("Lay", "filter", "items", "apps", body("SettingsAutostart.qml", "function filtered() {"));
  const apps = [{ id: "tg", name: "Telegram" }, { id: "st", name: "Steam" }];
  assert.deepStrictEqual(f(Lay, "еудупкфь", [], apps), [apps[0]]);
  assert.deepStrictEqual(f(Lay, "еудупкфь", [{ id: "tg" }], apps), []);
});
t("шпаргалка: строка ищется в той раскладке, в которой что-то есть", () => {
  const src = read("Cheatsheet.qml");
  const a = src.indexOf("  function hay(it)"), b = src.indexOf("  function count(g)");
  const code = src.slice(a, b).replace(/readonly property var level: (.*)/, "const level = $1;");
  const mk = query => new Function("Lay", "query", "groups", code + "\nreturn match;")(Lay, query, [{ items: [{ keys: "SUPER + N", desc: "быстрые настройки" }, { keys: "SUPER + Q", desc: "закрыть окно" }] }]);
  const shown = q => ["быстрые настройки", "закрыть окно"].filter((d, i) => mk(q)({ keys: i ? "SUPER + Q" : "SUPER + N", desc: d }));
  assert.deepStrictEqual(shown("pfrhsnm"), ["закрыть окно"]);
  assert.deepStrictEqual(shown("ыгзук"), ["быстрые настройки", "закрыть окно"]);
  assert.deepStrictEqual(shown(""), ["быстрые настройки", "закрыть окно"]);
});

// лаунчер: настоящие sc, best, actionList, calc из Launcher.qml с поддельными приложениями
const L = read("Launcher.qml");
const lc = L.slice(L.indexOf("  function sc(text, q, loose)"), L.indexOf("  readonly property var results:"));
const calc = new Function("Lay", "ln", "Quickshell", lc + "\nreturn calc;")(Lay, { bin: "/b" }, { env: () => "/home/x" });
const app = (name, extra) => Object.assign({ id: name, name, genericName: "", comment: "", keywords: [], icon: "" }, extra || {});
const apps = [app("Chromium"), app("Mycj"), app("Телеграм"), app("Files", { comment: "Просмотр файлов" })];
const find = q => calc(q, apps, {}, ["purple"]);
t("лаунчер: сркщьшгь находит Chromium первым, ntktuhfv находит Телеграм", () => {
  assert.strictEqual(find("сркщьшгь")[0].title, "Chromium");
  assert.strictEqual(find("chromium")[0].title, "Chromium");
  assert.strictEqual(find("ntktuhfv")[0].title, "Телеграм");
});
t("лаунчер: «телеграм» находит Telegram, «стим» Steam, латиницей транслит не включается", () => {
  const list = [app("Telegram Desktop"), app("Steam"), app("Files", { comment: "Просмотр файлов и тем" })];
  const titles = q => calc(q, list, {}, []).filter(r => r.kind === "app").map(r => r.title);
  assert.deepStrictEqual(titles("телеграм"), ["Telegram Desktop"]);
  assert.strictEqual(titles("стим")[0], "Steam");   // ниже может остаться нечёткое совпадение по русскому описанию
  assert.deepStrictEqual(titles("te"), ["Telegram Desktop", "Steam"]);   // «те» из описания Files не подмешивается
});
t("лаунчер: фаерфокс находит Firefox, даже если буквы вразброс есть в чужом описании", () => {
  const list = [app("Firefox"), app("Справка", { comment: "файлы, аналитика, ещё разные формы оформления кнопок сайта" })];
  assert.strictEqual(calc("фаерфокс", list, {}, []).map(r => r.title)[0], "Firefox");
  assert.deepStrictEqual(calc("телега", [app("Telegram Desktop")], {}, []).map(r => r.title), ["Telegram Desktop"]);
});
t("лаунчер: пока что-то нашлось целым куском, угадывание по согласным молчит; действий не угадывает", () => {
  const list = [app("System Monitor"), app("Steam")];
  assert.deepStrictEqual(calc("стим", list, {}, []).filter(r => r.kind === "app").map(r => r.title), ["Steam"]);
  assert.deepStrictEqual(calc("вакалчат", [], {}, []), []);   // согласные как у «выключить», но действие не предлагается
});
t("лаунчер: действия тоже в обеих раскладках, выключение всё так же с подтверждением", () => {
  const off = find("dsrk.xbnm")[0];
  assert.strictEqual(off.title, "Выключить"); assert.strictEqual(off.confirm, true);
});
t("лаунчер: набранное как есть выше другой раскладки, мусор не находится", () => {
  // «cj» это «со» → «Сон»: настоящее совпадение в середине имени всё равно выше
  assert.deepStrictEqual(find("cj").map(r => r.title), ["Mycj", "Сон"]);
  assert.strictEqual(find("сьь").length, 0);
});
t("лаунчер: в другой раскладке нет нечёткого поиска (буквы вразнобой)", () => {
  assert.strictEqual(find("chm")[0].title, "Chromium");   // как набрано: нечёткий работает
  assert.deepStrictEqual(find("срь").map(r => r.title), []);
});
t("лаунчер: команда «>» и поиск «?» не переводятся", () => {
  const cmd = find(">сркщьшгь").find(r => r.key === "cmd");
  assert.strictEqual(cmd.cmd[2], "setsid -f сркщьшгь >/dev/null 2>&1");
  const web = find("?ghbdtn").find(r => r.key === "web");
  assert.strictEqual(web.cmd[1], "https://duckduckgo.com/?q=ghbdtn");
});

process.exit(fails ? 1 : 0);
