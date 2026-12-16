--!nonstrict
-- Claude Code's rate limits (5 hour + weekly window), shared by the bar rings and the panel.
-- Claude Code hands them to its statusline and ari keeps the newest copy per session in
-- ${XDG_STATE_HOME:-~/.local/state}/ari/sessions/<id>/usage.json; the newest file wins. The numbers move while a
-- session is open and stay at the last value otherwise. Same source and rules as tsukiyo's ClaudeLimits.qml.

local M = {}

-- Luau can't list a directory, so the shell picks the newest file.
local READ = 'f=$(ls -t "${XDG_STATE_HOME:-$HOME/.local/state}"/ari/sessions/*/usage.json 2>/dev/null | head -n1);'
  .. ' [ -n "$f" ] && cat "$f"'

M.NO_DATA = "No Claude Code session has reported yet."

-- The last good reading: { fiveUsed, fiveResets, weekUsed, weekResets } (0..1, unix seconds, 0 = unknown), or nil.
-- A file that doesn't parse keeps it; a file with no rate limits (or no file) clears it.
local current = nil
local seq = 0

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

-- Read the newest usage.json and call cb(reading or nil). Only the latest read's answer counts.
function M.read(cb)
  seq += 1
  local mine = seq
  noctalia.runAsync(READ, function(result)
    if mine ~= seq then return end
    local reading, why = M.parse(result and result.stdout)
    if reading then
      current = reading
    elseif why == "none" then
      current = nil
    end
    cb(current)
  end)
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
