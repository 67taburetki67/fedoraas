.pragma library
// Поиск прощает неверную раскладку: «сркщьшгь» находит Chromium, «ntktuhfv» находит «телеграм».
// Транслит тоже понимается: «телеграм» находит Telegram, «дискорд» Discord, «стим» Steam.
// Буквы «ё» и «е» считаются одной. Правило одно на все поля поиска в райсе.

// клавиши по местам: en[i] и ru[i] это одна и та же физическая клавиша (в конце те же клавиши с Shift)
var EN = "qwertyuiop[]asdfghjkl;'zxcvbnm,.`{}:\"<>~";
var RU = "йцукенгшщзхъфывапролджэячсмитьбюёхъжэбюё";

function fold(s) {
  return String(s === undefined || s === null ? "" : s).toLowerCase().replace(/ё/g, "е");
}

// символ, которого нет на клавишах from, остаётся как есть
function swap(s, from, to) {
  var out = "";
  for (var i = 0; i < s.length; i++) {
    var k = from.indexOf(s[i]);
    out += k < 0 ? s[i] : to[k];
  }
  return out;
}

// первым всегда идёт запрос как набран, дальше он же в другой раскладке (без повторов)
function variants(q) {
  var low = String(q || "").toLowerCase();
  var out = [fold(low)];
  [swap(low, RU, EN), swap(low, EN, RU)].forEach(function (v) {
    v = fold(v);
    if (out.indexOf(v) < 0) out.push(v);
  });
  return out;
}

// Транслит: и запрос, и текст приводятся к общему «звучанию» латиницей, после чего сравниваются.
var TR = { "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ж": "zh", "з": "z", "и": "i", "й": "i", "к": "k",
  "л": "l", "м": "m", "н": "n", "о": "o", "п": "p", "р": "r", "с": "s", "т": "t", "у": "u", "ф": "f", "х": "h", "ц": "ts",
  "ч": "ch", "ш": "sh", "щ": "sh", "ъ": "", "ы": "i", "ь": "", "э": "e", "ю": "u", "я": "ia" };

// одинаково звучащее пишется по-разному: discord и «дискорд», chrome и «хром», steam и «стим»
var SOUNDS = [[/ph/g, "f"], [/[ck]h/g, "h"], [/ck/g, "k"], [/th/g, "t"], [/c(?=[eiy])/g, "s"], [/[cq]/g, "k"], [/w/g, "v"], [/x/g, "ks"],
  [/y/g, "i"], [/j/g, "dzh"], [/ea|ee/g, "i"], [/oo/g, "u"], [/([a-z])\1+/g, "$1"]];

function key(s) {
  var t = fold(s).replace(/[а-я]/g, function (c) { return TR[c] === undefined ? c : TR[c]; });
  for (var i = 0; i < SOUNDS.length; i++) t = t.replace(SOUNDS[i][0], SOUNDS[i][1]);
  return t;
}

// Ступени поиска по порядку: как набрано, другая раскладка, транслит. needle ищется в prep(текст), weight: насколько
// ступень слабее набранного (для сортировки в лаунчере). Транслит из латиницы в кириллицу нужен только спискам
// (both): в лаунчере он тащил бы приложения из-за случайных слогов в русских описаниях.
function levels(q, both) {
  var out = variants(q).map(function (v, i) { return { needle: v, prep: fold, weight: i === 0 ? 1 : 0.4 }; });
  var k = key(q);
  if (k.length >= 2 && (both || /[а-яё]/i.test(q))) out.push({ needle: k, prep: key, weight: 0.3 });
  return out;
}

function hit(level, text) {
  return level.prep(text).indexOf(level.needle) >= 0;
}

// какую ступень искать: первую, которая хоть что-то находит. Набранное как есть всегда важнее,
// поэтому при верной раскладке чужие совпадения в список не подмешиваются.
function pick(items, q, textOf) {
  var lv = levels(q, true);
  for (var i = 0; i < lv.length; i++) {
    for (var j = 0; j < items.length; j++) {
      if (hit(lv[i], textOf(items[j]))) return lv[i];
    }
  }
  return lv[0];
}

function filter(items, q, textOf) {
  var level = pick(items, q, textOf);
  if (level.needle === "") return items.slice();
  return items.filter(function (x) { return hit(level, textOf(x)); });
}
