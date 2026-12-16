--!nonstrict
-- The Claude limits panel (click the rings in the bar): per window a label, the percentage, a bar in the ring's
-- colour with a mark where even use would be by now (stay left of it to last until the reset), and when it resets. Reads ari's usage.json itself on open, so it doesn't wait for the bar's next read.

local L = require("./limits.luau")

local function limit(w, now)
  local reset = L.resetLine(w, now)
  local pace = L.nowLine(w, now)
  return ui.column({ key = w.label, gap = 6 }, {
    ui.row({ align = "center" }, {
      ui.label({ text = w.label, color = "on_surface_variant", flexGrow = 1 }),
      ui.label({ text = L.percent(w.value), fontWeight = "medium" }),
    }),
    ui.progress({ progress = w.value, fill = w.colour, track = w.base .. "/0.18", radius = 3, height = 6,
                  marker = w.pace, markerColor = "on_surface" }),
    ui.row({ align = "center", visible = reset ~= "" or pace ~= "" }, {
      ui.label({ text = reset, color = "on_surface_variant/0.7", fontSize = 12, flexGrow = 1 }),
      ui.label({ text = pace, color = "on_surface_variant/0.7", fontSize = 12, visible = pace ~= "" }),
    }),
  })
end

local function render()
  local now = os.time()
  local reading = L.current()
  local children = { ui.label({ text = "Claude limits", fontSize = 15, fontWeight = "medium" }) }
  for _, w in L.windows(reading, now) do
    table.insert(children, limit(w, now))
  end
  if not reading then
    table.insert(children, ui.label({ text = L.NO_DATA, color = "on_surface_variant", maxLines = 2 }))
  end
  panel.render(ui.column({ gap = 16 }, children))
end

function onOpen()
  render()
  L.read(function() render() end)
end

function update()
  noctalia.setUpdateInterval(5000)
  L.read(function() render() end)
end
