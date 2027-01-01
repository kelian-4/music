#!/usr/bin/env bash
set -uo pipefail

out="$PWD/shots"
mkdir -p "$out"
export DISPLAY=:99
export SKIKO_RENDER_API=SOFTWARE

Xvfb :99 -screen 0 1440x900x24 >/dev/null 2>&1 &
sleep 3
openbox >/dev/null 2>&1 &
sleep 2

bin=$(dpkg -L "$(dpkg-deb -f dist/*.deb Package)" | grep -E '/bin/[^/]+$' | head -n 1)
dbus-run-session -- "$bin" >"$out/app.log" 2>&1 &
sleep 45

window() { xdotool search --onlyvisible --name Amber 2>/dev/null | head -n 1; }
id=$(window)
[ -n "$id" ] && xdotool windowsize "$id" 1440 900 windowmove "$id" 0 0
sleep 5

shot() { import -window root "$out/$1.png"; }

click_label() {
  import -window root /tmp/now.png
  convert /tmp/now.png -resize 300% -colorspace Gray -negate /tmp/ocr.png
  read -r x y < <(tesseract /tmp/ocr.png stdout --psm 11 tsv 2>/dev/null |
    awk -F'\t' -v want="$1" '$12 == want && $7 < 900 { printf "%d %d\n", ($7 + $9 / 2) / 3, ($8 + $10 / 2) / 3; exit }')
  if [ -z "${x:-}" ]; then
    echo "label not found: $1" >>"$out/app.log"
    return 1
  fi
  xdotool mousemove "$x" "$y" click 1
  sleep "${2:-8}"
}

shot 01-start
click_label New 20 && shot 02-new
click_label Podcasts 20 && shot 03-podcasts
click_label Library 10 && shot 04-library
click_label Downloads 8 && shot 05-downloads
click_label Settings 8 && shot 06-settings
exit 0
