# kigae profile for yoake: Hyprland with the Noctalia shell (yoake's build from shell/, else the noctalia package),
# laid over your own setup.
# Add it with: kigae add ~/yoake   (the profile is named after the folder: yoake)
name=yoake
# Hyprland's config starts noctalia (desk/execs.lua)
requires=Hyprland noctalia
# Noctalia's bar (one layer per monitor, noctalia-bar-<bar name>) shows the desktop is up
ready=^noctalia-bar-
# Noctalia exits with its Wayland display, so nothing outlives Hyprland: no stop= lines.
# Noctalia's own config must be valid, warnings (unknown keys) included
check=out=$(noctalia config validate config/noctalia/config.toml 2>&1); rc=$?; echo "$out"; [ "$rc" -eq 0 ] && ! printf '%s\n' "$out" | grep -q WARN
# <path under your home>   <source>
.config/noctalia   config/noctalia
.config/hypr       config/hypr
