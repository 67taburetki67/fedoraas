#!/usr/bin/env bash
# mixer.sh: звук для игр (микрофон, громкость каждого приложения, приглушение). Нужны wpctl и pactl (PipeWire).
#   mixer.sh state        строки ключ=значение: общая громкость, микрофон, приглушение, список приложений
#   mixer.sh list         все приложения со звуком: id, имя, громкость, mute, чат (разделитель \037), по строке на приложение
#   mixer.sh mic          включить/выключить микрофон и показать плашку
#   mixer.sh vol ID N     громкость приложения (ID из state), 0..100
#   mixer.sh mute ID      без звука для приложения / вернуть
#   mixer.sh duck         приглушить всё, кроме голосовых чатов; повторный вызов возвращает как было
# Приглушение не трогает Discord, Telegram и им подобные: голос друзей должен быть слышен поверх игры.
# Во время приглушения новые приложения не затрагиваются (они появятся уже с обычной громкостью).
# Для проверок: MIXER_DUCK (на сколько процентов оставить, по умолчанию 40).
export LC_ALL=C
RUN="${XDG_RUNTIME_DIR:-/tmp}"
DUCKF="$RUN/mixer-duck"
CHAT='discord|vesktop|webcord|legcord|armcord|telegram|teamspeak|mumble|zoom|skype|element|signal|slack|teams'

# приложения, которые сейчас что-то воспроизводят: id \037 имя \037 громкость \037 mute \037 это чат (0/1)
apps() {
  pactl list sink-inputs 2>/dev/null | awk -v chat="$CHAT" '
    function flush() {
      if (id != "" && !corked) {
        n = name
        if (n == "" || n ~ /^(WEBRTC VoiceEngine|ALSA plug-in.*|Chromium|chromium|Playback|audio stream.*|AudioStream)$/) n = (bin != "" ? bin : (n != "" ? n : media))
        if (n == "") n = "приложение"
        c = (tolower(n " " bin) ~ chat) ? 1 : 0
        printf "%s\037%s\037%d\037%d\037%d\n", id, n, vol, mute, c
      }
      id = ""; name = ""; bin = ""; media = ""; vol = 0; mute = 0; corked = 0; hv = 0
    }
    /^Sink Input #/ { flush(); id = $3; sub(/^#/, "", id); next }
    /^[ \t]*Corked:/ { corked = ($2 == "yes"); next }
    /^[ \t]*Mute:/ { mute = ($2 == "yes"); next }
    /^[ \t]*Volume:/ { if (!hv && match($0, /[0-9]+%/)) { vol = substr($0, RSTART, RLENGTH - 1) + 0; hv = 1 }; next }
    /^[ \t]*application\.name = / { s = $0; sub(/^[^"]*"/, "", s); sub(/"[^"]*$/, "", s); name = s; next }
    /^[ \t]*application\.process\.binary = / { s = $0; sub(/^[^"]*"/, "", s); sub(/"[^"]*$/, "", s); bin = s; next }
    /^[ \t]*media\.name = / { s = $0; sub(/^[^"]*"/, "", s); sub(/"[^"]*$/, "", s); media = s; next }
    END { flush() }'
}

mic_state() {   # on | muted | none
  local v
  v=$(wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null) || { echo none; return; }
  case "$v" in *MUTED*) echo muted ;; Volume:*) echo on ;; *) echo none ;; esac
}

case "${1:-state}" in
  state)
    v=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null)
    echo "mode=mixer"
    echo "vol=$(echo "$v" | awk '{printf "%.0f", $2*100}')"
    case "$v" in *MUTED*) echo "muted=yes" ;; *) echo "muted=no" ;; esac
    echo "mic=$(mic_state)"
    if [ -s "$DUCKF" ]; then echo "duck=yes"; else echo "duck=no"; fi
    i=0
    while IFS= read -r line; do
      i=$((i + 1)); [ "$i" -gt 4 ] && break
      printf 'app%d=%s\n' "$i" "$line"
    done < <(apps)
    echo "apps=$((i > 4 ? 4 : i))" ;;
  list) apps ;;
  mic)
    wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle 2>/dev/null || exit 1
    st=$(mic_state)
    if command -v quickshell >/dev/null 2>&1; then
      [ "$st" = muted ] && lv=0 || lv=1
      timeout 2 quickshell ipc call osd display mic "$lv" >/dev/null 2>&1
    fi
    exit 0 ;;
  vol)
    case "${2:-}" in ''|*[!0-9]*) exit 1 ;; esac
    case "${3:-}" in ''|*[!0-9]*) exit 1 ;; esac
    n=$3; [ "$n" -gt 100 ] && n=100
    pactl set-sink-input-mute "$2" 0 2>/dev/null
    pactl set-sink-input-volume "$2" "${n}%" ;;
  mute)
    case "${2:-}" in ''|*[!0-9]*) exit 1 ;; esac
    pactl set-sink-input-mute "$2" toggle ;;
  duck)
    if [ -s "$DUCKF" ]; then
      # вернуть: только тем приложениям, которые ещё играют
      alive=$(apps | cut -d$'\037' -f1)
      while read -r id vol; do
        [ -n "$id" ] || continue
        case $'\n'"$alive"$'\n' in *$'\n'"$id"$'\n'*) pactl set-sink-input-volume "$id" "${vol}%" ;; esac
      done < "$DUCKF"
      rm -f "$DUCKF"
    else
      pct="${MIXER_DUCK:-40}"
      : > "$DUCKF.tmp"
      while IFS=$'\037' read -r id _ vol mute chat; do
        [ -n "$id" ] || continue
        [ "$chat" = 1 ] && continue
        [ "$mute" = 1 ] && continue
        echo "$id $vol" >> "$DUCKF.tmp"
        pactl set-sink-input-volume "$id" "$((vol * pct / 100))%"
      done < <(apps)
      if [ -s "$DUCKF.tmp" ]; then mv -f "$DUCKF.tmp" "$DUCKF"; else rm -f "$DUCKF.tmp"; fi
    fi ;;
  *) echo "mixer.sh state | mic | vol ID N | mute ID | duck" >&2; exit 1 ;;
esac
