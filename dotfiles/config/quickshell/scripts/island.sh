#!/usr/bin/env bash
# данные для «острова»: что играет, громкость, не беспокоить, лёгкий режим (строки ключ=значение)
st=$(playerctl status 2>/dev/null)
echo "pstatus=${st:-none}"
# разделитель \x1f: в названиях треков часто встречается « | »
IFS=$'\x1f' read -r title artist < <(playerctl metadata --format $'{{title}}\x1f{{artist}}' 2>/dev/null)
echo "title=$title"
echo "artist=$artist"
v=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null)
echo "vol=$(echo "$v" | awk '{printf "%.0f", $2*100}')"
if echo "$v" | grep -q MUTED; then echo "muted=yes"; else echo "muted=no"; fi
echo "dnd=$(timeout 2 swaync-client -D 2>/dev/null)"
if [ -e "${XDG_RUNTIME_DIR:-/tmp}/perf-lite" ]; then echo "lite=yes"; else echo "lite=no"; fi
