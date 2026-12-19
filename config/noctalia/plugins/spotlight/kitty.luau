--!nonstrict
-- kitty's glass, for Spotlight's "Match kitty" look (Settings → Appearance): the background colour and opacity kitty
-- draws its windows with, read from kitty's own config the way kitty reads it (kitty.conf, its includes, the last
-- value wins). Noctalia renders kitty's colours from the wallpaper, so the colour follows it; the blur is Hyprland's
-- own, as on every kitty window (svc.luau leaves Hyprland's blur alone in this look).

local M = {}

M.MAX_DEPTH = 5   -- includes inside includes

-- kitty's config folder: $KITTY_CONFIG_DIRECTORY, else $XDG_CONFIG_HOME/kitty, else ~/.config/kitty.
function M.configDir(getenv)
  local dir = getenv("KITTY_CONFIG_DIRECTORY")
  if dir and dir ~= "" then return dir end
  local xdg = getenv("XDG_CONFIG_HOME")
  if xdg and xdg ~= "" then return xdg .. "/kitty" end
  return (getenv("HOME") or "") .. "/.config/kitty"
end

-- ${VAR} and $VAR from the environment, ~ at the start; relative to `dir` unless absolute.
function M.resolve(path, dir, getenv)
  path = path:gsub("%${([%w_]+)}", function(v) return getenv(v) or "" end)
  path = path:gsub("%$([%a_][%w_]*)", function(v) return getenv(v) or "" end)
  if path:sub(1, 1) == "~" then path = (getenv("HOME") or "") .. path:sub(2) end
  if path:sub(1, 1) ~= "/" then path = dir .. "/" .. path end
  return path
end

-- Reads kitty.conf through read(path) -> text or nil. Returns { background = "#rrggbb" or nil, opacity = 0..1 } with
-- the last value of each that kitty would see; opacity defaults to kitty's own default, 1.
function M.parse(read, getenv)
  local dir = M.configDir(getenv)
  local out = { background = nil, opacity = 1 }
  local function walk(path, depth)
    if depth > M.MAX_DEPTH then return end
    local text = read(path)
    if type(text) ~= "string" then return end
    local here = path:match("^(.*)/[^/]*$") or dir
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
      local key, value = line:match("^%s*([%w_]+)%s+(.-)%s*$")
      if key == "include" or key == "globinclude" then
        -- a glob or a missing file reads as nothing; kitty skips those too
        if key == "include" then walk(M.resolve(value, here, getenv), depth + 1) end
      elseif key == "background" then
        local hex = value:match("^#(%x%x%x%x%x%x)$")
        if hex then out.background = "#" .. hex:lower() end
      elseif key == "background_opacity" then
        local n = tonumber(value)
        if n then out.opacity = math.max(0, math.min(1, n)) end
      end
    end
  end
  walk(dir .. "/kitty.conf", 0)
  return out
end

-- The look now, read again at most once a second (the card is painted every frame while it moves).
local cached, cachedAt = nil, -1e9
function M.look()
  local now = noctalia.nowMs()
  if cached and now - cachedAt < 1000 then return cached end
  local function read(path)
    if not noctalia.fileExists(path) then return nil end
    local ok, text = pcall(noctalia.readFile, path)
    return ok and text or nil
  end
  local ok, look = pcall(M.parse, read, noctalia.getenv)
  cached = ok and look or { background = nil, opacity = 1 }
  cachedAt = now
  return cached
end

return M
