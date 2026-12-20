-- Spotlight (yoake/spotlight, config/noctalia/plugins/spotlight): its keys, its submaps, the window commands its
-- `>` Actions run, and the hotkeys set in Spotlight Settings. Loaded by desk/binds.lua.
local exec = hl.dsp.exec_cmd
local rep = { repeating = true }
local home = os.getenv("HOME")

-- ## Opening
-- Tap Super, or Super+Space. Over a fullscreen window (a game, a video) svc.luau puts Spotlight on the overlay layer,
-- the one Hyprland draws and focuses over a fullscreen window, and in Auto placement it floats instead of hanging from
-- the bar (the bar stays under the window). Spotlight normally lives on the top layer, under a fullscreen window,
-- so its blur sees the bar's area untinted (desk/rules.lua); a top-layer Spotlight over a fullscreen window showed for
-- a moment and then the window took the keyboard back. (The old fix lifted the bar and its glass over the window
-- through the overlay layer and back, and changed allow_new_top_layers_over_existing_fullscreen while it was open.)
local FS_FULLSCREEN = 2   -- Hyprland's internal mode for a real fullscreen (1 is maximised)
local OPEN = "noctalia msg plugin yoake/spotlight:svc all open"
local function spotlight()
    local w = hl.get_active_window()
    local fs = w ~= nil and w.fullscreen == FS_FULLSCREEN
    hl.dispatch(exec(OPEN .. (fs and " fullscreen" or "")))
end
hl.bind("SUPER + SUPER_L", spotlight, { release = true })   -- tap Super: Spotlight
hl.bind("SUPER + Space", spotlight)   -- Spotlight (search apps, windows, actions, quicklinks, …)

-- ## Submaps
-- Spotlight enters these while it's open: its layer gets no keys of its own, so these send them. Every close also
-- leaves the submap here, so the keyboard is never stuck in it if Noctalia is down.
local spot = function(ev) return "noctalia msg plugin yoake/spotlight:search all " .. ev end
-- "close" closes from anywhere (the face included); "closed" tells the service, which hides the layer itself 0.7 s
-- later if it's still up (a stuck runtime); the reset is the backstop should Noctalia not answer at all
local spot_close = exec(spot("close") .. "; noctalia msg plugin yoake/spotlight:svc all closed; "
    .. "hyprctl dispatch 'hl.dsp.submap(\"reset\")'")
-- (leaves Spotlight's submap first: a Noctalia that dies while Spotlight is open can't send it back)
local restart_shell = exec("hyprctl dispatch 'hl.dsp.submap(\"reset\")'; pkill -x noctalia; sleep 0.5; noctalia")

-- Every Spotlight submap: the close keys (they leave the submap by themselves), ↑ ↓, Ctrl+Enter, the shell restart;
-- then its own keys.
local function spot_submap(name, own)
    hl.define_submap(name, function()
        hl.bind("SUPER + SUPER_L", spot_close, { release = true })   -- tap Super again: close
        hl.bind("SUPER + Space", spot_close)   -- Super+Space again: close
        hl.bind("Up", exec(spot("up")), rep)   -- previous row
        hl.bind("Down", exec(spot("down")), rep)   -- next row
        hl.bind("CTRL + Return", exec(spot("alt")))   -- the selected row's other action
        hl.bind("CTRL + P", exec(spot("up")), rep)   -- previous row (Emacs, as Raycast)
        hl.bind("CTRL + N", exec(spot("down")), rep)   -- next row
        hl.bind("CTRL + SUPER + ALT + R", restart_shell, { release = true })   -- restart the shell (also from in here)
        own()
    end)
end
-- The search and its nested states (Raycast's keys): Ctrl+K the actions, Tab an argument, Ctrl+, Settings
local function search_keys(escape_closes, backspace)
    return function()
        if escape_closes then
            hl.bind("Escape", spot_close)   -- close
        else
            hl.bind("Escape", exec(spot("escape")))   -- one step back (actions, argument, output, confirmation)
        end
        hl.bind("Tab", exec(spot("tab")))   -- type an argument for the selected quicklink or script
        hl.bind("CTRL + K", exec(spot("actions")))   -- the selected row's actions
        hl.bind("CTRL + Comma", exec(spot("settings")))   -- Spotlight Settings
        if backspace then hl.bind("BackSpace", exec(spot("backspace"))) end   -- empty argument: back to the search
    end
end
spot_submap("spotlight", search_keys(true, false))
spot_submap("spotlight-nested", search_keys(false, false))
spot_submap("spotlight-nested-empty", search_keys(false, true))
-- "> Timer" with the cursor in hours, minutes or seconds: ← → move between them (in the name, they move the caret)
spot_submap("spotlight-timer", function()
    search_keys(false, false)()
    hl.bind("Left", exec(spot("left")), rep)   -- the field to the left
    hl.bind("Right", exec(spot("right")), rep)   -- the field to the right (from seconds: the name)
end)
-- ">apps", the grid of every app: ← → (with ↑ ↓) move through it, even while a search is typed; Backspace on an
-- empty bar goes back to the search
local function grid_keys(backspace)
    return function()
        search_keys(false, backspace)()
        hl.bind("Left", exec(spot("left")), rep)   -- the app before
        hl.bind("Right", exec(spot("right")), rep)   -- the app after
    end
end
spot_submap("spotlight-grid", grid_keys(false))
spot_submap("spotlight-grid-empty", grid_keys(true))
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

-- ## Window commands
-- `> Left Half` and the rest (actions.luau) run `hyprctl eval 'yoake_window("left")'`: Raycast's window management,
-- on the focused window (Spotlight's layer never takes window focus, so that's the window under it). Halves and
-- sizes float the window in the monitor's free area: under the bar, inside a gap.
local GAP = 10
local function free_area(m)
    local W, H = m.width, m.height
    if m.transform and m.transform % 2 == 1 then W, H = H, W end
    local scale = (m.scale and m.scale > 0) and m.scale or 1
    W, H = math.floor(W / scale), math.floor(H / scale)
    local top = 34   -- the top bar (config.toml: margin_edge + thickness)
    local r = m.reserved
    if type(r) == "table" then top = math.max(top, tonumber(r.top or r[2]) or 0) end
    return m.x + GAP, m.y + top + GAP, W - 2 * GAP, H - top - 2 * GAP
end

function yoake_window(what)
    local w = hl.get_active_window()
    if not w or not w.monitor then return end
    local sel = "address:" .. w.address
    if what == "tile" then
        hl.dispatch(hl.dsp.window.float({ action = "disable", window = sel }))
        return
    end
    local m = hl.get_monitor(w.monitor.name)
    if not m then return end
    local x, y, W, H = free_area(m)
    local function place(px, py, pw, ph)
        hl.dispatch(hl.dsp.window.float({ action = "enable", window = sel }))
        hl.dispatch(hl.dsp.window.resize({ x = math.floor(pw), y = math.floor(ph), window = sel }))
        hl.dispatch(hl.dsp.window.move({ x = math.floor(px), y = math.floor(py), window = sel }))
    end
    local half = math.floor((W - GAP) / 2)
    if what == "left" then
        place(x, y, half, H)
    elseif what == "right" then
        place(x + W - half, y, half, H)
    elseif what == "center" then
        local cw, ch = W * 0.6, H * 0.7
        place(x + (W - cw) / 2, y + (H - ch) / 2, cw, ch)
    elseif what == "almost" then
        local cw, ch = W * 0.92, H * 0.92
        place(x + (W - cw) / 2, y + (H - ch) / 2, cw, ch)
    end
end

-- ## Hotkeys from Spotlight Settings
-- Spotlight Settings → Commands writes hotkeys.lua in the plugin's data folder ({ { "SUPER + ALT + F", "apps:..." } })
-- and reloads Hyprland. It's loaded with no globals (it can only return data), and each bind runs the command through
-- the service: `noctalia msg plugin yoake/spotlight:svc all run <command>`.
local state = os.getenv("XDG_STATE_HOME")
if not state or state == "" then state = home .. "/.local/state" end
local HOTKEYS = state .. "/noctalia/plugins/data/yoake/spotlight/hotkeys.lua"
local ok, list = pcall(function()
    local chunk = loadfile(HOTKEYS, "t", {})
    return chunk and chunk() or {}
end)
if ok and type(list) == "table" then
    for _, h in ipairs(list) do
        local keys, cmd = h[1], h[2]
        if type(keys) == "string" and type(cmd) == "string" and keys:match("^[%w_ +]+$") and not cmd:find("'", 1, true) then
            hl.bind(keys, exec("noctalia msg plugin yoake/spotlight:svc all run '" .. cmd .. "'"))
        end
    end
end
