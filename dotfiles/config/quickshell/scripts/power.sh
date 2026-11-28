#!/usr/bin/env bash
# power.sh get | set <power-saver|balanced|performance>
# Работает и с power-profiles-daemon, и с tuned-ppd (на Fedora Workstation он стоит по умолчанию).
# Оба предоставляют D-Bus-интерфейс PowerProfiles, а команды powerprofilesctl у tuned-ppd может не быть.
profile_ok() { case "$1" in power-saver|balanced|performance) return 0 ;; *) return 1 ;; esac; }

# (имя службы, путь, интерфейс): новый адрес UPower и прежний net.hadess
TARGETS=(
  "org.freedesktop.UPower.PowerProfiles /org/freedesktop/UPower/PowerProfiles org.freedesktop.UPower.PowerProfiles"
  "net.hadess.PowerProfiles /net/hadess/PowerProfiles net.hadess.PowerProfiles"
)

dbus_get() {
  local t out
  for t in "${TARGETS[@]}"; do
    # shellcheck disable=SC2086
    out=$(busctl --system get-property $t ActiveProfile 2>/dev/null) || continue
    out=${out#s \"}; out=${out%\"}
    profile_ok "$out" && { echo "$out"; return 0; }
  done
  return 1
}
dbus_set() {
  local t
  for t in "${TARGETS[@]}"; do
    # shellcheck disable=SC2086
    busctl --system set-property $t ActiveProfile s "$1" 2>/dev/null && return 0
  done
  return 1
}

case "${1:-}" in
  get)
    dbus_get && exit 0
    if command -v powerprofilesctl >/dev/null 2>&1; then powerprofilesctl get 2>/dev/null && exit 0; fi
    echo none; exit 1 ;;
  set)
    profile_ok "${2:-}" || { echo "профиль: power-saver, balanced или performance" >&2; exit 1; }
    dbus_set "$2" && exit 0
    if command -v powerprofilesctl >/dev/null 2>&1; then powerprofilesctl set "$2" && exit 0; fi
    echo "не удалось сменить профиль питания (нет службы power-profiles-daemon или tuned-ppd)" >&2; exit 1 ;;
  *) echo "power.sh get | set <power-saver|balanced|performance>" >&2; exit 1 ;;
esac
