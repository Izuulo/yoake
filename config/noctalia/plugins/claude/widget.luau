--!nonstrict
-- Two rings in the bar for Claude's rate limits: 5 hour window (primary) and weekly (tertiary), error from 90%.
-- Side by side on a horizontal bar, stacked on a vertical one. Hover: both windows with their reset countdowns.
-- Click: the detail panel (panel.luau). Dimmed while no Claude Code session has reported.

local L = require("./limits.luau")

local RING = 16
local STROKE = 2.5

local function render()
  local now = os.time()
  local reading = L.current()
  local wins = L.windows(reading, now)

  local tip
  if reading then
    local lines = {}
    for _, w in wins do
      local c = L.countdown(w.resets, now)
      local tail = c == "" and "" or (c == "reset" and " · window reset" or " · resets in " .. c)
      table.insert(lines, w.label .. ": " .. L.percent(w.value) .. tail)
    end
    tip = table.concat(lines, "\n")
  else
    tip = "Claude limits\n" .. L.NO_DATA
  end
  barWidget.setTooltip(tip)

  local rings = {}
  for i, w in wins do
    rings[i] = ui.ring({
      key = w.label,
      progress = w.value,
      fill = w.colour,
      track = w.base .. "/0.18",
      thickness = STROKE,
      width = RING,
      height = RING,
    })
  end
  local container = barWidget.isVertical() and ui.column or ui.row
  barWidget.render(container({ gap = 4, align = "center", opacity = reading and 1 or 0.5 }, rings))
end

function update()
  noctalia.setUpdateInterval(5000)
  L.read(function() render() end)
  render()
end

function onClick()
  noctalia.togglePanel("yoake/claude:limits")
end
