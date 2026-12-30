#!/bin/sh
# Runs NROM test ROMs in parallel and renders each one's last screen.  run_tests.sh <out dir> rom...
# Stops a test when its screen has been still (and not blank) for 60 frames, or at 900 frames (15 s of NES time).
here=$(cd "$(dirname "$0")" && pwd); out=$1; shift; mkdir -p "$out"
printf '%s\n' "$@" | xargs -P "${JOBS:-12}" -I{} sh -c '
  n=$(basename "{}" .nes); d="'"$out"'/$n"; mkdir -p "$d"
  "'"$here"'/obj/Vnes_system" "{}" --frames ${FRAMES:-900} --still 60 $EXTRA --every 100000 --out "$d" > "$d/log" 2>&1
  python3 -I "'"$here"'/../host/render.py" "$d/frames.bin" "'"$out"'/$n.png" --last 1'
