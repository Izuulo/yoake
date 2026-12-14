--!nonstrict
-- Spotlight's card as a shape, shared by its two layers: `search` (layer.luau: the dim, the card's glass and its
-- content) and `glass` (glass.luau: the same shape again underneath, a dark tint). Each layer gets Hyprland's blur
-- (desk/rules.lua), so what shows through the card is blurred twice and darkened, and the card reads like the bar.
-- Both layers draw from the same tweens on the same clock, so they move as one: layer.luau publishes the tweens
-- (noctalia.state "shape") whenever a target changes, and glass.luau runs them itself frame by frame.
local Geom = require("./geom.luau")

local M = {}

M.RADIUS = 18   -- the card's bottom corners, and the flares where it meets the bar

-- Motion: the card unfolds down out of the bar as Noctalia's attached panels do (200 ms OutCubic; folds back up in
-- 200 ms InOutQuad), and its width and height follow the results and the preview (180 ms OutQuart, as tsukiyo's
-- Spotlight). Eases go by name so a tween can travel through noctalia.state (JSON).
M.EASE = {
  outCubic = function(t) return 1 - (1 - t) ^ 3 end,
  inOutQuad = function(t) return t < 0.5 and 2 * t * t or 1 - (-2 * t + 2) ^ 2 / 2 end,
  outQuart = function(t) return 1 - (1 - t) ^ 4 end,
}

-- Noctalia's own animation settings ([shell.animation], Settings > Appearance): off makes every tween instant, the
-- speed divides the times.
M.ANIMATE = noctalia.getSetting("shell.animation.enabled") ~= false
M.SPEED = tonumber(noctalia.getSetting("shell.animation.speed")) or 1
if M.SPEED <= 0 then M.SPEED = 1 end

function M.tween(v) return { from = v, to = v, t0 = 0, dur = 0, ease = "outCubic" } end
function M.valueOf(a, now)
  if a.dur <= 0 or now >= a.t0 + a.dur then return a.to end
  return a.from + (a.to - a.from) * (M.EASE[a.ease] or M.EASE.outCubic)((now - a.t0) / a.dur)
end
function M.moving(a, now) return a.dur > 0 and now < a.t0 + a.dur end
-- Run a to `to` from wherever it is now (so a new target mid-way turns smoothly). True when something changed.
function M.retarget(a, to, ms, ease, now)
  if to == a.to and (M.moving(a, now) or M.valueOf(a, now) == to) then return false end
  a.from = M.valueOf(a, now)
  a.to = to
  a.t0 = now
  a.dur = M.ANIMATE and ms / M.SPEED or 0
  a.ease = ease
  return true
end

-- This monitor's width in logical px (the layer's own units). noctalia.outputs() gives width and pixelWidth (both after
-- rotation: the portrait monitor here reads 1440 wide); pixelWidth / scaleFactor is logical whatever width turns out
-- to be, so that comes first. The layer's output not listed: the focused one (the layer opens there), then the first;
-- nothing at all: 1920.
function M.screenWidth(outputName)
  local outs = noctalia.outputs() or {}
  local function find(name)
    if name == nil or name == "" then return nil end
    for _, o in outs do
      if o.name == name or o.connector == name then return o end
    end
    return nil
  end
  local focused = noctalia.focusedOutputName and noctalia.focusedOutputName() or nil
  local out = find(outputName) or find(focused) or outs[1]
  if out == nil then return 1920 end
  local w = (out.pixelWidth and out.scaleFactor and out.scaleFactor > 0) and out.pixelWidth / out.scaleFactor
            or out.width
  if w == nil or w <= 0 then return 1920 end
  return math.floor(w + 0.5)
end

M.BAR_EDGE = Geom.barBottom(noctalia.getSetting)   -- the card hangs from here (geom.luau)
-- The card is the bar's glass: its surface colour at the bar's opacity, so the two read as one piece. Not below 0.33:
-- desk/rules.lua's blur on `search` skips pixels at 0.32 alpha or less (to keep the dim sharp).
M.GLASS = string.format("surface/%.2f",
  math.max(0.33, math.min(1, tonumber(noctalia.getSetting("bar.default.background_opacity")) or 0.45)))
-- The `glass` layer's fill, under the card: black at 94%. The bar only ever has the wallpaper's dark top strip behind
-- it, so it reads near black; the card sits over lit windows and, with the bar's glass alone, read as milky grey. Over
-- this tint it measures like the bar (11-15 grey against the bar's 12 over the same desktop), with a faint blur of
-- what's behind still showing.
M.UNDER = "shadow/0.94"

-- The whole layer at time `now`: the bar's strip left alone, then dim | flare | card | flare | dim. The card's top
-- corners are square where it meets the bar and its bottom ones round; the flares beside its top corners curve it into
-- the bar (Noctalia's concave corners). geom.luau cuts both kinds of corner out of plain rounded boxes, since a plugin
-- box only has one radius. No outline: the bar has none (border_width 0), and one would draw a line across the join.
-- o: { open, w, h = the tweens; screenW; fill = the card's colour; dim = true to dim around it (30% black, times
-- `open`); content = the card's children (drawn over its glass at full height, clipped as it unfolds, fading in) or
-- nil; onClose = a click outside }
function M.frame(o, now)
  local R = M.RADIUS
  local p = M.valueOf(o.open, now)
  local w = math.floor(M.valueOf(o.w, now) + 0.5)
  local fullH = math.floor(M.valueOf(o.h, now) + 0.5)
  local h = math.floor(fullH * p + 0.5)   -- unfolded so far
  local rf = Geom.flareRadius(h, R)
  local fill = o.fill
  -- the dim: 0x4d (0.30). desk/rules.lua's ignore_alpha (0.32) must stay just above it, or the whole screen blurs.
  -- Nothing under the card's glass: dim there would make it darker than the bar.
  local dim = o.dim and string.format("#000000%02x", math.floor(0x4d * p + 0.5)) or "#00000000"
  local cols = Geom.columns(o.screenW, w, R)
  local swallow = o.content and function() end or nil
  -- a corner cut (geom.luau): `inside` in the quarter circle, `outside` around it; the row lets the circle be wider
  -- than the square (a column would squeeze its child to its own width)
  local function cut(r, g, inside, outside)
    return ui.column({ width = r, height = r, clip = true, onClick = swallow }, {
      ui.row({ height = g.size }, {
        ui.column({ width = g.size, height = g.size, radius = g.radius, fill = inside, border = outside,
                    borderWidth = g.border, translateX = g.x, translateY = g.y }, {}),
      }),
    })
  end
  local function flare(side)
    local kids = {}
    if rf > 0 then
      local top = { cut(rf, Geom.flare(rf, side), dim, fill) }
      if rf < R then
        table.insert(top, side == "left" and 1 or 2, ui.box({ width = R - rf, height = rf, fill = dim }))
      end
      table.insert(kids, ui.row({ height = rf }, top))
    end
    table.insert(kids, ui.box({ flexGrow = 1, fill = dim }))
    return ui.column({ width = R, height = h, align = "stretch" }, kids)
  end
  local glass = {}
  if h > rf then table.insert(glass, ui.box({ height = h - rf, fill = fill })) end
  if rf > 0 then
    table.insert(glass, ui.row({ height = rf, align = "stretch" }, {
      cut(rf, Geom.bottomCorner(rf, "left"), fill, dim),
      ui.box({ flexGrow = 1, fill = fill }),
      cut(rf, Geom.bottomCorner(rf, "right"), fill, dim),
    }))
  end
  local cardKids = { ui.column({ height = h, align = "stretch" }, glass) }
  if o.content then
    table.insert(cardKids, ui.column({ height = fullH, align = "stretch", opacity = p, translateY = -h }, o.content))
  end
  local card = ui.column({ key = "card", width = w, height = h, clip = true, align = "stretch", onClick = swallow },
                         cardKids)
  return ui.column({ flexGrow = 1, align = "stretch", onClick = o.onClose }, {
    ui.box({ height = M.BAR_EDGE }),   -- the bar: not dimmed
    ui.row({ flexGrow = 1, align = "stretch" }, {
      ui.box({ width = cols.left, fill = dim }),
      ui.column({ width = cols.mid, align = "stretch" }, {
        ui.row({ height = h, align = "stretch" }, { flare("left"), card, flare("right") }),
        ui.box({ flexGrow = 1, fill = dim }),
      }),
      ui.box({ flexGrow = 1, fill = dim }),
    }),
  })
end

return M
