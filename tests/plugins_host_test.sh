#!/usr/bin/env bash
# The plugin host (config/plugins-host): settings as designed, pins documented, launcher sane, and the patches still
# apply to the pinned plugins (when they're installed; tools/plugins-host-install fetches them).
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
H=$R/config/plugins-host
fail=0
bad() { echo "FAIL: $*"; fail=1; }

python3 -I - "$H/omarchy/shell.json" <<'PY' || fail=1
import json, sys
d = json.load(open(sys.argv[1]))
p = {e["id"]: e for e in d["plugins"]}
sm = p["renanmt.switch-magic"]["profiles"]
want = {"all": "ALT + TAB", "monitor": "ALT + SHIFT + TAB", "spaces": "ALT + SUPER + TAB", "workspace": ""}
for scope, key in want.items():
    if sm[scope]["shortcut"] != key:
        print(f"FAIL: switch-magic {scope} shortcut is {sm[scope]['shortcut']!r}, want {key!r}"); sys.exit(1)
views = {v["id"] for v in p["renanmt.switch-magic"]["customViews"]}
for scope, prof in sm.items():
    if prof["view"].startswith("custom-") and prof["view"] not in views:
        print(f"FAIL: switch-magic {scope} uses missing view {prof['view']}"); sys.exit(1)
for v in p["renanmt.switch-magic"]["customViews"]:
    if not 0 <= v["card"]["shadowOpacity"] <= 0.3:       # the plugin rejects the whole file otherwise
        print(f"FAIL: {v['name']}: shadowOpacity out of 0..0.3"); sys.exit(1)
if p["expose.window-overview"].get("hotCornerIgnoreFullscreen") is not True:
    print("FAIL: Exposé's hot corner must ignore fullscreen windows (games)"); sys.exit(1)
PY

# Every pin is named in the host's README
while IFS='|' read -r id url rev; do
  grep -q "${rev:0:7}" "$H/README.md" || bad "README.md doesn't name $id's pin ${rev:0:7}"
done < <("$R/tools/plugins-host-install" --pins)

bash -n "$R/config/hypr/scripts/plugins-host" || bad "scripts/plugins-host: syntax"
python3 -I -m py_compile "$H/patch-plugins.py" 2>/dev/null || bad "patch-plugins.py: syntax"
grep -q 'expose.window-overview:toggle' "$R/config/hypr/desk/binds.lua" || bad "binds.lua: no Super+Tab Exposé bind"
grep -q 'scripts/plugins-host' "$R/config/hypr/desk/execs.lua" || bad "execs.lua doesn't start the plugin host"

# The patches on the installed plugins (skipped when they aren't installed)
if [ -f "$H/omarchy/plugins/expose.window-overview/manifest.json" ]; then
  python3 -I "$H/patch-plugins.py" --check "$H/omarchy/plugins" >/dev/null 2>&1 \
    || bad "patch-plugins.py --check: a patch is missing (run tools/plugins-host-install)"
fi

[ $fail = 0 ] && echo OK
exit $fail
