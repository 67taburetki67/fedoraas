#!/usr/bin/env bash
# osd.sh volup|voldown|mute|briup|bridown : шаг с клавиш, показывает плашку
# osd.sh volset N|briset N                : точное значение 0..100 (плашка сама, мышкой), плашку не дёргает
case "$1" in
  volset|briset)
    case "${2:-}" in ''|*[!0-9]*) exit 1 ;; esac
    n=$2; [ "$n" -gt 100 ] && n=100
    if [ "$1" = volset ]; then
      wpctl set-mute @DEFAULT_AUDIO_SINK@ 0
      wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ "${n}%"
    else
      brightnessctl -n2 set "${n}%" >/dev/null
    fi
    exit 0 ;;
esac
case "$1" in
  volup)   wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+ ;;
  voldown) wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%- ;;
  mute)    wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle ;;
  briup)   brightnessctl -e4 -n2 set 5%+ >/dev/null ;;
  bridown) brightnessctl -e4 -n2 set 5%- >/dev/null ;;
esac
case "$1" in
  volup|voldown|mute)
    v=$(wpctl get-volume @DEFAULT_AUDIO_SINK@)
    pct=$(echo "$v" | awk '{printf "%.0f", $2*100}')
    if echo "$v" | grep -q MUTED; then kind=muted; else kind=vol; fi
    quickshell ipc call osd display "$kind" "${pct:-0}" ;;
  briup|bridown)
    pct=$(brightnessctl -m 2>/dev/null | head -1 | cut -d, -f4 | tr -d '%')
    # нет управляемой подсветки (виртуальная машина): плашку не показываем, чтобы не врать «0%»
    [ -n "$pct" ] && quickshell ipc call osd display bri "$pct" ;;
esac
