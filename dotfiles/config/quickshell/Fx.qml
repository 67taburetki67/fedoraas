pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Анимации панелей райса (быстрые настройки, лаунчер, шпаргалка, острова и т.д.). Выбор в настройках (SUPER+\, страница «Окна»):
// anim_rice_open и anim_rice_close (none fade pop drop rise slide zoom bounce), общая скорость anim_speed (slow normal fast),
// всё в ~/.config/fedoraas/settings.conf.
// Панель держит прогресс p (0: скрыта, 1: показана), который плавно идёт за shown через Behavior, и берёт из него прозрачность,
// масштаб и сдвиг: Fx.op(p, shown), Fx.sc(p, shown), Fx.dx(p, shown), Fx.dy(p, shown). Стиль выбирается по направлению:
// открытие читает anim_rice_open, закрытие anim_rice_close. На p = 1 любой стиль даёт «как есть», поэтому смена стиля посреди движения не прыгает.
// Для островков (они растут из таблетки) стиль меняет характер движения: islandDur, islandEase, islandOver.
Singleton {
  id: fx

  property var flags: ({})
  readonly property var known: ["none", "fade", "pop", "drop", "rise", "slide", "zoom", "bounce"]
  readonly property string openStyle: known.indexOf(flags["anim_rice_open"]) >= 0 ? flags["anim_rice_open"] : "pop"
  readonly property string closeStyle: known.indexOf(flags["anim_rice_close"]) >= 0 ? flags["anim_rice_close"] : "pop"
  // множитель длительности: медленнее, как есть, быстрее
  readonly property real speedK: flags["anim_speed"] === "slow" ? 1.8 : (flags["anim_speed"] === "fast" ? 0.55 : 1)

  FileView {
    path: Quickshell.env("HOME") + "/.config/fedoraas/settings.conf"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: fx.flags = Util.parseKv(text())
    onLoadFailed: fx.flags = ({})
  }

  function st(shown) { return shown ? openStyle : closeStyle; }
  function clamp(v) { return Math.max(0, Math.min(1, v)); }

  // длительность, мс
  function dur(shown) {
    const s = st(shown);
    if (s === "none") return 1;
    const base = { fade: 200, pop: 240, drop: 280, rise: 280, slide: 260, zoom: 300, bounce: 420 }[s] || 240;
    return Math.max(1, Math.round(base * speedK * (shown ? 1 : 0.85)));
  }
  // кривая: у «bounce» при открытии есть перелёт
  function ease(shown) { return (shown && st(shown) === "bounce") ? Easing.OutBack : Easing.OutCubic; }

  // прозрачность
  function op(p, shown) { return clamp(st(shown) === "fade" ? p : p * 1.4); }
  // масштаб
  function sc(p, shown) {
    switch (st(shown)) {
      case "pop": return 0.96 + 0.04 * p;
      case "zoom": return 0.80 + 0.20 * p;
      case "bounce": return 0.70 + 0.30 * p;
      default: return 1;
    }
  }
  // сдвиг по горизонтали и вертикали, пикселей
  function dx(p, shown) { return st(shown) === "slide" ? (1 - p) * 90 : 0; }
  function dy(p, shown) {
    switch (st(shown)) {
      case "pop": return -(1 - p) * 20;
      case "drop": return -(1 - p) * 70;
      case "rise": return (1 - p) * 70;
      default: return 0;
    }
  }

  // острова: длительность, кривая и сила отскока
  function islandDur(shown) {
    const s = st(shown);
    if (s === "none") return 1;
    const base = { fade: 260, pop: 300, drop: 300, rise: 300, slide: 300, zoom: 220, bounce: 440 }[s] || 300;
    return Math.max(1, Math.round(base * speedK));
  }
  function islandEase(shown) {
    const s = st(shown);
    return (s === "pop" || s === "zoom" || s === "bounce") ? Easing.OutBack : Easing.OutCubic;
  }
  function islandOver(shown) {
    const s = st(shown);
    return s === "bounce" ? 1.7 : (s === "zoom" ? 0.35 : (s === "pop" ? 0.7 : 0));
  }
}
