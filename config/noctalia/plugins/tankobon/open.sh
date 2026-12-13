#!/bin/sh
# open.sh <tankobon://…>: hands the link to Tankobon (starting it if needed), then focuses its window.
# Used by this plugin's panel and by Spotlight (plugins/spotlight/tankobon.luau runs it from here).
# `gio open`, not `xdg-open`: on Hyprland xdg-open takes its "generic" path, which can't run a desktop file whose
# Exec= path is quoted (Tankobon's handler's is), so the link went nowhere. xdg-open stays as the fallback.
# Hyprland may refuse Tankobon's own focus request, so the window is focused from here once it exists (up to ~8 s
# on a cold start).
[ -n "$1" ] || exit 2
if command -v gio >/dev/null 2>&1; then
    gio open "$1" >/dev/null 2>&1 &
else
    xdg-open "$1" >/dev/null 2>&1 &
fi
i=0
while [ $i -lt 32 ]; do
    sleep 0.25
    if hyprctl clients -j 2>/dev/null | grep -q '"class": "tankobon"'; then
        hyprctl dispatch 'hl.dsp.focus({ window = "class:tankobon" })' >/dev/null
        exit 0
    fi
    i=$((i + 1))
done
