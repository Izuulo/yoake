--!nonstrict
-- > : desktop actions, the same jobs as tsukiyo's Spotlight actions and yoake's keys. ">" alone lists them all.
-- Screenshot and colour picker wait a moment so the launcher has faded before they freeze the screen.

-- Answers only when the plain search starts with ">": no "/" needed (the provider has no prefix and joins the
-- global search). Anything else gets no rows from here.
local SYMBOL = ">"
local function strip(query)
  if query:sub(1, #SYMBOL) == SYMBOL then return query:sub(#SYMBOL + 1) end
  return nil
end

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

function onQuery(query)
  local rest = strip(query)
  if not rest then
    launcher.setResults(query, {})
    return
  end
  local term = noctalia.string.trim(rest)
  local out = {}
  for i, a in ACTIONS do
    local s = 1 - i * 0.001
    if term ~= "" then
      s = math.max(noctalia.fuzzyScore(term, a[2]) or 0, noctalia.fuzzyScore(term, a[3]) or 0)
    end
    if term == "" or s > 0 then
      table.insert(out, { id = a[1], title = a[2], subtitle = "Action", glyph = a[4], score = s })
    end
  end
  if #out == 0 then out[1] = { id = "", title = "No actions match", subtitle = term, glyph = "bolt" } end
  launcher.setResults(query, out)
end

function onActivate(id)
  if id == "" then
    launcher.setQuery(SYMBOL)
    return
  end
  for _, a in ACTIONS do
    if a[1] == id then noctalia.runAsync(a[5]) end
  end
end
