-- Environment for everything this Hyprland starts (as on tsukiyo, minus Caelestia's own variables)
hl.env("QT_QPA_PLATFORMTHEME", "qtengine")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
hl.env("QT_AUTO_SCREEN_SCALE_FACTOR", "1")
hl.env("XCURSOR_THEME", "WhiteSur-cursors")
hl.env("XCURSOR_SIZE", "24")

hl.env("GDK_BACKEND", "wayland,x11")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("SDL_VIDEODRIVER", "wayland,x11,windows")
hl.env("CLUTTER_BACKEND", "wayland")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")

hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("XDG_SESSION_DESKTOP", "Hyprland")

hl.env("_JAVA_AWT_WM_NONREPARENTING", "1")

-- yoake's own commands come first (noctalia/bin: btop and cava with yoake's configs and colours, noctalia preferring yoake's
-- patched build when installed), for this Hyprland only
local yoake_bin = os.getenv("HOME") .. "/.config/noctalia/bin"
local path = os.getenv("PATH") or "/usr/local/bin:/usr/bin"
if not (":" .. path .. ":"):find(":" .. yoake_bin .. ":", 1, true) then   -- a config reload doesn't add it twice
    hl.env("PATH", yoake_bin .. ":" .. path)
end

-- tsukiyo's termfx clock (Super+Alt+A) paints itself with this scheme's primary instead of Caelestia's, and repaints
-- when Noctalia rewrites it (yoake_skwd template). An environment variable, not a noctalia/bin wrapper: termfx lives
-- in ~/.local/bin, which the login shell puts ahead of noctalia/bin on kitty's PATH.
hl.env("TERMFX_SCHEME", (os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")) .. "/yoake/skwd-colors.json")

-- kitty's shared kitty.conf includes ${CAELESTIA_KITTY}: this desktop's snippet (new kitties tile, see the file)
hl.env("CAELESTIA_KITTY", os.getenv("HOME") .. "/.config/noctalia/kitty.conf")

-- Fonts picked in Spotlight → Fonts (config/hypr/scripts/yoake-font) for apps started from now on: this desktop's own
-- fontconfig file reads the pick, then the usual config. ~/.config/fontconfig is shared with tsukiyo, so the pick
-- can't go there. Only set when the file is there: a FONTCONFIG_FILE that doesn't exist would leave apps no fonts.
local yoake_fc = os.getenv("HOME") .. "/.config/noctalia/fontconfig.conf"
local fc_file = io.open(yoake_fc, "r")
if fc_file then
    fc_file:close()
    hl.env("FONTCONFIG_FILE", yoake_fc)
end
