#!/usr/bin/env bash
# Проверки, которые не требуют Hyprland: синтаксис, shellcheck, JSON, theme/theme-gen в изолированном HOME,
# безопасность разбора .env, калькулятор лаунчера. Запуск: tests/run.sh
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
D="$ROOT/dotfiles"
FAIL=0
ok()  { printf ' [ ok ] %s\n' "$1"; }
bad() { printf ' [FAIL] %s\n' "$1"; FAIL=$((FAIL + 1)); }
check() { local name="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi; }

echo "== синтаксис bash =="
while IFS= read -r f; do check "bash -n ${f#"$ROOT"/}" bash -n "$f"; done < <(
  { find "$D/local/bin" "$D/config/quickshell/scripts" "$D/config/waybar" -type f \( -name '*.sh' -o -perm -u+x \); echo "$ROOT/install.sh"; echo "$ROOT/uninstall.sh"; } | sort -u)

echo "== shellcheck =="
if command -v shellcheck >/dev/null 2>&1; then
  while IFS= read -r f; do check "shellcheck ${f#"$ROOT"/}" shellcheck -S warning "$f"; done < <(
    { find "$D/local/bin" "$D/config/quickshell/scripts" "$D/config/waybar" -type f \( -name '*.sh' -o -perm -u+x \); echo "$ROOT/install.sh"; echo "$ROOT/uninstall.sh"; } | sort -u)
else echo " [skip] shellcheck не установлен"; fi

echo "== JSON =="
if command -v jq >/dev/null 2>&1; then
  while IFS= read -r f; do check "jq ${f#"$ROOT"/}" jq -e . "$f"; done < <(find "$D" -name '*.json' | sort)
  check "jq waybar/config.jsonc" jq -e . "$D/config/waybar/config.jsonc"
else echo " [skip] jq не установлен"; fi

echo "== Lua =="
if command -v luac5.4 >/dev/null 2>&1 || command -v luac >/dev/null 2>&1; then
  LUAC=$(command -v luac5.4 || command -v luac)
  check "luac -p monochrome.lua" "$LUAC" -p "$D/config/hypr/monochrome.lua"
else echo " [skip] luac не установлен"; fi

echo "== theme / theme-gen в изолированном HOME =="
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_RUNTIME_DIR="$TMP/run"
mkdir -p "$HOME/.config" "$HOME/.local/bin" "$XDG_RUNTIME_DIR"
cp -a "$D/config/." "$HOME/.config/"; cp -a "$D/local/bin/." "$HOME/.local/bin/"
export PATH="$HOME/.local/bin:$PATH"
check "theme-gen создаёт тему" theme-gen demo 200 50
check "theme-gen не перезаписывает без --force" bash -c 'theme-gen demo 10 10 | grep -q "уже есть"'
check "theme-gen отвергает плохое имя" bash -c '! theme-gen "a/b" 10 10'
check "theme-gen отвергает оттенок 400" bash -c '! theme-gen x 400 10'
mkdir -p "$HOME/.config/themes/wallpapers/demo"
if command -v convert >/dev/null 2>&1; then convert -size 8x8 xc:gray "$HOME/.config/themes/wallpapers/demo/a [1] & b.png"; fi
check "theme применяет сгенерированную тему" env THEME_NO_RELOAD=1 theme demo
check "colors.json корректен" jq -e .bg "$HOME/.config/themes/colors.json"
check "нет неподставленных {{...}} в результате" bash -c '! grep -rq "{{[A-Z0-9_]*}}" "$HOME/.config/waybar/style.css" "$HOME/.config/hypr/theme.lua"'
check "theme gray" env THEME_NO_RELOAD=1 theme gray
printf 'BG=10090c; touch %s/PWNED\n' "$TMP" > "$HOME/.config/themes/themes/evil.env"
check "тема с вредной строкой отвергнута" bash -c '! THEME_NO_RELOAD=1 theme evil'
check "вредная строка не выполнилась" test ! -e "$TMP/PWNED"

check "старая тема с TINT/SAT/GRAIN всё ещё применяется" bash -c 'cp "$HOME/.config/themes/themes/gray.env" "$HOME/.config/themes/themes/old.env"; printf "TINT=\"1.0, 1.0, 1.0\"\nSAT=0.0\nGRAIN=0.04\n" >> "$HOME/.config/themes/themes/old.env"; THEME_NO_RELOAD=1 theme old'

echo "== клавиши громкости и яркости =="
MONO="$D/config/hypr/monochrome.lua"
for k in XF86AudioMute XF86AudioLowerVolume XF86AudioRaiseVolume XF86MonBrightnessDown XF86MonBrightnessUp; do
  check "$k: сначала unbind, потом bind" bash -c 'u=$(grep -n "\"$0\"" "$1" | head -1 | cut -d: -f1); b=$(grep -n "hl.bind(\"$0\"" "$1" | head -1 | cut -d: -f1); [ -n "$u" ] && [ -n "$b" ] && [ "$u" -le "$b" ]' "$k" "$MONO"
done
check "osd.sh вызывает ту функцию, что объявлена в OSD.qml" bash -c 'f=$(grep -o "ipc call osd [a-z]*" "$0/scripts/osd.sh" | awk "{print \$4}" | sort -u); [ "$(echo "$f" | wc -l)" = 1 ] && grep -q "function $f(" "$0/OSD.qml"' "$D/config/quickshell"
check "в OSD нет функции с именем подкоманды ipc (show, call, prop)" bash -c '! grep -qE "function (show|call|prop)\(" "$0/OSD.qml"' "$D/config/quickshell"
check "osd.sh есть и синтаксис верный" bash -n "$D/config/quickshell/scripts/osd.sh"

echo "== плашка громкости и яркости =="
if python3 -c 'import PySide6.QtQuick, PySide6.QtTest' >/dev/null 2>&1; then
  check "мышь: клик, перетаскивание, колёсико, значок, наведение" python3 "$ROOT/tests/osd/test.py"
  check "виджет приложений: размер плиток, клики, поиск, своя команда" python3 "$ROOT/tests/apps/test.py"
else echo " [skip] нет PySide6 (pip install PySide6-Essentials)"; fi
if command -v node >/dev/null 2>&1; then
  python3 - "$D/config/quickshell/Util.qml" "$TMP/util.js" <<'PY'
import re, sys
body = re.search(r'function fileUrl\(path\) \{.*?\n  \}', open(sys.argv[1]).read(), re.S).group(0)
open(sys.argv[2], "w").write(body + """
const cases = [["/a/pic.png", "file:///a/pic.png"], ["/a/my pic #1.png", "file:///a/my%20pic%20%231.png"], ["/a/100%.png", "file:///a/100%25.png"], ["", ""]];
process.exit(cases.every(([i, o]) => fileUrl(i) === o) ? 0 : 1);
""")
PY
  check "Util.fileUrl кодирует пробелы, # и % в путях к картинкам" node "$TMP/util.js"
fi
STUB=$(mktemp -d)
for c in wpctl brightnessctl quickshell; do printf '#!/bin/sh\necho "$0 $*" >> "%s/calls.log"\nexit 0\n' "$STUB" > "$STUB/$c"; chmod +x "$STUB/$c"; done
OSD="$D/config/quickshell/scripts/osd.sh"
check "osd.sh volset отвергает нечисло" bash -c '! PATH="$0:$PATH" bash "$1" volset abc' "$STUB" "$OSD"
check "osd.sh volset зажимает значение в 100" bash -c ': > "$0/calls.log"; PATH="$0:$PATH" bash "$1" volset 250; grep -q "100%" "$0/calls.log"' "$STUB" "$OSD"
check "osd.sh volset не дёргает плашку (quickshell)" bash -c ': > "$0/calls.log"; PATH="$0:$PATH" bash "$1" volset 40; ! grep -q quickshell "$0/calls.log"' "$STUB" "$OSD"
check "osd.sh volup показывает плашку" bash -c ': > "$0/calls.log"; PATH="$0:$PATH" bash "$1" volup; grep -q "ipc call osd display" "$0/calls.log"' "$STUB" "$OSD"
rm -rf "$STUB"

echo "== профиль питания и установка пакетов =="
PSTUB=$(mktemp -d)
cat > "$PSTUB/busctl" <<'BUSCTL'
#!/bin/bash
# busctl --system get-property|set-property СЛУЖБА ПУТЬ ИНТЕРФЕЙС ActiveProfile [s значение]
[ "$6" = ActiveProfile ] || exit 1
[ "$2" = get-property ] && { echo 's "balanced"'; exit 0; }
[ "$2" = set-property ] && { echo "$*" >> "$(dirname "$0")/set.log"; exit 0; }
exit 1
BUSCTL
chmod +x "$PSTUB/busctl"
POWER="$D/config/quickshell/scripts/power.sh"
check "power.sh get читает профиль через D-Bus (tuned-ppd и power-profiles-daemon)" bash -c '[ "$(PATH="$0:$PATH" bash "$1" get)" = balanced ]' "$PSTUB" "$POWER"
check "power.sh set меняет профиль через D-Bus" bash -c 'PATH="$0:$PATH" bash "$1" set performance && grep -q "performance" "$0/set.log"' "$PSTUB" "$POWER"
check "power.sh отвергает неизвестный профиль" bash -c '! PATH="$0:$PATH" bash "$1" set turbo' "$PSTUB" "$POWER"
rm -rf "$PSTUB"
DSTUB=$(mktemp -d)
printf '#!/bin/sh\nexec "$@"\n' > "$DSTUB/sudo"
cat > "$DSTUB/dnf" <<'DNF'
#!/bin/bash
pk=(); for a in "$@"; do case "$a" in -*|install) ;; *) pk+=("$a") ;; esac; done
if [ ${#pk[@]} -gt 1 ]; then for p in "${pk[@]}"; do [ "$p" = power-profiles-daemon ] && exit 1; done; fi
for p in "${pk[@]}"; do echo "$p" >> "$STUBDIR/installed"; done; exit 0
DNF
printf '#!/bin/bash\n[ "$1" = -q ] && grep -qx "$2" "$STUBDIR/installed" 2>/dev/null\n' > "$DSTUB/rpm"
chmod +x "$DSTUB"/*; : > "$DSTUB/installed"
python3 -c "
s = open('$ROOT/install.sh').read(); a = s.index('have_pkg() {'); b = s.index('packages() {')
open('$DSTUB/funcs.sh', 'w').write('warn() { :; }\n' + s[a:b])"
check "dnf_try: конфликт одного пакета не срывает остальные" bash -c '. "$0/funcs.sh"; PATH="$0:$PATH" STUBDIR="$0" dnf_try firefox power-profiles-daemon foot mpv; grep -qx firefox "$0/installed" && grep -qx foot "$0/installed" && grep -qx mpv "$0/installed"' "$DSTUB"
rm -rf "$DSTUB"

echo "== раскладка в Waybar =="
check "hyprland/language в modules-right" bash -c 'jq -e ".\"modules-right\" | index(\"hyprland/language\")" "$0" >/dev/null' "$D/config/waybar/config.jsonc"
check "в стиле есть #language" grep -q '#language' "$D/config/themes/templates/waybar-style.css"

echo "== шейдера и автоблокировки в райсе нет =="
check "слово shader нигде в dotfiles не встречается" bash -c '! grep -rIli "shader" "$0/dotfiles"' "$ROOT"
check "hypridle не запускается из rice" bash -c '! grep -q "start hypridle" "$HOME/.local/bin/rice"'
check "supervise не сдаётся после падений" bash -c '
  supervise testfail false >/dev/null 2>&1 &
  sp=$!
  sleep 8
  if kill -0 "$sp" 2>/dev/null; then r=0; else r=1; fi
  kill -KILL "$sp" 2>/dev/null
  exit $r'

echo "== калькулятор лаунчера (без eval) =="
if command -v node >/dev/null 2>&1; then
  python3 - "$D/config/quickshell/Launcher.qml" "$TMP/calc.js" <<'PY'
import sys
s = open(sys.argv[1]).read()
a = s.index("  function evalExpr(src) {"); b = s.index("  function calc(q0")
body = s[a:b].replace("  function evalExpr", "function evalExpr", 1)
tests = [("2+3*4", 14), ("(2+3)*4", 20), ("2^3^2", 512), ("-2^2", -4), ("10%3", 1), ("2**3", 8)]
js = body + "\nlet bad = 0;\n"
for e, v in tests:
    js += "if (evalExpr(%r) !== %s) { console.log('неверно: %s'); bad++; }\n" % (e, v, e)
js += "for (const e of ['1+', '(1', '2 3', 'abc', 'process.exit()']) { try { evalExpr(e); console.log('должно быть ошибкой: ' + e); bad++; } catch (x) {} }\nprocess.exit(bad ? 1 : 0);\n"
open(sys.argv[2], "w").write(js)
PY
  check "evalExpr считает и отвергает мусор" node "$TMP/calc.js"
else echo " [skip] node не установлен"; fi

echo
if [ "$FAIL" -eq 0 ]; then echo "все проверки пройдены"; else echo "провалено проверок: $FAIL"; fi
exit "$FAIL"
