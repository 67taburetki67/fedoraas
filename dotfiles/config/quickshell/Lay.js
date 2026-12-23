.pragma library
// Поиск прощает неверную раскладку: «сркщьшгь» находит Chromium, «ntktuhfv» находит «телеграм».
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

// какой из вариантов искать: первый, который хоть что-то находит. Набранное как есть всегда важнее,
// поэтому при верной раскладке чужие совпадения в список не подмешиваются.
function pick(items, q, textOf) {
  var vs = variants(q);
  for (var i = 0; i < vs.length; i++) {
    for (var j = 0; j < items.length; j++) {
      if (fold(textOf(items[j])).indexOf(vs[i]) >= 0) return vs[i];
    }
  }
  return vs[0];
}

function filter(items, q, textOf) {
  var needle = pick(items, q, textOf);
  if (needle === "") return items.slice();
  return items.filter(function (x) { return fold(textOf(x)).indexOf(needle) >= 0; });
}
