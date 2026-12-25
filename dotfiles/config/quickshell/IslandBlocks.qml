import QtQuick

// Блоки острова, которые можно скрыть: всё, что ниже скрытого, сдвигается вверх.
QtObject {
  property var hidden: []     // ключи скрытых блоков
  property var list: []       // [{ k: "graph", h: 64 }, ...] сверху вниз

  function shown(k) { return (hidden || []).indexOf(k) < 0; }
  // на сколько поднять блок k: сумма высот скрытых блоков выше него
  function shift(k) {
    let s = 0;
    const l = list || [];
    for (let i = 0; i < l.length; i++) {
      if (l[i].k === k) break;
      if (!shown(l[i].k)) s += l[i].h;
    }
    return s;
  }
  readonly property real cut: {
    let s = 0;
    const l = list || [];
    for (let i = 0; i < l.length; i++) if (!shown(l[i].k)) s += l[i].h;
    return s;
  }
}
