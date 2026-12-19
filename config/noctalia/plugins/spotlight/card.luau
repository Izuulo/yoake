--!nonstrict
-- Spotlight's card: its shape, motion and glass colour (layer.luau draws it). Its blur is the bar's: desk/rules.lua
-- gives the layer the same xray blur as Noctalia's bar and panels, so under the bar's tint it matches the bar exactly.
local Geom = require("./geom.luau")
local Kitty = require("./kitty.luau")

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

-- This monitor's size in logical px: { w, h }, as screenWidth below.
function M.screenSize(outputName)
  local outs = noctalia.outputs() or {}
  local focused = noctalia.focusedOutputName and noctalia.focusedOutputName() or nil
  local out
  for _, o in outs do
    if outputName and (o.name == outputName or o.connector == outputName) then out = o end
  end
  if out == nil then
    for _, o in outs do
      if focused and (o.name == focused or o.connector == focused) then out = o end
    end
  end
  out = out or outs[1]
  if out == nil then return { w = 1920, h = 1080 } end
  local function logical(px, l)
    if px and out.scaleFactor and out.scaleFactor > 0 then return px / out.scaleFactor end
    return l
  end
  local w = logical(out.pixelWidth, out.width) or 1920
  local h = logical(out.pixelHeight, out.height) or 1080
  if w <= 0 then w = 1920 end
  if h <= 0 then h = 1080 end
  return { w = math.floor(w + 0.5), h = math.floor(h + 0.5) }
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
-- A palette colour at `alpha`, made a neutral grey (Geom.neutral) like the fade around it, so the card and the fade
-- agree whatever the wallpaper's hue (owner, 2026-12-17). The palette follows the wallpaper, so it's read on every
-- paint; unreadable, the colour itself.
function M.neutralFill(role, alpha)
  local ok, hex = pcall(noctalia.getColor, role)
  local grey = ok and Geom.neutral(hex) or nil
  if grey == nil then return string.format("%s/%.3f", role, alpha) end
  return string.format("%s%02x", grey, math.floor(alpha * 255 + 0.5))
end

-- The card is the bar's glass: its surface colour at the bar's opacity, so the two read as one piece. Not below 0.06:
-- desk/rules.lua's blur on `search` skips pixels at 0.05 alpha or less.
-- Match kitty (Settings → Appearance, M.configure): the card in kitty's glass instead, attached or floating: kitty's
-- background colour (the wallpaper's, hue and all) at kitty's opacity (kitty.luau), and no fade round it, as a kitty
-- window has none. Not below 0.06, as above.
M.KITTY = false
function M.kittyFill()
  local look = Kitty.look()
  local alpha = math.max(0.06, look.opacity)
  if look.background == nil then return string.format("surface/%.3f", alpha) end
  return string.format("%s%02x", look.background, math.floor(alpha * 255 + 0.5))
end

M.GLASS_ALPHA = math.max(0.06, math.min(1, tonumber(noctalia.getSetting("bar.default.background_opacity")) or 0.45))
function M.glass() return M.KITTY and M.kittyFill() or M.neutralFill("surface", M.GLASS_ALPHA) end

-- Floating, the card is more opaque: it sits over anything (a game, a video), with no bar beside it to match. A step
-- up from the surface, or it would vanish into the dim (the same surface at nearly the same opacity).
-- Settings → Appearance → Card opacity sets it (M.configure).
M.SOLID = 0.9
function M.solid() return M.KITTY and M.kittyFill() or M.neutralFill("surface_container", M.SOLID) end

-- The dim around the card is glass like a kitty window's (btop's): a palette grey, made neutral (Geom.neutral), over the
-- screen blurred (desk/rules.lua). Lighter and clearer than kitty's (owner, 2026-12-17): surface_container_high, a
-- step up from kitty's surface, at 0.35, not 0.82 (that, over windows that are already kitty's glass, stacked into a
-- flat grey). Times `p`, how far the card has unfolded. Settings → Appearance sets it (M.configure).
M.DIM = 0.35
M.DIM_ROLE = "surface_container_high"

-- The fade's colour: the surface's brightness with none of its hue (Geom.neutral), so a bluish (or any) wallpaper
-- doesn't tint the screen around Spotlight (owner, 2026-12-17). The palette follows the wallpaper, so it's read on
-- every paint; unreadable, the surface itself.
function M.dimFill(on, p)
  if not on or M.KITTY then return "#00000000" end
  return M.neutralFill(M.DIM_ROLE, math.max(0, math.min(1, M.DIM * p)))
end

-- The outline round the card: Hyprland's border colour on the focused window (desk/look.lua: its primary, #c6c6c6),
-- so Spotlight reads as the focused window. Inside the glass, along its sides, round its corners and up its flares.
M.LINE_COLOR = "#c6c6c6"
M.line = Geom.LINE   -- its width, px; 0: no outline (Settings → Appearance → Border)

-- Settings → Appearance: the fade's opacity, the card's, the outline and Match kitty. layer.luau calls this before it
-- paints.
function M.configure(p)
  M.KITTY = p.kittyLook == true
  M.DIM = math.max(0, math.min(1, (tonumber(p.fadeOpacity) or 35) / 100))
  M.SOLID = math.max(0, math.min(1, (tonumber(p.cardOpacity) or 90) / 100))
  M.line = p.border == false and 0 or math.max(1, math.floor(tonumber(p.borderWidth) or Geom.LINE))
end

-- A ring corner (Geom.ring): `inside` out to the line, the line, `outside` beyond. Two circles laid side by side in a
-- row, each moved back onto the corner: a clear one painting only `outside` (its border), and in its hole one whose
-- border is the line and whose fill is `inside`. Nothing overlaps, so no see-through colour is drawn twice.
local function ring(s, g, inside, outside, swallow)
  local i = g.inner
  local kids = {
    ui.column({ width = g.size, height = g.size, radius = g.radius, fill = "#00000000", border = outside,
                borderWidth = g.border, translateX = g.x, translateY = g.y }, {}),
  }
  if i.size > 0 then
    table.insert(kids, ui.column({ width = i.size, height = i.size, radius = i.radius,
                                   fill = i.border < i.radius and inside or M.LINE_COLOR, border = M.LINE_COLOR,
                                   borderWidth = math.min(i.border, i.radius), translateX = i.x - g.size,
                                   translateY = i.y }, {}))
  end
  return ui.column({ width = s, height = s, clip = true, onClick = swallow }, {
    ui.row({ height = g.size, align = "start" }, kids),
  })
end

-- Glass with the line down both sides (lineRow), or along its top or bottom ("t" or "b": lineEdge).
local function lineRow(height, fill)
  return ui.row({ height = height, align = "stretch" }, {
    ui.box({ width = M.line, fill = M.LINE_COLOR }), ui.box({ flexGrow = 1, fill = fill }),
    ui.box({ width = M.line, fill = M.LINE_COLOR }),
  })
end
local function lineEdge(fill, where)
  local line = ui.box({ height = M.line, fill = M.LINE_COLOR })
  local glass = ui.box({ flexGrow = 1, fill = fill })
  return ui.column({ flexGrow = 1, align = "stretch" }, where == "t" and { line, glass } or { glass, line })
end

-- The floating card at time `now` (o as for frame, plus screenH): a card with four round corners in the upper part
-- of the screen, unfolding downwards from its top edge the same way, the screen around it dimmed.
function M.floating(o, now)
  local R = M.RADIUS
  local p = M.valueOf(o.open, now)
  local w = math.floor(M.valueOf(o.w, now) + 0.5)
  local fullH = math.floor(M.valueOf(o.h, now) + 0.5)
  local h = math.max(0, math.floor(fullH * p + 0.5))
  local r = math.min(R, math.floor(h / 2))
  local fill = o.fill
  local dim = M.dimFill(o.dim, p)
  local swallow = o.content and function() end or nil
  -- glass with each corner cut round (the dim outside the curve), so nothing dims the glass and no corner is left bare,
  -- and the outline just inside its edge
  local L = M.line
  local glass = {}
  if r > 0 then
    table.insert(glass, ui.row({ height = r, align = "stretch" }, {
      ring(r, Geom.cornerRing(r, r, r, L), fill, dim, swallow), lineEdge(fill, "t"),
      ring(r, Geom.cornerRing(r, 0, r, L), fill, dim, swallow),
    }))
  end
  if h > 2 * r then table.insert(glass, lineRow(h - 2 * r, fill)) end
  if r > 0 then
    table.insert(glass, ui.row({ height = r, align = "stretch" }, {
      ring(r, Geom.cornerRing(r, r, 0, L), fill, dim, swallow), lineEdge(fill, "b"),
      ring(r, Geom.cornerRing(r, 0, 0, L), fill, dim, swallow),
    }))
  end
  local cardKids = { ui.column({ height = h, align = "stretch" }, glass) }
  if o.content then
    table.insert(cardKids, ui.column({ height = fullH, align = "stretch", opacity = p, translateY = -h }, o.content))
  end
  local card = ui.column({ key = "card", width = w, height = h, clip = true, align = "stretch", onClick = swallow },
                         cardKids)
  local top = Geom.floatTop(o.screenH or 1080)
  local left = math.max(0, math.floor((o.screenW - w) / 2))
  return ui.column({ flexGrow = 1, align = "stretch", onClick = o.onClose }, {
    ui.box({ height = top, fill = dim }),
    ui.row({ height = h, align = "stretch" }, {
      ui.box({ width = left, fill = dim }), card, ui.box({ flexGrow = 1, fill = dim }),
    }),
    ui.box({ flexGrow = 1, fill = dim }),
  })
end

-- The whole layer at time `now`: the bar's strip left alone, then dim | flare | card | flare | dim. The card's top
-- corners are square where it meets the bar and its bottom ones round; the flares beside its top corners curve it into
-- the bar (Noctalia's concave corners). geom.luau cuts both kinds of corner out of plain rounded boxes, since a plugin
-- box only has one radius. The outline (M.LINE_COLOR) runs up the flares into the bar and stops there: none across the
-- join, so the card still reads as the bar's.
-- o: { open, w, h = the tweens; screenW; fill = the card's colour; dim = true to dim around it (the surface at M.DIM,
-- times `open`, blurred); content = the card's children (drawn over its glass at full height, clipped as it unfolds, fading in) or
-- nil; onClose = a click outside }
function M.frame(o, now)
  local R = M.RADIUS
  local p = M.valueOf(o.open, now)
  local w = math.floor(M.valueOf(o.w, now) + 0.5)
  local fullH = math.floor(M.valueOf(o.h, now) + 0.5)
  local h = math.floor(fullH * p + 0.5)   -- unfolded so far
  local rf = Geom.flareRadius(h, R)
  local fill = o.fill
  -- the dim (M.dimFill). Nothing under the card's glass: dim there would make it darker than the bar.
  local dim = M.dimFill(o.dim, p)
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
      local top = { ring(rf, Geom.flareRing(rf, side, M.line), dim, fill, swallow) }
      if rf < R then
        table.insert(top, side == "left" and 1 or 2, ui.box({ width = R - rf, height = rf, fill = dim }))
      end
      table.insert(kids, ui.row({ height = rf }, top))
    end
    table.insert(kids, ui.box({ flexGrow = 1, fill = dim }))
    return ui.column({ width = R, height = h, align = "stretch" }, kids)
  end
  local glass = {}
  if h > rf then table.insert(glass, lineRow(h - rf, fill)) end
  if rf > 0 then
    table.insert(glass, ui.row({ height = rf, align = "stretch" }, {
      ring(rf, Geom.cornerRing(rf, rf, 0, M.line), fill, dim, swallow),
      lineEdge(fill, "b"),
      ring(rf, Geom.cornerRing(rf, 0, 0, M.line), fill, dim, swallow),
    }))
  end
  -- The strip the bar sits in (BAR_EDGE tall): dim everywhere but the bar's own shape (Geom.barShape: its body, round
  -- bottom corners and flared top corners), so the screen beside the bar dims like the rest and the bar stays clear.
  local function barStrip()
    local b = Geom.barShape(noctalia.getSetting, o.screenW)
    if b == nil or b.w <= 0 then return ui.box({ height = M.BAR_EDGE, fill = dim }) end
    local r = b.r
    local function side(which)
      if r <= 0 then return ui.box({ width = 0, height = b.h }) end
      if not b.flare then return ui.box({ width = r, height = b.h, fill = dim }) end
      -- the flare: bar in the square except the quarter circle around its outer bottom corner, dim below it
      return ui.column({ width = r, height = b.h, align = "stretch" }, {
        cut(r, Geom.cut(r, which == "left" and 0 or r, r), dim, "#00000000"),
        ui.box({ flexGrow = 1, fill = dim }),
      })
    end
    local body = {}
    if b.h > r then table.insert(body, ui.box({ height = b.h - r })) end
    if r > 0 then
      table.insert(body, ui.row({ height = r, align = "stretch" }, {
        cut(r, Geom.cut(r, r, 0), "#00000000", dim),
        ui.box({ flexGrow = 1 }),
        cut(r, Geom.cut(r, 0, 0), "#00000000", dim),
      }))
    end
    local kids = {}
    if b.y > 0 then table.insert(kids, ui.box({ height = b.y, fill = dim })) end
    table.insert(kids, ui.row({ height = b.h, align = "stretch" }, {
      ui.box({ width = math.max(0, b.x - r), fill = dim }),
      side("left"),
      ui.column({ width = b.w, align = "stretch" }, body),
      side("right"),
      ui.box({ flexGrow = 1, fill = dim }),
    }))
    return ui.column({ height = M.BAR_EDGE, align = "stretch" }, kids)
  end
  local cardKids = { ui.column({ height = h, align = "stretch" }, glass) }
  if o.content then
    table.insert(cardKids, ui.column({ height = fullH, align = "stretch", opacity = p, translateY = -h }, o.content))
  end
  local card = ui.column({ key = "card", width = w, height = h, clip = true, align = "stretch", onClick = swallow },
                         cardKids)
  return ui.column({ flexGrow = 1, align = "stretch", onClick = o.onClose }, {
    barStrip(),   -- the bar's strip: dimmed beside the bar, never on it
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
