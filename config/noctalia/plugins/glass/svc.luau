--!nonstrict
-- The bar's glass is always there: size its layer to the bar (margin_edge + thickness) and show it when Noctalia
-- starts this plugin. No top bar to sit under: nothing shown.
local Shape = require("./shape.luau")

local b = Shape.bar(noctalia.getSetting, 10000)
if b ~= nil then
  pcall(noctalia.layer.configure, "bar", { height = b.y + b.h })
  noctalia.layer.show("bar")
end
