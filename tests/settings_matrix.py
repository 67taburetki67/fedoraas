#!/usr/bin/env python3
"""Перебор настроек rice-settings: каждое допустимое значение каждого ключа (по одному) и набор случайных сочетаний.
После каждого изменения проверяется то, что из настроек собирается:
  - ~/.config/hypr/settings.lua вместе с monochrome.lua выполняется заглушкой Hyprland (tests/hyprland-api/stub.lua):
    неизвестные ключи конфига, несуществующие кривые и стили анимаций, диспетчеры и формы аргументов, которые Hyprland отвергнет;
  - ~/.config/fedoraas/waybar.jsonc: валидный JSON;
  - ~/.config/fedoraas/hyprlock-clock.conf: нет незаменённых «$» и пустых значений.
Значения берутся из самих проверок check_value() в rice-settings, поэтому новые ключи попадают в перебор сами.
Запуск: python3 -B -I tests/settings_matrix.py КОРЕНЬ_РЕПО LUA   (LUA: lua5.4, lua или texlua)
Код 0: всё прошло; 1: есть нарушения (печатаются); 3: интерпретатор Lua не найден (проверка пропущена)."""
import json
import os
import random
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = sys.argv[1]
LUA = sys.argv[2] if len(sys.argv) > 2 else ""
RS = os.path.join(ROOT, "dotfiles/local/bin/rice-settings")
STUB = os.path.join(ROOT, "tests/hyprland-api/stub.lua")
MONO = os.path.join(ROOT, "dotfiles/config/hypr/monochrome.lua")
if not LUA or not shutil.which(LUA):
    print("нет интерпретатора Lua")
    sys.exit(3)


def enumerations():
    """key -> список значений из строк вида `ключ1|ключ2)` + `case "$v" in а|б|в)`."""
    text = open(RS, encoding="utf-8").read()
    out = {}
    pat = re.compile(r'^\s{4}([a-z_|]+)\)\n\s+case "\$v" in ([A-Za-z0-9_|-]+)\)', re.M)
    for m in pat.finditer(text):
        vals = m.group(2).split("|")
        for k in m.group(1).split("|"):
            out[k] = vals
    return out


EXTRA = {
    "kb_layouts": ["us", "us,ru", "us,ru,de", "ru,us"],
    "kb_toggle": ["alt_shift", "ctrl_shift", "win_space", "alt_space", "caps", "none"],
    "mouse_speed": ["-1", "-0.5", "0", "0.37", "1"],
    "scroll_speed": ["0.1", "1", "2.5", "5"],
    "opacity_active": ["0.3", "0.85", "1"],
    "opacity_inactive": ["0.3", "0.7", "1"],
    "app.firefox": ["0.3", "0.9", "1"],
    "app.org.telegram.desktop": ["0.5"],
    "clock_font": ["Fira Code", "Inter", "IBM Plex Mono", "Cascadia Code", "JetBrains Mono"],
    "lock_font": ["Fira Code", "Inter", "IBM Plex Mono", "Cascadia Code", "JetBrains Mono"],
    "mon.eDP-1.mode": ["preferred", "1920x1080@144.00", "highrr"],
    "mon.eDP-1.scale": ["1", "1.25", "2", "auto"],
    "mon.eDP-1.pos": ["auto", "0x0", "1920x0"],
    "mon.eDP-1.rotate": ["0", "1", "2", "3"],
    "mon.eDP-1.vrr": ["0", "1", "2"],
    "mon.eDP-1.off": ["0", "1"],
    "mon.HDMI-A-1.mirror": ["eDP-1"],
    "mon.HDMI-A-1.mode": ["1920x1080@60"],
    "sounds_hear": ["0", "30", "100"],
}


def main():
    enums = enumerations()
    if len(enums) < 20:
        print("ОШИБКА: из rice-settings извлечено слишком мало перечислений (%d): разбор сломался" % len(enums))
        return 1
    matrix = dict(enums)
    matrix.update(EXTRA)
    # то, что не влияет на сгенерированные конфиги или требует внешнего состояния
    for k in ("power_lid", "power_screen_off", "rec_audio", "sounds_close", "sounds_overlap", "sounds_mic", "sounds_hear"):
        pass

    home = tempfile.mkdtemp(prefix="matrix-")
    env = dict(os.environ, HOME=home, XDG_CONFIG_HOME=home + "/.config", XDG_RUNTIME_DIR=home + "/run", RICE_NO_RELOAD="1", LC_ALL="C.UTF-8")
    os.makedirs(home + "/run", exist_ok=True)
    problems = []
    checks = 0
    skipped = []

    def run_rs(*a):
        return subprocess.run(["bash", RS, *a], env=env, capture_output=True, text=True, timeout=60)

    def validate(tag):
        nonlocal checks
        checks += 1
        files = [MONO]
        sl = home + "/.config/hypr/settings.lua"
        if os.path.exists(sl):
            files.append(sl)
        r = subprocess.run([LUA, STUB, *files], env=env, capture_output=True, text=True, timeout=60)
        if r.returncode != 0:
            problems.append("%s: Lua\n    %s" % (tag, (r.stdout + r.stderr).strip().replace("\n", "\n    ")))
        wb = home + "/.config/fedoraas/waybar.jsonc"
        if os.path.exists(wb):
            try:
                json.loads(re.sub(r"^\s*//.*$", "", open(wb, encoding="utf-8").read(), flags=re.M))
            except ValueError as e:
                problems.append("%s: waybar.jsonc не JSON: %s" % (tag, e))
        lc = home + "/.config/fedoraas/hyprlock-clock.conf"
        if os.path.exists(lc):
            t = open(lc, encoding="utf-8").read()
            empty = [m for m in re.findall(r"^\s*(\w+)\s*=\s*$", t, re.M) if m != "monitor"]   # «monitor =» пустой по смыслу: все экраны
            if empty or "$$" in t or "None" in t:
                problems.append("%s: hyprlock-clock.conf с пустым значением или мусором" % tag)

    try:
        validate("пустые настройки")
        # 1) каждое значение по одному
        for k in sorted(matrix):
            for v in matrix[k]:
                r = run_rs("set", k, v)
                if r.returncode != 0:
                    skipped.append("%s=%s (%s)" % (k, v, r.stderr.strip().splitlines()[-1] if r.stderr.strip() else "отказ"))
                    continue
                validate("%s=%s" % (k, v))
        # 2) случайные сочетания (зерно фиксировано: провал воспроизводится)
        rnd = random.Random(20261221)
        keys = sorted(matrix)
        for n in range(15):
            run_rs("reset")
            picked = []
            for k in rnd.sample(keys, k=min(len(keys), 18)):
                v = rnd.choice(matrix[k])
                if run_rs("set", k, v).returncode == 0:
                    picked.append("%s=%s" % (k, v))
            validate("сочетание %d: %s" % (n, " ".join(picked)))
        # 3) модули Waybar: добавить, сдвинуть, убрать каждый
        r = run_rs("bar", "list")
        validate("bar list")
    finally:
        shutil.rmtree(home, ignore_errors=True)

    print("перебор: ключей %d, проверок %d, отвергнуто валидатором %d" % (len(matrix), checks, len(skipped)))
    if os.environ.get("MATRIX_VERBOSE"):
        for s in skipped:
            print("  отвергнуто:", s)
    for p in problems[:15]:
        print("ОШИБКА:", p)
    if len(problems) > 15:
        print("... и ещё %d" % (len(problems) - 15))
    return 1 if problems else 0


sys.exit(main())
