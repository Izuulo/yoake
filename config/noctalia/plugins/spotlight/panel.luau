--!nonstrict
-- Spotlight (yoake's launcher): tsukiyo's Spotlight look in Noctalia. Just the search bar when it opens; typing grows
-- it into sections (Top Hit first). A symbol first searches one thing: = @ > / ! ~ ?. ↑ ↓ pick a row, Enter runs it,
-- Ctrl+Enter runs its other action, Escape closes (Noctalia's). Each kind of result is a module next to this one
-- (apps.luau, windows.luau, ...); rank.luau turns their answers into sections.
-- Open: `noctalia msg panel-toggle yoake/spotlight:search` (Super, Super+Space).
local Rank = require("./rank.luau")

-- Display order of the sections.
local SOURCES = {
  require("./apps.luau"),
}

local BY_ID, SYMBOLS = {}, {}
for _, s in SOURCES do
  BY_ID[s.id] = s
  if s.symbol then SYMBOLS[s.symbol] = s.id end
end

local ROW_H = 44
local WIDTH = 640

local text = ""                              -- what's in the search field
local parsed = { source = nil, term = "" }
local answers = {}                           -- { [sourceId] = rows } for the current text
local seq = 0                                -- the current search; answers for older ones are dropped
local flat = {}                              -- the rows on screen, top to bottom
local sel = 1                                -- the selected row in flat
local inputGen = 0                           -- bumped on open: a new field key gives an empty field
local icons = {}                             -- icon name -> file path, or false when there's none

local render, run, activate

local function iconPath(name)
  if name == nil or name == "" then return nil end
  if icons[name] == nil then
    local p
    if name:sub(1, 1) == "/" then
      p = noctalia.fileExists(name) and name or nil
    else
      p = noctalia.appIconPath(name, 56)
    end
    icons[name] = (p and p ~= "") and p or false
  end
  return icons[name] or nil
end

local function failRow(s, err)
  return { id = "", title = s.section .. " couldn't answer", subtitle = tostring(err), glyph = "alert-triangle" }
end

local function row(r, index)
  local selected = index == sel
  local hint = r.id == ""
  local fg = selected and "on_primary" or (hint and "on_surface_variant" or "on_surface")
  local path = iconPath(r.icon)
  local subtitle = selected and r.subtitle and r.subtitle ~= ""
  local children = {
    path and ui.image({ path = path, width = 28, height = 28, fit = "contain" })
      or ui.glyph({ name = r.glyph or "file", size = 22, color = fg }),
    ui.label({ text = r.title or "", fontSize = 15, color = fg, maxLines = 1,
               maxWidth = subtitle and 360 or WIDTH - 100 }),
  }
  if subtitle then
    table.insert(children, ui.label({ text = r.subtitle, fontSize = 12, color = fg, opacity = 0.6, maxLines = 1,
                                      flexGrow = 1 }))
  end
  return ui.row({
    key = "row:" .. index, height = ROW_H, radius = 10, paddingH = 12, gap = 12, align = "center",
    fill = selected and "primary/0.9" or nil,
    onClick = function() activate(index, false) end,
    onHover = function(hovered)
      if hovered ~= false and sel ~= index then
        sel = index
        render()
      end
    end,
  }, children)
end

local function onChange(newText)
  local previous = text
  text = newText or ""
  -- "~" typed into an empty search opens Tankobon's panel instead (backspacing down to "~" lists Continue as rows)
  if text == "~" and previous == "" and BY_ID.tankobon then
    noctalia.runAsync({ "noctalia", "msg", "panel-open", "yoake/tankobon:library" })
    panel.close()
    return
  end
  run()
end

local function onSubmit(_text)
  activate(sel, false)
end

render = function()
  local sections = Rank.merge(answers, SOURCES, parsed.source)
  flat = Rank.flatten(sections)
  if sel > #flat then sel = math.max(#flat, 1) end
  local body = {}
  local src = parsed.source and BY_ID[parsed.source]
  if src and parsed.term == "" and not src.emptyLists then
    table.insert(body, ui.label({ key = "hint", text = src.symbol .. " " .. src.hint, fontSize = 13,
                                  color = "on_surface_variant/0.7" }))
  end
  local index = 0
  for _, s in sections do
    local children = { ui.label({ text = s.title, fontSize = 11, fontWeight = "medium", color = "on_surface_variant" }) }
    for _, r in s.rows do
      index += 1
      table.insert(children, row(r, index))
    end
    table.insert(body, ui.column({ key = "section:" .. s.key, gap = 2 }, children))
  end
  local tree = {
    ui.row({ key = "bar", gap = 14, align = "center", paddingH = 8 }, {
      ui.glyph({ name = "search", size = 22, color = "on_surface_variant" }),
      ui.input({ key = "search:" .. inputGen, value = text, placeholder = "Spotlight Search", fontSize = 22,
                 frameVisible = false, focus = true, flexGrow = 1, onChange = onChange, onSubmit = onSubmit }),
    }),
  }
  if #body > 0 then
    table.insert(tree, ui.separator({}))
    table.insert(tree, ui.scroll({ key = "results", gap = 10, flexGrow = 1,
                                   revealKey = #flat > 0 and ("row:" .. sel) or "" }, body))
  end
  panel.render(ui.column({ gap = 10, align = "stretch" }, tree))
end

run = function()
  seq += 1
  local mine = seq
  answers = {}
  sel = 1
  parsed = Rank.parse(text, SYMBOLS)
  local targets = {}
  if parsed.source then
    local s = BY_ID[parsed.source]
    if parsed.term ~= "" or s.emptyLists then targets = { s } end
  elseif parsed.term ~= "" then
    for _, s in SOURCES do
      if s.global then table.insert(targets, s) end
    end
  end
  for _, s in targets do
    local ok, err = pcall(s.query, parsed.term, function(rows)
      if mine ~= seq then return end
      rows = rows or {}
      for _, r in rows do r.source = s.id end
      answers[s.id] = rows
      render()
    end, parsed.source ~= nil)
    if not ok then answers[s.id] = { failRow(s, err) } end
  end
  render()
end

activate = function(index, alt)
  local r = flat[index]
  if r == nil or r.id == "" then return end
  local s = BY_ID[r.source]
  if s == nil then return end
  local ok, err = pcall(s.activate, r, alt)
  if not ok then
    answers[s.id] = { failRow(s, err) }
    render()
    return
  end
  panel.close()
end

function onOpen(_context)
  text = ""
  parsed = { source = nil, term = "" }
  answers = {}
  sel = 1
  seq += 1
  inputGen += 1
  for _, s in SOURCES do
    if s.open then
      local ok, err = pcall(s.open)
      if not ok then answers[s.id] = { failRow(s, err) } end
    end
  end
  render()
end

function onKey(chord, pressed, _repeated)
  if not pressed then return end
  if chord == "down" or chord == "up" then
    if #flat == 0 then return end
    sel = Rank.step(sel, #flat, chord == "down" and 1 or -1)
    render()
  elseif chord == "ctrl+Return" then
    activate(sel, true)
  end
end
