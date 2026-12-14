--!nonstrict
-- yoake/glass's bar shape (config/noctalia/plugins/glass/shape.luau), with the plain luau binary.
-- Run: luau tests/glass_test.luau  (tests/run.sh runs it when luau is installed)
local Shape = require("../config/noctalia/plugins/glass/shape")

local failures = 0
local function check(name, cond)
  if not cond then
    failures += 1
    print("FAIL: " .. name)
  end
end
local function getter(t) return function(key) return t[key:gsub("^bar%.default%.", "")] end end

-- this desktop's bar: 100 in from each side, 34 tall, radius 11, flared top corners
local live = { position = "top", thickness = 34, margin_ends = 100, margin_edge = 0, radius = 11,
               concave_edge_corners = true }
local b = Shape.bar(getter(live), 2560)
check("live bar: body", b ~= nil and b.x == 100 and b.y == 0 and b.w == 2360 and b.h == 34 and b.r == 11)
check("live bar: flared top corners", b ~= nil and b.flare == true)
local v = Shape.bar(getter(live), 1440)
check("vertical monitor: same margins", v ~= nil and v.w == 1240)

-- defaults when settings are missing
local d = Shape.bar(getter({}), 1920)
check("defaults: a top bar, 34 tall, full width", d ~= nil and d.h == 34 and d.x == 0 and d.w == 1920 and d.r == 0)

-- no top bar to draw under
check("disabled", Shape.bar(getter({ enabled = false }), 1920) == nil)
check("bottom bar", Shape.bar(getter({ position = "bottom" }), 1920) == nil)
check("auto-hidden", Shape.bar(getter({ auto_hide = true }), 1920) == nil)
check("smart auto-hide", Shape.bar(getter({ smart_auto_hide = true }), 1920) == nil)

-- flares only where the bar touches the screen edge, and only with concave corners
check("no flare with a gap above", Shape.bar(getter({ margin_edge = 6, margin_ends = 100, radius = 11 }), 1920).flare == false)
check("no flare when turned off",
      Shape.bar(getter({ margin_ends = 100, radius = 11, concave_edge_corners = false }), 1920).flare == false)
check("no flare without room beside the bar", Shape.bar(getter({ margin_ends = 4, radius = 11 }), 1920).flare == false)

-- the radius never exceeds half the bar
check("radius capped at half the thickness", Shape.bar(getter({ thickness = 20, radius = 30 }), 1920).r == 10)

if failures > 0 then
  error(failures .. " glass test(s) failed")
end
print("glass tests: ok")
