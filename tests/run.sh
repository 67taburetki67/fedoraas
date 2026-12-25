#!/usr/bin/env bash
# Проверки, которые не требуют Hyprland: синтаксис, shellcheck, JSON, theme/theme-gen в изолированном HOME,
# безопасность разбора .env, калькулятор лаунчера. Запуск: tests/run.sh
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
D="$ROOT/dotfiles"
# документация одним файлом: короткий README.md плюс docs/*.md; проверки «описано ли» смотрят сюда
ALLDOCS=$(mktemp); cat "$ROOT/README.md" "$ROOT"/docs/*.md > "$ALLDOCS"; export ALLDOCS
FAIL=0
# результаты не должны зависеть от окружения того, кто запускает: свои XDG-каталоги пользователя сбрасываем
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME
ok()  { printf ' [ ok ] %s\n' "$1"; }
bad() { printf ' [FAIL] %s\n' "$1"; FAIL=$((FAIL + 1)); }
# при провале показываем причину (первые строки вывода проверки): в логе CI иначе видно только «FAIL» без объяснения
CHK_OUT=$(mktemp); trap 'rm -f "$CHK_OUT"' EXIT
check() {
  local name="$1"; shift
  if "$@" >"$CHK_OUT" 2>&1; then ok "$name"; else bad "$name"; head -n 15 "$CHK_OUT" | cut -c1-300 | sed 's/^/      | /'; fi
}

echo "== синтаксис bash =="
while IFS= read -r f; do
  if head -n1 "$f" | grep -q python; then check "python: разбор ${f#"$ROOT"/}" python3 -c 'import ast, sys; ast.parse(open(sys.argv[1], encoding="utf-8").read())' "$f"; continue; fi
  check "bash -n ${f#"$ROOT"/}" bash -n "$f"; done < <(
  { find "$D/local/bin" "$D/config/quickshell/scripts" "$D/config/waybar" -type f \( -name '*.sh' -o -perm -u+x \); echo "$ROOT/install.sh"; echo "$ROOT/uninstall.sh"; echo "$ROOT/arch/installer.sh"; } | sort -u)

echo "== shellcheck =="
if command -v shellcheck >/dev/null 2>&1; then
  while IFS= read -r f; do head -n1 "$f" | grep -q python && continue; check "shellcheck ${f#"$ROOT"/}" shellcheck -S warning "$f"; done < <(
    { find "$D/local/bin" "$D/config/quickshell/scripts" "$D/config/waybar" -type f \( -name '*.sh' -o -perm -u+x \); echo "$ROOT/install.sh"; echo "$ROOT/uninstall.sh"; echo "$ROOT/arch/installer.sh"; } | sort -u)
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
# Lua-конфиги выполняются заглушкой Hyprland, которая принимает только то, что принимает настоящий Hyprland (правила сняты с его исходников)
LUAI=""; for _c in lua5.4 lua5.3 lua luajit texlua; do command -v "$_c" >/dev/null 2>&1 && { LUAI="$_c"; break; }; done
if [ -n "$LUAI" ]; then
  check "Hyprland API: monochrome.lua выполняется заглушкой без нарушений (ключи hl.config, кривые, стили анимаций, диспетчеры, опции биндов)" "$LUAI" "$ROOT/tests/hyprland-api/stub.lua" "$D/config/hypr/monochrome.lua"
  check "Hyprland API: заглушка ловит неверное (мутации: неизвестный ключ, кривая без определения, size «1344x864», опечатка в диспетчере и опции бинда, пружина с малым damping)" bash -c '
    f=$(mktemp); cat > "$f" <<LUAEOF
pcall(function() hl.config({ general = { gaps_inn = 3 } }) end)
pcall(function() hl.animation({ leaf = "windowsIn", enabled = true, speed = 3, bezier = "nope" }) end)
pcall(function() hl.window_rule({ match = { class = "x" }, size = "1344x864" }) end)
pcall(function() hl.dsp.window.fullscren({}) end)
pcall(function() hl.bind("SUPER + X", hl.dsp.exec_cmd("a"), { releas = true }) end)
pcall(function() hl.curve("a", { type = "spring", mass = 1, stiffness = 90, damping = 0.1 }) end)
LUAEOF
    out=$("$0" "$1" "$f" 2>&1); rc=$?; rm -f "$f"
    [ "$rc" = 1 ] && [ "$(grep -c "^ОШИБКА" <<<"$out")" = 6 ] || { echo "$out"; exit 1; }' "$LUAI" "$ROOT/tests/hyprland-api/stub.lua"
  check "Hyprland API: перебор настроек rice-settings (каждое значение каждого ключа и случайные сочетания): settings.lua проходит заглушку, waybar.jsonc валиден, hyprlock-clock.conf без пустых значений" python3 -B -I "$ROOT/tests/settings_matrix.py" "$ROOT" "$LUAI"
else echo " [skip] нет интерпретатора Lua: заглушка Hyprland не запускалась"; fi
check "Hyprland API: каждое имя hl.* и hl.dsp.* в конфигах, скриптах, QML и установщике существует в Hyprland (в том числе внутри строк для hyprctl dispatch и eval)" python3 -B -I "$ROOT/tests/hyprland-api/scan.py" "$ROOT"
check "Hyprland API: сверка имён ловит несуществующее (hl.print, hl.dsp.window.fullscren, hl.dsp.nope)" bash -c '
  t=$(mktemp -d); mkdir -p "$t/tests/hyprland-api" "$t/dotfiles"; cp "$0/tests/hyprland-api/api.lua" "$t/tests/hyprland-api/"
  printf "hl.print(1)\nhyprctl dispatch \"hl.dsp.window.fullscren({})\"\nx = hl.dsp.nope()\nok = hl.dsp.window.float({})\n" > "$t/dotfiles/a.lua"
  out=$(python3 -B -I "$0/tests/hyprland-api/scan.py" "$t" 2>&1); rc=$?; rm -rf "$t"
  [ "$rc" = 1 ] && [ "$(grep -c "^ОШИБКА" <<<"$out")" = 3 ] || { echo "$out"; exit 1; }' "$ROOT"

echo "== theme / theme-gen в изолированном HOME =="
TMP=$(mktemp -d); trap 'rm -rf "$TMP" "$CHK_OUT" "$ALLDOCS"' EXIT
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

# тема «всё или ничего»: вместо каталога swaync лежит файл, запись невозможна
THEME_NO_RELOAD=1 theme old >/dev/null 2>&1
W1=$(md5sum < "$HOME/.config/waybar/style.css"); C1=$(cat "$HOME/.config/themes/current")
mv "$HOME/.config/swaync" "$HOME/.config/swaync.keep"; : > "$HOME/.config/swaync"
THEME_NO_RELOAD=1 theme demo >/dev/null 2>&1; RC=$?
check "theme: если запись невозможна, команда завершается с ошибкой" test "$RC" -ne 0
check "theme: при ошибке ни один файл не заменён (waybar/style.css прежний)" test "$(md5sum < "$HOME/.config/waybar/style.css")" = "$W1"
check "theme: при ошибке имя текущей темы не меняется" test "$(cat "$HOME/.config/themes/current")" = "$C1"
check "theme: при ошибке не остаётся временных файлов" bash -c '! find "$HOME/.config" "$HOME/.config/themes" -name "*.new.*" -o -name ".stage.*" 2>/dev/null | grep -q .'
rm -f "$HOME/.config/swaync"; mv "$HOME/.config/swaync.keep" "$HOME/.config/swaync"
check "theme: после починки та же команда применяет тему" env THEME_NO_RELOAD=1 theme demo

# отказы файловой системы: не удалась копия старого файла, не удалось переименование, current — каталог
THEME_NO_RELOAD=1 theme old >/dev/null 2>&1
SNAP() { md5sum "$HOME/.config/waybar/style.css" "$HOME/.config/swaync/style.css" "$HOME/.config/themes/colors.json" | md5sum; printf '%s' "$(cat "$HOME/.config/themes/current")"; }
S0=$(SNAP)
REALCP=$(command -v cp); REALMV=$(command -v mv); mkdir -p "$TMP/fs"
printf '#!/bin/bash\nfor a in "$@"; do case "$a" in */old/*) exit 1 ;; esac; done\nexec %s "$@"\n' "$REALCP" > "$TMP/fs/cp"
printf '#!/bin/bash\nfor a in "$@"; do case "$a" in *swaync/style.css.new.*) exit 1 ;; esac; done\nexec %s "$@"\n' "$REALMV" > "$TMP/fs/mv"
chmod +x "$TMP/fs/cp" "$TMP/fs/mv"
mkdir -p "$TMP/fs-cp" "$TMP/fs-mv"; cp "$TMP/fs/cp" "$TMP/fs-cp/cp"; cp "$TMP/fs/mv" "$TMP/fs-mv/mv"
PATH="$TMP/fs-cp:$PATH" THEME_NO_RELOAD=1 theme demo >/dev/null 2>&1; RC=$?
check "theme: если копию старого файла сделать нельзя, замена не начинается и код ошибки ненулевой" test "$RC" -ne 0
check "theme: при этом ни один файл не изменён и не потерян" test "$(SNAP)" = "$S0"
PATH="$TMP/fs-mv:$PATH" THEME_NO_RELOAD=1 theme demo >/dev/null 2>&1; RC=$?
check "theme: ошибка переименования на втором файле: код ошибки ненулевой" test "$RC" -ne 0
check "theme: уже заменённый первый файл возвращён из копии, имя темы прежнее" test "$(SNAP)" = "$S0"
check "theme: после отката нет временных файлов" bash -c '! find "$HOME/.config" -name "*.new.*" | grep -q .'
rm -f "$HOME/.config/themes/current"; mkdir "$HOME/.config/themes/current"
THEME_NO_RELOAD=1 theme demo >/dev/null 2>&1; RC=$?
check "theme: current оказался каталогом: код ошибки ненулевой" test "$RC" -ne 0
check "theme: цвета при этом не изменены (current входит в общую замену)" test "$(md5sum "$HOME/.config/waybar/style.css" "$HOME/.config/swaync/style.css" "$HOME/.config/themes/colors.json" | md5sum)" = "$(echo "$S0" | head -1)"
rmdir "$HOME/.config/themes/current"; printf 'old\n' > "$HOME/.config/themes/current"
check "theme: после починки команда применяет тему и пишет current" bash -c 'THEME_NO_RELOAD=1 theme demo && [ "$(cat "$HOME/.config/themes/current")" = demo ]'

echo "== клавиши громкости и яркости =="
MONO="$D/config/hypr/monochrome.lua"
for k in XF86AudioMute XF86AudioLowerVolume XF86AudioRaiseVolume XF86AudioMicMute XF86MonBrightnessDown XF86MonBrightnessUp; do
  check "$k: сначала unbind, потом bind" bash -c 'u=$(grep -n "\"$0\"" "$1" | head -1 | cut -d: -f1); b=$(grep -n "hl.bind(\"$0\"" "$1" | head -1 | cut -d: -f1); [ -n "$u" ] && [ -n "$b" ] && [ "$u" -le "$b" ]' "$k" "$MONO"
done
check "osd.sh вызывает ту функцию, что объявлена в OSD.qml" bash -c 'f=$(grep -o "ipc call osd [a-z]*" "$0/scripts/osd.sh" | awk "{print \$4}" | sort -u); [ "$(echo "$f" | wc -l)" = 1 ] && grep -q "function $f(" "$0/OSD.qml"' "$D/config/quickshell"
check "в OSD нет функции с именем подкоманды ipc (show, call, prop)" bash -c '! grep -qE "function (show|call|prop)\(" "$0/OSD.qml"' "$D/config/quickshell"
check "osd.sh есть и синтаксис верный" bash -n "$D/config/quickshell/scripts/osd.sh"

echo "== плашка громкости и яркости =="
check "Qt-тесты копируют все нужные им компоненты (ловит «X is not a type» без PySide6)" python3 "$ROOT/tests/qt_deps.py"
if python3 -c 'import PySide6.QtQuick, PySide6.QtTest' >/dev/null 2>&1; then
  check "мышь: клик, перетаскивание, колёсико, значок, наведение" python3 "$ROOT/tests/osd/test.py"
  check "виджет приложений: размер плиток, клики, поиск, своя команда" python3 "$ROOT/tests/apps/test.py"
  check "лаунчер: весь список прокручивается, клик выбирает строку" python3 "$ROOT/tests/launcher/test.py"
  check "остров: раскрытие, переключатели, плеер, громкость" python3 "$ROOT/tests/island/test.py"
  check "острова cpu и ram: раскрытие, график, текст, переключение" python3 "$ROOT/tests/island_stats/test.py"
  check "игровой остров: данные, подсказка про видеокарту, клики и ползунки микшера" python3 "$ROOT/tests/island_game/test.py"
  check "панель SUPER+Tab: выбранная плитка всегда видна, прокрутка не уходит за содержимое, когда размер появляется позже" python3 "$ROOT/tests/switcher_scroll/test.py"
  if command -v convert >/dev/null 2>&1 || command -v magick >/dev/null 2>&1; then
    check "анимированные обои: кадры, пауза, видео, нет QtMultimedia" python3 "$ROOT/tests/wall/test.py"
  fi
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
  python3 - "$D/config/quickshell/Util.qml" "$TMP/player.js" <<'PY'
import re, sys
src = open(sys.argv[1]).read()
funcs = "".join(re.search(r'function %s\(.*?\n  \}' % n, src, re.S).group(0) + "\n" for n in ("mergePos", "realSink"))
open(sys.argv[2], "w").write(funcs + """
const t = [
  [mergePos("", 5, false, true), 0], [mergePos("12.5", 5, false, true), 12.5],
  [mergePos("", 40, true, true), 40], [mergePos(undefined, 40, true, true), 40], [mergePos("abc", 7, true, true), 7],
  [mergePos("0.000000", 40, true, true), 40],   // застрял на нуле: считаем сами
  [mergePos("0", 1, true, true), 0],            // в самом начале трека ноль честный
  [mergePos("0", 40, true, false), 0],          // пауза: верим плееру
  [mergePos("30.5", 40, true, true), 30.5],
  [realSink({name: "auto_null", description: "(null)"}), false], [realSink({name: "alsa_x", description: "(null)"}), false],
  [realSink({name: "alsa_x", description: "Built-in Audio"}), true], [realSink(null), false],
];
let bad = 0; t.forEach(([a, b], i) => { if (a !== b) { console.log("неверно #" + i + ": " + a + " вместо " + b); bad++; } });
process.exit(bad ? 1 : 0);
""")
PY
  check "плеер: позиция без данных плеера считается сама, пустой звуковой выход отфильтрован" node "$TMP/player.js"
fi
STUB=$(mktemp -d)
for c in wpctl brightnessctl quickshell; do printf '#!/bin/sh\necho "$0 $*" >> "%s/calls.log"\nexit 0\n' "$STUB" > "$STUB/$c"; chmod +x "$STUB/$c"; done
OSD="$D/config/quickshell/scripts/osd.sh"
check "osd.sh volset отвергает нечисло" bash -c '! PATH="$0:$PATH" bash "$1" volset abc' "$STUB" "$OSD"
check "osd.sh volset зажимает значение в 100" bash -c ': > "$0/calls.log"; PATH="$0:$PATH" bash "$1" volset 250; grep -q "100%" "$0/calls.log"' "$STUB" "$OSD"
check "osd.sh volset не дёргает плашку (quickshell)" bash -c ': > "$0/calls.log"; PATH="$0:$PATH" bash "$1" volset 40; ! grep -q quickshell "$0/calls.log"' "$STUB" "$OSD"
check "osd.sh volup показывает плашку" bash -c ': > "$0/calls.log"; PATH="$0:$PATH" bash "$1" volup; grep -q "ipc call osd display" "$0/calls.log"' "$STUB" "$OSD"
rm -rf "$STUB"

echo "== анимированные обои (команда theme) =="
IMG=$(command -v magick || command -v convert || true)
if [ -n "$IMG" ]; then
  WD="$HOME/.config/themes/wallpapers/gray"; mkdir -p "$WD"
  "$IMG" -size 32x18 xc:gray "$WD/a-static.png"
  "$IMG" -size 32x18 xc:red xc:green xc:blue -set delay 8 -loop 0 "$WD/b [anim] #1.gif"
  echo "не видео" > "$WD/c-broken.mp4"
  AW="$HOME/.config/themes/animated-wall"
  walls() { THEME_NO_RELOAD=1 theme gray >/dev/null 2>&1; for _ in 1 2 3 4 5 6; do THEME_NO_RELOAD=1 theme wall next >/dev/null 2>&1; echo "$(basename "$(cat "$HOME/.config/themes/current-wall")")|$([ -f "$AW" ] && basename "$(cat "$AW")" || echo -)"; done; }
  walls > "$TMP/walls.log"
  check "обои по кругу: PNG без анимации" grep -q '^a-static.png|-$' "$TMP/walls.log"
  check "обои по кругу: GIF с [ ] и # в имени попадает в animated-wall" grep -q '^b \[anim\] #1.gif|b \[anim\] #1.gif$' "$TMP/walls.log"
  check "битое видео не роняет theme и тоже идёт в animated-wall" grep -q '^c-broken.mp4|c-broken.mp4$' "$TMP/walls.log"
  check "для GIF создан кадр-заставка" bash -c 'ls "$0"/.config/themes/cache/poster-*.png >/dev/null 2>&1' "$HOME"
  check "экран блокировки берёт заставку анимации" bash -c 'THEME_NO_RELOAD=1 theme gray >/dev/null 2>&1; while [ ! -f "$0/.config/themes/animated-wall" ]; do THEME_NO_RELOAD=1 theme wall next >/dev/null 2>&1; done; f=$(basename "$(cat "$0/.config/themes/current-wall")"); case "$f" in *.gif) grep -q "cache/poster-" "$0/.config/hypr/hyprlock.conf" ;; *) true ;; esac' "$HOME"
  # выбор обоев: первый раз случайный, дальше всегда выбранные пользователем
  WCH="$HOME/.config/themes/wall-choice/gray"
  rm -f "$WCH"
  check "обои: первый выбор сохраняется в wall-choice" bash -c 'THEME_NO_RELOAD=1 theme gray >/dev/null 2>&1; [ -s "$0" ] && [ "$(cat "$0")" = "$(cat "$1")" ]' "$WCH" "$HOME/.config/themes/current-wall"
  check "обои: смена темы туда и обратно возвращает те же обои, а не случайные" bash -c 'THEME_NO_RELOAD=1 theme gray >/dev/null 2>&1; first=$(cat "$0"); for _ in 1 2 3 4 5 6 7 8; do THEME_NO_RELOAD=1 theme gray >/dev/null 2>&1; [ "$(cat "$0")" = "$first" ] || exit 1; done' "$HOME/.config/themes/current-wall"
  check "обои: theme wall set выбирает файл и запоминает выбор" bash -c 'THEME_NO_RELOAD=1 theme wall set "b [anim] #1.gif" >/dev/null 2>&1 && [ "$(basename "$(cat "$0")")" = "b [anim] #1.gif" ] && [ "$(basename "$(cat "$1")")" = "b [anim] #1.gif" ] && THEME_NO_RELOAD=1 theme gray >/dev/null 2>&1 && [ "$(basename "$(cat "$0")")" = "b [anim] #1.gif" ]' "$HOME/.config/themes/current-wall" "$WCH"
  check "обои: theme wall set не принимает путь, выход из папки и несуществующий файл, прежние обои остаются" bash -c 'before=$(cat "$0"); for a in "../x.png" "/etc/passwd" ".hid.png" "нет-такого.png"; do THEME_NO_RELOAD=1 theme wall set "$a" >/dev/null 2>&1 && exit 1; done; [ "$(cat "$0")" = "$before" ]' "$HOME/.config/themes/current-wall"
  check "обои: theme wall next тоже запоминает выбор" bash -c 'THEME_NO_RELOAD=1 theme wall next >/dev/null 2>&1; [ "$(cat "$0")" = "$(cat "$1")" ]' "$HOME/.config/themes/current-wall" "$WCH"
  check "обои: если выбранный файл удалили, тема берёт другой и запоминает его" bash -c 'echo "$0/удалён.png" > "$1"; THEME_NO_RELOAD=1 theme gray >/dev/null 2>&1; [ -f "$(cat "$2")" ] && [ "$(cat "$1")" = "$(cat "$2")" ]' "$HOME" "$WCH" "$HOME/.config/themes/current-wall"
  THEME_NO_RELOAD=1 theme wall set a-static.png >/dev/null 2>&1
  theme wall list > "$TMP/wlist.txt" 2>/dev/null
  check "theme wall list: первая строка theme<TAB>тема<TAB>папка" bash -c 'head -1 "$0" | awk -F"\t" "\$1==\"theme\" && \$2==\"gray\" && NF==3 { f=1 } END { exit !f }"' "$TMP/wlist.txt"
  check "theme wall list: вид обоев still, anim, video и отметка текущих" bash -c 'awk -F"\t" "NR>1 && NF==4" "$0" | grep -q "^1.still.a-static.png" && grep -q "^0.anim.b \[anim\] #1.gif" "$0" && grep -q "^0.video.c-broken.mp4" "$0" && [ "$(awk -F"\t" "NR>1 && \$1==1" "$0" | wc -l)" -eq 1 ]' "$TMP/wlist.txt"
  check "theme wall list: у картинки превью это сама картинка, у GIF после posters кадр-заставка" bash -c 'awk -F"\t" "\$3==\"a-static.png\" && \$4 ~ /a-static.png\$/ { f=1 } END { exit !f }" "$0" && theme wall posters >/dev/null 2>&1 && theme wall list | awk -F"\t" "\$3 ~ /anim/ && \$4 ~ /poster-.*png\$/ { f=1 } END { exit !f }"' "$TMP/wlist.txt"
  check "theme wall list и posters не ждут общую блокировку темы" bash -c 'exec 9>"$0/.config/themes/.lock"; flock -n 9 || exit 1; timeout 5 theme wall list >/dev/null 2>&1 && timeout 5 theme wall posters >/dev/null 2>&1' "$HOME"
else echo " [skip] нет ImageMagick"; fi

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

echo "== Bibata из COPR и satty через cargo =="
BS=$(mktemp -d); mkdir -p "$BS/bin" "$BS/home"
cat > "$BS/bin/sudo" <<'SUDO'
#!/bin/bash
exec "$@"
SUDO
cat > "$BS/bin/dnf" <<'DNF'
#!/bin/bash
echo "dnf $*" >> "$BS/calls.log"
[ "$BS_COPR_FAIL" = 1 ] && [ "$1" = copr ] && exit 1
[ -n "${BS_DNF_FAIL:-}" ] && case "$*" in *"$BS_DNF_FAIL"*) exit 1 ;; esac
for a in "$@"; do case "$a" in -*|install|copr|enable|peterwu/rendezvous) ;; *) echo "$a" >> "$BS/installed" ;; esac; done
exit 0
DNF
printf '#!/bin/bash\n[ "$1" = -q ] && grep -qx "$2" "$BS/installed" 2>/dev/null\n' > "$BS/bin/rpm"
cat > "$BS/bin/cargo" <<'CARGO'
#!/bin/bash
echo "cargo $*" >> "$BS/calls.log"
[ "$1" = install ] && [ "$2" = satty ] && { mkdir -p "$HOME/.cargo/bin"; printf '#!/bin/sh\n' > "$HOME/.cargo/bin/satty"; chmod +x "$HOME/.cargo/bin/satty"; }
exit 0
CARGO
printf '#!/bin/bash\necho "curl $*" >> "$BS/calls.log"\n' > "$BS/bin/curl"
chmod +x "$BS"/bin/*
python3 - "$ROOT/install.sh" "$BS/funcs.sh" <<'PY'
import sys
s = open(sys.argv[1]).read()
a = s.index("have_pkg() {"); b = s.index("packages() {")
c = s.index("# Курсор Bibata"); d = s.index("preflight || {")
e = s.index("starship_setup() {"); f = s.index("gen_wallpapers() {")
open(sys.argv[2], "w").write('say() { :; }\nwarn() { echo "WARN: $*" >> "$BS/warn.log"; }\nask() { return 0; }\nPKGS=1\n' + s[a:b] + s[e:f] + s[c:d])
PY
runfn() { : > "$BS/calls.log"; : > "$BS/warn.log"; rm -f "$BS/installed"; rm -rf "$BS/home/.cargo"; env BS="$BS" BS_COPR_FAIL="${2:-0}" BS_DNF_FAIL="${3:-}" HOME="$BS/home" PATH="$BS/bin:/usr/bin:/bin" bash -c '. "$0/funcs.sh"; '"$1" "$BS"; }
runfn bibata_setup
check "Bibata: подключается COPR peterwu/rendezvous и ставится bibata-cursor-themes" bash -c 'grep -q "copr enable -y peterwu/rendezvous" "$0/calls.log" && grep -qx bibata-cursor-themes "$0/installed"' "$BS"
runfn bibata_setup 1
check "Bibata: если COPR не подключился, это предупреждение, а не обрыв" grep -q "COPR peterwu/rendezvous не подключился" "$BS/warn.log"
runfn satty_setup
check "satty: ставятся cargo и dev-пакеты, затем cargo install satty" bash -c 'grep -qx cargo "$0/installed" && grep -qx gtk4-devel "$0/installed" && grep -qx libadwaita-devel "$0/installed" && grep -q "cargo install satty" "$0/calls.log"' "$BS"
check "satty: после сборки предупреждений нет" bash -c '[ ! -s "$0/warn.log" ]' "$BS"
check "в блоке .bashrc есть ~/.cargo/bin" grep -q 'HOME/.cargo/bin' "$ROOT/install.sh"

# единое правило согласия: с --yes и без выбора ничего стороннего (Bibata, satty, starship-скрипт)
NOSTAR='command() { if [ "$1" = -v ] && [ "$2" = starship ]; then return 1; fi; builtin command "$@"; }; '
runfn "${NOSTAR}YES=1; bibata_setup; satty_setup; starship_setup" 0 starship
check "--yes без --extras: COPR Bibata, cargo/satty и скрипт starship не запускаются" bash -c '! grep -q "copr\|cargo\|curl" "$0/calls.log"' "$BS"
check "--yes: про пропущенное сказано с готовой командой для добавления позже" bash -c 'grep -q "extras bibata" "$0/warn.log" && grep -q "extras satty" "$0/warn.log" && grep -q "extras starship" "$0/warn.log"' "$BS"
runfn "${NOSTAR}YES=1; EXTRAS=telegram; bibata_setup; satty_setup; starship_setup" 0 starship
check "--extras telegram: Bibata, satty и starship-скрипт не ставятся (выбран только Telegram)" bash -c '! grep -q "copr\|cargo\|curl" "$0/calls.log"' "$BS"
runfn "${NOSTAR}YES=1; EXTRAS=none; bibata_setup; satty_setup" 0
check "--extras none: ничего стороннего" bash -c '! grep -q "copr\|cargo\|curl" "$0/calls.log"' "$BS"
runfn "${NOSTAR}YES=1; EXTRAS=bibata,satty; bibata_setup; satty_setup" 0
check "--extras bibata,satty: ставятся оба" bash -c 'grep -q "copr enable -y peterwu/rendezvous" "$0/calls.log" && grep -q "cargo install satty" "$0/calls.log"' "$BS"
runfn "${NOSTAR}YES=1; EXTRAS=all; bibata_setup; satty_setup; starship_setup" 0 starship
check "--extras all: starship скриптом, когда его нет в dnf" grep -q "curl.*starship.rs" "$BS/calls.log"
runfn "${NOSTAR}YES=1; EXTRAS=none; starship_setup" 0
check "starship есть в репозитории Fedora: ставится как обычный пакет райса даже с --extras none, без curl" bash -c 'grep -q "dnf install -y starship" "$0/calls.log" && ! grep -q curl "$0/calls.log"' "$BS"
python3 - "$ROOT/install.sh" "$BS/valid.sh" <<'PY4'
import sys
s = open(sys.argv[1]).read()
a = s.index('if [ -n "$EXTRAS" ]; then\n  # shellcheck disable=SC2086'); b = s.index("\nfi\n", a) + 4
open(sys.argv[2], "w").write(s[a:b])
PY4
check "--extras bibata,satty,starship принимается" env EXTRAS=bibata,satty,starship bash "$BS/valid.sh"
check "--extras all и none принимаются" bash -c 'EXTRAS=all bash "$0" && EXTRAS=none bash "$0"' "$BS/valid.sh"
check "--extras с неизвестным именем bibata1 отвергается (выход с ошибкой)" bash -c '! EXTRAS=bibata1 bash "$0"' "$BS/valid.sh"
check "--extras: одна опечатка в списке отвергает весь список" bash -c '! EXTRAS=telegram,telegramm bash "$0"' "$BS/valid.sh"
rm -rf "$BS"

echo "== установщик: необязательные программы, железо, user.lua =="
XT=$(mktemp -d); mkdir -p "$XT/bin" "$XT/home/.config/hypr" "$XT/sys/class/drm/card0/device" "$XT/sys/class/drm/card1/device" "$XT/proc" "$XT/sys/class/power_supply/BAT0"
printf '#!/bin/bash\nexec "$@"\n' > "$XT/bin/sudo"
cat > "$XT/bin/dnf" <<'STUB'
#!/bin/bash
echo "dnf $*" >> "$XT/calls.log"
[ -n "${XT_DNF_FAIL:-}" ] && case "$*" in *"$XT_DNF_FAIL"*) exit 1 ;; esac
for a in "$@"; do case "$a" in -*|install|group|multimedia|config-manager|setopt|*=*|https://*) ;; *) echo "$a" >> "$XT/installed" ;; esac; done
case "$*" in *rpmfusion-free-release*) echo rpmfusion-free-release >> "$XT/installed"; echo rpmfusion-nonfree-release >> "$XT/installed" ;; esac
exit 0
STUB
printf '#!/bin/bash\n[ "$1" = -q ] && grep -qx "$2" "$XT/installed" 2>/dev/null\n' > "$XT/bin/rpm"
printf '#!/bin/bash\necho "flatpak $*" >> "$XT/calls.log"\nexit 0\n' > "$XT/bin/flatpak"
chmod +x "$XT"/bin/*
python3 - "$ROOT/install.sh" "$XT/funcs.sh" <<'PY2'
import sys
s = open(sys.argv[1]).read()
a = s.index("have_pkg() {"); b = s.index("packages() {")
c = s.index('SYSR="'); d = s.index('if [ "$DRY" = 1 ]; then')
e = s.index("# ---- extras-begin"); f = s.index("# ---- extras-end")
g = s.index("valid_layout() {"); h = s.index("shell_setup() {"); k = s.index("setdef() {"); l = s.index("gtk_setup() {")
i = s.index("shell_setup() {"); j = s.index("starship_setup() {")
pre = 'say() { :; }\nwarn() { echo "WARN: $*" >> "$XT/warn.log"; }\nfail() { echo "FAIL: $*" >> "$XT/warn.log"; }\nask() { return 0; }\nPKGS=1; YES=0; EXTRAS=""; VM=0; LAYOUT=""; VERSION_ID=44\n'
open(sys.argv[2], "w").write(pre + s[a:b] + s[c:d] + s[e:f] + s[g:h] + s[i:j] + s[k:l])
PY2
xrun() { : > "$XT/calls.log"; : > "$XT/warn.log"; : > "$XT/installed"; env XT="$XT" SYS_ROOT="$XT/sys" PROC_ROOT="$XT/proc" HOME="$XT/home" XT_DNF_FAIL="${XT_DNF_FAIL:-}" PATH="$XT/bin:/usr/bin:/bin" bash -c '. "$0/funcs.sh"; '"$1" "$XT"; }
echo 0x8086 > "$XT/sys/class/drm/card0/device/vendor"; echo 0x10de > "$XT/sys/class/drm/card1/device/vendor"
xrun 'EXTRAS=telegram extras_setup'
check "--extras telegram: ставится только Telegram из Flathub для пользователя" bash -c 'grep -q "flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo" "$0/calls.log" && grep -q "flatpak install --user -y --noninteractive flathub org.telegram.desktop" "$0/calls.log" && ! grep -q "discord\|steam\|ffmpeg" "$0/calls.log"' "$XT"
xrun 'YES=1; extras_setup'
check "--yes без --extras: ничего лишнего не ставится (и не подключаются сторонние репозитории)" bash -c '! grep -q "install\|remote-add" "$0/calls.log"' "$XT"
xrun 'EXTRAS=none; extras_setup'
check "--extras none: ничего не ставится и не спрашивается" bash -c '! grep -q "install\|remote-add" "$0/calls.log"' "$XT"
xrun 'PKGS=0; EXTRAS=all; extras_setup'
check "--no-packages: необязательные программы не ставятся вообще" bash -c '[ ! -s "$0/calls.log" ]' "$XT"
xrun 'EXTRAS=all; extras_setup'
check "--extras all: RPM Fusion подключается по ссылкам с номером Fedora" bash -c 'grep -q "rpmfusion-free-release-44.noarch.rpm" "$0/calls.log" && grep -q "rpmfusion-nonfree-release-44.noarch.rpm" "$0/calls.log"' "$XT"
check "--extras all: кодеки (ffmpeg с заменой ffmpeg-free, группа multimedia, openh264)" bash -c 'grep -q "install -y --allowerasing ffmpeg" "$0/calls.log" && grep -q "group install -y multimedia" "$0/calls.log" && grep -qx gstreamer1-plugin-openh264 "$0/installed"' "$XT"
check "--extras all: Telegram и Discord из Flatpak, Steam и игровые утилиты из dnf" bash -c 'grep -q "flathub org.telegram.desktop" "$0/calls.log" && grep -q "flathub com.discordapp.Discord" "$0/calls.log" && grep -qx steam "$0/installed" && grep -qx gamemode "$0/installed" && grep -qx gamescope "$0/installed" && grep -qx mangohud "$0/installed"' "$XT"
check "Intel: ставится intel-media-driver, а драйвера NVIDIA нет нигде (ни одного вызова с nvidia)" bash -c 'grep -qx intel-media-driver "$0/installed" && ! grep -qi "nvidia\|akmod" "$0/calls.log"' "$XT"
echo 0x1002 > "$XT/sys/class/drm/card0/device/vendor"; rm -rf "$XT/sys/class/drm/card1"
xrun 'EXTRAS=codecs extras_setup'
check "AMD: ставится mesa-va-drivers-freeworld" grep -q "mesa-va-drivers-freeworld" "$XT/calls.log"
XT_DNF_FAIL=rpmfusion xrun 'EXTRAS=codecs,steam extras_setup'
check "RPM Fusion не подключился: предупреждение, кодеки и Steam пропущены, установка не обрывается" bash -c 'grep -q "RPM Fusion не подключился" "$0/warn.log" && ! grep -q "ffmpeg" "$0/calls.log" && ! grep -qx steam "$0/installed"' "$XT"
xrun 'rpmfusion_setup; : > "$XT/calls.log"; rpmfusion_setup'
check "RPM Fusion: если уже подключён, второй раз не ставится" bash -c '! grep -q "rpmfusion" "$0/calls.log"' "$XT"
printf '#!/bin/bash\nexit 1\n' > "$XT/bin/flatpak"
xrun 'EXTRAS=telegram extras_setup'
check "Flathub не подключился: предупреждение, без обрыва" grep -q "Flathub не подключился" "$XT/warn.log"
printf '#!/bin/bash\necho "flatpak $*" >> "$XT/calls.log"\nexit 0\n' > "$XT/bin/flatpak"
# железо: гибридная графика, драйвер, Secure Boot, ноутбук
echo 0x8086 > "$XT/sys/class/drm/card0/device/vendor"; mkdir -p "$XT/sys/class/drm/card1/device"; echo 0x10de > "$XT/sys/class/drm/card1/device/vendor"
xrun 'gpu_report'
check "NVIDIA есть, драйвера нет: предупреждение с адресом инструкции, драйвер НЕ ставится" bash -c 'grep -q "docs/laptop.md" "$0/warn.log" && ! grep -q "install" "$0/calls.log"' "$XT"
mkdir -p "$XT/proc/driver/nvidia"; xrun 'gpu_report'
check "NVIDIA с загруженным драйвером: предупреждений нет" bash -c '[ ! -s "$0/warn.log" ]' "$XT"
rmdir "$XT/proc/driver/nvidia"
xrun 'preflight'
check "preflight: видит ноутбук и обе видеокарты" bash -c 'env XT="$0" SYS_ROOT="$0/sys" PROC_ROOT="$0/proc" HOME="$0/home" PATH="$0/bin:/usr/bin:/bin" bash -c ". \"$0/funcs.sh\"; preflight" "$0" | grep -q "ноутбук: да.*nvidia"' "$XT" 2>/dev/null || true
OUT=$(env XT="$XT" SYS_ROOT="$XT/sys" PROC_ROOT="$XT/proc" HOME="$XT/home" PATH="$XT/bin:/usr/bin:/bin" bash -c '. "$0/funcs.sh"; preflight' "$XT" 2>&1)
check "preflight: пишет «ноутбук: да» и видеокарты intel и nvidia" bash -c 'echo "$0" | grep -q "ноутбук: да" && echo "$0" | grep -q "intel nvidia"' "$OUT"
mkdir -p "$XT/sys/firmware/efi/efivars"; printf '\007\000\000\000\001' > "$XT/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c"
NOMOK='command() { if [ "$1" = -v ] && [ "$2" = mokutil ]; then return 1; fi; builtin command "$@"; }; '
check "Secure Boot включён (по efivars, когда mokutil нет)" env XT="$XT" SYS_ROOT="$XT/sys" PATH="$XT/bin:/usr/bin:/bin" bash -c "$NOMOK"'. "$0/funcs.sh"; secure_boot_on' "$XT"
printf '\007\000\000\000\000' > "$XT/sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c"
check "Secure Boot выключен (по efivars, когда mokutil нет)" env XT="$XT" SYS_ROOT="$XT/sys" PATH="$XT/bin:/usr/bin:/bin" bash -c "$NOMOK"'. "$0/funcs.sh"; ! secure_boot_on' "$XT"
printf '#!/bin/bash\necho "SecureBoot enabled"\n' > "$XT/bin/mokutil"; chmod +x "$XT/bin/mokutil"
check "Secure Boot: если есть mokutil, берётся его ответ (enabled)" env XT="$XT" PATH="$XT/bin:/usr/bin:/bin" bash -c '. "$0/funcs.sh"; secure_boot_on' "$XT"
printf '#!/bin/bash\necho "SecureBoot disabled"\n' > "$XT/bin/mokutil"
check "Secure Boot: если есть mokutil, берётся его ответ (disabled)" env XT="$XT" PATH="$XT/bin:/usr/bin:/bin" bash -c '. "$0/funcs.sh"; ! secure_boot_on' "$XT"
rm -f "$XT/bin/mokutil"
# hypr_setup: user.lua создаётся один раз и не перезаписывается, require("user") один
echo '-- hyprland.lua' > "$XT/home/.config/hypr/hyprland.lua"
xrun 'YES=1; LAYOUT=us,ru; hypr_setup; echo "-- моё" >> "$HOME/.config/hypr/user.lua"; hypr_setup'
check "hypr_setup: user.lua создан с примерами (монитор 144 Гц, тачпад)" bash -c 'grep -q "natural_scroll" "$0/home/.config/hypr/user.lua" && grep -q "1920x1080@144" "$0/home/.config/hypr/user.lua"' "$XT"
check "hypr_setup: повторная установка не трогает user.lua" grep -qx -- "-- моё" "$XT/home/.config/hypr/user.lua"
check "hyprland.lua: require(\"user\") ровно один, и он последний" bash -c '[ "$(grep -c "pcall(require, \"user\")" "$0/home/.config/hypr/hyprland.lua")" = 1 ] && [ "$(tail -n1 "$0/home/.config/hypr/hyprland.lua")" = "pcall(require, \"user\")" ]' "$XT"
# .bashrc: каталоги Flatpak попадают в XDG_DATA_DIRS один раз
mkdir -p "$XT/home/.local/share/flatpak/exports/share"
xrun 'shell_setup'
check ".bashrc: экспорт Flatpak добавляется в XDG_DATA_DIRS ровно один раз при повторном чтении" bash -c 'HOME="$0/home" XDG_DATA_DIRS=/usr/share bash -c ". \"\$HOME/.bashrc\"; . \"\$HOME/.bashrc\"; echo \"\$XDG_DATA_DIRS\"" | tr ":" "\n" | grep -c "flatpak/exports/share" | grep -qx 1' "$XT"
# откат: строка user убирается
check "uninstall.sh убирает require(\"user\")" grep -q 'pcall(require, "user")' "$ROOT/uninstall.sh"
# prime-run
mkdir -p "$XT/pr"; printf '#!/bin/bash\nprintf "%%s|%%s|%%s|%%s\\n" "${__NV_PRIME_RENDER_OFFLOAD:-}" "${__GLX_VENDOR_LIBRARY_NAME:-}" "${DRI_PRIME:-}" "$*"\n' > "$XT/pr/probe"; chmod +x "$XT/pr/probe"
printf '#!/bin/sh\nexit 0\n' > "$XT/pr/nvidia-smi"; chmod +x "$XT/pr/nvidia-smi"
check "prime-run с NVIDIA: PRIME render offload и аргументы целы" bash -c '[ "$(PATH="$0/pr:/usr/bin:/bin" bash "$1" probe "a b" c)" = "1|nvidia||a b c" ]' "$XT" "$D/local/bin/prime-run"
check "prime-run без NVIDIA: DRI_PRIME=1" bash -c '[ "$(PATH="$0/pr2:/usr/bin:/bin" bash "$1" "$0/pr/probe" x)" = "||1|x" ] || [ -d /proc/driver/nvidia ]' "$XT" "$D/local/bin/prime-run"
check "prime-run без команды: ошибка использования" bash -c '! bash "$0" 2>/dev/null' "$D/local/bin/prime-run"
# rice-check: частота монитора и драйвер
mkdir -p "$XT/rc/bin"
cat > "$XT/rc/bin/hyprctl" <<'STUB'
#!/bin/bash
[ "$1" = monitors ] && echo '[{"name":"eDP-1","width":1920,"height":1080,"refreshRate":60.0,"scale":1.0,"availableModes":["1920x1080@60.00Hz","1920x1080@144.00Hz","1280x720@144.00Hz"]}]'
exit 0
STUB
chmod +x "$XT/rc/bin/hyprctl"
RC=$(env HOME="$XT/home" SYS_ROOT="$XT/sys" HYPRLAND_INSTANCE_SIGNATURE=x PATH="$XT/rc/bin:/usr/bin:/bin" bash "$D/local/bin/rice-check" 2>&1)
check "rice-check: монитор на 60 Гц при доступных 144 — предупреждение с готовой строкой для user.lua" bash -c 'echo "$0" | grep -q "eDP-1 работает на 60 Гц, а доступно 144" && echo "$0" | grep -q "hl.monitor({ output = \"eDP-1\", mode = \"1920x1080@144\""' "$RC"
check "rice-check: видит батарею и две видеокарты" bash -c 'echo "$0" | grep -q "ноутбук: батарея найдена" && echo "$0" | grep -q "видеокарты: intel nvidia"' "$RC"
check "rice-check: NVIDIA без драйвера — предупреждение со ссылкой на docs/laptop.md" bash -c 'echo "$0" | grep -q "драйвер NVIDIA не загружен"' "$RC"
# редакции Fedora: KDE не должна терять свои приложения по умолчанию
printf '#!/bin/bash\necho "xdg-mime $*" >> "$XT/calls.log"\n' > "$XT/bin/xdg-mime"; chmod +x "$XT/bin/xdg-mime"
mkdir -p "$XT/osr"; printf 'ID=fedora\nVARIANT_ID=kde\n' > "$XT/osr/kde"; printf 'ID=fedora\nVARIANT_ID=workstation\n' > "$XT/osr/ws"; printf 'ID=fedora\n' > "$XT/osr/none"
hd() { env XT="$XT" OS_RELEASE_FILE="$XT/osr/$1" XDG_CURRENT_DESKTOP="${2:-}" PATH="$XT/bin:/usr/bin:/bin" bash -c '. "$0/funcs.sh"; host_desktop' "$XT"; }
check "host_desktop: Fedora KDE по VARIANT_ID" bash -c '[ "$(echo "$0")" = kde ]' "$(hd kde)"
check "host_desktop: Workstation по VARIANT_ID" bash -c '[ "$0" = gnome ]' "$(hd ws)"
check "host_desktop: без VARIANT_ID берётся XDG_CURRENT_DESKTOP, иначе other" bash -c '[ "$0" = kde ] && [ "$1" = other ]' "$(hd none KDE)" "$(hd none)"
xrun2() { : > "$XT/calls.log"; env XT="$XT" APPS_DIR="$XT/fakeapps" STATE_DIR="$XT/state" OS_RELEASE_FILE="$XT/osr/$1" XDG_CURRENT_DESKTOP="" SYS_ROOT="$XT/sys" HOME="$XT/home" PATH="$XT/bin:/usr/bin:/bin" bash -c '. "$0/funcs.sh"; say() { echo "$*"; }; '"$2" "$XT" 2>&1 </dev/null; }
OUTK=$(xrun2 kde 'YES=1; mime_setup')
check "KDE с --yes: программы по умолчанию не назначаются и сказано почему" bash -c 'echo "$0" | grep -q "KDE: программы по умолчанию не трогаю" && ! grep -q xdg-mime "$1/calls.log"' "$OUTK" "$XT"
xrun2 kde 'YES=0; mime_setup' >/dev/null
check "KDE без --yes: на вопрос без ответа (пустой ввод) ничего не назначается" bash -c '! grep -q xdg-mime "$0/calls.log"' "$XT"
mkdir -p "$XT/fakeapps"
OUTG0=$(xrun2 ws 'YES=1; mime_setup')
check "установщик: если ни одной подходящей программы нет, маркер «уже назначено» не ставится (иначе потом уже не назначит)" bash -c '[ ! -f "$1/state/mime-set" ] && echo "$0" | grep -q "назначу при следующей установке"' "$OUTG0" "$XT"
: > "$XT/fakeapps/thunar.desktop"
OUTG=$(xrun2 ws 'YES=1; mime_setup')
check "Workstation: приложения по умолчанию назначаются без вопроса про KDE" bash -c 'echo "$0" | grep -q "Назначаю программы по умолчанию" && ! echo "$0" | grep -q "KDE" && grep -q "xdg-mime default thunar.desktop inode/directory" "$1/calls.log"' "$OUTG" "$XT"
OUTG2=$(xrun2 ws 'YES=1; mime_setup')
check "uninstall.sh убирает маркер mime-set, иначе после переустановки программы по умолчанию не назначатся" grep -q 'STATE_DIR/mime-set' "$ROOT/uninstall.sh"
check "установщик назначает программы по умолчанию один раз: при повторной установке выбор со страницы «Приложения» не сбрасывается" bash -c '[ -f "$1/state/mime-set" ] && echo "$0" | grep -q "уже назначены раньше" && ! grep -q xdg-mime "$1/calls.log"' "$OUTG2" "$XT"
# rice-check: порталы
mkdir -p "$XT/rp/bin"; printf '#!/bin/bash\ncase "$2" in xdg-desktop-portal-hyprland|xdg-desktop-portal-kde) exit 0 ;; esac\nexit 1\n' > "$XT/rp/bin/rpm"; chmod +x "$XT/rp/bin/rpm"
RP=$(env HOME="$XT/home" PATH="$XT/rp/bin:/usr/bin:/bin" bash "$D/local/bin/rice-check" 2>&1)
check "rice-check: порталы KDE и Hyprland без файла выбора — предупреждение с готовым файлом" bash -c 'echo "$0" | grep -q "стоят порталы KDE и Hyprland" && echo "$0" | grep -q "default=hyprland;gtk"' "$RP"
mkdir -p "$XT/home/.config/xdg-desktop-portal"; printf '[preferred]\ndefault=hyprland;gtk\n' > "$XT/home/.config/xdg-desktop-portal/hyprland-portals.conf"
RP2=$(env HOME="$XT/home" PATH="$XT/rp/bin:/usr/bin:/bin" bash "$D/local/bin/rice-check" 2>&1)
check "rice-check: с файлом выбора портала предупреждения про порталы нет" bash -c '! echo "$0" | grep -q "стоят порталы KDE и Hyprland"' "$RP2"
# версия Hyprland: Lua-конфиг есть только с 0.55
mkdir -p "$XT/hv/bin"
printf '#!/bin/bash\n[ "$1" = -q ] && [ "$4" = hyprland ] && { printf "%%s" "$HV"; exit 0; }\nexit 1\n' > "$XT/hv/bin/rpm"; chmod +x "$XT/hv/bin/rpm"
HV_OLD=$(env HV=0.45.2 HOME="$XT/home" PATH="$XT/hv/bin:/usr/bin:/bin" bash "$D/local/bin/rice-check" 2>&1)
HV_NEW=$(env HV='0.55.1^git20260601.abc-1' HOME="$XT/home" PATH="$XT/hv/bin:/usr/bin:/bin" bash "$D/local/bin/rice-check" 2>&1)
check "rice-check: Hyprland 0.45.2 старше 0.55 — ошибка про Lua-конфиг, 0.55.1 (со снимком git в версии) — ok" bash -c 'echo "$0" | grep -q "\[FAIL\] Hyprland 0.45.2 старше 0.55" && echo "$1" | grep -q "\[ ok \] Hyprland 0.55.1 (Lua" && ! echo "$1" | grep -q "старше 0.55"' "$HV_OLD" "$HV_NEW"
check "install.sh: version_lt сравнивает по версиям, а не по строкам (0.54.2 < 0.55, 0.55.1 и 0.100.0 не меньше, 0.9 меньше)" bash -c '
  source <(sed -n "/^version_lt() {/,/^}/p" "$0/install.sh")
  version_lt 0.54.2 0.55 && version_lt 0.45.2 0.55 && version_lt 0.9 0.55 && ! version_lt 0.55 0.55 && ! version_lt 0.55.1 0.55 && ! version_lt 0.100.0 0.55' "$ROOT"
check "install.sh: на Hyprland старше 0.55 установщик предупреждает, что Lua-конфиг не читается" bash -c '
  i="$0/install.sh"; grep -q "^HYPR_MIN=0.55$" "$i" && sed -n "/^hypr_setup() {/,/^}/p" "$i" | grep -q "version_lt \"\$hv\" \"\$HYPR_MIN\"" && sed -n "/^hypr_setup() {/,/^}/p" "$i" | grep -q "Lua-конфиг (hyprland.lua) в нём не читается"' "$ROOT"
rm -rf "$XT"
check "Waybar: модуль battery в modules-right" bash -c 'jq -e ".\"modules-right\" | index(\"battery\")" "$0" >/dev/null' "$D/config/waybar/config.jsonc"
check "в стиле Waybar есть #battery" grep -q '#battery' "$D/config/themes/templates/waybar-style.css"
check "docs/laptop.md существует и описывает драйвер видеокарты" bash -c 'grep -q "Драйвер видеокарты" "$0/docs/laptop.md"' "$ROOT"

echo "== резервная копия: первая установка и обновление =="
BK=$(mktemp -d)
python3 - "$ROOT/install.sh" "$BK/funcs.sh" <<'PY3'
import sys
s = open(sys.argv[1]).read()
a = s.index("backup() {"); b = s.index("have_pkg() {")
open(sys.argv[2], "w").write('say() { :; }\nTS=T1\nSTATE_DIR="$HOME/.local/share/fedoraas"\nMANIFEST="$STATE_DIR/manifest"\n' + s[a:b])
PY3
bkrun() { rm -rf "$BK/h"; mkdir -p "$BK/h/.config/quickshell" "$BK/h/.local/bin"; echo own > "$BK/h/.config/quickshell/shell.qml"; [ -n "$1" ] && eval "$1"; HOME="$BK/h" bash -c '. "$0/funcs.sh"; backup' "$BK"; ls -a "$BK/h" | grep -o 'rice-[a-z]*-T1.tar.gz'; }
R1=$(bkrun "")
R2=$(bkrun 'mkdir -p "$BK/h/.local/share/fedoraas"; : > "$BK/h/.local/share/fedoraas/manifest"')
R3=$(bkrun 'mkdir -p "$BK/h/.config/themes"; : > "$BK/h/.local/bin/theme"; echo gray > "$BK/h/.config/themes/current"')
check "первая установка, у пользователя свой shell.qml: копия идёт в ~/.rice-backup-* (к ней откатывает uninstall)" test "$R1" = "rice-backup-T1.tar.gz"
check "повторная установка по списку файлов: копия идёт в ~/.rice-update-*" test "$R2" = "rice-update-T1.tar.gz"
check "райс старой версии (без списка, но с theme и current): тоже обновление" test "$R3" = "rice-update-T1.tar.gz"
rm -rf "$BK"

echo "== раскладка в Waybar =="
check "hyprland/language в modules-right" bash -c 'jq -e ".\"modules-right\" | index(\"hyprland/language\")" "$0" >/dev/null' "$D/config/waybar/config.jsonc"
check "в стиле есть #language" grep -q '#language' "$D/config/themes/templates/waybar-style.css"

echo "== Bluetooth: список устройств, поиск, известные устройства =="
BTS=$(mktemp -d)
cat > "$BTS/bluetoothctl" <<'BTCTL'
#!/bin/bash
echo "$*" >> "${BTLOG:-/dev/null}"
case "$1" in
  devices)
    if [ "$2" = Paired ]; then
      echo "Device AA:AA:AA:AA:AA:01 Мои наушники"
      echo "Device AA:AA:AA:AA:AA:03 AA-AA-AA-AA-AA-03"
    else
      echo "Device AA:AA:AA:AA:AA:01 Мои наушники"
      echo "Device AA:AA:AA:AA:AA:02 Колонка"
      echo "Device 5C:5C:5C:5C:5C:09 5C-5C-5C-5C-5C-09"
      echo "Device AA:AA:AA:AA:AA:03 AA-AA-AA-AA-AA-03"
    fi ;;
  info)
    case "$2" in
      AA:AA:AA:AA:AA:01) printf 'Device %s\n\tPaired: yes\n\tIcon: audio-headset\n\tConnected: yes\n\tTrusted: yes\n\tRSSI: 0xffffffc4 (-60)\n' "$2" ;;
      AA:AA:AA:AA:AA:02) printf 'Device %s\n\tPaired: no\n\tIcon: audio-card\n\tConnected: no\n\tTrusted: no\n\tRSSI: -70\n' "$2" ;;
      *) printf 'Device %s\n\tPaired: yes\n\tConnected: no\n' "$2" ;;
    esac ;;
esac
BTCTL
chmod +x "$BTS/bluetoothctl"
BTLOG="$BTS/calls" PATH="$BTS:$PATH" bash "$D/config/quickshell/scripts/bt.sh" > "$BTS/out.txt" 2>"$BTS/err.txt"
check "bt.sh: наушники подключены, сопряжены, доверенные, значок audio-headset, сигнал -60 (старый формат RSSI)" grep -qxF 'AA:AA:AA:AA:AA:01|yes|yes|audio-headset|yes|-60|yes|Мои наушники' "$BTS/out.txt"
check "bt.sh: колонка рядом не сопряжена, сигнал -70 (новый формат RSSI)" grep -qxF 'AA:AA:AA:AA:AA:02|no|no|audio-card|no|-70|yes|Колонка' "$BTS/out.txt"
check "bt.sh: безымянное устройство рядом больше не теряется: оно в списке с named=no, без лишнего вызова info" bash -c 'grep -qxF "5C:5C:5C:5C:5C:09|no|no||no||no|5C-5C-5C-5C-5C-09" "$0/out.txt" && ! grep -q "info 5C:5C" "$0/calls"' "$BTS"
check "bt.sh: сопряжённое безымянное остаётся (показываем MAC)" grep -qxF 'AA:AA:AA:AA:AA:03|no|yes||no||no|AA-AA-AA-AA-AA-03' "$BTS/out.txt"
check "bt.sh: ни одной ошибки в stderr" bash -c '[ ! -s "$0" ]' "$BTS/err.txt"
# поиск: заглушка читает команды со стандартного ввода, как настоящий bluetoothctl
mkdir -p "$BTS/scan"
cat > "$BTS/scan/bluetoothctl" <<'BTCTL'
#!/bin/bash
while IFS= read -r line; do
  echo "$line" >> "$BTLOG"
  [ "$line" = "scan on" ] || continue
  case "${BT_MODE:-ok}" in
    ok) printf '\033[0;94m[bluetooth]\033[0m# Discovery started\r\n[NEW] Device AA:AA:AA:AA:AA:02 Колонка\n' ;;
    inprogress) echo "Failed to start discovery: org.bluez.Error.InProgress" ;;
    nocontroller) echo "No default controller available" ;;
    blocked) echo "Failed to start discovery: org.bluez.Error.Failed (blocked through rfkill)" ;;
    notready) echo "Failed to start discovery: org.bluez.Error.NotReady" ;;
    other) echo "Failed to start discovery: org.bluez.Error.Whatever" ;;
    silent) : ;;
  esac
done
BTCTL
chmod +x "$BTS/scan/bluetoothctl"
SC="$D/config/quickshell/scripts/btscan.sh"
scan() { BT_MODE="$1" BTLOG="$BTS/scan.log" PATH="$BTS/scan:$PATH" bash "$SC" 1 2>&1; }
check "btscan.sh: поиск идёт: «scan on», пауза, «scan off» (по порядку), итог «поиск закончен», код 0" bash -c ': > "$1/scan.log"; o=$(BT_MODE=ok BTLOG="$1/scan.log" PATH="$1/scan:$PATH" bash "$2" 1); rc=$?; [ $rc -eq 0 ] && [ "$o" = "поиск закончен" ] && [ "$(sed -n 1p "$1/scan.log")" = "scan on" ] && grep -qx "scan off" "$1/scan.log"' "$0" "$BTS" "$SC"
check "btscan.sh: ошибки больше не теряются: нет адаптера, выключен, rfkill, чужая ошибка, молчание, поиск уже идёт" bash -c 'sc() { BT_MODE="$1" BTLOG="$0/scan.log" PATH="$0/scan:$PATH" bash "$2" 1 2>&1; echo "rc=$?"; }
  sc nocontroller "$1" | grep -q "нет Bluetooth-адаптера" || exit 1
  sc notready "$1" | grep -q "Bluetooth выключен" || exit 2
  sc blocked "$1" | grep -q "заблокирован: rfkill unblock bluetooth" || exit 3
  sc other "$1" | grep -q "поиск не запустился: Failed to start discovery: org.bluez.Error.Whatever" || exit 4
  sc silent "$1" | grep -q "ничего не ответил" || exit 5
  o=$(sc inprogress "$1"); printf "%s\n" "$o" | grep -q "поиск уже идёт" && printf "%s\n" "$o" | grep -q "rc=0" || exit 6
  sc nocontroller "$1" | grep -q "rc=1"' "$BTS" "$SC"
check "Quickshell: быстрые настройки ищут через btscan.sh, показывают безымянные по кнопке со счётчиком и сортируют по сигналу" bash -c 'q="$0/dotfiles/config/quickshell/QuickSettings.qml"; grep -q "btscan.sh" "$q" && grep -q "btUnnamedCount" "$q" && grep -q "btShowUnnamed" "$q" && grep -q "rssi" "$q" && ! grep -q "scan on >/dev/null" "$q"' "$ROOT"
rm -rf "$BTS"

echo "== остров (клик по часам) =="
IS=$(mktemp -d)
cat > "$IS/playerctl" <<'PC'
#!/bin/bash
case "$1" in
  status) [ -f "$(dirname "$0")/noplayer" ] && exit 1; echo Playing ;;
  metadata) [ -f "$(dirname "$0")/noplayer" ] && exit 1; printf 'Song | Remix\037Artist\n' ;;
esac
PC
printf '#!/bin/bash\necho "Volume: 0.43 [MUTED]"\n' > "$IS/wpctl"
printf '#!/bin/bash\necho true\n' > "$IS/swaync-client"
chmod +x "$IS"/*
ISL="$D/config/quickshell/scripts/island.sh"
XDG_RUNTIME_DIR="$IS" PATH="$IS:$PATH" bash "$ISL" > "$IS/out1.txt"
check "island.sh: плеер, название с « | », громкость, mute, dnd" bash -c 'grep -qx "pstatus=Playing" "$0" && grep -qx "title=Song | Remix" "$0" && grep -qx "artist=Artist" "$0" && grep -qx "vol=43" "$0" && grep -qx "muted=yes" "$0" && grep -qx "dnd=true" "$0"' "$IS/out1.txt"
check "island.sh: лёгкий режим выключен без флага" grep -qx "lite=no" "$IS/out1.txt"
touch "$IS/perf-lite"; touch "$IS/noplayer"
XDG_RUNTIME_DIR="$IS" PATH="$IS:$PATH" bash "$ISL" > "$IS/out2.txt"
check "island.sh: без плеера pstatus=none, с флагом lite=yes" bash -c 'grep -qx "pstatus=none" "$0" && grep -qx "lite=yes" "$0"' "$IS/out2.txt"
rm -rf "$IS"
check "часы в Waybar открывают остров по клику" bash -c 'jq -e ".clock.\"on-click\" | test(\"island toggle\")" "$0" >/dev/null' "$D/config/waybar/config.jsonc"

echo "== острова cpu и ram =="
ST="$D/config/quickshell/scripts/stats.sh"
SX=$(mktemp -d); mkdir -p "$SX/bin" "$SX/s2" "$SX/proc" "$SX/sys"
# заглушка /proc: pid ppid utime stime vsize rss; «sleep» заглушки подкладывает второй замер вместо ожидания
mkstat() { printf '%s (%s) S %s 1 1 0 -1 0 0 0 0 0 %s %s 0 0 20 0 1 0 100 %s %s 0 0\n' "$1" "$2" "$3" "$4" "$5" "$6" "$7"; }
for d in proc s2; do mkdir -p "$SX/$d/100" "$SX/$d/101" "$SX/$d/102" "$SX/$d/103"; done
mkstat 100 "Web Content"  1 10 0 5000000 1000 > "$SX/proc/100/stat"; mkstat 100 "Web Content"  1 30 0 5000000 1000 > "$SX/s2/100/stat"
mkstat 101 "Web Content"  1 20 0 5000000  500 > "$SX/proc/101/stat"; mkstat 101 "Web Content"  1 40 0 5000000  500 > "$SX/s2/101/stat"
mkstat 102 "a (b) c"      1  5 0 5000000  200 > "$SX/proc/102/stat"; mkstat 102 "a (b) c"      1 10 0 5000000  200 > "$SX/s2/102/stat"
mkstat 103 "kworker/0:1"  2  0 0       0 9999999 > "$SX/proc/103/stat"; mkstat 103 "kworker/0:1"  2 1000 0     0 9999999 > "$SX/s2/103/stat"
printf 'cpu  1000 0 500 8000 0 0 0 0 0 0\ncpu0 500 0 250 4000 0 0 0 0 0 0\ncpu1 500 0 250 4000 0 0 0 0 0 0\nintr 1\n' > "$SX/proc/stat"
printf 'cpu  1050 0 500 8150 0 0 0 0 0 0\ncpu0 550 0 250 4050 0 0 0 0 0 0\ncpu1 500 0 250 4100 0 0 0 0 0 0\nintr 2\n' > "$SX/s2/stat"
printf 'MemTotal:       16000000 kB\nMemFree:         4000000 kB\nMemAvailable:   10000000 kB\nBuffers:          100000 kB\nCached:          5000000 kB\nSwapTotal:       4000000 kB\nSwapFree:        3000000 kB\n' > "$SX/proc/meminfo"
printf '0.42 0.38 0.30 3/312 999\n' > "$SX/proc/loadavg"
printf 'processor\t: 0\nmodel name\t: Intel(R) Core(TM) i7-8550U CPU @ 1.80GHz\ncpu MHz\t\t: 2000.000\nprocessor\t: 1\nmodel name\t: Intel(R) Core(TM) i7-8550U CPU @ 1.80GHz\ncpu MHz\t\t: 3000.000\n' > "$SX/proc/cpuinfo"
mkdir -p "$SX/sys/class/hwmon/hwmon0" "$SX/sys/devices/system/cpu/cpu0/cpufreq" "$SX/sys/devices/system/cpu/cpu1/cpufreq"
echo coretemp > "$SX/sys/class/hwmon/hwmon0/name"; echo 47000 > "$SX/sys/class/hwmon/hwmon0/temp1_input"
echo 3000000 > "$SX/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq"; echo 1000000 > "$SX/sys/devices/system/cpu/cpu1/cpufreq/scaling_cur_freq"
echo 4000000 > "$SX/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq"; echo 4000000 > "$SX/sys/devices/system/cpu/cpu1/cpufreq/cpuinfo_max_freq"
cat > "$SX/bin/sleep" <<STUB
#!/bin/sh
cp -r "$SX/s2/." "$SX/proc/"
STUB
chmod +x "$SX/bin/sleep"
cp -r "$SX/proc" "$SX/proc1"                                 # исходное состояние: «sleep» меняет proc
stats() { STATS_PROC="$SX/proc" STATS_SYS="${SYS:-$SX/sys}" PATH="$SX/bin:$PATH" bash "$ST" "$@"; }
reset() { rm -rf "$SX/proc"; cp -r "$SX/proc1" "$SX/proc"; }
reset; stats cpu > "$SX/cpu.txt" 2>"$SX/cpu.err"
check "stats.sh cpu: общая загрузка 25 %, потоки 50 и 0" bash -c 'grep -qx "mode=cpu" "$0" && grep -qx "cpu=25" "$0" && grep -qx "cores=2" "$0" && grep -qx "percore=50,0" "$0"' "$SX/cpu.txt"
check "stats.sh cpu: топ по именам (два «Web Content» складываются), имя со скобками цело" bash -c 'grep -qxF $'"'"'tc1=Web Content\037''20.0'"'"' "$0" && grep -qxF $'"'"'tc2=a (b) c\037''2.5'"'"' "$0" && ! grep -q "^tc3=" "$0"' "$SX/cpu.txt"
check "stats.sh cpu: потоки ядра (виртуальная память 0) в топ не попадают" bash -c '! grep -q kworker "$0"' "$SX/cpu.txt"
check "stats.sh cpu: нагрузка, процессы (без самого скрипта), модель" bash -c 'grep -qx "load=0.42 0.38 0.30" "$0" && grep -qx "running=2" "$0" && grep -qx "procs=312" "$0" && grep -qx "model=Intel Core i7-8550U" "$0"' "$SX/cpu.txt"
check "stats.sh cpu: частота из cpufreq (среднее), максимум, температура из hwmon" bash -c 'grep -qx "freq=2000" "$0" && grep -qx "fmax=4000" "$0" && grep -qx "temp=47" "$0"' "$SX/cpu.txt"
check "stats.sh cpu: ни одной ошибки в stderr" bash -c '[ ! -s "$0" ]' "$SX/cpu.err"
mkdir -p "$SX/nosys"; reset; SYS="$SX/nosys" stats cpu > "$SX/cpu2.txt" 2>/dev/null
check "stats.sh cpu: без cpufreq частота из cpuinfo (виртуалка), датчика нет — temp=0" bash -c 'grep -qx "freq=2500" "$0" && grep -qx "fmax=0" "$0" && grep -qx "temp=0" "$0"' "$SX/cpu2.txt"
mkdir -p "$SX/zsys/class/thermal/thermal_zone0" "$SX/zsys/class/thermal/thermal_zone1"
echo acpitz > "$SX/zsys/class/thermal/thermal_zone0/type"; echo 99000 > "$SX/zsys/class/thermal/thermal_zone0/temp"
echo x86_pkg_temp > "$SX/zsys/class/thermal/thermal_zone1/type"; echo 55000 > "$SX/zsys/class/thermal/thermal_zone1/temp"
reset; SYS="$SX/zsys" stats cpu 2>/dev/null | grep -qx "temp=55" && ok "stats.sh cpu: тепловая зона процессора важнее самой горячей" || bad "stats.sh cpu: тепловая зона процессора важнее самой горячей"
rm -rf "$SX/zsys/class/thermal/thermal_zone1"
reset; SYS="$SX/zsys" stats cpu 2>/dev/null | grep -qx "temp=55" && bad "stats.sh cpu: без подходящей зоны берётся самая горячая" || { reset; SYS="$SX/zsys" stats cpu 2>/dev/null | grep -qx "temp=99" && ok "stats.sh cpu: без подходящей зоны берётся самая горячая" || bad "stats.sh cpu: без подходящей зоны берётся самая горячая"; }
reset; stats ram > "$SX/ram.txt" 2>"$SX/ram.err"
PGS=$(getconf PAGESIZE 2>/dev/null || echo 4096)
check "stats.sh ram: память и swap в килобайтах" bash -c 'grep -qx "mode=ram" "$0" && grep -qx "memtotal=16000000" "$0" && grep -qx "memfree=4000000" "$0" && grep -qx "memavail=10000000" "$0" && grep -qx "swaptotal=4000000" "$0" && grep -qx "swapfree=3000000" "$0"' "$SX/ram.txt"
check "stats.sh ram: топ по резидентной памяти, потоки ядра не мешают" bash -c 'grep -qxF $'"'"'tm1=Web Content\037'"'"'"$1" "$0" && grep -qxF $'"'"'tm2=a (b) c\037'"'"'"$2" "$0" && ! grep -q kworker "$0"' "$SX/ram.txt" "$((1500 * PGS / 1024))" "$((200 * PGS / 1024))"
check "stats.sh ram: ни одной ошибки в stderr" bash -c '[ ! -s "$0" ]' "$SX/ram.err"
check "stats.sh: неизвестный режим даёт ошибку" bash -c '! bash "$0" bogus' "$ST"
reset; STATS_PROC="$SX/nothing" STATS_SYS="$SX/nosys" PATH="$SX/bin:$PATH" bash "$ST" cpu </dev/null >"$SX/cpu3.txt" 2>/dev/null
check "stats.sh cpu: пустой /proc не вешает скрипт и не роняет его" grep -qx "cpu=0" "$SX/cpu3.txt"
# настоящий /proc этой машины: скрипт отвечает и числа правдоподобны
STATS_SLEEP=0.2 bash "$ST" cpu > "$SX/real.txt" 2>/dev/null
check "stats.sh cpu на настоящем /proc: загрузка 0..100 и есть ядра" bash -c 'c=$(sed -n "s/^cpu=//p" "$0"); n=$(sed -n "s/^cores=//p" "$0"); [ "$c" -ge 0 ] && [ "$c" -le 100 ] && [ "$n" -ge 1 ]' "$SX/real.txt"
bash "$ST" ram > "$SX/real2.txt" 2>/dev/null
check "stats.sh ram на настоящем /proc: память положительна, топ не пуст" bash -c 'm=$(sed -n "s/^memtotal=//p" "$0"); [ "$m" -gt 0 ] && grep -q "^tm1=" "$0"' "$SX/real2.txt"
rm -rf "$SX"
check "в Waybar cpu и ram открывают острова" bash -c 'jq -e ".cpu.\"on-click\" | test(\"island cpu\")" "$0" >/dev/null && jq -e ".memory.\"on-click\" | test(\"island ram\")" "$0" >/dev/null' "$D/config/waybar/config.jsonc"
check "в стиле Waybar у кликабельных модулей есть наведение" bash -c 'grep -q "#cpu:hover" "$0" && grep -q "#memory:hover" "$0" && grep -q "#clock:hover" "$0"' "$D/config/themes/templates/waybar-style.css"
for kk in "1 clock" "2 cpu" "3 ram"; do
  set -- $kk
  check "SUPER+CTRL+$1 открывает остров $2" grep -qF "hl.bind(mod .. \" + CTRL + $1\", hl.dsp.exec_cmd(\"quickshell ipc call island $2\"))" "$D/config/hypr/monochrome.lua"
  check "шпаргалка знает SUPER + CTRL + $1" bash -c 'jq -e "[.[].items[].keys] | index(\"SUPER + CTRL + $0\")" "$1" >/dev/null' "$1" "$D/config/quickshell/keybinds.json"
done
check "в monochrome.lua нет повторяющихся привязок" bash -c '[ -z "$(grep -ho "^hl\.bind([^,]*" "$0" | sort | uniq -d)" ]' "$D/config/hypr/monochrome.lua"
check "IPC острова: есть toggle, clock, cpu, ram, dismiss и нет имён show, call, prop" bash -c 'for f in toggle clock cpu ram dismiss; do grep -q "function $f(): void" "$0/Island.qml" || exit 1; done; ! grep -qE "function (show|call|prop)\(" "$0/Island.qml"' "$D/config/quickshell"
check "Island.qml вызывает stats.sh с режимами cpu и ram" bash -c 'grep -q "stats.sh\", \"cpu\"" "$0/Island.qml" && grep -q "stats.sh\", \"ram\"" "$0/Island.qml"' "$D/config/quickshell"
check "QML: скобки, qmldir, имена свойств (tests/qmlcheck.py)" python3 "$ROOT/tests/qmlcheck.py"
if command -v node >/dev/null 2>&1; then
  check "логика островов: разбор данных, история, память, форматы" node "$ROOT/tests/island_stats/logic.js"
else echo " [skip] node не установлен"; fi

echo "== поиск с неверной раскладкой (Lay.js) =="
check "каждое поле поиска подключает Lay.js и не сравнивает строки мимо него" bash -c '
  q="$0/dotfiles/config/quickshell"
  for f in Launcher AppPickerView Cheatsheet ClipPanel NotesView SoundPad SettingsAutostart; do
    grep -q "^import \"Lay.js\" as Lay$" "$q/$f.qml" || { echo "$f.qml не подключает Lay.js"; exit 1; }
    grep -q "Lay\." "$q/$f.qml" || { echo "$f.qml не вызывает Lay"; exit 1; }
    grep -qE "toLowerCase\(\)\.indexOf\(|hay\.indexOf\(" "$q/$f.qml" && { echo "$f.qml сравнивает напрямую"; exit 1; }
  done
  exit 0' "$ROOT"
if command -v node >/dev/null 2>&1; then
  check "поиск: «сркщьшгь» находит Chromium во всех полях, команды «>» и «?» не переводятся" node "$ROOT/tests/layout/logic.js"
else echo " [skip] node не установлен"; fi

echo "== игровой режим, скретчпады, микшер, видеокарта =="
GT=$(mktemp -d); mkdir -p "$GT/bin" "$GT/home/.local/bin" "$GT/home/.config/quickshell/scripts" "$GT/run" "$GT/sys"
cp "$D/config/quickshell/scripts/power.sh" "$GT/home/.config/quickshell/scripts/"
cat > "$GT/bin/hyprctl" <<'STUB'
#!/bin/bash
echo "hyprctl $*" >> "$GT_LOG"
case "$1" in
  clients) cat "$GT_CLIENTS" ;;
  activewindow) cat "$GT_ACTIVE" ;;
  getoption) echo "int: 0" ;;
  version) echo v ;;
esac
STUB
printf '#!/bin/bash\necho "swaync $*" >> "$GT_LOG"; [ "$1" = -D ] && echo false; exit 0\n' > "$GT/bin/swaync-client"
printf '#!/bin/bash\necho "ppd $*" >> "$GT_LOG"; [ "$1" = get ] && echo balanced; exit 0\n' > "$GT/bin/powerprofilesctl"
printf '#!/bin/bash\necho "inhibit $*" >> "$GT_LOG"; exec sleep 20\n' > "$GT/bin/systemd-inhibit"
printf '#!/bin/bash\necho "perf $*" >> "$GT_LOG"\n' > "$GT/home/.local/bin/perf"
chmod +x "$GT"/bin/* "$GT/home/.local/bin/perf"
gt() { GT_LOG="$GT/log" GT_CLIENTS="$GT/clients.json" GT_ACTIVE="$GT/active.json" HOME="$GT/home" XDG_CONFIG_HOME="$GT/home/.config" XDG_RUNTIME_DIR="$GT/run" PATH="$GT/bin:$PATH" "$@"; }
echo '[{"class": "firefox"}]' > "$GT/clients.json"
GAME="$D/local/bin/game"
check "game: сначала выключен" test "$(gt bash "$GAME" status)" = off
gt bash "$GAME" on
check "game on: режим включён вручную" test "$(gt bash "$GAME" status)" = "on manual"
check "game on: лёгкий режим, не беспокоить, профиль performance, VRR только для полного экрана, запрет засыпания" bash -c 'grep -q "^perf lite" "$0" && grep -q "^swaync -dn" "$0" && grep -q "^ppd set performance" "$0" && grep -qF "misc = { vrr = 2 }" "$0" && grep -q "^inhibit --what=idle" "$0"' "$GT/log"
gt bash "$GAME" waybar > "$GT/wb-on.txt"
check "game waybar: в режиме показывает «game»" grep -q '"text":"game"' "$GT/wb-on.txt"
: > "$GT/log"; gt bash "$GAME" off
check "game off: игра отключена, в Waybar модуль пустой" bash -c 'test "$(HOME="$0/home" XDG_RUNTIME_DIR="$0/run" PATH="$0/bin:$PATH" bash "$1" status)" = off && HOME="$0/home" XDG_RUNTIME_DIR="$0/run" PATH="$0/bin:$PATH" bash "$1" waybar | grep -q "\"text\":\"\""' "$GT" "$GAME"
check "game off: всё возвращено (perf full, dnd выкл., профиль balanced, VRR 0), запрет засыпания снят" bash -c 'grep -q "^perf full" "$0" && grep -q "^swaync -df" "$0" && grep -q "^ppd set balanced" "$0" && grep -qF "misc = { vrr = 0 }" "$0" && ! pgrep -f "sleep 2[0]" >/dev/null' "$GT/log"
# если лёгкий режим и «не беспокоить» были включены до игры, после игры они остаются
touch "$GT/run/perf-lite"; printf '#!/bin/bash\necho "swaync $*" >> "$GT_LOG"; [ "$1" = -D ] && echo true; exit 0\n' > "$GT/bin/swaync-client"
: > "$GT/log"; gt bash "$GAME" on; gt bash "$GAME" off
check "game: лёгкий режим и «не беспокоить» были включены до игры — не выключаются" bash -c '! grep -q "^perf full" "$0" && ! grep -q "^swaync -df" "$0" && ! grep -q "^perf lite" "$0"' "$GT/log"
rm -f "$GT/run/perf-lite"; printf '#!/bin/bash\necho "swaync $*" >> "$GT_LOG"; [ "$1" = -D ] && echo false; exit 0\n' > "$GT/bin/swaync-client"
# демон: сам включает режим, пока открыта игра, и сам выключает
echo '[{"class": "steam_app_730"},{"class": "firefox"}]' > "$GT/clients.json"
gkill() { pkill -f "bash $GAME daemon" 2>/dev/null; pkill -f "sleep 2[0]" 2>/dev/null; sleep 0.3; }
gt bash "$GAME" daemon >/dev/null 2>&1 &
sleep 1.2
check "демон: открыта игра Steam, режим включился сам (auto)" test "$(gt bash "$GAME" status)" = "on auto"
echo '[{"class": "firefox"}]' > "$GT/clients.json"; sleep 3.8
check "демон: игра закрыта, режим auto выключился сам" test "$(gt bash "$GAME" status)" = off
echo '[{"class": "steam_app_1"}]' > "$GT/clients.json"; sleep 3.8
gt bash "$GAME" off; sleep 3.8
check "демон: выключили руками при открытой игре — сам обратно не включает" test "$(gt bash "$GAME" status)" = off
echo '[{"class": "gamescope"}]' > "$GT/clients.json"; gt bash "$GAME" on; echo '[]' > "$GT/clients.json"; sleep 3.8
check "демон: режим, включённый руками, при закрытии игры не гаснет" test "$(gt bash "$GAME" status)" = "on manual"
gt bash "$GAME" off
gkill
mkdir -p "$GT/home/.config/fedoraas"; echo 'my_game_bin' > "$GT/home/.config/fedoraas/game-classes"
echo '[{"class": "my_game_bin"}]' > "$GT/clients.json"
gt bash "$GAME" daemon >/dev/null 2>&1 &
sleep 1.2
check "демон: свой класс из ~/.config/fedoraas/game-classes тоже считается игрой" test "$(gt bash "$GAME" status)" = "on auto"
gkill; gt bash "$GAME" off; gkill
: > "$GT/log"; gt bash "$GAME" tearing on >/dev/null
check "game tearing on: разрешает тирринг; off убирает" bash -c 'grep -qF "allow_tearing = true" "$0"' "$GT/log"
gt bash "$GAME" tearing off >/dev/null; rm -f "$GT/run/game-tearing"
# скретчпады
SCR="$D/local/bin/scratch"
: > "$GT/log"; echo '[{"class": "org.telegram.desktop"}]' > "$GT/clients.json"; gt bash "$SCR" tg
check "scratch tg: окно есть — переключает скрытый стол tg" grep -qF 'hl.dsp.workspace.toggle_special("tg")' "$GT/log"
: > "$GT/log"; echo '[{"class": "discord"}]' > "$GT/clients.json"; gt bash "$SCR" dc
check "scratch dc: окно есть — переключает скрытый стол dc" grep -qF 'hl.dsp.workspace.toggle_special("dc")' "$GT/log"
: > "$GT/log"; echo '{"address": "0x1", "floating": false, "pinned": false}' > "$GT/active.json"; gt bash "$SCR" pin
check "scratch pin: плавающим и закреплённым" bash -c 'grep -qF "float({ action = \"enable\" })" "$0" && grep -qF "pin({ action = \"enable\" })" "$0"' "$GT/log"
: > "$GT/log"; echo '{"address": "0x1", "floating": true, "pinned": true}' > "$GT/active.json"; gt bash "$SCR" pin
check "scratch pin: закреплённое открепляется" grep -qF 'pin({ action = "disable" })' "$GT/log"
check "scratch: неизвестная команда даёт ошибку" bash -c '! bash "$0" bogus 2>/dev/null' "$SCR"
# микшер
cat > "$GT/bin/pactl" <<'STUB'
#!/bin/bash
echo "pactl $*" >> "$GT_LOG"
if [ "$1 $2" = "list sink-inputs" ]; then cat <<'X'
Sink Input #52
	Corked: no
	Mute: no
	Volume: front-left: 41287 /  63% / -12.04 dB,   front-right: 41287 /  63% / -12.04 dB
	Properties:
		media.name = "Playback"
		application.name = "Firefox"
		application.process.binary = "firefox"
Sink Input #60
	Corked: no
	Mute: no
	Volume: front-left: 65536 / 100% / 0.00 dB
	Properties:
		application.name = "WEBRTC VoiceEngine"
		application.process.binary = "Discord"
Sink Input #61
	Corked: yes
	Mute: no
	Volume: front-left: 65536 / 100% / 0.00 dB
	Properties:
		application.name = "paused"
Sink Input #70
	Corked: no
	Mute: yes
	Volume: front-left: 32768 /  50% / 0.00 dB
	Properties:
		application.name = "hl2_linux"
X
fi
STUB
printf '#!/bin/bash\ncase "$1 $2" in "get-volume @DEFAULT_AUDIO_SINK@") echo "Volume: 0.43";; "get-volume @DEFAULT_AUDIO_SOURCE@") echo "Volume: 1.00 [MUTED]";; esac\n' > "$GT/bin/wpctl"
chmod +x "$GT/bin/pactl" "$GT/bin/wpctl"
MX="$D/config/quickshell/scripts/mixer.sh"
gt bash "$MX" state > "$GT/mix.txt" 2>"$GT/mix.err"
check "mixer.sh state: громкость, микрофон выключен, приглушения нет" bash -c 'grep -qx "mode=mixer" "$0" && grep -qx "vol=43" "$0" && grep -qx "muted=no" "$0" && grep -qx "mic=muted" "$0" && grep -qx "duck=no" "$0"' "$GT/mix.txt"
check "mixer.sh state: приложения (без остановленных), имя Discord берётся из бинарника, чат помечен" bash -c 'grep -qxF $'"'"'app1=52\037Firefox\03763\0370\0370'"'"' "$0" && grep -qxF $'"'"'app2=60\037Discord\037100\0370\0371'"'"' "$0" && grep -qxF $'"'"'app3=70\037hl2_linux\03750\0371\0370'"'"' "$0" && grep -qx "apps=3" "$0" && ! grep -q paused "$0"' "$GT/mix.txt"
check "mixer.sh state: ни одной ошибки в stderr" bash -c '[ ! -s "$0" ]' "$GT/mix.err"
: > "$GT/log"; gt bash "$MX" duck
check "mixer.sh duck: Firefox до 25 %, Discord (чат) и заглушённая игра не тронуты" bash -c 'grep -qx "pactl set-sink-input-volume 52 25%" "$0" && ! grep -q "set-sink-input-volume 60" "$0" && ! grep -q "set-sink-input-volume 70" "$0"' "$GT/log"
check "mixer.sh state: после приглушения duck=yes" bash -c 'HOME="$0/home" XDG_RUNTIME_DIR="$0/run" PATH="$0/bin:$PATH" GT_LOG="$0/log" bash "$1" state | grep -qx "duck=yes"' "$GT" "$MX"
: > "$GT/log"; gt bash "$MX" duck
check "mixer.sh duck повторно: Firefox обратно на 63 %" grep -qx "pactl set-sink-input-volume 52 63%" "$GT/log"
: > "$GT/log"; gt bash "$MX" vol 52 80; gt bash "$MX" mute 52
check "mixer.sh vol и mute идут в pactl" bash -c 'grep -qx "pactl set-sink-input-volume 52 80%" "$0" && grep -qx "pactl set-sink-input-mute 52 toggle" "$0"' "$GT/log"
check "mixer.sh: вредные аргументы (не число) отклоняются" bash -c '! bash "$0" vol "52;rm" 5 2>/dev/null && ! bash "$0" vol 52 "x" 2>/dev/null && ! bash "$0" mute "a b" 2>/dev/null' "$MX"
# видеокарта
mkdir -p "$GT/sys/class/drm/card0/device" "$GT/sys/class/drm/card1/device/power" "$GT/sys/class/drm/card0-eDP-1"
echo 0x8086 > "$GT/sys/class/drm/card0/device/vendor"; echo 0x10de > "$GT/sys/class/drm/card1/device/vendor"; echo active > "$GT/sys/class/drm/card1/device/power/runtime_status"
printf '#!/bin/sh\ntouch "%s/smi-called"\necho "NVIDIA GeForce RTX 4060 8GB Laptop GPU, 37, 52, 1234, 6144, 41.20, 1500"\n' "$GT" > "$GT/bin/nvidia-smi"; chmod +x "$GT/bin/nvidia-smi"
STS="$D/config/quickshell/scripts/stats.sh"
gts() { STATS_SYS="$GT/sys" PATH="$GT/bin:$PATH" XDG_RUNTIME_DIR="$GT/run" bash "$STS" gpu; }
gts > "$GT/gpu.txt" 2>"$GT/gpu.err"
check "stats.sh gpu: NVIDIA через nvidia-smi, гибридная графика, разъёмы eDP не считаются картой" bash -c 'grep -qx "mode=gpu" "$0" && grep -qx "gpu_vendor=nvidia" "$0" && grep -qx "gpu_hybrid=1" "$0" && grep -qx "gpu_name=RTX 4060 8GB" "$0" && grep -qx "gpu=37" "$0" && grep -qx "gtemp=52" "$0" && grep -qx "vram_used=1234" "$0" && grep -qx "vram_total=6144" "$0" && grep -qx "gpower=41" "$0" && grep -qx "gclock=1500" "$0" && grep -qx "gpu_state=active" "$0"' "$GT/gpu.txt"
check "stats.sh gpu: ни одной ошибки в stderr" bash -c '[ ! -s "$0" ]' "$GT/gpu.err"
rm -f "$GT/smi-called"; echo suspended > "$GT/sys/class/drm/card1/device/power/runtime_status"; gts > "$GT/gpu2.txt" 2>/dev/null
check "stats.sh gpu: карта спит — nvidia-smi не вызывается (не будим ради цифр), состояние asleep" bash -c 'grep -qx "gpu_state=asleep" "$0" && [ ! -e "$1/smi-called" ]' "$GT/gpu2.txt" "$GT"
mkdir -p "$GT/amd/class/drm/card0/device/hwmon/hwmon3"
echo 0x1002 > "$GT/amd/class/drm/card0/device/vendor"; echo 55 > "$GT/amd/class/drm/card0/device/gpu_busy_percent"
echo 2147483648 > "$GT/amd/class/drm/card0/device/mem_info_vram_used"; echo 8589934592 > "$GT/amd/class/drm/card0/device/mem_info_vram_total"
echo 66000 > "$GT/amd/class/drm/card0/device/hwmon/hwmon3/temp1_input"; echo 120000000 > "$GT/amd/class/drm/card0/device/hwmon/hwmon3/power1_average"; echo 2100000000 > "$GT/amd/class/drm/card0/device/hwmon/hwmon3/freq1_input"
STATS_SYS="$GT/amd" bash "$STS" gpu > "$GT/gpu3.txt" 2>/dev/null
check "stats.sh gpu: AMD из sysfs (загрузка, видеопамять в МиБ, температура, мощность, частота)" bash -c 'grep -qx "gpu_vendor=amd" "$0" && grep -qx "gpu_hybrid=0" "$0" && grep -qx "gpu=55" "$0" && grep -qx "vram_used=2048" "$0" && grep -qx "vram_total=8192" "$0" && grep -qx "gtemp=66" "$0" && grep -qx "gpower=120" "$0" && grep -qx "gclock=2100" "$0"' "$GT/gpu3.txt"
STATS_SYS="$GT/nothing" bash "$STS" gpu > "$GT/gpu4.txt" 2>/dev/null
check "stats.sh gpu: видеокарт нет (виртуалка) — gpu_vendor=none, gpu_state=nodata" bash -c 'grep -qx "gpu_vendor=none" "$0" && grep -qx "gpu_state=nodata" "$0"' "$GT/gpu4.txt"
mkdir -p "$GT/run/game-mode"; echo auto > "$GT/run/game-mode/mode"
check "stats.sh gpu: отдаёт состояние игрового режима" bash -c 'STATS_SYS="$1/nothing" XDG_RUNTIME_DIR="$1/run" bash "$0" gpu | grep -qx "game=auto"' "$STS" "$GT"
gkill; rm -rf "$GT"
# привязки, правила, шпаргалка, Waybar
ML="$D/config/hypr/monochrome.lua"
for kk in 'mod .. " + G"|game toggle' 'mod .. " + T"|scratch tg' 'mod .. " + Y"|scratch dc' 'mod .. " + CTRL + P"|scratch pin' '"XF86AudioMicMute"|mixer .. "mic"' 'mod .. " + SHIFT + F4"|mixer .. "mic"' 'mod .. " + SHIFT + D"|mixer .. "duck"' 'mod .. " + CTRL + 4"|island game' 'mod .. " + Tab"|sw .. "tab"'; do
  check "monochrome.lua: ${kk%%|*} → ${kk##*|}" bash -c 'grep -F "hl.bind(" "$0" | grep -F "$1" | grep -qF "$2"' "$ML" "${kk%%|*}" "${kk##*|}"
done
check "monochrome.lua: рискованные вызовы обёрнуты в pcall (ошибка в одном не ломает весь конфиг)" bash -c 'grep -q "pcall(fn)" "$0" && grep -q "safe(\"window switcher\"" "$0" && grep -q "local function wrule" "$0"' "$ML"
check "monochrome.lua: правила окон для игр и скретчпадов" bash -c 'for k in game-opaque game-idle game-immediate "special:tg" "special:dc"; do grep -qF "$k" "$0" || exit 1; done' "$ML"
for kk in "SUPER + G" "SUPER + Tab" "SUPER + T" "SUPER + Y" "SUPER + CTRL + P" "SUPER + SHIFT + D" "SUPER + CTRL + 4"; do
  check "шпаргалка знает $kk" bash -c 'jq -e --arg k "$0" "[.[].items[].keys] | index(\$k)" "$1" >/dev/null' "$kk" "$D/config/quickshell/keybinds.json"
done
check "Waybar: модуль custom/game с сигналом 9 открывает игровой остров" bash -c 'jq -e ".\"custom/game\".signal == 9 and (.\"custom/game\".\"on-click\" | test(\"island game\")) and (.\"modules-right\" | index(\"custom/game\"))" "$0" >/dev/null' "$D/config/waybar/config.jsonc"
check "Island.qml: IPC game() и процессы stats.sh gpu и mixer.sh state" bash -c 'grep -q "function game(): void" "$0/Island.qml" && grep -q "stats.sh\", \"gpu\"" "$0/Island.qml" && grep -q "mixer.sh\", \"state\"" "$0/Island.qml"' "$D/config/quickshell"
check "rice знает службу gamed" bash -c 'grep -q "gamed)" "$0" && grep -q "gamed" "$1"' "$D/local/bin/rice" "$D/local/bin/rice-check"
check "theme после reload вызывает game reapply" grep -q 'game" reapply' "$D/local/bin/theme"

echo "== острова сети и батареи =="
STN="$D/config/quickshell/scripts/stats.sh"
NT=$(mktemp -d); mkdir -p "$NT/bin" "$NT/sys/class/power_supply/"{BAT0,AC,hidpp_battery_0} "$NT/sys/class/net/wlan0/statistics"
pw="$NT/sys/class/power_supply"
printf 'Battery\n' > "$pw/BAT0/type"; printf 'Discharging\n' > "$pw/BAT0/status"
printf '40000000\n' > "$pw/BAT0/energy_now"; printf '60000000\n' > "$pw/BAT0/energy_full"; printf '70000000\n' > "$pw/BAT0/energy_full_design"
printf '15000000\n' > "$pw/BAT0/power_now"; printf '11500000\n' > "$pw/BAT0/voltage_now"; printf '212\n' > "$pw/BAT0/cycle_count"
printf 'Li-ion\n' > "$pw/BAT0/technology"; printf 'L23M4PF0\n' > "$pw/BAT0/model_name"; printf 'SMP\n' > "$pw/BAT0/manufacturer"
printf '66\n' > "$pw/BAT0/capacity"; printf '80\n' > "$pw/BAT0/charge_control_end_threshold"
printf 'Mains\n' > "$pw/AC/type"; printf '0\n' > "$pw/AC/online"
printf 'Battery\n' > "$pw/hidpp_battery_0/type"; printf 'Device\n' > "$pw/hidpp_battery_0/scope"; printf '50\n' > "$pw/hidpp_battery_0/capacity"
printf '#!/bin/bash\necho balanced\n' > "$NT/power.sh"
bats() { STATS_SYS="${1:-$NT/sys}" STATS_POWER="$NT/power.sh" bash "$STN" bat; }
bats > "$NT/bat1.txt" 2>"$NT/bat1.err"
check "stats.sh bat: заряд, статус, мощность, ёмкость и износ" bash -c 'grep -qx "mode=bat" "$0" && grep -qx "bat=ok" "$0" && grep -qx "bat_count=1" "$0" && grep -qx "bat_pct=66" "$0" && grep -qx "bat_status=Discharging" "$0" && grep -qx "bat_mw=15000" "$0" && grep -qx "bat_now=40000" "$0" && grep -qx "bat_full=60000" "$0" && grep -qx "bat_design=70000" "$0" && grep -qx "bat_health=85" "$0"' "$NT/bat1.txt"
check "stats.sh bat: осталось 160 минут (40 Вт·ч при 15 Вт), циклы, напряжение, лимит заряда, модель, профиль" bash -c 'grep -qx "bat_eta=160" "$0" && grep -qx "bat_cycles=212" "$0" && grep -qx "bat_mv=11500" "$0" && grep -qx "bat_limit=80" "$0" && grep -qx "bat_model=L23M4PF0" "$0" && grep -qx "bat_mfr=SMP" "$0" && grep -qx "bat_tech=Li-ion" "$0" && grep -qx "ac=0" "$0" && grep -qx "profile=balanced" "$0"' "$NT/bat1.txt"
check "stats.sh bat: периферия (scope=Device) батареей не считается, ошибок в stderr нет" bash -c 'grep -qx "bat_count=1" "$0" && [ ! -s "$1" ]' "$NT/bat1.txt" "$NT/bat1.err"
printf 'Charging\n' > "$pw/BAT0/status"; printf '1\n' > "$pw/AC/online"
bats 2>/dev/null | grep -qx "bat_eta=80" && bats | grep -qx "ac=1" && ok "stats.sh bat: при зарядке до полной 80 минут и ac=1" || bad "stats.sh bat: при зарядке до полной 80 минут и ac=1"
printf 'Full\n' > "$pw/BAT0/status"
bats | grep -qx "bat_eta=-1" && ok "stats.sh bat: заряжена — времени нет (-1)" || bad "stats.sh bat: заряжена — времени нет (-1)"
printf 'Discharging\n' > "$pw/BAT0/status"; printf '0\n' > "$pw/BAT0/power_now"
bats | grep -qx "bat_eta=-1" && ok "stats.sh bat: мощность 0 — времени нет, деления на ноль нет" || bad "stats.sh bat: мощность 0 — времени нет, деления на ноль нет"
# батарея с зарядом в мкА·ч (charge_*), ток отрицательный (так делают некоторые драйверы)
mkdir -p "$NT/sys2/class/power_supply/BAT1"; b1="$NT/sys2/class/power_supply/BAT1"
printf 'Battery\n' > "$b1/type"; printf 'Discharging\n' > "$b1/status"
printf '2000000\n' > "$b1/charge_now"; printf '4000000\n' > "$b1/charge_full"; printf '5000000\n' > "$b1/charge_full_design"
printf '%s\n' '-1000000' > "$b1/current_now"; printf '10000000\n' > "$b1/voltage_now"
bats "$NT/sys2" > "$NT/bat2.txt" 2>/dev/null
check "stats.sh bat: заряд в мкА·ч пересчитывается в Вт·ч по напряжению (10 В: 20 из 40 Вт·ч), ток по модулю" bash -c 'grep -qx "bat_now=20000" "$0" && grep -qx "bat_full=40000" "$0" && grep -qx "bat_mw=10000" "$0" && grep -qx "bat_pct=50" "$0" && grep -qx "bat_health=80" "$0" && grep -qx "bat_eta=120" "$0"' "$NT/bat2.txt"
bats "$NT/nothing" > "$NT/bat3.txt" 2>/dev/null
check "stats.sh bat: батареи нет (ПК, виртуалка) — bat=none, профиль всё равно отдаётся" bash -c 'grep -qx "bat=none" "$0" && grep -qx "ac=0" "$0" && grep -qx "profile=balanced" "$0" && ! grep -q "^bat_pct" "$0"' "$NT/bat3.txt"
printf '#!/bin/bash\necho bogus\n' > "$NT/power2.sh"
check "stats.sh bat: неизвестный профиль приводится к none" bash -c 'STATS_SYS="$1/nothing" STATS_POWER="$1/power2.sh" bash "$0" bat | grep -qx "profile=none"' "$STN" "$NT"
# сеть: заглушки ip и nmcli
printf '%s\n' '#!/bin/bash' 'case "$*" in' \
  '  "route show default") echo "default via 192.168.1.1 dev wlan0 proto dhcp metric 600";;' \
  '  "-4 -o addr show dev wlan0") echo "3: wlan0    inet 192.168.1.23/24 brd 192.168.1.255 scope global dynamic wlan0";;' \
  'esac' > "$NT/bin/ip"
printf '%s\n' '#!/bin/bash' 'case "$*" in' \
  '  "radio wifi") echo "${NM_RADIO:-enabled}";;' \
  '  "-t -e no -f DEVICE,TYPE dev") printf "wlan0:wifi\nlo:loopback\n";;' \
  '  "-t -e no -f IN-USE,SIGNAL,RATE,FREQ,SECURITY,SSID dev wifi list") [ -n "$NM_NOLIST" ] && exit 0; printf "*:72:270 Mbit/s:5180 MHz:WPA2:Home: 5G\n :55:130 Mbit/s:2412 MHz:WPA2:Cafe\n :40:130 Mbit/s:2412 MHz:--:Open Net\n :30:65 Mbit/s:2437 MHz:WPA2:Cafe\n :20:65 Mbit/s:2437 MHz:WPA2:\n";;' \
  'esac' > "$NT/bin/nmcli"
chmod +x "$NT/bin"/*
printf '123456\n' > "$NT/sys/class/net/wlan0/statistics/rx_bytes"; printf '7890\n' > "$NT/sys/class/net/wlan0/statistics/tx_bytes"
nets() { STATS_SYS="$NT/sys" PATH="$NT/bin:$PATH" bash "$STN" net; }
nets > "$NT/net1.txt" 2>"$NT/net1.err"
check "stats.sh net: Wi-Fi — сеть с двоеточием в имени цела, сигнал, скорость, диапазон, защита" bash -c 'grep -qx "mode=net" "$0" && grep -qx "net_radio=on" "$0" && grep -qx "net_type=wifi" "$0" && grep -qx "net_dev=wlan0" "$0" && grep -qx "net_ssid=Home: 5G" "$0" && grep -qx "net_signal=72" "$0" && grep -qx "net_rate=270" "$0" && grep -qx "net_freq=5180" "$0" && grep -qx "net_sec=WPA2" "$0"' "$NT/net1.txt"
check "stats.sh net: адрес, шлюз и счётчики байтов" bash -c 'grep -qx "net_ip=192.168.1.23/24" "$0" && grep -qx "net_gw=192.168.1.1" "$0" && grep -qx "rxb=123456" "$0" && grep -qx "txb=7890" "$0"' "$NT/net1.txt"
check "stats.sh net: сети рядом без повторов и скрытых, по убыванию сигнала, текущая помечена, открытая без защиты" bash -c 'grep -qxF $'"'"'nw1=Home: 5G\03772\037WPA2\0371'"'"' "$0" && grep -qxF $'"'"'nw2=Cafe\03755\037WPA2\0370'"'"' "$0" && grep -qxF $'"'"'nw3=Open Net\03740\037\0370'"'"' "$0" && ! grep -q "^nw4=" "$0"' "$NT/net1.txt"
check "stats.sh net: ни одной ошибки в stderr" bash -c '[ ! -s "$0" ]' "$NT/net1.err"
NM_RADIO=disabled nets > "$NT/net2.txt" 2>/dev/null
check "stats.sh net: Wi-Fi выключен — net_radio=off, список сетей не запрашивается" bash -c 'grep -qx "net_radio=off" "$0" && grep -qx "net_ssid=" "$0" && ! grep -q "^nw1=" "$0"' "$NT/net2.txt"
NM_NOLIST=1 nets > "$NT/net3.txt" 2>/dev/null
check "stats.sh net: нет активной сети — ssid пуст, а скрипт не падает" bash -c 'grep -qx "net_ssid=" "$0" && grep -qx "net_signal=" "$0"' "$NT/net3.txt"
mkdir -p "$NT/plain"; for t in awk sed head timeout dirname; do ln -sf "$(command -v "$t")" "$NT/plain/$t"; done
STATS_SYS="$NT/nothing" PATH="$NT/plain" "$(command -v bash)" "$STN" net > "$NT/net4.txt" 2>/dev/null
check "stats.sh net: без NetworkManager и ip — net_radio=none, net_type=none, скрипт не падает" bash -c 'grep -qx "net_radio=none" "$0" && grep -qx "net_type=none" "$0" && grep -qx "net_dev=" "$0"' "$NT/net4.txt"
check "stats.sh: неизвестный режим по-прежнему ошибка, а net и bat принимаются" bash -c '! bash "$0" bogus 2>/dev/null && STATS_SYS=/nonexistent bash "$0" bat >/dev/null 2>&1 && STATS_SYS=/nonexistent PATH=/usr/bin:/bin bash "$0" net >/dev/null 2>&1' "$STN"
rm -rf "$NT"
check "Waybar: клик по сети открывает остров, правый клик открывает быстрые настройки на странице Wi-Fi" bash -c 'jq -e ".network.\"on-click\" == \"quickshell ipc call island wifi\" and .network.\"on-click-right\" == \"quickshell ipc call quicksettings wifi\"" "$0" >/dev/null' "$D/config/waybar/config.jsonc"
check "Waybar: клик по батарее открывает остров, правый клик быстрые настройки" bash -c 'jq -e ".battery.\"on-click\" == \"quickshell ipc call island battery\" and .battery.\"on-click-right\" == \"quickshell ipc call quicksettings toggle\"" "$0" >/dev/null' "$D/config/waybar/config.jsonc"
check "Waybar: у каждого модуля по центру и справа есть on-click (всё кликабельно)" bash -c 'for m in $(jq -r "[.\"modules-center\",.\"modules-right\"] | add | .[]" "$0"); do jq -e --arg m "$m" ".[\$m].\"on-click\" != null" "$0" >/dev/null || { echo "нет on-click: $m"; exit 1; }; done' "$D/config/waybar/config.jsonc"
for kk in 'mod .. " + CTRL + 5"|island wifi' 'mod .. " + CTRL + 6"|island battery'; do
  check "monochrome.lua: ${kk%%|*} → ${kk##*|}" bash -c 'grep -F "hl.bind(" "$0" | grep -F "$1" | grep -qF "$2"' "$ML" "${kk%%|*}" "${kk##*|}"
done
for kk in "SUPER + CTRL + 5" "SUPER + CTRL + 6"; do
  check "шпаргалка знает $kk" bash -c 'jq -e --arg k "$0" "[.[].items[].keys] | index(\$k)" "$1" >/dev/null' "$kk" "$D/config/quickshell/keybinds.json"
done
check "Island.qml: IPC wifi() и battery(), процессы stats.sh net и bat, действия через nmcli и power.sh" bash -c 'grep -q "function wifi(): void" "$0/Island.qml" && grep -q "function battery(): void" "$0/Island.qml" && grep -q "stats.sh\", \"net\"" "$0/Island.qml" && grep -q "stats.sh\", \"bat\"" "$0/Island.qml" && grep -q "\"nmcli\", \"radio\", \"wifi\"" "$0/Island.qml" && grep -q "power.sh\", \"set\"" "$0/Island.qml"' "$D/config/quickshell"
check "QuickSettings.qml: IPC wifi() открывает страницу Wi-Fi" bash -c 'grep -q "function wifi(): void" "$0/QuickSettings.qml" && grep -q "openPage(\"wifi\")" "$0/QuickSettings.qml"' "$D/config/quickshell"

echo "== режим отрисовки оболочки (rice render) =="
RH=$(mktemp -d); mkdir -p "$RH/.config/themes"; mkdir -p "$RH/bin"
python3 - "$D/local/bin/rice" "$RH/funcs.sh" <<'PY'
import sys
s = open(sys.argv[1]).read()
a = s.index("render_mode() {"); b = s.index("# корректно останавливает надзор")
open(sys.argv[2], "w").write(s[a:b])
PY
printf '#!/bin/sh\n[ -f "$VMFLAG" ]\n' > "$RH/bin/systemd-detect-virt"; chmod +x "$RH/bin/systemd-detect-virt"
rmode() { HOME="$RH" PATH="$RH/bin:$PATH" VMFLAG="$RH/vm" bash -c '. "$0/funcs.sh"; render_mode' "$RH"; }
rm -f "$RH/vm" "$RH/.config/themes/render" "$RH/.config/themes/animated-wall"
check "не виртуалка: обычный рендер" test "$(rmode)" = auto
: > "$RH/vm"
check "виртуалка без видео-обоев: программный рендер" test "$(rmode)" = software
echo "/x/ролик.gif" > "$RH/.config/themes/animated-wall"
check "виртуалка с GIF-обоями: программный рендер (GIF на нём играет)" test "$(rmode)" = software
echo "/x/ролик.webm" > "$RH/.config/themes/animated-wall"
check "виртуалка с видео-обоями: обычный рендер, иначе видео не играет" test "$(rmode)" = auto
echo software > "$RH/.config/themes/render"
check "явный выбор в файле render важнее автоматики" test "$(rmode)" = software
rm -rf "$RH"

echo "== скрытые окна (winhide) =="
WSTUB=$(mktemp -d)
cat > "$WSTUB/hyprctl" <<'HCTL'
#!/bin/bash
# заглушка: активное окно и мониторы берутся из файлов, вызовы dispatch пишутся в журнал
d=$(dirname "$0")
case "$1" in
  activewindow) cat "$d/win.json" ;;
  monitors) cat "$d/mon.json" ;;
  dispatch) echo "$2" >> "$d/dispatch.log" ;;
esac
HCTL
chmod +x "$WSTUB/hyprctl"
WH="$D/local/bin/winhide"
echo '[{"focused": true, "activeWorkspace": {"id": 3, "name": "3"}, "specialWorkspace": {"id": -98, "name": "special:magic"}}]' > "$WSTUB/mon.json"
echo '{"address": "0xabc", "workspace": {"id": 2, "name": "2"}}' > "$WSTUB/win.json"; : > "$WSTUB/dispatch.log"
PATH="$WSTUB:$PATH" bash "$WH"
check "winhide: обычное окно прячется в special:magic" grep -qF 'workspace = "special:magic"' "$WSTUB/dispatch.log"
echo '{"address": "0xabc", "workspace": {"id": -98, "name": "special:magic"}}' > "$WSTUB/win.json"; : > "$WSTUB/dispatch.log"
PATH="$WSTUB:$PATH" bash "$WH"
check "winhide: спрятанное окно возвращается на текущий рабочий стол (3)" grep -qF 'workspace = 3 })' "$WSTUB/dispatch.log"
check "winhide: после возврата скрытый рабочий стол закрывается" grep -qF 'toggle_special("magic")' "$WSTUB/dispatch.log"
echo '[{"focused": true, "activeWorkspace": {"id": 3, "name": "3"}, "specialWorkspace": {"id": 0, "name": ""}}]' > "$WSTUB/mon.json"; : > "$WSTUB/dispatch.log"
PATH="$WSTUB:$PATH" bash "$WH"
check "winhide: если скрытый стол не открыт, лишнего переключения нет" bash -c '! grep -qF toggle_special "$0"' "$WSTUB/dispatch.log"
echo '{}' > "$WSTUB/win.json"; : > "$WSTUB/dispatch.log"
PATH="$WSTUB:$PATH" bash "$WH"
check "winhide: без активного окна ничего не делает" bash -c '[ ! -s "$0" ]' "$WSTUB/dispatch.log"
rm -rf "$WSTUB"
check "monochrome.lua: стандартный SUPER+SHIFT+S снимается до своей привязки" bash -c 'u=$(grep -nF "hl.unbind(mod .. \" + SHIFT + S\")" "$0" | head -1 | cut -d: -f1); b=$(grep -nF "hl.bind(mod .. \" + SHIFT + S\"" "$0" | head -1 | cut -d: -f1); [ -n "$u" ] && [ -n "$b" ] && [ "$u" -lt "$b" ]' "$D/config/hypr/monochrome.lua"

echo "== шейдера и автоблокировки в райсе нет =="
check "слово shader нигде в dotfiles не встречается" bash -c '! grep -rIli "shader" "$0/dotfiles"' "$ROOT"
check "hypridle запускается из rice только со своим конфигом, а в нём нет блокировки" bash -c 'grep -q "start idle hypridle -c \"\$HOME/.config/fedoraas/hypridle.conf\"" "$0/dotfiles/local/bin/rice" && ! sed -n "/^gen_idle() {/,/^}/p" "$0/dotfiles/local/bin/rice-settings" | grep -qi "lock"' "$ROOT"
check "supervise не сдаётся после падений" bash -c '
  supervise testfail false >/dev/null 2>&1 &
  sp=$!
  sleep 8
  if kill -0 "$sp" 2>/dev/null; then exit 0; else exit 1; fi' 
check "supervise по TERM быстро выходит и не оставляет паузу sleep" bash -c '
  supervise testterm false >/dev/null 2>&1 &
  sp=$!
  sleep 8
  nap=$(pgrep -P "$sp" sleep | head -1)
  kill -TERM "$sp"
  for _ in 1 2 3 4 5 6; do kill -0 "$sp" 2>/dev/null || break; sleep 0.5; done
  kill -0 "$sp" 2>/dev/null && { kill -KILL "$sp"; exit 1; }
  [ -n "$nap" ] || exit 1
  kill -0 "$nap" 2>/dev/null && exit 1
  exit 0'
pkill -f "supervise testfail" 2>/dev/null; pkill -f "supervise testterm" 2>/dev/null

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

echo "== настройки (rice-settings, окно SUPER+\\) =="
RS="$D/local/bin/rice-settings"
RSH=$(mktemp -d)
mkdir -p "$RSH/home/.config/waybar" "$RSH/home/.config/hypr" "$RSH/home/.local/bin" "$RSH/bin"
cp "$D/config/waybar/config.jsonc" "$RSH/home/.config/waybar/config.jsonc"
printf 'hl.config({ input = { kb_layout = "us,ru", kb_options = "grp:alt_shift_toggle" } })\n' > "$RSH/home/.config/hypr/layout.lua"
printf '! layout\n  us              English (US)\n  ru              Russian\n  ua              Ukrainian\n  de              German\n\n! variant\n  xx  y\n' > "$RSH/xkb.lst"
rs() { HOME="$RSH/home" RICE_NO_RELOAD=1 RICE_XKB_LST="$RSH/xkb.lst" bash "$RS" "$@"; }
RSCONF="$RSH/home/.config/fedoraas/settings.conf"
RSLUA="$RSH/home/.config/hypr/settings.lua"
RSBAR="$RSH/home/.config/fedoraas/waybar.jsonc"
check "rice-settings: dump показывает умолчания и текущую раскладку из layout.lua" bash -c 'out=$(HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" dump) && echo "$out" | grep -qx "kb_layouts=us,ru" && echo "$out" | grep -qx "kb_toggle=alt_shift" && echo "$out" | grep -qx "blur=1" && echo "$out" | grep -qx "opacity_active=0.96" && echo "$out" | grep -qx "island_wifi=1"' "$RSH" "$RS"
check "rice-settings: пока ничего не менялось, в settings.lua нет ничего, кроме заготовки" bash -c 'HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" apply >/dev/null && ! grep -q "hl.config\|hl.window_rule" "$0/home/.config/hypr/settings.lua" && test ! -e "$0/home/.config/fedoraas/waybar.jsonc"' "$RSH" "$RS"
check "rice-settings: раскладки и способ переключения попадают в settings.lua" bash -c 'rs() { HOME="$0/home" RICE_NO_RELOAD=1 RICE_XKB_LST="$0/xkb.lst" bash "$1" "$@"; }; shift 0; HOME="$0/home" RICE_NO_RELOAD=1 RICE_XKB_LST="$0/xkb.lst" bash "$1" set kb_layouts us,ru,ua && HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" set kb_toggle win_space && grep -q "kb_layout = \"us,ru,ua\"" "$0/home/.config/hypr/settings.lua" && grep -q "grp:win_space_toggle" "$0/home/.config/hypr/settings.lua"' "$RSH" "$RS"
check "rice-settings: dump отдаёт выбранные раскладки" bash -c 'HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" dump | grep -qx "kb_layouts=us,ru,ua"' "$RSH" "$RS"
check "rice-settings: неизвестная раскладка отвергается (иначе клавиатура может перестать работать)" bash -c '! HOME="$0/home" RICE_NO_RELOAD=1 RICE_XKB_LST="$0/xkb.lst" bash "$1" set kb_layouts us,zz 2>/dev/null; ! grep -q zz "$0/home/.config/fedoraas/settings.conf"' "$RSH" "$RS"
check "rice-settings: мусор вместо раскладки, способа и числа отвергается" bash -c 'rsh="$0"; rsb="$3"; for kv in "kb_layouts us;rm" "kb_layouts us,ru,de,ua,us" "kb_toggle foo" "opacity_active 2" "opacity_active abc" "opacity_inactive 0.1" "blur 2" "island_cpu x" "app.a_b 5" "nope 1"; do set -- $kv; ! HOME="$rsh/home" RICE_NO_RELOAD=1 RICE_XKB_LST="$rsh/xkb.lst" bash "$rsb" set "$1" "$2" 2>/dev/null || { echo "принято: $kv"; exit 1; }; done' "$RSH" _ _ "$RS"
check "rice-settings: имя окна с пробелом или кавычкой отвергается" bash -c '! HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" set "app.a b" 0.5 2>/dev/null && ! HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" set "app.a\"b" 0.5 2>/dev/null' "$RSH" "$RS"
check "rice-settings: размытие, терминал и прозрачность пишутся в settings.lua" bash -c 'r() { HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }; r "$1" set blur 0 && r "$1" set blur_terminal 0 && r "$1" set opacity_active 0.9 && r "$1" set opacity_inactive 0.7 && f="$0/home/.config/hypr/settings.lua" && grep -q "blur = { enabled = false }" "$f" && grep -q "active_opacity = 0.90" "$f" && grep -q "inactive_opacity = 0.70" "$f" && grep -q "rs-terminal-noblur" "$f" && grep -q "no_blur = true" "$f" && grep -q "kitty|foot" "$f"' "$RSH" "$RS"
check "rice-settings: блюр терминала включён по умолчанию (правила нет, пока не выключен)" bash -c 'HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" set blur_terminal 1 && ! grep -q "rs-terminal-noblur" "$0/home/.config/hypr/settings.lua"' "$RSH" "$RS"
check "rice-settings: прозрачность приложения: правило с точками в классе экранировано, значение нормализуется" bash -c 'HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" set app.org.telegram.desktop 0.8 && grep -q "class = \"^(org\\\\\\\\.telegram\\\\\\\\.desktop)\\$\"" "$0/home/.config/hypr/settings.lua" && grep -q "opacity = \"0.80 0.80\"" "$0/home/.config/hypr/settings.lua" && HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" dump | grep -qx "apps=org.telegram.desktop:0.80"' "$RSH" "$RS"
check "rice-settings: unset снимает правило приложения" bash -c 'HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" unset app.org.telegram.desktop && ! grep -q "telegram" "$0/home/.config/hypr/settings.lua"' "$RSH" "$RS"
check "rice-settings: settings.lua это корректная заготовка (каждый блок в try)" bash -c 'grep -c "^try(" "$0/home/.config/hypr/settings.lua" | grep -q "^[1-9]" && ! grep -v "^try(\|^local function try\|^--" "$0/home/.config/hypr/settings.lua" | grep -q .' "$RSH"
if command -v luac >/dev/null 2>&1 || command -v luac5.4 >/dev/null 2>&1; then
  check "rice-settings: settings.lua проходит luac" bash -c 'l=$(command -v luac || command -v luac5.4); "$l" -p "$0/home/.config/hypr/settings.lua"' "$RSH"
fi
check "rice-settings: острова: выключение пишет island_x=0, reset islands возвращает" bash -c 'r() { HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }; r "$1" set island_wifi 0 && grep -qx "island_wifi=0" "$0/home/.config/fedoraas/settings.conf" && r "$1" dump | grep -qx "island_wifi=0" && r "$1" reset islands && r "$1" dump | grep -qx "island_wifi=1"' "$RSH" "$RS"
check "rice-settings: блоки островов: hide_* пишется, проверяется по каталогу, dump отдаёт список блоков, reset islands возвращает" bash -c 'r() { HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }; c="$0/home/.config/fedoraas/settings.conf"
  r "$1" set hide_cpu graph,top && grep -qx "hide_cpu=graph,top" "$c" && r "$1" dump | grep -qx "hide_cpu=graph,top" || exit 1
  r "$1" dump | grep -qx "blk.cpu=graph:График за минуту,cores:Нагрузка по потокам,stats:Нагрузка, процессы, среднее,top:Топ процессов" || exit 2
  r "$1" dump | grep -qx "hide_ram=" || exit 3
  ! r "$1" set hide_cpu nope 2>/dev/null || exit 4
  ! r "$1" set hide_cpu swap 2>/dev/null || exit 5
  ! r "$1" set hide_foo graph 2>/dev/null || exit 6
  r "$1" set hide_cpu "" && r "$1" dump | grep -qx "hide_cpu=" || exit 7
  r "$1" set hide_wifi nearby && r "$1" set island_wifi 0 && r "$1" reset islands && ! grep -q "^hide_\|^island_" "$c"' "$RSH" "$RS"
check "острова: у каждого списка блоков в QML те же ключи, что в каталоге rice-settings, и каждый блок обёрнут в bk.shift/bk.shown" python3 - "$ROOT" <<'PY'
import re, sys, pathlib
root = pathlib.Path(sys.argv[1])
cat = {}
src = (root / "dotfiles/local/bin/rice-settings").read_text(encoding="utf-8")
body = re.search(r"ISLAND_BLOCKS='(.*?)'\n", src, re.S).group(1)
for line in body.splitlines():
    i, b, _ = line.split("|")
    cat.setdefault(i, []).append(b)
files = {"clock": "IslandCard.qml", "cpu": "IslandCpu.qml", "ram": "IslandRam.qml", "game": "IslandGame.qml", "wifi": "IslandWifi.qml", "battery": "IslandBattery.qml"}
qd = root / "dotfiles/config/quickshell"
bad = []
for isl, f in files.items():
    t = (qd / f).read_text(encoding="utf-8")
    m = re.search(r"IslandBlocks \{[^\n]*list: \[(.*?)\] \}", t)
    if not m:
        bad.append(f + ": нет IslandBlocks"); continue
    keys = re.findall(r'k: "(\w+)"', m.group(1))
    if keys != cat.get(isl):
        bad.append("%s: QML %s, каталог %s" % (f, keys, cat.get(isl)))
    for k in keys:
        if 'bk.shown("%s")' % k not in t or 'bk.shift("%s")' % k not in t:
            bad.append("%s: блок %s не обёрнут" % (f, k))
    if "bk.cut" not in t or "property var hidden" not in t:
        bad.append(f + ": нет bk.cut или hidden")
isl = (qd / "Island.qml").read_text(encoding="utf-8")
for k in files:
    if 'hidden: isl.hideOf("%s")' % k not in isl:
        bad.append("Island.qml: нет hidden для " + k)
if "IslandBlocks 1.0 IslandBlocks.qml" not in (qd / "qmldir").read_text(encoding="utf-8"):
    bad.append("qmldir: нет IslandBlocks")
if bad:
    print("\n".join(bad)); sys.exit(1)
PY
check "острова: IslandBlocks считает сдвиг и высоту (сдвиг блока = сумма скрытых выше, cut = сумма всех скрытых)" node -e '
const src = require("fs").readFileSync(process.argv[1], "utf8");
const fn = (hidden, list) => { const o = { hidden, list };
  o.shown = k => (o.hidden || []).indexOf(k) < 0;
  o.shift = k => { let s = 0; for (const b of o.list) { if (b.k === k) break; if (!o.shown(b.k)) s += b.h; } return s; };
  o.cut = o.list.reduce((s, b) => s + (o.shown(b.k) ? 0 : b.h), 0); return o; };
if (!/function shift\(k\)/.test(src) || !/readonly property real cut/.test(src)) process.exit(2);
const l = [{ k: "a", h: 10 }, { k: "b", h: 20 }, { k: "c", h: 30 }];
const o = fn(["a", "c"], l);
if (o.shift("a") !== 0 || o.shift("b") !== 10 || o.shift("c") !== 10 || o.cut !== 40 || o.shown("b") !== true || o.shown("a") !== false) process.exit(1);
if (fn([], l).cut !== 0 || fn(undefined, l).shift("c") !== 0) process.exit(3);
' "$ROOT/dotfiles/config/quickshell/IslandBlocks.qml"
check "rice-settings about: сведения собираются из системы (заглушки lspci, hyprctl, quickshell, waybar), пустое не выводится в отчёт" bash -c 'h="$0/ab"; rm -rf "$h"; mkdir -p "$h/bin" "$h/proc/driver/nvidia" "$h/home/.config/themes" "$h/state"
  printf "%s\n" "#!/bin/sh" "cat <<X" "00:02.0 \"VGA compatible controller\" \"Intel Corporation\" \"Test Graphics A\" -r04" "01:00.0 \"3D controller\" \"NVIDIA Corporation\" \"AD1 [Test GPU 9]\" -ra1" "00:1f.3 \"Audio device\" \"Intel Corporation\" \"Audio\" -r01" "X" > "$h/bin/lspci"
  printf "%s\n" "#!/bin/sh" "case \$1 in version) echo \"Hyprland 9.9.9 built from branch main\";; monitors) printf \"Monitor eDP-1 (ID 0):\n\t2560x1600@165.00400 at 0x0\nMonitor HDMI-A-1 (ID 1):\n\t1920x1080@59.94000 at 0x0\n\";; esac" > "$h/bin/hyprctl"
  printf "#!/bin/sh\necho \"quickshell 9.9, revision x\"\n" > "$h/bin/quickshell"; printf "#!/bin/sh\necho \"Waybar v9.9\"\n" > "$h/bin/waybar"; chmod +x "$h/bin/"*
  echo "NVRM version: NVIDIA UNIX x86_64 Kernel Module  580.1.2  Tue" > "$h/proc/driver/nvidia/version"
  printf "model name\t: Test CPU\nprocessor\t: 0\nprocessor\t: 1\n" > "$h/proc/cpuinfo"; echo "MemTotal: 16384000 kB" > "$h/proc/meminfo"; echo "93784.5 1.0" > "$h/proc/uptime"
  printf "PRETTY_NAME=\"Fedora Linux 45 (Test)\"\n" > "$h/os"; echo graphite > "$h/home/.config/themes/current"; echo "1.2.1+" > "$h/state/version"
  a() { HOME="$h/home" PATH="$h/bin:$PATH" RICE_PROC="$h/proc" RICE_OS_RELEASE="$h/os" RICE_STATE_DIR="$h/state" XDG_CURRENT_DESKTOP=Hyprland XDG_SESSION_TYPE=wayland bash "$1" about "${@:2}"; }
  o=$(a "$1") || exit 1
  for l in "about.rice=1.2.1+" "about.theme=graphite" "about.os=Fedora Linux 45 (Test)" "about.session=Hyprland / wayland" "about.uptime=1 д 2 ч 3 мин" "about.cpu=Test CPU, потоков: 2" "about.ram=15.6 ГБ" "about.gpu=Intel Test Graphics A; NVIDIA Test GPU 9" "about.driver=580.1.2" "about.screens=eDP-1 2560x1600@165; HDMI-A-1 1920x1080@60" "about.hypr=Hyprland 9.9.9" "about.qs=quickshell 9.9" "about.waybar=Waybar v9.9" "about_label.gpu=Видеокарта"; do printf "%s\n" "$o" | grep -qxF "$l" || { echo "нет строки: $l"; exit 2; }; done
  printf "%s\n" "$o" | grep -q "^about_order=rice,theme,os," || exit 3
  t=$(a "$1" --text) && printf "%s\n" "$t" | grep -qx "Драйвер NVIDIA: 580.1.2" || exit 4
  rm -f "$h/proc/driver/nvidia/version"; PATH="$h/bin:/usr/bin:/bin" t=$(a "$1" --text); printf "%s\n" "$t" | grep -q "Драйвер NVIDIA" && exit 5; exit 0' "$RSH" "$RS"
check "rice-settings about --copy: кладёт отчёт в wl-copy и сообщает об этом в stderr; без wl-copy честная ошибка" bash -c 'h="$0/abc"; rm -rf "$h"; mkdir -p "$h/bin" "$h/home"
  printf "#!/bin/sh\ncat > \"%s/clip\"\n" "$h" > "$h/bin/wl-copy"; chmod +x "$h/bin/wl-copy"
  msg=$(HOME="$h/home" PATH="$h/bin:$PATH" bash "$1" about --copy 2>&1 >/dev/null) || exit 1
  printf "%s\n" "$msg" | grep -q "скопирован" || exit 2
  grep -q "^fedoraas: сведения о системе" "$h/clip" || exit 3
  rm -f "$h/bin/wl-copy"; ! HOME="$h/home" PATH="$h/bin:/usr/bin:/bin" bash "$1" about --copy 2>/dev/null || { command -v wl-copy >/dev/null && exit 0; exit 4; }' "$RSH" "$RS"
check "install.sh: версия райса для «О системе» берётся из CHANGELOG (с плюсом, если есть невыпущенные правки), uninstall её убирает" bash -c 'h="$0/ver"; rm -rf "$h"; mkdir -p "$h"
  f=$(sed -n "/^version_write() {/,/^}/p" "$1/install.sh"); [ -n "$f" ] || exit 1
  printf "# x\n\n## Не выпущено\n\n- что-то новое\n\n## 1.4.2 (2026-01-01)\n- а\n" > "$h/CHANGELOG.md"
  ROOT="$h" STATE_DIR="$h/s" bash -c "$f; version_write" && [ "$(cat "$h/s/version")" = "1.4.2+" ] || exit 2
  printf "# x\n\n## Не выпущено\n\n## 1.4.2 (2026-01-01)\n- а\n" > "$h/CHANGELOG.md"
  ROOT="$h" STATE_DIR="$h/s" bash -c "$f; version_write" && [ "$(cat "$h/s/version")" = "1.4.2" ] || exit 3
  grep -q "^version_write$" "$1/install.sh" && grep -q "STATE_DIR/version" "$1/uninstall.sh"' "$RSH" "$ROOT"
check "Quickshell: страница «О системе» есть в окне настроек, читает rice-settings about только при открытии, кнопка копирует отчёт" bash -c 'q="$0/dotfiles/config/quickshell"
  grep -q "SettingsAbout 1.0 SettingsAbout.qml" "$q/qmldir" && grep -q "id: \"about\"" "$q/Settings.qml" && grep -q "SettingsAbout {" "$q/Settings.qml" \
  && grep -q "function loadAbout" "$q/Settings.qml" && grep -q "command: \[st.bin, \"about\"\]" "$q/Settings.qml" && grep -q "\"about\", \"--copy\"" "$q/SettingsAbout.qml"' "$ROOT"
echo "== питание (крышка, гашение экрана) =="
RICE_BIN_F="$D/local/bin/rice"
LIDF="$D/local/bin/rice-lid"
check "rice-settings: питание: значения проверяются, hypridle.conf собирается из минут (без блокировки) и исчезает при «не гасить», dump знает про крышку и ограничение заряда" bash -c 'h="$0/pw"; rm -rf "$h"; mkdir -p "$h/home/.config/fedoraas" "$h/lid/LID0" "$h/psu/BAT0"; echo "state:      open" > "$h/lid/LID0/state"; echo 80 > "$h/psu/BAT0/charge_control_end_threshold"
  r() { HOME="$h/home" RICE_NO_RELOAD=1 RICE_LID_DIR="$h/lid" RICE_POWER_SUPPLY="$h/psu" bash "$1" "${@:2}"; }; c="$h/home/.config/fedoraas/hypridle.conf"
  d=$(r "$1" dump); for x in power_lid=logout power_screen_off=5 power_has_lid=yes power_charge_limit=80; do printf "%s\n" "$d" | grep -qx "$x" || { echo "нет $x"; exit 1; }; done
  r "$1" set power_lid lock && [ "$(r "$1" get power_lid)" = lock ] || exit 2
  r "$1" set power_lid bogus 2>/dev/null && exit 3
  r "$1" set power_screen_off 7 2>/dev/null && exit 4
  r "$1" set power_screen_off 10 || exit 5
  grep -q "timeout = 600" "$c" && grep -q "rice-dpms off" "$c" && grep -q "rice-dpms on" "$c" && grep -q "ignore_dbus_inhibit = false" "$c" || exit 6
  ! grep -v "^#" "$c" | grep -qi "lock" || exit 7
  r "$1" set power_screen_off 0 && [ ! -e "$c" ] || exit 8
  r "$1" reset power && [ "$(r "$1" get power_screen_off)" = 5 ] && [ -f "$c" ] && grep -q "timeout = 300" "$c" || exit 9
  rm -rf "$h/lid" "$h/psu"; d=$(r "$1" dump); printf "%s\n" "$d" | grep -qx "power_has_lid=no" && printf "%s\n" "$d" | grep -qx "power_charge_limit=" || exit 10' "$RSH" "$RS"
check "rice-settings: смена power_lid и power_screen_off перезапускает только свою службу" bash -c 'h="$0/pw2"; rm -rf "$h"; mkdir -p "$h/home/.config/fedoraas" "$h/home/.local/bin"
  printf "#!/bin/sh\necho \"rice \$*\" >> \"%s/calls\"\n" "$h" > "$h/home/.local/bin/rice"; chmod +x "$h/home/.local/bin/rice"
  r() { HOME="$h/home" RICE_BIN="$h/home/.local/bin" bash "$1" "${@:2}"; }
  r "$1" set power_lid lock && grep -qx "rice restart lid" "$h/calls" || exit 1
  : > "$h/calls"; r "$1" set power_screen_off 15 && grep -qx "rice restart idle" "$h/calls" && ! grep -q "lid" "$h/calls" || exit 2
  : > "$h/calls"; r "$1" set sounds_x 1 2>/dev/null; r "$1" set island_cpu 0; [ ! -s "$h/calls" ]' "$RSH" "$RS"
check "rice: служба крышки стартует только если есть датчик и выбор не «решает система», гашение экрана только с hypridle и своим конфигом" bash -c 'h="$0/pw3"; rm -rf "$h"; mkdir -p "$h/home/.local/bin" "$h/home/.config/fedoraas" "$h/lid/LID0" "$h/bin"; echo "state:      open" > "$h/lid/LID0/state"
  printf "#!/bin/sh\necho \"\$*\" >> \"%s/calls\"\n" "$h" > "$h/home/.local/bin/supervise"; chmod +x "$h/home/.local/bin/supervise"
  u() { : > "$h/calls"; HOME="$h/home" XDG_RUNTIME_DIR="$h" RICE_LID_DIR="${LD:-$h/lid}" PATH="$h/bin:$PATH" bash "$1" up "$2" </dev/null; sleep 0.3; }
  u "$1" lid; grep -q "^lid .*rice-lid" "$h/calls" || exit 1
  echo "power_lid=system" > "$h/home/.config/fedoraas/settings.conf"; u "$1" lid; [ ! -s "$h/calls" ] || exit 2
  echo "power_lid=lock" > "$h/home/.config/fedoraas/settings.conf"; LD="$h/нет" u "$1" lid; [ ! -s "$h/calls" ] || exit 3
  u "$1" idle; [ ! -s "$h/calls" ] || exit 4
  printf "#!/bin/sh\n" > "$h/bin/hypridle"; chmod +x "$h/bin/hypridle"; u "$1" idle; [ ! -s "$h/calls" ] || exit 5
  : > "$h/home/.config/fedoraas/hypridle.conf"; u "$1" idle; grep -q "^idle hypridle -c $h/home/.config/fedoraas/hypridle.conf" "$h/calls"' "$RSH" "$RICE_BIN_F"
check "rice-dpms: сначала форма для Lua-конфига, при ошибке прежняя; без аргумента отказ" bash -c 'h="$0/dp"; rm -rf "$h"; mkdir -p "$h/bin"
  printf "#!/bin/sh\necho \"\$*\" >> \"%s/calls\"\nif [ -f \"%s/bad\" ]; then echo \"Invalid dispatcher\"; fi\n" "$h" "$h" > "$h/bin/hyprctl"; chmod +x "$h/bin/hyprctl"
  PATH="$h/bin:$PATH" bash "$1" off && [ "$(wc -l < "$h/calls")" = 1 ] && grep -qF "dispatch hl.dsp.dpms({ action = \"off\" })" "$h/calls" || exit 1
  : > "$h/calls"; touch "$h/bad"; PATH="$h/bin:$PATH" bash "$1" on; grep -qx "dispatch dpms on" "$h/calls" || exit 2
  ! PATH="$h/bin:$PATH" bash "$1" 2>/dev/null' "$RSH" "$D/local/bin/rice-dpms"
check "rice-lid: закрытие крышки: выход (с 3-секундным шансом передумать), с внешним монитором ничего, lock запускает hyprlock" bash -c 'h="$0/lid"; rm -rf "$h"; mkdir -p "$h/bin" "$h/lid/LID0" "$h/home/.config/fedoraas"
  printf "#!/bin/sh\necho \"hyprctl \$*\" >> \"%s/calls\"\nif [ \"\$1\" = monitors ]; then cat \"%s/mon\"; fi\n" "$h" "$h" > "$h/bin/hyprctl"
  printf "#!/bin/sh\necho \"hyprlock\" >> \"%s/calls\"\n" "$h" > "$h/bin/hyprlock"
  printf "#!/bin/sh\necho \"notify \$*\" >> \"%s/calls\"\n" "$h" > "$h/bin/notify-send"; chmod +x "$h/bin/"*
  printf "Monitor eDP-1 (ID 0):\n\t1920x1080@60 at 0x0\n" > "$h/mon"
  lid() { echo "state:      $1" > "$h/lid/LID0/state"; }
  run() { # режим секунд_до_открытия(0: не открывать) 
    : > "$h/calls"; lid open; echo "power_lid=$1" > "$h/home/.config/fedoraas/settings.conf"
    HOME="$h/home" PATH="$h/bin:$PATH" RICE_LID_HELD=1 RICE_LID_DIR="$h/lid" RICE_LID_POLL=0.05 RICE_LID_GRACE=1 bash "$2" >/dev/null 2>&1 & p=$!
    sleep 0.4; lid closed
    if [ "$3" != 0 ]; then sleep "$3"; lid open; fi
    sleep 1.8; kill $p 2>/dev/null; wait $p 2>/dev/null; pkill -f "$h/bin/hyprlock" 2>/dev/null; return 0; }
  run logout "$1" 0; grep -qF "hyprctl dispatch hl.dsp.exit()" "$h/calls" && grep -q "^notify .*выход" "$h/calls" || { cat "$h/calls"; exit 1; }
  run logout "$1" 0.4; ! grep -qF "dispatch hl.dsp.exit()" "$h/calls" || { echo "выход не отменился"; exit 2; }
  printf "Monitor eDP-1 (ID 0):\n\t1920x1080@60 at 0x0\nMonitor HDMI-A-1 (ID 1):\n\t1920x1080@60 at 1920x0\n" > "$h/mon"
  run logout "$1" 0; ! grep -qF "dispatch hl.dsp.exit()" "$h/calls" || { echo "вышел при внешнем мониторе"; exit 3; }
  printf "Monitor eDP-1 (ID 0):\n\t1920x1080@60 at 0x0\n" > "$h/mon"
  run lock "$1" 0; grep -qx "hyprlock" "$h/calls" && ! grep -qF "dispatch hl.dsp.exit()" "$h/calls" || { echo "lock не сработал"; exit 4; }
  run system "$1" 0; ! grep -q "exit()\|^hyprlock" "$h/calls" || exit 5
  : > "$h/calls"; lid closed; HOME="$h/home" PATH="$h/bin:$PATH" RICE_LID_HELD=1 RICE_LID_DIR="$h/lid" RICE_LID_POLL=0.05 bash "$1" >/dev/null 2>&1 & p=$!; sleep 0.8; kill $p 2>/dev/null; wait $p 2>/dev/null; ! grep -q "exit()" "$h/calls"' "$RSH" "$LIDF"
check "rice-lid: держит блокировку logind на крышку (systemd-inhibit --what=handle-lid-switch), без датчика не падает в цикл" bash -c 'grep -q "systemd-inhibit --what=handle-lid-switch" "$0" && grep -q "exec sleep infinity" "$0" && grep -q "hyprshutdown" "$0"' "$LIDF"
check "питание: страница есть в окне настроек и читает только ключи, которые отдаёт rice-settings dump; --with-lock ставит и hypridle; uninstall убирает конфиг" bash -c 'q="$0/dotfiles/config/quickshell"
  grep -q "SettingsPower 1.0 SettingsPower.qml" "$q/qmldir" && grep -q "id: \"power\"" "$q/Settings.qml" && grep -q "SettingsPower {" "$q/Settings.qml" || exit 1
  for k in power_lid power_screen_off power_has_lid power_has_idle power_has_lock power_charge_limit; do grep -q "info.$k" "$q/SettingsPower.qml" && grep -q "\"$k=" "$0/dotfiles/local/bin/rice-settings" || grep -q "echo \"$k=" "$0/dotfiles/local/bin/rice-settings" || { echo "ключ $k"; exit 2; }; done
  grep -q "^LOCKP=\"hyprlock hypridle\"" "$0/install.sh" && grep -q "fedoraas/hypridle.conf" "$0/uninstall.sh"' "$ROOT"
echo "== саундпад (sounds, панель CTRL+/) =="
SND="$D/local/bin/sounds"
QSD="$D/config/quickshell"
check "sounds: список — звуки из папки и подпапок, чужие форматы и имена с табуляцией пропускаются, первая строка про папку" bash -c 'h="$0/snd"; rm -rf "$h"; mkdir -p "$h/home/Sounds/мемы" "$h/bin"; s="$h/home/Sounds"
  touch "$s/airhorn.mp3" "$s/Boom.WAV" "$s/notes.txt" "$s/мемы/vine boom.ogg" "$s/мемы/a.flac" "$s/$(printf "bad\tname").mp3"
  printf "#!/bin/sh\nexit 0\n" > "$h/bin/pwsp"; chmod +x "$h/bin/pwsp"
  o=$(HOME="$h/home" RICE_PWSP_CLI="$h/bin/pwsp" bash "$1" list) || exit 1
  [ "$(printf "%s\n" "$o" | head -n1)" = "$(printf "dir\t%s\tok" "$s")" ] || exit 2
  want=$(printf "\tairhorn\t%s/airhorn.mp3\t\t100\n\tBoom\t%s/Boom.WAV\t\t100\nмемы\ta\t%s/мемы/a.flac\t\t100\nмемы\tvine boom\t%s/мемы/vine boom.ogg\t\t100" "$s" "$s" "$s" "$s")
  [ "$(printf "%s\n" "$o" | tail -n +2)" = "$want" ] || { printf "%s\n" "$o"; exit 3; }' "$RSH" "$SND"
check "sounds: play по имени и по пути, чужие файлы не играет, overlap добавляет --concurrent, stop; без PWSP честная ошибка" bash -c 'h="$0/snd2"; rm -rf "$h"; mkdir -p "$h/home/Sounds" "$h/bin" "$h/home/.config/fedoraas"; s="$h/home/Sounds"; touch "$s/airhorn.mp3" "$s/Boom.WAV"
  printf "#!/bin/sh\necho \"\$@\" >> \"%s/calls\"\nexit 0\n" "$h" > "$h/bin/pwsp"; chmod +x "$h/bin/pwsp"
  p() { HOME="$h/home" RICE_PWSP_CLI="$h/bin/pwsp" bash "$1" "${@:2}"; }
  p "$1" play AIRHORN && grep -qx "action play $s/airhorn.mp3" "$h/calls" || exit 1
  p "$1" play "$s/Boom.WAV" && grep -qx "action play $s/Boom.WAV" "$h/calls" || exit 2
  ! p "$1" play /etc/passwd 2>/dev/null || exit 3
  ! p "$1" play nonexistent 2>/dev/null || exit 4
  echo "sounds_overlap=1" > "$h/home/.config/fedoraas/settings.conf"; p "$1" play airhorn && grep -qx "action play --concurrent $s/airhorn.mp3" "$h/calls" || exit 5
  p "$1" stop && grep -qx "action stop" "$h/calls" || exit 6
  e=$(HOME="$h/home" RICE_PWSP_CLI="$h/нет-такого" bash "$1" play airhorn 2>&1) && exit 7
  printf "%s\n" "$e" | grep -q "PWSP не установлен" || exit 8
  [ "$(HOME="$h/home" RICE_PWSP_CLI="$h/нет-такого" bash "$1" status)" = no-pwsp ] || exit 9
  [ "$(p "$1" status)" = ok ] || exit 10' "$RSH" "$SND"
check "sounds: папка из настроек (~ раскрывается), по умолчанию ~/Sounds, пустая папка создаётся" bash -c 'h="$0/snd3"; rm -rf "$h"; mkdir -p "$h/home/.config/fedoraas"
  d() { HOME="$h/home" bash "$1" dir; }
  [ "$(d "$1")" = "$h/home/Sounds" ] || exit 1
  echo "sounds_dir=~/Мемы" > "$h/home/.config/fedoraas/settings.conf"; [ "$(d "$1")" = "$h/home/Мемы" ] || exit 2
  echo "sounds_dir=/srv/zvuki" > "$h/home/.config/fedoraas/settings.conf"; [ "$(d "$1")" = /srv/zvuki ] || exit 3
  rm -f "$h/home/.config/fedoraas/settings.conf"; HOME="$h/home" RICE_PWSP_CLI="$h/нет" bash "$1" list >/dev/null; [ -d "$h/home/Sounds" ]' "$RSH" "$SND"
check "rice-settings: сочетания саундпада: проверка формата, занятые райсом отклоняются (в том числе «SUPER + /  или  F1»), панель и стоп не на одном" bash -c 'h="$0/sb"; rm -rf "$h"; mkdir -p "$h/home/.config/quickshell"; cp "$2" "$h/home/.config/quickshell/keybinds.json"
  r() { HOME="$h/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }
  r "$1" set sounds_bind "CTRL + ALT + code:61" 2>/dev/null || exit 1
  r "$1" set sounds_bind "SUPER + G" 2>/dev/null && exit 2
  r "$1" set sounds_bind "SUPER + slash" 2>/dev/null && exit 3
  r "$1" set sounds_bind F1 2>/dev/null && exit 4
  r "$1" set sounds_bind F9 2>/dev/null || exit 5
  r "$1" set sounds_bind "x" 2>/dev/null && exit 6
  r "$1" set sounds_bind "CTRL + ;;" 2>/dev/null && exit 7
  r "$1" set sounds_bind "" 2>/dev/null && exit 8
  r "$1" set sounds_stop_bind F9 2>/dev/null && exit 9
  r "$1" set sounds_stop_bind "ALT + backslash" 2>/dev/null || exit 10
  r "$1" set sounds_stop_bind "" 2>/dev/null || exit 11
  r "$1" set sounds_bind "CTRL + slash" 2>/dev/null || exit 12' "$RSH" "$RS" "$QSD/keybinds.json"
check "rice-settings: настройки саундпада: папка проверяется, dump отдаёт умолчания, settings.lua снимает прежний бинд и ставит свой, reset sounds возвращает" bash -c 'h="$0/sc"; rm -rf "$h"; mkdir -p "$h/home/.config/quickshell"; cp "$2" "$h/home/.config/quickshell/keybinds.json"
  r() { HOME="$h/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }; l="$h/home/.config/hypr/settings.lua"
  d=$(r "$1" dump); for x in "sounds_dir=~/Sounds" "sounds_bind=CTRL + slash" "sounds_stop_bind=" "sounds_close=1" "sounds_overlap=0"; do printf "%s\n" "$d" | grep -qxF "$x" || { echo "нет $x"; exit 1; }; done
  r "$1" set sounds_dir relative 2>/dev/null && exit 2
  r "$1" set sounds_dir "~/Мемы" || exit 3
  r "$1" set sounds_close 2 2>/dev/null && exit 4
  r "$1" set sounds_bind "SUPER + SHIFT + F9" && r "$1" set sounds_stop_bind "ALT + backslash" || exit 5
  r "$1" apply --no-reload; grep -qF "hl.unbind(\"CTRL + slash\"); hl.bind(\"SUPER + SHIFT + F9\", hl.dsp.exec_cmd(\"quickshell ipc call soundpad toggle\"))" "$l" || exit 6
  grep -qF "hl.bind(\"ALT + backslash\"" "$l" && grep -q "sounds stop" "$l" || exit 7
  r "$1" reset sounds; r "$1" apply --no-reload; ! grep -q "soundpad\|sounds stop" "$l" || exit 8
  [ "$(r "$1" get sounds_dir)" = "~/Sounds" ]' "$RSH" "$RS" "$QSD/keybinds.json"
check "саундпад: бинд по умолчанию в monochrome.lua совпадает с SOUND_BIND в rice-settings, есть блюр слоя и запись в шпаргалке" bash -c 'q="$0/dotfiles/config"
  b=$(sed -n "s/^SOUND_BIND=\"\(.*\)\"/\1/p" "$0/dotfiles/local/bin/rice-settings"); [ -n "$b" ] || exit 1
  grep -qF "hl.bind(\"$b\", hl.dsp.exec_cmd(\"quickshell ipc call soundpad toggle\"))" "$q/hypr/monochrome.lua" || exit 2
  grep -q "namespace = \"soundpad\"" "$q/hypr/monochrome.lua" || exit 3
  grep -q "\"keys\": \"CTRL + /\", \"desc\": \"саундпад" "$q/quickshell/keybinds.json"' "$ROOT"
check "саундпад: панель и страница «Звуки» подключены (IPC, shell.qml, qmldir, окно настроек), панель читает список только у sounds" bash -c 'q="$0/dotfiles/config/quickshell"
  grep -q "target: \"soundpad\"" "$q/SoundPad.qml" && grep -q "^  SoundPad { }" "$q/shell.qml" && grep -q "SoundPad 1.0 SoundPad.qml" "$q/qmldir" && grep -q "SettingsSounds 1.0 SettingsSounds.qml" "$q/qmldir" \
  && grep -q "SettingsSounds {" "$q/Settings.qml" && grep -q "id: \"sounds\"" "$q/Settings.qml" \
  && grep -q "\"/.local/bin/sounds\"" "$q/SoundPad.qml" && grep -q "WlrLayershell.namespace: \"soundpad\"" "$q/SoundPad.qml" \
  && ! grep -q "pwsp-cli" "$q/SoundPad.qml" "$q/SettingsSounds.qml"' "$ROOT"
check "установщик: --extras soundpad принимается, поставит PWSP из COPR только по явному выбору, README и справка знают" bash -c 'grep -q "soundpad_setup() {" "$0/install.sh" && grep -q "extra_wanted soundpad" "$0/install.sh" && grep -q "|soundpad|" "$0/install.sh" && grep -q "arabianq/pwsp" "$0/install.sh" && grep -q "soundpad" "$ALLDOCS" \
  && bash "$0/install.sh" --extras soundpad --help >/dev/null 2>&1; bash "$0/install.sh" --extras nonsense 2>&1 | grep -q "soundpad"' "$ROOT"
# заглушки PWSP, pactl и уведомлений для тестов саундпада: пишут вызовы в $LOG, поведение задают PW_CAPS (new|old) и PW_INPUT
SNS="$RSH/snd-stubs"; mkdir -p "$SNS"
cat > "$SNS/pwsp-cli" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$LOG"
case "$1 $2" in
  "action ping") exit 0 ;;
  "action play") [ "$3" = --help ] && { [ "${PW_CAPS:-new}" = new ] && echo "Usage: play [--volume <V>] [--concurrent] <file>" || echo "Usage: play [--concurrent] <file>"; exit 0; } ;;
  "set --help") [ "${PW_CAPS:-new}" = new ] && echo "monitoring-volume mic-volume input" || echo "volume input"; exit 0 ;;
  "get input") echo "${PW_INPUT:-}"; exit 0 ;;
esac
exit 0
STUB
cat > "$SNS/pactl" <<'STUB'
#!/usr/bin/env bash
echo "pactl $*" >> "$LOG"
case "$1" in
  get-default-source) cat "$ST/def" ;;
  list) printf '1\talsa_input.pci-mic\tPipeWire\ts32le\tRUNNING\n3\talsa_output.x.monitor\tPipeWire\ts32le\tIDLE\n'; [ -z "${NO_VMIC:-}" ] && printf '2\tpwsp-virtual-mic\tPipeWire\ts32le\tIDLE\n' ;;
  set-default-source) echo "$2" > "$ST/def" ;;
esac
STUB
printf '#!/bin/sh\necho "notify $*" >> "$LOG"\n' > "$SNS/notify-send"
chmod +x "$SNS/pwsp-cli" "$SNS/pactl" "$SNS/notify-send"
check "sounds: список отдаёт бинд и громкость звука из настроек (ключи «имя» и «группа/имя»)" bash -c 'STUBS="$2"; h="$0/sn1"; rm -rf "$h"; mkdir -p "$h/home/Sounds/мемы" "$h/home/.config/fedoraas" "$h/st"; s="$h/home/Sounds"; touch "$s/airhorn.mp3" "$s/мемы/vine boom.ogg"
  printf "snd_bind.airhorn=CTRL + ALT + 1\nsnd_vol.мемы/vine boom=50\nsnd_vol.airhorn=120\n" > "$h/home/.config/fedoraas/settings.conf"
  o=$(HOME="$h/home" RICE_PWSP_CLI="$STUBS/pwsp-cli" bash "$1" list | tail -n +2)
  printf "%s\n" "$o" | grep -qx "$(printf "\tairhorn\t%s/airhorn.mp3\tCTRL + ALT + 1\t120" "$s")" || { printf "%s\n" "$o"; exit 1; }
  printf "%s\n" "$o" | grep -qx "$(printf "мемы\tvine boom\t%s/мемы/vine boom.ogg\t\t50" "$s")" || { printf "%s\n" "$o"; exit 2; }' "$RSH" "$SND" "$SNS"
check "sounds play: громкость звука идёт как --volume только если она не 100 и PWSP это умеет; «группа/имя» находит звук" bash -c 'STUBS="$2"; h="$0/sn2"; rm -rf "$h"; mkdir -p "$h/home/Sounds/мемы" "$h/home/.config/fedoraas" "$h/st" "$h/run"; s="$h/home/Sounds"; touch "$s/airhorn.mp3" "$s/мемы/vine boom.ogg"
  c="$h/home/.config/fedoraas/settings.conf"; export LOG="$h/log" ST="$h/st" XDG_RUNTIME_DIR="$h/run"
  p() { HOME="$h/home" RICE_PWSP_CLI="$STUBS/pwsp-cli" bash "$1" "${@:2}"; }
  : > "$LOG"; p "$1" play airhorn && grep -qx "action play $s/airhorn.mp3" "$LOG" && ! grep -q -- "--volume" "$LOG" || exit 1
  printf "snd_vol.airhorn=50\nsnd_vol.мемы/vine boom=150\n" > "$c"
  : > "$LOG"; p "$1" play airhorn && grep -qx "action play --volume 0.50 $s/airhorn.mp3" "$LOG" || { cat "$LOG"; exit 2; }
  : > "$LOG"; p "$1" play "мемы/vine boom" && grep -qx "action play --volume 1.50 $s/мемы/vine boom.ogg" "$LOG" || { cat "$LOG"; exit 3; }
  : > "$LOG"; p "$1" play "$s/airhorn.mp3" && grep -qx "action play --volume 0.50 $s/airhorn.mp3" "$LOG" || exit 4
  printf "sounds_overlap=1\nsnd_vol.airhorn=50\n" > "$c"; : > "$LOG"; p "$1" play airhorn && grep -qx "action play --concurrent --volume 0.50 $s/airhorn.mp3" "$LOG" || { cat "$LOG"; exit 5 ; }
  rm -f "$h/run/"*; : > "$LOG"; PW_CAPS=old p "$1" play airhorn && grep -qx "action play --concurrent $s/airhorn.mp3" "$LOG" && ! grep -q -- "--volume" "$LOG" || { cat "$LOG"; exit 6; }
  [ "$(rm -f "$h/run/"*; PW_CAPS=old p "$1" caps)" = "volume=no monitor=no" ] && [ "$(rm -f "$h/run/"*; p "$1" caps)" = "volume=yes monitor=yes" ]' "$RSH" "$SND" "$SNS"
check "sounds play: имя звука, совпавшее с файлом в текущей папке, ищется как имя звука; путь вне папки звуков отвергается" bash -c 'STUBS="$2"; h="$0/sn2b"; rm -rf "$h"; mkdir -p "$h/home/Sounds" "$h/home/.config/fedoraas" "$h/st" "$h/run"; s="$h/home/Sounds"; touch "$s/airhorn.mp3" "$h/home/airhorn" "$h/home/out.mp3"
  export LOG="$h/log" ST="$h/st" XDG_RUNTIME_DIR="$h/run"; cd "$h/home" || exit 9
  p() { HOME="$h/home" RICE_PWSP_CLI="$STUBS/pwsp-cli" bash "$1" "${@:2}"; }
  : > "$LOG"; p "$1" play airhorn && grep -qx "action play $s/airhorn.mp3" "$LOG" || { cat "$LOG"; exit 1; }
  : > "$LOG"; ! p "$1" play "$h/home/out.mp3" 2>/dev/null && ! grep -q "out.mp3" "$LOG" || exit 2
  : > "$LOG"; ! p "$1" play "out" 2>/dev/null || exit 3' "$RSH" "$SND" "$SNS"
check "sounds play: «слышать себя» (0, 30, 100) ставится перед каждым звуком и по умолчанию 0; старому PWSP его не посылаем" bash -c 'STUBS="$2"; h="$0/sn3"; rm -rf "$h"; mkdir -p "$h/home/Sounds" "$h/home/.config/fedoraas" "$h/st" "$h/run"; touch "$h/home/Sounds/a.mp3"
  c="$h/home/.config/fedoraas/settings.conf"; export LOG="$h/log" ST="$h/st" XDG_RUNTIME_DIR="$h/run"
  p() { HOME="$h/home" RICE_PWSP_CLI="$STUBS/pwsp-cli" bash "$1" "${@:2}"; }
  : > "$LOG"; p "$1" play a; grep -qx "set monitoring-volume 0" "$LOG" || exit 1
  [ "$(grep -n "monitoring-volume\|action play /" "$LOG" | head -n2 | cut -d: -f2 | head -n1 | cut -c1-3)" = "set" ] || exit 2
  echo "sounds_hear=30" > "$c"; : > "$LOG"; p "$1" play a; grep -qx "set monitoring-volume 0.3" "$LOG" || exit 3
  echo "sounds_hear=100" > "$c"; : > "$LOG"; p "$1" play a; grep -qx "set monitoring-volume 1.0" "$LOG" || exit 4
  : > "$LOG"; p "$1" monitor; grep -qx "set monitoring-volume 1.0" "$LOG" || exit 5
  rm -f "$h/run/"*; : > "$LOG"; PW_CAPS=old p "$1" play a; ! grep -q "monitoring-volume" "$LOG" && grep -q "action play" "$LOG"' "$RSH" "$SND" "$SNS"
check "sounds bind: ошибка (нет звука) уходит уведомлением, успешный звук играет молча" bash -c 'STUBS="$2"; h="$0/sn4"; rm -rf "$h"; mkdir -p "$h/home/Sounds" "$h/st" "$h/run"; touch "$h/home/Sounds/a.mp3"
  export LOG="$h/log" ST="$h/st" XDG_RUNTIME_DIR="$h/run"
  b() { HOME="$h/home" PATH="$STUBS:$PATH" RICE_PWSP_CLI="$STUBS/pwsp-cli" bash "$1" bind "$2"; }
  : > "$LOG"; b "$1" a && grep -q "action play" "$LOG" && ! grep -q "^notify" "$LOG" || exit 1
  : > "$LOG"; ! b "$1" нету 2>/dev/null || exit 2
  grep -q "^notify .*нет звука" "$LOG"' "$RSH" "$SND" "$SNS"
check "sounds mic: on делает виртуальный микрофон основным и запоминает настоящий, off возвращает; вход PWSP задаётся только если он пуст" bash -c 'STUBS="$2"; h="$0/sn5"; rm -rf "$h"; mkdir -p "$h/home" "$h/st" "$h/run" "$h/state"
  export LOG="$h/log" ST="$h/st" XDG_RUNTIME_DIR="$h/run" RICE_SOUNDS_STATE="$h/state"; echo alsa_input.pci-mic > "$h/st/def"
  m() { HOME="$h/home" RICE_SOUNDS_WAIT=2 RICE_PWSP_CLI="$STUBS/pwsp-cli" RICE_PACTL="$STUBS/pactl" bash "$1" mic "$2"; }
  [ "$(m "$1" status)" = real ] || exit 1
  : > "$LOG"; m "$1" on; [ "$(cat "$h/st/def")" = pwsp-virtual-mic ] && [ "$(m "$1" status)" = virtual ] && [ "$(cat "$h/state/sounds-real-source")" = alsa_input.pci-mic ] || exit 2
  grep -qx "set input alsa_input.pci-mic" "$LOG" || { cat "$LOG"; exit 3; }
  : > "$LOG"; PW_INPUT="alsa_input.usb-headset" m "$1" on; ! grep -q "set input" "$LOG" || exit 4
  m "$1" on; [ "$(cat "$h/state/sounds-real-source")" = alsa_input.pci-mic ] || exit 5
  m "$1" off; [ "$(cat "$h/st/def")" = alsa_input.pci-mic ] || exit 6
  m "$1" off && [ "$(cat "$h/st/def")" = alsa_input.pci-mic ] || exit 7
  [ "$(NO_VMIC=1 m "$1" status)" = no-source ] || exit 8
  ! NO_VMIC=1 m "$1" on 2>/dev/null || exit 9
  [ "$(cat "$h/st/def")" = alsa_input.pci-mic ]' "$RSH" "$SND" "$SNS"
check "sounds mic: auto при входе ничего не ломает: без PWSP и при sounds_mic=0 молчит и не трогает микрофон, apply следует настройке" bash -c 'STUBS="$2"; h="$0/sn6"; rm -rf "$h"; mkdir -p "$h/home/.config/fedoraas" "$h/st" "$h/run" "$h/state"
  export LOG="$h/log" ST="$h/st" XDG_RUNTIME_DIR="$h/run" RICE_SOUNDS_STATE="$h/state"; echo alsa_input.pci-mic > "$h/st/def"
  m() { HOME="$h/home" RICE_SOUNDS_WAIT=2 RICE_PWSP_CLI="${CLI:-$STUBS/pwsp-cli}" RICE_PACTL="$STUBS/pactl" bash "$1" mic "$2"; }
  CLI="$h/нет" m "$1" auto; [ $? -eq 0 ] && [ "$(cat "$h/st/def")" = alsa_input.pci-mic ] || exit 1
  echo "sounds_mic=0" > "$h/home/.config/fedoraas/settings.conf"; m "$1" auto; [ $? -eq 0 ] && [ "$(cat "$h/st/def")" = alsa_input.pci-mic ] || exit 2
  echo "sounds_mic=1" > "$h/home/.config/fedoraas/settings.conf"; m "$1" auto; [ "$(cat "$h/st/def")" = pwsp-virtual-mic ] || exit 3
  echo "sounds_mic=0" > "$h/home/.config/fedoraas/settings.conf"; m "$1" apply; [ "$(cat "$h/st/def")" = alsa_input.pci-mic ] || exit 4
  echo "sounds_mic=1" > "$h/home/.config/fedoraas/settings.conf"; NO_VMIC=1 m "$1" auto; [ $? -eq 0 ]' "$RSH" "$SND" "$SNS"
check "rice-settings: snd_bind.* — сочетание на звук: формат, занятость (райсом, панелью, «стоп», другим звуком), цифровой блок без модификатора, F1–F12; плохие имена отвергаются" bash -c 'h="$0/sb2"; rm -rf "$h"; mkdir -p "$h/home/.config/fedoraas" "$h/home/.config/quickshell"
  printf "[ {\"keys\": \"SUPER + Return\", \"desc\": \"терминал\"} ]\n" > "$h/home/.config/quickshell/keybinds.json"
  r() { HOME="$h/home" RICE_NO_RELOAD=1 RICE_KEYBINDS="$h/home/.config/quickshell/keybinds.json" bash "$1" "${@:2}"; }
  r "$1" set snd_bind.airhorn "CTRL + ALT + 1" && [ "$(r "$1" get snd_bind.airhorn)" = "CTRL + ALT + 1" ] || exit 1
  ! r "$1" set snd_bind.boom "CTRL + ALT + 1" 2>/dev/null || exit 2
  ! r "$1" set snd_bind.boom "CTRL + slash" 2>/dev/null || exit 3
  r "$1" set sounds_stop_bind "CTRL + ALT + 9" && ! r "$1" set snd_bind.boom "CTRL + ALT + 9" 2>/dev/null || exit 4
  ! r "$1" set sounds_bind "CTRL + ALT + 1" 2>/dev/null || exit 5
  ! r "$1" set snd_bind.boom "SUPER + Return" 2>/dev/null || exit 6
  r "$1" set snd_bind.boom code:87 && r "$1" set snd_bind.мемы/вау F9 || exit 7
  ! r "$1" set snd_bind.x code:30 2>/dev/null || exit 8
  ! r "$1" set snd_bind.x "F13" 2>/dev/null || exit 9
  ! r "$1" set snd_bind.x "A" 2>/dev/null || exit 10
  for bad in "a'"'"'b" "a\"b" "a\\b" "a=b" "a|b" "/a" "a/" ""; do ! r "$1" set "snd_bind.$bad" "CTRL + ALT + 5" 2>/dev/null || { echo "принят $bad"; exit 11; }; done
  r "$1" set snd_bind.airhorn "CTRL + ALT + 1" && r "$1" unset snd_bind.airhorn && [ -z "$(r "$1" get snd_bind.airhorn)" ] && r "$1" set snd_bind.boom2 "CTRL + ALT + 1"' "$RSH" "$RS"
check "rice-settings: snd_vol.* 5–200 %, ведущие нули не страшны, sounds_hear 0/30/100, sounds_mic 0/1, по умолчанию 100/0/1, всё это в dump; reset sounds убирает snd_*" bash -c 'h="$0/sb3"; rm -rf "$h"; mkdir -p "$h/home/.config/fedoraas"
  r() { HOME="$h/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }
  [ "$(r "$1" get snd_vol.airhorn)" = 100 ] && [ "$(r "$1" get sounds_hear)" = 0 ] && [ "$(r "$1" get sounds_mic)" = 1 ] || exit 1
  r "$1" set snd_vol.airhorn 050 && [ "$(r "$1" get snd_vol.airhorn)" = 50 ] || exit 2
  r "$1" set snd_vol.мемы/вау 200 && r "$1" set snd_vol.airhorn 5 || exit 3
  for bad in 4 201 abc -10 "" 1.5; do ! r "$1" set snd_vol.airhorn "$bad" 2>/dev/null || { echo "принято $bad"; exit 4; }; done
  ! r "$1" set "snd_vol.a=b" 50 2>/dev/null || exit 5
  r "$1" set sounds_hear 30 && r "$1" set sounds_hear 100 && r "$1" set sounds_hear 0 || exit 6
  ! r "$1" set sounds_hear 50 2>/dev/null || exit 7
  r "$1" set sounds_mic 0 && [ "$(r "$1" dump | grep "^sounds_mic=")" = sounds_mic=0 ] && r "$1" dump | grep -qx "sounds_hear=0" || exit 8
  r "$1" set snd_bind.airhorn "CTRL + ALT + 1"; r "$1" reset sounds; ! grep -q "^snd_\|^sounds_" "$h/home/.config/fedoraas/settings.conf"' "$RSH" "$RS"
check "rice-settings: бинды звуков попадают в settings.lua командой sounds bind с именем в одинарных кавычках, без биндов строк нет" bash -c 'h="$0/sb4"; rm -rf "$h"; mkdir -p "$h/home/.config/fedoraas" "$h/hypr"
  r() { HOME="$h/home" RICE_HYPR_DIR="$h/hypr" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }
  r "$1" apply --no-reload; ! grep -q "sounds bind" "$h/hypr/settings.lua" || exit 1
  r "$1" set snd_bind.airhorn "CTRL + ALT + 1" && r "$1" set snd_bind."мемы/vine boom" code:87 || exit 2
  grep -qF "hl.bind(\"CTRL + ALT + 1\", hl.dsp.exec_cmd(\"\$HOME/.local/bin/sounds bind '"'"'airhorn'"'"'\"))" "$h/hypr/settings.lua" || { cat "$h/hypr/settings.lua"; exit 3; }
  grep -qF "hl.bind(\"code:87\", hl.dsp.exec_cmd(\"\$HOME/.local/bin/sounds bind '"'"'мемы/vine boom'"'"'\"))" "$h/hypr/settings.lua" || exit 4
  r "$1" unset snd_bind.airhorn; ! grep -q "airhorn" "$h/hypr/settings.lua"' "$RSH" "$RS"
check "rice-settings: смена sounds_hear и sounds_mic запускает sounds в фоне, смена бинда звука только пересобирает Lua" bash -c 'h="$0/sb5"; rm -rf "$h"; mkdir -p "$h/home/.config/fedoraas" "$h/bin" "$h/hypr"
  printf "#!/bin/sh\necho \"sounds \$*\" >> \"%s/calls\"\n" "$h" > "$h/bin/sounds"; chmod +x "$h/bin/sounds"
  r() { HOME="$h/home" RICE_BIN="$h/bin" RICE_HYPR_DIR="$h/hypr" bash "$1" "${@:2}"; }
  w() { for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do grep -qx "$1" "$h/calls" 2>/dev/null && return 0; sleep 0.1; done; return 1; }
  r "$1" set sounds_hear 30; w "sounds monitor" || exit 1
  r "$1" set sounds_mic 0; w "sounds mic apply" || exit 2
  : > "$h/calls"; r "$1" set snd_bind.a "CTRL + ALT + 3"; r "$1" set snd_vol.a 80; sleep 0.5; [ ! -s "$h/calls" ]' "$RSH" "$RS"
check "rice: при входе sounds mic auto запускается только если есть sounds и pwsp-cli, а в списке служб «mic» остановке не мешает" bash -c 'h="$0/sb6"; rm -rf "$h"; mkdir -p "$h/home/.local/bin" "$h/bin"
  printf "#!/bin/sh\necho \"sounds \$*\" >> \"%s/calls\"\n" "$h" > "$h/home/.local/bin/sounds"; chmod +x "$h/home/.local/bin/sounds"
  u() { : > "$h/calls"; HOME="$h/home" XDG_RUNTIME_DIR="$h" PATH="$h/bin:$PATH" bash "$1" up mic </dev/null; sleep 0.3; }
  u "$1"; [ ! -s "$h/calls" ] || exit 1
  printf "#!/bin/sh\n" > "$h/bin/pwsp-cli"; chmod +x "$h/bin/pwsp-cli"; u "$1"; grep -qx "sounds mic auto" "$h/calls" || exit 2
  rm "$h/home/.local/bin/sounds"; u "$1"; [ ! -s "$h/calls" ] || exit 3
  grep -Eq "^ALL=.* mic[ \"]" "$1" && HOME="$h/home" XDG_RUNTIME_DIR="$h" bash "$1" stop mic' "$RSH" "$RICE_BIN_F"
check "Quickshell: страница «Звуки» читает sounds list/mic status/caps, пишет snd_bind.*/snd_vol.*/sounds_hear/sounds_mic; на плитках панели виден бинд" bash -c 'q="$0/dotfiles/config/quickshell"
  for w in "\"list\"" "\"mic\", \"status\"" "\"caps\"" "snd_bind\." "snd_vol\." "sounds_hear" "sounds_mic" "KeypadModifier" "nativeScanCode"; do grep -q -- "$w" "$q/SettingsSounds.qml" || { echo "нет $w"; exit 1; }; done
  grep -q "shortBind" "$q/SoundPad.qml" && grep -q "bind: f\[3\]" "$q/SoundPad.qml"' "$ROOT"
echo "== сеть и Bluetooth (rice-net), ночной режим =="
RN="$D/local/bin/rice-net"
NS=$(mktemp -d)
cat > "$NS/nmcli" <<'STUB'
#!/bin/bash
echo "$*" >> "$NLOG"
[ -n "${NM_FAIL:-}" ] && exit 1
case "$*" in
  "-t -e no -f UUID connection show --active") echo "11111111-1111-1111-1111-111111111111" ;;
  "-t -e no -f UUID,TYPE,AUTOCONNECT,NAME connection show")
    echo "11111111-1111-1111-1111-111111111111:802-11-wireless:yes:Дом"
    echo "22222222-2222-2222-2222-222222222222:802-11-wireless:no:Кафе: у метро"
    echo "33333333-3333-3333-3333-333333333333:802-3-ethernet:yes:Wired" ;;
  "-g 802-11-wireless.ssid connection show uuid 11111111-1111-1111-1111-111111111111") echo HomeNet ;;
esac
exit 0
STUB
chmod +x "$NS/nmcli"
check "rice-net wifi list: сохранённые сети (SSID вместо имени профиля, двоеточие в имени, автоподключение, активная), проводные не попадают" bash -c 'o=$(NLOG="$0/n.log" PATH="$0:$PATH" bash "$1" wifi list)
  [ "$o" = "$(printf "11111111-1111-1111-1111-111111111111|yes|yes|HomeNet\n22222222-2222-2222-2222-222222222222|no|no|Кафе: у метро")" ] || { printf "%s\n" "$o"; exit 1; }' "$NS" "$RN"
check "rice-net wifi forget/auto: правильные команды nmcli, кривой uuid и on/off отвергаются, ошибка nmcli не маскируется" bash -c 'u=11111111-1111-1111-1111-111111111111; r() { NLOG="$0/n.log" PATH="$0:$PATH" bash "$1" "${@:2}"; }
  : > "$0/n.log"; r "$1" wifi forget $u && grep -qx "connection delete uuid $u" "$0/n.log" || exit 1
  r "$1" wifi auto $u off && grep -qx "connection modify uuid $u connection.autoconnect no" "$0/n.log" || exit 2
  r "$1" wifi auto $u on && grep -qx "connection modify uuid $u connection.autoconnect yes" "$0/n.log" || exit 3
  ! r "$1" wifi forget "1; rm -rf /" 2>/dev/null || exit 4
  ! r "$1" wifi auto $u maybe 2>/dev/null || exit 5
  ! NM_FAIL=1 r "$1" wifi forget $u 2>/dev/null || exit 6' "$NS" "$RN"
cat > "$NS/bluetoothctl" <<'STUB'
#!/bin/bash
echo "bluetoothctl $*" >> "$NLOG"
[ -n "${BT_FAIL:-}" ] && exit 1
exit 0
STUB
cat > "$NS/busctl" <<'STUB'
#!/bin/bash
echo "busctl $*" >> "$NLOG"
case "$*" in
  *"tree org.bluez --list"*) printf '/org\n/org/bluez/hci0\n/org/bluez/hci0/dev_AA_BB_CC_DD_EE_01\n/org/bluez/hci1/dev_11_22_33_44_55_66\n' ;;
esac
exit 0
STUB
chmod +x "$NS/bluetoothctl" "$NS/busctl"
check "rice-net bt: connect, disconnect, forget, trust/untrust, power; MAC приводится к верхнему регистру, мусор отвергается" bash -c 'r() { NLOG="$0/n.log" PATH="$0:$PATH" bash "$1" "${@:2}"; }; : > "$0/n.log"
  r "$1" bt connect aa:bb:cc:dd:ee:01 && grep -qx "bluetoothctl connect AA:BB:CC:DD:EE:01" "$0/n.log" || exit 1
  r "$1" bt disconnect AA:BB:CC:DD:EE:01 && grep -qx "bluetoothctl disconnect AA:BB:CC:DD:EE:01" "$0/n.log" || exit 2
  r "$1" bt forget AA:BB:CC:DD:EE:01 && grep -qx "bluetoothctl remove AA:BB:CC:DD:EE:01" "$0/n.log" || exit 3
  r "$1" bt trust AA:BB:CC:DD:EE:01 on && grep -qx "bluetoothctl trust AA:BB:CC:DD:EE:01" "$0/n.log" || exit 4
  r "$1" bt trust AA:BB:CC:DD:EE:01 off && grep -qx "bluetoothctl untrust AA:BB:CC:DD:EE:01" "$0/n.log" || exit 5
  r "$1" bt power off && grep -qx "bluetoothctl power off" "$0/n.log" || exit 6
  ! r "$1" bt forget "AA:BB; reboot" 2>/dev/null || exit 7
  ! r "$1" bt trust AA:BB:CC:DD:EE:01 maybe 2>/dev/null || exit 8
  ! r "$1" bt power sideways 2>/dev/null || exit 9
  ! BT_FAIL=1 r "$1" bt forget AA:BB:CC:DD:EE:01 2>/dev/null' "$NS" "$RN"
check "rice-net bt rename: имя уходит в свойство Alias найденного устройства (адаптер любой), пустое имя разрешено, длинное и с управляющими символами нет, чужого устройства нет" bash -c 'r() { NLOG="$0/n.log" PATH="$0:$PATH" bash "$1" "${@:2}"; }; : > "$0/n.log"
  r "$1" bt rename AA:BB:CC:DD:EE:01 "Мои уши 2" && grep -qxF "busctl --system set-property org.bluez /org/bluez/hci0/dev_AA_BB_CC_DD_EE_01 org.bluez.Device1 Alias s Мои уши 2" "$0/n.log" || { cat "$0/n.log"; exit 1; }
  r "$1" bt rename 11:22:33:44:55:66 "x" && grep -q "/org/bluez/hci1/dev_11_22_33_44_55_66 org.bluez.Device1 Alias s x" "$0/n.log" || exit 2
  r "$1" bt rename AA:BB:CC:DD:EE:01 "" && grep -q "Alias s $" "$0/n.log" || exit 3
  ! r "$1" bt rename AA:BB:CC:DD:EE:01 "$(printf "a%.0s" $(seq 1 65))" 2>/dev/null || exit 4
  ! r "$1" bt rename AA:BB:CC:DD:EE:01 "$(printf "a\tb")" 2>/dev/null || exit 5
  ! r "$1" bt rename 99:99:99:99:99:99 "x" 2>/dev/null' "$NS" "$RN"
rm -rf "$NS"
NL="$D/local/bin/nightlight"
check "nightlight: on запускает gammastep -O К (по умолчанию 3500), status показывает температуру, новый on заменяет старый, off гасит процесс" bash -c 'h="$0/nl"; rm -rf "$h"; mkdir -p "$h/run"; printf "#!/bin/bash\nsleep 60\n" > "$h/fakegammastep"; chmod +x "$h/fakegammastep"
  n() { XDG_RUNTIME_DIR="$h/run" RICE_GAMMASTEP="$h/fakegammastep" bash "$1" "${@:2}"; }
  [ "$(n "$1" status)" = off ] || exit 1
  n "$1" on >/dev/null || exit 2; [ "$(n "$1" status)" = "on 3500" ] || exit 3; pgrep -f "[f]akegammastep -O 3500" >/dev/null || exit 4
  n "$1" on 2700 >/dev/null || exit 5; [ "$(n "$1" status)" = "on 2700" ] || exit 6; sleep 0.3; ! pgrep -f "[f]akegammastep -O 3500" >/dev/null || exit 7
  n "$1" toggle >/dev/null; [ "$(n "$1" status)" = off ] || exit 8; sleep 0.3; ! pgrep -f "[f]akegammastep -O" >/dev/null || exit 9
  n "$1" toggle >/dev/null; [ "$(n "$1" status)" = "on 3500" ] || exit 10
  n "$1" off >/dev/null; [ "$(n "$1" status)" = off ]; rc=$?; pkill -f "$h/[f]akegammastep" 2>/dev/null; exit $rc' "$RSH" "$NL"
check "nightlight: pid из файла чужого процесса не убивается и не считается тёплым экраном" bash -c 'h="$0/nl3"; rm -rf "$h"; mkdir -p "$h/run"; printf "#!/bin/bash\nsleep 60\n" > "$h/fakegammastep"; chmod +x "$h/fakegammastep"
  n() { XDG_RUNTIME_DIR="$h/run" RICE_GAMMASTEP="$h/fakegammastep" bash "$1" "${@:2}"; }
  setsid -f sleep 61 >/dev/null 2>&1 </dev/null; sleep 0.2; p=$(pgrep -n -x -f "sleep 61") || exit 1
  printf "%s\n" "$p" > "$h/run/rice-nightlight.pid"; echo 3500 > "$h/run/rice-nightlight.k"
  [ "$(n "$1" status)" = off ] || { kill "$p"; exit 2; }
  n "$1" off >/dev/null; kill -0 "$p" 2>/dev/null; rc=$?; kill "$p" 2>/dev/null
  [ $rc -eq 0 ] && [ ! -e "$h/run/rice-nightlight.pid" ]' "$RSH" "$NL"
check "nightlight: off и новый on дожидаются ухода старого gammastep (иначе новый не получит гамму экрана)" bash -c 'h="$0/nl4"; rm -rf "$h"; mkdir -p "$h/run"; printf "#!/bin/bash\nsleep 60 & c=\$!\ntrap \"sleep 0.4; kill \$c; exit 0\" TERM\nwait\n" > "$h/fakegammastep"; chmod +x "$h/fakegammastep"
  n() { XDG_RUNTIME_DIR="$h/run" RICE_GAMMASTEP="$h/fakegammastep" bash "$1" "${@:2}"; }
  n "$1" on 3500 >/dev/null || exit 1; p=$(cat "$h/run/rice-nightlight.pid")
  n "$1" off >/dev/null; if grep -aq . "/proc/$p/cmdline" 2>/dev/null; then pkill -f "$h/[f]akegammastep"; exit 2; fi
  n "$1" on 3500 >/dev/null || exit 3; p=$(cat "$h/run/rice-nightlight.pid")
  n "$1" on 2700 >/dev/null || exit 4
  if grep -aq . "/proc/$p/cmdline" 2>/dev/null; then pkill -f "$h/[f]akegammastep"; exit 5; fi
  n "$1" off >/dev/null; pkill -f "$h/[f]akegammastep" 2>/dev/null; exit 0' "$RSH" "$NL"
check "nightlight: температуру вне 1000–6500 и не число отвергает, без gammastep честно говорит об этом" bash -c 'h="$0/nl2"; rm -rf "$h"; mkdir -p "$h/run"; printf "#!/bin/bash\nsleep 60\n" > "$h/fakegammastep"; chmod +x "$h/fakegammastep"
  n() { XDG_RUNTIME_DIR="$h/run" RICE_GAMMASTEP="${GS:-$h/fakegammastep}" bash "$1" "${@:2}"; }
  for bad in 999 6501 abc -5 "35 00"; do ! n "$1" on "$bad" 2>/dev/null || { pkill -f "$h/[f]akegammastep"; exit 1; }; done
  [ "$(GS=$h/нет n "$1" status)" = no-gammastep ] || exit 2
  GS=$h/нет n "$1" on 2>&1 | grep -q "sudo dnf install gammastep" || exit 3
  ! pgrep -f "$h/[f]akegammastep" >/dev/null' "$RSH" "$NL"
check "Quickshell: страницы «Wi-Fi» и «Bluetooth» в окне настроек работают через rice-net и bt.sh, «Питание» управляет nightlight; в rice-check и README это есть" bash -c 'q="$0/dotfiles/config/quickshell"
  grep -q "rice-net" "$q/SettingsWifi.qml" && grep -q "\"wifi\", \"list\"" "$q/SettingsWifi.qml" || exit 1
  grep -q "rice-net" "$q/SettingsBluetooth.qml" && grep -q "bt.sh" "$q/SettingsBluetooth.qml" && grep -q "\"rename\"" "$q/SettingsBluetooth.qml" || exit 2
  grep -q "nightlight" "$q/SettingsPower.qml" || exit 3
  grep -q "SettingsWifi" "$q/Settings.qml" && grep -q "SettingsBluetooth" "$q/Settings.qml" && grep -q "SettingsWifi 1.0" "$q/qmldir" && grep -q "SettingsBluetooth 1.0" "$q/qmldir" || exit 4
  grep -q "rice-net" "$ALLDOCS" && grep -q "nightlight" "$ALLDOCS"' "$ROOT"
# Waybar: набор модулей
check "rice-settings bar: пока набор не менялся, своего конфига нет, а по умолчанию набор совпадает с базовым" bash -c 'test ! -e "$0/home/.config/fedoraas/waybar.jsonc" && r() { HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }; r "$1" bar list | grep -q "^left: ws$" && r "$1" bar list | grep -q "^center: clock$"' "$RSH" "$RS"
check "rice-settings bar: добавление модуля попадает в свой конфиг Waybar в нужную часть, определение модуля берётся из базового" bash -c 'r() { HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }; r "$1" bar add pulseaudio right 2 && f="$0/home/.config/fedoraas/waybar.jsonc" && grep "\"modules-right\"" "$f" | grep -q "\"custom/rec\", \"pulseaudio\", \"custom/game\"" && grep -q "\"pulseaudio\":" "$f" && grep "\"modules-left\"" "$f" | grep -q "custom/ws10"' "$RSH" "$RS"
check "rice-settings bar: сгенерированный конфиг Waybar это корректный JSON" bash -c 'if command -v jq >/dev/null 2>&1; then jq -e . "$0/home/.config/fedoraas/waybar.jsonc"; else python3 -c "import json,sys;json.load(open(sys.argv[1]))" "$0/home/.config/fedoraas/waybar.jsonc"; fi' "$RSH"
check "rice-settings bar: shift двигает модуль внутри части, rm убирает и в dump он попадает в bar_off" bash -c 'r() { HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }; r "$1" bar shift pulseaudio +1 && r "$1" bar list | grep -q "^right: custom/rec,custom/game,pulseaudio" && r "$1" bar shift pulseaudio -1 && r "$1" bar list | grep -q "^right: custom/rec,pulseaudio" && r "$1" bar rm pulseaudio && ! r "$1" bar list | grep "^right" | grep -q pulseaudio && r "$1" dump | grep "^bar_off=" | grep -q pulseaudio' "$RSH" "$RS"
check "rice-settings bar: перенос модуля в другую часть убирает его из прежней (дублей нет)" bash -c 'r() { HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }; r "$1" bar move clock right 1 && r "$1" bar list | grep -q "^center: *$" && r "$1" bar list | grep "^right" | grep -q "^right: clock,custom/rec" && [ "$(grep "^  \"modules-" "$0/home/.config/fedoraas/waybar.jsonc" | grep -o "\"clock\"" | wc -l)" -eq 1 ]' "$RSH" "$RS"
check "rice-settings bar: модуль, которого нет в каталоге, отвергается" bash -c '! HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" bar add nonsense left 2>/dev/null && ! HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" bar add clock middle 2>/dev/null' "$RSH" "$RS"
check "rice-settings bar: reset возвращает набор и удаляет свой конфиг Waybar" bash -c 'HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" bar reset && test ! -e "$0/home/.config/fedoraas/waybar.jsonc"' "$RSH" "$RS"
check "rice-settings: каждый модуль каталога, кроме «ws», описан в базовом конфиге Waybar" bash -c 'for m in $(HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" dump | sed -n "s/^mod\.//p" | cut -d= -f1); do [ "$m" = ws ] && m=custom/ws1; grep -q "^  \"$m\":" "$2" || { echo "нет в config.jsonc: $m"; exit 1; }; done' "$RSH" "$RS" "$D/config/waybar/config.jsonc"
check "rice-settings: каждый модуль каталога стилизован (есть #id в стиле Waybar)" bash -c 'for m in $(HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" dump | sed -n "s/^mod\.//p" | cut -d= -f1); do case "$m" in ws) id=custom-ws1 ;; hyprland/language) id=language ;; *) id=${m//\//-} ;; esac; grep -q "#$id" "$2" || { echo "нет стиля: $id"; exit 1; }; done' "$RSH" "$RS" "$D/config/themes/templates/waybar-style.css"
check "rice-settings: пустая часть панели допустима (set bar_center пустым)" bash -c 'HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" set bar_center "" && HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" dump | grep -qx "bar_center=" && HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" bar reset' "$RSH" "$RS"
check "rice-settings: reset all очищает настройки, файл остаётся (Quickshell читает его без ошибок)" bash -c 'HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" set blur 0 && HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" reset all && test -f "$0/home/.config/fedoraas/settings.conf" && test ! -s "$0/home/.config/fedoraas/settings.conf" && ! grep -q "enabled = false" "$0/home/.config/hypr/settings.lua"' "$RSH" "$RS"
check "rice-settings: параллельные set не теряют записи (блокировка)" bash -c 'if ! command -v flock >/dev/null 2>&1; then exit 0; fi; for k in island_clock island_cpu island_ram island_game island_wifi island_battery; do HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" set $k 0 & done; wait; [ "$(grep -c "^island_.*=0$" "$0/home/.config/fedoraas/settings.conf")" -eq 6 ]' "$RSH" "$RS"
# применение: сначала hyprctl reload, потом perf reapply, при смене набора Waybar перезапускается через rice
printf '#!/bin/sh\necho "hyprctl $*" >> "%s/calls"\n[ "$1" = version ] && echo ok\nexit 0\n' "$RSH" > "$RSH/bin/hyprctl"
printf '#!/bin/sh\necho "perf $*" >> "%s/calls"\n' "$RSH" > "$RSH/home/.local/bin/perf"
printf '#!/bin/sh\necho "rice $*" >> "%s/calls"\n' "$RSH" > "$RSH/home/.local/bin/rice"
chmod +x "$RSH/bin/hyprctl" "$RSH/home/.local/bin/perf" "$RSH/home/.local/bin/rice"
check "rice-settings: set blur перезагружает Hyprland и повторяет лёгкий режим, Waybar не трогает" bash -c 'rm -f "$0/calls"; HOME="$0/home" PATH="$0/bin:$PATH" bash "$1" set blur 0 && grep -q "hyprctl reload" "$0/calls" && grep -q "perf reapply" "$0/calls" && ! grep -q "^rice" "$0/calls"' "$RSH" "$RS"
check "rice-settings: bar add перезапускает только Waybar" bash -c 'rm -f "$0/calls"; HOME="$0/home" PATH="$0/bin:$PATH" bash "$1" bar add tray right && grep -q "rice restart waybar" "$0/calls" && ! grep -q "hyprctl reload" "$0/calls"' "$RSH" "$RS"
check "rice-settings: острова не требуют перезагрузки ничего (Quickshell сам читает файл)" bash -c 'rm -f "$0/calls"; HOME="$0/home" PATH="$0/bin:$PATH" bash "$1" set island_cpu 0 && ! test -e "$0/calls"' "$RSH" "$RS"
check "rice-settings: apply --no-reload ничего не перезапускает (для установщика)" bash -c 'rm -f "$0/calls"; HOME="$0/home" PATH="$0/bin:$PATH" bash "$1" apply --no-reload && ! test -e "$0/calls"' "$RSH" "$RS"
check "rice-settings: блокировка не доходит до перезапущенных программ (fd 9 закрыт)" bash -c 'grep -q "9>&-" "$1" && [ "$(grep -c "9>&-" "$1")" -ge 4 ]' _ "$RS"
# perf не включает обратно размытие, выключенное в настройках
check "perf full: размытие остаётся выключенным, если так выбрано в настройках" bash -c 'mkdir -p "$0/home/.config/fedoraas" "$0/run"; printf "blur=0\n" > "$0/home/.config/fedoraas/settings.conf"; printf "#!/bin/sh\necho \"\$*\" >> \"%s/perf-calls\"\n" "$0" > "$0/bin/hyprctl"; chmod +x "$0/bin/hyprctl"; rm -f "$0/perf-calls"; HOME="$0/home" XDG_RUNTIME_DIR="$0/run" PATH="$0/bin:$PATH" bash "$1" full && grep -q "blur = { enabled = false }" "$0/perf-calls" && printf "blur=1\n" > "$0/home/.config/fedoraas/settings.conf" && rm -f "$0/perf-calls" && HOME="$0/home" XDG_RUNTIME_DIR="$0/run" PATH="$0/bin:$PATH" bash "$1" full && grep -q "blur = { enabled = true }" "$0/perf-calls"' "$RSH" "$D/local/bin/perf"
# подключение
check "install.sh: settings грузится перед user.lua, иначе правки в user.lua не смогут перекрыть настройки" bash -c 'h=$(mktemp -d); printf "require(\"monochrome\")\npcall(require, \"theme\")\npcall(require, \"layout\")\npcall(require, \"user\")\n" > "$h/hyprland.lua"; F="$h/hyprland.lua"; if ! grep -q "pcall(require, \"settings\")" "$F"; then sed -i "/pcall(require, \"user\")/i pcall(require, \"settings\")" "$F"; fi; grep -q "pcall(require, \"settings\")" "$1" && sed -n "/^hypr_setup/,/^}/p" "$1" | grep -q "sed -i .\/pcall(require, \"user\")\/i pcall(require, \"settings\")" && [ "$(grep -n settings "$F" | cut -d: -f1)" -lt "$(grep -n "\"user\"" "$F" | cut -d: -f1)" ]; rc=$?; rm -rf "$h"; exit $rc' _ "$ROOT/install.sh"
check "install.sh: после deploy пересоздаются файлы настроек" grep -q 'rice-settings" apply --no-reload' "$ROOT/install.sh"
check "rice: Waybar берёт свой набор модулей, если он собран в настройках" grep -q 'fedoraas/waybar.jsonc' "$D/local/bin/rice"
check "Hyprland: бинд SUPER+\\ открывает окно настроек и он есть в шпаргалке" bash -c 'grep -q "backslash\", hl.dsp.exec_cmd(\"quickshell ipc call settings toggle\")" "$0/dotfiles/config/hypr/monochrome.lua" && grep -q "SUPER + " "$0/dotfiles/config/quickshell/keybinds.json" && grep -q "настройки: раскладки" "$0/dotfiles/config/quickshell/keybinds.json"' "$ROOT"
check "Quickshell: окно настроек зарегистрировано, есть IPC settings toggle" bash -c 'grep -q "^  Settings { }" "$0/dotfiles/config/quickshell/shell.qml" && grep -q "target: \"settings\"" "$0/dotfiles/config/quickshell/Settings.qml" && grep -q "function toggle" "$0/dotfiles/config/quickshell/Settings.qml"' "$ROOT"
check "Quickshell: Island.qml читает settings.conf и не открывает выключенный остров" bash -c 'f="$0/dotfiles/config/quickshell/Island.qml"; grep -q "fedoraas/settings.conf" "$f" && grep -q "function enabled" "$f" && grep -q "if (kind !== k && !enabled(k)) return" "$f"' "$ROOT"
QSD="$D/config/quickshell"
check "обои: Wallpaper.qml рисует WallStage, читает current-wall и настройки wall_anim, wall_corner" bash -c 'f="$0/Wallpaper.qml"; grep -q "WallStage {" "$f" && grep -q "themes/current-wall" "$f" && grep -q "wall_anim" "$f" && grep -q "wall_corner" "$f"' "$QSD"
check "обои: на программном рендере растекание выключено (там нет шейдерных эффектов)" grep -q 'QT_QUICK_BACKEND") !== "software"' "$QSD/Wallpaper.qml"
check "обои: WallMask грузится через Loader (нет QtQuick.Effects: обои просто меняются сразу)" bash -c 'grep -q "import QtQuick.Effects" "$0/WallMask.qml" && ! grep -q "import QtQuick.Effects" "$0/WallStage.qml" && grep -q "WallMask.qml" "$0/WallStage.qml" && grep -q "Loader {" "$0/WallStage.qml"' "$QSD"
check "обои: WallStage не перезапускает видео после растекания (слоты меняются местами, старый освобождается)" bash -c 'grep -q "topIsB = !topIsB" "$0/WallStage.qml" && grep -q "setTop(\"\")" "$0/WallStage.qml"' "$QSD"
check "обои: окно выбора WallPicker: IPC wallpick, бинд SUPER+SHIFT+W, шпаргалка, блюр слоя" bash -c 'grep -q "target: \"wallpick\"" "$0/WallPicker.qml" && grep -q "^  WallPicker { }" "$0/shell.qml" && grep -q "SHIFT + W\", hl.dsp.exec_cmd(\"quickshell ipc call wallpick toggle\")" "$0/../hypr/monochrome.lua" && grep -q "namespace = \"wallpick\"" "$0/../hypr/monochrome.lua" && grep -q "SUPER + SHIFT + W" "$0/keybinds.json"' "$QSD"
check "обои: окно выбора зовёт theme wall list|set|posters и показывает вид обоев эмодзи" bash -c 'grep -q "\"wall\", \"list\"" "$0/WallPicker.qml" && grep -q "\"wall\", \"set\"" "$0/WallPicker.qml" && grep -q "\"wall\", \"posters\"" "$0/WallPicker.qml" && grep -q "video: \"🎬\"" "$0/WallPicker.qml"' "$QSD"
check "обои: у каждого файла WallStage, WallMask, WallPicker, SettingsWallpaper есть строка в qmldir" bash -c 'for n in WallStage WallMask WallPicker SettingsWallpaper; do grep -q "^$n 1.0 $n.qml$" "$0/qmldir" || exit 1; done' "$QSD"
check "rice-settings: wall_anim и wall_corner: по умолчанию 1 и tl, значения проверяются, reset wall возвращает" bash -c 'r() { HOME="$0/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }; r "$1" dump | grep -qx "wall_anim=1" && r "$1" dump | grep -qx "wall_corner=tl" && r "$1" set wall_corner br && r "$1" set wall_anim 0 && r "$1" dump | grep -qx "wall_corner=br" && r "$1" dump | grep -qx "wall_anim=0" && ! r "$1" set wall_corner centre 2>/dev/null && ! r "$1" set wall_anim 2 2>/dev/null && r "$1" set wall_corner random && r "$1" reset wall && r "$1" dump | grep -qx "wall_corner=tl" && r "$1" dump | grep -qx "wall_anim=1"' "$RSH" "$RS"
rm -rf "$RSH"

echo "== автозапуск программ (autostart, страница «Автозапуск») =="
AS_BIN="$D/local/bin/autostart"
AT=$(mktemp -d)
mkdir -p "$AT/apps" "$AT/apps2" "$AT/cfg" "$AT/bin"
mk() { printf '[Desktop Entry]\n%b\n' "$2" > "$AT/apps/$1"; }
mk discord.desktop 'Type=Application\nName=Discord\nName[ru]=Дискорд\nExec=/usr/bin/discord %U'
mk org.telegram.desktop.desktop 'Type=Application\nName=Telegram\nExec=telegram-desktop -- %u'
mk steam.desktop 'Type=Application\nName=Steam\nExec=/usr/bin/flatpak run --branch=stable --command=steam com.valvesoftware.Steam @@u %U @@'
mk hid.desktop 'Type=Application\nName=Скрытая\nNoDisplay=true\nExec=x'
mk term.desktop 'Type=Application\nName=Терминальная\nTerminal=true\nExec=x'
mk notry.desktop 'Type=Application\nName=Без программы\nTryExec=/nonexistent/zzz\nExec=zzz'
mk link.desktop 'Type=Link\nName=Ссылка\nURL=http://x'
mk touch.desktop "Type=Application\nName=Touch\nExec=touch $AT/ran.%f"
mk second.desktop "Type=Application\nName=Touch2\nExec=touch $AT/ran2.%f"
printf '[Desktop Entry]\nType=Application\nName=Другой Discord\nExec=other\n' > "$AT/apps2/discord.desktop"
printf '[Desktop Entry]\nType=Application\nName=Только во второй папке\nExec=b\n' > "$AT/apps2/only2.desktop"
printf '[Desktop Entry]\nType=Application\nName=Мусор\nExec=b\n' > "$AT/apps/bad name.desktop"
# sleep подменён записью: задержки в проверках не ждут, а попадают в sleep.log
printf '#!/bin/sh\necho "$*" >> "%s/sleep.log"\n' "$AT" > "$AT/bin/sleep"; chmod +x "$AT/bin/sleep"
check "autostart: apps не показывает скрытые, терминальные, с пропавшей программой, не-приложения и странные имена; первая папка побеждает; сортировка по названию" bash -c '
  out=$(RICE_APPS_DIRS="$0/apps:$0/apps2" LANG=C bash "$1" apps)
  grep -qx "discord.desktop|Discord" <<<"$out" && grep -qx "only2.desktop|Только во второй папке" <<<"$out" && grep -qx "steam.desktop|Steam" <<<"$out" || exit 1
  ! grep -q "Другой Discord\|Скрытая\|Терминальная\|Без программы\|Ссылка\|Мусор\|hid\.\|term\.\|notry\.\|link\.\|bad name" <<<"$out" || exit 2
  [ "$(sort -f -t"|" -k2,2 <<<"$out" | head -1)" = "$(head -1 <<<"$out")" ] || exit 3' "$AT" "$AS_BIN"
check "autostart: название берётся на языке системы (ru_RU, de_DE), иначе обычное" bash -c '
  RICE_APPS_DIRS="$0/apps" LANG=ru_RU.UTF-8 bash "$1" apps | grep -qx "discord.desktop|Дискорд" || exit 1
  RICE_APPS_DIRS="$0/apps" LANG=C bash "$1" apps | grep -qx "discord.desktop|Discord" || exit 2
  printf "[Desktop Entry]\nType=Application\nName=X\nName[de_DE]=Ix\nExec=x\n" > "$0/apps2/de.desktop"
  RICE_APPS_DIRS="$0/apps2" LANG=de_DE.UTF-8 bash "$1" apps | grep -qx "de.desktop|Ix"; r=$?; rm -f "$0/apps2/de.desktop"; exit $r' "$AT" "$AS_BIN"
check "autostart: add, on/off, delay, remove, повторное add; список с признаками «умеет свёрнутым» и «программа есть»" bash -c '
  AS="$1"; a() { RICE_APPS_DIRS="$0/apps" RICE_AUTOSTART_DIR="$0/cfg" LANG=C bash "$AS" "$@"; }
  rm -f "$0/cfg/autostart.conf"
  a add discord.desktop >/dev/null && a add touch.desktop >/dev/null && a add discord.desktop | grep -q "уже" || exit 1
  [ "$(grep -c . "$0/cfg/autostart.conf")" = 2 ] || exit 2
  a list | grep -qx "discord.desktop|on|0|off|yes|yes|Discord" || exit 3
  a list | grep -qx "touch.desktop|on|0|off|no|yes|Touch" || exit 4
  a off touch.desktop && a list | grep -q "^touch.desktop|off|" || exit 5
  a on touch.desktop && a delay touch.desktop 10 && a list | grep -qx "touch.desktop|on|10|off|no|yes|Touch" || exit 6
  a quiet discord.desktop on && a list | grep -qx "discord.desktop|on|0|on|yes|yes|Discord" || exit 7
  a remove discord.desktop && ! a list | grep -q "^discord" && a list | grep -q "^touch" || exit 8
  rm "$0/apps/touch.desktop"; a list | grep -qx "touch.desktop|on|10|off|no|no|touch.desktop"; r=$?
  printf "[Desktop Entry]\nType=Application\nName=Touch\nExec=touch $0/ran.%%f\n" > "$0/apps/touch.desktop"; exit $r' "$AT" "$AS_BIN"
check "autostart: плохие ввод отклоняется (идентификатор, нет программы, задержка, quiet без флага, неизвестная запись), файл не портится" bash -c '
  AS="$1"; a() { RICE_APPS_DIRS="$0/apps" RICE_AUTOSTART_DIR="$0/cfg" LANG=C bash "$AS" "$@"; }
  rm -f "$0/cfg/autostart.conf"; a add touch.desktop >/dev/null || exit 1; before=$(cat "$0/cfg/autostart.conf")
  for bad in "../x.desktop" "a|b.desktop" "x" "" ".hidden.desktop" "a b.desktop"; do a add "$bad" 2>/dev/null && exit 2; done
  a add net-takogo.desktop 2>/dev/null && exit 3
  for d in 601 -1 abc "" 1.5; do a delay touch.desktop "$d" 2>/dev/null && exit 4; done
  a delay touch.desktop 600 || exit 5
  a quiet touch.desktop on 2>/dev/null && exit 6
  a quiet discord.desktop maybe 2>/dev/null && exit 7
  a off net-v-spiske.desktop 2>/dev/null && exit 8
  a bogus 2>/dev/null && exit 9
  a delay touch.desktop 0 && [ "$(cat "$0/cfg/autostart.conf")" = "$before" ] || exit 10
  ls "$0/cfg" | grep -q "^\.autostart\." && exit 11; exit 0' "$AT" "$AS_BIN"
check "autostart: мусорные строки в autostart.conf игнорируются и при следующей записи уходят" bash -c '
  AS="$1"; a() { RICE_APPS_DIRS="$0/apps" RICE_AUTOSTART_DIR="$0/cfg" LANG=C bash "$AS" "$@"; }
  printf "touch.desktop|on|3|off\nмусор\n|||\nx.desktop|maybe|1|off\nstrange|on|zz|off\n" > "$0/cfg/autostart.conf"
  [ "$(a list | wc -l)" = 1 ] || exit 1
  a add discord.desktop >/dev/null; [ "$(grep -c . "$0/cfg/autostart.conf")" = 2 ] && ! grep -q "мусор" "$0/cfg/autostart.conf"' "$AT" "$AS_BIN"
check "autostart: cmd убирает поля (%U, @@u), флаг свёрнутым идёт в конец, а у Telegram перед «--»; без включения флага команда чистая" bash -c '
  AS="$1"; a() { RICE_APPS_DIRS="$0/apps" RICE_AUTOSTART_DIR="$0/cfg" LANG=C bash "$AS" "$@"; }
  rm -f "$0/cfg/autostart.conf"
  for i in discord steam org.telegram.desktop; do a add "$i.desktop" >/dev/null || exit 1; done
  [ "$(a cmd discord.desktop)" = "/usr/bin/discord" ] || exit 2
  [ "$(a cmd steam.desktop)" = "/usr/bin/flatpak run --branch=stable --command=steam com.valvesoftware.Steam" ] || exit 3
  [ "$(a cmd org.telegram.desktop.desktop)" = "telegram-desktop --" ] || exit 4
  for i in discord steam org.telegram.desktop; do a quiet "$i.desktop" on || exit 5; done
  [ "$(a cmd discord.desktop)" = "/usr/bin/discord --start-minimized" ] || exit 6
  [ "$(a cmd steam.desktop)" = "/usr/bin/flatpak run --branch=stable --command=steam com.valvesoftware.Steam -silent" ] || exit 7
  [ "$(a cmd org.telegram.desktop.desktop)" = "telegram-desktop -startintray --" ] || exit 8
  ! a cmd net-takogo.desktop 2>/dev/null' "$AT" "$AS_BIN"
check "autostart run: включённые стартуют, выключенные и пропавшие нет, задержка идёт через sleep, повторный запуск в том же сеансе ничего не делает, после нового Hyprland запускает снова" bash -c '
  AS="$1"; T="$0"; a() { RICE_APPS_DIRS="$T/apps" RICE_AUTOSTART_DIR="$T/cfg" RICE_AUTOSTART_MARK="$T/mark" XDG_RUNTIME_DIR="$T" LANG=C HYPRLAND_INSTANCE_SIGNATURE="${SIG:-s1}" PATH="$T/bin:$PATH" bash "$AS" "$@"; }
  rm -f "$T"/cfg/autostart.conf "$T"/mark "$T"/sleep.log "$T"/ran* "$T"/rice-autostart.log
  a add touch.desktop >/dev/null; a add second.desktop >/dev/null; a add discord.desktop >/dev/null; a add steam.desktop >/dev/null
  a delay second.desktop 7; a off discord.desktop
  mv "$T/apps/steam.desktop" "$T/steam.bak"          # программу удалили
  a run; sleep 1
  [ -e "$T/ran." ] || exit 1                          # touch без задержки
  [ -e "$T/ran2." ] || exit 2                         # с задержкой тоже, но через sleep 7
  grep -qx 7 "$T/sleep.log" && [ "$(grep -c . "$T/sleep.log")" = 1 ] || exit 3
  grep -q "steam.desktop" "$T/rice-autostart.log" && grep -q "пропущено" "$T/rice-autostart.log" || exit 4
  grep -q "discord" "$T/rice-autostart.log" && exit 5
  rm -f "$T/ran." "$T/ran2."; a run; sleep 0.5; [ ! -e "$T/ran." ] || exit 6     # тот же сеанс: ничего
  SIG=s2 a run; sleep 1; [ -e "$T/ran." ] || exit 7                              # другой Hyprland: снова
  mv "$T/steam.bak" "$T/apps/steam.desktop"; exit 0' "$AT" "$AS_BIN"
check "autostart run: пустой список и отсутствие файла не дают ошибок, программа не получает лишний вывод" bash -c '
  AS="$1"; T="$0"; rm -f "$T"/cfg/autostart.conf "$T"/mark
  RICE_APPS_DIRS="$T/apps" RICE_AUTOSTART_DIR="$T/cfg" RICE_AUTOSTART_MARK="$T/mark" XDG_RUNTIME_DIR="$T" bash "$AS" run >"$T/o" 2>&1 || exit 1
  [ ! -s "$T/o" ]' "$AT" "$AS_BIN"
check "rice up autostart: зовёт autostart run только если команда есть; autostart входит в ALL и последним; stop его не трогает" bash -c '
  RICE="$1"; h=$(mktemp -d); mkdir -p "$h/home/.local/bin"
  u() { : > "$h/calls"; HOME="$h/home" XDG_RUNTIME_DIR="$h" bash "$RICE" up autostart </dev/null; sleep 0.3; }
  u; [ ! -s "$h/calls" ] || exit 1
  printf "#!/bin/sh\necho \"autostart \$*\" >> \"%s/calls\"\n" "$h" > "$h/home/.local/bin/autostart"; chmod +x "$h/home/.local/bin/autostart"
  u; grep -qx "autostart run" "$h/calls" || exit 2
  grep -Eq "^ALL=.* mic autostart\"" "$RICE" || exit 3
  HOME="$h/home" XDG_RUNTIME_DIR="$h" bash "$RICE" stop autostart; r=$?; rm -rf "$h"; exit $r' "$ROOT" "$RICE_BIN_F"
check "Quickshell: страница «Автозапуск» зовёт autostart list|apps|add|remove|on|off|delay|quiet; есть в окне настроек, qmldir и README" bash -c 'q="$0/dotfiles/config/quickshell"
  for w in "\"list\"" "\"apps\"" "\"add\"" "\"remove\"" "\"delay\"" "\"quiet\"" "\"off\" : \"on\"" ".local/bin/autostart"; do grep -q -- "$w" "$q/SettingsAutostart.qml" || { echo "нет $w"; exit 1; }; done
  grep -q "SettingsAutostart 1.0 SettingsAutostart.qml" "$q/qmldir" && grep -q "id: \"autostart\"" "$q/Settings.qml" && grep -q "SettingsAutostart {" "$q/Settings.qml" || exit 2
  grep -q "шестнадцать страниц" "$ALLDOCS" && grep -q "Автозапуск" "$ALLDOCS"' "$ROOT"
rm -rf "$AT"

echo "== здоровье системы (rice-health, страница «Здоровье») =="
RHB="$D/local/bin/rice-health"
HT=$(mktemp -d)
mkdir -p "$HT/bin" "$HT/hw/hwmon0" "$HT/hw/hwmon1" "$HT/ps/BAT0" "$HT/pci/0000:01:00.0" "$HT/run"
# заглушки команд: ответы лежат в файлах рядом, проверки их меняют
cat > "$HT/bin/uname" <<EOF
#!/bin/sh
cat "$HT/running"
EOF
cat > "$HT/bin/rpm" <<EOF
#!/bin/sh
cat "$HT/kernels"
EOF
cat > "$HT/bin/modinfo" <<EOF
#!/bin/sh
[ "\$2" = "\$(cat "$HT/mod_for")" ] && cat "$HT/modver"
EOF
cat > "$HT/bin/systemctl" <<EOF
#!/bin/sh
case " \$* " in *" --user "*) cat "$HT/failed_user" ;; *) cat "$HT/failed" ;; esac
EOF
cat > "$HT/bin/nvidia-smi" <<EOF
#!/bin/sh
echo called >> "$HT/smi.log"; cat "$HT/gputemp"
EOF
cat > "$HT/bin/df" <<EOF
#!/bin/sh
printf 'Filesystem 1-blocks Used Available Capacity Mounted\n/dev/x 1000000000000 100 400000000000 %s /\n' "\$(cat "$HT/pcent")"
EOF
cat > "$HT/bin/pgrep" <<EOF
#!/bin/sh
exit \$(cat "$HT/pgrep_rc")
EOF
cat > "$HT/bin/dnf" <<EOF
#!/bin/sh
cat "$HT/dnf_out"; exit \$(cat "$HT/dnf_rc")
EOF
chmod +x "$HT/bin/uname" "$HT/bin/rpm" "$HT/bin/modinfo" "$HT/bin/systemctl" "$HT/bin/nvidia-smi" "$HT/bin/df" "$HT/bin/pgrep" "$HT/bin/dnf"
printf '6.1.0-1.fc45.x86_64\n' > "$HT/running"; printf '6.1.0-1.fc45.x86_64\n' > "$HT/kernels"
printf '' > "$HT/failed"; printf '' > "$HT/failed_user"; printf '40%%\n' > "$HT/pcent"; printf '1\n' > "$HT/pgrep_rc"
printf 'x\n' > "$HT/mod_for"; printf '620.1\n' > "$HT/modver"; printf '50\n' > "$HT/gputemp"
check "rice-health: диск: до 85% ок, с 85% предупреждение, с 95% ошибка; в тексте свободно и занято" bash -c '
  S="$1"; rh() { RICE_HWMON="$0/hw" RICE_PS="$0/ps" RICE_PCI="$0/pci" XDG_RUNTIME_DIR="$0/run" PATH="$0/bin:$PATH" bash "$S" "$@"; }
  printf "40%%\n" > "$0/pcent"; rh status | grep -qx "ok|/|свободно 373 ГБ из 931 ГБ (занято 40%)" || exit 1
  printf "85%%\n" > "$0/pcent"; rh status | grep -q "^warn|/|" || exit 2
  printf "95%%\n" > "$0/pcent"; rh status | grep -q "^bad|/|" || exit 3
  printf "40%%\n" > "$0/pcent"' "$HT" "$RHB"
check "rice-health: температуры: coretemp берёт Package, NVMe 80 °C и выше это ошибка, без датчиков строка info" bash -c '
  S="$1"; rh() { RICE_HWMON="$0/hw" RICE_PS="$0/ps" RICE_PCI="$0/pci" XDG_RUNTIME_DIR="$0/run" PATH="$0/bin:$PATH" bash "$S" "$@"; }
  rh status | grep -qx "info|датчики|ядро не показывает температур" || exit 1
  H="$0/hw/hwmon0"; echo coretemp > "$H/name"; echo 30000 > "$H/temp1_input"; echo "Core 0" > "$H/temp1_label"; echo 52000 > "$H/temp2_input"; echo "Package id 0" > "$H/temp2_label"
  rh status | grep -qx "ok|процессор|52 °C" || exit 2
  echo 90000 > "$H/temp2_input"; rh status | grep -qx "warn|процессор|90 °C" || exit 3
  echo 96000 > "$H/temp2_input"; rh status | grep -qx "bad|процессор|96 °C" || exit 4
  H="$0/hw/hwmon1"; echo nvme > "$H/name"; echo 71000 > "$H/temp1_input"
  rh status | grep -qx "warn|накопитель NVMe|71 °C" || exit 5
  echo 83000 > "$H/temp1_input"; rh status | grep -qx "bad|накопитель NVMe|83 °C" || exit 6
  echo 100 > "$H/temp1_input"; echo k10temp > "$0/hw/hwmon0/name"; echo 61000 > "$0/hw/hwmon0/temp1_input"
  rh status | grep -qx "ok|процессор|61 °C"' "$HT" "$RHB"
check "rice-health: NVIDIA: без видеокарты NVIDIA блока нет; нет драйвера это ошибка; спящую карту температурой не будят" bash -c '
  S="$1"; rh() { RICE_HWMON="$0/hw" RICE_PS="$0/ps" RICE_PCI="$0/pci" RICE_NVIDIA_PROC="$0/nvproc" XDG_RUNTIME_DIR="$0/run" PATH="$0/bin:$PATH" bash "$S" "$@"; }
  rm -f "$0/smi.log" "$0/nvproc"; P="$0/pci/0000:01:00.0"
  rh status | grep -q "NVIDIA" && exit 1
  echo 0x10de > "$P/vendor"; echo 0x030200 > "$P/class"; mkdir -p "$P/power"; echo suspended > "$P/power/runtime_status"
  rh status | grep -q "^bad|драйвер|модуль nvidia не загружен" || exit 2
  printf "NVRM version: NVIDIA UNIX Open Kernel Module for x86_64  620.40.01  Release Build\n" > "$0/nvproc"
  rh status | grep -qx "ok|драйвер|загружен, версия 620.40.01" || exit 3
  rh status | grep -q "^info|видеокарта|спит" || exit 4
  [ ! -e "$0/smi.log" ] || exit 5
  echo active > "$P/power/runtime_status"; echo 91 > "$0/gputemp"
  rh status | grep -qx "bad|температура|91 °C" && [ -e "$0/smi.log" ] || exit 6
  echo 0x0c0330 > "$P/class"; rh status | grep -q "NVIDIA" && exit 7; echo 0x030200 > "$P/class"; exit 0' "$HT" "$RHB"
check "rice-health: после обновления ядра: модуль собран ок, собирается предупреждение, нет модуля ошибка с командой; то же ядро строк не добавляет" bash -c '
  S="$1"; rh() { RICE_HWMON="$0/hw" RICE_PS="$0/ps" RICE_PCI="$0/pci" RICE_NVIDIA_PROC="$0/nvproc" XDG_RUNTIME_DIR="$0/run" PATH="$0/bin:$PATH" bash "$S" "$@"; }
  rh status | grep -q "новое ядро" && exit 1
  printf "6.1.0-1.fc45.x86_64\n6.10.0-3.fc45.x86_64\n6.2.0-1.fc45.x86_64\n" > "$0/kernels"
  echo 6.10.0-3.fc45.x86_64 > "$0/mod_for"
  rh status | grep -q "^ok|новое ядро 6.10.0-3.fc45.x86_64|модуль NVIDIA для него собран (версия 620.1)" || exit 2   # sort -V: 6.10 новее 6.2
  echo none > "$0/mod_for"; echo 0 > "$0/pgrep_rc"
  rh status | grep -q "^warn|новое ядро 6.10.0-3.fc45.x86_64|модуль NVIDIA сейчас собирается" || exit 3
  echo 1 > "$0/pgrep_rc"
  rh status | grep "^bad|новое ядро" | grep -q "akmods --kernels 6.10.0-3.fc45.x86_64 --force" || exit 4
  rh status | grep -q "^warn|ядро|работает 6.1.0-1.fc45.x86_64, установлено новее: 6.10.0-3.fc45.x86_64" || exit 5
  printf "6.1.0-1.fc45.x86_64\n" > "$0/kernels"; rh status | grep -qx "ok|ядро|6.1.0-1.fc45.x86_64"' "$HT" "$RHB"
check "rice-health: упавшие службы (системные и пользовательские) называются по имени, без упавших ок" bash -c '
  S="$1"; rh() { RICE_HWMON="$0/hw" RICE_PS="$0/ps" RICE_PCI="$0/pci" XDG_RUNTIME_DIR="$0/run" PATH="$0/bin:$PATH" bash "$S" "$@"; }
  rh status | grep -qx "ok|службы системы|упавших нет" || exit 1
  printf "foo.service loaded failed failed Foo\n" > "$0/failed"; printf "bar.service loaded failed failed Bar\n" > "$0/failed_user"
  rh status | grep -q "^warn|службы системы|упали: foo.service bar.service" || exit 2
  : > "$0/failed"; : > "$0/failed_user"' "$HT" "$RHB"
check "rice-health: батарея: износ считается от заводской ёмкости (80% и больше ок, ниже предупреждение, ниже 60 ошибка), циклы показываются; без батареи блока нет" bash -c '
  S="$1"; rh() { RICE_HWMON="$0/hw" RICE_PS="$0/ps" RICE_PCI="$0/pci" XDG_RUNTIME_DIR="$0/run" PATH="$0/bin:$PATH" bash "$S" "$@"; }
  rh status | grep -q "Батарея" && exit 1
  B="$0/ps/BAT0"; echo 50000000 > "$B/energy_full_design"
  echo 45000000 > "$B/energy_full"; echo 212 > "$B/cycle_count"
  rh status | grep -qx "ok|ёмкость|90% от заводской" && rh status | grep -qx "info|циклов зарядки|212" || exit 2
  echo 30000000 > "$B/energy_full"; rh status | grep -qx "warn|ёмкость|60% от заводской" || exit 3
  echo 20000000 > "$B/energy_full"; rh status | grep -qx "bad|ёмкость|40% от заводской" || exit 4
  rm -f "$B/energy_full" "$B/energy_full_design" "$B/cycle_count"; echo 4000 > "$B/charge_full"; echo 5000 > "$B/charge_full_design"
  rh status | grep -qx "ok|ёмкость|80% от заводской" || exit 5
  rm -f "$B/charge_full" "$B/charge_full_design"; exit 0' "$HT" "$RHB"
check "rice-health: службы райса: ни одной не видно это предупреждение, не хватает одной ошибка с именем, все ок" bash -c '
  S="$1"; rh() { RICE_HWMON="$0/hw" RICE_PS="$0/ps" RICE_PCI="$0/pci" XDG_RUNTIME_DIR="$0/run" PATH="$0/bin:$PATH" bash "$S" "$@"; }
  rh status | grep -q "^warn|службы|не вижу ни одной" || exit 1
  pids=""
  for n in wsd gamed waybar swaync quickshell; do (exec -a supervise sleep 30) </dev/null >/dev/null 2>&1 & echo $! > "$0/run/supervise-$n.pid"; pids="$pids $!"; done
  sleep 0.3
  rh status | grep -qx "ok|службы|все работают"; r=$?
  kill "$(cat "$0/run/supervise-waybar.pid")"; sleep 0.2
  rh status | grep -q "^bad|службы|не работают: waybar (rice restart waybar)"; r2=$?
  kill $pids 2>/dev/null
  for n in wsd gamed waybar swaync quickshell; do rm -f "$0/run/supervise-$n.pid"; done
  [ $r = 0 ] && [ $r2 = 0 ]' "$HT" "$RHB"
check "rice-health updates: нет обновлений, есть (считает пакеты, предупреждает про ядро и NVIDIA), ошибка dnf, неизвестная команда" bash -c '
  S="$1"; rh() { PATH="$0/bin:$PATH" bash "$S" "$@"; }
  printf "" > "$0/dnf_out"; echo 0 > "$0/dnf_rc"; [ "$(rh updates)" = "обновлений нет" ] || exit 1
  printf "\nfoo.x86_64   1.2   updates\nbar.noarch   3.4   updates\n\nObsoleting Packages\nold.x86_64   1   updates\n" > "$0/dnf_out"; echo 100 > "$0/dnf_rc"
  [ "$(rh updates)" = "доступно обновлений: 2" ] || exit 2
  printf "kernel.x86_64  6.2  updates\nfoo.x86_64  1  updates\n" > "$0/dnf_out"
  rh updates | grep -q "доступно обновлений: 2 (среди них ядро или драйвер NVIDIA" || exit 3
  echo 1 > "$0/dnf_rc"; rh updates 2>&1 | grep -q "ошибка проверки (код 1)" || exit 4
  rh updates >/dev/null 2>&1 && exit 5
  rh bogus 2>/dev/null && exit 6; exit 0' "$HT" "$RHB"
check "Quickshell: страница «Здоровье» зовёт rice-health status|updates и rice-check, обновляется только пока открыта; есть в окне настроек, qmldir и README" bash -c 'q="$0/dotfiles/config/quickshell"
  for w in "rice-health" "\"status\"" "\"updates\"" "rice-check" "running: pg.visible"; do grep -q -- "$w" "$q/SettingsHealth.qml" || { echo "нет $w"; exit 1; }; done
  grep -q "SettingsHealth 1.0 SettingsHealth.qml" "$q/qmldir" && grep -q "id: \"health\"" "$q/Settings.qml" && grep -q "SettingsHealth {" "$q/Settings.qml" || exit 2
  grep -q "шестнадцать страниц" "$ALLDOCS" && grep -q "Здоровье" "$ALLDOCS"' "$ROOT"
rm -rf "${HT:?}"

echo "== быстрые настройки (SUPER+N): звук, Bluetooth, ночной режим =="
QSD2="$D/config/quickshell"
QT=$(mktemp -d)
mkdir -p "$QT/bin" "$QT/home/.local/bin"
printf '#!/bin/sh\ncase "$*" in "get-volume @DEFAULT_AUDIO_SINK@") echo "Volume: 0.43";; "get-volume @DEFAULT_AUDIO_SOURCE@") cat "%s/src" 2>/dev/null;; esac\n' "$QT" > "$QT/bin/wpctl"
printf '#!/bin/sh\ncat "%s/night" 2>/dev/null\n' "$QT" > "$QT/home/.local/bin/nightlight"
cat > "$QT/bin/pactl" <<'STUB'
#!/bin/bash
case "$*" in
  "--format=json list sinks") echo '[{"name":"out1","description":"Динамики"}]' ;;
  "get-default-sink") echo out1 ;;
  "--format=json list sources") echo '[{"name":"in1","description":"Микрофон"},{"name":"out1.monitor"}]' ;;
  "get-default-source") echo in1 ;;
  "list sink-inputs")
    for i in 1 2 3 4 5 6; do printf 'Sink Input #%d\n\tCorked: no\n\tMute: no\n\tVolume: front-left: 65536 / 100%% / 0.00 dB\n\tProperties:\n\t\tapplication.name = "App%d"\n' "$i" "$i"; done ;;
esac
STUB
chmod +x "$QT/bin/wpctl" "$QT/bin/pactl" "$QT/home/.local/bin/nightlight"
check "status.sh: ночной режим берётся у nightlight (включён с температурой, выключен, нет gammastep), hyprsunset больше не нужен" bash -c '
  S="$1"; st() { HOME="$0/home" PATH="$0/bin:$PATH" bash "$S"; }
  echo "on 3500" > "$0/night"; o=$(st); grep -qx "night=on" <<<"$o" && grep -qx "nighttemp=3500" <<<"$o" || exit 1
  echo off > "$0/night"; o=$(st); grep -qx "night=off" <<<"$o" && ! grep -q "^nighttemp" <<<"$o" || exit 2
  echo no-gammastep > "$0/night"; st | grep -qx "night=missing" || exit 3
  ! grep -q hyprsunset "$1"' "$QT" "$QSD2/scripts/status.sh"
check "status.sh: микрофон: громкость и выключен ли, а без микрофона hasmic=no" bash -c '
  S="$1"; st() { HOME="$0/home" PATH="$0/bin:$PATH" bash "$S"; }
  echo "Volume: 0.80 [MUTED]" > "$0/src"; o=$(st); grep -qx "hasmic=yes" <<<"$o" && grep -qx "mic=80" <<<"$o" && grep -qx "micmuted=yes" <<<"$o" || exit 1
  echo "Volume: 0.35" > "$0/src"; o=$(st); grep -qx "mic=35" <<<"$o" && grep -qx "micmuted=no" <<<"$o" || exit 2
  : > "$0/src"; st | grep -qx "hasmic=no"' "$QT" "$QSD2/scripts/status.sh"
check "audio.sh: выводит устройства вывода и ввода и выбранные по умолчанию, разделы по порядку" bash -c '
  o=$(PATH="$0/bin:$PATH" bash "$1")
  [ "$(grep -n "^##" <<<"$o" | cut -d: -f2 | tr "\n" " ")" = "##default ##sources ##defsource " ] || exit 1
  grep -q "Динамики" <<<"$o" && grep -q "Микрофон" <<<"$o" && grep -qx "out1" <<<"$o" && grep -qx "in1" <<<"$o"' "$QT" "$QSD2/scripts/audio.sh"
check "mixer.sh list: все приложения со звуком, а не первые четыре как в state" bash -c '
  o=$(HOME="$0/home" XDG_RUNTIME_DIR="$0/home" PATH="$0/bin:$PATH" bash "$1" list)
  [ "$(grep -c . <<<"$o")" = 6 ] && grep -qxF $'"'"'6\037App6\037100\0370\0370'"'"' <<<"$o"' "$QT" "$QSD2/scripts/mixer.sh"
if command -v node >/dev/null 2>&1; then
  check "быстрые настройки: итог поиска Bluetooth словами, строка состояния, разбор audio.sh и списка приложений (node)" node "$ROOT/tests/quicksettings/logic.js"
else echo " [skip] node не установлен"; fi
check "Quickshell: быстрые настройки: ночной режим через nightlight, поиск BT отдельным процессом с итогом, вкладки звука, колесо на плитке и ползунке" bash -c 'f="$0/QuickSettings.qml"
  ! grep -q hyprsunset "$f" || { echo "остался hyprsunset"; exit 1; }
  for w in ".local/bin/nightlight" "btScanProc" "startBtScan" "scanSummary" "btStatus" "audioTab" "mixer.sh\", \"vol\"" "set-default-source" "WheelHandler" "signal scrolled" "stepVol" "model: \[4500, 3500, 2700\]"; do grep -q -- "$w" "$f" || { echo "нет $w"; exit 2; }; done
  ! grep -q "btscan.sh\", \"12\"\], \"ищу" "$f" || exit 3' "$QSD2"
rm -rf "${QT:?}"

check "rice-lock: hyprlock получает пустой ввод и вывод (не канал Quickshell), второй не запускается, без hyprlock уведомление и код 1" bash -c 'h="$0/lk"; rm -rf "$h"; mkdir -p "$h/bin"
  printf "#!/bin/sh\necho \"start \$(readlink /proc/\$\$/fd/0) \$(readlink /proc/\$\$/fd/1) \$(readlink /proc/\$\$/fd/2)\" >> \"%s/calls\"\nsleep 2\n" "$h" > "$h/bin/hyprlock"
  printf "#!/bin/sh\necho \"notify \$*\" >> \"%s/calls\"\n" "$h" > "$h/bin/notify-send"; chmod +x "$h/bin/"*
  : > "$h/calls"
  echo | PATH="$h/bin:$PATH" bash "$1" 2>&1 | cat; sleep 0.4
  [ "$(grep -c ^start "$h/calls")" = 1 ] && grep -qx "start /dev/null /dev/null /dev/null" "$h/calls" || { cat "$h/calls"; exit 1; }
  PATH="$h/bin:$PATH" bash "$1" >/dev/null 2>&1; sleep 0.3; [ "$(grep -c ^start "$h/calls")" = 1 ] || exit 2
  pkill -f "$h/bin/hyprlock"; sleep 0.2; : > "$h/calls"; mkdir -p "$h/empty"; rm -f "$h/bin/hyprlock"
  PATH="$h/bin:/usr/bin:/bin" bash "$1" >/dev/null 2>&1; rc=$?
  { ! command -v hyprlock >/dev/null; } || exit 0   # на машине, где hyprlock настоящий, последняя проверка бессмысленна
  [ "$rc" = 1 ] && grep -q "^notify .*hyprlock" "$h/calls"' "$RSH" "$D/local/bin/rice-lock"
check "rice-lock info: приветствие по времени суток с именем из системной записи, батарея с состоянием, без батареи пусто" bash -c '
  h="$0/lkinfo"; rm -rf "$h"; mkdir -p "$h/bin" "$h/ps/BAT0" "$h/ps/AC"
  printf "#!/bin/sh\necho \"anna:x:1000:1000:Анна Иванова,,,:/home/anna:/bin/bash\"\n" > "$h/bin/getent"; printf "#!/bin/sh\necho anna\n" > "$h/bin/id"; chmod +x "$h/bin/"*
  g() { PATH="$h/bin:$PATH" RICE_LOCK_HOUR="$1" bash "$2" info greeting; }
  [ "$(g 04 "$1")" = "Доброй ночи, Анна" ] && [ "$(g 05 "$1")" = "Доброе утро, Анна" ] && [ "$(g 10 "$1")" = "Доброе утро, Анна" ] && [ "$(g 11 "$1")" = "Добрый день, Анна" ] &&
  [ "$(g 16 "$1")" = "Добрый день, Анна" ] && [ "$(g 17 "$1")" = "Добрый вечер, Анна" ] && [ "$(g 22 "$1")" = "Добрый вечер, Анна" ] && [ "$(g 23 "$1")" = "Доброй ночи, Анна" ] && [ "$(g 08 "$1")" = "Доброе утро, Анна" ] || exit 1
  printf "#!/bin/sh\necho \"anna:x:1000:1000::/home/anna:/bin/bash\"\n" > "$h/bin/getent"
  [ "$(g 12 "$1")" = "Добрый день, anna" ] || exit 2
  echo 87 > "$h/ps/BAT0/capacity"; echo Charging > "$h/ps/BAT0/status"
  b() { RICE_POWER_SUPPLY="$h/ps" bash "$1" info battery; }
  [ "$(b "$1")" = "Батарея 87%  ·  заряжается" ] || exit 3
  echo Discharging > "$h/ps/BAT0/status"; [ "$(b "$1")" = "Батарея 87%" ] || exit 4
  echo Full > "$h/ps/BAT0/status"; echo 100 > "$h/ps/BAT0/capacity"; [ "$(b "$1")" = "Батарея 100%  ·  заряжена" ] || exit 5
  rm -rf "$h/ps/BAT0"; [ -z "$(b "$1")" ] || exit 6
  ! bash "$1" info nonsense 2>/dev/null' "$RSH" "$D/local/bin/rice-lock"
check "экран блокировки: шаблон hyprlock.conf с карточкой, приветствием и батареей, только известные hyprlock ключи (опечатка показалась бы красным текстом на экране)" python3 -I - "$D/config/themes/templates/hyprlock.conf" <<'PY'
import re, sys
src = open(sys.argv[1], encoding="utf-8").read()
known = {
    "general": {"hide_cursor"},
    "background": {"monitor", "path", "color", "blur_passes", "blur_size", "brightness", "noise", "contrast", "vibrancy"},
    "label": {"monitor", "text", "color", "font_size", "font_family", "position", "halign", "valign"},
    "shape": {"monitor", "size", "color", "rounding", "border_size", "border_color", "position", "halign", "valign"},
    "input-field": {"monitor", "size", "outline_thickness", "rounding", "dots_size", "dots_spacing", "dots_center", "outer_color",
                    "inner_color", "font_color", "check_color", "fail_color", "capslock_color", "fade_on_empty", "placeholder_text",
                    "fail_text", "position", "halign", "valign"},
}
kinds = []
depth = 0
cur = None
for raw in src.splitlines():
    line = raw.strip()
    if not line or line.startswith("#"):
        continue
    m = re.match(r"^([a-z-]+)\s*\{$", line)
    if m and depth == 0:
        cur = m.group(1); kinds.append(cur); depth = 1
        assert cur in known, "неизвестный блок " + cur
        continue
    if line == "}":
        depth = 0; cur = None
        continue
    if depth == 1:
        key = line.split("=")[0].strip()
        if key == "{{LOCKBG}}":
            continue
        assert key in known[cur], "ключ %s не знаком блоку %s" % (key, cur)
assert kinds.count("shape") == 1 and kinds.count("input-field") == 1 and kinds.count("background") == 1 and kinds.count("label") >= 2, kinds
assert "source = ~/.config/fedoraas/hyprlock-clock.conf" in src and "rice-lock info greeting" in src and "rice-lock info battery" in src and "{{LOCKBG}}" in src
assert "#" not in "".join(l for l in src.splitlines() if not l.strip().startswith("#")), "решётка внутри значения: hyprlang примет её за комментарий"
PY
check "Блокировка: кнопка быстрых настроек, лаунчер и SUPER+L зовут rice-lock, а не голый hyprlock" bash -c 'q="$0/config/quickshell"
  grep -q "rice-lock" "$q/QuickSettings.qml" && grep -q "rice-lock" "$q/Launcher.qml" && ! grep -q "setsid -f hyprlock" "$q/QuickSettings.qml" "$q/Launcher.qml" &&
  grep -qF "hl.bind(mod .. \" + L\", hl.dsp.exec_cmd(\"\$HOME/.local/bin/rice-lock\"))" "$0/config/hypr/monochrome.lua" && grep -q "\"SUPER + L\"" "$q/keybinds.json" && grep -q "SUPER+L" "$ALLDOCS"' "$D"
echo "== история буфера (rice-clip, панель SUPER+SHIFT+V), архивы в Thunar =="
CLB="$D/local/bin/rice-clip"
CLT=$(mktemp -d); mkdir -p "$CLT/bin"
printf '#!/bin/sh\n[ "$1" = "--list-types" ] && { cat "$CLIP_TYPES" 2>/dev/null; exit 0; }\n' > "$CLT/bin/wl-paste"
printf '#!/bin/sh\necho "wlcopy $*" >> "$CLIP_CALLS"; cat > "$CLIP_DATA"\n' > "$CLT/bin/wl-copy"
printf '#!/bin/sh\necho "wtype $*" >> "$CLIP_CALLS"\n' > "$CLT/bin/wtype"
printf '#!/bin/sh\necho "{\\"class\\": \\"$CLIP_CLASS\\"}"\n' > "$CLT/bin/hyprctl"
chmod +x "$CLT/bin/"*
export CLT CLB
check "rice-clip: текст и картинка попадают в историю, новые первыми, повтор поднимается наверх без дубля, пустое и бинарное пропускается" bash -c '
  cr() { PATH="$CLT/bin:$PATH" RICE_CLIP_DIR="$CLT/d1" CLIP_TYPES="$CLT/types" python3 -I "$CLB" "$@"; }
  rm -rf "$CLT/d1"; : > "$CLT/types"
  printf "привет\nмир" | cr store text; sleep 0.01; printf "второе" | cr store text; sleep 0.01
  printf "\x89PNG\r\n\x1a\n\0\0\0\rIHDR\0\0\0\x10\0\0\0\x20xx" | cr store image; sleep 0.01
  printf "привет\nмир" | cr store text
  printf "   \n\t" | cr store text; printf "a\0b" | cr store text; printf "не картинка" | cr store image
  [ "$(cr status)" = "on 3" ] || { cr status; exit 1; }
  cr list | python3 -I -c "
import json, sys
d = json.load(sys.stdin); i = d[\"items\"]
assert d[\"ok\"] and not d[\"paused\"] and [x[\"kind\"] for x in i] == [\"text\", \"image\", \"text\"], [x[\"kind\"] for x in i]
assert i[0][\"text\"] == \"привет\nмир\" and i[0][\"lines\"] == 2 and i[2][\"text\"] == \"второе\"
assert i[1][\"w\"] == 16 and i[1][\"h\"] == 32 and i[1][\"path\"].endswith(\".png\")
"' 
check "rice-clip: то, что программа пометила как пароль (passwordManagerHint), не запоминается; пауза и «запоминать снова»" bash -c '
  cr() { PATH="$CLT/bin:$PATH" RICE_CLIP_DIR="$CLT/d2" CLIP_TYPES="$CLT/types" python3 -I "$CLB" "$@"; }
  rm -rf "$CLT/d2"; printf "text/plain\nx-kde-passwordManagerHint\n" > "$CLT/types"
  printf "секрет123" | cr store text; [ "$(cr status)" = "on 0" ] || exit 1
  : > "$CLT/types"; printf "обычный" | cr store text; [ "$(cr status)" = "on 1" ] || exit 2
  cr pause >/dev/null; printf "в паузе" | cr store text; [ "$(cr status)" = "paused 1" ] || exit 3
  cr list | python3 -I -c "import json,sys; assert json.load(sys.stdin)[\"paused\"] is True" || exit 4
  cr resume >/dev/null; printf "после" | cr store text; [ "$(cr status)" = "on 2" ]'
check "rice-clip: лимит записей, удаление одной записи, очистка, неверный номер отвергается, каталог закрыт для других" bash -c '
  cr() { PATH="$CLT/bin:$PATH" RICE_CLIP_DIR="$CLT/d3" RICE_CLIP_MAX=5 CLIP_TYPES="$CLT/types" python3 -I "$CLB" "$@"; }
  rm -rf "$CLT/d3"; : > "$CLT/types"
  for i in 1 2 3 4 5 6 7 8; do printf "запись $i" | cr store text; done
  [ "$(cr status)" = "on 5" ] || exit 1
  cr list | python3 -I -c "import json,sys; t=[x[\"text\"] for x in json.load(sys.stdin)[\"items\"]]; assert t == [\"запись %d\" % n for n in (8,7,6,5,4)], t" || exit 2
  id=$(cr list | python3 -I -c "import json,sys; print(json.load(sys.stdin)[\"items\"][1][\"id\"])")
  cr delete "$id" >/dev/null && [ "$(cr status)" = "on 4" ] || exit 3
  ! cr delete "$id" 2>/dev/null && ! cr delete "../../etc/passwd" 2>/dev/null && ! cr copy "1;rm" 2>/dev/null || exit 4
  [ "$(stat -c %a "$CLT/d3")" = 700 ] || exit 5
  cr clear >/dev/null; [ "$(cr status)" = "on 0" ]'
check "rice-clip copy/paste: кладёт в wl-copy с нужным типом, в обычном окне Ctrl+V, в терминале Ctrl+Shift+V, без wtype только копирует" bash -c '
  cr() { PATH="$CLT/bin:$PATH" RICE_CLIP_DIR="$CLT/d4" CLIP_TYPES="$CLT/types" CLIP_CALLS="$CLT/calls" CLIP_DATA="$CLT/data" CLIP_CLASS="$CLASS" RICE_CLIP_PASTE_DELAY=0 python3 -I "$CLB" "$@"; }
  rm -rf "$CLT/d4" "$CLT/calls"; : > "$CLT/types"; CLASS=firefox
  printf "привет\nмир" | cr store text; id=$(cr list | python3 -I -c "import json,sys; print(json.load(sys.stdin)[\"items\"][0][\"id\"])")
  cr copy "$id" >/dev/null; [ "$(cat "$CLT/data")" = "$(printf "привет\nмир")" ] && grep -qx "wlcopy --type text/plain;charset=utf-8" "$CLT/calls" && ! grep -q wtype "$CLT/calls" || { cat "$CLT/calls"; exit 1; }
  : > "$CLT/calls"; cr paste "$id" | grep -q "вставлено" && grep -qx "wtype -M ctrl -k v -m ctrl" "$CLT/calls" || { cat "$CLT/calls"; exit 2; }
  : > "$CLT/calls"; CLASS=foot cr paste "$id" >/dev/null; grep -qx "wtype -M ctrl -M shift -k v -m shift -m ctrl" "$CLT/calls" || { cat "$CLT/calls"; exit 3; }
  printf "\x89PNG\r\n\x1a\n\0\0\0\rIHDR\0\0\0\x10\0\0\0\x10yy" | cr store image; iid=$(cr list | python3 -I -c "import json,sys; print(json.load(sys.stdin)[\"items\"][0][\"id\"])")
  : > "$CLT/calls"; cr copy "$iid" >/dev/null; grep -qx "wlcopy --type image/png" "$CLT/calls" || { cat "$CLT/calls"; exit 4; }
  rm "$CLT/bin/wtype"; : > "$CLT/calls"; out=$(cr paste "$id"); r=$?; printf "#!/bin/sh\necho \"wtype \$*\" >> \"\$CLIP_CALLS\"\n" > "$CLT/bin/wtype"; chmod +x "$CLT/bin/wtype"
  [ $r = 0 ] && grep -q "wtype" <<<"$out" && grep -q "скопировано" <<<"$out" && ! grep -q "^wtype" "$CLT/calls"'
check "rice-clip watch: запускает два wl-paste --watch (текст и картинки), по TERM гасит оба, если один упал, выходит с ошибкой" bash -c '
  h="$CLT/w"; rm -rf "$h"; mkdir -p "$h/bin"; sl="30.$$"
  printf "#!/bin/sh\necho \"\$*\" >> \"%s/pastes\"\nexec sleep %s\n" "$h" "$sl" > "$h/bin/wl-paste"; chmod +x "$h/bin/wl-paste"
  PATH="$h/bin:$PATH" python3 -I "$CLB" watch & p=$!; sleep 1.2
  [ "$(wc -l < "$h/pastes")" = 2 ] && grep -q "^--type text --watch .*rice-clip store text$" "$h/pastes" && grep -q "^--type image --watch .*rice-clip store image$" "$h/pastes" || { cat "$h/pastes"; kill $p; pkill -x -f "sleep $sl"; exit 1; }
  kill -TERM $p; wait $p 2>/dev/null; sleep 0.5
  if pgrep -x -f "sleep $sl" >/dev/null; then pkill -x -f "sleep $sl"; exit 2; fi
  printf "#!/bin/sh\nif [ \"\$2\" = image ]; then exit 3; fi\nexec sleep %s\n" "$sl" > "$h/bin/wl-paste"
  PATH="$h/bin:$PATH" python3 -I "$CLB" watch; rc=$?; sleep 0.5
  if pgrep -x -f "sleep $sl" >/dev/null; then pkill -x -f "sleep $sl"; exit 4; fi
  [ $rc = 1 ]'
check "rice: служба clip (rice up clip) запускает rice-clip watch под надзором, входит в общий список и в status" bash -c '
  r="$0/rice"; grep -q "^    clip)" "$r" && grep -q "start clip \"\$HOME/.local/bin/rice-clip\" watch" "$r" && grep -qE "^ALL=\"[^\"]* clip " "$r" && grep -q "rice-clip watch" "$r" &&
  grep -q "wtype" "$0/rice-check" && ! grep -rq "cliphist" "$0/../config/hypr/monochrome.lua" "$r" "$0/rice-check"' "$D/local/bin"
check "SUPER+SHIFT+V открывает панель ClipPanel (IPC clip), панель подключена и описана в шпаргалке, старый clip.sh убран" bash -c 'q="$0/config/quickshell"
  grep -qF "hl.bind(mod .. \" + SHIFT + V\", hl.dsp.exec_cmd(\"quickshell ipc call clip toggle\"))" "$0/config/hypr/monochrome.lua" && grep -q "namespace = \"clip\"" "$0/config/hypr/monochrome.lua" &&
  grep -q "target: \"clip\"" "$q/ClipPanel.qml" && grep -q "ClipPanel" "$q/shell.qml" && grep -q "ClipPanel 1.0 ClipPanel.qml" "$q/qmldir" &&
  grep -q "rice-clip" "$q/ClipPanel.qml" && grep -q "\"paste\"" "$q/ClipPanel.qml" && grep -q "\"clear\"" "$q/ClipPanel.qml" && grep -q "\"delete\"" "$q/ClipPanel.qml" && [ ! -e "$0/local/bin/clip.sh" ]' "$D"
check "install.sh: wtype (вставка по клику), thunar-archive-plugin, zip и unzip в списках пакетов, cliphist из COPR больше не нужен" bash -c 'i="$0/install.sh"
  grep -E "^OPTIONAL=" "$i" | grep -qw wtype && grep -E "^APPS=" "$i" | grep -qw thunar-archive-plugin && grep -E "^APPS=" "$i" | grep -qw zip && grep -E "^APPS=" "$i" | grep -qw unzip && grep -E "^APPS=" "$i" | grep -qw file-roller && ! grep -q cliphist "$i"' "$ROOT"
check "README описывает историю буфера и архивы в Thunar" bash -c 'grep -q "rice-clip" "$ALLDOCS" && grep -q "SUPER+SHIFT+V" "$ALLDOCS" && grep -q "thunar-archive-plugin" "$ALLDOCS" && ! grep -q "COPR.*cliphist\|cliphist.*только из COPR" "$ALLDOCS"' "$ROOT"
rm -rf "${CLT:?}"
unset CLT CLB

echo "== мышь и тачпад (страница «Мышь и тачпад») =="
check "rice-settings: мышь и тачпад: умолчания в dump, мусор отвергается, ничего не выбрано — в settings.lua пусто" bash -c 'h="$0/ms"; rm -rf "$h"; mkdir -p "$h/home/.config/fedoraas" "$h/proc/bus/input"; printf "N: Name=\"SYNA Touchpad\"\n" > "$h/proc/bus/input/devices"
  r() { HOME="$h/home" RICE_NO_RELOAD=1 RICE_PROC="$h/proc" bash "$1" "${@:2}"; }
  rsb="$1"; d=$(r "$1" dump); for x in mouse_speed=0 mouse_accel=adaptive mouse_left=0 scroll_speed=1 tp_natural=0 tp_tap=1 tp_dwt=1 tp_clickfinger=0 input_has_touchpad=yes; do printf "%s\n" "$d" | grep -qx "$x" || { echo "нет $x"; exit 1; }; done
  r "$1" apply >/dev/null; ! grep -q "sensitivity\|touchpad\|scroll_factor\|gesture" "$h/home/.config/hypr/settings.lua" || exit 2
  for kv in "mouse_speed 2" "mouse_speed -1.5" "mouse_speed abc" "mouse_speed 0.123" "mouse_accel fast" "mouse_left 2" "scroll_speed 0" "scroll_speed 6" "scroll_speed x" "tp_tap yes" "tp_gesture 1"; do set -- $kv; ! r "$rsb" set "$1" "$2" 2>/dev/null || { echo "принято: $kv"; exit 3; }; done
  rm -rf "$h/proc"; r "$rsb" dump | grep -qx "input_has_touchpad=no"' "$RSH" "$RS"
check "rice-settings: мышь и тачпад: значения попадают в settings.lua как hl.config, жеста нет (ключ tp_gesture убран), всё в try" bash -c 'h="$0/ms2"; rm -rf "$h"; mkdir -p "$h/home/.config/fedoraas"
  r() { HOME="$h/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }; f="$h/home/.config/hypr/settings.lua"
  r "$1" set mouse_speed -0.25 && r "$1" set mouse_accel flat && r "$1" set mouse_left 1 && r "$1" set scroll_speed 1.50 && r "$1" set tp_natural 1 && r "$1" set tp_tap 0 && r "$1" set tp_dwt 0 && r "$1" set tp_clickfinger 1 || exit 1
  for w in "sensitivity = -0.25" "accel_profile = \"flat\"" "left_handed = true" "scroll_factor = 1.5, touchpad = { scroll_factor = 1.5 }" "natural_scroll = true" "[\"tap-to-click\"] = false" "disable_while_typing = false" "clickfinger_behavior = true"; do grep -qF -- "$w" "$f" || { echo "нет: $w"; exit 2; }; done
  ! grep -v "^try(\|^local function try\|^--" "$f" | grep -q . || exit 3
  r "$1" set mouse_speed 0.00 && grep -qF "sensitivity = 0 " "$f" || exit 4
  ! grep -q "gesture" "$f" || exit 5' "$RSH" "$RS"
check "rice-settings: reset input возвращает умолчания Hyprland и чистит только свои ключи" bash -c 'h="$0/ms3"; rm -rf "$h"; mkdir -p "$h/home/.config/fedoraas"
  r() { HOME="$h/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }; c="$h/home/.config/fedoraas/settings.conf"
  r "$1" set blur 0 && r "$1" set mouse_left 1 && r "$1" set tp_natural 1 && r "$1" set scroll_speed 2 && r "$1" reset input || exit 1
  grep -qx "blur=0" "$c" && ! grep -q "mouse_\|tp_\|scroll_speed" "$c" && ! grep -q "scroll_factor\|natural_scroll" "$h/home/.config/hypr/settings.lua"' "$RSH" "$RS"
check "Quickshell: страница «Мышь и тачпад» подключена к окну настроек и пишет только через rice-settings" bash -c '
  q="$0"; for w in mouse_speed mouse_accel mouse_left scroll_speed tp_natural tp_tap tp_dwt tp_clickfinger input_has_touchpad "\"reset\", \"input\""; do grep -q -- "$w" "$q/SettingsMouse.qml" || { echo "нет $w"; exit 1; }; done
  grep -q "SettingsMouse" "$q/Settings.qml" && grep -q "SettingsMouse" "$q/qmldir" && grep -q "id: \"mouse\"" "$q/Settings.qml"' "$D/config/quickshell"
check "README описывает страницу «Мышь и тачпад» и приоритет user.lua" bash -c 'grep -q "^## Мышь и тачпад" "$ALLDOCS" && grep -q "клик двумя и тремя пальцами" "$ALLDOCS"' "$ROOT"

echo "== запись экрана (rec, SUPER+ALT+R) =="
RECB="$D/local/bin/rec"
RECT=$(mktemp -d)
mkdir -p "$RECT/bin"
printf '%s\n' '#!/bin/bash' 'echo "$*" >> "$RECT/wf.args"' 'f=; while [ $# -gt 0 ]; do case "$1" in -f) f=$2; shift ;; esac; shift; done' "trap 'echo data > \"\$f\"; exit 0' INT TERM" 'while :; do sleep 0.1; done' > "$RECT/bin/wf-recorder"
printf '%s\n' '#!/bin/sh' '[ -n "$SLURP_CANCEL" ] && exit 1' 'echo "10,20 300x200"' > "$RECT/bin/slurp"
printf '%s\n' '#!/bin/sh' 'echo "$*" >> "$RECT/pactl.log"' 'case "$1" in get-default-sink) echo alsa_out ;; get-default-source) echo alsa_in ;; load-module) [ -n "$PACTL_FAIL" ] && case "$*" in *"$PACTL_FAIL"*) exit 1 ;; esac; n=$(cat "$RECT/mod.n" 2>/dev/null || echo 40); n=$((n + 1)); echo $n > "$RECT/mod.n"; echo $n ;; esac' > "$RECT/bin/pactl"
printf '%s\n' '#!/bin/sh' 'printf "Monitor DP-1 (ID 0):\n\tfocused: no\nMonitor eDP-1 (ID 1):\n\tfocused: yes\n"' > "$RECT/bin/hyprctl"
printf '%s\n' '#!/bin/sh' 'echo "$*" >> "$RECT/notify.log"' > "$RECT/bin/notify-send"
chmod +x "$RECT"/bin/*
rec() { RECT="$RECT" HOME="$RECT/home" PATH="$RECT/bin:$PATH" RICE_REC_STATE="$RECT/st" RICE_REC_DIR="$RECT/vid" RICE_REC_BIN="${RICE_REC_BIN:-$RECT/bin/wf-recorder}" RICE_REC_SLURP="$RECT/bin/slurp" RICE_REC_PACTL="$RECT/bin/pactl" RICE_REC_HYPRCTL="$RECT/bin/hyprctl" bash "$RECB" "$@"; }
recreset() { rec stop >/dev/null 2>&1; rm -rf "$RECT/st" "$RECT/vid" "$RECT/wf.args" "$RECT/pactl.log" "$RECT/notify.log" "$RECT/mod.n"; }
export -f rec recreset
export RECB
check "rec: область со звуком системы: wf-recorder получает область, mp4 в папке роликов и звук монитора колонок; status и waybar видят запись; повторный toggle сохраняет файл" bash -c '
  RECT="$0"; RECB="$1"; recreset
  RICE_REC_AUDIO=system rec toggle region; a=$(cat "$RECT/wf.args")
  case "$a" in *"-g 10,20 300x200"*) ;; *) echo "нет области: $a"; exit 1 ;; esac
  case "$a" in *"--audio=alsa_out.monitor"*) ;; *) echo "нет звука системы: $a"; exit 2 ;; esac
  case "$a" in *"$RECT/vid/"*".mp4"*) ;; *) echo "нет файла: $a"; exit 3 ;; esac
  rec status | grep -q "^recording " || exit 4
  j=$(rec waybar); case "$j" in *"●"*"\"class\":\"rec\""*) ;; *) echo "waybar: $j"; exit 5 ;; esac
  printf "%s" "$j" | python3 -c "import json,sys; d=json.load(sys.stdin); assert d[\"class\"]==\"rec\" and \"00:0\" in d[\"text\"]" || exit 6
  rec toggle region; ! rec status >/dev/null || exit 7
  f=$(ls "$RECT"/vid/*.mp4) && [ -s "$f" ] || exit 8
  grep -q "Запись сохранена" "$RECT/notify.log" || exit 9
  [ "$(rec waybar)" = "{\"text\":\"\",\"class\":\"idle\"}" ]' "$RECT" "$RECB"
check "rec: весь экран берёт тот монитор, где фокус (focused: yes), без slurp" bash -c '
  RECT="$0"; RECB="$1"; recreset
  SLURP_CANCEL=1 RICE_REC_AUDIO=none rec toggle full; a=$(cat "$RECT/wf.args")
  case "$a" in *"-o eDP-1"*) ;; *) echo "не тот экран: $a"; exit 1 ;; esac
  case "$a" in *"-g "*|*"--audio"*) echo "лишнее: $a"; exit 2 ;; esac
  rec stop; ! rec status >/dev/null' "$RECT" "$RECB"
check "rec: звук «микрофон» берёт источник по умолчанию, «без звука» ничего не просит, мусор в rec_audio означает «система»" bash -c '
  RECT="$0"; RECB="$1"; recreset
  RICE_REC_AUDIO=mic rec toggle full; grep -q -- "--audio=alsa_in" "$RECT/wf.args" || exit 1; rec stop
  recreset; RICE_REC_AUDIO=bogus rec toggle full; grep -q -- "--audio=alsa_out.monitor" "$RECT/wf.args" || exit 2; rec stop' "$RECT" "$RECB"
check "rec: звук «оба»: создаётся смесь rice_rec с двумя связками, пишется её монитор, после остановки всё выгружено в обратном порядке" bash -c '
  RECT="$0"; RECB="$1"; recreset
  RICE_REC_AUDIO=both rec toggle full; grep -q -- "--audio=rice_rec.monitor" "$RECT/wf.args" || { cat "$RECT/wf.args"; exit 1; }
  [ "$(grep -c "^load-module" "$RECT/pactl.log")" = 3 ] && grep -q "module-null-sink sink_name=rice_rec" "$RECT/pactl.log" && grep -q "module-loopback source=alsa_out.monitor sink=rice_rec" "$RECT/pactl.log" && grep -q "module-loopback source=alsa_in sink=rice_rec" "$RECT/pactl.log" || exit 2
  rec stop; u=$(grep "^unload-module" "$RECT/pactl.log" | tr "\n" " "); [ "$u" = "unload-module 43 unload-module 42 unload-module 41 " ] || { echo "выгрузка: $u"; exit 3; }
  [ ! -e "$RECT/st/mods" ]' "$RECT" "$RECB"
check "rec: звук «оба»: если одна связка не поднялась, это видно (уведомление, что именно потеряно); если не поднялась ни одна, смесь убирается и запись идёт без звука" bash -c '
  RECT="$0"; RECB="$1"; recreset
  PACTL_FAIL="source=alsa_in" RICE_REC_AUDIO=both rec toggle full
  grep -q -- "--audio=rice_rec.monitor" "$RECT/wf.args" && grep -q "не удалось подключить: микрофон" "$RECT/notify.log" || { cat "$RECT/notify.log" "$RECT/wf.args"; exit 1; }
  rec stop; [ "$(grep -c "^unload-module" "$RECT/pactl.log")" = 2 ] || exit 2
  recreset; PACTL_FAIL="module-loopback" RICE_REC_AUDIO=both rec toggle full
  ! grep -q -- "--audio" "$RECT/wf.args" && grep -q "ни звук системы, ни микрофон" "$RECT/notify.log" || { cat "$RECT/notify.log" "$RECT/wf.args"; exit 3; }
  [ "$(grep -c "^unload-module" "$RECT/pactl.log")" = 1 ] && [ ! -e "$RECT/st/mods" ]' "$RECT" "$RECB"
check "rec: нет wf-recorder или отменён выбор области: понятное сообщение или тишина, процесса нет, состояния нет" bash -c '
  RECT="$0"; RECB="$1"; recreset
  SLURP_CANCEL=1 RICE_REC_AUDIO=none rec toggle region; r=$?; [ $r = 0 ] && ! rec status >/dev/null && [ ! -s "$RECT/wf.args" ] || exit 1
  RICE_REC_BIN="$RECT/нет" rec start full 2>/dev/null; r=$?; [ $r = 1 ] && grep -q "wf-recorder" "$RECT/notify.log" || exit 2
  rec start nonsense 2>/dev/null; [ $? = 2 ]' "$RECT" "$RECB"
check "rec: уже идущую запись второй start не дублирует; stop без записи ничего не ломает" bash -c '
  RECT="$0"; RECB="$1"; recreset
  RICE_REC_AUDIO=none rec start full; RICE_REC_AUDIO=none rec start full; [ "$(wc -l < "$RECT/wf.args")" = 1 ] || exit 1
  grep -q "уже идёт" "$RECT/notify.log" || exit 2
  rec stop; rec stop; ! rec status >/dev/null' "$RECT" "$RECB"
check "rec: подключён везде: бинды SUPER+ALT+R и SUPER+ALT+SHIFT+R, шпаргалка, модуль Waybar (сигнал 11, в modules-right и в каталоге панели), стиль, wf-recorder в установщике и rice-check" bash -c '
  d="$0"; grep -q "ALT + R\", hl.dsp.exec_cmd(\"\$HOME/.local/bin/rec toggle region\")" "$d/config/hypr/monochrome.lua" && grep -q "ALT + SHIFT + R\", hl.dsp.exec_cmd(\"\$HOME/.local/bin/rec toggle full\")" "$d/config/hypr/monochrome.lua" || exit 1
  for k in "SUPER + ALT + R" "SUPER + ALT + SHIFT + R"; do jq -e --arg k "$k" "[.[].items[].keys] | index(\$k)" "$d/config/quickshell/keybinds.json" >/dev/null || { echo "шпаргалка: $k"; exit 2; }; done
  jq -e ".\"custom/rec\".signal == 11 and (.\"modules-right\" | index(\"custom/rec\")) and (.\"custom/rec\".\"on-click\" | test(\"rec stop\")) and (.\"custom/rec\".exec | test(\"rec waybar\"))" "$d/config/waybar/config.jsonc" >/dev/null || exit 3
  grep -q "^custom/rec|" "$d/local/bin/rice-settings" && grep -q "^DEF_RIGHT=\"custom/rec," "$d/local/bin/rice-settings" || exit 4
  grep -q "#custom-rec" "$d/config/themes/templates/waybar-style.css" || exit 5
  grep -q "wf-recorder" "$d/../install.sh" && grep -q "dep wf-recorder" "$d/local/bin/rice-check" || exit 6
  grep -q "RTMIN+11" "$d/local/bin/rec"' "$D"
check "rice-settings: rec_audio: умолчание system, допустимы none/system/mic/both, мусор отвергается, reset rec возвращает, страница «Мониторы» показывает выбор" bash -c 'h="$0/rs"; rm -rf "$h"; mkdir -p "$h/home/.config/fedoraas"
  r() { HOME="$h/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }; rsb="$1"
  r "$rsb" dump | grep -qx "rec_audio=system" || exit 1
  for v in none mic both system; do r "$rsb" set rec_audio $v && [ "$(r "$rsb" get rec_audio)" = $v ] || exit 2; done
  ! r "$rsb" set rec_audio loud 2>/dev/null || exit 3
  r "$rsb" set rec_audio mic && r "$rsb" reset rec && r "$rsb" dump | grep -qx "rec_audio=system" || exit 4
  grep -q "rec_audio" "$2/SettingsMonitors.qml" && grep -q "wf-recorder" "$2/SettingsMonitors.qml"' "$RECT" "$RS" "$D/config/quickshell"
recreset; rm -rf "${RECT:?}"

echo "== rice report (диагностика одним файлом) =="
RPB="$D/local/bin/rice-report"
RPT=$(mktemp -d)
mkdir -p "$RPT/bin" "$RPT/home/.config/fedoraas" "$RPT/home/.config/hypr" "$RPT/run/hypr/sig"
printf '%s\n' '#!/bin/sh' 'case "$1" in configerrors) echo "$HOME/.config/hypr/monochrome.lua:152: hl.window_rule: boom" ;; monitors) printf "Monitor eDP-1 (ID 0):\n\t2560x1600@165.0 at 0x0\n\tdescription: Секретная панель\n\tserial: XYZ123\n\tscale: 1.00\n" ;; version) echo "Hyprland 9.9.9 built from branch main" ;; esac' > "$RPT/bin/hyprctl"
printf '%s\n' '#!/bin/sh' 'cat > "$RPT_COPY"' > "$RPT/bin/wl-copy"
chmod +x "$RPT/bin/"*
printf 'blur=0\nwifi_password=hunter2\nmouse_left=1\n' > "$RPT/home/.config/fedoraas/settings.conf"
printf -- '-- свой конфиг\nhl.monitor({ output = "eDP-1", mode = "2560x1600@165" })\n' > "$RPT/home/.config/hypr/user.lua"
printf 'INFO всё хорошо\nERR: не вышло с правилом\nINFO ещё раз\n' > "$RPT/run/hypr/sig/hyprland.log"
rpt() { HOME="$RPT/home" XDG_RUNTIME_DIR="$RPT/run" HYPRLAND_INSTANCE_SIGNATURE=sig RPT_COPY="$RPT/copied" PATH="$RPT/bin:$PATH" bash "$RPB" "$@"; }
export -f rpt; export RPT RPB
check "rice-report --stdout: есть ошибки конфига Hyprland и настройки, домашняя папка спрятана, пароль, серийник и описание экрана не попадают, user.lua без комментариев" bash -c '
  o=$(rpt --stdout) || exit 1
  for w in "== Hyprland: ошибки конфига ==" "== службы райса ==" "== rice-check ==" "== пакеты ==" "== настройки (settings.conf) ==" "== user.lua ==" "Hyprland: экраны"; do printf "%s\n" "$o" | grep -qF -- "$w" || { echo "нет раздела: $w"; exit 2; }; done
  printf "%s\n" "$o" | grep -qF "~/.config/hypr/monochrome.lua:152: hl.window_rule: boom" || { echo "ошибка конфига не там или не спрятан путь"; exit 3; }
  ! printf "%s\n" "$o" | grep -qF "$RPT/home" || { echo "домашняя папка в тексте"; exit 4; }
  printf "%s\n" "$o" | grep -qx "blur=0" && printf "%s\n" "$o" | grep -qx "mouse_left=1" || exit 5
  ! printf "%s\n" "$o" | grep -qiE "hunter2|wifi_password|XYZ123|Секретная" || { echo "утекло лишнее"; exit 6; }
  printf "%s\n" "$o" | grep -qF "2560x1600@165.0" && printf "%s\n" "$o" | grep -qF "hl.monitor({ output = \"eDP-1\"" && ! printf "%s\n" "$o" | grep -qF "свой конфиг" || exit 7
  printf "%s\n" "$o" | grep -qF "ERR: не вышло с правилом" && ! printf "%s\n" "$o" | grep -qF "INFO всё хорошо" || { echo "лог Hyprland не отфильтрован"; exit 8; }'
check "rice-report: без аргументов пишет файл и называет путь; --copy кладёт тот же текст в буфер; чужой параметр отвергается, пустой лог и конфиг не ломают отчёт" bash -c '
  rm -f "$RPT/copied" "$RPT/home/rice-report.txt"
  m=$(rpt --copy) || exit 1
  [ -s "$RPT/home/rice-report.txt" ] && printf "%s\n" "$m" | grep -q "~/rice-report.txt" || { echo "нет файла: $m"; exit 2; }
  cmp -s "$RPT/home/rice-report.txt" "$RPT/copied" || exit 3
  rpt --nonsense 2>/dev/null; [ $? = 2 ] || exit 4
  rm -rf "$RPT/home/.config" "$RPT/run/hypr"; o=$(rpt --stdout) && printf "%s\n" "$o" | grep -q "(файла нет" && printf "%s\n" "$o" | grep -q "(лога нет)"'
check "rice-report: секреты не утекают: user.lua без строк с паролями и токенами, в процессах нет командных строк, «пароль=значение» закрывается, нет hostname не мешает" bash -c '
  mkdir -p "$RPT/home/.config/hypr" "$RPT/home/.config/fedoraas" "$RPT/run/hypr/sig"
  printf "%s\n" "hl.env(\"API_TOKEN\", \"abc123tok\")" "hl.monitor({ output = \"eDP-1\" })" "local wifi_psk = \"hunter9\"" > "$RPT/home/.config/hypr/user.lua"
  printf "blur=0\nmy_api_key=zzz999\nnote=password: letmein\n" > "$RPT/home/.config/fedoraas/settings.conf"
  # процесс с «своим» именем (скрипт, а не копия sleep: в новых дистрибутивах sleep это ссылка на общий бинарник coreutils)
  printf "%s\n" "#!/bin/sh" "while :; do sleep 1; done" > "$RPT/bin/rice-sleeper"; chmod +x "$RPT/bin/rice-sleeper"
  "$RPT/bin/rice-sleeper" 31 & sp=$!; sleep 0.3
  o=$(rpt --stdout); kill $sp 2>/dev/null
  printf "%s\n" "$o" | grep -qF "hl.monitor({ output = \"eDP-1\" })" || { echo "user.lua пропал целиком"; exit 1; }
  ! printf "%s\n" "$o" | grep -qE "abc123tok|hunter9|zzz999|letmein" || { echo "секрет в отчёте"; exit 2; }
  printf "%s\n" "$o" | grep -q "rice-sleeper" || { echo "процесс не виден в отчёте"; exit 3; }
  ! printf "%s\n" "$o" | grep -qE "rice-sleeper[[:space:]]+31" || { echo "командная строка процесса в отчёте"; exit 3; }
  printf "%s\n" "$o" | grep -q "== процессы райса ==" || exit 4
  # страховка второго прохода: после «пароль=», «token:», «Authorization:» закрывается вся остальная строка; Bearer без двоеточия и пароль в адресе тоже
  printf "%s\n" "ERR старт" "ERR: вход не вышел, password=abcdef-secret rest" "ERR GET /x Authorization: Bearer abc123-bearer-tok" "ERR using Bearer lonebearer77 for call" \
    "ERR {\"password\": \"with space secret\", \"user\": \"x\"}" "ERR fetch https://bob:s3cr3tpw@example.org/x" > "$RPT/run/hypr/sig/hyprland.log"
  o=$(rpt --stdout)
  printf "%s\n" "$o" | grep -qF "password=***" && printf "%s\n" "$o" | grep -q "ERR старт" && printf "%s\n" "$o" | grep -q "example.org" || { echo "лишнее закрыто или не закрыто"; exit 5; }
  ! printf "%s\n" "$o" | grep -qE "abcdef-secret|abc123-bearer-tok|lonebearer77|with space secret|s3cr3tpw" || { printf "%s\n" "$o" | grep -E "abcdef|bearer|space|s3cr3"; exit 6; }' _
check "rice-report: --copy сообщает о неудаче wl-copy и о его отсутствии, --stdout --copy тоже копирует, таймаут команды не вешает отчёт" bash -c '
  rm -f "$RPT/copied"
  o=$(rpt --stdout --copy 2>"$RPT/err") || exit 1
  [ -s "$RPT/copied" ] && grep -q "скопирован" "$RPT/err" && printf "%s\n" "$o" | grep -q "== пакеты ==" || { echo "stdout+copy не скопировал"; exit 2; }
  printf "%s\n" "#!/bin/sh" "cat >/dev/null; exit 1" > "$RPT/bin/wl-copy"
  rpt --copy >/dev/null 2>"$RPT/err"; rc=$?
  [ "$rc" = 1 ] && grep -q "не удалось скопировать" "$RPT/err" || { echo "тихий отказ wl-copy: rc=$rc $(cat "$RPT/err")"; exit 3; }
  printf "%s\n" "#!/bin/sh" "cat > \"\$RPT_COPY\"" > "$RPT/bin/wl-copy"
  # зависший rice-check обрывается по таймауту с пометкой, а остальной отчёт цел
  mkdir -p "$RPT/rbin"; cp "$RPB" "$RPT/rbin/rice-report"
  printf "%s\n" "#!/bin/sh" "sleep 20" > "$RPT/rbin/rice-check"; chmod +x "$RPT/rbin/rice-check"
  o=$(RICE_REPORT_CHECK_TO=1 HOME="$RPT/home" XDG_RUNTIME_DIR="$RPT/run" PATH="$RPT/bin:$PATH" bash "$RPT/rbin/rice-report" --stdout)
  printf "%s\n" "$o" | grep -q "прервано по времени: 1 с" && printf "%s\n" "$o" | grep -q "== пакеты ==" || { echo "нет пометки о таймауте"; exit 4; }' _
check "rice report подключён: команда rice, кнопка на странице «Здоровье», README" bash -c '
  d="$0"; grep -q "report) shift; exec \"\$HOME/.local/bin/rice-report\"" "$d/local/bin/rice" && grep -q "rice-report" "$d/config/quickshell/SettingsHealth.qml" && grep -q "\"--copy\"" "$d/config/quickshell/SettingsHealth.qml" || exit 1
  grep -q "rice report" "$ALLDOCS"' "$D"
rm -rf "${RPT:?}"
unset RPT RPB

echo "== приложения по умолчанию (rice-defaults, страница «Приложения») =="
RDB="$D/local/bin/rice-defaults"
RDT=$(mktemp -d)
mkdir -p "$RDT/apps" "$RDT/bin"
mkdesk() { printf '[Desktop Entry]\nType=Application\nName=%s\nExec=x\nMimeType=%s\n%b' "$2" "$3" "${4:-}" > "$RDT/apps/$1.desktop"; }
mkdesk firefox Firefox "text/html;x-scheme-handler/http;x-scheme-handler/https;"
mkdesk chromium Chromium "text/html;x-scheme-handler/https;"
mkdesk thunar Thunar "inode/directory;"
mkdesk mpv mpv "video/mp4;audio/mpeg;video/webm;"
mkdesk mousepad Mousepad "text/plain;"
mkdesk vim Vim "text/plain;" "Terminal=true\n"
mkdesk secret Hidden "text/plain;" "NoDisplay=true\n"
mkdesk loupe Loupe "image/png;image/jpeg;"
printf '%s\n' '#!/bin/sh' 'db="$RDT/mime.db"; touch "$db"' 'case "$1" in' ' query) grep "^$3=" "$db" | tail -n1 | cut -d= -f2- ;;' ' default) a="$2"; shift 2; for m in "$@"; do grep -v "^$m=" "$db" > "$db.n"; echo "$m=$a" >> "$db.n"; mv "$db.n" "$db"; done ;;' 'esac' > "$RDT/bin/xdg-mime"
chmod +x "$RDT/bin/xdg-mime"
printf 'x-scheme-handler/https=firefox.desktop\nimage/png=loupe.desktop\ntext/plain=old-editor.desktop\n' > "$RDT/mime.db"
rdc() { RDT="$RDT" RICE_DEFAULTS_XDG="$RDT/bin/xdg-mime" RICE_DEFAULTS_APPDIRS="$RDT/apps" LANG=en_US.UTF-8 python3 "$RDB" "$@"; }
export -f rdc; export RDT RDB
check "rice-defaults list: восемь строк, у каждой подходящие программы (без скрытых и терминальных), текущая отмечена, ручное назначение вне списка не теряется" bash -c '
  o=$(rdc list) || exit 1
  [ "$(printf "%s\n" "$o" | grep -c "^row|")" = 8 ] || { echo "строк не 8"; exit 2; }
  printf "%s\n" "$o" | grep -qx "row|browser|Браузер (ссылки)|firefox.desktop|Firefox" || { echo "браузер"; exit 3; }
  printf "%s\n" "$o" | grep -qx "app|browser|firefox.desktop|Firefox" && printf "%s\n" "$o" | grep -qx "app|browser|chromium.desktop|Chromium" || exit 4
  ! printf "%s\n" "$o" | grep -q "app|browser|thunar" && printf "%s\n" "$o" | grep -qx "app|files|thunar.desktop|Thunar" || exit 5
  ! printf "%s\n" "$o" | grep -qE "^app[|]text[|](vim|secret)[.]desktop" || { echo "лишнее в тексте"; exit 6; }
  printf "%s\n" "$o" | grep -qx "app|text|old-editor.desktop|old-editor" && printf "%s\n" "$o" | grep -qx "app|text|mousepad.desktop|Mousepad" || { echo "текст"; exit 7; }
  printf "%s\n" "$o" | grep -qx "row|pdf|PDF||" || { echo "pdf без программы"; exit 8; }'
check "rice-defaults set: назначает все типы строки одной командой xdg-mime и проверяет результат; get видит; чужое и нелепое отвергается" bash -c '
  rdc set browser chromium.desktop >/dev/null || exit 1
  for m in x-scheme-handler/http x-scheme-handler/https text/html; do [ "$("$RDT/bin/xdg-mime" query default $m)" = chromium.desktop ] || { echo "не назначен $m"; exit 2; }; done
  [ "$(rdc get browser)" = chromium.desktop ] || exit 3
  rdc set video mpv.desktop >/dev/null && [ "$("$RDT/bin/xdg-mime" query default video/webm)" = mpv.desktop ] || exit 4
  rdc set browser nonexist.desktop 2>/dev/null; [ $? = 1 ] || exit 5
  rdc set browser "firefox" 2>/dev/null; [ $? = 2 ] || exit 6
  rdc set nonsense firefox.desktop 2>/dev/null; [ $? = 2 ] || exit 7
  rdc set browser "../x.desktop" 2>/dev/null; [ $? = 2 ] || exit 8
  [ "$(rdc get browser)" = chromium.desktop ]'
check "rice-defaults: скрытый (NoDisplay) .desktop в пользовательской папке прячет и системный с тем же именем; ошибка xdg-mime показывается" bash -c '
  rdc set browser firefox.desktop >/dev/null || exit 9
  mkdir -p "$RDT/hid"; printf "[Desktop Entry]\nType=Application\nName=Chromium\nNoDisplay=true\nMimeType=text/html;\n" > "$RDT/hid/chromium.desktop"
  o=$(RICE_DEFAULTS_XDG="$RDT/bin/xdg-mime" RICE_DEFAULTS_APPDIRS="$RDT/hid:$RDT/apps" LANG=en_US.UTF-8 python3 "$RDB" list) || exit 1
  ! printf "%s\n" "$o" | grep -q "chromium.desktop" && printf "%s\n" "$o" | grep -qx "app|browser|firefox.desktop|Firefox" || { echo "скрытое вылезло из системной папки"; exit 2; }
  printf "%s\n" "#!/bin/sh" "echo \"xdg-mime: ошибка записи mimeapps.list\" >&2; exit 4" > "$RDT/bin/xdg-bad"; chmod +x "$RDT/bin/xdg-bad"
  m=$(RICE_DEFAULTS_XDG="$RDT/bin/xdg-bad" RICE_DEFAULTS_APPDIRS="$RDT/apps" python3 "$RDB" set browser firefox.desktop 2>&1); r=$?
  [ "$r" = 1 ] && printf "%s\n" "$m" | grep -q "ошибка записи mimeapps.list"' _
check "rice-defaults set: если xdg-mime не сохранил выбор, это ошибка, а не «готово»" bash -c '
  printf "%s\n" "#!/bin/sh" "[ \"\$1\" = query ] && echo firefox.desktop; exit 0" > "$RDT/bin/xdg-lazy"; chmod +x "$RDT/bin/xdg-lazy"
  RICE_DEFAULTS_XDG="$RDT/bin/xdg-lazy" RICE_DEFAULTS_APPDIRS="$RDT/apps" python3 "$RDB" set browser chromium.desktop 2>&1 | grep -q "не сохранилось"'
check "страница «Приложения» подключена: rice-defaults list|set, Settings.qml, qmldir, README; установщик назначает программы по умолчанию один раз" bash -c '
  q="$0/config/quickshell"; for w in "\"list\"" "\"set\"" "rice-defaults" "mimeapps.list"; do grep -q -- "$w" "$q/SettingsDefaults.qml" || { echo "нет $w"; exit 1; }; done
  grep -q "SettingsDefaults 1.0 SettingsDefaults.qml" "$q/qmldir" && grep -q "id: \"defaults\"" "$q/Settings.qml" && grep -q "SettingsDefaults {" "$q/Settings.qml" || exit 2
  grep -q "rice-defaults" "$ALLDOCS" && grep -q "mime-set" "$0/../install.sh"' "$D"
rm -rf "${RDT:?}"
unset RDT RDB

echo "== яркость внешнего монитора (rice-ddc, Fn+F5/F6) =="
DDB="$D/local/bin/rice-ddc"
DDT=$(mktemp -d)
mkdir -p "$DDT/bin" "$DDT/home/.local/bin" "$DDT/cache"
printf '%s\n' '#!/bin/bash' 'echo "$*" >> "$DDT/ddc.log"' 'if [ "$1" = detect ]; then' '  printf "Display 1\n   I2C bus:             /dev/i2c-5\n   DRM connector:       card1-DP-1\n   Monitor:             DEL:Test\n\nDisplay 2\n   I2C bus:             /dev/i2c-7\n   DRM connector:       card1-HDMI-A-1\n"' '  exit 0' 'fi' 'bus=$2; cmd=$3' 'case "$cmd" in' '  getvcp) [ -s "$DDT/vcp.$bus" ] || exit 1; echo "VCP 10 C $(cat "$DDT/vcp.$bus")" ;;' '  setvcp) echo "$5 $(cat "$DDT/max.$bus")" > "$DDT/vcp.$bus"; echo "$5" > "$DDT/last.$bus" ;;' 'esac' > "$DDT/bin/ddcutil"
chmod +x "$DDT/bin/ddcutil"
reset_ddc() { rm -f "$DDT"/ddc.log "$DDT"/last.* "$DDT"/cache/*; echo 100 > "$DDT/max.5"; echo 255 > "$DDT/max.7"; echo "45 100" > "$DDT/vcp.5"; echo "128 255" > "$DDT/vcp.7"; }
ddc() { DDT="$DDT" RICE_DDC_BIN="${RICE_DDC_BIN:-$DDT/bin/ddcutil}" RICE_DDC_CACHE="$DDT/cache" bash "$DDB" "$@"; }
export -f ddc reset_ddc; export DDT DDB
check "rice-ddc: яркость читается в процентах по имени экрана из Hyprland (разные максимумы), у встроенного и неизвестного экрана её нет" bash -c '
  reset_ddc
  [ "$(ddc get DP-1)" = 45 ] && [ "$(ddc get HDMI-A-1)" = 50 ] || { echo "get: $(ddc get DP-1) $(ddc get HDMI-A-1)"; exit 1; }
  ddc ok DP-1 && ddc ok HDMI-A-1 || exit 2
  ! ddc ok eDP-1 && ! ddc get eDP-1 && ! ddc ok "" || exit 3
  [ "$(grep -c "^detect" "$DDT/ddc.log")" -le 2 ] || { echo "detect зовётся каждый раз"; exit 4; }' 
check "rice-ddc: step и set выставляют значение с учётом максимума, не выходят за 0..100, лишнего экрана не трогают" bash -c '
  reset_ddc
  [ "$(ddc step DP-1 +5)" = 50 ] && [ "$(cat "$DDT/last.5")" = 50 ] || { echo "step +5"; exit 1; }
  [ "$(ddc set HDMI-A-1 100)" = 100 ] && [ "$(cat "$DDT/last.7")" = 255 ] || { echo "set 100: $(cat "$DDT/last.7")"; exit 2; }
  ddc set DP-1 3 >/dev/null; [ "$(ddc step DP-1 -5)" = 0 ] && [ "$(cat "$DDT/last.5")" = 0 ] || { echo "ниже нуля: $(cat "$DDT/last.5")"; exit 3; }
  ddc set DP-1 98 >/dev/null; [ "$(ddc step DP-1 +5)" = 100 ] && [ "$(cat "$DDT/last.5")" = 100 ] || exit 4
  [ "$(cat "$DDT/last.7")" = 255 ] || exit 5
  ddc set DP-1 abc 2>/dev/null; [ $? = 2 ] || exit 6
  ddc step DP-1 5 2>/dev/null; [ $? = 2 ] || exit 7
  rm -f "$DDT/last.5"; ddc step eDP-1 +5 2>/dev/null; [ $? = 1 ] && [ ! -e "$DDT/last.5" ]'
check "rice-ddc: нет ddcutil или экран не отвечает: отказ с понятным кодом, ничего не выставляется; занятая шина: код 3 без ожидания" bash -c '
  reset_ddc
  RICE_DDC_BIN="$DDT/нет" ddc ok DP-1 2>/dev/null; [ $? = 1 ] || exit 1
  : > "$DDT/vcp.5"; ddc step DP-1 +5 2>/dev/null; [ $? = 1 ] && [ ! -e "$DDT/last.5" ] || exit 2
  reset_ddc
  ( exec 8>"$DDT/cache/rice-ddc.map.lock"; flock 8; sleep 3 ) & sleep 0.4
  ddc step DP-1 +5 >/dev/null 2>&1; r=$?; [ ! -e "$DDT/last.5" ] || { kill %1 2>/dev/null; exit 3; }
  kill %1 2>/dev/null; wait 2>/dev/null; [ "$r" = 3 ]'
check "rice-ddc setup: модуль i2c-dev при каждой загрузке и правило udev с uaccess (без групп и перезахода), через sudo" bash -c '
  mkdir -p "$DDT/sb"; printf "%s\n" "#!/bin/sh" "if [ \"\$1\" = tee ]; then cat > \"$DDT/tee.\$(basename \"\$2\")\"; else echo \"\$*\" >> \"$DDT/sudo.log\"; fi" > "$DDT/sb/sudo"; chmod +x "$DDT/sb/sudo"
  PATH="$DDT/sb:$PATH" DDT="$DDT" RICE_DDC_BIN="$DDT/bin/ddcutil" RICE_DDC_CACHE="$DDT/cache" bash "$DDB" setup >/dev/null || exit 1
  grep -qx "i2c-dev" "$DDT/tee.i2c-dev.conf" && grep -q "uaccess" "$DDT/tee.45-rice-i2c.rules" && grep -q "i2c-\[0-9\]" "$DDT/tee.45-rice-i2c.rules" || exit 2
  grep -q "modprobe i2c-dev" "$DDT/sudo.log" && grep -q "udevadm control --reload-rules" "$DDT/sudo.log" && grep -q "udevadm trigger --subsystem-match=i2c-dev" "$DDT/sudo.log"'
check "rice-ddc: «007» это 7, «+08» это плюс 8, очень длинное число означает 100; setup не говорит «Готово», если udevadm отказал" bash -c '
  reset_ddc
  [ "$(ddc set DP-1 007)" = 7 ] && [ "$(cat "$DDT/last.5")" = 7 ] || { echo "set 007: $(cat "$DDT/last.5")"; exit 1; }
  [ "$(ddc set DP-1 99999999999999999999)" = 100 ] && [ "$(cat "$DDT/last.5")" = 100 ] || exit 2
  ddc set DP-1 50 >/dev/null; [ "$(ddc step DP-1 +08)" = 58 ] && [ "$(ddc step DP-1 -09)" = 49 ] || { echo "step с нулём: $(ddc step DP-1 +08 2>&1)"; exit 3; }
  mkdir -p "$DDT/sb2"; printf "%s\n" "#!/bin/sh" "[ \"\$1\" = tee ] && { cat >/dev/null; exit 0; }" "[ \"\$1 \$2\" = \"udevadm trigger\" ] && exit 1" "exit 0" > "$DDT/sb2/sudo"; chmod +x "$DDT/sb2/sudo"
  o=$(PATH="$DDT/sb2:$PATH" RICE_DDC_BIN="$DDT/bin/ddcutil" RICE_DDC_CACHE="$DDT/cache" bash "$DDB" setup 2>&1); r=$?
  [ "$r" = 1 ] && ! printf "%s\n" "$o" | grep -q "^Готово" && printf "%s\n" "$o" | grep -q "udevadm не смог"' _
check "osd.sh: клавиши яркости при фокусе на внешнем экране идут через rice-ddc, на встроенном, при отказе DDC и без hyprctl через brightnessctl, занятая шина ничего не трогает" bash -c '
  H="$DDT/home"; printf "%s\n" "#!/bin/sh" "echo \"\$*\" >> \"$DDT/osd.log\"" > "$DDT/bin/quickshell"; printf "%s\n" "#!/bin/sh" "echo \"bctl \$*\" >> \"$DDT/osd.log\"; [ \"\$1\" = -m ] && echo \"intel_backlight,backlight,500,50%,1000\"" > "$DDT/bin/brightnessctl"
  printf "%s\n" "#!/bin/sh" "printf \"Monitor %s (ID 0):\n\tfocused: yes\n\" \"\$FOCUS\"" > "$DDT/bin/hyprctl"
  printf "%s\n" "#!/bin/sh" "echo \"ddc \$*\" >> \"$DDT/osd.log\"; case \"\$DDC_RC\" in 0|\"\") echo 55; exit 0 ;; *) exit \$DDC_RC ;; esac" > "$H/.local/bin/rice-ddc"
  chmod +x "$DDT/bin/"* "$H/.local/bin/rice-ddc"
  run() { : > "$DDT/osd.log"; HOME="$H" FOCUS="$1" DDC_RC="${3:-}" PATH="$DDT/bin:/usr/bin:/bin" bash "$0/config/quickshell/scripts/osd.sh" "$2"; }
  run DP-1 briup; grep -qx "ddc step DP-1 +5" "$DDT/osd.log" && grep -qx "ipc call osd display bri 55" "$DDT/osd.log" && ! grep -q bctl "$DDT/osd.log" || { cat "$DDT/osd.log"; exit 1; }
  run HDMI-A-1 bridown; grep -qx "ddc step HDMI-A-1 -5" "$DDT/osd.log" || exit 2
  run eDP-1 briup; grep -q "bctl" "$DDT/osd.log" && ! grep -q "^ddc" "$DDT/osd.log" || { cat "$DDT/osd.log"; exit 3; }
  run DP-1 briup 1; grep -q "^ddc" "$DDT/osd.log" && grep -q "bctl" "$DDT/osd.log" || { echo "нет запасного пути"; exit 4; }
  run DP-1 briup 3; grep -q "^ddc" "$DDT/osd.log" && ! grep -q "bctl" "$DDT/osd.log" && ! grep -q "ipc" "$DDT/osd.log" || { cat "$DDT/osd.log"; exit 5; }
  rm "$DDT/bin/hyprctl"; run DP-1 briup; ! grep -q "^ddc" "$DDT/osd.log" && grep -q bctl "$DDT/osd.log"' "$D"
check "DDC подключён: ddcutil в установщике и rice-check, rice ddc-setup, README" bash -c '
  grep -q "wf-recorder ddcutil" "$0/../install.sh" && grep -q "dep ddcutil" "$0/local/bin/rice-check" && grep -q "ddc-setup) exec" "$0/local/bin/rice" || exit 1
  grep -q "rice ddc-setup" "$ALLDOCS" && grep -q "rice-ddc" "$0/local/bin/rice-check"' "$D"
rm -rf "${DDT:?}"
unset DDT DDB

echo "== переключатель окон (rice-switch, SUPER+Tab) =="
RSW="$D/local/bin/rice-switch"
SWT=$(mktemp -d)
mkdir -p "$SWT/bin"
cat > "$SWT/clients.json" <<'JSON'
[{"address":"0x1","mapped":true,"class":"firefox","title":"Новости","workspace":{"id":1,"name":"1"},"floating":false,"size":[1900,1000],"focusHistoryID":0},
 {"address":"0x2","mapped":true,"class":"foot","title":"~","workspace":{"id":1,"name":"1"},"floating":false,"size":[900,500],"focusHistoryID":1},
 {"address":"0x3","mapped":true,"class":"org.telegram.desktop","title":"Telegram","workspace":{"id":-98,"name":"special:tg"},"floating":true,"size":[1344,864],"focusHistoryID":2},
 {"address":"0x4","mapped":true,"class":"thunar","title":"Загрузки","workspace":{"id":2,"name":"2"},"floating":false,"size":[800,600],"focusHistoryID":3},
 {"address":"0x5","mapped":false,"class":"ghost","title":"не показано","workspace":{"id":1,"name":"1"},"floating":false,"size":[1,1],"focusHistoryID":4},
 {"address":"0x6","mapped":true,"class":"","title":"","workspace":{"id":1,"name":"1"},"floating":false,"size":[1,1],"focusHistoryID":5}]
JSON
cat > "$SWT/bin/hyprctl" <<'EOF'
#!/bin/sh
case "$1 $2" in
  "clients -j") cat "$ST/clients.json" ;;
  "activewindow -j") printf '{"address":"%s"}\n' "$(cat "$ST/active")" ;;
  "monitors -j") printf '[{"focused":true,"name":"eDP-1","specialWorkspace":{"name":"%s"}}]\n' "$(cat "$ST/special")" ;;
  dispatch*)
    echo "$2" >> "$ST/log"
    case "$2" in
      *'toggle_special("tg")'*) if [ -s "$ST/special" ]; then : > "$ST/special"; else printf special:tg > "$ST/special"; fi ;;
      *'focus({ window = "address:'*)
        a=${2#*address:}; a=${a%%\"*}
        # окно скрытого стола Telegram в фокус не берётся, пока стол не показан
        if [ "$a" = 0x3 ] && [ ! -s "$ST/special" ]; then :; else echo "$a" > "$ST/active"; fi ;;
    esac ;;
esac
EOF
printf '#!/bin/sh\necho "$*" >> "$ST/qs.log"\n' > "$SWT/bin/qs"
chmod +x "$SWT/bin/hyprctl" "$SWT/bin/qs"
sw_reset() { rm -f "$SWT/log" "$SWT/qs.log" "$SWT/state.json"; echo 0x1 > "$SWT/active"; : > "$SWT/special"; : > "$SWT/log"; : > "$SWT/qs.log"; }
sw() { RICE_SWITCH_PENDING="${RICE_SWITCH_PENDING:-0}" ST="$SWT" RICE_HYPRCTL="$SWT/bin/hyprctl" RICE_SWITCH_QS="$SWT/bin/qs" RICE_SWITCH_STATE="$SWT/state.json" RICE_SWITCH_REL="${RICE_SWITCH_REL:-$SWT/rel0}" python3 "$RSW" "$@"; }
export -f sw sw_reset; export SWT RSW
check "rice-switch list: окна от недавнего к давнему, невидимые и безымянные пропущены, окно скрытого стола помечено" bash -c '
  sw_reset
  sw list | python3 -I -c "
import json, sys
d = json.load(sys.stdin)
a = [w[\"address\"] for w in d[\"items\"]]
assert d[\"ok\"] and a == [\"0x1\", \"0x2\", \"0x3\", \"0x4\"], a
t = d[\"items\"][2]
assert t[\"special\"] is True and t[\"ws\"] == \"special:tg\" and t[\"floating\"] is True and (t[\"w\"], t[\"h\"]) == (1344, 864), t
assert d[\"items\"][0][\"special\"] is False and d[\"items\"][0][\"class\"] == \"firefox\""'
check "rice-switch tab: быстрое нажатие прыгает на предыдущее окно как раньше, панель не открывается, отпускание SUPER ничего не добавляет" bash -c '
  sw_reset
  sw tab || exit 1
  [ "$(cat "$SWT/active")" = 0x2 ] || { echo "активно $(cat "$SWT/active")"; exit 2; }
  [ ! -s "$SWT/qs.log" ] || { echo "панель открылась: $(cat "$SWT/qs.log")"; exit 3; }
  n=$(wc -l < "$SWT/log"); sw commit || exit 4
  [ ! -e "$SWT/state.json" ] && [ "$(wc -l < "$SWT/log")" = "$n" ] && [ "$(cat "$SWT/active")" = 0x2 ] && [ ! -s "$SWT/qs.log" ]' _
check "rice-switch tab: второе нажатие открывает панель и листает дальше, переход происходит только при отпускании SUPER" bash -c '
  sw_reset
  sw tab; sw tab || exit 1
  [ "$(cat "$SWT/active")" = 0x2 ] || { echo "ушёл раньше времени: $(cat "$SWT/active")"; exit 2; }
  grep -qx "ipc call switcher reveal" "$SWT/qs.log" || exit 3
  sw state | python3 -I -c "import json,sys; d=json.load(sys.stdin); assert d[\"ok\"] and d[\"open\"] is True and d[\"idx\"] == 2 and len(d[\"items\"]) == 4, d" || exit 4
  sw tab; sw state | python3 -I -c "import json,sys; assert json.load(sys.stdin)[\"idx\"] == 3" || exit 5
  sw commit || exit 6
  [ "$(cat "$SWT/active")" = 0x4 ] && grep -qx "ipc call switcher dismiss" "$SWT/qs.log" && [ ! -e "$SWT/state.json" ]' _
check "rice-switch: переход на окно скрытого стола сначала показывает стол (toggle_special), потом берёт окно в фокус" bash -c '
  sw_reset
  sw tab; sw tab; sw commit || exit 1
  [ "$(cat "$SWT/active")" = 0x3 ] || { echo "активно $(cat "$SWT/active")"; cat "$SWT/log"; exit 2; }
  grep -qF "toggle_special(\"tg\")" "$SWT/log" || exit 3
  # стол уже на экране: второй раз не переключается
  sw_reset; echo special:tg > "$SWT/special"
  sw tab; sw tab; sw commit
  [ "$(cat "$SWT/active")" = 0x3 ] && ! grep -qF toggle_special "$SWT/log"' _
check "rice-switch tab back: Shift+Tab листает назад, по кругу доходит до окна, с которого начали" bash -c '
  sw_reset
  sw tab; sw tab; sw tab; sw tab back || exit 1
  sw state | python3 -I -c "import json,sys; assert json.load(sys.stdin)[\"idx\"] == 2" || exit 2
  sw tab; sw tab; sw state | python3 -I -c "import json,sys; assert json.load(sys.stdin)[\"idx\"] == 0" || exit 3
  sw cancel; [ "$(cat "$SWT/active")" = 0x1 ] || exit 4
  # Shift+Tab как первое нажатие: сразу на самое давнее окно
  sw_reset; sw tab back; [ "$(cat "$SWT/active")" = 0x4 ]' _
check "rice-switch cancel: Escape возвращает на исходное окно и закрывает панель; pick N переходит на нужное; лишнее отвергается" bash -c '
  sw_reset
  sw tab; sw tab; sw cancel || exit 1
  [ "$(cat "$SWT/active")" = 0x1 ] && grep -qx "ipc call switcher dismiss" "$SWT/qs.log" && [ ! -e "$SWT/state.json" ] || exit 2
  sw_reset; sw tab; sw tab; sw pick 3 || exit 3
  [ "$(cat "$SWT/active")" = 0x4 ] && [ ! -e "$SWT/state.json" ] || exit 4
  sw_reset; sw tab; sw tab
  ! sw pick 9 2>/dev/null && ! sw pick x 2>/dev/null && ! sw bogus 2>/dev/null || exit 5
  sw state | python3 -I -c "import json,sys; assert json.load(sys.stdin)[\"open\"] is True" || exit 6
  sw_reset; sw commit && sw cancel && ! sw pick 1 2>/dev/null' _
check "rice-switch: если отпускание SUPER потерялось, нажатие через время начинается заново (прыжок на предыдущее), а не листает старый список" bash -c '
  sw_reset
  export RICE_SWITCH_WINDOW=0.05
  sw tab; sleep 0.2; echo 0x1 > "$SWT/active"; sw tab || exit 1
  [ "$(cat "$SWT/active")" = 0x2 ] && [ ! -s "$SWT/qs.log" ] && sw state | python3 -I -c "import json,sys; d=json.load(sys.stdin); assert d[\"open\"] is False and d[\"idx\"] == 1, d"' _
check "rice-switch: быстрый тап, у которого SUPER отпустили раньше записи состояния, не превращается во второй прыжок через окно" bash -c '
  sw_reset; rm -f "$SWT/rel"; export RICE_SWITCH_REL="$SWT/rel"
  sw tab || exit 1
  [ "$(cat "$SWT/active")" = 0x2 ] || exit 2
  # отпускание SUPER пришло, пока состояния не было (или сразу после): бинд только оставил отметку
  sleep 0.05; touch "$SWT/rel"
  sw tab || exit 3
  # второй тап: переключение «туда-обратно» (в заглушке история фокуса не меняется, поэтому окно 0x2 для неё «чужое»), панель не открыта
  [ ! -s "$SWT/qs.log" ] || { echo "панель открылась: $(cat "$SWT/qs.log")"; exit 4; }
  [ "$(cat "$SWT/active")" = 0x1 ] || { echo "активно $(cat "$SWT/active")"; exit 5; }
  sw state | python3 -I -c "import json,sys; d=json.load(sys.stdin); assert d[\"open\"] is False, d" || exit 6
  # без отметки (SUPER держат) второе нажатие по-прежнему открывает панель
  sw_reset; rm -f "$SWT/rel"; sw tab; sw tab
  grep -qx "ipc call switcher reveal" "$SWT/qs.log"' _
check "rice-switch: на пустом столе первое нажатие берёт самое недавнее окно, а не второе; Escape не прыгает никуда" bash -c '
  sw_reset; export RICE_SWITCH_REL="$SWT/rel2"
  : > "$SWT/active"
  sw tab || exit 1
  [ "$(cat "$SWT/active")" = 0x1 ] || { echo "активно $(cat "$SWT/active")"; exit 2; }
  sw state | python3 -I -c "import json,sys; d=json.load(sys.stdin); assert d[\"idx\"] == 0, d" || exit 3
  sw_reset; : > "$SWT/active"; sw tab; sw tab; echo > "$SWT/active"; : > "$SWT/log"
  sw cancel; ! grep -q "focus" "$SWT/log"' _
check "rice-switch: единственное окно или пустой стол: ничего не делает и не падает" bash -c '
  sw_reset
  cp "$SWT/clients.json" "$SWT/clients.full"
  printf "[{\"address\":\"0x1\",\"mapped\":true,\"class\":\"foot\",\"title\":\"~\",\"workspace\":{\"id\":1,\"name\":\"1\"},\"floating\":false,\"size\":[10,10],\"focusHistoryID\":0}]" > "$SWT/clients.json"
  sw tab && sw tab && sw commit || r=1
  [ ! -s "$SWT/log" ] && [ ! -s "$SWT/qs.log" ] || r=2
  printf "[]" > "$SWT/clients.json"; sw_reset; sw tab && sw commit && sw list | grep -q "\"items\": \[\]" || r=3
  cp "$SWT/clients.full" "$SWT/clients.json"; exit ${r:-0}' _
check "IPC Quickshell: ни один вызов «ipc call цель функция» не использует имя show, call или prop (так зовутся подкоманды: вместо вызова печатается список функций и ничего не происходит); у каждого notify() переключателя есть такая функция в Switcher.qml" bash -c '
  ! grep -rEn "ipc call [A-Za-z]+ (show|call|prop)( |\"|$)" "$0/dotfiles" "$0/install.sh" 2>/dev/null | grep -vE ":[0-9]+:[[:space:]]*(//|#)" | grep -q . || { echo "вызов с именем подкоманды"; exit 1; }
  for n in $(grep -oE "notify\(\"[a-z]+\"\)" "$0/dotfiles/local/bin/rice-switch" | sed -E "s/notify\(\"([a-z]+)\"\)/\1/" | sort -u); do
    case "$n" in show|call|prop) echo "имя подкоманды: $n"; exit 2 ;; esac
    grep -q "function $n(): void" "$0/dotfiles/config/quickshell/Switcher.qml" || { echo "нет функции $n"; exit 3; }
  done
  ! grep -E "function (show|call|prop)\(" "$0/dotfiles/config/quickshell/Switcher.qml"' "$ROOT"
check "IPC Quickshell: в QML нет функций с именами подкоманд (show call wait listen prop), и ни один вызов ipc call в массиве команд их не использует (так лаунчер и остров не открывали панели)" bash -c '
  q="$0/dotfiles/config/quickshell"
  ! grep -rEn "function (show|call|wait|listen|prop)\([^)]*\): *(void|string|int|bool|real)" "$q" | grep -q . || { echo "функция IpcHandler с именем подкоманды"; exit 1; }
  ! grep -rEn "\"ipc\", *\"call\"[^]]*\"(show|call|wait|listen|prop)\"" "$q" | grep -vE ":[0-9]+:[[:space:]]*//" | grep -q . || { echo "вызов с именем подкоманды в массиве"; exit 2; }
  # каждое имя функции, которое зовут из лаунчера и острова, объявлено хотя бы одним IpcHandler
  for fn in $(grep -rhoE "\"ipc\", *\"call\", *(n|\"[a-z]+\"), *\"[a-z]+\"" "$q" | grep -oE "\"[a-z]+\"$" | tr -d "\"" | sort -u); do
    grep -rqE "function $fn\(" "$q" || { echo "нет функции $fn"; exit 3; }
  done
  grep -rqE "\"ipc\", *\"call\", *n, *\"reveal\"" "$q/Launcher.qml"' "$ROOT"
check "QML: любой Text показывает текст как простой (PlainText): названия окон, треков, сетей и устройств с тегом <img> не должны ходить в сеть и подменять вид" bash -c '
  cd "$0/dotfiles/config/quickshell" || exit 9
  python3 -I - <<PY || exit 1
import re, glob, sys
bad = []
for f in sorted(glob.glob("*.qml")):
    lines = open(f, encoding="utf-8").read().split("\n")
    for i, ln in enumerate(lines):
        if re.search(r"(^|[^A-Za-z.])Text *\{", ln) and not re.search(r"^\s*//", ln):
            ctx = ln + "\n" + "\n".join(lines[i + 1:i + 4])
            if "textFormat" not in ctx:
                bad.append("%s:%d" % (f, i + 1))
if bad:
    print("Text без textFormat:", " ".join(bad)); sys.exit(1)
PY' "$ROOT"
check "rice-switch: адрес окна из файла состояния идёт в Lua-строку только в виде 0x…, чужой текст отвергается; без XDG_RUNTIME_DIR файлы лежат в каталоге 0700, а не в общем /tmp под предсказуемым именем" bash -c '
  sw_reset
  sw tab; sw tab || exit 1
  python3 -I - "$SWT/state.json" <<PY || exit 2
import json, sys
p = sys.argv[1]
d = json.load(open(p))
d["items"][d["idx"]]["address"] = "0x1\" }); os.exit(\"x"
json.dump(d, open(p, "w"))
PY
  : > "$SWT/log"
  sw commit
  ! grep -qE "os.exit|0x1\"" "$SWT/log" || { echo "чужой текст попал в dispatch: $(cat "$SWT/log")"; exit 3; }
  # без XDG_RUNTIME_DIR и без явных путей
  u=$(id -u); rm -rf "/tmp/rice-switch-$u"
  sw_reset; : > "$SWT/log"
  old=$(stat -c %y /tmp/rice-switch.json 2>/dev/null)
  env -u XDG_RUNTIME_DIR -u RICE_SWITCH_STATE -u RICE_SWITCH_REL RICE_SWITCH_PENDING=0 ST="$SWT" RICE_HYPRCTL="$SWT/bin/hyprctl" RICE_SWITCH_QS="$SWT/bin/qs" python3 "$RSW" tab || exit 4
  m=$(stat -c %a "/tmp/rice-switch-$u") && [ "$m" = 700 ] || { echo "права каталога: $m"; exit 5; }
  [ "$(stat -c %y /tmp/rice-switch.json 2>/dev/null)" = "$old" ] || { echo "файл в общем /tmp тронут"; exit 6; }
  rm -rf "/tmp/rice-switch-$u"' _
check "QML: id элемента не совпадает с именем свойства того же файла (id перекрывает свойство и вычисления падают с «is not a function», так список Bluetooth в быстрых настройках был пуст)" bash -c '
  cd "$0/dotfiles/config/quickshell" || exit 9
  python3 -I - <<PY || exit 1
import glob, re, sys
bad = []
for f in sorted(glob.glob("*.qml")):
    t = open(f, encoding="utf-8").read()
    props = set(re.findall(r"^\s*(?:readonly\s+)?property\s+[\w.<>]+\s+(\w+)", t, re.M))
    ids = set(re.findall(r"^\s*id:\s*(\w+)\s*(?://.*)?$", t, re.M))
    for n in sorted(props & ids):
        if (f, n) == ("Player.qml", "n"):
            continue   # id внутри component Note, свойство в другом объекте: области разные
        bad.append("%s: %s" % (f, n))
if bad:
    print("id совпадает со свойством:", "; ".join(bad)); sys.exit(1)
PY' "$ROOT"
check "Switcher.qml: плитки создаются, только когда панель показана (иначе превью первого открытия не приходили до следующего Tab), список не пересоздаётся без изменений, вызов во время чтения состояния не теряется, не пришедшее превью запрашивается заново" bash -c '
  f="$0/dotfiles/config/quickshell/Switcher.qml"
  grep -qF "model: sw.tiles ? sw.items : []" "$f" || { echo "модель плиток"; exit 1; }
  ! grep -qE "model: sw\.items$" "$f" || { echo "плитки от списка без условия"; exit 2; }
  grep -qF "if (key !== itemsKey)" "$f" || { echo "список пересоздаётся каждый раз"; exit 3; }
  grep -qF "if (stater.running) again = true" "$f" && grep -qF "onExited: { if (sw.again)" "$f" || { echo "потерянный вызов"; exit 4; }
  grep -qF "scr.retrying" "$f" && grep -qF "scr.tries < 5" "$f" || { echo "повтор превью"; exit 5; }
  grep -qF "tilesOff.restart()" "$f" || exit 6
  # захват экрана (ScreencopyView) не создаётся вместе с плитками, а позже и в Loader: плитки с названием и значком рисуются сами по себе
  grep -qF "active: sw.previews" "$f" && grep -qF "sourceComponent: Component" "$f" && grep -qF "prevOn.restart()" "$f" || { echo "превью не отделены от плиток"; exit 8; }
  python3 -I - "$f" <<PY2 || { echo "ScreencopyView вне Loader"; exit 9; }
import re, sys
t = open(sys.argv[1], encoding="utf-8").read()
i = t.index("ScreencopyView {")
sys.exit(0 if "sourceComponent: Component {" in t[max(0, i - 200):i] and t.count("ScreencopyView {") == 1 else 1)
PY2
  # Quickshell.Hyprland подключён только здесь и создаётся при первом обращении: обращаемся при запуске, а не при первом показе
  python3 -I - "$f" <<PY || { echo "Hyprland не поднимается при запуске оболочки"; exit 7; }
import re, sys
t = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r"Component\.onCompleted: \{(.*?)\n  \}", t, re.S)
sys.exit(0 if m and "Hyprland.refreshToplevels()" in m.group(1) and "Hyprland.toplevels" in m.group(1) else 1)
PY' "$ROOT"
check "rice-switch: первый Tab ждёт второго и не бросает на предыдущее окно; двойной Tab открывает панель и ведёт на нужное окно без перехода на предыдущее" bash -c '
  export RICE_SWITCH_PENDING=3
  sw_reset; rm -f "$SWT/rel0"
  sw tab || exit 1
  [ "$(cat "$SWT/active")" = 0x1 ] || { echo "прыгнул сразу: $(cat "$SWT/active")"; exit 2; }
  sw tab; sw tab || exit 3
  grep -qx "ipc call switcher reveal" "$SWT/qs.log" || exit 4
  sw commit || exit 5
  [ "$(cat "$SWT/active")" = 0x4 ] || { echo "активно $(cat "$SWT/active")"; exit 6; }
  ! grep -qF "address:0x2" "$SWT/log" || { echo "было лишнее переключение на предыдущее окно"; cat "$SWT/log"; exit 7; }
  sleep 0.3; [ "$(cat "$SWT/active")" = 0x4 ] || exit 8' _
check "rice-switch: одиночный Tab переходит на предыдущее окно при отпускании SUPER, а если отпускание потерялось, через RICE_SWITCH_PENDING секунд; Escape отменяет ожидание; уже отпущенный SUPER переходит сразу" bash -c '
  sw_reset; rm -f "$SWT/rel0"
  RICE_SWITCH_PENDING=3 sw tab || exit 1
  [ "$(cat "$SWT/active")" = 0x1 ] || exit 2
  RICE_SWITCH_PENDING=3 sw commit || exit 3
  [ "$(cat "$SWT/active")" = 0x2 ] && [ ! -e "$SWT/state.json" ] || { echo "после отпускания активно $(cat "$SWT/active")"; exit 4; }
  # отпускание потерялось: сам переходит по таймеру
  sw_reset; RICE_SWITCH_PENDING=0.4 sw tab || exit 5
  [ "$(cat "$SWT/active")" = 0x1 ] || exit 6
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do [ "$(cat "$SWT/active")" = 0x2 ] && break; sleep 0.2; done
  [ "$(cat "$SWT/active")" = 0x2 ] || { echo "по таймеру не перешёл: $(cat "$SWT/active")"; exit 7; }
  # Escape отменяет ожидание
  sw_reset; RICE_SWITCH_PENDING=0.5 sw tab || exit 8
  RICE_SWITCH_PENDING=0.5 sw cancel || exit 9
  sleep 1.2; [ "$(cat "$SWT/active")" = 0x1 ] || { echo "после Escape ушёл на $(cat "$SWT/active")"; exit 10; }
  # SUPER отпустили раньше, чем запустился rice-switch: ждать нечего
  sw_reset; touch "$SWT/rel0"
  RICE_SWITCH_PENDING=5 sw tab || exit 11
  [ "$(cat "$SWT/active")" = 0x2 ] || { echo "быстрый тап не перешёл: $(cat "$SWT/active")"; exit 12; }
  rm -f "$SWT/rel0"' _
check "SUPER+Tab: бинды Tab, Shift+Tab и отпускание SUPER зовут rice-switch, панель подключена, описана в шпаргалке, в слоях есть размытие" bash -c '
  l="$0/config/hypr/monochrome.lua"; q="$0/config/quickshell"
  grep -F "hl.bind(" "$l" | grep -F "\" + Tab\"" | grep -qF "sw .. \"tab\"" &&
  grep -F "hl.bind(" "$l" | grep -F "\" + SHIFT + Tab\"" | grep -qF "tab back" &&
  grep -F "hl.bind(" "$l" | grep -F "Super_L" | grep -F "release = true" | grep -F "transparent = true" | grep -q "rice-switch.json" &&
  grep -q "safe(\"window switcher\"" "$l" && grep -q "namespace = \"switcher\"" "$l" &&
  grep -q "target: \"switcher\"" "$q/Switcher.qml" && grep -q "ScreencopyView" "$q/Switcher.qml" && grep -q "rice-switch" "$q/Switcher.qml" &&
  grep -q "\"cancel\"" "$q/Switcher.qml" && grep -q "\"commit\"" "$q/Switcher.qml" && grep -q "\"pick\"" "$q/Switcher.qml" &&
  grep -q "Switcher 1.0 Switcher.qml" "$q/qmldir" && grep -qE "^  Switcher \{ \}" "$q/shell.qml" &&
  jq -e "[.[].items[].keys] | index(\"SUPER + Tab\")" "$q/keybinds.json" >/dev/null && jq -e "[.[].items[].keys] | index(\"SUPER + SHIFT + Tab\")" "$q/keybinds.json" >/dev/null &&
  [ -x "$0/local/bin/rice-switch" ] && grep -q "rice-switch" "$ALLDOCS" && grep -q "Switcher.qml" "$ALLDOCS"' "$D"
unset ST RICE_SWITCH_WINDOW RICE_SWITCH_REL
rm -rf "${SWT:?}"

echo "== часы (стили и шрифт: виджет SUPER+W и экран блокировки) =="
CKH=$(mktemp -d)
mkdir -p "$CKH/home/.config/fedoraas"
check "rice-settings: часы: умолчания в dump, неверный стиль и шрифт отвергаются, unset возвращает умолчание" bash -c 'h="$0/h"; rm -rf "$h"; mkdir -p "$h/home"
  r() { HOME="$h/home" RICE_NO_RELOAD=1 RICE_FC_LIST=true bash "$1" "${@:2}"; }
  d=$(r "$1" dump); for x in clock_style=thin clock_font= lock_style=thin lock_font=; do printf "%s\n" "$d" | grep -qx "$x" || { echo "нет $x"; exit 1; }; done
  for s in thin bold stack seconds blink flip ring analog wide; do r "$1" set clock_style $s || { echo "clock_style $s"; exit 2; }; done
  for s in thin bold stack seconds wide date; do r "$1" set lock_style $s || { echo "lock_style $s"; exit 3; }; done
  for kv in "clock_style neon" "lock_style analog" "lock_style flip" "lock_style ring" "clock_font x;rm" "lock_font a|b" "clock_font \$(id)" "lock_font ../x"; do
    ! r "$1" set ${kv%% *} "${kv#* }" 2>/dev/null || { echo "принято: $kv"; exit 4; }
  done
  r "$1" set clock_style analog && r "$1" set clock_font "Fira Code" && r "$1" unset clock_style && r "$1" unset clock_font || exit 5
  r "$1" dump | grep -qx "clock_style=thin" && r "$1" dump | grep -qx "clock_font="' "$CKH" "$RS"
check "rice-settings lock-gen: для каждого стиля файл часов экрана блокировки из известных hyprlock ключей, шрифт и цвета подставлены, без решёток в значениях" bash -c 'h="$0/g"; rm -rf "$h"; mkdir -p "$h/home"
  r() { HOME="$h/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }; f="$h/home/.config/fedoraas/hyprlock-clock.conf"
  for s in thin bold stack seconds wide date; do
    r "$1" set lock_style $s >/dev/null || exit 1; [ -s "$f" ] || { echo "нет файла $s"; exit 2; }
    python3 -I - "$f" "$s" <<PY || exit 3
import re, sys
src = open(sys.argv[1], encoding="utf-8").read(); st = sys.argv[2]
known = {"monitor", "text", "color", "font_size", "font_family", "position", "halign", "valign"}
n = 0; depth = 0
for raw in src.splitlines():
    line = raw.strip()
    if not line or line.startswith("#"): continue
    if re.match(r"^label \{$", line) and depth == 0: depth = 1; n += 1; continue
    if line == "}": depth = 0; continue
    assert depth == 1, "строка вне блока: " + line
    k = line.split("=")[0].strip(); assert k in known, "ключ " + k
    if k == "color": assert line.split("=", 1)[1].strip() in ("\$rice_fg", "\$rice_dim"), line
    assert "#" not in line, "решётка в значении: " + line
assert depth == 0
assert n == (3 if st == "stack" else 2), (st, n)
assert "date +%H:%M:%S" in src if st == "seconds" else True
assert ("JetBrains Mono Bold" in src) if st == "bold" else ("Bold" not in src)
assert ("sed" in src) if st == "wide" else True
PY
  done
  r "$1" set lock_font "Fira Code" >/dev/null && r "$1" set lock_style bold >/dev/null && grep -qx "  font_family = Fira Code Bold" "$f" && grep -qx "  font_family = Fira Code" "$f" || exit 4' "$CKH" "$RS"
check "rice-settings: apply и reset wall: файл часов экрана блокировки создаётся при apply, reset wall снимает выбор часов" bash -c 'h="$0/a"; rm -rf "$h"; mkdir -p "$h/home"
  r() { HOME="$h/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }; f="$h/home/.config/fedoraas/hyprlock-clock.conf"; c="$h/home/.config/fedoraas/settings.conf"
  r "$1" apply >/dev/null || exit 1; grep -q "label {" "$f" || exit 2
  r "$1" set clock_style flip && r "$1" set lock_style date && r "$1" set lock_font Inter && r "$1" set wall_anim 0 || exit 3
  grep -q "font_size = 42" "$f" || exit 4
  r "$1" reset wall || exit 5
  ! grep -q "clock_\|lock_\|wall_" "$c" && grep -q "font_size = 104" "$f"' "$CKH" "$RS"
check "rice-settings: шрифты для часов: из подборки показываются только установленные (fc-list)" bash -c 'h="$0/f"; rm -rf "$h"; mkdir -p "$h/home"
  printf "#!/bin/sh\nprintf \"JetBrains Mono\\nFira Code,Fira Code Retina\\nSomething Else\\nInter\\n\"\n" > "$h/fc"; chmod +x "$h/fc"
  HOME="$h/home" RICE_NO_RELOAD=1 RICE_FC_LIST="$h/fc" bash "$1" dump | grep -qx "fonts_avail=JetBrains Mono,Fira Code,Inter"
  HOME="$h/home" RICE_NO_RELOAD=1 RICE_FC_LIST=false bash "$1" dump | grep -qx "fonts_avail="' "$CKH" "$RS"
check "Часы: шаблон hyprlock.conf подключает файл часов и задаёт цвета переменными, theme пересобирает файл перед отрисовкой, установщик предлагает шрифты, удаление чистит файл" bash -c '
  t="$0/config/themes/templates/hyprlock.conf"
  grep -qx "\$rice_fg = rgb({{FG}})" "$t" && grep -qx "\$rice_dim = rgb({{DIM}})" "$t" && grep -qx "source = ~/.config/fedoraas/hyprlock-clock.conf" "$t" &&
  ! grep -q "date +%H:%M" "$t" && grep -q "lock-gen" "$0/local/bin/theme" &&
  grep -E "^OPTIONAL=" "$0/../install.sh" | grep -qw fira-code-fonts && grep -E "^OPTIONAL=" "$0/../install.sh" | grep -qw rsms-inter-fonts && grep -E "^OPTIONAL=" "$0/../install.sh" | grep -qw ibm-plex-mono-fonts && grep -E "^OPTIONAL=" "$0/../install.sh" | grep -qw cascadia-code-fonts &&
  grep -q "hyprlock-clock.conf" "$0/../uninstall.sh"' "$D"
check "Quickshell: часы SUPER+W: все девять стилей и шрифт из настроек, страница «Обои» выбирает стили и шрифты только через rice-settings" bash -c '
  q="$0"; for s in thin bold stack seconds blink flip ring analog wide; do grep -q "\"$s\"" "$q/WClock.qml" || { echo "нет стиля $s"; exit 1; }; done
  grep -q "clock_style" "$q/WClock.qml" && grep -q "clock_font" "$q/WClock.qml" && grep -q "ClockTxt" "$q/qmldir" &&
  for w in clock_style clock_font lock_style lock_font fonts_avail; do grep -q -- "$w" "$q/SettingsWallpaper.qml" || { echo "страница: нет $w"; exit 2; }; done
  ! grep -q "Process" "$q/SettingsWallpaper.qml"' "$D/config/quickshell"
rm -rf "${CKH:?}"

echo "== анимации (окна Hyprland, панели и острова райса) =="
ANH=$(mktemp -d)
check "rice-settings: анимации: умолчания в dump, мусор отвергается, ничего не выбрано: в settings.lua нет hl.animation" bash -c 'h="$0/a"; rm -rf "$h"; mkdir -p "$h/home"
  r() { HOME="$h/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }
  d=$(r "$1" dump); for x in anim_open=pop anim_close=pop anim_ws=slidefade anim_speed=normal anim_rice_open=pop anim_rice_close=pop; do printf "%s\n" "$d" | grep -qx "$x" || { echo "нет $x"; exit 1; }; done
  r "$1" apply >/dev/null; ! grep -q "hl.animation\|hl.curve" "$h/home/.config/hypr/settings.lua" || exit 2
  for kv in "anim_open neon" "anim_close bounce2" "anim_ws up" "anim_speed turbo" "anim_rice_open spin" "anim_rice_close x;y" "anim_open fade;ls"; do
    ! r "$1" set ${kv%% *} "${kv#* }" 2>/dev/null || { echo "принято: $kv"; exit 3; }
  done
  for s in pop bounce fade slide gnome zoom none; do r "$1" set anim_open $s || exit 4; done
  for s in pop bounce fade slide gnome zoom none; do r "$1" set anim_close $s || exit 5; done
  for s in none fade pop drop rise slide zoom bounce; do r "$1" set anim_rice_open $s && r "$1" set anim_rice_close $s || exit 6; done' "$ANH" "$RS"
check "rice-settings: анимации окон попадают в settings.lua: пружина, стили, скорость, каждый блок в try; none выключает и fade-лист" bash -c 'h="$0/b"; rm -rf "$h"; mkdir -p "$h/home"
  r() { HOME="$h/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }; f="$h/home/.config/hypr/settings.lua"
  r "$1" set anim_open bounce && r "$1" set anim_close gnome && r "$1" set anim_ws slide && r "$1" set anim_speed fast || exit 1
  grep -qF "hl.curve(\"rs-bounce\"" "$f" || exit 2
  grep -F "windowsIn" "$f" | grep -qF "spring = \"rs-bounce\"" && grep -F "windowsIn" "$f" | grep -qF "speed = 2.20" && grep -F "windowsIn" "$f" | grep -qF "popin 60%" || { echo "windowsIn"; exit 3; }
  grep -F "windowsOut" "$f" | grep -qF "gnomed" && grep -F "windowsOut" "$f" | grep -qF "speed = 1.65" || { echo "windowsOut"; exit 4; }
  [ "$(grep -c "leaf = \"workspaces" "$f")" = 3 ] && grep -F "leaf = \"workspacesIn\"" "$f" | grep -qF "style = \"slide\"" || exit 5
  ! grep -v "^try(\|^local function try\|^--" "$f" | grep -q . || exit 6
  r "$1" set anim_speed slow && grep -F "windowsIn" "$f" | grep -qF "speed = 7.20" || exit 7
  r "$1" set anim_open none && r "$1" set anim_close none && r "$1" set anim_ws none || exit 8
  for l in windowsIn windowsOut fadeIn fadeOut workspaces workspacesIn workspacesOut; do grep -F "leaf = \"$l\"" "$f" | grep -qF "enabled = false" || { echo "не выключен $l"; exit 9; }; done' "$ANH" "$RS"
check "rice-settings: анимации панелей райса: стиль уведомлений swaync по anim_rice_open (none не трогает слои Waybar и меню), reset win чистит все anim_*" bash -c 'h="$0/c"; rm -rf "$h"; mkdir -p "$h/home"
  r() { HOME="$h/home" RICE_NO_RELOAD=1 bash "$1" "${@:2}"; }; f="$h/home/.config/hypr/settings.lua"; c="$h/home/.config/fedoraas/settings.conf"
  for kv in "fade fade" "pop popin 80%" "drop slide top" "rise slide bottom" "slide slide right"; do
    r "$1" set anim_rice_open ${kv%% *} || exit 1; want="${kv#* }"
    grep -F "swaync" "$f" | grep -qF "animation = \"$want\"" || { echo "для ${kv%% *} ждали $want"; cat "$f"; exit 2; }
  done
  r "$1" set anim_rice_open none && ! grep -q "swaync\|layersIn\|layersOut" "$f" || { echo "none задел слои"; cat "$f"; exit 3; }
  r "$1" set blur 0 && r "$1" reset win || exit 4
  ! grep -q "anim_\|blur" "$c" && ! grep -q "hl.animation" "$f"' "$ANH" "$RS"
check "Quickshell: Fx читает anim_rice_* из settings.conf, все панели берут анимацию из Fx (без своих Behavior на opacity/scale), острова меняют кривую" bash -c '
  q="$0"; for w in anim_rice_open anim_rice_close anim_speed settings.conf; do grep -q -- "$w" "$q/Fx.qml" || { echo "Fx: нет $w"; exit 1; }; done
  grep -q "singleton Fx" "$q/qmldir" || exit 2
  for f in Launcher QuickSettings Cheatsheet Settings SoundPad NotesView WallPicker ClipPanel Switcher; do
    grep -q "Fx.op(" "$q/$f.qml" && grep -q "Fx.sc(" "$q/$f.qml" && grep -q "Fx.dur(" "$q/$f.qml" || { echo "$f не использует Fx"; exit 3; }
  done
  for f in IslandFrame IslandCard; do grep -q "property int animDur" "$q/$f.qml" && grep -q "root.animEase" "$q/$f.qml" && ! grep -q "Fx\.\(dur\|op\|sc\|dx\|dy\|ease\|island\)" "$q/$f.qml" || { echo "$f: параметры движения или лишняя зависимость от Fx"; exit 4; }; done
  [ "$(grep -c "animDur: Fx.islandDur(open)" "$q/Island.qml")" = 6 ] && [ "$(grep -c "animEase: Fx.islandEase(open)" "$q/Island.qml")" = 6 ] && [ "$(grep -c "animOver: Fx.islandOver(open)" "$q/Island.qml")" = 6 ] || { echo "Island.qml: не у всех шести островов"; exit 6; }
  for f in anim_open anim_close anim_ws anim_speed anim_rice_open anim_rice_close; do grep -q "$f" "$q/SettingsWindows.qml" || { echo "страница: нет $f"; exit 5; }; done
  ! grep -q "Process" "$q/SettingsWindows.qml"' "$D/config/quickshell"
check "Fx: на p = 1 любой стиль даёт «как есть» (прозрачность 1, масштаб 1, сдвиг 0), на p = 0 панель скрыта; none мгновенный, скорость и отскок работают (логика в node)" bash -c '
  command -v node >/dev/null || exit 0
  cat > "$1/fx.js" <<"JS"
const fs = require("fs");
const src = fs.readFileSync(process.argv[2], "utf8");
let body = src.slice(src.indexOf("  function st(shown)"), src.lastIndexOf("}"));
body = body.replace(/function (\w+)\(/g, "@@$1(").replace(/(?<![@.\w])(st|clamp)\(/g, "this.$1(").replace(/@@(\w+)\(/g, "$1(")
  .replace(/(?<![.\w])(openStyle|closeStyle|speedK)\b/g, "this.$1");
const Fx = new Function("Easing", "return class { constructor(o, c, k) { this.openStyle = o; this.closeStyle = c; this.speedK = k; }\n" + body + "\n}")({ OutBack: "ob", OutCubic: "oc" });
const styles = ["none", "fade", "pop", "drop", "rise", "slide", "zoom", "bounce"];
const bad = [];
const ck = (c, m) => { if (!c) bad.push(m); };
for (const o of styles) for (const c of styles) {
  const fx = new Fx(o, c, 1), slow = new Fx(o, c, 1.8), fast = new Fx(o, c, 0.55);
  for (const shown of [true, false]) {
    const t = o + "/" + c + "/" + shown;
    ck(fx.op(1, shown) === 1 && fx.sc(1, shown) === 1 && fx.dx(1, shown) === 0 && fx.dy(1, shown) === 0, "p=1 не как есть: " + t);
    ck(fx.op(0, shown) === 0, "p=0 видно: " + t);
    ck(fx.op(0.5, shown) > 0 && fx.op(0.5, shown) <= 1, "op вне 0..1: " + t);
    const st = shown ? o : c;
    ck(fx.dur(shown) >= 1 && (st === "none" ? fx.dur(shown) === 1 : fast.dur(shown) < fx.dur(shown) && fx.dur(shown) < slow.dur(shown)), "dur: " + t);
    ck(fx.islandDur(shown) >= 1 && (st === "none" ? fx.islandDur(shown) === 1 : fast.islandDur(shown) < fx.islandDur(shown) && fx.islandDur(shown) < slow.islandDur(shown)), "islandDur: " + t);
    ck((fx.ease(shown) === "ob") === (shown && st === "bounce"), "ease: " + t);
    ck(fx.islandOver(shown) >= 0, "over: " + t);
  }
}
const d = new Fx("drop", "rise", 1), s = new Fx("slide", "slide", 1), z = new Fx("zoom", "pop", 1);
ck(d.dy(0, true) < 0 && d.dy(0, false) > 0, "drop вверх, rise вниз");
ck(s.dx(0, true) > 0, "slide со стороны");
ck(z.sc(0, true) === 0.8 && z.sc(0, false) === 0.96, "масштаб zoom/pop");
ck(new Fx("pop", "none", 1).dur(false) === 1, "none закрытие мгновенное");
ck(new Fx("pop", "pop", 1).islandOver(true) === 0.7 && new Fx("bounce", "bounce", 1).islandOver(true) === 1.7 && new Fx("fade", "fade", 1).islandOver(true) === 0, "отскок островов");
if (bad.length) { console.log(bad.slice(0, 5).join("\n")); process.exit(1); }
JS
  node "$1/fx.js" "$0/Fx.qml"' "$D/config/quickshell" "$ANH"
rm -rf "${ANH:?}"

echo "== rice deps, polkit-агент, пакеты файлового менеджера =="
RICEB="$D/local/bin/rice"
DPT=$(mktemp -d); mkdir -p "$DPT/bin" "$DPT/home/.local/bin" "$DPT/run"
cat > "$DPT/list" <<'EOF'
critical|hyprland|без него сеанс не заработает
optional|wtype|вставка по клику
apps|gvfs|корзина
apps|tumbler|превью
lockp|hyprlock|экран блокировки
EOF
# rpm: стоят только перечисленные в файле installed
printf '#!/bin/sh\nfor p in "$@"; do case "$p" in -q) ;; *) grep -qx "$p" "$DEPS_INSTALLED" || exit 1 ;; esac; done\nexit 0\n' > "$DPT/bin/rpm"
printf '#!/bin/sh\nexec "$@"\n' > "$DPT/bin/sudo"
printf '#!/bin/sh\n[ "$1" = -q ] && [ "$2" = repoquery ] && { [ -f "$DEPS_AVAIL" ] && cat "$DEPS_AVAIL"; exit 0; }\necho "dnf $*" >> "$DEPS_CALLS"\nfor p in "$@"; do case "$p" in -*|install) ;; tumbler) ;; *) echo "$p" >> "$DEPS_INSTALLED" ;; esac; done\nexit 0\n' > "$DPT/bin/dnf"
chmod +x "$DPT/bin/"*
export DPT RICEB
dr() { PATH="$DPT/bin:$PATH" HOME="$DPT/home" RICE_PKG_LIST="$DPT/list" DEPS_INSTALLED="$DPT/inst" DEPS_CALLS="$DPT/calls" DEPS_AVAIL="$DPT/avail" bash "$RICEB" deps "$@"; }
export -f dr
check "rice deps: показывает, каких пакетов не хватает (без пакетов экрана блокировки), count и list ничего не ставят" bash -c '
  printf "hyprland\nwtype\n" > "$DPT/inst"; : > "$DPT/calls"
  out=$(dr list) || exit 1
  grep -q "^не хватает пакетов: 2" <<<"$out" && grep -q "gvfs .*корзина" <<<"$out" && grep -q "tumbler .*превью" <<<"$out" && ! grep -q "hyprlock" <<<"$out" && ! grep -q "wtype" <<<"$out" || { echo "$out"; exit 2; }
  [ "$(dr count)" = 2 ] && [ "$(dr count --lock)" = 3 ] && [ ! -s "$DPT/calls" ] || exit 3
  printf "hyprland\n" > "$DPT/inst"; out=$(dr list); grep -q "hyprland.*сеанс" <<<"$out" && exit 4
  printf "hyprland\nwtype\ngvfs\ntumbler\n" > "$DPT/inst"; [ "$(dr count)" = 0 ] && dr list | grep -q "все пакеты"'
check "rice deps: помечает пакеты, которых нет в репозиториях Fedora (по dnf repoquery); без ответа dnf ничего не помечает и repoquery не считается установкой" bash -c '
  printf "hyprland\n" > "$DPT/inst"; : > "$DPT/calls"; rm -f "$DPT/avail"
  out=$(dr list); ! grep -q "нет в репозиториях" <<<"$out" || { echo "$out"; exit 1; }
  printf "wtype\ngvfs\n" > "$DPT/avail"
  out=$(dr list); grep -q "tumbler .*превью  \[нет в репозиториях Fedora: не поставится\]" <<<"$out" && ! grep -q "gvfs .*нет в репозиториях" <<<"$out" && ! grep -q "wtype .*нет в репозиториях" <<<"$out" || { echo "$out"; exit 2; }
  [ ! -s "$DPT/calls" ] && ! grep -qx tumbler "$DPT/inst"; r=$?; rm -f "$DPT/avail"; exit $r'
check "rice deps --yes: ставит недостающее одной командой dnf, честно называет то, что не поставилось; без «y» ничего не ставит" bash -c '
  printf "hyprland\n" > "$DPT/inst"; : > "$DPT/calls"
  out=$(dr --yes); rc=$?
  grep -q "^dnf install -y --skip-unavailable --skip-broken wtype gvfs tumbler$" "$DPT/calls" || { cat "$DPT/calls"; exit 1; }
  [ $rc = 1 ] && grep -q "не поставились.*tumbler" <<<"$out" && ! grep -q "не поставились.*wtype" <<<"$out" || { echo "$out"; exit 2; }
  printf "hyprland\n" > "$DPT/inst"; : > "$DPT/calls"
  echo n | dr >/dev/null; [ ! -s "$DPT/calls" ] || exit 3
  dr </dev/null >/dev/null; [ ! -s "$DPT/calls" ] || exit 4
  echo y | dr >/dev/null; grep -q "dnf install" "$DPT/calls"'
check "rice deps: без списка пакетов подсказывает запустить install.sh, неверный аргумент отвергается" bash -c '
  ! PATH="$DPT/bin:$PATH" HOME="$DPT/home" RICE_PKG_LIST="$DPT/нет" bash "$RICEB" deps 2>"$DPT/err" && grep -q "install.sh" "$DPT/err" || exit 1
  ! dr --bogus 2>/dev/null'
check "install.sh: список packages.list пишется всегда (с --no-packages тоже), в нём gvfs, udisks2, thunar-volman, tumbler, gvfs-mtp, агент polkit (в Fedora нет hyprpolkitagent: берётся стоящий, иначе xfce-polkit) и пакеты экрана блокировки отдельной группой" bash -c '
  i="$0/install.sh"; t=$(mktemp -d)
  { grep -E "^(CRITICAL|OPTIONAL|APPS|LOCKP|POLKIT_AGENT)=" "$i"; sed -n "/^feature() {/,/^}/p" "$i"; sed -n "/^write_pkg_list() {/,/^}/p" "$i"; echo write_pkg_list; } > "$t/x.sh"
  XDG_CONFIG_HOME="$t" bash "$t/x.sh" || exit 1
  f="$t/fedoraas/packages.list"
  for p in gvfs gvfs-mtp udisks2 thunar-volman tumbler xfce-polkit thunar-archive-plugin wtype; do grep -q "^[a-z]*|$p|." "$f" || { echo "нет $p"; exit 2; }; done
  grep -q "^lockp|hyprlock|" "$f" && grep -q "^critical|hyprland|" "$f" && ! grep -q "^[a-z]*|[^|]*|$" "$f" || exit 3
  grep -q "^write_pkg_list$" "$i" && [ "$(grep -n "^write_pkg_list$" "$i" | cut -d: -f1)" -lt "$(grep -n "&& packages$" "$i" | cut -d: -f1)" ]' "$ROOT"
cat > "$DPT/pk.sh" <<'PKEOF'
# отдельным файлом: в командной строке проверки не должно быть слов, по которым rice ищет уже работающий агент
h="$DPT/pk"; rm -rf "$h"; mkdir -p "$h/bin" "$h/home/.local/bin" "$h/run"
printf '#!/bin/sh\necho "$*" >> "%s/sup"\n' "$h" > "$h/home/.local/bin/supervise"; chmod +x "$h/home/.local/bin/supervise"
printf '#!/bin/sh\nexec sleep 1\n' > "$h/bin/hyprpolkitagent"; chmod +x "$h/bin/hyprpolkitagent"
RICE_POLKIT_PAT="^нет-такого-агента$" HOME="$h/home" XDG_RUNTIME_DIR="$h/run" PATH="$h/bin:$PATH" bash "$RICEB" up polkit; sleep 0.4
grep -q "^polkit .*/hyprpolkitagent$" "$h/sup" || { cat "$h/sup" 2>/dev/null; pgrep -af "polkit.*(agent|authentication)|hyprpolkitagent" | cut -c1-200; exit 1; }
grep -qE '^ALL="[^"]* polkit ' "$RICEB" && grep -q "polkit) pkill" "$RICEB" && grep -q "polkit       " "$RICEB"
PKEOF
check "rice up polkit: запускает найденный агент под надзором, rice stop и status знают службу" bash "$DPT/pk.sh"
cat > "$DPT/pk2.sh" <<'PKEOF'
# путь агента в Fedora не проверен: если его нет в списке известных мест, `rice up polkit` ищет файл в списке пакета (rpm -ql)
h="$DPT/pk2"; rm -rf "$h"; mkdir -p "$h/bin" "$h/home/.local/bin" "$h/run" "$h/pkg/xfce-polkit"
printf '#!/bin/sh\necho "$*" >> "%s/sup"\n' "$h" > "$h/home/.local/bin/supervise"; chmod +x "$h/home/.local/bin/supervise"
printf '#!/bin/sh\nexec sleep 1\n' > "$h/pkg/xfce-polkit/xfce-polkit"; chmod +x "$h/pkg/xfce-polkit/xfce-polkit"
printf '#!/bin/sh\n[ "$1" = -ql ] && [ "$2" = xfce-polkit ] && { echo "%s/pkg/xfce-polkit"; echo "%s/pkg/xfce-polkit/xfce-polkit"; echo "/usr/share/doc/xfce-polkit/README"; }\n' "$h" "$h" > "$h/bin/rpm"; chmod +x "$h/bin/rpm"
RICE_POLKIT_PAT="^нет-такого-агента$" HOME="$h/home" XDG_RUNTIME_DIR="$h/run" PATH="$h/bin:$PATH" bash "$RICEB" up polkit; sleep 0.4
grep -q "^polkit .*/pkg/xfce-polkit/xfce-polkit$" "$h/sup" || { cat "$h/sup" 2>/dev/null; exit 1; }
PKEOF
check "rice up polkit: агента нет в известных местах, берёт исполняемый файл из списка файлов пакета (rpm -ql), каталог пропускает" bash "$DPT/pk2.sh"
rm -rf "${DPT:?}"
unset DPT RICEB

echo "== календарь: события =="
if command -v node >/dev/null 2>&1; then
check "календарь: события добавляются и удаляются по тексту файла (чужие строки и комментарии остаются, неверная дата и пустой текст отвергаются)" node - "$D/config/quickshell/shell.qml" <<'JS'
const fs = require("fs");
const src = fs.readFileSync(process.argv[2], "utf8");
const a = src.indexOf("  function parseEvents(txt) {");
const b = src.indexOf("  function pmSet(mode) {");
if (a < 0 || b < a) { console.error("не нашёл функции событий"); process.exit(1); }
let body = src.slice(a, b).replace(/^\s*property string evRaw: ""\s*$/m, "");
const run = new Function("written", `
  let events = [], evKeys = {}, evRaw = "";
  const evFile = { setText: t => { written.push(t); } };
  ${body}
  return { add: addEvent, del: delEvent, state: () => ({ events, evKeys, evRaw }), load: t => { evRaw = t; parseEvents(t); } };
`);
const assert = require("assert");
const written = [];
const c = run(written);
c.load("# мои дела\n2026-12-20 день рождения\n\nпросто строка\n2026-12-18 стоматолог\n");
assert.deepStrictEqual(c.state().events.map(e => e.date + "|" + e.text), ["2026-12-18|стоматолог", "2026-12-20|день рождения"]);
assert.strictEqual(c.add("2026-12-25", "  Новый год\n"), true);
let t = written[written.length - 1];
assert.ok(t.startsWith("# мои дела\n2026-12-20 день рождения\n\nпросто строка\n2026-12-18 стоматолог\n"), t);
assert.ok(t.endsWith("2026-12-25 Новый год\n"), JSON.stringify(t));
assert.strictEqual(c.state().evKeys["2026-12-25"], true);
assert.strictEqual(c.add("2026-12-25", "   "), false);
assert.strictEqual(c.add("25.12", "не та дата"), false);
assert.strictEqual(c.add("2026-12-25", ""), false);
const n = written.length;
c.del("2026-12-20", "день рождения");
t = written[written.length - 1];
assert.ok(!t.includes("день рождения") && t.includes("# мои дела") && t.includes("просто строка") && t.includes("стоматолог") && t.includes("Новый год"), t);
c.del("2026-01-01", "такого нет");
assert.strictEqual(written.length, n + 1, "удаление несуществующего ничего не пишет");
// файл без конечного перевода строки и пустой файл
const c2 = run([]); c2.load("2026-12-18 a");
c2.add("2026-12-19", "b"); assert.strictEqual(c2.state().evRaw, "2026-12-18 a\n2026-12-19 b\n");
const c3 = run([]); c3.load(""); c3.add("2026-12-19", "b"); assert.strictEqual(c3.state().evRaw, "2026-12-19 b\n");
JS
else echo " [skip] node не установлен"; fi
check "календарь SUPER+W: стрелки месяцев, выбор дня, поле нового события и удаление, события пишутся через sh.addEvent/delEvent" bash -c 'q="$0/config/quickshell"
  for w in "w.mo -= 1" "w.mo += 1" "selKey" "evIn" "sh.addEvent" "sh.delEvent" "новое событие на"; do grep -qF -- "$w" "$q/WCalendar.qml" || { echo "нет $w"; exit 1; }; done
  grep -q "function addEvent" "$q/shell.qml" && grep -q "function delEvent" "$q/shell.qml" && ! grep -q "events.txt)" "$q/WCalendar.qml"' "$D"

echo "== Telegram и Discord: rice-scratchd, scratch list =="
SDB="$D/local/bin/rice-scratchd"
SDT=$(mktemp -d); mkdir -p "$SDT/bin"
cat > "$SDT/bin/hyprctl" <<'EOF'
#!/bin/sh
case "$1 $2" in
  "clients -j") cat "$SD_CLIENTS" ;;
  "monitors -j") cat "$SD_MONS" ;;
  "activewindow -j") cat "$SD_ACTIVE" ;;
  dispatch*) shift; echo "$*" >> "$SD_CALLS" ;;
esac
EOF
printf '#!/bin/sh\nprintf "tg|org\\\\.telegram\\\\.desktop|TelegramDesktop\\ndc|discord|vesktop\\n"\n' > "$SDT/bin/scratch"
chmod +x "$SDT/bin/"*
cat > "$SDT/server.py" <<'EOF'
import os, socket, sys, time
path = sys.argv[1]
if os.path.exists(path): os.unlink(path)
s = socket.socket(socket.AF_UNIX); s.bind(path); s.listen(1)
c, _ = s.accept()
for line in sys.stdin.read().splitlines():
    c.sendall((line + "\n").encode()); time.sleep(0.15)
time.sleep(0.6)
c.close()
EOF
export SDT SDB
sdrun() {  # sdrun "события": запускает сервер событий и демон, ждёт конец
  : > "$SDT/calls"
  printf '%s\n' "$1" | python3 -I "$SDT/server.py" "$SDT/sock" & local sp=$!
  sleep 0.4
  SD_CLIENTS="$SDT/clients.json" SD_MONS="$SDT/mons.json" SD_ACTIVE="$SDT/active.json" SD_CALLS="$SDT/calls" PATH="$SDT/bin:$PATH" \
  RICE_HYPRCTL="$SDT/bin/hyprctl" RICE_SCRATCH_SOCK="$SDT/sock" RICE_SCRATCH_STATE="$SDT/state.conf" RICE_SCRATCH_BIN="$SDT/bin/scratch" RICE_SCRATCH_DELAY=0.05 RICE_SCRATCH_QUIET="${SD_QUIET:-999}" \
  timeout 15 python3 -I "$SDB"; local rc=$?; wait $sp; return $rc
}
export -f sdrun
cat > "$SDT/mons.json" <<'EOF'
[{"name":"eDP-1","focused":true,"activeWorkspace":{"id":2,"name":"2"},"specialWorkspace":{"id":-98,"name":"special:tg"}}]
EOF
check "rice-scratchd: чужое обычное окно, открывшееся поверх Telegram, переезжает на текущий рабочий стол, скрытый стол убирается" bash -c '
  printf "%s" "[{\"address\":\"0xabc\",\"class\":\"org.gnome.Loupe\",\"title\":\"photo\",\"floating\":false,\"workspace\":{\"name\":\"special:tg\"},\"size\":[800,600]}]" > "$SDT/clients.json"
  printf "%s" "{\"address\":\"0xabc\"}" > "$SDT/active.json"
  sdrun "openwindow>>abc,special:tg,org.gnome.Loupe,photo"; [ $? = 1 ] || exit 1
  grep -qx "hl.dsp.window.move({ workspace = 2 })" "$SDT/calls" && grep -qx "hl.dsp.workspace.toggle_special(\"tg\")" "$SDT/calls" || { cat "$SDT/calls"; exit 2; }
  [ "$(grep -n "window.move" "$SDT/calls" | cut -d: -f1)" -lt "$(grep -n toggle_special "$SDT/calls" | cut -d: -f1)" ]'
check "rice-scratchd: не трогает окна самого Telegram, плавающие диалоги, порталы, окна на других столах и скрытый (не видимый) стол" bash -c '
  one() { printf "%s" "[{\"address\":\"0xabc\",\"class\":\"$1\",\"title\":\"t\",\"floating\":$2,\"workspace\":{\"name\":\"$3\"},\"size\":[800,600]}]" > "$SDT/clients.json"
          printf "%s" "{\"address\":\"0xabc\"}" > "$SDT/active.json"; sdrun "openwindow>>abc,$3,$1,t"; [ -s "$SDT/calls" ] && echo "тронул: $1 $2 $3" && return 1; return 0; }
  one org.telegram.desktop false special:tg && one TelegramDesktop false special:tg && one org.gnome.Loupe true special:tg &&
  one xdg-desktop-portal-gtk false special:tg && one org.gnome.Loupe false 2 && one org.gnome.Loupe false special:magic || exit 1
  cat > "$SDT/mons.json" <<EOT
[{"name":"eDP-1","focused":true,"activeWorkspace":{"id":2,"name":"2"},"specialWorkspace":{"id":0,"name":""}}]
EOT
  one org.gnome.Loupe false special:tg; r=$?
  cat > "$SDT/mons.json" <<EOT
[{"name":"eDP-1","focused":true,"activeWorkspace":{"id":2,"name":"2"},"specialWorkspace":{"id":-98,"name":"special:tg"}}]
EOT
  exit $r'
check "rice-scratchd: размер окна Telegram и Discord запоминается при закрытии скрытого стола (окно просмотра медиа и крошечные размеры не в счёт)" bash -c '
  cat > "$SDT/clients.json" <<EOT
[{"address":"0x1","class":"org.telegram.desktop","title":"Telegram (3)","floating":true,"workspace":{"name":"special:tg"},"size":[1344,864]},
 {"address":"0x2","class":"org.telegram.desktop","title":"Media viewer","floating":true,"workspace":{"name":"special:tg"},"size":[900,700]},
 {"address":"0x3","class":"discord","title":"Discord","floating":true,"workspace":{"name":"special:dc"},"size":[1100,700]},
 {"address":"0x4","class":"firefox","title":"x","floating":true,"workspace":{"name":"special:tg"},"size":[500,500]}]
EOT
  printf "%s" "{}" > "$SDT/active.json"; rm -f "$SDT/state.conf"
  sdrun "activespecial>>,eDP-1"; [ $? = 1 ] || exit 1
  [ "$(sort "$SDT/state.conf")" = "$(printf "dc 1100 700\ntg 1344 864")" ] || { cat "$SDT/state.conf"; exit 2; }
  sed -i "s/\[1344,864\]/[120,90]/" "$SDT/clients.json"
  sdrun "activespecial>>,eDP-1"; grep -qx "tg 1344 864" "$SDT/state.conf"'
check "rice-scratchd: положение окна запоминается долей экрана (с масштабом и поворотом), в пределах 0..90 %; без данных об экране остаётся только размер; старые пиксельные строки читаются как размер" bash -c '
  cat > "$SDT/clients.json" <<EOT
[{"address":"0x1","class":"org.telegram.desktop","title":"Telegram","floating":true,"workspace":{"name":"special:tg"},"size":[1344,864],"at":[2020,50],"monitor":1},
 {"address":"0x3","class":"discord","title":"Discord","floating":true,"workspace":{"name":"special:dc"},"size":[1100,700],"at":[30,40],"monitor":7}]
EOT
  printf "%s" "[{\"id\":0,\"x\":0,\"y\":0,\"width\":1920,\"height\":1080,\"scale\":1.0,\"transform\":0},{\"id\":1,\"x\":1920,\"y\":0,\"width\":5120,\"height\":2880,\"scale\":2.0,\"transform\":0},{\"id\":7,\"x\":0,\"y\":0,\"width\":1080,\"height\":1920,\"scale\":1.0,\"transform\":1}]" > "$SDT/mons.json"
  printf "%s" "{}" > "$SDT/active.json"; rm -f "$SDT/state.conf"
  sdrun "activespecial>>,eDP-1"
  # tg: x = 2020 - 1920 = 100 из 2560 логических (5120 / 2) = 4 %, y = 50 из 1440 = 3 %; dc на экране 7 повёрнут: логически 1920x1080, 30/1920 = 2 %, 40/1080 = 4 %
  [ "$(sort "$SDT/state.conf")" = "$(printf "dc 1100 700 2%% 4%%\ntg 1344 864 4%% 3%%")" ] || { cat "$SDT/state.conf"; exit 1; }
  # окно частично за краем экрана: угол прижимается к 0..90 %
  sed -i "s/\"at\":\[2020,50\]/\"at\":[1000,-200]/; s/\"at\":\[30,40\]/\"at\":[9999,40]/" "$SDT/clients.json"
  sed -i "s/\"monitor\":1/\"monitor\":0/" "$SDT/clients.json"; rm -f "$SDT/state.conf"; sdrun "activespecial>>,eDP-1"
  [ "$(sort "$SDT/state.conf")" = "$(printf "dc 1100 700 90%% 4%%\ntg 1344 864 52%% 0%%")" ] || { cat "$SDT/state.conf"; exit 4; }
  rm -f "$SDT/mons.json"; rm -f "$SDT/state.conf"; sdrun "activespecial>>,eDP-1"
  [ "$(sort "$SDT/state.conf")" = "$(printf "dc 1100 700\ntg 1344 864")" ] || { cat "$SDT/state.conf"; exit 2; }
  printf "tg 800 600 10 20\n" > "$SDT/state.conf"; sdrun "activespecial>>,eDP-1"; grep -qx "tg 1344 864" "$SDT/state.conf"' 
check "scratch list: tg и dc с регулярными выражениями классов, свои приложения из scratch.conf добавляются" bash -c '
  out=$(XDG_CONFIG_HOME="$SDT/xdg" bash "$0" list); grep -q "^tg|.*TelegramDesktop" <<<"$out" && grep -q "^dc|.*vesktop" <<<"$out" || exit 1
  mkdir -p "$SDT/xdg/fedoraas"; printf "# мои\nnotes|^notes-app$|notes-app --x\n" > "$SDT/xdg/fedoraas/scratch.conf"
  out=$(XDG_CONFIG_HOME="$SDT/xdg" bash "$0" list); grep -Fqx "notes|^notes-app\$" <<<"$out" && [ "$(wc -l <<<"$out")" = 3 ]' "$D/local/bin/scratch"
check "rice-scratchd: значок в трее: окно приложения, появившееся на скрытом столе, показывается; сразу после входа (автозапуск) нет, кроме окна, которое перед этим закрывали" bash -c '
  hidden() { cat > "$SDT/mons.json" <<EOT
[{"name":"eDP-1","focused":true,"activeWorkspace":{"id":2,"name":"2"},"specialWorkspace":{"id":0,"name":""}}]
EOT
  }
  win() { printf "%s" "[{\"address\":\"0xabc\",\"class\":\"org.telegram.desktop\",\"title\":\"Telegram\",\"floating\":true,\"workspace\":{\"name\":\"special:tg\"},\"size\":[1000,700]}]" > "$SDT/clients.json"; printf "%s" "{}" > "$SDT/active.json"; }
  hidden; win
  # 1) тишина после входа: окно из автозапуска остаётся спрятанным
  SD_QUIET=999 sdrun "openwindow>>def,special:tg,org.telegram.desktop,Telegram"; ! grep -q toggle_special "$SDT/calls" || { echo "всплыло при входе"; exit 1; }
  # 2) тишина кончилась: значок в трее, окно появилось: показываем
  SD_QUIET=0 sdrun "openwindow>>def,special:tg,org.telegram.desktop,Telegram"; grep -qx "hl.dsp.workspace.toggle_special(\"tg\")" "$SDT/calls" || { echo "не показал"; exit 2; }
  # 3) окно закрыли, потом открыли: показываем даже в тишине
  SD_QUIET=999 sdrun "closewindow>>abc
openwindow>>def,special:tg,org.telegram.desktop,Telegram"; grep -qx "hl.dsp.workspace.toggle_special(\"tg\")" "$SDT/calls" || { echo "после закрытия не показал"; exit 3; }
  # 4) скрытый стол уже на экране (SUPER+T): второго переключения нет
  cat > "$SDT/mons.json" <<EOT
[{"name":"eDP-1","focused":true,"activeWorkspace":{"id":2,"name":"2"},"specialWorkspace":{"id":-98,"name":"special:tg"}}]
EOT
  SD_QUIET=0 sdrun "openwindow>>def,special:tg,org.telegram.desktop,Telegram"; ! grep -q toggle_special "$SDT/calls" || exit 4
  hidden; true'
check "scratch: после первого запуска не переключает скрытый стол второй раз, если rice-scratchd уже показал окно" bash -c 'grep -q "special_shown()" "$0" && grep -q "special_shown \"\$name\" || disp" "$0"' "$D/local/bin/scratch"
check "monochrome.lua читает запомненный размер окон Telegram и Discord, rice держит службу scratchd" bash -c 'm="$0/config/hypr/monochrome.lua"; r="$0/local/bin/rice"
  grep -q "scratch-size.conf" "$m" && grep -q "size or \"70% 80%\"" "$m" && grep -q "r.move = pos else r.center = true" "$m" && grep -q "scratch_rule(\"telegram\", \"tg\"" "$m" && grep -q "scratch_rule(\"discord\", \"dc\"" "$m" &&
  grep -q "size = w \.\. \" \" \.\. h" "$m" && ! grep -q "w \.\. \"x\" \.\. h" "$m" && grep -q "monitor_w\*%.2f" "$m" && grep -q "monitor_h\*%.2f" "$m" &&
  grep -q "^    scratchd)" "$r" && grep -qE "^ALL=\"[^\"]* scratchd " "$r" && grep -q "start scratchd" "$r"' "$D"
rm -rf "${SDT:?}"
unset SDT SDB

echo "== мониторы (rice-monitors, страница «Мониторы») =="
RMB="$D/local/bin/rice-monitors"
MT=$(mktemp -d)
mkdir -p "$MT/bin" "$MT/cfg" "$MT/hypr" "$MT/state"
cat > "$MT/mon2.json" <<'JSON'
[{"id":0,"name":"eDP-1","description":"Chimei Innolux 0x1234","width":1920,"height":1080,"refreshRate":143.98,"x":0,"y":0,"scale":1.0,"transform":0,"vrr":false,"disabled":false,"mirrorOf":"none","availableModes":["1920x1080@143.98Hz","1920x1080@60.01Hz","1280x720@60.00Hz"]},
 {"id":1,"name":"DP-1","description":"Dell U2720Q","width":3840,"height":2160,"refreshRate":59.997,"x":1920,"y":0,"scale":1.5,"transform":0,"vrr":false,"disabled":false,"mirrorOf":"none","availableModes":["3840x2160@60.00Hz","3840x2160@30.00Hz","1920x1080@60.00Hz"]}]
JSON
cat > "$MT/mon1.json" <<'JSON'
[{"id":0,"name":"eDP-1","description":"Chimei Innolux 0x1234","width":1920,"height":1080,"refreshRate":143.98,"x":0,"y":0,"scale":1.0,"transform":0,"vrr":false,"disabled":false,"mirrorOf":"none","availableModes":["1920x1080@143.98Hz","1920x1080@60.01Hz","1280x720@60.00Hz"]}]
JSON
cp "$MT/mon2.json" "$MT/mon.json"
cat > "$MT/bin/hyprctl" <<EOF
#!/bin/sh
case "\$1 \$2 \$3" in "monitors all -j") cat "$MT/mon.json" ;; esac
EOF
chmod +x "$MT/bin/hyprctl"
cat > "$MT/list_check.py" <<'PY'
import json, sys
d = json.load(sys.stdin)
m = {x["name"]: x for x in d["monitors"]}
assert d["ok"] and set(m) == {"eDP-1", "DP-1"}, m.keys()
e = m["eDP-1"]
assert e["rate"] == "143.98" and e["preferred"] == "1920x1080@143.98", (e["rate"], e["preferred"])
g = e["modes"][0]
assert g["res"] == "1920x1080" and g["rates"] == ["143.98", "60.01"], g
assert g["scales"] == ["1", "1.25", "1.5", "2", "2.5", "3"], g["scales"]
assert m["DP-1"]["scale"] == "1.5" and m["DP-1"]["modes"][0]["scales"][0] == "1"
assert d["pending"] == 0 and e["userlua"] is False and e["saved"] == {}
PY
export RICE_HYPRCTL="$MT/bin/hyprctl" RICE_SETTINGS_DIR="$MT/cfg" RICE_HYPR_DIR="$MT/hypr" RICE_STATE_DIR="$MT/state" RICE_BIN="$D/local/bin" RICE_SETTINGS_BIN="$RS" RICE_NO_RELOAD=1
mmr() { rm -f "$MT/cfg/settings.conf" "$MT/state/monitors-pending" "$MT/hypr/user.lua" "$MT/hypr/settings.lua"; cp "$MT/mon2.json" "$MT/mon.json"; }
check "rice-monitors list: экраны, режимы (рекомендуемый первым), масштабы только допустимые для разрешения, частота ближайшая" bash -c '
  python3 "$1" list | python3 -I "$0/list_check.py"' "$MT" "$RMB"
check "rice-monitors set: режим и масштаб попадают в настройки и в settings.lua, идёт отсчёт, «оставить» закрепляет" bash -c '
  mmr() { rm -f "$0/cfg/settings.conf" "$0/state/monitors-pending" "$0/hypr/user.lua" "$0/hypr/settings.lua"; }
  mmr; export RICE_MON_SECS=6
  out=$(python3 "$1" set eDP-1 mode=1920x1080@60 scale=1.25) || exit 1
  [ "$(head -n1 <<<"$out")" = "ok 6" ] || exit 2
  grep -qx "mon.eDP-1.mode=1920x1080@60.01" "$0/cfg/settings.conf" && grep -qx "mon.eDP-1.scale=1.25" "$0/cfg/settings.conf" || exit 3
  grep -qF "hl.monitor({ output = \"eDP-1\", mode = \"1920x1080@60.01\", position = \"auto\", scale = 1.25 })" "$0/hypr/settings.lua" || exit 4
  python3 "$1" status | grep -q "^pending [1-6]$" || exit 5
  python3 "$1" list | python3 -I -c "import json,sys; d=json.load(sys.stdin); assert 1 <= d[\"pending\"] <= 6 and d[\"monitors\"][0][\"saved\"][\"scale\"] == \"1.25\"" || exit 6
  python3 "$1" keep >/dev/null; [ "$(python3 "$1" status)" = idle ] || exit 7
  sleep 7; grep -qx "mon.eDP-1.scale=1.25" "$0/cfg/settings.conf"' "$MT" "$RMB"
check "rice-monitors: без подтверждения через срок прежние настройки возвращаются сами (и остальные настройки не трогаются)" bash -c '
  rm -f "$0/cfg/settings.conf" "$0/state/monitors-pending" "$0/hypr/user.lua" "$0/hypr/settings.lua"
  printf "blur=0\nmon.DP-1.scale=2\n" > "$0/cfg/settings.conf"; export RICE_MON_SECS=1
  python3 "$1" set eDP-1 scale=1.5 mode=1280x720 >/dev/null || exit 1
  grep -qx "mon.eDP-1.scale=1.5" "$0/cfg/settings.conf" || exit 2
  sleep 3
  [ "$(python3 "$1" status)" = idle ] || exit 3
  ! grep -q "eDP-1" "$0/cfg/settings.conf" && grep -qx "blur=0" "$0/cfg/settings.conf" && grep -qx "mon.DP-1.scale=2" "$0/cfg/settings.conf" && ! grep -q "eDP-1" "$0/hypr/settings.lua"' "$MT" "$RMB"
check "rice-monitors: несколько смен подряд откатываются к самому первому состоянию, revert возвращает сразу" bash -c '
  rm -f "$0/cfg/settings.conf" "$0/state/monitors-pending" "$0/hypr/user.lua" "$0/hypr/settings.lua"; export RICE_MON_SECS=8
  python3 "$1" set eDP-1 scale=1.25 >/dev/null; python3 "$1" set eDP-1 rotate=2 >/dev/null || exit 1
  grep -qx "mon.eDP-1.rotate=2" "$0/cfg/settings.conf" && grep -qx "mon.eDP-1.scale=1.25" "$0/cfg/settings.conf" || exit 2
  python3 "$1" revert | grep -q "ok" || exit 3
  ! grep -q "eDP-1" "$0/cfg/settings.conf" || exit 4
  [ "$(python3 "$1" status)" = idle ] && python3 "$1" revert | grep -q "нечего"' "$MT" "$RMB"
check "rice-monitors recover: не подтверждённая смена после сбоя или перезагрузки откатывается, идущая сейчас остаётся" bash -c '
  rm -f "$0/cfg/settings.conf" "$0/state/monitors-pending" "$0/hypr/user.lua" "$0/hypr/settings.lua"
  printf "blur=0\nmon.eDP-1.scale=1.25\n" > "$0/cfg/settings.conf"
  printf "{\"deadline\": 1, \"undo\": [\"mon.DP-1.scale=2\"]}" > "$0/state/monitors-pending"
  python3 "$1" recover || exit 1
  grep -qx "mon.DP-1.scale=2" "$0/cfg/settings.conf" && ! grep -q "eDP-1" "$0/cfg/settings.conf" && grep -qx "blur=0" "$0/cfg/settings.conf" || exit 2
  [ ! -e "$0/state/monitors-pending" ] || exit 3
  printf "{\"deadline\": %s, \"undo\": []}" "$(( $(date +%s) + 60 ))" > "$0/state/monitors-pending"
  python3 "$1" recover; [ -e "$0/state/monitors-pending" ] && grep -qx "mon.DP-1.scale=2" "$0/cfg/settings.conf"' "$MT" "$RMB"
check "rice-monitors set pos: положение считается по живым размерам соседа с учётом его масштаба и нового масштаба самого экрана" bash -c '
  p() { local s=$1; shift; rm -f "$0/cfg/settings.conf" "$0/state/monitors-pending"; export RICE_MON_SECS=30; python3 "$s" set "$@" >/dev/null || return 1; grep -x "mon.$1.pos=.*" "$0/cfg/settings.conf" | cut -d= -f2; }
  [ "$(p "$1" eDP-1 pos=right-of:DP-1)" = 4480x0 ] || exit 1
  [ "$(p "$1" eDP-1 pos=left-of:DP-1)" = 0x0 ] || exit 2
  [ "$(p "$1" eDP-1 pos=below:DP-1)" = 1920x1440 ] || exit 3
  [ "$(p "$1" eDP-1 pos=above:DP-1)" = 1920x-1080 ] || exit 4
  [ "$(p "$1" eDP-1 scale=2 pos=left-of:DP-1)" = 960x0 ] || exit 5
  [ "$(p "$1" DP-1 pos=right-of:eDP-1)" = 1920x0 ] || exit 6
  [ "$(p "$1" DP-1 pos=-1920x300)" = -1920x300 ] || exit 7
  rm -f "$0/cfg/settings.conf" "$0/state/monitors-pending"
  ! python3 "$1" set eDP-1 pos=right-of:eDP-1 2>/dev/null && ! python3 "$1" set eDP-1 pos=right-of:HDMI-A-9 2>/dev/null && [ ! -s "$0/cfg/settings.conf" ]' "$MT" "$RMB"
check "rice-monitors: единственный экран выключить нельзя, второй можно (disabled в settings.lua), дублирование и снятие дублирования" bash -c '
  rm -f "$0/cfg/settings.conf" "$0/state/monitors-pending" "$0/hypr/settings.lua"; export RICE_MON_SECS=30
  cp "$0/mon1.json" "$0/mon.json"
  ! python3 "$1" set eDP-1 on=0 2>"$0/err" && grep -q "единственный" "$0/err" && [ ! -s "$0/cfg/settings.conf" ] || exit 1
  cp "$0/mon2.json" "$0/mon.json"
  python3 "$1" set DP-1 on=0 >/dev/null || exit 2
  grep -qx "mon.DP-1.off=1" "$0/cfg/settings.conf" && grep -qF "disabled = true" "$0/hypr/settings.lua" || exit 3
  python3 "$1" set DP-1 on=1 >/dev/null; ! grep -q "off" "$0/cfg/settings.conf" || exit 4
  python3 "$1" set eDP-1 mirror=DP-1 >/dev/null || exit 5
  grep -qF "mirror = \"DP-1\"" "$0/hypr/settings.lua" || exit 6
  ! python3 "$1" set eDP-1 mirror=eDP-1 2>/dev/null || exit 7
  python3 "$1" set eDP-1 mirror=none >/dev/null; ! grep -q "mirror" "$0/cfg/settings.conf"' "$MT" "$RMB"
check "rice-monitors: своя строка hl.monitor в user.lua сильнее настроек: set отказывает (закомментированная строка не считается), list это показывает" bash -c '
  rm -f "$0/cfg/settings.conf" "$0/state/monitors-pending"; export RICE_MON_SECS=30
  printf -- "-- hl.monitor({ output = \"DP-1\", mode = \"preferred\" })\nhl.monitor({ output = \"eDP-1\", mode = \"1920x1080@144\", position = \"0x0\", scale = 1 })\n" > "$0/hypr/user.lua"
  ! python3 "$1" set eDP-1 scale=2 2>"$0/err" && grep -q "user.lua" "$0/err" && [ ! -s "$0/cfg/settings.conf" ] || exit 1
  python3 "$1" set DP-1 scale=2 >/dev/null || exit 2
  python3 "$1" list | python3 -I -c "import json,sys; m={x[\"name\"]: x for x in json.load(sys.stdin)[\"monitors\"]}; assert m[\"eDP-1\"][\"userlua\"] is True and m[\"DP-1\"][\"userlua\"] is False"; r=$?
  rm -f "$0/hypr/user.lua"; exit $r' "$MT" "$RMB"
check "rice-monitors: неверные режим, масштаб, поворот, поле и имя экрана отвергаются, ничего не записывается" bash -c '
  rm -f "$0/cfg/settings.conf" "$0/state/monitors-pending"; export RICE_MON_SECS=30
  for a in "eDP-1 mode=1920x1080@30" "eDP-1 mode=1111x1000" "eDP-1 mode=abc" "eDP-1 scale=9" "eDP-1 scale=x" "eDP-1 rotate=5" "eDP-1 vrr=3" "eDP-1 on=2" "eDP-1 color=red" "eDP-1 scale" "HDMI-A-9 scale=1" "e/DP scale=1" "eDP-1"; do
    python3 "$1" set $a >/dev/null 2>&1 && { echo "принял: $a"; exit 1; }
  done
  [ ! -s "$0/cfg/settings.conf" ] && [ ! -e "$0/state/monitors-pending" ]' "$MT" "$RMB"
check "rice-monitors: частота без дробной части подбирается по списку экрана, а без разрешения берётся самая высокая" bash -c '
  rm -f "$0/cfg/settings.conf" "$0/state/monitors-pending"; export RICE_MON_SECS=30
  python3 "$1" set eDP-1 mode=1920x1080@144 >/dev/null; grep -qx "mon.eDP-1.mode=1920x1080@143.98" "$0/cfg/settings.conf" || exit 1
  python3 "$1" set eDP-1 mode=1920x1080 >/dev/null; grep -qx "mon.eDP-1.mode=1920x1080@143.98" "$0/cfg/settings.conf" || exit 2
  python3 "$1" set eDP-1 mode=highrr >/dev/null; grep -qx "mon.eDP-1.mode=highrr" "$0/cfg/settings.conf"' "$MT" "$RMB"
check "rice-settings monitors-write: заменяет только настройки мониторов, чужие строки и неверные значения отвергает" bash -c '
  rm -f "$0/cfg/settings.conf" "$0/hypr/settings.lua"; printf "blur=0\nmon.eDP-1.scale=2\nmon.DP-1.vrr=1\n" > "$0/cfg/settings.conf"
  printf "mon.eDP-1.mode=1920x1080@60.01\nmon.eDP-1.pos=-100x20\n" | bash "$1" monitors-write || exit 1
  [ "$(grep -c "" "$0/cfg/settings.conf")" = 3 ] && grep -qx "blur=0" "$0/cfg/settings.conf" && grep -qx "mon.eDP-1.pos=-100x20" "$0/cfg/settings.conf" && ! grep -q "DP-1.vrr" "$0/cfg/settings.conf" || exit 2
  cp "$0/cfg/settings.conf" "$0/before"
  for bad in "blur=1" "mon.eDP-1.scale=9" "mon.eDP-1.color=red" "mon.eDP-1.mirror=eDP-1" "mon.a.b.mode=preferred" "mon.eDP-1.pos=1920" "mon.eDP-1.rotate=4"; do
    printf "%s\n" "$bad" | bash "$1" monitors-write 2>/dev/null && { echo "принял: $bad"; exit 3; }
    cmp -s "$0/before" "$0/cfg/settings.conf" || { echo "изменил при отказе: $bad"; exit 4; }
  done
  : | bash "$1" monitors-write; ! grep -q "^mon\." "$0/cfg/settings.conf" && grep -qx "blur=0" "$0/cfg/settings.conf"' "$MT" "$RS"
check "rice-settings: все поля монитора собираются в одну строку hl.monitor, reset monitors и unset убирают настройки" bash -c '
  rm -f "$0/cfg/settings.conf" "$0/hypr/settings.lua"
  printf "mon.DP-1.mode=3840x2160@60.00\nmon.DP-1.pos=1920x0\nmon.DP-1.scale=1.5\nmon.DP-1.rotate=1\nmon.DP-1.vrr=2\nmon.DP-1.mirror=eDP-1\nmon.DP-1.off=1\nmon.eDP-1.rotate=2\n" > "$0/cfg/settings.conf"
  bash "$1" apply >/dev/null || exit 1
  grep -qF "try(\"монитор DP-1\", function() hl.monitor({ output = \"DP-1\", mode = \"3840x2160@60.00\", position = \"1920x0\", scale = 1.5, transform = 1, vrr = 2, mirror = \"eDP-1\", disabled = true }) end)" "$0/hypr/settings.lua" || { cat "$0/hypr/settings.lua"; exit 2; }
  grep -qF "hl.monitor({ output = \"eDP-1\", mode = \"preferred\", position = \"auto\", scale = \"auto\", transform = 2 })" "$0/hypr/settings.lua" || exit 3
  bash "$1" set mon.eDP-1.scale 1.25 >/dev/null || exit 4
  ! bash "$1" set mon.eDP-1.scale 5 2>/dev/null && ! bash "$1" set mon.eDP-1.mirror eDP-1 2>/dev/null && ! bash "$1" set mon.eDP-1.zzz 1 2>/dev/null || exit 5
  bash "$1" unset mon.eDP-1.rotate >/dev/null; grep -qF "scale = 1.25 })" "$0/hypr/settings.lua" && ! grep -q "transform = 2" "$0/hypr/settings.lua" || exit 6
  bash "$1" reset monitors >/dev/null; ! grep -q "hl.monitor" "$0/hypr/settings.lua" && ! grep -q "^mon\." "$0/cfg/settings.conf"' "$MT" "$RS"
check "rice up без имени сначала зовёт rice-monitors recover, а rice up ИМЯ нет" bash -c '
  h="$0/up"; rm -rf "$h"; mkdir -p "$h/home/.local/bin" "$h/run"
  printf "#!/bin/sh\necho \"monitors \$*\" >> \"%s/calls\"\n" "$h" > "$h/home/.local/bin/rice-monitors"; chmod +x "$h/home/.local/bin/rice-monitors"
  : > "$h/calls"; HOME="$h/home" XDG_RUNTIME_DIR="$h/run" bash "$1" up autostart </dev/null >/dev/null 2>&1; sleep 0.3
  ! grep -q recover "$h/calls" || exit 1
  HOME="$h/home" XDG_RUNTIME_DIR="$h/run" bash "$1" up </dev/null >/dev/null 2>&1; sleep 0.5
  grep -qx "monitors recover" "$h/calls"; r=$?; rm -rf "$h"; exit $r' "$MT" "$RICE_BIN_F"
check "README описывает страницу «Мониторы», откат и приоритет user.lua" bash -c 'grep -q "^## Мониторы" "$ALLDOCS" && grep -q "rice-monitors" "$ALLDOCS" && grep -q "вернуть сейчас" "$ALLDOCS" && grep -q "hl.monitor" "$ALLDOCS"' "$ROOT"
check "Quickshell: страница «Мониторы» подключена к окну настроек и работает через rice-monitors с откатом" bash -c '
  q="$0"; for w in "rice-monitors" "\"set\"" "\"keep\"" "\"revert\"" "\"reset\"" "pending" "mode=" "scale=" "rotate=" "vrr=" "pos=" "mirror=" "on="; do grep -q -- "$w" "$q/SettingsMonitors.qml" || { echo "нет $w"; exit 1; }; done
  grep -q "SettingsMonitors" "$q/Settings.qml" && grep -q "SettingsMonitors" "$q/qmldir" && grep -q "id: \"monitors\"" "$q/Settings.qml"' "$D/config/quickshell"
unset RICE_HYPRCTL RICE_SETTINGS_DIR RICE_HYPR_DIR RICE_STATE_DIR RICE_BIN RICE_SETTINGS_BIN RICE_NO_RELOAD RICE_MON_SECS
rm -rf "${MT:?}"

echo "== прогон перед выпуском: swaync, двойные бинды, окно уведомлений =="
check "rice up swaync: сначала убирается swaync, поднятый systemd по D-Bus (иначе «already running» по кругу), потом запуск" bash -c '
  h=$(mktemp -d); mkdir -p "$h/home/.local/bin" "$h/bin" "$h/run"
  printf "#!/bin/sh\nshift; exec \"\$@\"\n" > "$h/home/.local/bin/supervise"
  printf "#!/bin/sh\necho \"systemctl \$*\" >> \"%s/log\"\n" "$h" > "$h/bin/systemctl"
  printf "#!/bin/sh\necho \"pkill \$*\" >> \"%s/log\"\n" "$h" > "$h/bin/pkill"
  printf "#!/bin/sh\necho pgrep >> \"%s/log\"; [ \$(grep -c pgrep \"%s/log\") -le 2 ]\n" "$h" "$h" > "$h/bin/pgrep"
  printf "#!/bin/sh\necho swaync >> \"%s/log\"\n" "$h" > "$h/bin/swaync"
  chmod +x "$h"/bin/* "$h/home/.local/bin/supervise"; : > "$h/log"
  HOME="$h/home" XDG_RUNTIME_DIR="$h/run" PATH="$h/bin:$PATH" bash "$0" up swaync </dev/null >/dev/null 2>&1
  for _ in $(seq 1 50); do grep -qx swaync "$h/log" && break; sleep 0.1; done
  want="systemctl --user stop swaync.service|pkill -x swaync|pgrep|pgrep|pgrep|swaync|"
  got=$(tr "\n" "|" < "$h/log"); rm -rf "$h"
  [ "$got" = "$want" ] || { echo "порядок: $got"; exit 1; }' "$D/local/bin/rice"
check "rice-check: стандартные клавиши из hyprland.lua, снятые райсом, не дубли; настоящий дубль виден" bash -c '
  h=$(mktemp -d); mkdir -p "$h/.config/hypr"; cp "$0/config/hypr/monochrome.lua" "$h/.config/hypr/"
  { echo "hl.bind(mainMod .. \" + SHIFT + S\", x)"
    for k in XF86AudioRaiseVolume XF86AudioLowerVolume XF86AudioMute XF86AudioMicMute XF86MonBrightnessUp XF86MonBrightnessDown; do echo "hl.bind(\"$k\", x)"; done
    echo "require(\"monochrome\")"; } > "$h/.config/hypr/hyprland.lua"
  out=$(HOME="$h" bash "$0/local/bin/rice-check" 2>&1)
  echo "$out" | grep -q "\[ ok \] двойных биндов нет" || { echo "$out" | grep -i "дважды\|биндов"; rm -rf "$h"; exit 1; }
  sed -i "1i hl.bind(mainMod .. \" + N\", x)" "$h/.config/hypr/hyprland.lua"
  out=$(HOME="$h" bash "$0/local/bin/rice-check" 2>&1); rm -rf "$h"
  echo "$out" | grep "назначены дважды" | grep -qF "+ N"' "$D"
check "уведомления по клику: маленькое окно только со списком, без дублей быстрых настроек" python3 -I -c '
import json, sys
c = json.load(open(sys.argv[1], encoding="utf-8"))
assert c["widgets"] == ["title", "notifications"] and set(c["widget-config"]) == set(c["widgets"]), c["widgets"]
assert c["fit-to-screen"] is False and c["control-center-height"] <= 500 and c["control-center-width"] <= 400
' "$D/config/swaync/config.json"

echo "== игровой режим по частям =="
GP=$(mktemp -d); mkdir -p "$GP/bin" "$GP/home/.local/bin" "$GP/home/.config/quickshell/scripts" "$GP/home/.config/fedoraas" "$GP/run"
for c in swaync-client systemd-inhibit; do printf '#!/bin/sh\necho "%s $*" >> "%s/log"\n[ "$1" = -D ] && echo false\nexit 0\n' "$c" "$GP" > "$GP/bin/$c"; done
cat > "$GP/bin/hyprctl" <<STUB
#!/bin/sh
echo "hyprctl \$*" >> "$GP/log"
case "\$1" in
  getoption) echo "int: 1" ;;
  clients) [ -e "$GP/game-open" ] && echo '[{"class": "steam_app_730"}]' || echo '[]' ;;
esac
exit 0
STUB
printf '#!/bin/sh\necho "perf $1" >> "%s/log"\ncase "$1" in lite) : > "%s/run/perf-lite" ;; full) rm -f "%s/run/perf-lite" ;; esac\n' "$GP" "$GP" "$GP" > "$GP/home/.local/bin/perf"
printf '#!/bin/sh\n[ "$1" = get ] && { echo balanced; exit 0; }\necho "power $*" >> "%s/log"\n' "$GP" > "$GP/home/.config/quickshell/scripts/power.sh"
chmod +x "$GP"/bin/* "$GP/home/.local/bin/perf"
cat > "$GP/env.sh" <<STUB
gp() { env HOME="$GP/home" XDG_RUNTIME_DIR="$GP/run" PATH="$GP/bin:/usr/bin:/bin" bash "$D/local/bin/game" "\$@"; }
# conf ключ=значение… ; журнал очищается
conf() { : > "$GP/home/.config/fedoraas/settings.conf"; for kv in "\$@"; do echo "\$kv" >> "$GP/home/.config/fedoraas/settings.conf"; done; : > "$GP/log"; }
has() { sleep 0.1; grep -q -- "\$1" "$GP/log"; }
STUB
check "игровой режим: по умолчанию включается всё, и при выключении всё возвращается" bash -c '. "$0/env.sh"; conf; gp on
  has "perf lite" && has "swaync-client -dn" && has "power set performance" && has "vrr = 2" && has "systemd-inhibit --what=idle" || { cat "$0/log"; exit 1; }
  : > "$0/log"; gp off; has "perf full" && has "swaync-client -df" && has "power set balanced" && has "vrr = 1" || { cat "$0/log"; exit 2; }' "$GP"
check "игровой режим: выключенные части не трогаются ни при включении, ни при выключении" bash -c '. "$0/env.sh"; conf game_lite=0 game_dnd=0 game_perf=0 game_vrr=0 game_awake=0; gp on; gp off
  ! has "perf " && ! has "swaync-client -d[nf]" && ! has "^power " && ! has "vrr" && ! has "systemd-inhibit" || { cat "$0/log"; exit 1; }' "$GP"
check "игровой режим: можно выключить одну часть, остальные работают" bash -c '. "$0/env.sh"; conf game_vrr=0; gp on; has "perf lite" && has "power set performance" && ! has "vrr" || { cat "$0/log"; exit 1; }; gp off; ! has "vrr"' "$GP"
check "игровой режим: настройку поменяли на ходу: прежнее возвращается, режим остаётся с новым набором" bash -c '. "$0/env.sh"; conf; gp on; conf game_perf=0; gp refresh
  has "power set balanced" && ! has "power set performance" && has "perf lite" && [ "$(gp status)" = "on manual" ] || { cat "$0/log"; gp status; exit 1; }; gp off' "$GP"
check "игровой режим: без самовключения открытая игра режим не включает, а уже включённый сам выключается" bash -c '. "$0/env.sh"; : > "$0/game-open"
  conf game_auto=0; gp refresh; [ "$(gp status)" = off ] || exit 1
  conf; gp refresh; [ "$(gp status)" = "on auto" ] || exit 2
  conf game_auto=0; gp refresh; [ "$(gp status)" = off ] || exit 3
  conf game_auto=0; gp on; [ "$(gp status)" = "on manual" ] || exit 4; gp off; rm -f "$0/game-open"' "$GP"
printf '#!/bin/sh\necho "game $*" >> "%s/log"\n[ -e /proc/$$/fd/9 ] && echo "замок достался" >> "%s/log"\nexit 0\n' "$GP" "$GP" > "$GP/home/.local/bin/game"; chmod +x "$GP/home/.local/bin/game"
check "rice-settings: game_*: проверка значения, dump, reset games, переприменение без передачи замка" bash -c '
  r() { env HOME="$0/home" XDG_RUNTIME_DIR="$0/run" RICE_NO_RELOAD=1 PATH="$0/bin:/usr/bin:/bin" bash "$1" "${@:2}"; }
  : > "$0/home/.config/fedoraas/settings.conf"; : > "$0/log"
  [ "$(r "$1" dump | grep -c "^game_[a-z]*=1$")" = 6 ] || exit 1
  ! r "$1" set game_vrr 2 2>/dev/null || exit 2
  r "$1" set game_vrr 0 && [ "$(r "$1" get game_vrr)" = 0 ] && grep -qx "game refresh" "$0/log" && ! grep -q "замок" "$0/log" || { cat "$0/log"; exit 3; }
  : > "$0/log"; r "$1" reset games >/dev/null 2>&1; [ "$(r "$1" get game_vrr)" = 1 ] && grep -qx "game refresh" "$0/log"' "$GP" "$D/local/bin/rice-settings"
check "страница «Игры»: есть в окне настроек и знает все ключи" bash -c '
  grep -q "id: \"games\"" "$0/Settings.qml" && grep -q "SettingsGames" "$0/Settings.qml" && for k in auto lite perf vrr dnd awake; do grep -q "game_$k" "$0/SettingsGames.qml" || exit 1; done' "$D/config/quickshell"
rm -rf "$GP"

echo "== документация =="
check "README короткий (не длиннее 8 КБ), подробности в docs/" bash -c '[ "$(wc -c < "$0/README.md")" -le 8192 ]' "$ROOT"
check "ссылки на файлы в README и docs ведут на существующие файлы" python3 -I -c '
import pathlib, re, sys
root = pathlib.Path(sys.argv[1]); bad = []
for f in [root / "README.md", *sorted((root / "docs").glob("*.md"))]:
    for a, b in re.findall(r"\]\(([^)#\s]+)|<img src=\"([^\"]+)\"", f.read_text()):
        t = a or b
        if "://" not in t and not (f.parent / t).exists(): bad.append(f"{f.name}: {t}")
print("\n".join(bad)); sys.exit(1 if bad else 0)' "$ROOT"

echo "== Arch (экспериментально) =="
AR=$(mktemp -d); mkdir -p "$AR/bin" "$AR/osr"
printf 'NAME="Arch Linux"\nID=arch\n' > "$AR/osr/arch"
printf 'ID=endeavouros\nID_LIKE="arch"\n' > "$AR/osr/eos"
printf 'ID=cachyos\nID_LIKE="arch linux"\n' > "$AR/osr/cachy"
printf 'ID=fedora\n' > "$AR/osr/fedora"
printf 'ID=ubuntu\nID_LIKE=debian\nPRETTY_NAME="monarch"\n' > "$AR/osr/ubuntu"
check "rice-pkg: Arch и производные узнаются по ID и ID_LIKE, Fedora и остальные остаются на прежнем пути" bash -c '
  f() { env -u RICE_FAMILY OS_RELEASE_FILE="$2" bash -c ". \"\$0\"; echo \$RICE_FAMILY" "$1"; }
  for n in arch eos cachy; do [ "$(f "$0" "$1/$n")" = arch ] || { echo "$n не arch"; exit 1; }; done
  for n in fedora ubuntu; do [ "$(f "$0" "$1/$n")" = fedora ] || { echo "$n не fedora"; exit 1; }; done' "$D/local/bin/rice-pkg.sh" "$AR/osr"
# поддельные pacman и sudo: installed (что стоит), repo (что есть в репозиториях), log (что вызывали)
cat > "$AR/bin/pacman" <<'STUB'
#!/bin/bash
echo "pacman $*" >> "$AR/log"
op="$1"; shift
pk=(); for a in "$@"; do case "$a" in -*) ;; *) pk+=("$a") ;; esac; done
case "$op" in
  -T) grep -qx -- "${pk[0]}" "$AR/installed" ;;
  -Q) grep -qx -- "${pk[0]}" "$AR/installed" && echo "${pk[0]} 1:0.56.2-2" ;;
  -Si) grep -qx -- "${pk[0]}" "$AR/repo" ;;
  -Syu) [ -z "${AR_SYU_FAIL:-}" ] || exit 1; for p in "${pk[@]}"; do echo "$p" >> "$AR/installed"; done ;;
  -S) for p in "${pk[@]}"; do echo "$p" >> "$AR/installed"; done ;;
  *) exit 1 ;;
esac
STUB
printf '#!/bin/sh\nexec "$@"\n' > "$AR/bin/sudo"
printf '#!/bin/sh\nexit 1\n' > "$AR/bin/systemctl"
printf '#!/bin/sh\nexit 0\n' > "$AR/bin/fc-cache"
chmod +x "$AR"/bin/*
ar() { env AR="$AR" RICE_FAMILY=arch PATH="$AR/bin:/usr/bin:/bin" "$@"; }
: > "$AR/installed"; echo hyprland > "$AR/installed"; : > "$AR/log"
check "rice-pkg: на Arch версия без эпохи и номера сборки, подсказка про pacman с именем пакета из Arch" env AR="$AR" RICE_FAMILY=arch PATH="$AR/bin:/usr/bin:/bin" bash -c '
  . "$0"; [ "$(pkg_version hyprland)" = 0.56.2 ] && ! pkg_version waybar && [ "$(pkg_hint jetbrains-mono-fonts)" = "sudo pacman -Syu ttf-jetbrains-mono" ]' "$D/local/bin/rice-pkg.sh"
printf 'critical|hyprland|сеанс\noptional|cava|визуализатор\noptional|pwsp|саундпад\n' > "$AR/packages.list"
printf 'cava\nhyprland\n' > "$AR/repo"; : > "$AR/log"
OUT_DEPS=$(ar RICE_PKG_LIST="$AR/packages.list" bash "$D/local/bin/rice" deps --yes 2>&1)
check "rice deps на Arch: пакета из AUR не ставит и говорит об этом, остальное ставит вместе с обновлением системы (-Syu)" bash -c '
  echo "$0" | grep -q "pwsp.*нет в репозиториях Arch" && grep -q "^pacman -Syu --needed cava$" "$1/log" && ! grep -q "^pacman -Sy* .*pwsp" "$1/log" && ! grep -qE "^pacman -Sy( |$)" "$1/log"' "$OUT_DEPS" "$AR"

# установщик: функции из install.sh плюс переопределения arch/installer.sh
python3 - "$ROOT/install.sh" "$AR/funcs.sh" <<'PY'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
def cut(a, b):
    i = s.index(a); return s[i:s.index(b, i)]
open(sys.argv[2], "w", encoding="utf-8").write(
    'say() { :; }\nwarn() { echo "WARN: $*" >> "$AR/warn"; }\nfail() { echo "FAIL: $*" >> "$AR/warn"; }\nask() { return 0; }\nPKGS=1; LOCK=0; EXTRAS=""\n'
    + cut('feature() {', '# часть пакетов есть только') + cut('gpu_vendors() {', '# Какая это редакция')
    + cut('have_pkg() {', 'write_pkg_list() {') + cut('# по --extras, иначе вопрос', '# RPM Fusion'))
PY
arun() { : > "$AR/log"; : > "$AR/warn"; : > "$AR/installed"; ar AR_SYU_FAIL="${2:-}" SYS_ROOT="$AR/nosys" bash -c '. "$0/rice-pkg.sh"; . "$1/funcs.sh"; . "$2"; '"$1" "$D/local/bin" "$AR" "$ROOT/arch/installer.sh"; }
# в репозиториях всё из списков, кроме cava: он изображает пакет, которого нет
( . <(grep -E '^ARCH_(CRITICAL|OPTIONAL|APPS|LOCKP|POLKIT)=' "$ROOT/arch/installer.sh"); for p in $ARCH_CRITICAL $ARCH_OPTIONAL $ARCH_APPS $ARCH_LOCKP $ARCH_POLKIT ffmpeg power-profiles-daemon; do [ "$p" = cava ] || echo "$p"; done ) > "$AR/repo"
arun 'YES=0; packages'
check "Arch: сначала полное обновление (pacman -Syu), потом установка; частичного -Sy нет; без --yes pacman спрашивает сам" bash -c '
  l="$0/log"; a=$(grep -n "^pacman -Syu" "$l" | head -1 | cut -d: -f1); b=$(grep -n "^pacman -S " "$l" | head -1 | cut -d: -f1)
  [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ] && ! grep -qE "^pacman -Sy( |$)" "$l" && ! grep -q -- "--noconfirm" "$l" && grep -qx hyprland "$0/installed" && grep -qx hyprpolkitagent "$0/installed"' "$AR"
check "Arch: пакет, которого нет в репозиториях, пропускается с предупреждением и не срывает остальные" bash -c '
  grep -q "пакета cava нет в репозиториях Arch" "$0/warn" && grep -q "не установился cava: не будет функции «плеер и визуализатор»" "$0/warn" && grep -qx mpv "$0/installed" && ! grep -q "^FAIL" "$0/warn"' "$AR"
arun 'YES=1; packages' 1
check "Arch: если обновление системы не прошло, ни один пакет не ставится (иначе частичное обновление)" bash -c '
  grep -q "^FAIL: обновление системы не прошло" "$0/warn" && ! grep -q "^pacman -S " "$0/log"' "$AR"
arun 'YES=1; bibata_setup; satty_setup; steam_setup'
check "Arch: с --yes без --extras из AUR ничего не берётся, про Steam сказано про multilib" bash -c '
  ! grep -qE "^pacman -S.*(bibata|pwsp)|^yay |^makepkg|^git clone" "$0/log" && grep -q "Bibata не поставлен" "$0/warn" && grep -q multilib "$0/warn"' "$AR"
# AUR: поддельные git, makepkg и yay
cat > "$AR/bin/git" <<'STUB'
#!/bin/sh
echo "git $*" >> "$AR/log"; for d; do :; done; mkdir -p "$d"; echo "pkgname=yay-bin" > "$d/PKGBUILD"
STUB
cat > "$AR/yay.stub" <<'STUB'
#!/bin/sh
echo "yay $*" >> "$AR/log"; for p; do :; done; echo "$p" >> "$AR/installed"
STUB
printf '#!/bin/sh\necho "makepkg $*" >> "$AR/log"; cp "$AR/yay.stub" "$AR/bin/yay"; chmod +x "$AR/bin/yay"\n' > "$AR/bin/makepkg"
chmod +x "$AR/bin/git" "$AR/bin/makepkg"; printf 'base-devel\ngit\n' >> "$AR/repo"
arun 'YES=0; ask() { return 1; }; bibata_setup'
check "Arch: на отказ из AUR не берётся ничего" bash -c '! grep -qE "yay|makepkg|git clone" "$0/log" && grep -q "Bibata не поставлен" "$0/warn"' "$AR"
arun 'YES=0; ask() { case "$1" in *PKGBUILD*) return 1;; esac; return 0; }; bibata_setup >/dev/null'
check "Arch: отказ после показа PKGBUILD: yay не собирается" bash -c 'grep -q "git clone .*yay-bin" "$0/log" && ! grep -qE "^(makepkg|yay) " "$0/log"' "$AR"
rm -f "$AR/bin/yay"; arun 'YES=0; bibata_setup >/dev/null'
check "Arch: с согласием собирается yay и ставит Bibata, без --noconfirm" bash -c 'grep -q "^makepkg -si *$" "$0/log" && grep -q "^yay -S --needed bibata-cursor-theme-bin$" "$0/log" && ! grep -q -- "--noconfirm" "$0/log" && [ ! -s "$0/warn" ]' "$AR"
arun 'YES=1; soundpad_setup >/dev/null'
check "Arch: уже стоящий помощник используется без пересборки, саундпад берётся как pwsp-bin" bash -c '! grep -qE "makepkg|git clone" "$0/log" && grep -q "^yay -S --needed --noconfirm pwsp-bin$" "$0/log"' "$AR"
rm -f "$AR/bin/yay" "$AR/bin/git" "$AR/bin/makepkg"
check "Arch: вопросы про необязательное не упоминают RPM Fusion и COPR" bash -c '
  . "$0/funcs.sh"; . "$1/rice-pkg.sh"; . "$2"; ask() { echo "$1"; return 1; }; YES=0
  out=$(for n in codecs steam soundpad; do extra_wanted "$n" "подключит RPM Fusion из COPR"; done); ! echo "$out" | grep -q "Fusion\|COPR"' "$AR" "$D/local/bin" "$ROOT/arch/installer.sh"
check "Arch: списки не отстали от Fedora (новый пакет в install.sh требует пары в arch/installer.sh)" python3 -I - "$ROOT/install.sh" "$ROOT/arch/installer.sh" <<'PY'
import re, sys
fed = open(sys.argv[1], encoding="utf-8").read(); arch = open(sys.argv[2], encoding="utf-8").read()
def words(src, name):
    return re.search(r'^%s="([^"]*)"' % name, src, re.M).group(1).split()
rename = {"SwayNotificationCenter": "swaync", "NetworkManager-wifi": "networkmanager", "pipewire-utils": "pipewire",
          "pulseaudio-utils": "libpulse", "jetbrains-mono-fonts": "ttf-jetbrains-mono", "fira-code-fonts": "ttf-fira-code",
          "rsms-inter-fonts": "inter-font", "ibm-plex-mono-fonts": "ttf-ibm-plex", "cascadia-code-fonts": "ttf-cascadia-code",
          "adw-gtk3-theme": "adw-gtk-theme", "qt6-qtmultimedia": "qt6-multimedia", "qt6-qtimageformats": "qt6-imageformats",
          "ImageMagick": "imagemagick", "Thunar": "thunar"}
have = set()
for n in ("ARCH_CRITICAL", "ARCH_OPTIONAL", "ARCH_APPS", "ARCH_LOCKP"):
    have.update(words(arch, n))
lost = [p for n in ("CRITICAL", "OPTIONAL", "APPS", "LOCKP") for p in words(fed, n) if not p.startswith("$") and rename.get(p, p) not in have]
assert not lost, "нет на Arch: %s" % lost
PY
# вся установка на «Arch» без пакетов в пустом HOME
mkdir -p "$AR/home/.config/hypr" "$AR/st"; : > "$AR/home/.config/hypr/hyprland.lua"
for c in pkill pgrep gsettings xdg-mime notify-send hyprctl; do printf '#!/bin/sh\nexit 1\n' > "$AR/st/$c"; chmod +x "$AR/st/$c"; done
# установщик отказывается работать от root, а проверки бывают запущены и от него
printf '#!/bin/sh\n[ "$1" = -u ] && { echo 1000; exit 0; }\nexec /usr/bin/id "$@"\n' > "$AR/st/id"; chmod +x "$AR/st/id"
: > "$AR/log"
OUT_INST=$(env HOME="$AR/home" AR="$AR" RICE_FAMILY=arch PATH="$AR/st:$AR/bin:/usr/bin:/bin" timeout 200 bash "$ROOT/install.sh" --yes --no-packages 2>&1 </dev/null); RC_INST=$?
check "Arch: install.sh --yes --no-packages проходит целиком, предупреждает о тестовой поддержке и пишет список пакетов Arch" bash -c '
  [ "$1" = 0 ] || { echo "код $1"; echo "$0" | tail -12; exit 1; }
  echo "$0" | grep -q "Arch: тестовая поддержка" && grep -q "^critical|swaync|" "$2/.config/fedoraas/packages.list" && grep -q "^optional|ttf-jetbrains-mono|шрифт интерфейса" "$2/.config/fedoraas/packages.list" && ! grep -q "SwayNotificationCenter\|jetbrains-mono-fonts" "$2/.config/fedoraas/packages.list" && [ -f "$2/.local/bin/rice-pkg.sh" ] && ! grep -q "^pacman -S" "$3/log"' "$OUT_INST" "$RC_INST" "$AR/home" "$AR"
printf '#!/bin/sh\n[ -n "$CU_OUT" ] && printf "%%b\\n" "$CU_OUT"\nexit "$CU_RC"\n' > "$AR/st/checkupdates"; chmod +x "$AR/st/checkupdates"
check "rice-health на Arch: обновления через checkupdates (базу системы не трогает), после нового ядра просит перезагрузиться" bash -c '
  h() { env AR="$1" RICE_FAMILY=arch CU_OUT="$2" CU_RC="$3" PATH="$1/st:$1/bin:/usr/bin:/bin" bash "$4" updates 2>&1; }
  [ "$(h "$0" "cava 1-1 -> 1-2\nlinux 6.1-1 -> 6.2-1" 0 "$1")" = "доступно обновлений: 2 (среди них ядро или драйвер NVIDIA: после установки перезагрузись)" ] || { h "$0" "a 1 -> 2" 0 "$1"; exit 1; }
  [ "$(h "$0" "" 2 "$1")" = "обновлений нет" ] || exit 2
  ! h "$0" "" 1 "$1" >/dev/null || exit 3
  env RICE_FAMILY=arch RICE_MODULES_DIR="$0/nomodules" PATH="$0/st:$0/bin:/usr/bin:/bin" bash "$1" status 2>/dev/null | grep -q "warn|ядро|.*модулей уже нет"' "$AR" "$D/local/bin/rice-health"
rm -rf "$AR"

echo
if [ "$FAIL" -eq 0 ]; then echo "все проверки пройдены"; else echo "провалено проверок: $FAIL"; fi
exit "$FAIL"
