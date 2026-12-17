--!nonstrict
-- The top bar's glass: its exact shape (shape.luau) at alpha 1/255 on a layer the width of the monitor. desk/rules.lua
-- blurs this layer where alpha is above 0.002 (so only the shape), and draws it before Noctalia's panels, Spotlight
-- and the bar, which has its own blur off (config.toml compositor_blur = false). So the blur happens once, on an
-- untinted screen with the windows in it, and every tint goes on top of it: nothing blurs another surface's tint,
-- which is what drew a dark band where a panel or Spotlight met the bar.
local Shape = require("./shape.luau")

local FILL = "#00000001"   -- invisible (1/255), but above ignore_alpha so Hyprland blurs here
local NONE = "#00000000"

-- This monitor's width in logical px (the layer's units): pixelWidth / scaleFactor, else width.
local function screenWidth()
  local name = layer.outputName()
  for _, o in noctalia.outputs() or {} do
    if o.name == name or o.connector == name then
      if o.pixelWidth and o.scaleFactor and o.scaleFactor > 0 then return math.floor(o.pixelWidth / o.scaleFactor + 0.5) end
      if o.width and o.width > 0 then return math.floor(o.width + 0.5) end
    end
  end
  return nil
end

-- A corner cut: an r x r square holding a quarter circle of radius r around its corner (cx, cy: 0 or r) in `inside`
-- and the rest in `outside`, drawn as a circle 4r across with an r-wide border clipped to the square (a plugin box has
-- one radius and no concave corners).
local function cut(r, cx, cy, inside, outside)
  return ui.column({ width = r, height = r, clip = true }, {
    ui.row({ height = 4 * r }, {
      ui.column({ width = 4 * r, height = 4 * r, radius = 2 * r, fill = inside, border = outside, borderWidth = r,
                  translateX = cx - 2 * r, translateY = cy - 2 * r }, {}),
    }),
  })
end

-- b: the shape (shape.luau), nil for none.
local function paint(b)
  if b == nil or b.w <= 0 then
    layer.render(ui.column({ flexGrow = 1 }, {}))
    return
  end
  local r = b.r
  local fr = b.fr or r
  -- flares: the square beside each top corner, glass except the quarter circle around its outer bottom corner
  local function flare(side)
    if not b.flare or fr <= 0 then return ui.box({ width = fr, height = b.h }) end
    return ui.column({ width = fr, height = b.h }, {
      cut(fr, side == "left" and 0 or fr, fr, NONE, FILL),
      ui.box({ flexGrow = 1 }),
    })
  end
  local body = {}
  if b.h > r then table.insert(body, ui.box({ height = b.h - r, fill = FILL })) end
  if r > 0 then
    table.insert(body, ui.row({ height = r, align = "stretch" }, {
      cut(r, r, 0, FILL, NONE),
      ui.box({ flexGrow = 1, fill = FILL }),
      cut(r, 0, 0, FILL, NONE),
    }))
  end
  layer.render(ui.column({ flexGrow = 1, align = "stretch" }, {
    ui.box({ height = b.y }),
    ui.row({ height = b.h, align = "stretch" }, {
      ui.box({ width = b.x - fr }),
      flare("left"),
      ui.column({ width = b.w, align = "stretch" }, body),
      flare("right"),
      ui.box({ flexGrow = 1 }),
    }),
  }))
end

if noctalia.ext and noctalia.ext.barGeometry then
  -- yoake's Noctalia: the bar as drawn, and again whenever it changes (shown, hidden, re-laid out)
  local function fromShell(bars) paint(Shape.fromExt(bars, layer.outputName())) end
  noctalia.ext.watchBar(fromShell)
  noctalia.ext.barGeometry(fromShell)
else
  local w = screenWidth()
  paint(w and Shape.bar(noctalia.getSetting, w) or nil)
end
