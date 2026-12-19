#!/usr/bin/env bash
# The login screen that follows the desktop (config/greeter, tools/greeter-setup): which greeter greeter-select
# starts and its fallbacks, what desktop-marker records, and the session noctalia-greeter starts, run the way greetd
# runs them (argv joined with spaces into sh -c). Nothing real is touched: stubs in a temp dir.
set -uo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
G=$R/config/greeter
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
PASS=0 FAIL=0
check() { if eval "$1"; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: $2"; fi; }
stub() {  # stub NAME EXIT
    printf '#!/bin/sh\necho %s >> "%s/ran"\nexit %s\n' "$1" "$T" "$2" > "$T/bin/$1"; chmod +x "$T/bin/$1"
}
fresh() { rm -rf "$T/bin" "$T/ran" "$T/home"; mkdir -p "$T/bin" "$T/home/.local/bin"; }
ran() { tr '\n' ' ' 2>/dev/null < "$T/ran" | sed 's/ $//'; }
select_() {  # select_ <desktop file content or "none">
    rm -f "$T/desktop"; [ "$1" = none ] || printf '%s\n' "$1" > "$T/desktop"
    PATH="$T/bin:$PATH" YOAKE_GREETER_DESKTOP="$T/desktop" YOAKE_GREETER_NOCTALIA="$T/bin/noctalia" \
        YOAKE_GREETER_YOAKE="$T/bin/yoake" \
        YOAKE_GREETER_CAELESTIA="$T/bin/caelestia" sh -c "exec $G/greeter-select" 2>/dev/null
}

# --- greeter-select ---
fresh; stub yoake 0; stub noctalia 0; stub caelestia 0; stub agreety 0
select_ yoake;  check '[ "$(ran)" = yoake ]' "after yoake: yoake's build of Noctalia's greeter"
fresh; printf '#!/bin/sh\necho "$NOCTALIA_GREETER_LOCKSCREEN_LAYOUT $NOCTALIA_GREETER_CLOCK_FONT" >> "%s/ran"\n' "$T" > "$T/bin/yoake"
chmod +x "$T/bin/yoake"
select_ yoake;  check '[ "$(ran)" = "1 JetBrainsMono NF ExtraBold" ]' "yoake's build gets the lock-screen layout"
fresh; stub yoake 1; stub noctalia 0; stub caelestia 0
select_ yoake;  check '[ "$(ran)" = "yoake noctalia" ]' "yoake's build fails: the packaged greeter"
fresh; stub noctalia 0; stub caelestia 0; stub agreety 0
select_ yoake;  check '[ "$(ran)" = noctalia ]' "yoake's build not installed: the packaged greeter"
fresh; stub yoake 0; stub noctalia 0; stub caelestia 0
select_ other;  check '[ "$(ran)" = caelestia ]' "after another desktop: never yoake's build"
fresh; stub noctalia 0; stub caelestia 0
select_ other;  check '[ "$(ran)" = caelestia ]' "after another desktop: the Caelestia greeter"
fresh; stub noctalia 0; stub caelestia 0
select_ none;   check '[ "$(ran)" = caelestia ]' "nothing recorded yet: the Caelestia greeter"
fresh; stub noctalia 1; stub caelestia 0
select_ yoake;  check '[ "$(ran)" = "noctalia caelestia" ]' "Noctalia's greeter fails: the Caelestia greeter"
fresh; stub caelestia 0
select_ yoake;  check '[ "$(ran)" = caelestia ]' "noctalia-greeter not installed: the Caelestia greeter"
fresh; stub agreety 0
select_ other;  check '[ "$(ran)" = agreety ]' "no Caelestia greeter either: a text login"

# --- desktop-marker: yoake when ~/.config/noctalia links into this checkout ---
fresh; mkdir -p "$T/home/.config"
marker() { HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" YOAKE_GREETER_DESKTOP="$T/desktop" "$G/desktop-marker"; }
rm -f "$T/desktop"
ln -sfn "$R/config/noctalia" "$T/home/.config/noctalia"; marker
check '[ "$(cat "$T/desktop")" = yoake ]' "yoake's links: records yoake"
rm "$T/home/.config/noctalia"; mkdir "$T/home/.config/noctalia"; marker
check '[ "$(cat "$T/desktop")" = other ]' "a noctalia folder of its own: records other"
rmdir "$T/home/.config/noctalia"; marker
check '[ "$(cat "$T/desktop")" = other ]' "no noctalia config: records other"
check '[ ! -e "$T/desktop.tmp" ]' "no temp file left"

# --- session: kigae's loop, else plain Hyprland ---
session() { HOME="$T/home" PATH="$T/bin:$PATH" XDG_STATE_HOME="$T/home/.local/state" sh -c "exec $G/session"; }
fresh; stub start-hyprland 0
printf '#!/bin/sh\necho kigae-session >> "%s/ran"\n' "$T" > "$T/home/.local/bin/kigae-session"; chmod +x "$T/home/.local/bin/kigae-session"
session; check '[ "$(ran)" = kigae-session ]' "runs kigae's session loop"
fresh; stub start-hyprland 0
session; check '[ "$(ran)" = start-hyprland ]' "no session loop: plain Hyprland"
fresh; stub start-hyprland 0
printf '#!/bin/sh\necho kigae-session >> "%s/ran"\nexit 1\n' "$T" > "$T/home/.local/bin/kigae-session"; chmod +x "$T/home/.local/bin/kigae-session"
session; check '[ "$(ran)" = "kigae-session start-hyprland" ]' "the loop fails at once: plain Hyprland"
check 'grep -q "failed at once" "$T/home/.local/state/hyprswap/session.log"' "the fallback is logged"

# --- the desktop entry names the installed session, one word ---
check 'grep -qx "Exec=/etc/greetd/yoake-session" "$G/yoake-kigae.desktop"' "the desktop entry runs /etc/greetd/yoake-session"
check 'grep -qx "default = \"Hyprland (kigae)\"" "$G/greeter.toml" && grep -qx "Name=Hyprland (kigae)" "$G/yoake-kigae.desktop"' \
    "greeter.toml's default session is the entry's name"
for f in "$G/greeter-select" "$G/session" "$G/desktop-marker" "$R/tools/greeter-setup" "$R/tools/greeter-build"; do
    check 'bash -n "$f"' "${f#$R/} parses"
done

echo "greeter: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
