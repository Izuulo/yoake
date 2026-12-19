--!nonstrict
-- Wallpapers being widened or upscaled: the newest job's progress as a ring, "Widening 40%", "+1" when more run.
-- Hidden while none runs. Hover lists them all.
local J = require("./jobs.luau")

local function render()
  local now = os.time()
  local jobs = J.read(now)
  if #jobs == 0 then
    barWidget.setVisible(false)
    noctalia.setUpdateInterval(2000)
    return
  end
  barWidget.setVisible(true)
  noctalia.setUpdateInterval(500)
  local first = jobs[1]
  local p = J.progress(first, now)

  local lines = {}
  for _, j in jobs do
    table.insert(lines, J.verb(j) .. " " .. j.title .. "  " .. J.percent(J.progress(j, now)))
  end
  barWidget.setTooltip(table.concat(lines, "\n"))

  local kids = {
    ui.ring({ key = "ring", progress = p, fill = "primary", track = "on_surface/0.18", thickness = 2.5,
              width = 16, height = 16 }),
  }
  if not barWidget.isVertical() then
    table.insert(kids, ui.label({ key = "what", text = J.verb(first) .. " " .. J.percent(p), fontWeight = "medium",
                                  color = "on_surface" }))
    if #jobs > 1 then
      table.insert(kids, ui.label({ key = "more", text = "+" .. (#jobs - 1), fontSize = 11, color = "on_surface_variant" }))
    end
  end
  local container = barWidget.isVertical() and ui.column or ui.row
  barWidget.render(container({ gap = 6, align = "center" }, kids))
end

function update()
  render()
end
