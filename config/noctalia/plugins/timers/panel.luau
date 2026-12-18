--!nonstrict
-- The timers panel (click the timer in the bar): each timer's name, countdown and a bar of how much has gone by, with
-- pause / resume and cancel. New ones come from Spotlight ("timer 10m tea").
local Store = require("./store.luau")

local function send(event, id)
  noctalia.runAsync({ "noctalia", "msg", "plugin", "yoake/timers:svc", "all", event, tostring(id) })
end

local function list()
  local s = noctalia.state.get("timers")
  if type(s) ~= "table" or type(s.list) ~= "table" then return {} end
  return s.list
end

local function timer(t, now)
  local paused = Store.paused(t)
  return ui.column({ key = "t" .. t.id, gap = 6 }, {
    ui.row({ align = "center", gap = 8 }, {
      ui.label({ text = Store.name(t), color = "on_surface", maxLines = 1, flexGrow = 1 }),
      ui.label({ text = Store.clock(Store.left(t, now)), fontWeight = "medium",
                 color = paused and "on_surface_variant" or "on_surface" }),
      ui.button({ glyph = paused and "player-play" or "player-pause", variant = "ghost", controlSize = "sm",
                  tooltip = paused and "Resume" or "Pause", onClick = function() send("toggle", t.id) end }),
      ui.button({ glyph = "x", variant = "ghost", controlSize = "sm", tooltip = "Cancel",
                  onClick = function() send("cancel", t.id) end }),
    }),
    ui.progress({ progress = Store.progress(t, now), fill = paused and "on_surface_variant" or "primary",
                  track = "primary/0.18", radius = 3, height = 6 }),
  })
end

local function render()
  local now = os.time()
  local kids = { ui.label({ text = "Timers", fontSize = 15, fontWeight = "medium" }) }
  local ts = Store.sorted(list(), now)
  for _, t in ts do table.insert(kids, timer(t, now)) end
  if #ts == 0 then
    table.insert(kids, ui.label({ text = "No timers. Start one from Spotlight: timer 10m tea", color = "on_surface_variant",
                                  maxLines = 2 }))
  end
  panel.render(ui.column({ gap = 14 }, kids))
end

function onOpen()
  render()
end

function update()
  noctalia.setUpdateInterval(1000)
  render()
end

if noctalia.state.watch then
  noctalia.state.watch("timers", function(_v) render() end)
end
