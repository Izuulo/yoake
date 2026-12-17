#!/bin/sh
# Spotlight's background blur (Settings → Appearance → Blur). Hyprland's blur strength is global (a layer rule can
# only turn it on), so while Spotlight is open this sets Hyprland's blur to Spotlight's and puts it back on close.
# Everything it changes is under Spotlight's fade. svc.luau runs it.
#
#   blur.sh size N    save Hyprland's blur (once) and set size N (0 = none; 1 pass up to 3, 2 passes above)
#   blur.sh restore   put Hyprland's back as it was
#
# The saved values live in $XDG_RUNTIME_DIR, so a second open doesn't save Spotlight's, and a reload of Hyprland's
# config (which sets them afresh) or a logout clears them.
set -eu
state="${XDG_RUNTIME_DIR:-/tmp}/yoake-spotlight-blur"

get() { hyprctl getoption "decoration:blur:$1" -j | sed -n 's/.*"int": *\([0-9]*\).*/\1/p'; }
set_blur() { hyprctl eval "hl.config({ decoration = { blur = { size = $1, passes = $2 } } })" >/dev/null; }

case "${1:-}" in
  size)
    size="${2:-}"
    case "$size" in '' | *[!0-9]*) echo "blur.sh: size wants a whole number" >&2; exit 2 ;; esac
    if [ "$size" -le 3 ]; then passes=1; else passes=2; fi
    ;;
  restore)
    [ -f "$state" ] || exit 0
    . "$state"
    set_blur "$saved_size" "$saved_passes"
    rm -f "$state"
    exit 0
    ;;
  *) echo "usage: blur.sh size N | restore" >&2; exit 2 ;;
esac

if [ ! -f "$state" ]; then
  s=$(get size) p=$(get passes)
  [ -n "$s" ] && [ -n "$p" ] || exit 1
  printf 'saved_size=%s\nsaved_passes=%s\n' "$s" "$p" > "$state"
fi
set_blur "$size" "$passes"
