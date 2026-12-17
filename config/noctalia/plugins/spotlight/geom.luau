--!nonstrict
-- Where Spotlight's card sits and how its flares are cut, as plain numbers (no Noctalia calls), so tests/spotlight_test.luau
-- can check them. layer.luau draws from these.
local M = {}

-- The card's top: the top bar's bottom edge, in logical px from the top of the monitor. `get` reads a Noctalia setting
-- (noctalia.getSetting). The bar's surface is taller than the bar (its shadow hangs below it), so the edge comes from
-- the settings, not from the surface: margin_edge (its distance from the screen edge) plus thickness. No top bar
-- (disabled, auto-hidden or on another edge): 0, the card hangs from the top of the screen.
function M.barBottom(get)
  local function setting(key) return get("bar.default." .. key) end
  if setting("enabled") == false or setting("position") ~= "top" then return 0 end
  if setting("auto_hide") == true or setting("smart_auto_hide") == true then return 0 end
  local thickness = tonumber(setting("thickness")) or 34   -- Noctalia's default (Style::barThicknessDefault)
  local edge = tonumber(setting("margin_edge")) or 0
  return math.max(0, math.floor(edge + thickness + 0.5))
end

-- The top bar's shape, as Noctalia draws it (and yoake/glass's shape.luau blurs it): a body `margin_ends` in from each
-- side and `margin_edge` down, `thickness` tall, bottom corners rounded and, with concave_edge_corners on a bar touching
-- the screen edge, top corners flared out into it (both `radius`, at most half the thickness). Spotlight dims around
-- it, so the screen beside the bar dims with the rest. nil: no top bar (same cases as barBottom).
function M.barShape(get, screenW)
  if M.barBottom(get) == 0 then return nil end
  local function setting(key) return get("bar.default." .. key) end
  local thickness = tonumber(setting("thickness")) or 34
  local ends = tonumber(setting("margin_ends")) or 0
  local edge = tonumber(setting("margin_edge")) or 0
  local r = math.max(0, math.min(tonumber(setting("radius")) or 0, math.floor(thickness / 2)))
  return {
    x = ends, y = edge, w = math.max(0, screenW - 2 * ends), h = thickness, r = r,
    flare = setting("concave_edge_corners") ~= false and edge == 0 and ends >= r,
  }
end

-- Floating (no bar to hang from: Spotlight Settings → Position, or over a fullscreen window): the card's top, in the
-- upper part of the screen as Raycast's window, a little under a fifth of the way down.
function M.floatTop(screenH)
  return math.max(24, math.floor(screenH * 0.18 + 0.5))
end

-- The flares' radius while the card unfolds: the full radius once the card is that tall, until then its height, so a
-- card a few px tall doesn't hang 18 px flares beside it.
function M.flareRadius(visibleH, radius)
  return math.max(0, math.min(radius, math.floor(visibleH + 0.5)))
end

-- The layer's columns: dim | flare | card | flare | dim. All whole px (a half px between two dim boxes shows as a
-- line), with the left one taking the odd px. The middle column is the card plus a flare's room each side.
function M.columns(screenW, cardW, radius)
  local mid = math.floor(cardW + 0.5) + 2 * radius
  local left = math.max(0, math.floor((screenW - mid) / 2))
  return { left = left, mid = mid, right = math.max(0, screenW - mid - left) }
end

-- A corner cut: a square r x r holding a quarter circle of radius r around one of its corners (cx, cy: 0 or r) in one
-- colour and the rest of the square in another. Drawn with Noctalia's plain rounded box, since a plugin box has one
-- radius and no concave corners: a circle 4r across with an r-wide border, its fill the quarter circle's colour and
-- its border the rest's. The border's inner edge is a circle of radius r (the box's radius minus the border width),
-- and the whole square is within r * sqrt(2) < 2r of the centre, so clipped to the square it is exactly the cut.
-- Returns the circle's size, radius and border width and its offset from the square's top-left.
function M.cut(r, cx, cy)
  return { size = 4 * r, radius = 2 * r, border = r, x = cx - 2 * r, y = cy - 2 * r }
end

-- A flare beside the card's top corner (side "left" or "right"): glass in the square except the quarter circle around
-- its outer bottom corner, which is dimmed like the screen. That curves the card's side into the bar.
function M.flare(r, side)
  return M.cut(r, side == "left" and 0 or r, r)
end

-- The card's rounded bottom corner (side "left" or "right"): glass in the quarter circle around the square's inner top
-- corner, dimmed outside it.
function M.bottomCorner(r, side)
  return M.cut(r, side == "left" and r or 0, 0)
end

-- A corner with a line along its curve: a square s x s, around (cx, cy) the colour `inside` out to radius a, the line
-- from a to b, the colour `outside` beyond b. Two circles that never overlap (the colours are see-through, so one
-- over another shows as a lighter patch): a clear one 4s across whose border paints everything past b, as M.cut, and
-- `inner`, radius b, its border the line (a to b) and its fill the inside. Returns the outer circle as M.cut does and
-- `inner`'s size, radius, border width and top-left offset from the square's.
function M.ring(s, cx, cy, a, b)
  return {
    size = 4 * s, radius = 2 * s, border = 2 * s - b, x = cx - 2 * s, y = cy - 2 * s,
    inner = { size = 2 * b, radius = b, border = b - a, x = cx - b, y = cy - b },
  }
end

-- The card's outline: the colour of Hyprland's border on the focused window (desk/look.lua: primary #c6c6c6), drawn
-- just inside the card's glass so it follows the card's corners and its flares into the bar. 1 px, not Hyprland's 2:
-- all the way round a small card over the dimmed screen, 2 px read heavier than a window's border (owner, 2026-12-17).
M.LINE = 1

-- A flare with the line along its curve, on the glass side: dim in the quarter circle (radius r), the line just past it.
-- It meets the card's own side line at the bottom and runs off into the bar at the top.
function M.flareRing(r, side, line)
  return M.ring(r, side == "left" and 0 or r, r, r, r + line)
end

-- A rounded corner of the card with the line along it, inside the glass: glass out to r - line, then the line, then
-- the dim. (cx, cy): the corner's centre, as for M.cut.
function M.cornerRing(r, cx, cy, line)
  return M.ring(r, cx, cy, math.max(0, r - line), r)
end

-- A colour's brightness with none of its hue: "#RRGGBB" in, "#GGGGGG" out (Rec. 709 luma); nil for anything else.
-- Spotlight's fade (card.luau) is the surface made neutral this way.
function M.neutral(hex)
  if type(hex) ~= "string" then return nil end
  local r, g, b = hex:match("^#(%x%x)(%x%x)(%x%x)")
  if r == nil then return nil end
  local y = math.floor(0.2126 * tonumber(r, 16) + 0.7152 * tonumber(g, 16) + 0.0722 * tonumber(b, 16) + 0.5)
  return string.format("#%02x%02x%02x", y, y, y)
end

return M
