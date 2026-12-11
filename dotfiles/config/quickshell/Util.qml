pragma Singleton
import QtQuick

QtObject {
  // абсолютный путь в безопасный file:// URL: пробелы, #, ?, % и кириллица в именах файлов не ломают загрузку
  function fileUrl(path) {
    if (!path) return "";
    return "file://" + String(path).split("/").map(encodeURIComponent).join("/");
  }

  // Позиция трека. Многие плееры (особенно браузеры) не отдают позицию или всё время отдают 0:
  // тогда время считаем сами (его прибавляет таймер), а сбрасываем только на новом треке.
  function mergePos(reported, prevPos, sameTrack, playing) {
    const r = parseFloat(reported);
    const have = reported !== undefined && reported !== "" && !isNaN(r);
    if (!sameTrack) return have ? r : 0;
    if (!have) return prevPos;
    if (r === 0 && playing && prevPos > 2) return prevPos;   // плеер застрял на нуле, хотя трек идёт
    return r;
  }

  // Звуковой выход без звуковой карты (виртуалка) приходит как auto_null с описанием "(null)": это не устройство
  function realSink(s) {
    return !!s && s.name !== "auto_null" && s.description !== "(null)";
  }

  // ---- острова cpu и ram (данные приходят из scripts/stats.sh) ----

  // строки «ключ=значение» в словарь (значение может содержать «=»)
  function parseKv(txt) {
    const m = {};
    String(txt).split("\n").forEach(l => {
      const i = l.indexOf("=");
      if (i > 0) m[l.slice(0, i)] = l.slice(i + 1);
    });
    return m;
  }

  // «us,ru» в массив строк; пустая строка даёт пустой массив
  function csv(s) {
    return s ? String(s).split(",").filter(x => x !== "") : [];
  }

  // «12,3,0,44» в массив чисел; пустая строка даёт пустой массив
  function parseList(s) {
    if (s === undefined || s === null || String(s).trim() === "") return [];
    return String(s).split(",").map(x => Math.max(0, Math.min(100, parseInt(x) || 0)));
  }

  // топ-список: ключи prefix1..prefixN со значением «имя\x1fчисло» (в именах бывают « | » и «:», поэтому разделитель \x1f)
  function parseTop(m, prefix, n) {
    const out = [];
    for (let i = 1; i <= n; i++) {
      const raw = m[prefix + i];
      if (raw === undefined || raw === "") continue;
      const j = raw.lastIndexOf("\x1f");
      if (j < 0) continue;
      const v = parseFloat(raw.slice(j + 1));
      if (!isFinite(v)) continue;
      out.push({ name: raw.slice(0, j), v: v });
    }
    return out;
  }

  // История для графика: новое значение в конец, не больше max точек.
  // Если прошлый замер был давно (остров был закрыт), график начинается заново, а не тянет старую линию.
  function appendHist(arr, v, stale, max) {
    const base = (stale || !arr) ? [] : arr;
    const next = base.concat([v]);
    return next.length > max ? next.slice(next.length - max) : next;
  }

  // Память из строк stats.sh ram (килобайты). Выкладка по «Всего = приложения + кэш + свободно»:
  // приложения = всего − доступно, кэш = доступно − свободно (его система отдаёт, когда нужно).
  function memModel(m) {
    const total = Math.max(0, parseInt(m.memtotal) || 0);
    const free = Math.max(0, parseInt(m.memfree) || 0);
    const avail = Math.max(free, Math.min(total, parseInt(m.memavail) || 0));
    const swapTotal = Math.max(0, parseInt(m.swaptotal) || 0);
    const swapFree = Math.max(0, Math.min(swapTotal, parseInt(m.swapfree) || 0));
    const used = Math.max(0, total - avail);
    return {
      total: total,
      used: used,
      cache: avail - free,
      free: free,
      pct: total > 0 ? Math.round(used * 100 / total) : 0,
      swapTotal: swapTotal,
      swapUsed: swapTotal - swapFree
    };
  }

  // приложения со звуком из mixer.sh: app1=id\x1fимя\x1fгромкость\x1fmute\x1fэто голосовой чат (0/1)
  function parseApps(m) {
    const out = [];
    const n = Math.min(4, parseInt(m.apps) || 0);
    for (let i = 1; i <= n; i++) {
      const f = String(m["app" + i] || "").split("\x1f");
      if (f.length < 4 || f[0] === "") continue;
      out.push({ id: f[0], name: f[1] || "приложение", vol: Math.max(0, Math.min(150, parseInt(f[2]) || 0)), mute: f[3] === "1", chat: f[4] === "1" });
    }
    return out;
  }

  // видеокарта из stats.sh gpu: чего нет, то -1 (в острове это «—»)
  function gpuModel(m) {
    const num = v => { const n = parseInt(v); return isNaN(n) ? -1 : Math.max(0, n); };
    const pct = num(m.gpu);
    return {
      vendor: m.gpu_vendor || "none",
      name: m.gpu_name || "",
      state: m.gpu_state || "nodata",
      hybrid: m.gpu_hybrid === "1",
      pct: pct < 0 ? -1 : Math.min(100, pct),
      temp: num(m.gtemp),
      vramUsed: num(m.vram_used),
      vramTotal: num(m.vram_total),
      power: num(m.gpower),
      clock: num(m.gclock),
      game: m.game || "off"
    };
  }

  // ---- острова Wi-Fi и батареи (данные из scripts/stats.sh net и stats.sh bat) ----

  // сеть из строк stats.sh net; чего нет, то пустая строка или -1
  function netModel(m) {
    const num = v => { const n = parseFloat(v); return isFinite(n) ? n : -1; };
    const nets = [];
    for (let i = 1; i <= 5; i++) {
      const f = String(m["nw" + i] || "").split("\x1f");
      if (f.length < 4 || f[0] === "") continue;
      nets.push({ ssid: f[0], signal: Math.max(0, Math.min(100, parseInt(f[1]) || 0)), sec: f[2] || "", cur: f[3] === "1" });
    }
    return {
      radio: m.net_radio || "none",           // on, off или none (нет NetworkManager)
      dev: m.net_dev || "",
      type: m.net_type || "none",             // wifi, ethernet, other или none
      ssid: m.net_ssid || "",
      signal: Math.max(-1, Math.min(100, num(m.net_signal))),
      rate: num(m.net_rate),                  // Мбит/с
      freq: num(m.net_freq),                  // МГц
      sec: m.net_sec || "",
      ip: m.net_ip || "",
      gw: m.net_gw || "",
      rxb: num(m.rxb),
      txb: num(m.txb),
      nets: nets
    };
  }

  // Скорость по двум замерам счётчика байтов: -1, если замера нет, прошло слишком много времени или счётчик сбросился
  function speedOf(prev, cur, dtMs) {
    if (prev < 0 || cur < 0 || dtMs <= 0 || dtMs > 4000 || cur < prev) return -1;
    return (cur - prev) * 1000 / dtMs;
  }

  // батарея из строк stats.sh bat (энергия в мВт·ч, мощность в мВт)
  function batModel(m) {
    const num = (v, d) => { const n = parseInt(v); return isNaN(n) ? d : n; };
    return {
      present: m.bat === "ok",
      pct: Math.max(0, Math.min(100, num(m.bat_pct, 0))),
      status: m.bat_status || "Unknown",     // Charging, Discharging, Full, Not charging, Unknown
      mw: Math.max(0, num(m.bat_mw, 0)),
      now: Math.max(0, num(m.bat_now, 0)),
      full: Math.max(0, num(m.bat_full, 0)),
      design: Math.max(0, num(m.bat_design, 0)),
      health: Math.max(0, Math.min(100, num(m.bat_health, 0))),
      eta: num(m.bat_eta, -1),               // минуты, -1 если неизвестно
      cycles: num(m.bat_cycles, -1),
      mv: num(m.bat_mv, -1),
      limit: num(m.bat_limit, -1),           // ограничение заряда в %, -1 если нет
      tech: m.bat_tech || "",
      model: m.bat_model || "",
      mfr: m.bat_mfr || "",
      ac: m.ac === "1",
      profile: m.profile || "none"
    };
  }
}
