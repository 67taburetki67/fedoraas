#!/usr/bin/env bash
# Список Bluetooth-устройств для панели быстрых настроек и окна настроек.
# Строки: mac|connected|paired|icon|trusted|rssi|named|name
# named=no у устройств без имени: BlueZ вместо имени пишет сам MAC (метки, часы, чужие телефоны, а часто и телефоны,
# пока имя не дошло). Скрывает их уже окно, но считает и умеет показать: раньше они терялись молча, и поиск
# казался пустым. rssi: сила сигнала в дБм (пусто, если неизвестна: рядом бывает только во время поиска).
# У безымянного несопряжённого устройства нет ни значка, ни силы сигнала: лишний вызов bluetoothctl на каждую метку
# вокруг давал секунды ожидания, а по ним ничего не решить.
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
