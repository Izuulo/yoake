-- Window, workspace and layer rules: tsukiyo's (Caelestia's rules.lua and hypr-user.lua's look rules) without the
-- Caelestia/Quickshell layers, plus Noctalia's.

---- Noctalia ----
-- Its surfaces animate themselves; Hyprland's layer slide would play on top
hl.layer_rule({ match = { namespace = "^noctalia-(bar-.+|notification|dock|panel|attached-panel|osd|window-switcher)$" }, no_anim = true })
-- One blur for the bar, its panels and Spotlight, with the windows in it and no seam where they meet. Hyprland blurs
-- each surface on its own from what is already on screen, so a glass surface drawn after another blurs that one's
-- tint: a panel drawn after the bar got a dark band along its top edge (over white: bar 161, panel top 131, the band
-- as wide as the blur). So the blur comes first, untinted, and the tints after it:
--   order 2: yoake/glass's bar layer, the bar's exact shape at alpha 1/255, blurred (rule below)
--   order 1: Noctalia's panels and Spotlight: their blur sees the bar's area blurred but untinted
--   order 0: the bar itself, compositor_blur off (config.toml), its tint over the glass layer's blur
-- (A higher order is drawn earlier, under the others on the same layer.) xray would also hide the band, but it blurs
-- only the wallpaper: windows don't show through the glass.
hl.layer_rule({ match = { namespace = "^noctalia-plugin:yoake/glass:bar$" }, blur = true, ignore_alpha = 0.002,
                no_anim = true, order = 2 })
hl.layer_rule({ match = { namespace = "^noctalia-(panel|attached-panel)$" }, order = 1 })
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
-- Spotlight (yoake/spotlight): glass under the card (Noctalia asks for the bar's and panels' blur through
-- ext-background-effect; a plugin layer can't, so it's this rule). On the top layer at order 1 like the panels (see
-- above), so its blur sees the bar's area untinted. One layer holds the dim (glass like a kitty window's: a neutral
-- grey, at 0.35) and the card (the bar's surface colour at the bar's opacity, 0.40); both are blurred, the dim like a
-- kitty window. Blur skips pixels at 0.05 alpha or less: the transparent strip over the bar adds nothing, and the blur
-- comes in just after the dim starts to unfold. How strong the blur is: Spotlight Settings → Background blur
-- (spotlight/blur.sh softens Hyprland's global blur while Spotlight is open). No Hyprland animation: Spotlight unfolds
-- itself (layer.luau), and Hyprland's slid the whole layer down from above on top of that.
hl.layer_rule({ match = { namespace = "^noctalia-plugin:yoake/spotlight:search$" }, blur = true, ignore_alpha = 0.05,
                no_anim = true, order = 1 })
-- Mission Control (config/mission-control, Super+Tab): the monitor's wallpaper (dimmed) over the windows, a drawer of
-- desktops out of the bar, the windows spread over it. At order 3, drawn before yoake/glass (order 2): the glass under
-- the bar then blurs this backdrop, which the drawer frosts the same way, so bar and drawer read as one glass. No
-- Hyprland blur (the backdrop is opaque) and no Hyprland animation (it moves itself). The corner is a 3 px square.
hl.layer_rule({ match = { namespace = "^yoake-mission-control$" }, no_anim = true, order = 3 })
hl.layer_rule({ match = { namespace = "^yoake-mission-control-corner$" }, no_anim = true })

---- Look ----
-- Glass on every window except fullscreen ones; kitty draws its own, and media stays solid
hl.window_rule({ match = { fullscreen = false }, opacity = "0.92 override" })
hl.window_rule({ match = { class = "kitty" }, opacity = "1.0 override" })
hl.window_rule({ match = { class = "^tankobon$" }, opacity = "1.0 override" })
hl.window_rule({ match = { class = "^streamless$" }, opacity = "1.0 override" })  -- draws its own glass; video stays solid
hl.window_rule({ match = { class = "^io\\.github\\.izuulo\\.Loomoth$" }, opacity = "1.0 override" })  -- draws its own glass
-- Sober (Roblox): the launcher and the games it runs are all its own window
hl.window_rule({ match = { class = "^org\\.vinegarhq\\.Sober$" }, opacity = "1.0 override" })
-- Minecraft (Prism Launcher's instances): com.mojang.minecraft on new versions, Minecraft* on old ones. It leaves alpha
-- below 1 in its own frame (glass, water, sky), so opacity alone still shows the wallpaper: ignore its alpha too
hl.window_rule({ match = { class = "^(com\\.mojang\\.minecraft|[Mm]inecraft.*)$" }, opacity = "1.0 override", force_rgbx = true })
hl.window_rule({ match = { title = "Picture(-| )in(-| )[Pp]icture" }, opacity = "1.0 override" })
-- video and image sites in the browser: Brave titles a window "<page> - Brave", Zen "<page> — Zen Browser" or just
-- "<page>", so the browser's own suffix is a parameter
local media_sites = { "YouTube", "Twitch", "Netflix", "Crunchyroll", "Disney\\+", "Prime Video", "MyAnimeList(\\.net)?",
                      "AniList", "pixiv", "Pinterest", "Reddit", "Imgur[^-]*" }
local function media_title(suffix)
  return "^(\\(\\d+\\) )?(.+ - )?(" .. table.concat(media_sites, "|") .. ")( - .+)?" .. suffix .. "$"
         .. "|^.+ / X" .. suffix .. "$"
end
hl.window_rule({ match = { class = "^(brave-browser)$", title = media_title(" - Brave") }, opacity = "1.0 override" })
hl.window_rule({ match = { class = "^zen$", title = media_title("( — Zen Browser)?") }, opacity = "1.0 override" })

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
