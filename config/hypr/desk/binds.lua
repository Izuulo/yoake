-- My keys (tsukiyo's hypr/shared/binds-shared.lua and the Caelestia keys hypr-vars.lua kept), with every
-- Caelestia/Quickshell action replaced by Noctalia's (`noctalia msg ...`). Same key, same job where Noctalia has one.
local ws    = require("desk.workspaces")
local exec  = hl.dsp.exec_cmd
local nmsg  = function(args) return exec("noctalia msg " .. args) end
local locked, rep, locked_rep = { locked = true }, { repeating = true }, { locked = true, repeating = true }
local function bind(keys, action, flags) hl.bind(keys, action, flags) end

local terminal = "kitty"
local browser  = "brave --password-store=kwallet6"
local editor   = "zeditor"
local files    = "luciole"
local SIDE     = ws.side

-- ## Shell (Noctalia)
-- Spotlight over a fullscreen window (KDE's Super): the bar and Spotlight are on the top layer, which a fullscreen window
-- hides. The window is left as it is (resizing it made a YouTube video in Brave flash black): instead the bar and its
-- glass are lifted over it. Hyprland decides on each map and each layer change whether a top layer may draw over a
-- fullscreen window (layers:allow_new_top_layers_over_existing_fullscreen), so a trip to the overlay layer and back
-- lifts them with that on; Spotlight is shown afresh each time, so it's over the window anyway. Once Spotlight leaves
-- its submap the same trip with it off puts the bar back under the window (the bar is still showing until then, so the
-- overlay step can't flash it).
local FS_FULLSCREEN = 2   -- Hyprland's internal mode for a real fullscreen (1 is maximised)
local function over_fullscreen(on)
    hl.config({ layers = { allow_new_top_layers_over_existing_fullscreen = on } })
end
local function relayer(mon)   -- the bar (yoake's is "default") and its glass (desk/rules.lua) through overlay and back
    return "noctalia msg bar-layer-set overlay default " .. mon .. "; noctalia msg bar-layer-set top default " .. mon
        .. "; noctalia msg plugin yoake/glass:svc all relayer"
end
local lifted = nil   -- { mon, seen }: the monitor whose bar Spotlight lifted over a fullscreen window
local function spotlight()
    if lifted and not lifted.seen then lifted = nil end   -- the last open never reached Spotlight (Noctalia down)
    over_fullscreen(true)
    local open = "noctalia msg plugin yoake/spotlight:svc all open"
    local w = hl.get_active_window()
    if not lifted and w and w.fullscreen == FS_FULLSCREEN and w.monitor then
        lifted = { mon = w.monitor.name, seen = false }
        open = relayer(lifted.mon) .. "; " .. open
    end
    hl.dispatch(exec(open))
end
hl.on("keybinds.submap", function(name)
    if not lifted then return end
    if name:match("^spotlight") then lifted.seen = true return end
    if not lifted.seen then return end   -- Spotlight never got as far as its submap: nothing to put back yet
    local mon = lifted.mon
    lifted = nil
    -- off until Noctalia has made the layer changes, then on again for the next Spotlight
    over_fullscreen(false)
    hl.dispatch(exec(relayer(mon) .. "; sleep 0.3; hyprctl eval "
        .. "'hl.config({ layers = { allow_new_top_layers_over_existing_fullscreen = true } })'"))
end)
bind("SUPER + SUPER_L", spotlight, { release = true })   -- tap Super: Spotlight
bind("SUPER + Space", spotlight)   -- Spotlight (search apps, windows, actions, …)
bind("SUPER + Period", nmsg("panel-toggle launcher /emo"))   -- emoji picker
bind("SUPER + Slash", nmsg("panel-toggle launcher /keys"))   -- this list of keys (type to filter)
bind("SUPER + V", nmsg("panel-toggle clipboard"))   -- clipboard history
bind("SUPER + ALT + N", nmsg("panel-toggle control-center"))   -- control centre (notifications, quick settings)
bind("SUPER + ALT + Comma", nmsg("settings-toggle"))   -- Noctalia's settings
bind("ALT + X", nmsg("panel-toggle wallpaper"))   -- wallpaper picker (Noctalia's: pictures, videos, Workshop)
bind("SUPER + ALT + X", exec("skwd wall toggle"))   -- skwd's full picker (views, Wallhaven and Workshop downloads)
bind("SUPER + SHIFT + T", nmsg("theme-mode-toggle"))   -- dark <-> light
bind("CTRL + ALT + C", nmsg("notification-clear-active"), locked)   -- dismiss notifications
bind("CTRL + ALT + Delete", nmsg("panel-toggle session"))   -- session menu (lock, log out, reboot, shut down)
bind("SUPER + L", nmsg("session lock"))   -- lock (Noctalia's lock screen)
bind("SUPER + SHIFT + L", nmsg("session lock-and-suspend"), locked)   -- lock and sleep
-- (leaves Spotlight's submap first: a Noctalia that dies while Spotlight is open can't send it back)
local restart_shell = exec("hyprctl dispatch 'hl.dsp.submap(\"reset\")'; pkill -x noctalia; sleep 0.5; noctalia")
bind("CTRL + SUPER + ALT + R", restart_shell, { release = true })   -- restart the shell
bind("CTRL + SHIFT + ALT + Delete", hl.dsp.exit())   -- leave Hyprland right away (if the shell is gone)
bind("SUPER + CTRL + ALT + T", exec("kigae switch tsukiyo"))   -- back to the tsukiyo desktop (kigae)
-- Spotlight (yoake/spotlight, open: `noctalia msg plugin yoake/spotlight:svc all open`) enters this submap while it's
-- open: its layer gets no keys of its own, so these send them. Every close also leaves the submap here, so the keyboard
-- is never stuck in it if Noctalia is down.
local spot = function(ev) return "noctalia msg plugin yoake/spotlight:search all " .. ev end
-- "close" closes from anywhere (the face included); the reset is the backstop should Noctalia not answer
local spot_close = exec(spot("close") .. "; hyprctl dispatch 'hl.dsp.submap(\"reset\")'")
-- Every Spotlight submap: the close keys (they leave the submap by themselves), ↑ ↓, Ctrl+Enter, the shell restart;
-- then its own keys.
local function spot_submap(name, own)
  hl.define_submap(name, function()
    hl.bind("SUPER + SUPER_L", spot_close, { release = true })   -- tap Super again: close
    hl.bind("SUPER + Space", spot_close)   -- Super+Space again: close
    hl.bind("Up", exec(spot("up")), rep)   -- previous row
    hl.bind("Down", exec(spot("down")), rep)   -- next row
    hl.bind("CTRL + Return", exec(spot("alt")))   -- the selected row's other action
    hl.bind("CTRL + SUPER + ALT + R", restart_shell, { release = true })   -- restart the shell (also from in here)
    own()
  end)
end
spot_submap("spotlight", function()
  hl.bind("Escape", spot_close)   -- close
end)
-- Tankobon's face (`~` in Spotlight): the layer moves between these as it changes. Escape goes back (out of the show,
-- a folder, then the face) without leaving the submap: the layer does that once it's back in the search (the close
-- keys above still always leave it).
local function face_keys(arrows, backspace)
  return function()
    hl.bind("Escape", exec(spot("escape")))   -- back
    hl.bind("Tab", exec(spot("tab")))   -- the list <-> the show
    hl.bind("SHIFT + Tab", exec(spot("tab")))
    for i = 1, 5 do hl.bind("CTRL + " .. i, exec(spot("tab" .. i))) end   -- Continue, Anime, Manga, Folders, Calendar
    hl.bind("CTRL + O", exec(spot("folder")))   -- the show's folder
    hl.bind("CTRL + G", exec(spot("get")))   -- Get… (Tankobon's Get sheet)
    hl.bind("CTRL + M", exec(spot("mal")))   -- MyAnimeList
    if arrows then
      hl.bind("Left", exec(spot("left")), rep)   -- the tabs, or seasons and chapters on the show
      hl.bind("Right", exec(spot("right")), rep)
    end
    if backspace then hl.bind("BackSpace", exec(spot("backspace"))) end   -- on an empty bar: back
  end
end
spot_submap("spotlight-face", face_keys(true, true))   -- nothing typed
spot_submap("spotlight-face-typing", face_keys(false, false))   -- typing, keys in the list: ←/→ and Backspace edit the text
spot_submap("spotlight-face-show", face_keys(true, false))   -- typing, keys on the show

-- ## Apps
bind("SUPER + T", exec(terminal))   -- terminal (kitty)
bind("SUPER + N", exec(terminal .. " nvim"))   -- Neovim
bind("SUPER + A", exec("pkill -x cava || kitty --class cava -e cava"))   -- music visualiser, toggle
bind("SUPER + ALT + A", exec("kitty --class termfx -e termfx"))   -- terminal animations menu
bind("SUPER + W", exec(browser))   -- browser
bind("SUPER + C", exec(editor))   -- editor
bind("SUPER + E", exec(files))   -- files
bind("CTRL + SHIFT + Escape", exec("kitty --class sysmon -e btop"))   -- system monitor (btop: noctalia/bin/btop, yoake's config and theme)
bind("CTRL + ALT + V", exec("pwvucontrol"))   -- audio mixer
bind("SUPER + ALT + O", exec(os.getenv("HOME") .. "/.config/hypr/scripts/wine-pick"))   -- a game's Wine Open dialog: pick the file in Luciole instead

-- ## Windows
bind("SUPER + Q", hl.dsp.window.close())   -- close window
bind("SUPER + F", hl.dsp.window.fullscreen({ mode = "fullscreen" }))   -- fullscreen
bind("SUPER + ALT + F", hl.dsp.window.fullscreen({ mode = "maximized" }))   -- maximise
bind("SUPER + ALT + Space", hl.dsp.window.float())   -- float / tile
bind("SUPER + P", hl.dsp.window.pin())   -- pin to every workspace
bind("CTRL + SUPER + Backslash", hl.dsp.window.center())   -- centre window
bind("SUPER + J", hl.dsp.layout("togglesplit"))   -- flip the split
bind("ALT + TAB", nmsg("window-switcher"))   -- window switcher
bind("SUPER + GRAVE", hl.dsp.window.cycle_next(), rep)   -- next window
bind("SHIFT + SUPER + GRAVE", hl.dsp.window.cycle_next({ next = false }), rep)   -- previous window

-- Super+B: float the focused window into the bottom half of the side screen (eye level for videos); again: tile
local function lg_bottom_rect()
    local m = hl.get_monitor(SIDE)
    if not m then return nil end
    local W, H = m.width, m.height
    if m.transform % 2 == 1 then W, H = H, W end
    local g = 8
    return m, m.x + g, m.y + math.floor(H / 2) + g / 2, W - 2 * g, math.floor(H / 2) - g - g / 2
end
local function toggle_lg_bottom()
    local w = hl.get_active_window()
    if not w then return end
    local m, x, y, cw, ch = lg_bottom_rect()
    if not m then return end
    local sel = "address:" .. w.address
    local at = w.at or {}
    if w.floating and math.abs((at[1] or at.x or 0) - x) < 4 and math.abs((at[2] or at.y or 0) - y) < 4 then
        hl.dispatch(hl.dsp.window.float({ action = "disable", window = sel }))
        return
    end
    if not (w.monitor and w.monitor.name == SIDE) and m.active_workspace then
        hl.dispatch(hl.dsp.window.move({ workspace = m.active_workspace.id, window = sel, follow = false }))
    end
    hl.dispatch(hl.dsp.window.float({ action = "enable", window = sel }))
    hl.dispatch(hl.dsp.window.resize({ x = cw, y = ch, window = sel }))
    hl.dispatch(hl.dsp.window.move({ x = x, y = y, window = sel }))
end
bind("SUPER + B", toggle_lg_bottom)   -- float into the side screen's bottom half (again: tile)

for _, d in ipairs({ "left", "right", "up", "down" }) do
    bind("SUPER + " .. d, hl.dsp.focus({ direction = d }))   -- focus that way
    bind("SUPER + SHIFT + " .. d, hl.dsp.window.move({ direction = d }))   -- move window that way
end
bind("SUPER + Minus",         hl.dsp.window.resize({ x = -40, y = 0, relative = true }), rep)   -- narrower
bind("SUPER + Equal",         hl.dsp.window.resize({ x = 40,  y = 0, relative = true }), rep)   -- wider
bind("SUPER + SHIFT + Minus", hl.dsp.window.resize({ x = 0, y = -40, relative = true }), rep)   -- shorter
bind("SUPER + SHIFT + Equal", hl.dsp.window.resize({ x = 0, y = 40,  relative = true }), rep)   -- taller
bind("SUPER + mouse:272", hl.dsp.window.drag(),   { mouse = true })   -- drag a window
bind("SUPER + mouse:273", hl.dsp.window.resize(), { mouse = true })   -- resize a window

-- Groups (tabbed windows)
bind("SUPER + Comma", hl.dsp.group.toggle())   -- make / dissolve a group
bind("SUPER + SHIFT + Comma", hl.dsp.group.lock())   -- lock the group
bind("SUPER + U", hl.dsp.window.move({ out_of_group = true }))   -- take the window out of its group
bind("CTRL + ALT + TAB", hl.dsp.group.next(), rep)   -- next tab in the group
bind("CTRL + SHIFT + ALT + TAB", hl.dsp.group.prev(), rep)   -- previous tab in the group

-- ## Workspaces (1-5 switch both monitors while linked)
for i = 1, 10 do
    local k = i % 10
    bind("SUPER + " .. k,         function() hl.dispatch(hl.dsp.focus({ workspace = ws.ws(i) })) end)   -- go to workspace
    bind("SUPER + ALT + " .. k,   function() hl.dispatch(hl.dsp.window.move({ workspace = ws.ws(i) })) end)   -- move window there
    bind("SUPER + SHIFT + " .. k, function() hl.dispatch(hl.dsp.window.move({ workspace = ws.ws(i), follow = false })) end)   -- move it, stay
end
bind("SUPER + K", ws.toggle_link)   -- link / unlink the two monitors' workspaces
bind("SUPER + Page_Down", hl.dsp.focus({ workspace = "m+1" }))   -- next workspace
bind("SUPER + Page_Up",   hl.dsp.focus({ workspace = "m-1" }))   -- previous workspace
bind("CTRL + SUPER + Right", function() ws.step(1) end)   -- next workspace (stops at the end)
bind("CTRL + SUPER + Left",  function() ws.step(-1) end)   -- previous workspace (stops at the end)
bind("SUPER + mouse_down", function() ws.step(1) end)   -- next workspace
bind("SUPER + mouse_up",   function() ws.step(-1) end)   -- previous workspace
bind("SUPER + S",       hl.dsp.workspace.toggle_special("special"))   -- scratchpad
bind("SUPER + ALT + S", hl.dsp.window.move({ workspace = "special:special" }))   -- move window to the scratchpad
bind("SUPER + M",       hl.dsp.workspace.toggle_special("music"))   -- music workspace
bind("SUPER + D",       hl.dsp.workspace.toggle_special("communication"))   -- chat workspace
bind("CTRL + SUPER + Escape", hl.dsp.workspace.toggle_special("sysmon"))   -- system monitor workspace

-- ## Screenshots (Noctalia's; saved and copied to the clipboard)
bind("Print",             nmsg("screenshot-fullscreen"), locked)   -- screen
bind("SUPER + SHIFT + P", nmsg("screenshot-fullscreen"))   -- screen (keyboard without Print)
bind("SUPER + SHIFT + S", nmsg("screenshot-region"))   -- region
bind("ALT + Print",       nmsg("screenshot-window"))   -- focused window
bind("SUPER + SHIFT + O", nmsg("screenshot-window"))   -- focused window
bind("SUPER + SHIFT + A", nmsg("screenshot-annotate"))   -- freeze and annotate
bind("SUPER + SHIFT + C", nmsg("color-pick"))   -- colour picker

-- ## Media, volume, brightness (Noctalia shows the OSD)
bind("CTRL + SUPER + Space", exec("playerctl play-pause"), locked)   -- play / pause
bind("CTRL + SUPER + Equal", exec("playerctl next"), locked)   -- next track
bind("CTRL + SUPER + Minus", exec("playerctl previous"), locked)   -- previous track
bind("XF86AudioPlay",  exec("playerctl play-pause"), locked)   -- play / pause
bind("XF86AudioPause", exec("playerctl play-pause"), locked)   -- play / pause
bind("XF86AudioNext",  exec("playerctl next"), locked)   -- next track
bind("XF86AudioPrev",  exec("playerctl previous"), locked)   -- previous track
bind("XF86AudioStop",  exec("playerctl stop"), locked)   -- stop
bind("SUPER + SHIFT + M",    nmsg("volume-mute"), locked)   -- mute
bind("XF86AudioMute",        nmsg("volume-mute"), locked)   -- mute
bind("XF86AudioMicMute",     nmsg("mic-mute"), locked)   -- mute the mic
bind("XF86AudioRaiseVolume", nmsg("volume-up 5"), locked_rep)   -- volume up
bind("XF86AudioLowerVolume", nmsg("volume-down 5"), locked_rep)   -- volume down
bind("XF86MonBrightnessUp",   nmsg("brightness-up"), locked_rep)   -- brightness up
bind("XF86MonBrightnessDown", nmsg("brightness-down"), locked_rep)   -- brightness down
