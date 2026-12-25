#!/usr/bin/env bash
# Список Bluetooth-устройств. Строки: mac|connected|paired|icon|trusted|rssi|named|name
# named=no: BlueZ вместо имени отдаёт MAC. Для таких несопряжённых bluetoothctl info не зовём: это секунды ожидания.
bt() { timeout 3 bluetoothctl "$@" 2>/dev/null; }

paired=$(bt devices Paired | awk '{print toupper($2)}')
mac_re='^([0-9A-Fa-f]{2}[-:]){5}[0-9A-Fa-f]{2}$'

bt devices | while read -r _ mac name; do
  [ -n "$mac" ] || continue
  p=no
  grep -qxF "${mac^^}" <<<"$paired" && p=yes
  named=yes
  if [ -z "$name" ] || [[ "$name" =~ $mac_re ]]; then named=no; fi
  c=no; t=no; icon=""; rssi=""
  if [ "$named" = yes ] || [ "$p" = yes ]; then
    info=$(timeout 2 bluetoothctl info "$mac" 2>/dev/null)
    c=$(awk '/Connected:/{print $2}' <<<"$info")
    t=$(awk '/Trusted:/{print $2}' <<<"$info")
    icon=$(awk '/Icon:/{print $2}' <<<"$info")
    # «RSSI: -56» у новых BlueZ, «RSSI: 0xffffffc8 (-56)» у старых
    rssi=$(awk '/RSSI:/{ if (match($0, /\(-?[0-9]+\)/)) print substr($0, RSTART + 1, RLENGTH - 2); else print $2; exit }' <<<"$info")
  fi
  echo "$mac|${c:-no}|$p|${icon:-}|${t:-no}|${rssi:-}|$named|${name:-$mac}"
done
