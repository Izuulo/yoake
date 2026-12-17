--!nonstrict
-- The bar's glass is always there: size its layer to the bar (margin_edge + thickness) and show it when Noctalia
-- starts this plugin. No top bar to sit under: nothing shown. In yoake's Noctalia the size comes from the bar as drawn
-- (noctalia.ext.barGeometry) and follows it.
local Shape = require("./shape.luau")

local height = nil -- the layer's height while shown

local function apply(h)
  if h == height then return end
  if h == nil then
    noctalia.layer.hide("bar")
  else
    pcall(noctalia.layer.configure, "bar", { height = h })
    if height == nil then noctalia.layer.show("bar") end
  end
  height = h
end

if noctalia.ext and noctalia.ext.barGeometry then
  local function fromShell(bars) apply(Shape.height(bars)) end
  noctalia.ext.watchBar(fromShell)
  noctalia.ext.barGeometry(fromShell)
else
  local b = Shape.bar(noctalia.getSetting, 10000)
  if b ~= nil then apply(b.y + b.h) end
end

-- `noctalia msg plugin yoake/glass:svc all relayer`: a trip to the overlay layer and back. Hyprland decides again on
-- every layer change whether a top layer may draw over a fullscreen window, so this follows the bar the same way
-- (desk/binds.lua: Spotlight over a fullscreen window does `bar-layer-set overlay`, then `top`, for the bar).
function onIpc(event, _payload)
  if event == "relayer" and height ~= nil then
    pcall(noctalia.layer.configure, "bar", { layer = "overlay" })
    pcall(noctalia.layer.configure, "bar", { layer = "top" })
  end
end
