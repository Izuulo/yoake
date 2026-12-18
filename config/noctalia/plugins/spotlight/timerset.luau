--!nonstrict
-- "> Timer": the card grows into a timer setter (layer.luau's renderTimer draws it, this module holds its state and
-- builds its body). A big H:MM:SS with the selected unit lit: ↑ ↓ change it, Tab moves to the next unit, the chevrons
-- and the presets are clickable. The bar names the timer; a length typed there ("10m tea") sets the time too. The
-- running timers sit underneath with pause and cancel. Enter starts it (yoake/timers). State is pure (tests).
local Timers = require("./timers.luau")

local M = {}

M.PRESETS = { 60, 180, 300, 600, 900, 1500, 1800, 2700, 3600 }
M.STEP = { 3600, 60, 5 }          -- what ↑ ↓ add on hours, minutes, seconds
M.MAX = 99 * 3600 + 59 * 60 + 59
M.DEFAULT = 300

local st = { secs = M.DEFAULT, unit = 2, label = "", typed = nil }

function M.start(secs)
  st = { secs = secs or M.DEFAULT, unit = 2, label = "", typed = nil }
end

function M.state() return st end

-- The bar's text: a length in it ("10m tea", "25 min", "3pm") sets the time and the rest is the name; else it's all
-- the name.
function M.setText(text, now)
  local p = text ~= "" and Timers.parse(text, now or os.time()) or nil
  if p and p.secs > 0 then
    st.secs, st.label, st.typed = math.min(p.secs, M.MAX), p.label, p.secs
  else
    st.label, st.typed = text, nil
  end
end

-- ↑ (dir 1) / ↓ (-1) on the selected unit; never below 0 or past 99:59:59. Changing it by hand drops "from what you
-- typed".
function M.adjust(dir, unit)
  unit = unit or st.unit
  st.secs = math.clamp(st.secs + dir * M.STEP[unit], 0, M.MAX)
  st.typed = nil
end

function M.nextUnit(dir)
  st.unit = ((st.unit - 1 + (dir or 1)) % 3) + 1
end

function M.setUnit(u) st.unit = u end

function M.preset(secs)
  st.secs, st.typed = secs, nil
end

-- { h, m, s } of the current length
function M.parts(secs)
  secs = secs or st.secs
  return { secs // 3600, (secs % 3600) // 60, secs % 60 }
end

function M.short(secs)
  if secs % 3600 == 0 then return (secs // 3600) .. "h" end
  if secs >= 3600 then return string.format("%dh%02d", secs // 3600, (secs % 3600) // 60) end
  return (secs // 60) .. "m"
end

-- Enter: starts it. -> true when there was a length to start.
function M.submit()
  if st.secs <= 0 then return false end
  Timers.send("add", tostring(st.secs), st.label ~= "" and st.label or nil)
  return true
end

-- ---- the body (ui.*) ----

M.W = 0   -- set by layer.luau: the card's width

local function unitBlock(i, value, env)
  local on = st.unit == i
  local text = i == 1 and tostring(value) or string.format("%02d", value)
  return ui.column({ key = "unit" .. i, align = "center", gap = 2 }, {
    ui.button({ glyph = "chevron-up", variant = "ghost", controlSize = "sm",
                onClick = env.click(function() M.setUnit(i); M.adjust(1, i) end) }),
    ui.row({ paddingH = 14, height = 74, radius = 14, align = "center", justify = "center",
             fill = on and "primary/0.16" or "on_surface/0.05",
             border = on and "primary/0.6" or nil, borderWidth = on and 1 or nil,
             onClick = env.click(function() M.setUnit(i) end) }, {
      ui.label({ text = text, fontSize = 48, fontFamily = env.font, fontWeight = "semibold",
                 color = on and "primary" or "on_surface" }),
    }),
    ui.button({ glyph = "chevron-down", variant = "ghost", controlSize = "sm",
                onClick = env.click(function() M.setUnit(i); M.adjust(-1, i) end) }),
    ui.label({ text = i == 1 and "hours" or (i == 2 and "minutes" or "seconds"), fontSize = 11, fontFamily = env.font,
               color = "on_surface_variant", opacity = 0.7 }),
  })
end

local function colon(env)
  return ui.column({ height = 74 + 34, justify = "center" }, {
    ui.label({ text = ":", fontSize = 40, fontFamily = env.font, color = "on_surface_variant", opacity = 0.6 }),
  })
end

-- -> body, its height. env: { font, click(fn) -> handler that redraws, running() -> timers, now }
function M.view(env)
  local p = M.parts()
  local kids = {}
  local h = 0
  table.insert(kids, ui.row({ key = "clock", gap = 10, align = "start", justify = "center" }, {
    unitBlock(1, p[1], env), colon(env), unitBlock(2, p[2], env), colon(env), unitBlock(3, p[3], env),
  }))
  h += 34 + 74 + 34 + 16
  local chips = {}
  for _, secs in M.PRESETS do
    local on = st.secs == secs
    table.insert(chips, ui.row({ key = "preset" .. secs, paddingH = 12, height = 30, radius = 15, align = "center",
                                 fill = on and "primary/0.9" or "on_surface/0.07",
                                 onClick = env.click(function() M.preset(secs) end) }, {
      ui.label({ text = M.short(secs), fontSize = 13, fontFamily = env.font,
                 color = on and "on_primary" or "on_surface" }),
    }))
  end
  table.insert(kids, ui.row({ key = "presets", gap = 8, justify = "center" }, chips))
  h += 30
  local note
  if st.secs <= 0 then
    note = "Set a length: ↑ ↓, a preset, or type one (10m tea)"
  elseif st.typed then
    note = "From what you typed: " .. Timers.words(st.secs) .. (st.label ~= "" and (" · “" .. st.label .. "”") or "")
  else
    note = Timers.words(st.secs) .. (st.label ~= "" and (" · “" .. st.label .. "”") or "")
  end
  table.insert(kids, ui.label({ key = "note", text = note, fontSize = 13, fontFamily = env.font,
                                color = "on_surface_variant", maxLines = 1, maxWidth = M.W - 60 }))
  h += 20
  local running = env.running()
  if #running > 0 then
    table.insert(kids, ui.box({ key = "sep", height = 1, fill = "outline/0.2" }))
    table.insert(kids, ui.label({ key = "rh", text = "RUNNING", fontSize = 11, fontFamily = env.font,
                                  fontWeight = "semibold", color = "on_surface_variant", opacity = 0.7 }))
    h += 1 + 16
    for i, t in running do
      if i > 4 then break end
      local paused = type(t.left) == "number"
      local left = paused and t.left or math.max(0, (t.ends or env.now) - env.now)
      local name = (type(t.label) == "string" and t.label ~= "") and t.label or (Timers.words(t.total or 0) .. " timer")
      table.insert(kids, ui.row({ key = "run" .. t.id, height = 32, gap = 10, align = "center" }, {
        ui.glyph({ name = paused and "player-pause" or "hourglass", size = 16, color = "on_surface_variant" }),
        ui.label({ text = name, fontSize = 14, fontFamily = env.font, color = "on_surface", maxLines = 1, flexGrow = 1 }),
        ui.label({ text = Timers.clock(left), fontSize = 14, fontFamily = env.font, fontWeight = "medium",
                   color = paused and "on_surface_variant" or "on_surface" }),
        ui.button({ glyph = paused and "player-play" or "player-pause", variant = "ghost", controlSize = "sm",
                    tooltip = paused and "Resume" or "Pause",
                    onClick = env.click(function() Timers.send("toggle", tostring(t.id)) end) }),
        ui.button({ glyph = "x", variant = "ghost", controlSize = "sm", tooltip = "Cancel",
                    onClick = env.click(function() Timers.send("cancel", tostring(t.id)) end) }),
      }))
      h += 32
    end
  end
  local gaps = #kids - 1
  h += gaps * 14 + 2 * 18
  return ui.column({ key = "timer", paddingH = 24, paddingV = 18, gap = 14, align = "stretch" }, kids), h
end

return M
