--!nonstrict
-- > Actions (also in plain search): the desktop's jobs, the same as yoake's keys. ">" alone lists them all.
-- Screenshot and colour picker wait a moment so Spotlight has faded before they freeze the screen.
local Rank = require("./rank.luau")
local M = { id = "actions", section = "Actions", symbol = ">", hint = "Actions", global = true, emptyLists = true }

-- { id, title, extra words to match, glyph, command }
local ACTIONS = {
  { "lock", "Lock Screen", "lock", "lock", "noctalia msg session lock" },
  { "suspend", "Suspend", "sleep lock", "moon", "noctalia msg session lock-and-suspend" },
  { "logout", "Log Out", "logout sign out exit", "logout", "noctalia msg session logout" },
  { "reboot", "Restart", "reboot", "refresh", "noctalia msg session reboot" },
  { "shutdown", "Shut Down", "power off poweroff", "power", "noctalia msg session shutdown" },
  { "theme", "Toggle Dark / Light", "theme mode colours colors", "contrast", "noctalia msg theme-mode-toggle" },
  { "wall-random", "Random Wallpaper", "wallpaper background", "photo", "noctalia msg wallpaper-random" },
  { "wall-picker", "Wallpaper Picker", "wallpaper background", "photo", "noctalia msg panel-open wallpaper" },
  { "skwd", "skwd's Full Picker", "wallpaper background skwd views wallhaven workshop", "layout-grid", "skwd wall toggle" },
  { "shot", "Screenshot Region", "screenshot capture", "screenshot", "sleep 0.4; noctalia msg screenshot-region" },
  { "picker", "Colour Picker", "color pick hex", "color-picker", "sleep 0.4; noctalia msg color-pick" },
  { "settings", "Noctalia Settings", "preferences config", "settings", "noctalia msg settings-toggle" },
}

-- Not the Top Hit of a plain search: a loose "re" mustn't put Restart one Enter away from the top.
local NO_TOP = { suspend = true, logout = true, reboot = true, shutdown = true }

function M.query(term, done, prefixed)
  local out = {}
  for i, a in ACTIONS do
    local s = 1 - i * 0.001
    if term ~= "" then
      -- the extra words only count under ">": a loose plain search must not surface Log Out or Shut Down through them
      s = Rank.norm(noctalia.fuzzyScore(term, a[2]), term)
      if prefixed then s = math.max(s, Rank.norm(noctalia.fuzzyScore(term, a[3]), term)) end
    end
    if term == "" or s > 0 then
      table.insert(out, { id = a[1], title = a[2], subtitle = "Action", glyph = a[4], score = s,
                          noTop = (not prefixed and NO_TOP[a[1]]) or nil })
    end
  end
  if #out == 0 and prefixed then out[1] = { id = "", title = "No actions match", subtitle = term, glyph = "bolt" } end
  done(out)
end

function M.activate(row)
  for _, a in ACTIONS do
    if a[1] == row.id then noctalia.runAsync(a[5]) end
  end
end

return M
