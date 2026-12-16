--!nonstrict
-- The bar's glass is always there: size its layer to the bar (margin_edge + thickness) and show it when Noctalia
-- starts this plugin. No top bar to sit under: nothing shown.
local Shape = require("./shape.luau")

local b = Shape.bar(noctalia.getSetting, 10000)
if b ~= nil then
  pcall(noctalia.layer.configure, "bar", { height = b.y + b.h })
  noctalia.layer.show("bar")
end

-- `noctalia msg plugin yoake/glass:svc all relayer`: a trip to the overlay layer and back. Hyprland decides again on
-- every layer change whether a top layer may draw over a fullscreen window, so this follows the bar the same way
-- (desk/binds.lua: Spotlight over a fullscreen window does `bar-layer-set overlay`, then `top`, for the bar).
function onIpc(event, _payload)
  if event == "relayer" and b ~= nil then
    pcall(noctalia.layer.configure, "bar", { layer = "overlay" })
    pcall(noctalia.layer.configure, "bar", { layer = "top" })
  end
end
