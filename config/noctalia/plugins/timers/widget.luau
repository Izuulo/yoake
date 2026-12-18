--!nonstrict
-- The timers in the bar: the soonest one as a ring (how much of it has gone by) and its countdown, "+2" when more are
-- running. Hidden while there are none. Hover lists them all; click opens the panel (pause, cancel); right-click
-- pauses or resumes the soonest. Start one from Spotlight: "timer 10m tea".
local Store = require("./store.luau")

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
  local first = ts[1]
  local paused = Store.paused(first)

  local lines = {}
  for _, t in ts do
    table.insert(lines, Store.name(t) .. "  " .. Store.clock(Store.left(t, now)) .. (Store.paused(t) and "  (paused)" or ""))
  end
  barWidget.setTooltip(table.concat(lines, "\n"))

  local kids = {
    ui.ring({ key = "ring", progress = Store.progress(first, now), fill = paused and "on_surface_variant" or "primary",
              track = "on_surface/0.18", thickness = 2.5, width = 16, height = 16 }),
  }
  if not barWidget.isVertical() then
    table.insert(kids, ui.label({ key = "left", text = Store.clock(Store.left(first, now)), fontWeight = "medium",
                                  color = paused and "on_surface_variant" or "on_surface" }))
    if #ts > 1 then
      table.insert(kids, ui.label({ key = "more", text = "+" .. (#ts - 1), fontSize = 11, color = "on_surface_variant" }))
    end
  end
  local container = barWidget.isVertical() and ui.column or ui.row
  barWidget.render(container({ gap = 6, align = "center" }, kids))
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
