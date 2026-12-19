-- Startup. Noctalia is the whole shell here: bar, launcher, notifications, OSD, clipboard history, lock screen,
-- wallpaper. Nothing of Caelestia starts (no caelestia shell, no qs, no wl-paste/cliphist: Noctalia keeps its own
-- clipboard history). gnome-keyring is never started: saved logins stay on KWallet.
local home = os.getenv("HOME")

hl.on("hyprland.start", function()
    -- KWallet unlocks with the login password, and KDE's polkit agent asks for admin rights (as on tsukiyo)
    hl.exec_cmd("/usr/lib/pam_kwallet_init")
    hl.exec_cmd("/usr/lib/polkit-kde-authentication-agent-1")

    hl.exec_cmd("hyprctl setcursor WhiteSur-cursors 24")

    -- Noctalia's encrypted storage reads its key from a file (config.toml: [storage] key_source = "file"), and
    -- doesn't create it: make one (32 random bytes as 64 lowercase hex characters, mode 600) the first time.
    local key = home .. "/.local/state/noctalia/storage.key"
    hl.exec_cmd("sh -c '[ -s \"$1\" ] || { umask 077; mkdir -p \"${1%/*}\" && od -An -tx1 -N32 /dev/urandom "
        .. "| tr -d \" \\n\" > \"$1.tmp\" && mv -f \"$1.tmp\" \"$1\"; }; exec noctalia' sh '" .. key .. "'")

    -- Wallpapers: Noctalia draws pictures, skwd-daemon plays videos and Workshop scenes over their still; wallsync
    -- keeps the two in step and builds the folder Noctalia's picker shows (scripts/wallsync). It exits by itself
    -- when Noctalia stops being this session's shell.
    hl.exec_cmd(home .. "/.config/hypr/scripts/wallsync")

    -- skwd's full picker (Super+Alt+X) takes Noctalia's colours (config.toml: [theme.templates.user.yoake_skwd])
    -- while this Hyprland runs: the marker sits in this instance's runtime folder, which a tsukiyo session (another
    -- Hyprland instance) never sees, so tsukiyo's picker keeps Caelestia's colours.
    hl.exec_cmd("sh -c 'printf %s \"$1\" > \"$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/skwd-colors\"' sh '"
        .. home .. "/.local/state/yoake/skwd-colors.json'")
    -- ... and, with its "Noctalia favourites" setting on, Noctalia's favourites (scripts/wallsync favourites)
    hl.exec_cmd("sh -c 'printf %s \"$1\" > \"$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/skwd-favourites\"' sh '"
        .. home .. "/.config/hypr/scripts/wallsync'")
    -- ... and the turned-over card's Widen button: a portrait picture widened for the landscape screens by FLUX
    -- Outpainting (scripts/wallsync widen, scripts/widen)
    hl.exec_cmd("sh -c 'printf %s \"$1\" > \"$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/skwd-widen\"' sh '"
        .. home .. "/.config/hypr/scripts/wallsync'")

    -- Mission Control (Super+Tab, the top-left hot corner): a Quickshell daemon with live window previews. It leaves
    -- with Noctalia, like wallsync (scripts/mission-control)
    hl.exec_cmd(home .. "/.config/hypr/scripts/mission-control")

    -- kigae's "Switching to ..." overlay right after a switch, until Noctalia's bar is up (does nothing otherwise)
    hl.exec_cmd("command -v kigae >/dev/null && kigae splash in")
end)
