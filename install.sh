#!/usr/bin/env bash
# Установщик Quickshell-райса для Fedora + Hyprland (и экспериментально Arch Linux). Справка: ./install.sh --help
set -u
ROOT="$(cd "$(dirname "$0")" && pwd)"
SRC="$ROOT/dotfiles"
TS=$(date +%Y%m%d-%H%M%S)
STATE_DIR="$HOME/.local/share/fedoraas"
MANIFEST="$STATE_DIR/manifest"
YES=0; PKGS=1; LOCK=0; DRY=0; LAYOUT=""; EXTRAS=""

usage() { cat <<'U'
Использование: ./install.sh [параметры]
  --yes, -y       не задавать вопросов (раскладка us,ru)
  --no-packages   не ставить пакеты, только скопировать конфиги
  --with-lock     поставить hyprlock (ручная блокировка экрана) и hypridle (гасит экран на простое, страница «Питание»); блокировки сама не будет никогда
  --layout us,ru  раскладки клавиатуры
  --extras СПИСОК необязательное без вопросов: flathub,codecs,telegram,discord,steam,gaming,soundpad,bibata,satty,starship или all (none: ни одной из них).
                  Пакеты самого райса из репозиториев Fedora (в том числе starship) ставятся как обычно, это не --extras.
                  bibata: курсор из COPR; satty: редактор скриншотов, собирается через cargo; starship: установка скриптом с сайта, если нет в dnf.
                  Без этого параметра --yes их не ставит, а без --yes установщик спрашивает про каждую.
                  Драйвер видеокарты установщик не ставит никогда (см. docs/laptop.md).
  --dry-run       показать план и выйти
U
}
while [ $# -gt 0 ]; do
  case "$1" in
    --yes|-y) YES=1 ;;
    --no-packages) PKGS=0 ;;
    --with-lock) LOCK=1 ;;
    --layout) LAYOUT="${2:-}"; shift ;;
    --extras) EXTRAS="${2:-}"; shift ;;
    --dry-run) DRY=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "неизвестный параметр: $1"; usage; exit 1 ;;
  esac
  shift
done

if [ -n "$EXTRAS" ]; then
  # shellcheck disable=SC2086
  for t in ${EXTRAS//,/ }; do
    case "$t" in all|none|flathub|codecs|telegram|discord|steam|gaming|soundpad|bibata|satty|starship) ;; *) echo "неизвестная программа в --extras: $t (можно: flathub codecs telegram discord steam gaming soundpad bibata satty starship all none)"; exit 1 ;; esac
  done
fi

WARNS=(); FAILS=()
say()       { printf '\033[1m==> %s\033[0m\n' "$*"; }
warn()      { printf '\033[33m!! %s\033[0m\n' "$*"; WARNS+=("$*"); }
fail()      { printf '\033[31mxx %s\033[0m\n' "$*"; FAILS+=("$*"); }
ask()       { [ "$YES" = 1 ] && return 0; read -r -p "$1 [y/N] " a; [ "$a" = y ] || [ "$a" = Y ]; }

# без этих пакетов сессия не заработает; всё остальное лишь отключает отдельные функции
CRITICAL="hyprland quickshell waybar SwayNotificationCenter foot swaybg wl-clipboard xdg-desktop-portal-hyprland"
# агент polkit («введи пароль»): hyprpolkitagent в репозиториях Fedora нет, поэтому подходит любой уже стоящий, иначе ставится xfce-polkit (lxqt-policykit в Fedora 44 падает по SIGSEGV, Bugzilla 2480386)
POLKIT_AGENT=$(for _p in polkit-kde xfce-polkit mate-polkit polkit-gnome lxqt-policykit hyprpolkitagent; do rpm -q "$_p" >/dev/null 2>&1 && exit 0; done; echo xfce-polkit)
OPTIONAL="fuzzel grim slurp playerctl cava brightnessctl NetworkManager-wifi bluez wireplumber pipewire-utils pulseaudio-utils socat ImageMagick polkit libnotify xdg-utils tar curl jetbrains-mono-fonts fira-code-fonts rsms-inter-fonts ibm-plex-mono-fonts cascadia-code-fonts adw-gtk3-theme qt6ct dconf gsettings-desktop-schemas firefox wtype wf-recorder ddcutil $POLKIT_AGENT qt6-qtmultimedia qt6-qtimageformats"
APPS="btop fastfetch mousepad Thunar loupe evince mpv file-roller thunar-archive-plugin zip unzip gvfs gvfs-mtp udisks2 thunar-volman tumbler"
LOCKP="hyprlock hypridle"

feature() {
  case "$1" in
    gvfs) echo "корзина, флешки и сетевые папки в Thunar" ;;
    gvfs-mtp) echo "телефон по USB (MTP) в Thunar" ;;
    udisks2|thunar-volman) echo "флешки и диски в Thunar (подключение по клику)" ;;
    tumbler) echo "превью картинок и видео в Thunar" ;;
    xfce-polkit) echo "окна «введи пароль» для программ, которым нужны права (монтирование, pkexec)" ;;
    wtype) echo "вставка по клику в истории буфера (без него запись только копируется)" ;;
    thunar-archive-plugin|zip|unzip) echo "«Создать архив» и «Распаковать» в Thunar (zip, tar.gz, tar.xz)" ;;
    satty) echo "разметка скриншотов (без неё сохраняется обычный снимок)" ;;
    hyprsunset) echo "ночной режим (нужен hyprsunset, его нет в репозиториях Fedora)" ;;
    socat) echo "номера рабочих столов в панели" ;;
    grim|slurp) echo "скриншоты" ;;
    wf-recorder) echo "запись экрана (SUPER+ALT+R)" ;;
    ddcutil) echo "яркость внешнего монитора (Fn+F5/F6; один раз rice ddc-setup)" ;;
    playerctl|cava) echo "плеер и визуализатор" ;;
    brightnessctl) echo "яркость" ;;
    ImageMagick) echo "обои по умолчанию и скругление стикеров" ;;
    NetworkManager-wifi|bluez) echo "панели Wi-Fi и Bluetooth" ;;
    pipewire-utils|pulseaudio-utils|wireplumber) echo "громкость и звук" ;;
    jetbrains-mono-fonts) echo "шрифт интерфейса" ;;
    fira-code-fonts|rsms-inter-fonts|ibm-plex-mono-fonts|cascadia-code-fonts) echo "шрифты для часов (выбор в настройках, страница «Обои»)" ;;
    qt6-qtmultimedia) echo "видео в качестве анимированных обоев (GIF работают и без него)" ;;
    qt6-qtimageformats) echo "анимированные WebP-обои" ;;
    fuzzel) echo "выбор файла при вставке в заметки" ;;
    *) echo "часть возможностей" ;;
  esac
}

# часть пакетов есть только в сторонних репозиториях (COPR), подсказываем где
hint() {
  case "$1" in
    *) ;;
  esac
}

if [ "$(id -u)" = 0 ]; then echo "Запускай от обычного пользователя, не от root."; exit 1; fi
. /etc/os-release
# shellcheck source=dotfiles/local/bin/rice-pkg.sh
. "$SRC/local/bin/rice-pkg.sh" || { echo "Не найдена dotfiles/local/bin/rice-pkg.sh рядом со скриптом."; exit 1; }
NET_HOST=fedoraproject.org
if [ "$RICE_FAMILY" = arch ]; then
  NET_HOST=archlinux.org
  warn "Arch: тестовая поддержка, на живой системе не проверена, без гарантий"
  [ "${ID:-}" = arch ] || warn "${ID:-этот дистрибутив} основан на Arch, но отдельно не проверялся: пакеты могут называться или обновляться иначе"
elif [ "${ID:-}" != fedora ]; then
  echo "Нужна Fedora или Arch (у тебя ${ID:-неизвестно}). Другие дистрибутивы не поддерживаются."; exit 1
else
  case "${VERSION_ID:-0}" in
    44|45) ;;
    *) warn "Проверено на Fedora 44 и 45, у тебя ${VERSION_ID:-?}: возможны сюрпризы" ;;
  esac
fi
VM=0; systemd-detect-virt -q 2>/dev/null && VM=1
[ -d "$SRC" ] || { echo "Не найдена папка dotfiles рядом со скриптом."; exit 1; }

SYSR="${SYS_ROOT:-/sys}"

# Что за железо и хватит ли места: только смотрим, ничего не меняем
gpu_vendors() {
  local f v out=""
  for f in "$SYSR"/class/drm/card[0-9]*/device/vendor; do
    [ -r "$f" ] || continue
    read -r v < "$f"
    case "$v" in 0x10de) out="$out nvidia" ;; 0x1002) out="$out amd" ;; 0x8086) out="$out intel" ;; esac
  done
  echo "${out# }"
}
# Какая это редакция Fedora: kde, gnome (Workstation) или other. Нужно для подсказок и чтобы не трогать чужие приложения по умолчанию
host_desktop() {
  local v="" f="${OS_RELEASE_FILE:-/etc/os-release}"
  [ -r "$f" ] && v=$(sed -n 's/^VARIANT_ID=//p' "$f" | tr -d '"' | head -1)
  case "$v" in
    kde) echo kde; return ;;
    workstation) echo gnome; return ;;
  esac
  case ":${XDG_CURRENT_DESKTOP:-}:" in
    *:KDE:*) echo kde ;;
    *:GNOME:*) echo gnome ;;
    *) echo other ;;
  esac
}
is_laptop() { local b; for b in "$SYSR"/class/power_supply/BAT*; do [ -e "$b" ] && return 0; done; return 1; }
secure_boot_on() {
  if command -v mokutil >/dev/null 2>&1; then mokutil --sb-state 2>/dev/null | grep -qi 'enabled'; return; fi
  local f; for f in "$SYSR"/firmware/efi/efivars/SecureBoot-*; do
    [ -r "$f" ] && [ "$(od -An -t u1 -j4 -N1 "$f" 2>/dev/null | tr -d ' ')" = 1 ] && return 0
  done
  return 1
}
free_mb() { df -Pm "$1" 2>/dev/null | awk 'NR == 2 { print $4 }'; }

preflight() {
  say "Проверка перед установкой"
  local g lap=нет mb
  is_laptop && lap=да
  g=$(gpu_vendors)
  echo "  редакция или рабочая среда ($RICE_DISTRO): $(host_desktop)"
  echo "  ноутбук: $lap; виртуальная машина: $([ "$VM" = 1 ] && echo да || echo нет); видеокарты: ${g:-не найдены}"
  mb=$(free_mb "$HOME"); [ -n "$mb" ] && { echo "  свободно в домашней папке: $mb МБ"; [ "$mb" -lt 3000 ] && warn "в домашней папке меньше 3 ГБ свободного места: пакеты могут не поместиться"; }
  mb=$(free_mb /); [ -n "$mb" ] && [ "$mb" -lt 4000 ] && warn "на системном разделе меньше 4 ГБ свободного места: $RICE_PM может не справиться"
  if [ "$PKGS" = 1 ]; then
    if ! command -v sudo >/dev/null 2>&1; then fail "нет sudo: пакеты поставить нечем (установи sudo или запусти с --no-packages)"; return 1; fi
    getent hosts "$NET_HOST" >/dev/null 2>&1 || warn "не вижу сети ($NET_HOST не открывается): установка пакетов, скорее всего, не пройдёт"
  fi
  case " $g " in *" nvidia "*)
    if secure_boot_on; then warn "включён Secure Boot: драйвер NVIDIA придётся подписывать (docs/laptop.md, раздел «Драйвер видеокарты»); сам по себе райс на Secure Boot работает"; fi ;;
  esac
  return 0
}

if [ "$DRY" = 1 ]; then
  echo "План: проверка $RICE_DISTRO; пакеты: $([ "$PKGS" = 1 ] && echo да || echo нет); резервная копия; копирование конфигов; настройка Hyprland; темы и обои; программы по умолчанию; экран блокировки: $([ "$LOCK" = 1 ] && echo да || echo нет); виртуальная машина: $([ "$VM" = 1 ] && echo да || echo нет)"
  echo "Необязательные программы: ${EXTRAS:-$([ "$YES" = 1 ] && echo "нет (--yes без --extras)" || echo "спрошу по одной")}; драйвер видеокарты не ставится никогда"
  preflight; [ ${#FAILS[@]} -eq 0 ] || exit 2
  [ ${#WARNS[@]} -eq 0 ] || { echo; printf '  ! %s\n' "${WARNS[@]}"; }
  exit 0
fi

backup() {
  # первая установка: ~/.rice-backup-* (чистое состояние, к нему откатывает uninstall.sh);
  # повторная: ~/.rice-update-* (в ней уже сам райс, поэтому для отката она не годится)
  local kind=backup out list=() d
  # повторной считается установка, где уже есть список файлов райса или признаки райса старой версии (команда theme и выбранная тема).
  # Собственный ~/.config/quickshell/shell.qml пользователя ещё не признак: иначе чистое состояние попало бы в ~/.rice-update-*
  if [ -f "$MANIFEST" ] || { [ -f "$HOME/.local/bin/theme" ] && [ -f "$HOME/.config/themes/current" ]; }; then kind=update; fi
  out="$HOME/.rice-$kind-$TS.tar.gz"
  say "Резервная копия текущих настроек: $out"
  for d in .config/hypr .config/quickshell .config/waybar .config/swaync .config/fuzzel .config/foot .config/kitty .config/themes .config/gtk-3.0 .config/gtk-4.0 .config/qt6ct .config/btop .config/fastfetch .config/starship.toml .config/mimeapps.list .local/bin .bashrc; do
    [ -e "$HOME/$d" ] && list+=("$d")
  done
  [ ${#list[@]} -gt 0 ] || return 0
  # без проверенной копии ничего не перезаписываем
  if ! tar czf "$out" -C "$HOME" "${list[@]}" || ! tar tzf "$out" >/dev/null 2>&1; then
    rm -f "$out"
    return 1
  fi
  return 0
}

have_pkg() { rpm -q "$1" >/dev/null 2>&1; }

# Ставит список пакетов. Если общая транзакция dnf рухнула (конфликт пакетов, битая зависимость),
# ставит по одному, чтобы один проблемный пакет не срывал установку остальных.
dnf_try() {
  local todo=() p
  for p in "$@"; do have_pkg "$p" || todo+=("$p"); done
  [ ${#todo[@]} -gt 0 ] || return 0
  if sudo dnf install -y --skip-unavailable --skip-broken "${todo[@]}"; then return 0; fi
  warn "общая установка не прошла (конфликт или недоступный пакет), ставлю пакеты по одному"
  for p in "${todo[@]}"; do
    have_pkg "$p" && continue
    sudo dnf install -y --skip-unavailable "$p" >/dev/null 2>&1 || true
  done
  return 0
}

# Список пакетов райса для `rice deps` (покажет недостающее и поставит): группа|пакет|зачем. Пишется всегда, даже с --no-packages.
write_pkg_list() {
  local f="${XDG_CONFIG_HOME:-$HOME/.config}/fedoraas/packages.list" g p d
  mkdir -p "$(dirname "$f")" || return 0
  {
    for g in CRITICAL OPTIONAL APPS LOCKP; do
      # shellcheck disable=SC2086
      for p in ${!g}; do
        d=$(feature "$p"); [ "$g" = CRITICAL ] && d="без него сеанс не заработает"; [ "$g" = LOCKP ] && d="экран блокировки и гашение экрана (--with-lock)"
        printf '%s|%s|%s\n' "$(echo "$g" | tr 'A-Z' 'a-z')" "$p" "$d"
      done
    done
  } > "$f.tmp" && mv "$f.tmp" "$f"
}

packages() {
  say "Пакеты (это может занять несколько минут)"
  sudo dnf install -y --skip-unavailable dnf-plugins-core dnf5-plugins >/dev/null 2>&1
  if ! have_pkg hyprland && ! dnf info hyprland >/dev/null 2>&1; then
    if ask "Hyprland нет в официальных репозиториях Fedora. Подключить сторонний COPR ashbuk/Hyprland-Fedora?"; then
      sudo dnf copr enable -y ashbuk/Hyprland-Fedora || warn "COPR не подключился"
    fi
  fi
  local miss_c=() miss_o=() p
  # сначала обязательное отдельно: его не должны задеть проблемы необязательных пакетов
  # shellcheck disable=SC2086
  dnf_try $CRITICAL
  # shellcheck disable=SC2086
  dnf_try $OPTIONAL $APPS
  [ "$LOCK" = 1 ] && { dnf_try $LOCKP; }
  # кадр-заставка для видео-обоев берётся командой ffmpeg; если её нет, ставим свободную сборку
  command -v ffmpeg >/dev/null 2>&1 || dnf_try ffmpeg-free
  # Служба профилей питания: на Fedora Workstation уже стоит tuned-ppd, и он конфликтует с power-profiles-daemon.
  # Любая из двух подходит (панель работает через D-Bus), поэтому ставим свою только если нет ни одной.
  if ! have_pkg tuned-ppd && ! have_pkg power-profiles-daemon; then dnf_try power-profiles-daemon; fi
  for p in $CRITICAL $OPTIONAL $APPS; do
    have_pkg "$p" && continue
    case " $CRITICAL " in *" $p "*) miss_c+=("$p") ;; *) miss_o+=("$p") ;; esac
  done
  for p in "${miss_o[@]}"; do warn "не установился $p: не будет функции «$(feature "$p")»$(hint "$p")"; done
  if ! have_pkg tuned-ppd && ! have_pkg power-profiles-daemon; then warn "нет службы профилей питания (tuned-ppd или power-profiles-daemon): переключатель профиля питания не заработает"; fi
  [ ${#miss_c[@]} -gt 0 ] && fail "не установились обязательные пакеты: ${miss_c[*]} (сессия работать не будет, пока их нет)"
  fc-cache -f >/dev/null 2>&1
  return 0
}

src_files() {
  (cd "$SRC/config" && find . -type f -printf '.config/%P\n')
  (cd "$SRC/local/bin" && find . -type f -printf '.local/bin/%P\n')
}

# версия райса для страницы «О системе»: первая запись с номером в CHANGELOG, с плюсом, если над ней есть невыпущенные правки
version_write() {
  local f="$ROOT/CHANGELOG.md" v
  [ -f "$f" ] || return 0
  v=$(sed -n 's/^## \([0-9][0-9.]*\).*/\1/p' "$f" | head -n1)
  [ -n "$v" ] || return 0
  awk '/^## Не выпущено/ { u = 1; next } /^## / { exit } u && /^[-*] / { n++ } END { exit !n }' "$f" && v="$v+"
  mkdir -p "$STATE_DIR" && printf '%s\n' "$v" > "$STATE_DIR/version"
}

deploy() {
  say "Копирую конфиги и скрипты"
  mkdir -p "$HOME/.config" "$HOME/.local/bin" "$STATE_DIR"
  local new rel
  new=$(mktemp) || return 1
  src_files | sort > "$new"
  # файлы, которые прошлая установка ставила, а в этой версии их уже нет, удаляем
  if [ -f "$MANIFEST" ]; then
    comm -23 <(sort "$MANIFEST") "$new" | while IFS= read -r rel; do
      case "$rel" in *..*) continue ;; .config/*|.local/bin/*) ;; *) continue ;; esac
      [ -f "$HOME/$rel" ] && rm -f -- "$HOME/$rel" && echo "  удалён устаревший файл: $rel"
    done
  fi
  if ! cp -a "$SRC/config/." "$HOME/.config/" || ! cp -a "$SRC/local/bin/." "$HOME/.local/bin/"; then
    rm -f "$new"; return 1
  fi
  chmod +x "$HOME"/.local/bin/* "$HOME"/.config/quickshell/scripts/*.sh "$HOME"/.config/waybar/*.sh 2>/dev/null
  cp -f "$new" "$MANIFEST"; rm -f "$new"
  # хвосты прошлых версий: шейдер и автоблокировка удалены из райса совсем
  rm -f "$HOME/.config/hypr/shaders/grain.frag" "$HOME/.config/themes/shader" "$HOME/.config/hypr/hypridle.conf"
  rmdir "$HOME/.config/hypr/shaders" 2>/dev/null
  pkill -x hypridle 2>/dev/null
  mkdir -p "$HOME/Pictures/Screenshots" "$HOME/.local/share/quickshell-notes/files"
  [ -f "$HOME/.config/btop/btop.conf" ] || { mkdir -p "$HOME/.config/btop/themes"; echo 'color_theme = "mono"' > "$HOME/.config/btop/btop.conf"; }
  return 0
}

valid_layout() { [[ "$1" =~ ^[a-z0-9_]+(,[a-z0-9_]+)*$ ]]; }

# Lua-конфиг (hyprland.lua) появился в Hyprland 0.55: на старой версии райс ничего не делает и ничего не пишет об этом
HYPR_MIN=0.55
hypr_version() { # версия установленного Hyprland: из пакета, иначе от самой программы; пусто, если не узнать
  local v
  v=$(rpm -q --qf '%{VERSION}' hyprland 2>/dev/null) || v=""
  v=$(printf '%s' "$v" | grep -oE '^[0-9]+\.[0-9]+(\.[0-9]+)?')
  [ -n "$v" ] || v=$(Hyprland --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1)
  printf '%s\n' "$v"
}
version_lt() { # «0.54.2» < «0.55»
  [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -1)" = "$1" ]
}

hypr_setup() {
  say "Настраиваю Hyprland"
  local H="$HOME/.config/hypr" F="$HOME/.config/hypr/hyprland.lua" L="$LAYOUT" tmp hv
  hv=$(hypr_version)
  if [ -n "$hv" ] && version_lt "$hv" "$HYPR_MIN"; then
    warn "Hyprland $hv старше $HYPR_MIN: Lua-конфиг (hyprland.lua) в нём не читается, райс работать не будет; нужен Hyprland $HYPR_MIN или новее (COPR ashbuk/Hyprland-Fedora)"
  fi
  if [ ! -f "$F" ]; then
    if [ -f /usr/share/hypr/hyprland.lua ]; then cp /usr/share/hypr/hyprland.lua "$F"
    else fail "нет $F: запусти Hyprland один раз и повтори установку"; return 1; fi
  fi
  [ -f "$F.orig-rice" ] || cp "$F" "$F.orig-rice"
  grep -q 'require("monochrome")' "$F" || echo 'require("monochrome")' >> "$F"
  grep -q 'pcall(require, "theme")' "$F" || echo 'pcall(require, "theme")' >> "$F"
  grep -q 'pcall(require, "layout")' "$F" || echo 'pcall(require, "layout")' >> "$F"
  # settings.lua (его собирает rice-settings) должен грузиться перед user.lua: свои правки в user.lua сильнее настроек
  if ! grep -q 'pcall(require, "settings")' "$F"; then
    if grep -q 'pcall(require, "user")' "$F"; then sed -i '/pcall(require, "user")/i pcall(require, "settings")' "$F"
    else echo 'pcall(require, "settings")' >> "$F"; fi
  fi
  grep -q 'pcall(require, "user")' "$F" || echo 'pcall(require, "user")' >> "$F"
  sed -i 's|^local terminal[[:space:]]*=.*|local terminal    = "foot"|; s|^local fileManager[[:space:]]*=.*|local fileManager = "thunar"|; s|^local menu[[:space:]]*=.*|local menu        = "quickshell ipc call launcher toggle"|' "$F"
  if [ -z "$L" ]; then
    if [ "$YES" = 1 ]; then L="us,ru"; else read -r -p "Раскладки клавиатуры через запятую [us,ru]: " L; L="${L:-us,ru}"; fi
  fi
  if ! valid_layout "$L"; then
    warn "раскладка «$L» не похожа на список XKB-раскладок (пример: us,ru), использую us,ru"
    L="us,ru"
  fi
  # свои настройки (монитор, тачпад) живут в user.lua: его установщик создаёт один раз и больше не трогает
  if [ ! -f "$H/user.lua" ]; then
    cat > "$H/user.lua" <<'USERLUA'
-- Твои настройки Hyprland. Установщик этот файл не перезаписывает; он грузится последним и перекрывает всё остальное.
-- Убери «--» перед нужной строкой и поправь под себя. Применить: hyprctl reload

-- Тачпад: прокрутка как на телефоне
-- hl.config({ input = { touchpad = { natural_scroll = true } } })

-- Монитор ноутбука: частота и масштаб. Имя экрана и доступные режимы покажет: hyprctl monitors
-- hl.monitor({ output = "eDP-1", mode = "1920x1080@144", position = "0x0", scale = 1 })

-- Внешний монитор справа от ноутбука
-- hl.monitor({ output = "HDMI-A-1", mode = "preferred", position = "auto-right", scale = 1 })
USERLUA
  fi
  tmp=$(mktemp "$H/.layout.XXXXXX") || return 1
  {
    echo "-- создано install.sh"
    echo "hl.config({ input = { kb_layout = \"$L\", kb_options = \"grp:alt_shift_toggle\" } })"
    if [ "$VM" = 1 ]; then
      echo 'hl.monitor({ output = "Virtual-1", mode = "1920x1080@60", position = "0x0", scale = 1 })'
      echo '-- виртуальная машина: kitty и другие GL-программы падают с ошибкой EGL, поэтому они идут на программном рендере.'
      echo '-- Если все программы у тебя работают и без этого, строку ниже можно удалить.'
      echo 'hl.env("LIBGL_ALWAYS_SOFTWARE", "1")'
    fi
  } > "$tmp" && mv -f "$tmp" "$H/layout.lua"
}

shell_setup() {
  touch "$HOME/.bashrc"
  # блок райса пересоздаётся при каждой установке, чтобы новые версии обновляли его
  sed -i '/^# rice-begin$/,/^# rice-end$/d' "$HOME/.bashrc"
  cat >> "$HOME/.bashrc" <<'B'

# rice-begin
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac
case ":$PATH:" in *":$HOME/.cargo/bin:"*) ;; *) export PATH="$HOME/.cargo/bin:$PATH" ;; esac
# программы из Flatpak должны попадать в лаунчер, даже если Flatpak поставили уже после входа в систему
for d in "$HOME/.local/share/flatpak/exports/share" /var/lib/flatpak/exports/share; do
  case ":${XDG_DATA_DIRS:-/usr/local/share:/usr/share}:" in *":$d:"*) ;; *) [ -d "$d" ] && export XDG_DATA_DIRS="${XDG_DATA_DIRS:-/usr/local/share:/usr/share}:$d" ;; esac
done
unset d
[ -f "$HOME/.config/themes/shell.sh" ] && source "$HOME/.config/themes/shell.sh"
command -v starship >/dev/null 2>&1 && eval "$(starship init bash)"
# Fedora 45: на консоли работает kmscon, и Hyprland стартует только через kmscon-launch-gui
if command -v kmscon-launch-gui >/dev/null 2>&1; then
  alias hypr='kmscon-launch-gui start-hyprland'
else
  alias hypr='start-hyprland'
fi
# rice-end
B
}

starship_setup() {
  command -v starship >/dev/null 2>&1 && return 0
  [ "$PKGS" = 1 ] || return 0
  sudo dnf install -y starship >/dev/null 2>&1 && return 0
  if extra_wanted starship "Поставить starship (красивая строка терминала) скриптом с официального сайта в ~/.local/bin?"; then
    # сначала скачать целиком, потом запускать: оборвавшаяся загрузка не должна выполниться наполовину
    local sh_tmp
    if sh_tmp=$(mktemp) && curl --proto '=https' -fsSL -o "$sh_tmp" https://starship.rs/install.sh; then
      sh "$sh_tmp" -b "$HOME/.local/bin" -y || warn "starship не поставился"
    else
      warn "скрипт starship не скачался: строка терминала останется обычной"
    fi
    rm -f "${sh_tmp:-}"
  else
    warn "starship нет в репозиториях и не поставлен скриптом (строка терминала останется обычной); добавить позже: ./install.sh --extras starship"
  fi
  return 0
}

gen_wallpapers() {
  local IM="" f n d BG S2 has
  if command -v magick >/dev/null 2>&1; then IM=magick; elif command -v convert >/dev/null 2>&1; then IM=convert; fi
  if [ -z "$IM" ]; then warn "нет ImageMagick: обои не созданы, положи свои в ~/.config/themes/wallpapers/<тема>/"; return; fi
  for f in "$HOME"/.config/themes/themes/*.env; do
    n=$(basename "$f" .env); d="$HOME/.config/themes/wallpapers/$n"; mkdir -p "$d"
    has=$(find "$d" -maxdepth 1 -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' \) | head -1)
    [ -n "$has" ] && continue
    BG=$(grep -m1 '^BG=' "$f" | cut -d= -f2); S2=$(grep -m1 '^SURFACE2=' "$f" | cut -d= -f2)
    $IM -size 1920x1080 "radial-gradient:#${S2}-#${BG}" "$d/default.png" 2>/dev/null
  done
}

themes_setup() {
  say "Создаю темы и обои"
  local t a
  for t in "red 355 60" "orange 26 75" "yellow 48 70" "lime 85 55" "mint 150 50" "teal 174 55" "cyan 190 60" "indigo 235 55" "purple 270 50" "magenta 305 55" "pink 330 60" "brown 24 38"; do
    read -r -a a <<< "$t"
    "$HOME/.local/bin/theme-gen" "${a[@]}" >/dev/null || warn "тема ${a[0]} не создалась"
  done
  "$HOME/.local/bin/theme-gen" cat 340 55 paws >/dev/null || warn "тема cat не создалась"
  gen_wallpapers
  # при установке обои и перезагрузку сессии не трогаем (THEME_NO_RELOAD), и ввода у команды нет
  # при повторной установке остаётся выбранная тема, а не сбрасывается на gray
  local cur
  cur=$(cat "$HOME/.config/themes/current" 2>/dev/null)
  [ -f "$HOME/.config/themes/themes/${cur:-gray}.env" ] || cur=gray
  if ! THEME_NO_RELOAD=1 timeout 60 "$HOME/.local/bin/theme" "${cur:-gray}" </dev/null >/dev/null 2>&1; then
    fail "не удалось применить тему ${cur:-gray} (запусти ~/.local/bin/theme ${cur:-gray} и посмотри ошибку)"
  fi
}

MIME_N=0   # сколько назначений действительно сделано: маркер mime-set ставится, только если хоть одно прошло
setdef() {
  local ids="$1" id c m; shift
  for c in $ids; do [ -f "${APPS_DIR:-/usr/share/applications}/$c" ] && { id="$c"; break; }; done
  [ -z "${id:-}" ] && return 0
  for m in "$@"; do xdg-mime default "$id" "$m" 2>/dev/null && MIME_N=$((MIME_N + 1)); done
  return 0
}
mime_setup() {
  # назначаем один раз: потом программы по умолчанию меняются на странице «Приложения» (rice-defaults) и обновление не должно их сбрасывать
  if [ -f "$STATE_DIR/mime-set" ]; then
    say "Программы по умолчанию уже назначены раньше, не трогаю (меняются в окне настроек, страница «Приложения»)"
    return 0
  fi
  if [ "$(host_desktop)" = kde ]; then
    # mimeapps.list общий для всех сеансов: на KDE это поменяло бы Dolphin, Okular и Gwenview и в самой Plasma
    if [ "$YES" = 1 ]; then
      say "KDE: программы по умолчанию не трогаю (так бы поменялись и Dolphin, Okular, Gwenview в Plasma; чтобы назначить, запусти без --yes)"
      return 0
    fi
    echo "  На KDE программы по умолчанию общие для Plasma и Hyprland: назначение Thunar, Mousepad, Loupe и Evince поменяет их и в Plasma."
    read -r -p "  Назначить их по умолчанию? [y/N] " a
    [ "$a" = y ] || [ "$a" = Y ] || { say "Программы по умолчанию оставлены как есть"; return 0; }
  fi
  say "Назначаю программы по умолчанию (блокнот, просмотр картинок, PDF, видео)"
  command -v xdg-mime >/dev/null 2>&1 || return 0
  setdef "org.xfce.mousepad.desktop mousepad.desktop" text/plain text/markdown text/x-log text/x-python text/x-csrc text/x-chdr text/x-c++src text/x-shellscript application/x-shellscript application/json application/xml application/x-yaml application/toml application/x-desktop text/csv text/x-makefile text/css text/x-diff
  setdef "org.gnome.Loupe.desktop" image/png image/jpeg image/gif image/webp image/bmp image/svg+xml
  setdef "org.gnome.Evince.desktop" application/pdf
  setdef "mpv.desktop io.mpv.Mpv.desktop" video/mp4 video/x-matroska video/webm audio/mpeg audio/flac audio/ogg
  setdef "thunar.desktop" inode/directory
  setdef "org.gnome.FileRoller.desktop" application/zip application/x-tar application/gzip application/x-7z-compressed
  if [ "$MIME_N" -gt 0 ]; then
    mkdir -p "$STATE_DIR" && : > "$STATE_DIR/mime-set"
  else
    say "Подходящих программ пока не установлено (Thunar, Mousepad, Loupe, Evince, mpv...): назначу при следующей установке"
  fi
}

gtk_setup() {
  command -v gsettings >/dev/null 2>&1 || return 0
  local f="$STATE_DIR/gsettings-prev" k
  # прежние значения запоминаем один раз, чтобы uninstall.sh вернул их обратно
  if [ ! -f "$f" ]; then
    : > "$f.tmp"
    for k in color-scheme gtk-theme cursor-theme font-name; do
      printf '%s\t%s\n' "$k" "$(gsettings get org.gnome.desktop.interface "$k" 2>/dev/null)" >> "$f.tmp"
    done
    mv -f "$f.tmp" "$f"
  fi
  gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' 2>/dev/null
  gsettings set org.gnome.desktop.interface gtk-theme 'adw-gtk3-dark' 2>/dev/null
  gsettings set org.gnome.desktop.interface cursor-theme 'Bibata-Modern-Classic' 2>/dev/null
  gsettings set org.gnome.desktop.interface font-name 'JetBrains Mono 11' 2>/dev/null
  return 0
}

lock_setup() {
  if [ "$LOCK" = 1 ]; then
    have_pkg hyprlock || warn "не установлен hyprlock: кнопка «заблокировать» не заработает"
    say "hyprlock для ручной блокировки готов (автоблокировки нет)"
  else
    say "Экран блокировки пропущен (кнопка «заблокировать» сама подскажет, как его поставить)"
  fi
}

# Курсор Bibata есть не в официальных репозиториях Fedora, а в COPR peterwu/rendezvous
bibata_setup() {
  have_pkg bibata-cursor-themes && return 0
  [ "$PKGS" = 1 ] || return 0
  say "Курсор Bibata (в официальных репозиториях Fedora его нет)"
  if extra_wanted bibata "Подключить COPR peterwu/rendezvous ради курсора Bibata?"; then
    if sudo dnf copr enable -y peterwu/rendezvous; then
      dnf_try bibata-cursor-themes
      have_pkg bibata-cursor-themes || warn "Bibata не установился: останется курсор по умолчанию"
    else
      warn "COPR peterwu/rendezvous не подключился (возможно, нет сборки под твою версию Fedora): курсор останется по умолчанию"
    fi
  else
    warn "Bibata пропущен (курсор останется по умолчанию); добавить позже: ./install.sh --extras bibata"
  fi
  return 0
}

# satty (разметка скриншотов) в Fedora нет ни в репозиториях, ни в основных COPR: собирается из исходников через cargo
satty_setup() {
  if command -v satty >/dev/null 2>&1 || [ -x "$HOME/.cargo/bin/satty" ]; then return 0; fi
  [ "$PKGS" = 1 ] || return 0
  say "satty (разметка скриншотов) собирается через cargo, это займёт несколько минут"
  if extra_wanted satty "Собрать satty? Поставятся cargo и пакеты для сборки (gtk4, libadwaita и др.)"; then
    dnf_try cargo gtk4-devel libadwaita-devel libepoxy-devel fontconfig-devel pango-devel gdk-pixbuf2-devel
    if command -v cargo >/dev/null 2>&1; then
      cargo install satty || warn "не удалось собрать satty (cargo install satty): скриншоты сохранятся без редактора"
    else
      warn "cargo не установился: satty не собрать"
    fi
  fi
  [ -x "$HOME/.cargo/bin/satty" ] || warn "satty не установлен: скриншот с разметкой (SUPER+SHIFT+Print) сохранится без редактора; добавить позже: ./install.sh --extras satty"
  return 0
}

# ---- extras-begin: необязательные программы. Драйвер видеокарты не ставим никогда: он нестабильнее всего остального
FLATHUB_URL="https://dl.flathub.org/repo/flathub.flatpakrepo"

# по --extras, иначе вопрос; --yes без --extras ничего лишнего не ставит
extra_wanted() {
  local n="$1" q="$2"
  if [ -n "$EXTRAS" ]; then
    case ",$EXTRAS," in *",all,"*|*",$n,"*) return 0 ;; *) return 1 ;; esac
  fi
  [ "$YES" = 1 ] && return 1
  ask "$q"
}

# RPM Fusion: сторонний репозиторий с кодеками и Steam
rpmfusion_setup() {
  local k need=()
  for k in free nonfree; do
    have_pkg "rpmfusion-$k-release" || need+=("https://mirrors.rpmfusion.org/$k/fedora/rpmfusion-$k-release-${VERSION_ID:-0}.noarch.rpm")
  done
  [ ${#need[@]} -eq 0 ] && return 0
  say "Подключаю RPM Fusion (free и nonfree)"
  if sudo dnf install -y "${need[@]}"; then return 0; fi
  warn "RPM Fusion не подключился (нет сети или для Fedora ${VERSION_ID:-?} ещё нет репозитория): кодеки и Steam пропущены"
  return 1
}

codecs_setup() {
  rpmfusion_setup || return 0
  say "Кодеки: полный ffmpeg вместо урезанного ffmpeg-free, мультимедийная группа, openh264"
  sudo dnf install -y --allowerasing ffmpeg || warn "ffmpeg из RPM Fusion не поставился: останется ffmpeg-free (без H.264 и H.265)"
  sudo dnf group install -y multimedia --setopt=install_weak_deps=False --exclude=PackageKit-gstreamer-plugin || warn "группа multimedia не поставилась (видео в браузере и плеерах может не играть)"
  sudo dnf config-manager setopt fedora-cisco-openh264.enabled=1 >/dev/null 2>&1
  dnf_try gstreamer1-plugin-openh264 mozilla-openh264
  local v
  for v in $(gpu_vendors); do
    case "$v" in
      intel) dnf_try intel-media-driver libva-utils ;;
      amd) sudo dnf install -y --allowerasing mesa-va-drivers-freeworld mesa-vdpau-drivers-freeworld || warn "аппаратное видео AMD не поставилось (mesa-va-drivers-freeworld)" ;;
    esac
  done
  return 0
}

flatpak_setup() {
  have_pkg flatpak || dnf_try flatpak
  if ! command -v flatpak >/dev/null 2>&1; then warn "flatpak не установился"; return 1; fi
  if ! flatpak remote-add --user --if-not-exists flathub "$FLATHUB_URL"; then warn "Flathub не подключился (нужна сеть): Flatpak-программы пропущены"; return 1; fi
  return 0
}

flatpak_app() {
  flatpak_setup || return 0
  say "Flatpak: $2"
  flatpak install --user -y --noninteractive flathub "$1" || warn "$2 не установился (позже: flatpak install --user flathub $1)"
  return 0
}

steam_setup() {
  rpmfusion_setup || return 0
  say "Steam из RPM Fusion (нативный: лучше всего дружит с драйвером видеокарты и античитами)"
  dnf_try steam
  have_pkg steam || warn "steam не установился"
  return 0
}

gaming_setup() {
  say "Игровые утилиты: gamemode, gamescope, mangohud, vulkan-tools"
  dnf_try gamemode gamescope mangohud vulkan-tools
  echo "  Они сами ни во что не подмешиваются. gamemoderun и mangohud включаются только в параметрах запуска игры в Steam."
  echo "  Игры с серьёзным античитом лучше запускать без них."
  return 0
}

# саундпад (панель звуков на Ctrl+/): PWSP из стороннего COPR arabianq/pwsp, его служба и папка ~/Sounds
soundpad_setup() {
  say "Саундпад: PWSP (сторонний репозиторий COPR arabianq/pwsp) и папка ~/Sounds"
  if ! have_pkg pwsp; then
    sudo dnf copr enable -y arabianq/pwsp || { warn "COPR arabianq/pwsp не подключился (нет сети или для Fedora ${VERSION_ID:-?} нет сборки): панель звуков останется без PWSP; позже: ./install.sh --extras soundpad"; return 0; }
    dnf_try pwsp
  fi
  have_pkg pwsp || { warn "pwsp не установился: панель звуков (Ctrl+/) покажет подсказку, звуки играть не будет"; return 0; }
  mkdir -p "$HOME/Sounds"
  systemctl --user enable --now pwsp-daemon >/dev/null 2>&1 || warn "служба pwsp-daemon сейчас не запустилась: она поднимется при первом звуке или командой systemctl --user enable --now pwsp-daemon"
  echo "  Положи звуки в ~/Sounds и нажми Ctrl+/. Микрофоном по умолчанию станет pwsp-virtual-mic (твой голос и звуки вместе): в Discord и играх ничего переключать не надо."
  return 0
}

extras_setup() {
  [ "$PKGS" = 1 ] || return 0
  say "Необязательные программы"
  local any=0
  if extra_wanted flathub "Подключить Flathub (Flatpak-программы из магазина)?"; then flatpak_setup; any=1; fi
  if extra_wanted codecs "Кодеки и аппаратное видео (подключит RPM Fusion, поставит полный ffmpeg)?"; then codecs_setup; any=1; fi
  if extra_wanted telegram "Telegram (Flatpak)?"; then flatpak_app org.telegram.desktop Telegram; any=1; fi
  if extra_wanted discord "Discord (Flatpak)?"; then flatpak_app com.discordapp.Discord Discord; any=1; fi
  if extra_wanted steam "Steam (подключит RPM Fusion nonfree)?"; then steam_setup; any=1; fi
  if extra_wanted gaming "Игровые утилиты gamemode, gamescope, mangohud?"; then gaming_setup; any=1; fi
  if extra_wanted soundpad "Саундпад: PWSP из стороннего COPR arabianq/pwsp (звуки из папки ~/Sounds в микрофон Discord и игр)?"; then soundpad_setup; any=1; fi
  [ "$any" = 1 ] || echo "  пропущено (позже: ./install.sh --extras all)"
  return 0
}

# Только смотрим на драйвер и подсказываем, что делать. Сами ничего не ставим.
gpu_report() {
  local v
  v=$(gpu_vendors)
  case " $v " in *" nvidia "*) ;; *) return 0 ;; esac
  if [ -d "${PROC_ROOT:-/proc}/driver/nvidia" ] || grep -q '^nvidia ' "${PROC_ROOT:-/proc}/modules" 2>/dev/null; then
    say "Видеокарта NVIDIA: драйвер загружен"
  else
    warn "видеокарта NVIDIA есть, но проприетарный драйвер не загружен (работает nouveau или ничего): игры будут медленными. Драйвер установщик не ставит, инструкция в docs/laptop.md, раздел «Драйвер видеокарты»"
  fi
  case "$v" in *" "*) say "Гибридная графика: игры надо запускать через prime-run (в Steam: prime-run %command%), остров SUPER+CTRL+4 подскажет, если игра идёт не на NVIDIA" ;; esac
  return 0
}
# ---- extras-end

# на Arch часть функций делает то же самое иначе
if [ "$RICE_FAMILY" = arch ]; then
  # shellcheck source=arch/installer.sh
  . "$ROOT/arch/installer.sh" || { echo "Не найден arch/installer.sh."; exit 1; }
fi

preflight || { echo "Установка прервана."; exit 1; }
if [ "$PKGS" = 1 ] && ! sudo -v; then echo "Не удалось получить права sudo: пакеты не поставить. Проверь пароль или запусти с --no-packages."; exit 1; fi
backup || { echo "Не удалось создать резервную копию, ничего не изменено. Проверь место на диске и права."; exit 1; }
write_pkg_list
[ "$PKGS" = 1 ] && packages
extras_setup
bibata_setup
satty_setup
deploy || { echo "Не удалось скопировать конфиги."; exit 1; }
hypr_setup
version_write
# собранные из настроек файлы (settings.lua, свой конфиг Waybar) пересоздаём поверх свежих баз; применит их перезапуск ниже
"$HOME/.local/bin/rice-settings" apply --no-reload || warn "не удалось применить сохранённые настройки (rice-settings apply), смотри сообщение выше"
shell_setup
starship_setup
themes_setup
mime_setup
gtk_setup
lock_setup
gpu_report

echo
if [ ${#FAILS[@]} -gt 0 ]; then
  say "Установка завершена с ошибками:"
  printf '  - %s\n' "${FAILS[@]}"
fi
if [ ${#WARNS[@]} -gt 0 ]; then
  say "Предупреждения (остальное работает):"
  printf '  - %s\n' "${WARNS[@]}"
fi
[ ${#FAILS[@]} -eq 0 ] && say "Готово."

if command -v kmscon-launch-gui >/dev/null 2>&1; then
  START="kmscon-launch-gui start-hyprland"
else
  START="start-hyprland"
fi
case "$(host_desktop)" in
  kde) LOGIN_HINT="Hyprland также виден на экране входа SDDM: выпадающий список сеансов внизу слева, выбери Hyprland и введи пароль." ;;
  gnome) LOGIN_HINT="Если Hyprland выбирается в GDM (шестерёнка на экране входа), можно войти и оттуда." ;;
  *) LOGIN_HINT="Если на экране входа есть выбор сеанса, можно выбрать Hyprland там." ;;
esac
cat <<DONE

Что дальше:
  1. Выйди из текущей сессии или перейди в TTY (Ctrl+Alt+F3), открой новый терминал (чтобы подхватился ~/.bashrc) и запусти:  hypr
     (это то же, что: $START)
     $LOGIN_HINT
  2. SUPER+/ — шпаргалка клавиш, SUPER+W — виджеты, SUPER+D — лаунчер, SUPER+Q — терминал
  3. Диагностика:  rice-check     Перезапуск:  rice restart quickshell     Тема:  theme purple
  4. Обои для каждой темы:  ~/.config/themes/wallpapers/<тема>/
  5. Свои настройки (монитор 144 Гц, тачпад): ~/.config/hypr/user.lua, установщик его не перезаписывает
  6. Подробно про ноутбук, игры и драйвер видеокарты: docs/laptop.md
Резервные копии: ~/.rice-backup-*.tar.gz (первая установка) и ~/.rice-update-*.tar.gz (повторные). Откат: ./uninstall.sh
DONE
[ ${#FAILS[@]} -eq 0 ] || exit 2
exit 0
