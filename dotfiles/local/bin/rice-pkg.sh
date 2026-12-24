#!/usr/bin/env bash
# Менеджер пакетов для скриптов райса: Fedora (rpm, dnf) или Arch (pacman). Подключается через «.», сам ничего не делает.
# Arch поддерживается экспериментально (docs/arch.md). Семейство можно задать переменной RICE_FAMILY (для тестов).
# shellcheck disable=SC2034

if [ -z "${RICE_FAMILY:-}" ]; then
  RICE_FAMILY=fedora
  grep -qE '^(ID|ID_LIKE)=["'\'']?([a-z0-9_.-]+ )*arch(["'\'' ]|$)' "${OS_RELEASE_FILE:-/etc/os-release}" 2>/dev/null && RICE_FAMILY=arch
fi
if [ "$RICE_FAMILY" = arch ]; then RICE_DISTRO=Arch; RICE_PM=pacman; else RICE_DISTRO=Fedora; RICE_PM=dnf; fi

# стоит ли пакет. На Arch pacman -T учитывает и замены (например, hyprland-git вместо hyprland)
pkg_has() {
  if [ "$RICE_FAMILY" = arch ]; then pacman -T "$1" >/dev/null 2>&1; else rpm -q "$1" >/dev/null 2>&1; fi
}

# версия без номера сборки; пусто и ненулевой код, если пакета нет
pkg_version() {
  local v
  if [ "$RICE_FAMILY" = arch ]; then
    v=$(pacman -Q "$1" 2>/dev/null) || return 1
    v=${v##* }; v=${v#*:}; printf '%s\n' "${v%-*}"
  else
    rpm -q --qf '%{VERSION}' "$1" 2>/dev/null
  fi
}

# строка «имя версия» для отчёта
pkg_info() {
  if [ "$RICE_FAMILY" = arch ]; then pacman -Q "$1" 2>/dev/null; else rpm -q --qf '%{NAME} %{VERSION}-%{RELEASE}\n' "$1" 2>/dev/null; fi
}

# какие из названных есть в репозиториях (по строке на пакет); пусто, если спросить не вышло
pkg_available() {
  local p
  if [ "$RICE_FAMILY" = arch ]; then
    for p in "$@"; do pacman -Si "$p" >/dev/null 2>&1 && printf '%s\n' "$p"; done
    return 0
  fi
  command -v dnf >/dev/null 2>&1 || return 0
  timeout 90 dnf -q repoquery --available --queryformat '%{name}\n' "$@" 2>/dev/null || true
}

# поставить по просьбе пользователя (rice deps). На Arch только вместе с обновлением системы: частичное обновление ломает её
pkg_install() {
  if [ "$RICE_FAMILY" = arch ]; then
    local p ok=()
    for p in "$@"; do pacman -Si "$p" >/dev/null 2>&1 && ok+=("$p"); done
    [ ${#ok[@]} -gt 0 ] || return 1
    sudo pacman -Syu --needed "${ok[@]}"
  else
    sudo dnf install -y --skip-unavailable --skip-broken "$@"
  fi
}

# имя пакета в этом дистрибутиве; принимает имя из Fedora
pkg_name() {
  if [ "$RICE_FAMILY" != arch ]; then printf '%s\n' "$1"; return; fi
  case "$1" in
    jetbrains-mono-fonts) echo ttf-jetbrains-mono ;;
    qt6-qtmultimedia) echo qt6-multimedia ;;
    qt6-qtimageformats) echo qt6-imageformats ;;
    ImageMagick) echo imagemagick ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# готовая команда установки для подсказок
pkg_hint() {
  if [ "$RICE_FAMILY" = arch ]; then printf 'sudo pacman -Syu %s\n' "$(pkg_name "$1")"; else printf 'sudo dnf install %s\n' "$1"; fi
}
