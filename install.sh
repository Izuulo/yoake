#!/usr/bin/env bash
# yoake installer. Never deletes anything; safe to re-run.
#   ./install.sh --dry-run   say what would happen, change nothing
#   ./install.sh             set up local.lua, add yoake as a kigae profile (or, without kigae, link the configs), and
#                            copy config/home's files (cursor theme, ...) to where your home folder has none
#   ./install.sh --links     link ~/.config/hypr and ~/.config/noctalia even if kigae is installed
# With kigae the configs are only linked when you switch to the profile (kigae switch yoake), so your current
# desktop stays as it is. Without kigae, whatever is at those paths is moved to ~/.local/state/yoake/backup/<date>/.
set -euo pipefail
R=$(cd "$(dirname "$0")" && pwd)
dry=0 links=0
for a in "$@"; do
    case $a in
        --dry-run) dry=1 ;;
        --links) links=1 ;;
        -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $a (see --help)" >&2; exit 2 ;;
    esac
done
run() { if [ $dry -eq 1 ]; then printf '  would run: %s\n' "$*"; else "$@"; fi; }
say() { printf '%s\n' "$*"; }

# 1. This machine's monitors
if [ -e "$R/config/hypr/local.lua" ]; then
    say "monitors: config/hypr/local.lua already exists, left alone"
else
    say "monitors: config/hypr/local.lua from local.example.lua (put this machine's monitors there)"
    run cp "$R/config/hypr/local.example.lua" "$R/config/hypr/local.lua"
fi

# 2. The configs
link() {   # link <path under $HOME> <source in the repo>
    local dst=$HOME/$1 src=$R/$2
    if [ "$(readlink -- "$dst" 2>/dev/null)" = "$src" ]; then say "link: ~/$1 already points here"; return; fi
    if [ -e "$dst" ] || [ -L "$dst" ]; then
        local bk=$HOME/.local/state/yoake/backup/$(date +%Y%m%d-%H%M%S)
        say "link: ~/$1 exists, moving it to ${bk/#$HOME/\~}/"
        run mkdir -p "$bk"
        run mv -- "$dst" "$bk/"
    fi
    say "link: ~/$1 -> ${src/#$HOME/\~}"
    run mkdir -p "$(dirname -- "$dst")"
    run ln -s -- "$src" "$dst"
}
if command -v kigae >/dev/null && [ $links -eq 0 ]; then
    if kigae list --names 2>/dev/null | grep -qx yoake; then
        say "kigae: a profile named yoake exists already ($(kigae which yoake | cut -f1)); re-adding it from here"
    fi
    run kigae add "$R" --as yoake
    say "kigae: next, kigae check yoake && kigae plan yoake, then kigae switch yoake"
else
    # Exactly the pairs kigae.profile lists
    while read -r dst src; do link "$dst" "$src"; done < <(grep -E '^\.[^ ]+[[:space:]]+[^ ]+$' "$R/kigae.profile")
    say "Log out and back in (or start Hyprland) to use it."
fi

# 3. Files the desktop uses from your home folder (config/home mirrors ~), copied where nothing is there yet
for p in .icons/WhiteSur-cursors .icons/default .Xresources .config/systemsettingsrc \
        .local/share/color-schemes/KittyGlass.colors .local/share/applications/nvim.desktop \
        .local/share/dbus-1/services/org.freedesktop.FileManager1.service; do
    if [ -e "$HOME/$p" ] || [ -L "$HOME/$p" ]; then say "home: ~/$p exists, left alone"; continue; fi
    say "home: ~/$p from config/home"
    run mkdir -p "$(dirname -- "$HOME/$p")"
    run cp -a -- "$R/config/home/$p" "$HOME/$p"
done

# 4. What's still missing
need=(hyprland noctalia)
want=(kitty polkit-kde-agent kwallet-pam pwvucontrol btop cava playerctl)
missing=() optional=()
for p in "${need[@]}"; do pacman -Qq "$p" >/dev/null 2>&1 || missing+=("$p"); done
for p in "${want[@]}"; do pacman -Qq "$p" >/dev/null 2>&1 || optional+=("$p"); done
[ ${#missing[@]} -eq 0 ] || say "missing (needed): paru -S --needed ${missing[*]}"
[ ${#optional[@]} -eq 0 ] || say "missing (used by the keys and look): ${optional[*]}"
[ ${#missing[@]} -eq 0 ] && [ ${#optional[@]} -eq 0 ] && say "packages: all there"
command -v luciole >/dev/null || say "missing (Super+E, file picker): Luciole, build it with tools/luciole-build"
command -v lumen >/dev/null || say "missing (Spotlight's ?): Lumen, build it with apps/lumen/scripts/lumen-install"
for r in "$R"/config/udev/*.rules; do
    [ -e "/etc/udev/rules.d/${r##*/}" ] || say "udev (only with that keyboard): sudo install -m644 ${r/#$HOME/\~} /etc/udev/rules.d/"
done
exit 0
