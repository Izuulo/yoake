--!nonstrict
-- The top bar's shape as plain numbers (no Noctalia calls), so tests/glass_test.luau can check it. Noctalia draws the
-- bar as a body `margin_ends` in from each side and `margin_edge` down from the top, `thickness` tall, with its
-- bottom corners rounded and, with concave_edge_corners, its top corners flared out into the screen edge (both radius
-- `radius`). `get` reads a Noctalia setting (noctalia.getSetting). nil: no top bar to draw under (disabled, on another
-- edge, or hiding itself). yoake's Noctalia reports the bar as drawn (noctalia.ext.barGeometry): `fromExt` reads that
-- instead, and `height` sizes the layer from it.
local M = {}

function M.bar(get, screenW)
  local function s(key) return get("bar.default." .. key) end
  if s("enabled") == false or (s("position") or "top") ~= "top" then return nil end
  if s("auto_hide") == true or s("smart_auto_hide") == true then return nil end
  local thickness = tonumber(s("thickness")) or 34
  local ends = tonumber(s("margin_ends")) or 0
  local edge = tonumber(s("margin_edge")) or 0
  local r = tonumber(s("radius")) or 0
  r = math.max(0, math.min(r, math.floor(thickness / 2)))
  local w = math.max(0, screenW - 2 * ends)
  return {
    x = ends, y = edge, w = w, h = thickness, r = r,
    -- the top corners flare out only when the bar touches the screen edge
    flare = s("concave_edge_corners") ~= false and edge == 0 and ends >= r, fr = r,
  }
end

-- The top bar on `output` from noctalia.ext.barGeometry's list ("default" first), when it's shown and stays put.
local function topBar(bars, output)
  local found = nil
  for _, g in bars or {} do
    if g.position == "top" and (output == nil or g.output == output) and (found == nil or g.bar == "default") then
      found = g
    end
  end
  return found
end

-- Same shape as `bar`, from the shell's own numbers. `fr`: how far the flared top corners reach out (the shell narrows
-- them to the room beside the bar).
function M.fromExt(bars, output)
  local g = topBar(bars, output)
  if g == nil or g.autoHide or not g.visible then return nil end
  local h = g.height
  local r = math.max(0, math.min(g.radius.bottomLeft, math.floor(h / 2)))
  local flare = g.concave.topLeft and g.concave.topRight and g.radius.topLeft > 0
  return {
    x = g.x, y = g.y, w = g.width, h = h, r = r,
    flare = flare, fr = flare and math.min(g.radius.topLeft, math.floor(h / 2)) or r,
  }
end

-- The glass layer's height for every monitor (the lowest top bar's bottom edge); nil when no monitor has one to show.
function M.height(bars)
  local most = -1
  for _, g in bars or {} do
    local b = M.fromExt({ g }, nil)
    if b ~= nil then most = math.max(most, b.y + b.h) end
  end
  if most < 0 then return nil end
  return math.ceil(most)
end

return M
