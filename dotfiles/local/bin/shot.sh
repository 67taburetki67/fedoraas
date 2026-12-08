#!/usr/bin/env bash
for c in grim slurp wl-copy; do
  command -v "$c" >/dev/null 2>&1 || { command -v notify-send >/dev/null && notify-send "Скриншот" "не установлен $c"; exit 1; }
done
dir="$HOME/Pictures/Screenshots"; mkdir -p "$dir"
f="$dir/$(date +%Y-%m-%d_%H-%M-%S).png"
case "$1" in
  region) geo=$(slurp) || exit 0; grim -g "$geo" "$f" ;;
  full)   grim "$f" ;;
  edit)
    geo=$(slurp) || exit 0
    SATTY=$(command -v satty || ls "$HOME/.cargo/bin/satty" 2>/dev/null)
    if [ -n "$SATTY" ]; then
      grim -g "$geo" - | "$SATTY" --filename - --output-filename "$f" --copy-command wl-copy
      exit 0
    else
      # редактора нет: сохраняем обычный снимок и говорим об этом, а не молчим
      grim -g "$geo" "$f"
      command -v notify-send >/dev/null && notify-send "Скриншот без разметки" "satty не установлен (его собирает ./install.sh через cargo), сохранён обычный снимок"
    fi ;;
esac
if [ -f "$f" ]; then
  wl-copy < "$f"
  command -v notify-send >/dev/null && notify-send -i "$f" "Скриншот сохранён" "${f/#"$HOME"/\~}"
fi
