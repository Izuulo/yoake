--!nonstrict
-- "> Timer": the card grows into a timer setter (layer.luau's renderTimer draws it; this module holds its state and
-- builds its body). One row, HH : MM : SS, three fields you type into: hours, Tab, minutes, Tab, seconds, Enter.
-- Tab (or ← →) moves between them; Tab after the seconds goes to the bar, which names the timer
-- (optional). ↑ ↓ nudge the field you're in. Enter
-- starts it (yoake/timers). The state is pure (tests/timers_test.luau).
local Timers = require("./timers.luau")

local M = {}

M.NAME = 4                         -- the fourth Tab stop: the bar
M.MAX = 99 * 3600 + 59 * 60 + 59

-- shown: the digits a field shows after it was remade to drop what isn't one (nil: its number, zero-padded)
local st = { h = 0, m = 0, s = 0, unit = 1, label = "", gen = 0, shown = nil }

function M.start()
  st = { h = 0, m = 0, s = 0, unit = 1, label = "", gen = 0, shown = nil }
end

function M.state() return st end

function M.secs()
  return math.min(st.h * 3600 + st.m * 60 + st.s, M.MAX)
end

local FIELDS = { "h", "m", "s" }

-- What was typed into field i: digits only, the last two. -> the number now in it, and whether the field shows
-- something else (a letter, a third digit): then it's remade showing just those digits, the caret at the end.
function M.type(i, raw)
  raw = tostring(raw or "")
  local digits = raw:gsub("%D", ""):sub(-2)
  st[FIELDS[i]] = tonumber(digits) or 0
  st.unit = i
  local remake = digits ~= raw
  if remake then
    st.shown = digits
    st.gen += 1
  end
  return st[FIELDS[i]], remake
end

function M.setLabel(text)
  st.label = text or ""
end

-- Tab: hours → minutes → seconds → name → hours. gen changes so the fields are made anew, the current one focused.
function M.nextUnit()
  st.unit = (st.unit % M.NAME) + 1
  st.shown = nil
  st.gen += 1
end

-- ← (dir -1) / → (1) between hours, minutes and seconds, no wrapping; → from seconds goes to the name.
function M.move(dir)
  local u = st.unit
  if u == M.NAME then return end
  local to = math.clamp(u + dir, 1, M.NAME)
  if to ~= u then
    st.unit = to
    st.shown = nil
    st.gen += 1
  end
end

-- ↑ ↓ in a field: one more or less, kept to 0..99 (hours) or 0..59.
function M.adjust(dir)
  local i = st.unit
  if i > 3 then return end
  local top = i == 1 and 99 or 59
  st[FIELDS[i]] = math.clamp(st[FIELDS[i]] + dir, 0, top)
  st.shown = nil
  st.gen += 1
end

-- Enter: starts it. -> true when there was a length to start.
function M.submit()
  local secs = M.secs()
  if secs <= 0 then return false end
  Timers.send("add", tostring(secs), st.label ~= "" and st.label or nil)
  return true
end

-- ---- the body (ui.*) ----

-- -> body, its height. env: { font, submit, change(i, text) }
function M.view(env)
  local kids = {}
  local function field(i, unitName)
    local on = st.unit == i
    local v = st[FIELDS[i]]
    local fixed = on and st.shown ~= nil   -- remade after a non-digit: its digits as typed, caret after them
    return ui.column({ key = "f" .. i, align = "center", gap = 6 }, {
      ui.row({ height = 72, paddingH = 12, radius = 14, align = "center", justify = "center",
               fill = on and "primary/0.14" or "on_surface/0.05" }, {
        ui.input({ key = "t" .. i .. ":" .. st.gen,
                   value = fixed and st.shown or (v > 0 and string.format("%02d", v) or ""),
                   placeholder = "00", fontSize = 40, frameVisible = false, width = 74,
                   focus = on or nil, selectAll = (on and not fixed) or nil,
                   onChange = function(t) env.change(i, t) end, onSubmit = env.submit }),
      }),
      ui.label({ text = unitName, fontSize = 11, fontFamily = env.font, color = on and "primary" or "on_surface_variant",
                 opacity = on and 1 or 0.7 }),
    })
  end
  local function colon()
    return ui.column({ height = 72, justify = "center" }, {
      ui.label({ text = ":", fontSize = 36, fontFamily = env.font, color = "on_surface_variant", opacity = 0.5 }),
    })
  end
  table.insert(kids, ui.row({ key = "clock", gap = 10, align = "start", justify = "center" }, {
    field(1, "hours"), colon(), field(2, "minutes"), colon(), field(3, "seconds"),
  }))
  return ui.column({ key = "timer", paddingV = 22, align = "stretch" }, kids), 72 + 6 + 14 + 44
end

return M
