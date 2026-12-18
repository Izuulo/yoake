--!nonstrict
-- Timers (in plain search): "timer 10m tea", "25 min", "tea 1h30m", "timer 3pm", "timer at 15:30 call mum" offer to
-- start a countdown; Enter starts it in yoake/timers (its widget shows it in the bar, and it rings when it's done).
-- "timer" (or "timers") alone lists the running ones: Enter pauses or resumes one, Ctrl+Enter cancels it.
local M = { id = "timers", section = "Timers", global = true }

local UNITS = {
  s = 1, sec = 1, secs = 1, second = 1, seconds = 1,
  m = 60, min = 60, mins = 60, minute = 60, minutes = 60,
  h = 3600, hr = 3600, hrs = 3600, hour = 3600, hours = 3600,
}
local KEYWORDS = { timer = true, countdown = true, ["set"] = true, start = true, ["for"] = true, ["in"] = true }

-- "10m", "1h30m", "1.5h", "90s" in one word -> seconds, or nil
local function compact(w)
  local total, rest = 0, w
  while rest ~= "" do
    local n, unit, after = rest:match("^(%d+%.?%d*)(%a+)(.*)$")
    if not n or not UNITS[unit] then return nil end
    total += tonumber(n) * UNITS[unit]
    rest = after
  end
  return total > 0 and total or nil
end

-- A clock time ("3pm", "3:30pm", "15:30", "at 9") -> seconds from now until it next comes round, or nil.
-- now: unix seconds. Pure but for os.date.
local function untilClock(w, ampm, now)
  local h, m = w:match("^(%d%d?):(%d%d)$")
  if not h then
    h, m = w:match("^(%d%d?)$"), "0"
  end
  if not h then return nil end
  h, m = tonumber(h), tonumber(m)
  if m > 59 then return nil end
  if ampm then
    if h < 1 or h > 12 then return nil end
    if ampm == "pm" and h < 12 then h += 12 end
    if ampm == "am" and h == 12 then h = 0 end
  elseif h > 23 then
    return nil
  end
  local t = os.date("*t", now)
  local secsNow = t.hour * 3600 + t.min * 60 + t.sec
  local target = h * 3600 + m * 60
  local d = target - secsNow
  if d <= 0 then d += 86400 end
  return d
end

-- term -> { secs, label, keyword (the word "timer" was there), at (a clock time, shown as typed) } or nil. Pure but
-- for os.date (clock times).
function M.parse(term, now)
  local words = {}
  for w in term:lower():gmatch("%S+") do table.insert(words, w) end
  if #words == 0 then return nil end
  local keyword, secs, at, bare = false, 0, nil, nil
  local label = {}
  local orig = {}
  for w in term:gmatch("%S+") do table.insert(orig, w) end
  local i = 1
  while i <= #words do
    local w = words[i]
    local used = false
    if w == "timer" or w == "countdown" or w == "timers" then
      keyword = true
      used = true
    elseif (w == "at" or w == "until") and words[i + 1] and not at then
      local nxt, ampm = words[i + 1], nil
      local body, suffix = nxt:match("^([%d:]+)(%a%a)$")
      if suffix == "am" or suffix == "pm" then nxt, ampm = body, suffix
      elseif words[i + 2] == "am" or words[i + 2] == "pm" then ampm = words[i + 2] end
      local d = untilClock(nxt, ampm, now)
      if d then
        at, secs = orig[i + 1] .. ((ampm and not suffix) and (" " .. orig[i + 2]) or ""), d
        i += (ampm and not suffix) and 2 or 1
        used = true
      end
    elseif not at and w:match("^[%d:]+[ap]m$") then
      local body, ampm = w:match("^([%d:]+)([ap]m)$")
      local d = untilClock(body, ampm, now)
      if d then at, secs, used = orig[i], d, true end
    elseif not at and w:match("^%d%d?:%d%d$") then
      local d = untilClock(w, nil, now)
      if d then at, secs, used = orig[i], d, true end
    elseif not at and compact(w) then
      secs += compact(w)
      used = true
    elseif not at and w:match("^%d+%.?%d*$") and words[i + 1] and UNITS[words[i + 1]] then
      secs += tonumber(w) * UNITS[words[i + 1]]
      i += 1
      used = true
    elseif not at and (w == "an" or w == "a") and words[i + 1] and (words[i + 1] == "hour" or words[i + 1] == "minute") then
      secs += UNITS[words[i + 1]]
      i += 1
      used = true
    elseif not at and w == "half" and words[i + 1] == "an" and words[i + 2] == "hour" then
      secs += 1800
      i += 2
      used = true
    elseif not at and w:match("^%d+$") and bare == nil then
      bare = tonumber(w)   -- "timer 5": minutes, when nothing else says how long
      used = true
    elseif KEYWORDS[w] and #label == 0 then
      used = true   -- "set a timer for 10m": the filler words before the label
    end
    if not used then table.insert(label, orig[i]) end
    i += 1
  end
  if bare then
    if keyword and secs == 0 then
      secs = bare * 60
    else
      table.insert(label, 1, tostring(bare))   -- a number that wasn't a length: part of the name
    end
  end
  -- "a" / "for" / "in" left at the very start or end of the label ("set a timer for 10m") are filler, not a name
  while label[1] and (label[1]:lower() == "a" or label[1]:lower() == "for") do table.remove(label, 1) end
  while label[#label] and (label[#label]:lower() == "for" or label[#label]:lower() == "a" or label[#label]:lower() == "in") do table.remove(label) end
  secs = math.floor(secs + 0.5)
  if secs <= 0 or secs > 7 * 86400 then
    return keyword and { secs = 0, label = table.concat(label, " "), keyword = true } or nil
  end
  return { secs = secs, label = table.concat(label, " "), keyword = keyword, at = at }
end

-- "10 minutes", "1 hour 30 minutes"
function M.words(secs)
  local h, m, s = secs // 3600, (secs % 3600) // 60, secs % 60
  local parts = {}
  local function add(n, one)
    if n > 0 then table.insert(parts, n .. " " .. one .. (n == 1 and "" or "s")) end
  end
  add(h, "hour")
  add(m, "minute")
  if h == 0 then add(s, "second") end
  return table.concat(parts, " ")
end

local function clock(secs)
  secs = math.max(0, secs)
  local h, m, s = secs // 3600, (secs % 3600) // 60, secs % 60
  if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
  return string.format("%d:%02d", m, s)
end

-- yoake/timers keeps its list in its own data folder, next to this plugin's
local function running()
  local dir = noctalia.pluginDataDir()
  if not dir then return {} end
  local path = dir .. "/../timers/timers.json"
  if not noctalia.fileExists(path) then return {} end
  local ok, list = pcall(noctalia.json.decode, noctalia.readFile(path) or "")
  return (ok and type(list) == "table") and list or {}
end

local function send(...)
  noctalia.runAsync({ "noctalia", "msg", "plugin", "yoake/timers:svc", "all", ... })
end

function M.query(term, done)
  local now = os.time()
  local p = M.parse(term, now)
  local rows = {}
  if p and p.secs > 0 then
    local what = p.at and ("until " .. p.at) or M.words(p.secs)
    local title = "Start " .. (p.at and "a timer " .. what or (what .. " timer"))
    if p.label ~= "" then title ..= ": " .. p.label end
    local sub = p.at and ("Rings in " .. M.words(p.secs)) or "Timer"
    -- with "timer" typed it's what was meant; a bare "10m" only leads when nothing matches better
    table.insert(rows, { id = "start", secs = p.secs, label = p.label, title = title, subtitle = sub,
                         glyph = "hourglass", score = p.keyword and 0.98 or 0.8, primary = "Start Timer" })
  end
  if p and p.keyword then
    for _, t in running() do
      if type(t) == "table" and type(t.id) == "number" then
        local paused = type(t.left) == "number"
        local left = paused and t.left or math.max(0, (t.ends or now) - now)
        local name = (type(t.label) == "string" and t.label ~= "") and t.label or (M.words(t.total or 0) .. " timer")
        table.insert(rows, { id = "timer:" .. t.id, timerId = t.id, paused = paused,
                             title = name .. "  ·  " .. clock(left) .. (paused and "  (paused)" or ""),
                             subtitle = (paused and "Enter resumes" or "Enter pauses") .. " · Ctrl+Enter cancels",
                             glyph = paused and "player-pause" or "hourglass", score = 0.9 - left / 1e7,
                             primary = paused and "Resume" or "Pause" })
      end
    end
    if #rows == 0 then
      table.insert(rows, { id = "", title = "Type how long: timer 10m tea, timer 1h30m, timer 3pm",
                           glyph = "hourglass" })
    end
  end
  done(rows)
end

function M.activate(row, alt)
  if row.id == "start" then
    send("add", tostring(row.secs), row.label ~= "" and row.label or nil)
  elseif row.timerId then
    send(alt and "cancel" or "toggle", tostring(row.timerId))
  end
end

function M.actions(row)
  if row.timerId then
    return { { id = "cancel", title = "Cancel Timer", glyph = "x", key = "Ctrl+Enter" } }
  end
  return {}
end

function M.runAction(row, id)
  if id == "cancel" and row.timerId then send("cancel", tostring(row.timerId)) end
end

return M
