--!nonstrict
-- Streamless in Spotlight, the pure half (streamless.luau runs `streamless-query` and opens links): formatting and the
-- rows for # (live follows, recently watched, then offline), #name (your follows that match, then "Search Twitch for …"), #> (commands)
-- and the plain search (up to 3 live follows that match). Channels are streamless-query's objects
-- (streamless/src/livejson.h): login, name, live, game, title, viewers, uptime, avatar, thumbnail, link, web.
local Tk = require("./tkpanel.luau")

local M = {}

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

-- 950, 1.2K, 24K, 1.3M (Twitch's own rounding: one decimal under 10).
function M.viewers(n)
  n = tonumber(n) or 0
  if n < 1000 then return tostring(math.floor(n)) end
  local function short(v, unit)
    if v < 10 then
      local s = string.format("%.1f", math.floor(v * 10) / 10):gsub("%.0$", "")
      return s .. unit
    end
    return tostring(math.floor(v)) .. unit
  end
  if n < 1e6 then return short(n / 1000, "K") end
  return short(n / 1e6, "M")
end

-- 0:42 under an hour is "42m", then "3h 05m".
function M.uptime(secs)
  secs = tonumber(secs) or 0
  if secs <= 0 then return "" end
  local h, m = math.floor(secs / 3600), math.floor(secs % 3600 / 60)
  if h == 0 then return m .. "m" end
  return string.format("%dh %02dm", h, m)
end

-- "Elden Ring · 1.2K · 3h 05m" live, "Offline" otherwise.
function M.subtitle(c)
  if not c.live then return "Offline" end
  local bits = {}
  if c.game and c.game ~= "" then table.insert(bits, c.game) end
  table.insert(bits, M.viewers(c.viewers))
  local up = M.uptime(c.uptime)
  if up ~= "" then table.insert(bits, up) end
  return table.concat(bits, " · ")
end

-- A channel as a Spotlight row: Enter opens it in streamless (id = its streamless:// link), Ctrl+Enter twitch.tv.
function M.row(c, score)
  local avatar = (type(c.avatar) == "string" and c.avatar:sub(1, 1) == "/") and c.avatar or nil
  return {
    id = c.link or ("streamless://channel/" .. tostring(c.login)), title = c.name or c.login,
    subtitle = M.subtitle(c), icon = avatar, glyph = c.live and "broadcast" or "user", web = c.web,
    login = c.login, live = c.live == true, game = c.game, streamTitle = c.title, viewers = c.viewers,
    uptime = c.uptime, thumbnail = c.thumbnail, score = score, altHint = c.web and "Open on twitch.tv" or nil,
  }
end

-- What the text after # asks for: "" -> follows, ">…" -> commands, else a filter over your follows.
function M.mode(term)
  local t = trim(term)
  if t == "" then return { mode = "follows", text = "" } end
  if t:sub(1, 1) == ">" then return { mode = "commands", text = trim(t:sub(2)) } end
  return { mode = "filter", text = t }
end

-- How well a channel matches: its display name, then its login, then the game (live only).
function M.match(text, c)
  return Tk.best(text:lower(), { (c.name or ""):lower(), (c.login or ""):lower(), c.live and (c.game or ""):lower() or "" })
end

-- # on its own: live first (streamless-query's order: by viewers), then offline by name, the offline ones capped.
function M.followRows(channels, offlineMax)
  local live, off = {}, {}
  for _, c in channels or {} do
    if c.live then table.insert(live, M.row(c)) else table.insert(off, M.row(c)) end
  end
  for i = 1, math.min(#off, offlineMax or 20) do table.insert(live, off[i]) end
  return live
end

-- An unfinished video from `streamless-query recent`: Enter picks it up where it was left.
function M.videoRow(v)
  local bits = {}
  if v.name and v.name ~= "" then table.insert(bits, v.name) end
  local left = M.uptime(v.left)
  if left ~= "" then table.insert(bits, left .. " left") end
  return { id = v.link or ("streamless://video/" .. tostring(v.id)), title = v.title or "Video",
           subtitle = table.concat(bits, " · "), glyph = "player-play", web = v.web,
           altHint = v.web and "Open on twitch.tv" or nil }
end

-- # on its own, with history: live follows, then recently watched (channels not already listed live, unfinished
-- videos; at most recentMax), then the offline follows that weren't just listed (at most offlineMax).
function M.homeRows(channels, recent, offlineMax, recentMax)
  local out, seen = {}, {}
  local off = {}
  for _, c in channels or {} do
    if c.live then
      table.insert(out, M.row(c))
      seen[c.login] = true
    else
      table.insert(off, c)
    end
  end
  local n = 0
  for _, r in recent or {} do
    if n >= (recentMax or 6) then break end
    if r.kind == "video" then
      table.insert(out, M.videoRow(r))
      n += 1
    elseif r.kind == "channel" and not seen[r.login] then
      local row = M.row(r)
      if not r.live then row.subtitle = "Recently watched" end
      table.insert(out, row)
      seen[r.login] = true
      n += 1
    end
  end
  local shown = 0
  for _, c in off do
    if shown >= (offlineMax or 20) then break end
    if not seen[c.login] then
      table.insert(out, M.row(c))
      shown += 1
    end
  end
  return out
end

-- #name: your follows that match (live ones a step ahead), best first, then "Search Twitch for …".
function M.filterRows(channels, text, max)
  local scored = {}
  for _, c in channels or {} do
    local s = M.match(text, c)
    if s >= 0.5 then table.insert(scored, M.row(c, s + (c.live and 0.1 or 0))) end
  end
  table.sort(scored, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return (a.viewers or 0) > (b.viewers or 0)
  end)
  local out = {}
  for i = 1, math.min(#scored, max or 8) do out[i] = scored[i] end
  table.insert(out, M.searchRow(text))
  return out
end

function M.searchRow(text)
  return { id = "streamless://search?q=" .. M.urlEncode(text), title = "Search Twitch for “" .. text .. "”",
           subtitle = "Streamless", glyph = "search", noTop = true }
end

-- The plain search (no #): up to 3 live follows that match, never the Top Hit; "streamless" itself offers the app.
function M.plainRows(channels, text)
  local t = trim(text)
  local out = {}
  if #t < 2 then return out end
  local scored = {}
  for _, c in channels or {} do
    if c.live then
      local s = M.match(t, c)
      if s >= 0.6 then table.insert(scored, M.row(c, s)) end
    end
  end
  table.sort(scored, function(a, b) return a.score > b.score end)
  for i = 1, math.min(3, #scored) do
    scored[i].noTop = true
    table.insert(out, scored[i])
  end
  return out
end

M.COMMANDS = {
  { title = "Open Streamless", route = "", subtitle = "The window, as you left it" },
  { title = "Following", route = "streamless://following", subtitle = "Home with your follows" },
  { title = "Search Twitch", route = "streamless://search?q=", subtitle = "Streamless's search" },
  { title = "Settings", route = "streamless://settings", subtitle = "Streamless's Settings page" },
}

function M.commandRows(text)
  local out = {}
  for _, c in M.COMMANDS do
    local s = text == "" and 1 or Tk.best(text:lower(), { c.title:lower() })
    if s >= 0.5 then
      table.insert(out, { id = c.route == "" and "streamless:" or c.route, title = c.title, subtitle = c.subtitle,
                          glyph = "terminal-2", score = s })
    end
  end
  return out
end

function M.urlEncode(s)
  return (tostring(s):gsub("[^%w%-_%.~]", function(ch) return string.format("%%%02X", string.byte(ch)) end))
end

-- streamless-query's answer: { channels = … } or { error = { kind, message } }; anything else is an error.
function M.parse(v)
  if type(v) ~= "table" then return { error = { kind = "bad", message = "streamless-query gave no JSON" } } end
  if type(v.error) == "table" then return { error = v.error } end
  return { channels = type(v.channels) == "table" and v.channels or {} }
end

function M.errorRow(err)
  local kind = err and err.kind or ""
  if kind == "missing" then
    return { id = "", title = "streamless-query isn't installed", subtitle = "cmake --install build in streamless",
             glyph = "alert-triangle" }
  end
  return { id = "", title = "Streamless couldn't answer", subtitle = tostring(err and err.message or ""),
           glyph = "alert-triangle" }
end

return M
