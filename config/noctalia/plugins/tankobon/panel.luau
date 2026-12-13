--!nonstrict
-- The Tankobon panel, the older one: only `noctalia msg panel-toggle yoake/tankobon:library` opens it (typing "~"
-- into an empty Spotlight opens Spotlight's own Tankobon face, spotlight/face.luau).
-- Empty search: one row of cover cards for Continue watching, then one for Continue reading, each with what's next.
-- Typing searches the library (tankobon-query search). A card resumes the show (or opens its page when there's
-- nothing to resume); arrow keys pick a card and Enter opens it (the first card when none is picked). Data comes from
-- `tankobon-query` (read-only JSON), links go through open.sh like the launcher rows.

local BIN = noctalia.getenv("TANKOBON_QUERY") or noctalia.expandPath("~/.local/bin/tankobon-query")
local OPEN = noctalia.pluginDir() .. "/open.sh"

local COLUMNS = 6
local CARD_W = 148
local CARD_H = 211   -- covers are portrait, about 7:10
local GAP = 16

local query = ""
local continuing = { watching = {}, reading = {} }
local results = {}
local target = nil
local status = "Loading…"   -- shown instead of the cards while loading or on an error
local seq = 0                -- the latest search; older answers are dropped
local closeButton = true
-- Arrow keys: the cards on screen as rows (filled while rendering) and the selected one (row 0 = nothing yet).
local navRows = {}
local selRow, selCol = 0, 0

local function decode(stdout)
  local ok, v = pcall(noctalia.json.decode, stdout or "")
  if not ok or type(v) ~= "table" then
    return nil, "Install Tankobon's query tool (tankobon-query): scripts/install-linux.sh desktop in the Tankobon repo"
  end
  if v.error then return nil, tostring(v.error.message or v.error.kind or "Tankobon couldn't answer") end
  if v.v ~= 1 then return nil, "tankobon-query is a different version: reinstall Tankobon" end
  return v, nil
end

local function pageRoute(it)
  return "tankobon://" .. (it.kind == "anime" and "anime" or "series") .. "/" .. tostring(it.id)
end

local function open(route)
  if route and route ~= "" then
    noctalia.runAsync({ OPEN, route })
    panel.close()
  end
end

-- Where a card goes: resume when Tankobon knows what's next, otherwise the show's page.
local function routeOf(it)
  return (it.next and it.next.route) or pageRoute(it)
end

local function isSelected(r, c)
  return r == selRow and c == selCol
end

local function card(it, key, selected)
  local done = it.progress and it.progress.done or 0
  local total = it.progress and it.progress.total or 0
  local onClick = function() open(routeOf(it)) end
  local cover
  if it.cover and it.cover ~= "" then
    cover = ui.image({ path = it.cover, width = CARD_W, height = CARD_H, fit = "cover", radius = 8,
                       border = selected and "primary" or nil, borderWidth = selected and 3 or 0,
                       onClick = onClick, tooltip = it.subtitle or it.title })
  else
    cover = ui.box({ width = CARD_W, height = CARD_H, radius = 8, fill = "surface_container_high",
                    border = selected and "primary" or nil, borderWidth = selected and 3 or 0, onClick = onClick })
  end
  local children = {
    cover,
    ui.label({ text = it.title or "", fontWeight = "medium", maxLines = 2, maxWidth = CARD_W, color = "on_surface" }),
  }
  local sub = (it.next and it.next.label) or (total > 0 and (tostring(done) .. " / " .. tostring(total))) or ""
  if sub ~= "" then
    table.insert(children, ui.label({ text = sub, fontSize = 11, maxLines = 1, maxWidth = CARD_W,
                                      color = "on_surface_variant" }))
  end
  return ui.column({ key = key, gap = 6, width = CARD_W, align = "start" }, children)
end

local function grid(items, keyPrefix)
  local rows, row, nav = {}, {}, {}
  for i, it in items do
    table.insert(nav, it)
    local r, c = #navRows + 1, #nav
    table.insert(row, card(it, "card:" .. r .. ":" .. c, isSelected(r, c)))
    if #row == COLUMNS or i == #items then
      table.insert(rows, ui.row({ gap = GAP, align = "start" }, row))
      table.insert(navRows, nav)
      row, nav = {}, {}
    end
  end
  return ui.column({ gap = GAP }, rows)
end

-- Continue sections are one row each (the first COLUMNS shows); the library search still wraps.
local function section(title, items, keyPrefix, oneRow)
  if #items == 0 then return nil end
  if oneRow and #items > COLUMNS then
    local first = {}
    for i = 1, COLUMNS do first[i] = items[i] end
    items = first
  end
  return ui.column({ gap = 10, key = "section:" .. keyPrefix }, {
    ui.label({ text = title, fontSize = 14, fontWeight = "bold", color = "on_surface_variant" }),
    grid(items, keyPrefix),
  })
end

local function body()
  navRows = {}
  if status ~= "" then
    return { ui.label({ text = status, color = "on_surface_variant" }) }
  end
  local out = {}
  if query == "" then
    local watching = section("Continue watching", continuing.watching, "watching", true)
    local reading = section("Continue reading", continuing.reading, "reading", true)
    if watching then table.insert(out, watching) end
    if reading then table.insert(out, reading) end
    if #out == 0 then table.insert(out, ui.label({ text = "Nothing to continue. Type to search your library.",
                                                    color = "on_surface_variant" })) end
  else
    if target and target.route then
      table.insert(out, ui.button({ key = "target", text = "Play " .. (target.label or ""), glyph = "player-play",
                                    variant = "primary", onClick = function() open(target.route) end }))
    end
    local lib = section("Library", results, "library")
    if lib then
      table.insert(out, lib)
    else
      table.insert(out, ui.label({ text = "Nothing in your library matches “" .. query .. "”.", color = "on_surface_variant" }))
    end
    table.insert(out, ui.button({ key = "mal", text = "Search MyAnimeList for “" .. query .. "”", glyph = "search",
                                  variant = "ghost",
                                  onClick = function()
                                    open("tankobon://mal/search?kind=anime&q=" .. noctalia.string.urlEncode(query))
                                  end }))
  end
  return out
end

local function render()
  local header = {
    -- 本, the kanji on Tankobon's app icon
    ui.label({ text = "本", fontSize = 20, fontWeight = "bold", color = "primary" }),
    ui.label({ text = "Tankobon", fontSize = 16, fontWeight = "bold", color = "on_surface", flexGrow = 1 }),
  }
  if closeButton then table.insert(header, ui.button({ glyph = "close", variant = "ghost", onClick = "onCloseClicked" })) end
  panel.render(ui.column({ flexGrow = 1, gap = 14, align = "stretch" }, {
    ui.row({ align = "center", gap = 10 }, header),
    ui.input({ key = "search", placeholder = "Search your library…", value = query, focus = true,
               onChange = "onSearchChange", onSubmit = "onSearchSubmit" }),
    ui.scroll({ flexGrow = 1, gap = 22, revealKey = selRow > 0 and ("card:" .. selRow .. ":" .. selCol) or "" }, body()),
  }))
end

local function loadContinue()
  seq += 1
  local mine = seq
  noctalia.runAsync({ BIN, "continue", "--limit", tostring(COLUMNS) }, function(result)
    if mine ~= seq then return end
    local v, err = decode(result.stdout)
    if err then
      status = err
    else
      continuing = { watching = v.watching or {}, reading = v.reading or {} }
      status = ""
    end
    render()
  end)
end

local function search(text)
  seq += 1
  local mine = seq
  noctalia.runAsync({ BIN, "search", text, "--limit", "18" }, function(result)
    if mine ~= seq then return end
    local v, err = decode(result.stdout)
    if err then
      status = err
    else
      results = v.items or {}
      target = v.target
      status = ""
    end
    render()
  end)
end

function onOpen(_context)
  closeButton = noctalia.getSetting("shell.show_close_buttons") ~= false
  query = ""
  results, target = {}, nil
  selRow, selCol = 0, 0
  if not noctalia.fileExists(BIN) then
    status = "Install Tankobon's query tool (tankobon-query): scripts/install-linux.sh desktop in the Tankobon repo"
    render()
    return
  end
  -- keep the last Continue cards on screen while they refresh
  if #continuing.watching + #continuing.reading == 0 then status = "Loading…" end
  render()
  loadContinue()
end

function onSearchChange(text)
  selRow, selCol = 0, 0
  query = noctalia.string.trim(text or "")
  if query == "" then
    results, target = {}, nil
    loadContinue()
  else
    search(query)
  end
  render()
end

local function selectedItem()
  local row = navRows[selRow]
  return row and row[selCol]
end

-- Arrows move between cards (captured in plugin.toml); Enter in the search field opens the selected one.
function onKey(chord, pressed, _repeated)
  if not pressed or #navRows == 0 then return end
  if selRow == 0 then
    selRow, selCol = 1, 1
  elseif chord == "left" then
    selCol = math.max(selCol - 1, 1)
  elseif chord == "right" then
    selCol = math.min(selCol + 1, #navRows[selRow])
  elseif chord == "up" then
    selRow = math.max(selRow - 1, 1)
  elseif chord == "down" then
    selRow = math.min(selRow + 1, #navRows)
  end
  selCol = math.min(selCol, #navRows[selRow])
  render()
end

function onSearchSubmit(_text)
  local picked = selectedItem()
  if picked then
    open(routeOf(picked))
  elseif query == "" then
    local first = continuing.watching[1] or continuing.reading[1]
    if first then open(routeOf(first)) end
  elseif target and target.route then
    open(target.route)
  elseif results[1] then
    open(routeOf(results[1]))
  end
end

function onCloseClicked()
  panel.close()
end
