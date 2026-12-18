--!nonstrict
-- The timers' list, pure (tests/timers_test.luau): what a timer is, how it reads in the bar, and the list's file.
-- A timer: { id, label, total (s), ends (unix s, while running), left (s, while paused) }.
local M = {}

M.MAX = 20
M.MAX_SECS = 7 * 86400

-- Seconds left at `now` (never below 0).
function M.left(t, now)
  if t.left then return math.max(0, t.left) end
  return math.max(0, (t.ends or now) - now)
end

function M.paused(t) return t.left ~= nil end

-- 0..1 of the timer gone by.
function M.progress(t, now)
  local total = math.max(t.total or 1, 1)
  return math.clamp(1 - M.left(t, now) / total, 0, 1)
end

-- "4:05", "1:02:09"; under 10 s still "0:09".
function M.clock(secs)
  secs = math.max(0, math.floor(secs + 0.5))
  local h, m, s = secs // 3600, (secs % 3600) // 60, secs % 60
  if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
  return string.format("%d:%02d", m, s)
end

-- "10 minutes", "1 hour 30 minutes", "45 seconds": a duration as words, for titles and notifications.
function M.words(secs)
  secs = math.max(0, math.floor(secs + 0.5))
  local h, m, s = secs // 3600, (secs % 3600) // 60, secs % 60
  local parts = {}
  local function add(n, one)
    if n > 0 then table.insert(parts, n .. " " .. one .. (n == 1 and "" or "s")) end
  end
  add(h, "hour")
  add(m, "minute")
  if h == 0 then add(s, "second") end
  if #parts == 0 then return "0 seconds" end
  return table.concat(parts, " ")
end

-- The running and paused timers, soonest first (paused ones after the running ones).
function M.sorted(list, now)
  local out = table.clone(list)
  table.sort(out, function(a, b)
    if M.paused(a) ~= M.paused(b) then return not M.paused(a) end
    local la, lb = M.left(a, now), M.left(b, now)
    if la ~= lb then return la < lb end
    return (a.id or 0) < (b.id or 0)
  end)
  return out
end

-- A timer's name in the bar and lists: its label, or its length.
function M.name(t)
  if t.label and t.label ~= "" then return t.label end
  return M.words(t.total or 0) .. " timer"
end

-- Drops anything malformed (a hand-edited or half-written file).
function M.normalize(raw)
  local out = {}
  if type(raw) ~= "table" then return out end
  for _, t in raw do
    if type(t) == "table" and type(t.id) == "number" and type(t.total) == "number" and t.total > 0
        and (type(t.ends) == "number" or type(t.left) == "number") then
      table.insert(out, {
        id = t.id, total = t.total, ends = type(t.ends) == "number" and t.ends or nil,
        left = type(t.left) == "number" and t.left or nil,
        label = type(t.label) == "string" and t.label:sub(1, 80) or "",
      })
    end
    if #out >= M.MAX then break end
  end
  return out
end

return M
