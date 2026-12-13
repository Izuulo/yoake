--!nonstrict
-- /keys (Ctrl+/): the desktop's Hyprland keys, read from hypr/desk/binds.lua each time: every bind("KEYS", ...) line,
-- grouped under the last `-- ## Name` header and described by its trailing `-- comment`. A new bind should get both.
-- Typing filters by what a key does, its keys or its group ("vol", "screenshot", "super shift"). Rows are hints:
-- Enter does nothing.

local BINDS = noctalia.expandPath("~/.config/hypr/desk/binds.lua")

local NAMES = {
  super = "Super", super_l = "Super", ctrl = "Ctrl", control = "Ctrl", alt = "Alt", shift = "Shift",
  space = "Space", ["return"] = "Enter", escape = "Esc", tab = "Tab", backspace = "Backspace", delete = "Del",
  minus = "−", equal = "=", period = ".", comma = ",", slash = "/", backslash = "\\",
  page_up = "PgUp", prior = "PgUp", page_down = "PgDn", next = "PgDn",
  left = "←", right = "→", up = "↑", down = "↓", print = "Print",
  ["mouse:272"] = "Left drag", ["mouse:273"] = "Right drag", mouse_down = "Wheel ↓", mouse_up = "Wheel ↑",
  xf86audioraisevolume = "Vol +", xf86audiolowervolume = "Vol −", xf86audiomute = "Mute",
  xf86audiomicmute = "Mic mute", xf86audioplay = "Play", xf86audiopause = "Pause", xf86audionext = "Next track",
  xf86audioprev = "Prev track", xf86audiostop = "Stop", xf86monbrightnessup = "Bright +",
  xf86monbrightnessdown = "Bright −",
}

local function pretty(part)
  local p = noctalia.string.trim(part)
  local n = NAMES[p:lower()]
  if n then return n end
  if #p == 1 then return p:upper() end
  return p
end

-- `"SUPER + ALT + " .. k` -> "Super+Alt+1…0"; "SUPER + SUPER_L" (tap Super) -> "Super"
local function keysOf(expr)
  local s = expr:gsub('"%s*%.%.%s*[%a_]+%s*$', ' + 1…0"')
  local inner = s:match('^"(.*)"$')
  if not inner then return nil end
  local seen, out = {}, {}
  for part in inner:gmatch("[^+]+") do
    local k = pretty(part)
    if k ~= "" and not seen[k] then
      seen[k] = true
      table.insert(out, k)
    end
  end
  return table.concat(out, "+")
end

local function readBinds()
  local text = noctalia.readFile(BINDS)
  if not text then return {} end
  local rows, group = {}, "Keys"
  for line in text:gmatch("[^\n]+") do
    local header = line:match("^%s*%-%-%s*##%s*(.-)%s*$")
    if header then
      group = header:gsub("%s*%(.*%)$", "")
    else
      local expr, comment = line:match('^%s*bind%((".-"[^,]*),.*%)%s*%-%-%s*(.-)%s*$')
      if expr then
        local keys = keysOf(noctalia.string.trim(expr))
        if keys then table.insert(rows, { keys = keys, text = comment, group = group }) end
      end
    end
  end
  return rows
end

-- Rows are hints: Enter keeps the launcher open on the same search.
local last = ""

function onQuery(query)
  last = query
  local term = noctalia.string.trim(query)
  local out = {}
  for i, b in readBinds() do
    local s = 1 - i * 0.0001
    if term ~= "" then
      s = math.max(noctalia.fuzzyScore(term, b.text) or 0, noctalia.fuzzyScore(term, b.keys) or 0,
                   noctalia.fuzzyScore(term, b.group) or 0)
    end
    if term == "" or s > 0 then
      table.insert(out, { id = "", title = b.text:sub(1, 1):upper() .. b.text:sub(2), subtitle = b.keys .. "  ·  " .. b.group, glyph = "keyboard", score = s })
    end
  end
  if #out == 0 then
    out[1] = { id = "", title = "No keys match", subtitle = "Searches hypr/desk/binds.lua", glyph = "keyboard-off" }
  end
  launcher.setResults(query, out)
end

function onActivate(_id)
  launcher.setQuery(noctalia.string.trim(last))
end
