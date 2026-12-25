--!nonstrict
-- > Actions (also in plain search): the desktop's jobs, the same as yoake's keys, Raycast's window management on the
-- window under Spotlight, and Spotlight's own settings. ">" alone lists them all; ">apps" is the grid of every app
-- (layer.luau, grid.luau).
-- Screenshot and colour picker wait a moment so Spotlight has faded before they freeze the screen. Restart, Shut Down
-- and Log Out ask for a second Enter (Spotlight Settings → Advanced turns that off).
local Rank = require("./rank.luau")
local M = { id = "actions", section = "Actions", symbol = ">", hint = "Actions", global = true, emptyLists = true }

-- Window commands go to config/hypr/desk/spotlight.lua's yoake_window(): halves and sizes need the monitor's size.
local function win(what)
  return "hyprctl eval 'yoake_window(\"" .. what .. "\")'"
end

-- { id, title, extra words to match, glyph, command }
local ACTIONS = {
  { "lock", "Lock Screen", "lock", "lock", "noctalia msg session lock" },
  { "suspend", "Suspend", "sleep lock", "moon", "noctalia msg session lock-and-suspend" },
  { "logout", "Log Out", "logout sign out exit", "logout", "noctalia msg session logout" },
  { "reboot", "Restart", "reboot", "refresh", "noctalia msg session reboot" },
  { "shutdown", "Shut Down", "power off poweroff", "power", "noctalia msg session shutdown" },
  -- grows the card into the timer setter (timerset.luau) instead of running a command
  { "timer", "Timer", "countdown alarm remind stopwatch minutes", "hourglass", nil },
  -- the font list ("&", fonts.luau): use, star or get a font
  { "fonts", "Fonts", "font typeface typography nerd get download install", "typography", nil },
  -- grows the card into the grid of every app (">apps", grid.luau) instead of running a command
  { "apps", "Show All Apps", "launchpad applications grid all apps", "layout-grid", nil },
  { "theme", "Toggle Dark / Light", "theme mode colours colors appearance", "contrast", "noctalia msg theme-mode-toggle" },
  -- wallpaper colours, those + the Fn layer's own, or the keyboard's own; notifies which. The Control Center's keyboard
  -- tile (plugins/keyboard) is the same switch
  { "keyboard", "Next Keyboard Lighting", "wooting rgb wallpaper theme colours colors fn layer toggle cycle", "keyboard",
    "~/.local/bin/tm wooting cycle" },
  { "wall-random", "Random Wallpaper", "wallpaper background", "photo", "noctalia msg wallpaper-random" },
  { "wall-picker", "Wallpaper Picker", "wallpaper background", "photo", "noctalia msg panel-open wallpaper" },
  { "skwd", "skwd's Full Picker", "wallpaper background skwd views wallhaven workshop", "layout-grid", "skwd wall toggle" },
  { "shot", "Screenshot Region", "screenshot capture", "screenshot", "sleep 0.4; noctalia msg screenshot-region" },
  { "picker", "Colour Picker", "color pick hex", "color-picker", "sleep 0.4; noctalia msg color-pick" },
  { "clipboard", "Clipboard History", "paste copy", "clipboard", "sleep 0.2; noctalia msg panel-toggle clipboard" },
  { "emoji", "Search Emoji", "emoji symbols", "mood-smile", "sleep 0.2; noctalia msg panel-toggle launcher /emo" },
  { "settings", "Noctalia Settings", "preferences config", "settings", "noctalia msg settings-toggle" },
  { "spotlight-settings", "Spotlight Settings", "preferences aliases quicklinks snippets hotkeys launcher", "adjustments",
    "sleep 0.25; noctalia msg panel-open yoake/spotlight:settings" },
  -- window management (Raycast's), on the focused window
  { "win-left", "Left Half", "window tile snap", "layout-sidebar", win("left") },
  { "win-right", "Right Half", "window tile snap", "layout-sidebar-right", win("right") },
  { "win-center", "Center Window", "window middle float", "layout-align-center", win("center") },
  { "win-almost", "Almost Maximize", "window big float", "maximize", win("almost") },
  { "win-max", "Maximize Window", "window full", "arrows-maximize", "hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = \"maximized\" })'" },
  { "win-full", "Toggle Fullscreen", "window fullscreen", "arrows-diagonal", "hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = \"fullscreen\" })'" },
  { "win-float", "Toggle Floating", "window float tile", "picture-in-picture", "hyprctl dispatch 'hl.dsp.window.float()'" },
  { "win-pin", "Pin Window", "window sticky all workspaces", "pin", "hyprctl dispatch 'hl.dsp.window.pin()'" },
  { "win-close", "Close Window", "window quit", "x", "hyprctl dispatch 'hl.dsp.window.close()'" },
  { "win-tile", "Reset Window (tile it)", "window restore tile", "layout-grid", win("tile") },
}

-- Not the Top Hit of a plain search: a loose "re" mustn't put Restart one Enter away from the top.
local NO_TOP = { suspend = true, logout = true, reboot = true, shutdown = true, ["win-close"] = true }
-- Enter twice (Spotlight Settings → Advanced: "Confirm restart, shut down and log out")
local DANGER = { logout = true, reboot = true, shutdown = true }

M.ACTIONS = ACTIONS

local function row(a, s, prefixed)
  return { id = a[1], title = a[2], subtitle = a[1]:sub(1, 4) == "win-" and "Window" or "Action", glyph = a[4],
           score = s, noTop = (not prefixed and NO_TOP[a[1]]) or nil, danger = DANGER[a[1]] or nil,
           primary = (a[1] == "timer" and "Set Timer") or (a[1] == "fonts" and "Browse Fonts") or nil }
end

function M.query(term, done, prefixed)
  local out = {}
  for i, a in ACTIONS do
    local s = 1 - i * 0.001
    if term ~= "" then
      -- the extra words only count under ">": a loose plain search must not surface Log Out or Shut Down through them
      s = Rank.norm(noctalia.fuzzyScore(term, a[2]), term)
      -- (a word that starts with the term counts nearly as much as the title; a loose match in them, less)
      if prefixed then
        local low = term:lower()
        local extra = Rank.norm(noctalia.fuzzyScore(term, a[3]), term) * 0.6
        for w in a[3]:gmatch("%S+") do
          if w:sub(1, #low) == low then extra = math.max(extra, 0.9) end
        end
        s = math.max(s, extra)
      end
    end
    if term == "" or s > 0 then table.insert(out, row(a, s, prefixed)) end
  end
  if #out == 0 and prefixed then out[1] = { id = "", title = "No actions match", subtitle = term, glyph = "bolt" } end
  done(out)
end

function M.activate(row0)
  if row0.id == "timer" then return { timer = true } end
  if row0.id == "apps" then return { grid = true } end
  if row0.id == "fonts" then return { search = "&" } end
  for _, a in ACTIONS do
    if a[1] == row0.id then noctalia.runAsync(a[5]) end
  end
  return nil
end

function M.lookup(id)
  for _, a in ACTIONS do
    if a[1] == id then return row(a, nil, true) end
  end
  return nil
end

return M
