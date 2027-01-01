#!/usr/bin/env bash
# yoake's checks: the Noctalia config validates with no warnings, every Lua file compiles, the install script parses,
# kigae.profile links only paths that exist here, plugins lint, and no personal details are committed.
set -u
R=$(cd "$(dirname "$0")/.." && pwd); fail=0
bad() { echo "FAIL: $*"; fail=1; }

# Noctalia's config: valid, and no unknown keys (kigae's check refuses warnings too)
if command -v noctalia >/dev/null; then
    out=$(noctalia config validate "$R/config/noctalia/config.toml" 2>&1) || bad "noctalia config validate: $out"
    printf '%s\n' "$out" | grep -q WARN && bad "noctalia config warnings: $out"
else
    echo "skip: noctalia not installed"
fi

# Hyprland's Lua: every file compiles (Hyprland runs it; luac only checks the syntax)
if command -v luac >/dev/null; then
    for f in "$R"/config/hypr/*.lua "$R"/config/hypr/desk/*.lua; do
        luac -p "$f" 2>/dev/null || bad "lua syntax: ${f#$R/}: $(luac -p "$f" 2>&1)"
    done
else
    echo "skip: luac not installed"
fi

for f in install.sh tools/luciole-build apps/lumen/scripts/lumen-install apps/lumen/scripts/lumen-dev; do
    bash -n "$R/$f" || bad "$f doesn't parse"
done

# The wallpaper sync (config/hypr/scripts/wallsync)
python3 -I "$R/tests/wallsync_test.py" 2>&1 | tail -1 | grep -q '^OK' || bad "tests/wallsync_test.py"

# palette-sync's Claude theme (Noctalia's palette over matugen's) and its template
python3 -I "$R/tests/palette_sync_test.py" 2>&1 | tail -1 | grep -q '^OK' || bad "tests/palette_sync_test.py"
python3 -I "$R/tests/zen_theme_test.py" 2>&1 | tail -1 | grep -q '^OK' || bad "tests/zen_theme_test.py"

# Hyprland never animates the wallpaper layers (its slide moved the whole wallpaper during a change: the "jump")
for ns in noctalia-wallpaper quickshell:wallfx 'skwd-paper.*' linux-wallpaperengine; do
    grep -qF "layer_rule({ match = { namespace = \"$ns\" }, no_anim = true })" "$R/config/hypr/desk/rules.lua" \
        || bad "config/hypr/desk/rules.lua: no no_anim layer rule for $ns"
done

# kigae.profile: every linked source exists in the repo
while read -r dst src; do
    [ -e "$R/$src" ] || bad "kigae.profile: $dst -> $src, but $src doesn't exist"
done < <(grep -E '^\.[^ ]+[[:space:]]+[^ ]+$' "$R/kigae.profile")

# Spotlight's search logic (config/noctalia/plugins/spotlight): plain Luau, no Noctalia needed
if command -v luau >/dev/null; then
    out=$("$R/tests/luau-run.sh" "$R/tests/spotlight_test.luau" 2>&1) || bad "tests/spotlight_test.luau: $out"
    # the Tankobon face's logic (tkpanel.luau), on tsukiyo's fixtures (tests/tankobon_fixtures.luau)
    out=$("$R/tests/luau-run.sh" "$R/tests/tankobon_face_test.luau" 2>&1) || bad "tests/tankobon_face_test.luau: $out"
    # Streamless in Spotlight (slpanel.luau): # rows, filters, formatting
    out=$("$R/tests/luau-run.sh" "$R/tests/streamless_test.luau" 2>&1) || bad "tests/streamless_test.luau: $out"
    # yoake/glass's bar shape (the blur layer under the bar)
    out=$("$R/tests/luau-run.sh" "$R/tests/glass_test.luau" 2>&1) || bad "tests/glass_test.luau: $out"
    # yoake/claude's pace mark (where even use of a window would be by now)
    out=$("$R/tests/luau-run.sh" "$R/tests/claude_test.luau" 2>&1) || bad "tests/claude_test.luau: $out"
    # timers: Spotlight's "timer 10m tea" parser and yoake/timers' list
    out=$("$R/tests/luau-run.sh" "$R/tests/timers_test.luau" 2>&1) || bad "tests/timers_test.luau: $out"
    # yoake/jobs' reading of the wallpaper job files (plugins/jobs/jobs.luau)
    out=$("$R/tests/luau-run.sh" "$R/tests/jobs_test.luau" 2>&1) || bad "tests/jobs_test.luau: $out"
else
    echo "skip: luau not installed"
fi

# Spotlight's desktop-keys.awk: BOM, CRLF, localised keys and action groups (needs only awk)
out=$(bash "$R/tests/spotlight_awk_test.sh" 2>&1) || bad "tests/spotlight_awk_test.sh: $out"

# Mission Control (config/mission-control): its launcher, keys and rules, and workspaces.lua's reorder functions
out=$(bash "$R/tests/mission_control_test.sh" 2>&1) || bad "tests/mission_control_test.sh: $out"

# The login screen that follows the desktop (config/greeter): greeter-select, desktop-marker and the session
out=$(bash "$R/tests/greeter_test.sh" 2>&1) || bad "tests/greeter_test.sh: $out"

# Plugins (Luau, config/noctalia/plugins), when there are any: no lint errors or warnings
P="$R/config/noctalia/plugins"
if [ -d "$P" ] && command -v noctalia >/dev/null; then
    out=$(noctalia plugins lint "$P" 2>&1) || bad "noctalia plugins lint config/noctalia/plugins"
    grep -q '0 errors, 0 warnings' <<<"$out" || bad "plugin lint: $(tail -1 <<<"$out")"
fi

# Undefined names in the plugins' Luau (a renamed helper, a typo): `noctalia plugins lint` doesn't catch them, luau-analyze does.
# Everything it says is a failure except the three kinds listed here:
#  - globals Noctalia's runtime provides to plugin scripts: noctalia, ui, layer, panel, barWidget, launcher, shortcut
#  - FunctionUnused for the callbacks Noctalia calls by name (onIpc, onFrameTick, onOpen, update, ...): nothing in the file calls them
#  - the one known false positive: files.luau's `#term` (a string) reads as "'#' on a table without an array part"
if command -v luau-analyze >/dev/null; then
    out=$(luau-analyze "$P"/*/*.luau 2>&1 \
          | grep -v -E "TypeError: Unknown global '(noctalia|ui|layer|panel|barWidget|launcher|shortcut)'" \
          | grep -v -E "FunctionUnused: Function '(onIpc|onFrameTick|onOpen|onQuery|onActivate|onClick|onRightClick|onKey|onSearchChange|onSearchSubmit|onCloseClicked|update)' is never used" \
          | grep -v -E "spotlight/files\.luau\([0-9]+,[0-9]+\): TableOperations: Using '#' on a table without an array part")
    [ -z "$out" ] || bad "luau-analyze on config/noctalia/plugins: $out"
else
    echo "skip: luau-analyze not installed"
fi

# Personal details: home paths, e-mail addresses, LAN addresses (shell/ and greeter/ are upstream Noctalia's and
# Noctalia Greeter's source and docs, whose examples have such paths: only yoake's own diff to them is checked)
if git -C "$R" grep -nIE '/home/[a-z0-9_-]{2,}/|@gmail\.|192\.168\.[0-9]+\.[0-9]+[^/0-9]' -- ':!tests/run.sh' ':!shell' ':!greeter'; then
    bad "personal details committed"
fi
for sub in shell greeter; do
    base=$(git -C "$R" log --format=%H -1 --grep="^git-subtree-dir: $sub\$" 2>/dev/null)
    if [ -n "$base" ] && git -C "$R" diff "$base" "HEAD:$sub" | grep -E '^\+' \
            | grep -nE '/home/[a-z0-9_-]{2,}/|@gmail\.|192\.168\.[0-9]+\.[0-9]+[^/0-9]'; then
        bad "personal details committed ($sub/)"
    fi
done

# yoake's own Noctalia: a stale build or shell isn't a failure (a branch can change shell/ before it's built), but say so
if [ -x "$HOME/.local/opt/noctalia-yoake/bin/noctalia" ]; then
    out=$("$R/tools/shell-build" --status 2>&1) || echo "note: $out" | sed '2,$s/^/note: /'
fi

[ $fail -eq 0 ] && echo "yoake: ok"
exit $fail
