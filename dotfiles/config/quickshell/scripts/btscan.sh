#!/usr/bin/env bash
# Поиск Bluetooth-устройств: «scan on» на N секунд (по умолчанию 12), потом «scan off». Печатает одну строку для окна:
# «поиск закончен» или причину, почему поиск не пошёл (раньше любые ошибки bluetoothctl выбрасывались, и кнопка
# «поиск» казалась мёртвой). Найденное читает потом bt.sh.
# Команды подаются на стандартный ввод, а не флагом --timeout: так поиск живёт ровно столько, сколько нужно, во всех версиях BlueZ.
secs=${1:-12}
[[ "$secs" =~ ^[0-9]+$ ]] && [ "$secs" -ge 1 ] && [ "$secs" -le 60 ] || secs=12
command -v bluetoothctl >/dev/null 2>&1 || { echo "нет bluetoothctl (пакет bluez)"; exit 1; }

out=$({ echo "scan on"; sleep "$secs"; echo "scan off"; sleep 1; } | timeout "$((secs + 10))" bluetoothctl 2>&1 \
  | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')

if grep -q "Discovery started" <<<"$out"; then echo "поиск закончен"; exit 0; fi
if grep -qi "InProgress" <<<"$out"; then echo "поиск уже идёт"; exit 0; fi
if grep -qi "No default controller" <<<"$out"; then echo "нет Bluetooth-адаптера (rfkill list, lsmod | grep btusb)"; exit 1; fi
if grep -qiE "rfkill|blocked" <<<"$out"; then echo "Bluetooth заблокирован: rfkill unblock bluetooth"; exit 1; fi
if grep -qiE "NotReady|powered off|not powered" <<<"$out"; then echo "Bluetooth выключен: включи его кнопкой выше"; exit 1; fi
line=$(grep -iE "fail|error" <<<"$out" | head -n1)
if [ -n "$line" ]; then echo "поиск не запустился: $line"; else echo "поиск не запустился: bluetoothctl ничего не ответил"; fi
exit 1
