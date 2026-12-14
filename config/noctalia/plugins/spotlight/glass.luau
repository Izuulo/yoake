--!nonstrict
-- Under Spotlight's card: the same card shape again, nearly clear (card.luau), on its own layer with its own Hyprland
-- blur (desk/rules.lua). The `search` layer's blur then works on what this one already blurred, so what shows through
-- the card is blurred twice, close to how heavy the bar's looks (one pass alone looked weaker).
-- It follows the card through noctalia.state "shape": layer.luau publishes its tweens when a target changes, and this
-- runs them on the same clock, frame by frame, so the two move as one. svc.luau shows it with the search layer, and
-- layer.luau hides it with its own when the card has folded away.
local Card = require("./card.luau")

local SCREEN_W = Card.screenWidth(layer.outputName())
local shape = nil                            -- { open, w, h }: layer.luau's tweens
local ticking = false

local function paint()
  if shape == nil then
    layer.render(ui.column({ flexGrow = 1 }, {}))
    return
  end
  local now = noctalia.nowMs()
  layer.render(Card.frame({ open = shape.open, w = shape.w, h = shape.h, screenW = SCREEN_W, fill = Card.CLEAR }, now))
  local anyMoving = Card.moving(shape.open, now) or Card.moving(shape.w, now) or Card.moving(shape.h, now)
  if anyMoving ~= ticking then
    ticking = anyMoving
    layer.setNeedsFrameTick(anyMoving)
  end
end

local function take(v)
  if type(v) == "string" then
    local ok, d = pcall(noctalia.json.decode, v)
    v = ok and d or nil
  end
  if type(v) == "table" and type(v.open) == "table" and type(v.w) == "table" and type(v.h) == "table" then
    shape = v
  end
  paint()
end

function onFrameTick(_deltaMs)
  paint()
end

noctalia.state.watch("shape", take)
take(noctalia.state.get("shape"))
