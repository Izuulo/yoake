#!/bin/sh
# streamless-open.sh [streamless://…]: hands a link to Streamless (one window: a running one takes it, else it starts
# with it), then focuses its window. Spotlight's streamless.luau runs it. The binary directly, not `gio open`: gio
# loses the part of a search link after an encoded space. Hyprland may refuse Streamless's own focus request, so the
# window is focused from here once it exists (up to ~8 s on a cold start). No link: just bring it up.
BIN=${STREAMLESS_BIN:-$HOME/.local/bin/streamless}
command -v "$BIN" >/dev/null 2>&1 || BIN=streamless
if [ -n "$1" ]; then
    "$BIN" "$1" >/dev/null 2>&1 &
else
    "$BIN" >/dev/null 2>&1 &
fi
i=0
while [ $i -lt 32 ]; do
    sleep 0.25
    if hyprctl clients -j 2>/dev/null | grep -q '"class": "streamless"'; then
        hyprctl dispatch 'hl.dsp.focus({ window = "class:streamless" })' >/dev/null
        exit 0
    fi
    i=$((i + 1))
done
