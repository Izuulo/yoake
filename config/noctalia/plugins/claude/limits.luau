--!nonstrict
-- Claude's rate limits (5 hour + weekly window), shared by the bar rings and the panel. Two sources, newest wins:
-- * Claude Code hands them to its statusline and ari keeps the newest copy per session in
--   ${XDG_STATE_HOME:-~/.local/state}/ari/sessions/<id>/usage.json; the newest file wins. Instant, but only while a
--   Claude Code session runs.
-- * usage.py asks claude.ai every POLL_EVERY seconds with Claude Code's login, so use from the desktop app and
--   claude.ai shows too. It stops while that login has expired (until Claude Code runs again).

local M = {}

local function sessionsDir()
  local state = noctalia.getenv("XDG_STATE_HOME")
  if state == nil or state == "" then state = noctalia.expandPath("~/.local/state") end
  return state .. "/ari/sessions"
end

-- The newest sessions/*/usage.json and its mtime, or nil.
local function newestFile()
  local dir = sessionsDir()
  local names = noctalia.listDir(dir)
  if not names then return nil end
  local best, bestTime = nil, -1
  for _, name in names do
    local path = dir .. "/" .. name .. "/usage.json"
    local info = noctalia.fileInfo(path)
    if info and not info.isDir and info.mtime > bestTime then
      best, bestTime = path, info.mtime
    end
  end
  return best, bestTime
end

M.NO_DATA = "No reading yet: Claude Code hasn't reported and claude.ai can't be asked."

M.POLL_EVERY = 120

-- A reading is { fiveUsed, fiveResets, weekUsed, weekResets } (0..1, unix seconds, 0 = unknown).
-- From the file: a file that doesn't parse keeps the last one; a file with no rate limits (or no file) clears it.
local fromFile, fileTime = nil, 0
-- From the poll: a failed poll keeps the last one.
local fromPoll, pollTime = nil, 0
local lastPoll = -math.huge
-- What the rings show: the newer of the two.
local current = nil

-- yoake's Noctalia can watch the newest file (noctalia.ext), so a change shows at once instead of at the next read.
local watched = nil    -- { path, id }
local onChange = nil   -- the callback of the latest M.read

-- Turn usage.json's text into a reading. Returns reading, or nil + "none" (no limits in it) / "bad" (not JSON).
function M.parse(text)
  if text == nil or text == "" then return nil, "none" end
  local ok, v = pcall(noctalia.json.decode, text)
  if not ok or type(v) ~= "table" then return nil, "bad" end
  local rl = v.rate_limits
  if type(rl) ~= "table" then return nil, "none" end
  local five = type(rl.five_hour) == "table" and rl.five_hour or {}
  local week = type(rl.seven_day) == "table" and rl.seven_day or {}
  return {
    fiveUsed = (tonumber(five.used_percentage) or 0) / 100,
    fiveResets = tonumber(five.resets_at) or 0,
    weekUsed = (tonumber(week.used_percentage) or 0) / 100,
    weekResets = tonumber(week.resets_at) or 0,
  }
end

local function follow(path)
  if not noctalia.ext or (watched and watched.path == path) then return end
  if watched then noctalia.ext.unwatch(watched.id) end
  watched = nil
  if path then
    watched = { path = path, id = noctalia.ext.watchFile(path, function() M.read(onChange) end) }
  end
end

-- The newer of two readings (a missing one loses).
function M.newer(a, aTime, b, bTime)
  if a == nil then return b end
  if b == nil then return a end
  return bTime > aTime and b or a
end

local function poll()
  local now = os.time()
  if now - lastPoll < M.POLL_EVERY then return end
  lastPoll = now
  noctalia.runAsync({ noctalia.pluginDir() .. "/usage.py" }, function(result)
    if result.exitCode ~= 0 then return end
    local reading = M.parse(result.stdout)
    if not reading then return end
    fromPoll, pollTime = reading, os.time()
    current = M.newer(fromFile, fileTime, fromPoll, pollTime)
    if onChange then onChange(current) end
  end, 15000)
end

-- Read the newest usage.json and call cb(reading or nil); with a watch, cb also runs whenever that file changes.
-- Every POLL_EVERY seconds it also asks claude.ai, and cb runs again when that answers.
function M.read(cb)
  onChange = cb
  local path, mtime = newestFile()
  follow(path)
  local reading, why = M.parse(path and noctalia.readFile(path) or nil)
  if reading then
    fromFile, fileTime = reading, mtime
  elseif why == "none" then
    fromFile, fileTime = nil, 0
  end
  current = M.newer(fromFile, fileTime, fromPoll, pollTime)
  if cb then cb(current) end
  poll()
end

function M.current()
  return current
end

-- A window whose reset time has passed starts over at 0 until a session reports again.
function M.value(used, resets, now)
  if resets > 0 and now >= resets then return 0 end
  return math.clamp(used, 0, 1)
end

-- "2h 10m", "4d 3h", "12m"; "reset" once it has passed; "" when unknown.
function M.countdown(resets, now)
  if not resets or resets <= 0 then return "" end
  local s = resets - now
  if s <= 0 then return "reset" end
  local d = math.floor(s / 86400)
  local h = math.floor(s / 3600) % 24
  local m = math.floor(s / 60) % 60
  if d > 0 then return d .. "d " .. h .. "h" end
  if h > 0 then return h .. "h " .. m .. "m" end
  return m .. "m"
end

-- Noctalia's palette roles: the window's own colour, error from 90%.
function M.colour(base, v)
  return v >= 0.9 and "error" or base
end

M.FIVE_HOURS = 5 * 3600
M.WEEK = 7 * 86400

-- How much of a window has gone by (0..1): the even-pace mark. Using less than this keeps you inside the limit
-- until it resets. nil when the reset time is unknown or has passed.
function M.elapsed(resets, length, now)
  if not resets or resets <= 0 or now >= resets then return nil end
  return math.clamp(1 - (resets - now) / length, 0, 1)
end

-- The two windows in display order, ready to draw.
function M.windows(reading, now)
  local r = reading or { fiveUsed = 0, fiveResets = 0, weekUsed = 0, weekResets = 0 }
  local five = M.value(r.fiveUsed, r.fiveResets, now)
  local week = M.value(r.weekUsed, r.weekResets, now)
  return {
    { label = "5 hour", value = five, resets = r.fiveResets, length = M.FIVE_HOURS,
      pace = M.elapsed(r.fiveResets, M.FIVE_HOURS, now), base = "primary", colour = M.colour("primary", five) },
    { label = "Weekly", value = week, resets = r.weekResets, length = M.WEEK,
      pace = M.elapsed(r.weekResets, M.WEEK, now), base = "tertiary", colour = M.colour("tertiary", week) },
  }
end

function M.percent(v)
  return tostring(math.floor(v * 100 + 0.5)) .. "%"
end

-- "Resets in 2h 10m" / "Window reset" / "" for a window.
function M.resetLine(w, now)
  local c = M.countdown(w.resets, now)
  if c == "" then return "" end
  if c == "reset" then return "Window reset" end
  return "Resets in " .. c
end

-- Where the pace mark stands, as the Claude app says it: "Now: 2h 14m of 5h", "Now: day 5 of 7"; "" when unknown.
function M.nowLine(w, now)
  if w.pace == nil then return "" end
  if w.length >= 86400 then
    local days = math.floor(w.length / 86400)
    return "Now: day " .. math.min(math.floor(w.pace * days) + 1, days) .. " of " .. days
  end
  local s = math.floor(w.pace * w.length)
  local h, m = math.floor(s / 3600), math.floor(s / 60) % 60
  local passed = h > 0 and (h .. "h " .. m .. "m") or (m .. "m")
  return "Now: " .. passed .. " of " .. math.floor(w.length / 3600) .. "h"
end

return M
