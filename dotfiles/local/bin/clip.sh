#!/usr/bin/env bash
# история буфера обмена: список в fuzzel, выбранное снова копируется
need() { command -v "$1" >/dev/null 2>&1 || { command -v notify-send >/dev/null && notify-send "История буфера" "не установлен $1"; exit 1; }; }
need cliphist; need fuzzel; need wl-copy
cliphist list | fuzzel --dmenu --with-nth 2 | cliphist decode | wl-copy
