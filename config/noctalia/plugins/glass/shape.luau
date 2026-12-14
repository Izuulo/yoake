--!nonstrict
-- The top bar's shape as plain numbers (no Noctalia calls), so tests/glass_test.luau can check it. Noctalia draws the
-- bar as a body `margin_ends` in from each side and `margin_edge` down from the top, `thickness` tall, with its
-- bottom corners rounded and, with concave_edge_corners, its top corners flared out into the screen edge (both radius
-- `radius`). `get` reads a Noctalia setting (noctalia.getSetting). nil: no top bar to draw under (disabled, on another
-- edge, or hiding itself).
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
    flare = s("concave_edge_corners") ~= false and edge == 0 and ends >= r,
  }
end

return M
