#!/bin/sh
# Spotlight's background blur (Settings → General → Background blur). Hyprland's blur strength is global (a layer
# rule can only turn it on), so while Spotlight is open this softens Hyprland's own blur and puts it back on close.
# Everything it changes is under Spotlight's dim. svc.luau runs it.
#
#   blur.sh soft|medium|off   save Hyprland's blur (once) and set Spotlight's
#   blur.sh full | restore    put Hyprland's back as it was (full: Spotlight uses Hyprland's own)
#
# The saved values live in $XDG_RUNTIME_DIR, so a second open doesn't save the softened ones, and a reload of
# Hyprland's config (which sets them afresh) or a logout clears them.
set -eu
state="${XDG_RUNTIME_DIR:-/tmp}/yoake-spotlight-blur"

get() { hyprctl getoption "decoration:blur:$1" -j | sed -n 's/.*"int": *\([0-9]*\).*/\1/p'; }
set_blur() { hyprctl eval "hl.config({ decoration = { blur = { size = $1, passes = $2 } } })" >/dev/null; }

case "${1:-}" in
  soft) size=3 passes=1 ;;
  medium) size=4 passes=2 ;;
  off) size=0 passes=1 ;;
  full | restore)
    [ -f "$state" ] || exit 0
    . "$state"
    set_blur "$saved_size" "$saved_passes"
    rm -f "$state"
    exit 0
    ;;
  *) echo "usage: blur.sh soft|medium|off|full|restore" >&2; exit 2 ;;
esac

if [ ! -f "$state" ]; then
  s=$(get size) p=$(get passes)
  [ -n "$s" ] && [ -n "$p" ] || exit 1
  printf 'saved_size=%s\nsaved_passes=%s\n' "$s" "$p" > "$state"
fi
set_blur "$size" "$passes"
