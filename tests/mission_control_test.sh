#!/usr/bin/env bash
# Mission Control (config/mission-control): the launcher parses and starts qs the right way, the key, IPC and layer
# names agree across files, and desk/workspaces.lua's spaces_swap / spaces_move round-trip (tests/workspaces_test.lua).
set -u
R=$(cd "$(dirname "$0")/.." && pwd); fail=0
bad() { echo "FAIL: $*"; fail=1; }
L=$R/config/hypr/scripts/mission-control
Q=$R/config/mission-control

bash -n "$L" || bad "scripts/mission-control doesn't parse"
[ -x "$L" ] || bad "scripts/mission-control isn't executable"
out=$("$L" --help 2>&1); [ $? -eq 2 ] && grep -q 'mission-control toggle' <<<"$out" || bad "usage text: $out"
# env's -u options must come before VAR=value (`env VAR=x -u FOO cmd` runs "-u" as the command)
grep -qE '^env -u [A-Z_]+ -u [A-Z_]+ "\$gpu" qs -n -p "\$dir"' "$L" || bad "launcher: expected env -u ... \"\$gpu\" qs -n -p \"\$dir\""
grep -vE '^\s*#' "$L" | grep -qE '(pgrep|pkill)( -[a-z]+)* -f' && bad "launcher: pgrep/pkill -f match their own caller; read /proc instead"
[ -f "$Q/gbm-shim/shim.c" ] || bad "config/mission-control/gbm-shim/shim.c is missing"
for f in shell.qml OverviewWindow.qml Spread.qml WindowThumb.qml DesktopCard.qml HotCorner.qml; do
    [ -f "$Q/$f" ] || bad "config/mission-control/$f is missing"
done

# names that must agree: the bind, the GlobalShortcut, the IPC target, the layer rules
grep -qF 'bind("SUPER + TAB", hl.dsp.global("yoake:mission-control"))' "$R/config/hypr/desk/binds.lua" || bad "binds.lua: Super+Tab isn't yoake:mission-control"
grep -qF 'appid: "yoake"' "$Q/shell.qml" && grep -qF 'name: "mission-control"' "$Q/shell.qml" || bad "shell.qml: GlobalShortcut isn't yoake:mission-control"
grep -qF 'target: "mission-control"' "$Q/shell.qml" || bad "shell.qml: no IPC target mission-control"
grep -qF 'ipc call mission-control refresh' "$R/config/hypr/desk/workspaces.lua" || bad "workspaces.lua: Super+K doesn't refresh Mission Control"
grep -qF 'tsukiyo-workspaces-unlinked' "$Q/shell.qml" || bad "shell.qml: not reading yoake's unlinked flag"
for ns in yoake-mission-control yoake-mission-control-corner; do
    grep -qF "namespace: \"$ns\"" "$Q"/*.qml || bad "no layer named $ns in config/mission-control"
    grep -qF "namespace = \"^$ns\$\"" "$R/config/hypr/desk/rules.lua" || bad "rules.lua: no layer rule for $ns"
done
grep -qF 'hl.exec_cmd(home .. "/.config/hypr/scripts/mission-control")' "$R/config/hypr/desk/execs.lua" || bad "execs.lua doesn't start Mission Control"
# colours reach QML only as hex (a role name draws black)
grep -qF '/^#[0-9a-fA-F]{6}$/' "$Q/shell.qml" || bad "shell.qml: colours aren't checked to be hex"

# workspaces.lua's reorder functions, under a stub hl
if command -v lua >/dev/null; then
    t=$(mktemp -d); out=$(HOME=$t lua "$R/tests/workspaces_test.lua" "$R" 2>&1) || bad "tests/workspaces_test.lua: $out"; rm -rf "$t"
else
    echo "skip: lua not installed"
fi
exit $fail
