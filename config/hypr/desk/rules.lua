-- Window, workspace and layer rules: tsukiyo's (Caelestia's rules.lua and hypr-user.lua's look rules) without the
-- Caelestia/Quickshell layers, plus Noctalia's.

---- Noctalia ----
-- Its surfaces animate themselves; Hyprland's layer slide would play on top
hl.layer_rule({ match = { namespace = "^noctalia-(bar-.+|notification|dock|panel|attached-panel|osd|window-switcher)$" }, no_anim = true })
-- One blur source for the bar and its panels (no seam where a panel meets the bar). Hyprland blurs each surface on
-- its own from what is already on screen, and the panel is drawn after the bar on the same Top layer, so without
-- xray its blur pulled the bar's tint down into a dark band at the panel's top edge (measured over white: bar 161,
-- panel top 131 fading back over ~27px; the band grew with blur size: ~10px at size 2, ~50px at 12). With xray both
-- read the same cached wallpaper blur and the colours match exactly (161/161). The cost: this glass shows the
-- wallpaper, not the windows under a panel. Noctalia's shadows were ruled out (toggling them changed nothing).
hl.layer_rule({ match = { namespace = "^noctalia-(bar-.+|panel|attached-panel)$" }, xray = true })
-- The wallpaper layers too (tsukiyo's fix for the same "jump"): Hyprland's layer slide moved the whole wallpaper during
-- a change. wallfx's outline animates itself; a closing video player / scene renderer slid out over the transition
-- (a ghost of the old picture); and Noctalia's own wallpaper must never slide in.
hl.layer_rule({ match = { namespace = "noctalia-wallpaper" }, no_anim = true })
hl.layer_rule({ match = { namespace = "quickshell:wallfx" }, no_anim = true })
hl.layer_rule({ match = { namespace = "skwd-paper.*" }, no_anim = true })
hl.layer_rule({ match = { namespace = "linux-wallpaperengine" }, no_anim = true })
-- Its settings window floats
hl.window_rule({ match = { class = "^dev\\.noctalia\\.Noctalia$" }, float = true })
-- kigae's "Switching to ..." overlay: glass over the wallpaper
hl.layer_rule({ match = { namespace = "kigae-switch" }, blur = true, animation = "fade" })
-- Spotlight (yoake/spotlight): glass under the card, the same Hyprland blur the bar gets (Noctalia asks for the bar's
-- through ext-background-effect; a plugin layer can't, so it's this rule). One layer holds the 30% dim and the card
-- (the bar's surface colour at the bar's opacity, 0.40); blur skips pixels at 0.32 alpha or less, just above the dim,
-- so the dimmed screen stays sharp and the transparent strip over the bar adds nothing. Keep the bar's
-- background_opacity above 0.32 or the card loses its blur. No Hyprland animation: Spotlight unfolds itself
-- (layer.luau), and Hyprland's slid the whole layer down from above on top of that.
hl.layer_rule({ match = { namespace = "^noctalia-plugin:yoake/spotlight:search$" }, blur = true, ignore_alpha = 0.32,
                no_anim = true })
-- Spotlight's glass layer (glass.luau): the card's shape again under it as a dark tint, blurred too, so the card reads
-- like the bar (dark glass) over lit windows. ignore_alpha 0.01: blur the card's shape only.
hl.layer_rule({ match = { namespace = "^noctalia-plugin:yoake/spotlight:glass$" }, blur = true, ignore_alpha = 0.01,
                no_anim = true })

---- Look ----
-- Glass on every window except fullscreen ones; kitty draws its own, and media stays solid
hl.window_rule({ match = { fullscreen = false }, opacity = "0.92 override" })
hl.window_rule({ match = { class = "kitty" }, opacity = "1.0 override" })
hl.window_rule({ match = { class = "^tankobon$" }, opacity = "1.0 override" })
hl.window_rule({ match = { title = "Picture(-| )in(-| )[Pp]icture" }, opacity = "1.0 override" })
local brave_media_sites = { "YouTube", "Twitch", "Netflix", "Crunchyroll", "Disney\\+", "Prime Video", "MyAnimeList(\\.net)?",
                            "AniList", "pixiv", "Pinterest", "Reddit", "Imgur[^-]*" }
local brave_media_title = "^(\\(\\d+\\) )?(.+ - )?(" .. table.concat(brave_media_sites, "|") .. ")( - .+)? - Brave$"
                          .. "|^.+ / X - Brave$"
hl.window_rule({ match = { class = "^(brave-browser)$", title = brave_media_title }, opacity = "1.0 override" })

---- Placement ----
hl.window_rule({ match = { float = true, xwayland = false }, center = true })
hl.window_rule({
    match             = { title = "Picture(-| )in(-| )[Pp]icture" },
    move              = "(monitor_w*0.98-window_w) (monitor_h*0.97-window_h)",
    pin               = true,
    float             = true,
    keep_aspect_ratio = true,
})
-- dialogs and small tools float
for _, class in ipairs({ "guifetch", "yad|zenity", "wev", "org.gnome.FileRoller|file-roller", "blueman-manager",
                         "feh|imv|swappy", "nwg-look", "system-config-printer" }) do
    hl.window_rule({ match = { class = class }, float = true })
end
for _, title in ipairs({ "File (Operation|Upload)( Progress)?", ".* Properties", 'Rename ".*"' }) do
    hl.window_rule({ match = { title = title }, float = true })
end
-- file dialogs and the audio mixer: floating, 60% x 70%, centred
for _, title in ipairs({ "(Select|Open)( a)? (File|Folder)(s)?", "Save As" }) do
    hl.window_rule({ match = { title = title }, float = true, size = "(monitor_w*0.6) (monitor_h*0.7)", center = true })
end
hl.window_rule({ match = { class = "org.pulseaudio.pavucontrol|com.saivert.pwvucontrol" }, float = true,
                 size = "(monitor_w*0.6) (monitor_h*0.7)", center = true })
hl.window_rule({ match = { class = "org.gnome.Settings" }, float = true, size = "(monitor_w*0.7) (monitor_h*0.8)", center = true })
-- games: solid, tearing allowed, no idle
hl.window_rule({ match = { class = "steam_app_[0-9]+|steam_app_default|gamescope" }, opaque = true, immediate = true,
                 idle_inhibit = "always" })
hl.window_rule({ match = { class = "steam", title = "Friends List" }, float = true })
-- Xwayland popups: plain
hl.window_rule({ match = { xwayland = true, title = "win[0-9]+" }, no_dim = true, no_shadow = true, no_blur = true,
                 opaque = true, rounding = 10 })

---- Special workspaces ----
hl.window_rule({ match = { class = "btop|sysmon" }, workspace = "special:sysmon" })
hl.window_rule({ match = { class = "^([Ss]potify|spotifast|feishin|Supersonic|Plexamp|Cider)$" }, workspace = "special:music" })
hl.window_rule({ match = { initial_title = "Spotify|Spotify Free" }, workspace = "special:music" })
hl.window_rule({ match = { class = "discord|equibop|vesktop|whatsapp" }, workspace = "special:communication" })

---- Workspaces ----
hl.workspace_rule({ workspace = "w[tv1]s[false]", gaps_out = 20 })
hl.workspace_rule({ workspace = "f[1]s[false]", gaps_out = 20 })

---- Other layers ----
hl.layer_rule({ match = { namespace = "hyprpicker" }, animation = "fade" })
hl.layer_rule({ match = { namespace = "selection" }, animation = "fade" })
