#!/usr/bin/env bash
# Список Bluetooth-устройств для панели быстрых настроек.
# Строки: mac|connected|paired|icon|name
# Безымянные соседние устройства (BlueZ вместо имени пишет сам MAC: это метки, часы, чужие телефоны)
# не показываем. Сопряжённое устройство показываем всегда, даже без имени.
bt() { timeout 3 bluetoothctl "$@" 2>/dev/null; }

paired=$(bt devices Paired | awk '{print toupper($2)}')
mac_re='^([0-9A-Fa-f]{2}[-:]){5}[0-9A-Fa-f]{2}$'

bt devices | while read -r _ mac name; do
  [ -n "$mac" ] || continue
  p=no
  grep -qxF "${mac^^}" <<<"$paired" && p=yes
  if [ -z "$name" ] || [[ "$name" =~ $mac_re ]]; then
    [ "$p" = yes ] || continue
  fi
  info=$(timeout 2 bluetoothctl info "$mac" 2>/dev/null)
  c=$(awk '/Connected:/{print $2}' <<<"$info")
  icon=$(awk '/Icon:/{print $2}' <<<"$info")
  echo "$mac|${c:-no}|$p|${icon:-}|${name:-$mac}"
done
