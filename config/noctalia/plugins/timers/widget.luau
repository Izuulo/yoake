--!nonstrict
-- The timers in the bar: each one as a ring (how much of it has gone by) and its countdown, side by side, soonest
-- first (up to four, then "+2"). Hidden while there are none. Hover lists them all; click opens the panel (pause, cancel); right-click
-- pauses or resumes the soonest. Start one from Spotlight: "timer 10m tea".
local Store = require("./store.luau")

local SHOWN = 4   -- timers drawn in the bar; the rest are "+N" (all of them in the tooltip and the panel)

local function list()
  local s = noctalia.state.get("timers")
  if type(s) ~= "table" or type(s.list) ~= "table" then return {} end
  return s.list
end

local function render()
  local now = os.time()
  local ts = Store.sorted(list(), now)
  if #ts == 0 then
    barWidget.setVisible(false)
    noctalia.setUpdateInterval(5000)
    return
  end
  barWidget.setVisible(true)
  noctalia.setUpdateInterval(1000)
  local lines = {}
  for _, t in ts do
    table.insert(lines, Store.name(t) .. "  " .. Store.clock(Store.left(t, now)) .. (Store.paused(t) and "  (paused)" or ""))
  end
  barWidget.setTooltip(table.concat(lines, "\n"))

  -- one ring (and, in a horizontal bar, its countdown) per timer, soonest first; past SHOWN, "+N" for the rest
  local vertical = barWidget.isVertical()
  local kids = {}
  for i, t in ts do
    if i > SHOWN then break end
    local paused = Store.paused(t)
    local parts = {
      ui.ring({ key = "ring", progress = Store.progress(t, now), fill = paused and "on_surface_variant" or "primary",
                track = "on_surface/0.18", thickness = 2.5, width = 16, height = 16 }),
    }
    if not vertical then
      table.insert(parts, ui.label({ key = "left", text = Store.clock(Store.left(t, now)), fontWeight = "medium",
                                     color = paused and "on_surface_variant" or "on_surface" }))
    end
    table.insert(kids, ui.row({ key = "t" .. t.id, gap = 6, align = "center" }, parts))
  end
  if #ts > SHOWN then
    table.insert(kids, ui.label({ key = "more", text = "+" .. (#ts - SHOWN), fontSize = 11, color = "on_surface_variant" }))
  end
  local container = barWidget.isVertical() and ui.column or ui.row
  barWidget.render(container({ gap = vertical and 6 or 12, align = "center" }, kids))
end

function update()
  render()
end

if noctalia.state.watch then
  noctalia.state.watch("timers", function(_v) render() end)
end

function onClick()
  noctalia.togglePanel("yoake/timers:list")
end

function onRightClick()
  local ts = Store.sorted(list(), os.time())
  if ts[1] then
    noctalia.runAsync({ "noctalia", "msg", "plugin", "yoake/timers:svc", "all", "toggle", tostring(ts[1].id) })
  end
end
