# shellcheck shell=bash
# shellcheck disable=SC2034
# Установка на Arch Linux: тестовая поддержка, не проверена на живой системе.
# Подключается из install.sh после всех его функций и переопределяет то, что на Arch делается иначе.
# Правила: только официальные репозитории (из AUR ничего не ставится и не собирается), пакеты только вместе с полным
# обновлением системы (частичное обновление на Arch ломает её), службы системы установщик не включает.

# имена списков читает и CI (ставит их в контейнере Arch), поэтому каждый список в одну строку
ARCH_CRITICAL="hyprland quickshell waybar swaync foot swaybg wl-clipboard xdg-desktop-portal-hyprland"
ARCH_OPTIONAL="fuzzel grim slurp playerctl cava brightnessctl networkmanager bluez bluez-utils wireplumber pipewire pipewire-pulse libpulse socat imagemagick polkit libnotify xdg-utils xdg-desktop-portal-gtk xorg-xwayland tar curl python pciutils ttf-jetbrains-mono ttf-fira-code inter-font ttf-ibm-plex ttf-cascadia-code noto-fonts noto-fonts-emoji adw-gtk-theme adwaita-icon-theme qt6ct dconf gsettings-desktop-schemas firefox wtype wf-recorder ddcutil qt6-wayland qt6-svg qt6-multimedia qt6-imageformats gammastep satty starship pacman-contrib"
ARCH_APPS="btop fastfetch mousepad thunar loupe evince mpv file-roller thunar-archive-plugin zip unzip gvfs gvfs-mtp udisks2 thunar-volman tumbler"
ARCH_LOCKP="hyprlock hypridle"
ARCH_POLKIT="hyprpolkitagent"

CRITICAL="$ARCH_CRITICAL"
OPTIONAL="$ARCH_OPTIONAL"
APPS="$ARCH_APPS"
LOCKP="$ARCH_LOCKP"
# агент polkit ставим, только если никакого ещё нет
POLKIT_AGENT=$(for _p in polkit-kde-agent polkit-gnome mate-polkit lxqt-policykit xfce-polkit hyprpolkitagent; do pkg_has "$_p" && exit 0; done; echo "$ARCH_POLKIT")
OPTIONAL="$OPTIONAL $POLKIT_AGENT"

# подписи «какой функции не будет»: переводим имя Arch в имя из списка Fedora и берём подпись оттуда
eval "$(declare -f feature | sed '1s/^feature/feature_fedora/')"
feature() {
  case "$1" in
    ttf-jetbrains-mono) feature_fedora jetbrains-mono-fonts ;;
    ttf-fira-code|inter-font|ttf-ibm-plex|ttf-cascadia-code) feature_fedora fira-code-fonts ;;
    qt6-multimedia) feature_fedora qt6-qtmultimedia ;;
    qt6-imageformats) feature_fedora qt6-qtimageformats ;;
    imagemagick) feature_fedora ImageMagick ;;
    thunar) feature_fedora gvfs ;;
    hyprpolkitagent) feature_fedora xfce-polkit ;;
    networkmanager|bluez-utils) feature_fedora bluez ;;
    pipewire|pipewire-pulse|libpulse) feature_fedora wireplumber ;;
    gammastep) echo "ночной режим" ;;
    pacman-contrib) echo "проверка обновлений на странице «Здоровье»" ;;
    noto-fonts|noto-fonts-emoji) echo "буквы и эмодзи в чужих окнах и на сайтах" ;;
    xdg-desktop-portal-gtk) echo "окна выбора файла" ;;
    xorg-xwayland) echo "X11-программы (Steam, Discord)" ;;
    *) feature_fedora "$1" ;;
  esac
}

have_pkg() { pkg_has "$1"; }

# в вопросах про необязательное не должно быть RPM Fusion и COPR
eval "$(declare -f extra_wanted | sed '1s/^extra_wanted/extra_wanted_fedora/')"
extra_wanted() {
  local q="$2"
  case "$1" in
    codecs) q="Кодеки и аппаратное видео?" ;;
    steam) q="Steam (нужен включённый репозиторий multilib)?" ;;
    soundpad) q="Саундпад (PWSP уже должен стоять из AUR)?" ;;
  esac
  extra_wanted_fedora "$1" "$q"
}

# Имя оставлено от Fedora: им пользуются функции необязательных программ из install.sh.
# Только то, что есть в репозиториях; если общая установка не прошла, по одному пакету.
# Без --yes pacman спрашивает сам: отказ пользователя не обходим.
dnf_try() {
  local todo=() p nc=()
  [ "$YES" = 1 ] && nc=(--noconfirm)
  for p in "$@"; do
    pkg_has "$p" && continue
    if pacman -Si "$p" >/dev/null 2>&1; then todo+=("$p"); else warn "пакета $p нет в репозиториях Arch: пропускаю (из AUR установщик ничего не ставит)"; fi
  done
  [ ${#todo[@]} -gt 0 ] || return 0
  if sudo pacman -S --needed "${nc[@]}" "${todo[@]}"; then return 0; fi
  warn "общая установка не прошла (конфликт, отказ или нет сети), пробую по одному пакету"
  for p in "${todo[@]}"; do
    pkg_has "$p" && continue
    sudo pacman -S --needed "${nc[@]}" "$p" || true
  done
  return 0
}

packages() {
  say "Пакеты (это может занять долго: на Arch они ставятся вместе с обновлением всей системы)"
  local nc=() miss_c=() miss_o=() p
  [ "$YES" = 1 ] && nc=(--noconfirm)
  if ! sudo pacman -Syu "${nc[@]}"; then
    fail "обновление системы не прошло, пакеты не ставились (частичное обновление ломает Arch): выполни sudo pacman -Syu и повтори установку"
    return 0
  fi
  # shellcheck disable=SC2086
  dnf_try $CRITICAL
  # shellcheck disable=SC2086
  dnf_try $OPTIONAL $APPS
  # shellcheck disable=SC2086
  [ "$LOCK" = 1 ] && dnf_try $LOCKP
  command -v ffmpeg >/dev/null 2>&1 || dnf_try ffmpeg
  if ! have_pkg tuned-ppd && ! have_pkg power-profiles-daemon; then dnf_try power-profiles-daemon; fi
  for p in $CRITICAL $OPTIONAL $APPS; do
    have_pkg "$p" && continue
    case " $CRITICAL " in *" $p "*) miss_c+=("$p") ;; *) miss_o+=("$p") ;; esac
  done
  for p in "${miss_o[@]}"; do warn "не установился $p: не будет функции «$(feature "$p")»"; done
  [ ${#miss_c[@]} -gt 0 ] && fail "не установились обязательные пакеты: ${miss_c[*]} (сессия работать не будет, пока их нет)"
  fc-cache -f >/dev/null 2>&1
  # службы не включаем сами: включённый NetworkManager поверх другой настройки сети может оставить без интернета
  systemctl is-active --quiet NetworkManager 2>/dev/null || warn "NetworkManager не запущен: панель Wi-Fi без него не работает. Если сеть не настроена чем-то другим: sudo systemctl enable --now NetworkManager"
  systemctl is-active --quiet bluetooth 2>/dev/null || warn "служба bluetooth не запущена (если нужен Bluetooth): sudo systemctl enable --now bluetooth"
  [ -d "/usr/lib/modules/$(uname -r)" ] || warn "обновилось ядро: перезагрузись перед запуском Hyprland"
  return 0
}

hypr_version() {
  local v
  v=$(pkg_version hyprland) || v=""
  v=$(printf '%s' "$v" | grep -oE '^[0-9]+\.[0-9]+(\.[0-9]+)?')
  [ -n "$v" ] || v=$(Hyprland --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1)
  printf '%s\n' "$v"
}

# starship и satty на Arch лежат в официальном репозитории и ставятся вместе с остальными пакетами
starship_setup() {
  command -v starship >/dev/null 2>&1 && return 0
  [ "$PKGS" = 1 ] && warn "starship не установился: строка терминала останется обычной"
  return 0
}
satty_setup() { return 0; }

# Bibata и PWSP на Arch есть только в AUR: не ставим, говорим, что сделать самому
bibata_setup() {
  have_pkg bibata-cursor-theme && return 0
  have_pkg bibata-cursor-theme-bin && return 0
  [ "$PKGS" = 1 ] || return 0
  warn "курсор Bibata есть только в AUR (bibata-cursor-theme-bin): если нужен, поставь сам; без него будет курсор по умолчанию"
}

codecs_setup() {
  say "Кодеки и аппаратное видео"
  dnf_try ffmpeg gst-libav gst-plugins-good gst-plugins-bad
  local v
  for v in $(gpu_vendors); do
    case "$v" in
      intel) dnf_try intel-media-driver libva-utils ;;
      amd) dnf_try mesa libva-utils ;;
    esac
  done
  return 0
}

steam_setup() {
  if ! pacman -Si steam >/dev/null 2>&1; then
    warn "Steam лежит в репозитории multilib, а он выключен: раскомментируй [multilib] в /etc/pacman.conf, выполни sudo pacman -Syu и запусти ./install.sh --extras steam"
    return 0
  fi
  say "Steam: pacman спросит, какой lib32-драйвер Vulkan брать, выбери под свою видеокарту"
  # без --noconfirm: вариант по умолчанию часто не под ту видеокарту
  sudo pacman -S --needed steam || true
  have_pkg steam || warn "steam не установился"
  return 0
}

soundpad_setup() {
  if ! have_pkg pwsp && ! have_pkg pwsp-bin && ! command -v pwsp-cli >/dev/null 2>&1; then
    warn "саундпад (PWSP) есть только в AUR: поставь его сам и запусти ./install.sh --extras soundpad ещё раз"
    return 0
  fi
  mkdir -p "$HOME/Sounds"
  systemctl --user enable --now pwsp-daemon >/dev/null 2>&1 || warn "служба pwsp-daemon сейчас не запустилась: systemctl --user enable --now pwsp-daemon"
  echo "  Положи звуки в ~/Sounds и нажми Ctrl+/."
  return 0
}
