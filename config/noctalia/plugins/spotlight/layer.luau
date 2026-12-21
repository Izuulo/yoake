--!nonstrict
-- Spotlight (yoake's launcher), drawn whole as a layer. Attached, a card that unfolds out of the top bar's bottom edge
-- the way Noctalia's attached panels do; floating (Spotlight Settings → Position, and always over a fullscreen window
-- in Auto), a card in the upper part of the screen. The screen around it is dimmed. Just the search bar when it opens
-- (or favourites and suggestions: Settings → When opened); typing grows it into sections (Top Hit first), the
-- preview of the selected row and a footer naming what Enter and Ctrl+K do.
-- A symbol first searches one thing: = @ > / ! ~ # ? , ; $ &. ↑ ↓ pick a row, Enter runs it, Ctrl+Enter its other
-- action, Ctrl+K lists all its actions, Tab types an argument for it (a quicklink's search, a script's arguments),
-- Ctrl+, opens Spotlight Settings, Escape or a click outside closes. Each kind of result is a module next to this
-- one (apps.luau, windows.luau, ...); rank.luau turns their answers into sections, commands.luau applies aliases,
-- frecency and disabled commands.
-- Open: `noctalia msg plugin yoake/spotlight:svc all open` (svc.luau).
local Rank = require("./rank.luau")
local Face = require("./face.luau")
local Card = require("./card.luau")
local Ctx = require("./ctx.luau")
local Prefs = require("./prefs.luau")
local Commands = require("./commands.luau")
local TkPreview = require("./tkpreview.luau")
local Streamless = require("./streamless.luau")
local Scripts = require("./scripts.luau")
local Apps = require("./apps.luau")
local Web = require("./web.luau")
local Lumen = require("./lumen.luau")
local TimerSet = require("./timerset.luau")
local Timers = require("./timers.luau")
local Grid = require("./grid.luau")
local Fonts = require("./fonts.luau")

-- Display order of the sections.
local SOURCES = {
  require("./quicklinks.luau"),
  Apps,
  require("./windows.luau"),
  require("./actions.luau"),
  Scripts,
  require("./snippets.luau"),
  require("./files.luau"),
  Web,
  require("./tankobon.luau"),
  Streamless,
  Lumen,
  require("./calc.luau"),
  Timers,
  Fonts,
}

local BY_ID, SYMBOLS = {}, {}
for _, s in SOURCES do
  BY_ID[s.id] = s
  if s.symbol then SYMBOLS[s.symbol] = s.id end
end

-- What Enter does, per source: the footer's words (Raycast's action bar).
local PRIMARY = {
  apps = "Open Application", windows = "Switch to Window", actions = "Run", quicklinks = "Open Quicklink",
  snippets = "Paste Snippet", scripts = "Run Script", files = "Open", web = "Open in Browser", calc = "Copy Answer",
  lumen = "Ask Lumen", tankobon = "Open", streamless = "Open in Streamless", fallback = "Search", timers = "Start Timer", fonts = "Use Font",
}

Ctx.refresh()
local P = Ctx.prefs
Rank.PER_SECTION = P.perSection

-- The look inside the card, from tsukiyo's Spotlight (Panel.qml, SearchBar.qml, ResultList.qml, ResultRow.qml,
-- DefaultPreview.qml) with its settings: textSize 0.94, dim 0.3. The card itself is the bar's: see paint.
local SCALE = 0.94
local function px(n) return math.floor(n * SCALE + 0.5) end
-- the old one's (Noctalia's own is sans-serif, Noto Sans), until a font is picked in & Fonts (fonts.luau)
local FONT = Fonts.uiFont("Adwaita Sans")
local MONO = "monospace"
local BAR_H = 56
local ROW_H = 44
local HEADER_H = 28
local FOOTER_H = 34
local LIST_W = Prefs.WIDTHS[P.width] or 680
local PREVIEW_W = 380
local PREVIEW_MIN_H = 240
local FONT_PREVIEW_MIN_H = 330
local BODY_MAX_H = 440
local ANSWER_MAX_H = 520   -- Lumen's answer under the bar grows to this, then scrolls
local PROMPT_LINE_H = 30   -- a wrapped line of the search field (px(22) text)
local PROMPT_PAD_V = 8     -- Noctalia's multiline input pads its text this much above and below (Style::spaceSm)
local PROMPT_MAX_LINES = 6
local LIST_MARGIN = 8   -- Noctalia's scroll pads its content 8 px top and bottom (tsukiyo's list had 6)
local CONFIRM_SECS = 4

-- How this open was asked for (svc.luau): over a fullscreen window, with text, or straight into a command's argument.
local req = noctalia.state.get("openRequest") or {}
if type(req) ~= "table" then req = {} end
local FLOATING = P.placement == "floating" or (P.placement == "auto" and req.fullscreen == true)

local text = ""                              -- what's in the search field
local parsed = { source = nil, term = "" }
local answers = {}                           -- { [sourceId] = rows } for the current text
local seq = 0                                -- the current search; answers for older ones are dropped
local flat = {}                              -- the rows on screen, top to bottom
local sel = 1                                -- the selected row in flat
local picked = false                         -- true once ↑ ↓ or the pointer chose a row (until the search changes)
local homeShown = false                      -- When opened → "On ↓": ↓ on the empty bar showed the home view
local inputGen = 0                           -- bumped when the text is set from outside: a new key shows it
-- When keys, IPC or typing last moved the selection or changed the rows. A pointer resting over the list gets a
-- hover event on every re-render, which would steal the selection back; hovers this soon after are ignored.
local touched = -1
local HOVER_QUIET = 0.4
local icons = {}                             -- "size:name" -> file path, or false when there's none
local keepId = nil                           -- a row that answered { stay = true }: selected again once it's back

-- Nested states, each left with Escape (or Backspace on an empty argument):
local argRow = nil                           -- Tab on a row that takes an argument: the bar is its argument field
local asking = false                         -- "?" typed first: the bar asks Lumen; the "?" becomes the chip before it
local argFrom = ""                           -- the search to go back to
local actionsOn = false                      -- Ctrl+K: the right column lists the selected row's actions
local actList = {}
local actSel = 1
local output = nil                           -- a fullOutput script's run: { title, text, running, failed }
local confirm = nil                          -- { key, at }: Enter once more runs it
local crashed = nil                          -- an error caught in a handler (shown instead of the results)
-- Lumen's chat in the card (lumen.luau): { turns = { Lumen.turn }, conv = chat id once saved, busy, gen }
local lumen = nil
local lumenGen = 0
local lumenPaintQueued = false
-- The preview column, once shown, stays for the rest of that search (seq), so moving between rows doesn't make the
-- card jump in width; it only opens for a row with something to show (hasDetail).
local sideSeq = -1
-- "> Timer": the card is the timer setter (timerset.luau); timerFrom is the search to go back to
local timerOn = false
local timerFrom = ""
-- ">apps": every app as a grid of icons (grid.luau), the bar its search. gridApps: the apps shown, gridSel the selected
-- one; gridGen drops an answer for an older search.
local gridOn = false
local gridApps = {}
local gridSel = 1
local gridGen = 0

local render, run, activate, activateRow, paint, renderLumen, startLumen, renderTimer, openTimer, closeTimer
local openGrid, closeGrid, gridSearch, renderGrid

-- Tankobon's face (face.luau): `~` typed into an empty search, or Ctrl+Enter on a Tankobon show, grows the card into
-- it; the bar is its search box. Back (Escape, Backspace on an empty bar, the arrow) leaves it for the text it was
-- opened from.
local faceOn = false
local faceFrom = ""
-- The Hyprland submap holding the keyboard (svc.luau entered "spotlight"): "spotlight" (Escape closes, from
-- Hyprland, so it closes even if this runtime is stuck), "spotlight-nested" (Escape comes here: back out of the
-- argument field, the actions, the output), "spotlight-nested-empty" (also Backspace: leaves the empty argument field),
-- and the face's own (desk/binds.lua). Dispatches go one at a time (the next from the last one's callback), always to
-- the latest wanted submap, so two hyprctl calls can never land out of order. close() makes "reset" the last one.
local submap = "spotlight"
local wantSubmap = "spotlight"
local submapBusy = false
local submapLocked = false

local function pumpSubmap()
  if submapBusy or wantSubmap == submap then return end
  submapBusy = true
  submap = wantSubmap
  noctalia.runAsync({ "hyprctl", "dispatch", string.format('hl.dsp.submap("%s")', submap) }, function()
    submapBusy = false
    pumpSubmap()
  end)
end

local function wantMap(name, lock)
  if submapLocked then return end
  submapLocked = lock or false
  wantSubmap = name
  pumpSubmap()
end

-- Motion and the card's shape are in card.luau. The tweens run from onFrameTick, which is only asked for while one is
-- moving: a resting Spotlight costs no frames.
local moving = Card.moving
local retarget = Card.retarget

local openP = Card.tween(0)                  -- how far the card has unfolded (its height times p), the dim and the
                                             -- content's opacity
local cardW = Card.tween(LIST_W)
local cardH = Card.tween(BAR_H)
local closing = false                        -- the close animation is running: the layer hides when it ends
local content = {}                           -- the card's children, built by render() for paint() to draw each frame
local ticking = false                        -- frame ticks are on (only while a tween moves)

local function iconPath(name, size)
  if name == nil or name == "" then return nil end
  size = size or 56
  local k = size .. ":" .. name
  if icons[k] == nil then
    local p
    if name:sub(1, 1) == "/" then
      p = noctalia.fileExists(name) and name or nil
    else
      p = noctalia.appIconPath(name, size)
    end
    icons[k] = (p and p ~= "") and p or false
  end
  return icons[k] or nil
end

-- The keyboard is given back at once; the card folds back and the layer hides when that ends (paint). Should frame
-- ticks stop coming, a timer a little longer than the animation (at least 0.4 s) hides it anyway; a hidden runtime's
-- callbacks never fire, so it can't hide a newer one. The service (svc.luau) is told too, and hides the layer itself
-- if it's still up 0.7 s later: a runtime too broken to finish its own close can't keep the keyboard.
local function hideAll()
  noctalia.layer.hide("search")
end

-- After `secs`: a timer in yoake's Noctalia (noctalia.ext), a sleep process in a stock one.
local function after(secs, fn)
  if noctalia.ext then
    noctalia.ext.after(secs * 1000, fn)
  else
    noctalia.runAsync({ "sleep", string.format("%.2f", secs) }, fn)
  end
end

local function close()
  if closing then return end
  closing = true
  wantMap("reset", true)
  -- the search, for "Keep last search" (Settings → General) on the next open
  local last = argRow and argFrom or (asking and ("?" .. text) or (gridOn and (">apps " .. text) or text))
  pcall(noctalia.state.set, "lastSearch", { text = last, at = noctalia.nowMs() })
  pcall(noctalia.state.set, "closing", noctalia.nowMs())
  after(math.max(0.4, 0.2 / Card.SPEED + 0.3), hideAll)
  retarget(openP, 0, 200, "inOutQuad", noctalia.nowMs())
  paint()
end

-- Every way in (typing, Enter, IPC keys, frame ticks) goes through this: an error shows on the card instead of
-- leaving a Spotlight that answers nothing, and an error while showing it closes Spotlight.
local function guarded(name, fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if ok then return end
    noctalia.log("spotlight: " .. name .. ": " .. tostring(err))
    if crashed or closing then
      pcall(close)
      return
    end
    crashed = name .. ": " .. tostring(err)
    local ok2 = pcall(render)
    if not ok2 then pcall(close) end
  end
end

-- Once: a layer runtime lives on one output, from show to hide.
local SCREEN = Card.screenSize(layer.outputName())
local SCREEN_W = SCREEN.w

local function failRow(s, err)
  pcall(noctalia.log, "spotlight: " .. s.id .. ": " .. tostring(err))
  return { id = "", title = s.section .. " couldn't answer", subtitle = tostring(err), glyph = "alert-triangle" }
end

local function keyOf(r)
  return Commands.key(r)
end

local function lookupable(r)
  local s = BY_ID[r.source]
  return s ~= nil and s.lookup ~= nil and r.id ~= ""
end

-- One result (ResultRow.qml): the icon (or a glyph, or a script's emoji) and the title; the dim subtitle only on the
-- selected row; the command's alias as a small tag on the right.
local function row(r, index)
  local selected = index == sel
  local hint = r.id == ""
  local fg = selected and "on_primary" or (hint and "on_surface_variant" or "on_surface")
  local path = iconPath(r.icon)
  local showSub = selected and r.subtitle ~= nil and r.subtitle ~= ""
  local listW = LIST_W - 16
  local tag = r.alias or (r.inUse and "In use") or nil
  local labels = {
    ui.label({ text = r.title or "", fontSize = px(15), fontFamily = r.font or FONT, color = fg, maxLines = 1,
               maxWidth = listW - 64 - (showSub and 160 or 0) - (tag and 60 or 0) - (r.star and 24 or 0) }),
  }
  if showSub then
    table.insert(labels, ui.label({ text = r.subtitle, fontSize = px(12), fontFamily = FONT, color = fg, opacity = 0.6,
                                  maxLines = 1, flexGrow = 1 }))
  end
  local icon
  if path then
    icon = ui.image({ path = path, width = 28, height = 28, fit = "contain" })
  elseif r.emoji then
    icon = ui.row({ width = 28, height = 28, align = "center", justify = "center" },
                  { ui.label({ text = r.emoji, fontSize = px(18) }) })
  else
    icon = ui.row({ width = 28, height = 28, align = "center", justify = "center" },
                  { ui.glyph({ name = r.glyph or "file", size = px(20), color = fg }) })
  end
  local kids = { icon, ui.row({ gap = 10, align = "center", flexGrow = 1 }, labels) }
  if r.star then
    table.insert(kids, ui.glyph({ name = "star-filled", size = px(15), color = selected and "on_primary" or "primary" }))
  end
  if tag then
    table.insert(kids, ui.row({ paddingH = 7, height = 20, radius = 6, align = "center",
                                fill = selected and "on_primary/0.18" or "on_surface/0.08" }, {
      ui.label({ text = tag, fontSize = px(11), fontFamily = FONT, color = fg, opacity = 0.8, maxLines = 1 }),
    }))
  end
  return ui.row({
    key = "row:" .. index, height = ROW_H, radius = 10, paddingH = 12, gap = 12, align = "center",
    fill = selected and "primary/0.9" or nil,
    onClick = guarded("click", function() activate(index, false) end),
    onHover = guarded("hover", function(hovered)
      if hovered ~= false and not closing and not actionsOn and sel ~= index and os.clock() - touched > HOVER_QUIET then
        sel = index
        picked = true
        confirm = nil
        render()
      end
    end),
  }, kids)
end

-- A section's header (ResultList.qml): uppercase, small and dim, at the foot of its 28 px.
local function header(title)
  return ui.column({ height = HEADER_H, justify = "end", align = "start", paddingH = 22 - 8 }, {
    ui.label({ text = string.upper(title or ""), fontSize = px(11), fontFamily = FONT, fontWeight = "semibold",
               color = "on_surface_variant", opacity = 0.7, maxLines = 1 }),
    ui.box({ height = 5 }),
  })
end

local tankobonPreview = TkPreview.make({
  after = after, render = function() render() end, current = function() return flat[sel] end, font = FONT,
  width = PREVIEW_W,
})

local function column(kids, key)
  return ui.row({ width = PREVIEW_W, align = "stretch" }, {
    ui.box({ width = 1, fill = "outline/0.25" }),
    ui.column({ key = key, flexGrow = 1, padding = 20, gap = 12, align = "center", justify = "center", clip = true }, kids),
  })
end

-- Rows worth a preview column: something more than their icon and title (a quicklink's link, a snippet's text, a
-- script's description, a Tankobon show's cover). Apps, windows, actions and the rest show none: the card stays
-- the width of its list.
local function hasDetail(r)
  if r == nil or r.id == "" then return false end
  if r.source == "tankobon" and (r.itemId ~= nil or r.malId ~= nil) then return true end
  if r.source == "streamless" and r.login ~= nil and r.live then return true end
  if r.font ~= nil or r.nerd ~= nil then return true end
  if r.previewText ~= nil or r.link ~= nil then return true end
  return r.script ~= nil and type(r.script.description) == "string" and r.script.description ~= ""
end

-- The selected row, big (DefaultPreview.qml): its icon at 96 px and its title under it; a snippet's text, a
-- quicklink's link, a script's description; the alias and the hotkey when it has them.
-- & Fonts: the font itself, big, with a pangram, digits and (a Nerd Font's) icons; a Nerd Font still to get, what
-- it is and where it goes.
local function fontPreview(r)
  local w = PREVIEW_W - 40
  local dim = "on_surface_variant"
  local function line(t, size, f, color, extra)
    local p = { text = t, fontSize = size, fontFamily = f or FONT, color = color or "on_surface", maxWidth = w,
                textAlign = "center", maxLines = 3 }
    for k, v in extra or {} do p[k] = v end
    return ui.label(p)
  end
  local kids = {}
  if r.nerd then
    local n = r.nerd
    table.insert(kids, ui.glyph({ name = "download", size = 56, color = dim }))
    table.insert(kids, line(n.family, 20, nil, nil, { fontWeight = "semibold", maxLines = 2 }))
    if n.description ~= "" then table.insert(kids, line(n.description, 12, nil, dim, { maxLines = 4 })) end
    local bits = { n.mono and "Monospaced" or "Proportional" }
    if n.original ~= "" and n.original ~= n.name then table.insert(bits, "from " .. n.original) end
    if n.license ~= "" then table.insert(bits, n.license) end
    table.insert(kids, line(table.concat(bits, "   ·   "), 11, nil, dim, { opacity = 0.8 }))
    table.insert(kids, line("Enter downloads it to ~/.local/share/fonts", 11, nil, dim, { opacity = 0.6 }))
    return column(kids, "preview")
  end
  local f = r.font
  table.insert(kids, line("Aa", 72, f))
  table.insert(kids, line(r.title, 18, f, nil, { maxLines = 2 }))
  table.insert(kids, line(Fonts.SAMPLE, 14, f, dim))
  table.insert(kids, line(Fonts.DIGITS, 13, f, dim, { maxLines = 1 }))
  if f:find("Nerd Font", 1, true) then table.insert(kids, line(Fonts.NERD, 16, f, dim, { maxLines = 1 })) end
  local bits = { r.subtitle }
  if r.star then table.insert(bits, "★ Favourite") end
  table.insert(kids, line(table.concat(bits, "   ·   "), 11, nil, dim, { opacity = 0.8 }))
  return column(kids, "preview")
end

local function preview(r)
  if r.source == "tankobon" and (r.itemId ~= nil or r.malId ~= nil) then return tankobonPreview(r) end
  if r.source == "streamless" and r.login ~= nil and r.live then return Streamless.preview(r, PREVIEW_W, FONT) end
  if r.font ~= nil or r.nerd ~= nil then return fontPreview(r) end
  local path = iconPath(r.icon, 192)
  local w = PREVIEW_W - 40
  local kids = {}
  if path then
    table.insert(kids, ui.image({ path = path, width = 96, height = 96, fit = "contain" }))
  elseif r.emoji then
    table.insert(kids, ui.label({ text = r.emoji, fontSize = 56 }))
  else
    table.insert(kids, ui.glyph({ name = r.glyph or "file", size = 64, color = "on_surface_variant" }))
  end
  table.insert(kids, ui.label({ text = r.argName or r.title or "", fontSize = 20, fontFamily = FONT,
                                fontWeight = "semibold", color = "on_surface", maxLines = 2, maxWidth = w,
                                textAlign = "center" }))
  local detail = r.previewText or (r.link and r.link) or (r.script and (r.script.description or r.script.path)) or nil
  if detail then
    table.insert(kids, ui.label({ text = detail, fontSize = 12, fontFamily = r.previewText and MONO or FONT,
                                  color = "on_surface_variant", maxLines = 8, maxWidth = w,
                                  textAlign = r.previewText and "start" or "center" }))
  end
  local key = keyOf(r)
  local bits = {}
  if P.aliases[key] then table.insert(bits, "Alias  " .. P.aliases[key]) end
  if P.hotkeys[key] then table.insert(bits, "Hotkey  " .. P.hotkeys[key]) end
  if Commands.isFavorite(P, key) then table.insert(bits, "★ Favourite") end
  if r.takesArgs then table.insert(bits, "Tab  " .. (r.argHint or "type a search for it")) end
  if #bits > 0 then
    table.insert(kids, ui.label({ text = table.concat(bits, "   ·   "), fontSize = 11, fontFamily = FONT,
                                  color = "on_surface_variant", opacity = 0.8, maxWidth = w, textAlign = "center",
                                  maxLines = 3 }))
  end
  return column(kids, "preview")
end

-- ---- Ctrl+K: the action panel ----

-- The selected row's actions: what Enter and Ctrl+Enter do, the source's own, then what every command has.
local function buildActions(r)
  local s = BY_ID[r.source]
  local out = { { id = "@run", title = r.primary or PRIMARY[r.source] or "Open", glyph = "corner-down-left", key = "Enter" } }
  if s and s.actions then
    for _, a in s.actions(r) do table.insert(out, a) end
  end
  if r.takesArgs then
    table.insert(out, { id = "@arg", title = "Type " .. (r.argHint or "a Search") .. "…", glyph = "forms", key = "Tab" })
  end
  if lookupable(r) then
    local key = keyOf(r)
    local fav = Commands.isFavorite(P, key)
    table.insert(out, { id = "@fav", title = fav and "Remove from Favourites" or "Add to Favourites",
                        glyph = fav and "star-off" or "star" })
    table.insert(out, { id = "@alias", title = P.aliases[key] and "Change Alias or Hotkey…" or "Set Alias or Hotkey…",
                        glyph = "keyboard" })
    if Ctx.usage[key] then table.insert(out, { id = "@reset", title = "Reset Ranking", glyph = "arrow-back-up" }) end
    table.insert(out, { id = "@hide", title = "Hide from Search", glyph = "eye-off" })
  end
  return out
end

local function actionPanel()
  local kids = {
    ui.row({ height = 30, align = "center", paddingH = 6 }, {
      ui.label({ text = "ACTIONS", fontSize = px(11), fontFamily = FONT, fontWeight = "semibold",
                 color = "on_surface_variant", opacity = 0.7 }),
    }),
  }
  for i, a in actList do
    local selected = i == actSel
    local fg = selected and "on_primary" or "on_surface"
    table.insert(kids, ui.row({
      key = "act:" .. i, height = 36, radius = 8, paddingH = 10, gap = 10, align = "center",
      fill = selected and "primary/0.9" or nil,
      onClick = guarded("action", function() actSel = i; activate(sel, false) end),
    }, {
      ui.glyph({ name = a.glyph or "point", size = 16, color = fg }),
      ui.label({ text = a.title, fontSize = px(14), fontFamily = FONT, color = fg, maxLines = 1, flexGrow = 1 }),
      a.key and ui.label({ text = a.key, fontSize = px(11), fontFamily = FONT, color = fg, opacity = 0.6 }) or nil,
    }))
  end
  return ui.row({ width = PREVIEW_W, align = "stretch" }, {
    ui.box({ width = 1, fill = "outline/0.25" }),
    ui.column({ key = "actions", flexGrow = 1, paddingH = 10, paddingV = 6, gap = 2, clip = true }, kids),
  })
end

local function saveHere()
  if Prefs.save(P) then return true end
  noctalia.notifyError("Spotlight", "Couldn't save its settings to " .. Prefs.dir())
  return false
end

local function openSettings(focusKey)
  noctalia.state.set("settingsFocus", focusKey and { key = focusKey, at = noctalia.nowMs() } or nil)
  -- detached, so it runs after this runtime is gone; the panel opens once Spotlight has given the keyboard back
  noctalia.runAsync({ "sh", "-c", "sleep 0.25; noctalia msg panel-open yoake/spotlight:settings" })
  close()
end

local function runAction(r, a)
  local key = keyOf(r)
  if a.id == "@run" then
    actionsOn = false
    activateRow(r, false, nil)
  elseif a.id == "@arg" then
    actionsOn = false
    argRow, argFrom = r, text
    text = ""
    inputGen += 1
    render()
  elseif a.id == "@fav" then
    Commands.toggleFavorite(P, key)
    saveHere()
    actList = buildActions(r)
    render()
  elseif a.id == "@alias" then
    openSettings(key)
  elseif a.id == "@reset" then
    Ctx.usage[key] = nil
    Prefs.saveUsage(Ctx.usage)
    actionsOn = false
    run()
  elseif a.id == "@hide" then
    P.disabled[key] = true
    saveHere()
    actionsOn = false
    run()
  else
    local s = BY_ID[r.source]
    local res = nil
    if s and s.runAction then res = s.runAction(r, a.id) end
    if type(res) == "table" and res.stay then   -- fonts.luau's star: the list again, on the same row
      actionsOn = false
      keepId = r.id
      run()
      return
    end
    close()
  end
end

-- ---- submaps and text ----

local function setSubmap()
  if closing then return end
  local want = "spotlight"
  if faceOn then
    want = text == "" and "spotlight-face" or (Face.arrowsOurs() and "spotlight-face-show" or "spotlight-face-typing")
  elseif argRow or (asking and not lumen) then
    want = text == "" and "spotlight-nested-empty" or "spotlight-nested"
  elseif gridOn then
    want = text == "" and "spotlight-grid-empty" or "spotlight-grid"   -- ← → move through the grid
  elseif timerOn and TimerSet.state().unit ~= TimerSet.NAME then
    want = "spotlight-timer"   -- ← → move between the fields
  elseif actionsOn or output or confirm or crashed or lumen or timerOn then
    want = "spotlight-nested"
  end
  wantMap(want)
end

local openFace, closeFace

local function leaveAsk()
  asking = false
  text = ""
  inputGen += 1
  run()
end

local function leaveArg()
  argRow = nil
  text = argFrom
  inputGen += 1
  run()
end

local function onChange(newText)
  if closing then return end
  local previous = text
  text = newText or ""
  if faceOn then
    Face.setText(text)
    setSubmap()
    return
  end
  if gridOn then
    gridSearch()
    return
  end
  if timerOn then
    TimerSet.setLabel(text)
    render()
    setSubmap()
    return
  end
  if argRow or output or lumen then
    render()
    setSubmap()
    return
  end
  actionsOn = false
  confirm = nil
  -- "~" typed into an empty search opens Tankobon's face (backspacing down to "~" lists Continue as rows)
  if text == "~" and previous == "" and BY_ID.tankobon then
    openFace("", "")
    return
  end
  run()
end

local function onSubmit(_text)
  if closing then return end
  if faceOn then
    Face.enter(false)
    return
  end
  if output then
    if not output.running then
      noctalia.copyToClipboard(output.text or "", "text/plain")
      close()
    end
    return
  end
  if crashed then
    close()
    return
  end
  if timerOn then
    if TimerSet.submit() then close() end
    return
  end
  if gridOn then
    activateRow(gridApps[gridSel], false, nil)
    return
  end
  if lumen then
    if lumen.busy then return end
    if noctalia.string.trim(text) ~= "" then
      startLumen(text)
    else
      local last = lumen.turns[#lumen.turns]
      if last and last.answer ~= "" then
        noctalia.copyToClipboard(last.answer, "text/plain")
        close()
      end
    end
    return
  end
  if parsed.source == "lumen" and not argRow then
    startLumen(parsed.term)
    return
  end
  if argRow then
    activateRow(argRow, false, text)
    return
  end
  if actionsOn then
    local r, a = flat[sel], actList[actSel]
    if r and a then runAction(r, a) end
    return
  end
  activate(sel, false)
end

local function faceBack()
  if faceOn then closeFace() end
end

-- How many lines `para` (one paragraph) wraps to at `avail` px: measured in yoake's Noctalia (noctalia.ext), else
-- estimated from its length. Word wrapping leaves a little of each line empty.
local function wrapLines(para: string, fontSize: number, avail: number, weight: string?): number
  if para == "" then return 1 end
  local w
  if noctalia.ext and noctalia.ext.measureText then
    local ok, mw = pcall(noctalia.ext.measureText, para, { fontSize = fontSize, fontWeight = weight })
    w = ok and mw or nil
  end
  w = w or (utf8.len(para) or #para) * fontSize * 0.52
  return math.max(1, math.ceil(w * 1.06 / avail))
end

-- Height of a Lumen answer as Noctalia's Markdown view lays it out (body 14 px on 20 px lines, 8 px between
-- paragraphs), roughly: the scroll takes up any difference.
local function answerHeight(md, avail)
  local h, gap = 0, false
  for para in (md .. "\n"):gmatch("([^\n]*)\n") do
    local plain = para:gsub("%*%*", ""):gsub("^#+%s*", ""):gsub("^%s*[-*]%s+", "• ")
    if plain:match("^%s*$") then
      gap = true
    else
      if gap and h > 0 then h += 8 end
      gap = false
      h += wrapLines(plain, 14, avail) * 20
    end
  end
  return h
end

-- A question for Lumen ("? …", or a follow-up in its chat) wraps instead of scrolling sideways: the field turns
-- multiline (Enter still submits) and the bar grows a line at a time, up to PROMPT_MAX_LINES.
local function prompting()
  return lumen ~= nil or (asking and not faceOn and not argRow and not output and not timerOn)
end

-- The text's width at the field's size, in the shell's font (what the field draws with), or estimated from its length.
local function fieldTextWidth(str: string): number
  if noctalia.ext and noctalia.ext.measureText then
    local ok, w = pcall(noctalia.ext.measureText, str, { fontSize = px(22) })
    if ok and w then return w end
  end
  return (utf8.len(str) or #str) * px(22) * 0.52
end

-- Width the field wraps its text at: the bar less its padding (18 a side) and the mode's glyph, less the input's own
-- insets (Input::textViewportWidth: 12 padding + 3 inner, both sides), and 4 to spare so a borderline word counts a
-- line too many rather than too few (too few and the field scrolls its first line out of sight).
local function promptWrapWidth(): number
  return LIST_W - 18 * 2 - px(22) - (12 + 3) * 2 - 4
end

-- Lines one paragraph wraps to at `avail`: word by word, as the field's text layout breaks it (a word wider than a
-- whole line breaks within itself).
local function wrapParagraph(para: string, avail: number): number
  if para == "" then return 1 end
  local lines, line = 1, ""
  for space, word in para:gmatch("(%s*)(%S+)") do
    local candidate = line == "" and word or (line .. space .. word)
    if line ~= "" and fieldTextWidth(candidate) > avail then
      lines += 1
      line = word
    else
      line = candidate
    end
    local w = fieldTextWidth(line)
    if w > avail then   -- one long word: it fills whole lines and carries on into the next
      local extra = math.ceil(w / avail) - 1
      lines += extra
      line = ""
    end
  end
  return lines
end

-- Lines the search text wraps to in the bar's field.
local function promptLines()
  if not prompting() or text == "" then return 1 end
  local avail = promptWrapWidth()
  local n = 0
  for para in (text .. "\n"):gmatch("([^\n]*)\n") do
    n += wrapParagraph(para, avail)
    if n >= PROMPT_MAX_LINES then break end
  end
  return math.clamp(n, 1, PROMPT_MAX_LINES)
end

local function barHeight()
  if not prompting() then return BAR_H end
  return BAR_H + (promptLines() - 1) * PROMPT_LINE_H
end

-- The mark before the field: the search glyph, or the mode's own in its place (Lumen, Apps, Timer, a command's
-- argument). The placeholder names the mode; no chip.
local function modeGlyph(name)
  return ui.glyph({ name = name, size = px(22), color = "on_surface_variant" })
end

local function searchBar(placeholder, lead)
  -- 18 / 0 / -4 put the glyph and the text where tsukiyo's were (20 px in, text 14 px after the glyph): Noctalia's
  -- input has its own inner padding.
  -- A multiline field always gets a height that holds its lines plus its own padding: shorter, and it scrolls its
  -- text to follow the caret, so the line jumped up and down as each character was typed.
  local multi = prompting()
  local lines = promptLines()
  local h = barHeight()
  return ui.row({ key = "bar", height = h, gap = 0, align = multi and "start" or "center", paddingH = 18,
                  paddingV = multi and (BAR_H - PROMPT_LINE_H) // 2 - PROMPT_PAD_V or 0 }, {
    ui.row({ height = multi and PROMPT_LINE_H + 2 * PROMPT_PAD_V or nil, align = "center" }, { lead }),
    ui.input({ key = "search:" .. inputGen, value = text, placeholder = placeholder, fontSize = px(22),
               frameVisible = false, focus = not (timerOn and TimerSet.state().unit ~= TimerSet.NAME), flexGrow = 1,
               translateX = -4,
               multiline = multi, submitOnEnter = multi or nil,
               height = multi and (lines * PROMPT_LINE_H + 2 * PROMPT_PAD_V) or nil,
               onChange = guarded("change", onChange), onSubmit = guarded("submit", onSubmit) }),
  })
end

local function renderFace()
  content = {
    searchBar(Face.HINT, ui.row({ onClick = faceBack, align = "center" }, {
      ui.glyph({ name = "arrow-left", size = px(22), color = "on_surface_variant" }),
    })),
    ui.box({ height = 1, fill = "outline/0.25" }),
    Face.view(),
  }
  local now = noctalia.nowMs()
  retarget(cardW, Face.W, 180, "outQuart", now)
  retarget(cardH, BAR_H + 1 + Face.H, 180, "outQuart", now)
  paint()
  setSubmap()
end

-- Raycast's action bar: what the selected row is, what Enter does, Ctrl+K. A pending confirmation asks for Enter here.
local function footer(r)
  local left, right
  if confirm then
    left = "Press Enter again to " .. (r and (r.argName or r.title) or "run it")
    right = "Esc cancels"
  elseif actionsOn then
    left = r and (r.argName or r.title) or ""
    right = "Enter  run   ·   Esc  back"
  else
    left = r and r.id ~= "" and (r.subtitle and r.source ~= "fallback" and r.subtitle or BY_ID[r.source] and BY_ID[r.source].section)
      or "Spotlight"
    local primary = r and r.id ~= "" and (r.primary or PRIMARY[r.source] or "Open") or nil
    local alt = r and r.altHint and (r.altHint .. "  Ctrl ↵   ·   ") or ""
    right = (primary and (primary .. "  ↵   ·   ") or "") .. alt .. "Actions  Ctrl K"
  end
  return ui.row({ key = "footer", height = FOOTER_H, paddingH = 16, align = "center", gap = 10 }, {
    ui.glyph({ name = confirm and "alert-triangle" or "search", size = 14,
               color = confirm and "error" or "on_surface_variant" }),
    ui.label({ text = left or "", fontSize = px(12), fontFamily = FONT, color = confirm and "error" or "on_surface_variant",
               maxLines = 1, flexGrow = 1, maxWidth = LIST_W - 260 }),
    ui.label({ text = right, fontSize = px(12), fontFamily = FONT, color = "on_surface_variant", opacity = 0.8,
               maxLines = 1 }),
  })
end

-- A fullOutput script's run (scripts.luau): its output in the card, Enter copies it, Escape goes back.
local function renderOutput()
  local o = output
  local body = o.running and "Running…" or ((o.text ~= "" and o.text) or "(no output)")
  local lead = ui.glyph({ name = "script", size = px(22), color = "on_surface_variant" })
  content = {
    ui.row({ key = "bar", height = BAR_H, gap = 14, align = "center", paddingH = 20 }, {
      lead,
      ui.label({ text = o.title, fontSize = px(20), fontFamily = FONT, color = "on_surface", maxLines = 1, flexGrow = 1 }),
      o.failed and ui.label({ text = "exit " .. tostring(o.failed), fontSize = px(12), color = "error" }) or nil,
    }),
    ui.box({ height = 1, fill = "outline/0.25" }),
    ui.scroll({ key = "output", flexGrow = 1, paddingH = 20, paddingV = 12 }, {
      ui.label({ text = body, fontSize = 13, fontFamily = MONO, color = "on_surface", maxWidth = LIST_W + 120 - 40 }),
    }),
    ui.box({ height = 1, fill = "outline/0.25" }),
    ui.row({ key = "footer", height = FOOTER_H, paddingH = 16, align = "center" }, {
      ui.label({ text = o.running and "" or "Copy Output  ↵   ·   Back  Esc", fontSize = px(12), fontFamily = FONT,
                 color = "on_surface_variant", flexGrow = 1, textAlign = "end" }),
    }),
  }
  local now = noctalia.nowMs()
  retarget(cardW, LIST_W + 120, 180, "outQuart", now)
  retarget(cardH, BAR_H + 1 + BODY_MAX_H + 1 + FOOTER_H, 180, "outQuart", now)
  paint()
  setSubmap()
end

-- ---- Lumen's chat (lumen.luau) ----

-- Chunks come many times a second: draw at most every 50 ms.
local function queueLumenRender()
  if lumenPaintQueued then return end
  lumenPaintQueued = true
  after(0.05, guarded("lumen", function()
    lumenPaintQueued = false
    if lumen then render() end
  end))
end

-- Asks `question` in the card: the first one starts the chat, the rest follow up in it (lumen ask --in <id>). The
-- bar empties for the next question; the answer streams in under it.
startLumen = function(question)
  question = noctalia.string.trim(question or "")
  if question == "" then return end
  asking = false
  if lumen == nil then
    lumen = { turns = {}, bodyH = 0 }
    seq += 1   -- answers still coming for the search are dropped
    answers, flat = {}, {}
    actionsOn, confirm = false, nil
  end
  local chat = lumen
  local turn = Lumen.turn(question)
  table.insert(chat.turns, turn)
  text = ""
  inputGen += 1
  if not Lumen.installed() then
    turn.failed, turn.finished, turn.status = "Lumen isn't installed (expected at " .. Lumen.BIN .. ")", true, nil
    render()
    return
  end
  chat.busy = true
  lumenGen += 1
  local mine = lumenGen
  local cmd = Lumen.command(noctalia.expandPath(Lumen.BIN), question, chat.conv)
  local ok = noctalia.runStream(cmd, guarded("lumen", function(line)
    if lumen ~= chat or mine ~= lumenGen or closing then return end
    local conv = Lumen.apply(turn, line, noctalia.json.decode)
    if conv then chat.conv = conv end
    if turn.finished then
      chat.busy = false
      render()
    else
      queueLumenRender()
    end
  end))
  if not ok then
    turn.failed, turn.finished, turn.status = "Couldn't start lumen", true, nil
    chat.busy = false
  end
  render()
end

local function lumenLeave()
  asking = false
  lumen = nil
  lumenGen += 1   -- a stream still running is ignored from here on
  text = ""
  inputGen += 1
  run()
end

-- The chat under the bar: each question, its answer (Markdown) as it streams, and its sources. Same width as the
-- search; it grows with the answer up to ANSWER_MAX_H, then scrolls (kept at the bottom while it streams).
renderLumen = function()
  local chat = lumen
  local w = LIST_W - 40
  local kids, estH = {}, 0
  for i, t in chat.turns do
    if i > 1 then
      table.insert(kids, ui.box({ key = "sep" .. i, height = 1, fill = "outline/0.18" }))
      estH += 11
    end
    table.insert(kids, ui.label({ key = "q" .. i, text = t.question, fontSize = px(15), fontFamily = FONT,
                                  fontWeight = "semibold", color = "on_surface", maxWidth = w }))
    estH += wrapLines(t.question, px(15), w, "semibold") * 19 + 10
    if t.answer ~= "" then
      table.insert(kids, ui.markdown({ key = "a" .. i, text = t.answer, width = w }))
      estH += answerHeight(t.answer, w) + 10
    end
    if t.status then
      table.insert(kids, ui.row({ key = "s" .. i, gap = 8, align = "center" }, {
        ui.glyph({ name = "sparkles", size = 14, color = "primary" }),
        ui.label({ text = t.status, fontSize = px(13), fontFamily = FONT, color = "on_surface_variant" }),
      }))
      estH += 30
    end
    if t.failed then
      table.insert(kids, ui.label({ key = "f" .. i, text = t.failed, fontSize = px(13), fontFamily = FONT,
                                    color = "error", maxWidth = w, maxLines = 6 }))
      estH += 40
    end
    if t.done and #t.sources > 0 then
      local hosts = {}
      for n, src in t.sources do
        if n > 6 then break end
        table.insert(hosts, n .. "  " .. Lumen.host(src.url))
      end
      table.insert(kids, ui.label({ key = "src" .. i, text = table.concat(hosts, "    "), fontSize = px(11),
                                    fontFamily = FONT, color = "on_surface_variant", opacity = 0.75, maxWidth = w,
                                    maxLines = 2 }))
      estH += wrapLines(table.concat(hosts, "    "), px(11), w) * 15 + 10
    end
  end
  -- grows, never shrinks, while the chat is open: a streaming answer mustn't make the card bob
  chat.bodyH = math.max(chat.bodyH or 0, math.clamp(estH + 24, 72, ANSWER_MAX_H))
  local last = chat.turns[#chat.turns]
  local left = chat.busy and ((last and last.status) or "Answering…") or "Lumen"
  local right
  if chat.busy then
    right = "Back  Esc"
  elseif text ~= "" then
    right = "Ask  ↵   ·   Lumen's window  Ctrl ↵   ·   Back  Esc"
  else
    right = "Copy answer  ↵   ·   Lumen's window  Ctrl ↵   ·   Back  Esc"
  end
  content = {
    searchBar(chat.busy and "Lumen is answering…" or "Ask Lumen a follow-up…", modeGlyph("sparkles")),
    ui.box({ height = 1, fill = "primary/0.5" }),
    ui.scroll({ key = "answer", flexGrow = 1, paddingH = 20, paddingV = 12, gap = 10, stickToBottom = true },
              kids),
    ui.box({ height = 1, fill = "outline/0.25" }),
    ui.row({ key = "footer", height = FOOTER_H, paddingH = 16, align = "center", gap = 10 }, {
      ui.glyph({ name = "sparkles", size = 14, color = "on_surface_variant" }),
      ui.label({ text = left, fontSize = px(12), fontFamily = FONT, color = "on_surface_variant", maxLines = 1,
                 flexGrow = 1 }),
      ui.label({ text = right, fontSize = px(12), fontFamily = FONT, color = "on_surface_variant", opacity = 0.8,
                 maxLines = 1 }),
    }),
  }
  local now = noctalia.nowMs()
  retarget(cardW, LIST_W, 180, "outQuart", now)
  retarget(cardH, barHeight() + 1 + chat.bodyH + 1 + FOOTER_H, 180, "outQuart", now)
  paint()
  setSubmap()
end

-- ---- "> Timer": the timer setter (timerset.luau) ----

local timerEnv = {
  font = FONT,
  change = function(i, t)
    guarded("timer", function()
      TimerSet.type(i, t)   -- a non-digit (or a third digit) remakes the field without it
      render()
    end)()
  end,
  submit = function()
    guarded("timer", function()
      if TimerSet.submit() then close() end
    end)()
  end,
}

-- The timers already going, under the setter: each one's name, time left, a bar of how much has gone by, and
-- pause / resume, restart and cancel (yoake/timers' service does them; the list is re-read once it has).
local TIMER_ROW_H = 52
local TIMERS_SHOWN = 4   -- rows before the list scrolls
local timerTick = 0       -- the running list's once-a-second redraw; a new one stops the old

local function timerSend(event, id)
  Timers.send(event, tostring(id))
  after(0.25, function()
    if timerOn then render() end
  end)
end

local function runningTimers(now)
  local out = {}
  for _, t in Timers.running() do
    if type(t) == "table" and type(t.id) == "number" and type(t.total) == "number" and t.total > 0 then
      table.insert(out, t)
    end
  end
  local function left(t)
    return type(t.left) == "number" and t.left or math.max(0, (t.ends or now) - now)
  end
  table.sort(out, function(a, b)
    local pa, pb = type(a.left) == "number", type(b.left) == "number"
    if pa ~= pb then return not pa end
    if left(a) ~= left(b) then return left(a) < left(b) end
    return a.id < b.id
  end)
  return out, left
end

local function timerRow(t, left)
  local paused = type(t.left) == "number"
  local secs = left(t)
  local name = (type(t.label) == "string" and t.label ~= "") and t.label or (Timers.words(t.total) .. " timer")
  local function btn(glyph, tip, event)
    return ui.button({ glyph = glyph, variant = "ghost", controlSize = "sm", tooltip = tip,
                       onClick = guarded("timer", function() timerSend(event, t.id) end) })
  end
  return ui.row({ key = "run:" .. t.id, height = TIMER_ROW_H, paddingH = 14, align = "center", gap = 12 }, {
    ui.ring({ progress = math.clamp(1 - secs / t.total, 0, 1), fill = paused and "on_surface_variant" or "primary",
              track = "on_surface/0.12", thickness = 3, width = px(26), height = px(26) }),
    ui.column({ gap = 1, flexGrow = 1 }, {
      ui.label({ text = Timers.clock(secs), fontSize = px(17), fontFamily = FONT, fontWeight = "medium",
                 color = paused and "on_surface_variant" or "on_surface", maxLines = 1 }),
      ui.label({ text = name, fontSize = px(12), fontFamily = FONT, color = "on_surface_variant", maxLines = 1 }),
    }),
    btn(paused and "player-play" or "player-pause", paused and "Resume" or "Pause", "toggle"),
    btn("rotate-clockwise", "Restart", "restart"),
    btn("x", "Cancel", "cancel"),
  })
end

-- Redraws once a second while the setter is open and a timer runs, so the countdowns and bars move.
local function tickTimers(token)
  after(1, function()
    if not timerOn or token ~= timerTick then return end
    guarded("timer", render)()
    tickTimers(token)
  end)
end

-- One row, HH : MM : SS, under the bar (the timer's name); the timers already going below it; a footer saying what
-- Enter will start.
renderTimer = function()
  local body, bodyH = TimerSet.view(timerEnv)
  local running, leftOf = runningTimers(os.time())
  if #running > 0 then
    local rows = {}
    for _, t in running do table.insert(rows, timerRow(t, leftOf)) end
    local listH = math.min(#running, TIMERS_SHOWN) * TIMER_ROW_H + 2 * LIST_MARGIN
    body = ui.column({ key = "timerwrap", align = "stretch" }, {
      body,
      ui.box({ height = 1, fill = "outline/0.25" }),
      header("Running"),
      ui.scroll({ key = "running", height = listH, paddingH = 4, paddingV = 0, gap = 0 }, rows),
    })
    bodyH += 1 + HEADER_H + listH
  end
  local st = TimerSet.state()
  local secs = TimerSet.secs()
  local lead = modeGlyph("hourglass")
  local left = secs > 0 and ("Start " .. Timers.words(secs) .. (st.label ~= "" and (" · " .. st.label) or ""))
    or "Type how long"
  content = {
    searchBar("Timer name (optional)", lead),
    ui.box({ height = 1, fill = "outline/0.25" }),
    ui.column({ key = "timerbody", flexGrow = 1, align = "stretch" }, { body }),
    ui.box({ height = 1, fill = "outline/0.25" }),
    ui.row({ key = "footer", height = FOOTER_H, paddingH = 16, align = "center", gap = 10 }, {
      ui.label({ text = left, fontSize = px(12), fontFamily = FONT, color = "on_surface_variant", maxLines = 1,
                 flexGrow = 1 }),
      ui.label({ text = "Move  ← →   ·   Start  ↵   ·   Back  Esc", fontSize = px(12), fontFamily = FONT,
                 color = "on_surface_variant", opacity = 0.8, maxLines = 1 }),
    }),
  }
  local now = noctalia.nowMs()
  retarget(cardW, LIST_W, 180, "outQuart", now)
  retarget(cardH, barHeight() + 1 + bodyH + 1 + FOOTER_H, 180, "outQuart", now)
  paint()
  setSubmap()
end

openTimer = function(from)
  timerOn = true
  timerFrom = from or ""
  seq += 1   -- answers still coming for the search are dropped
  answers, flat = {}, {}
  actionsOn, confirm = false, nil
  TimerSet.start()
  text = ""
  inputGen += 1
  render()
  timerTick += 1
  tickTimers(timerTick)
end

closeTimer = function()
  timerOn = false
  text = timerFrom
  inputGen += 1
  run()
end

-- ---- ">apps": every app as a grid (grid.luau) ----

-- The apps for the bar's text: all of them by name with nothing typed, else apps.luau's matches, ranked as in the
-- search (aliases, frecency, hidden commands: commands.luau). Waits for the app list on a cold open.
gridSearch = function()
  gridGen += 1
  local mine = gridGen
  local term = noctalia.string.trim(text)
  gridSel = 1
  Apps.whenLoaded(guarded("grid", function()
    if mine ~= gridGen or not gridOn then return end
    local function done(rows)
      if mine ~= gridGen or not gridOn then return end
      rows = rows or {}
      for _, r in rows do r.source = "apps" end
      rows = Commands.adjust(rows, term, P, Ctx.usage, os.time())
      local list = {}
      for _, r in rows do
        if r.id ~= "" then table.insert(list, r) end
      end
      gridApps = term == "" and Grid.sortByName(list) or Rank.sortStable(list)
      gridSel = 1
      touched = os.clock()
      render()
    end
    if term == "" then
      done(Apps.all())
    else
      Apps.query(term, done, true, function(fn) return guarded("grid", fn) end)
    end
  end))
  render()
end

-- Icons are looked up a few at a time: the first paint of ~150 apps mustn't spend Noctalia's 25 ms on icon lookups.
-- One not looked up yet shows the app glyph, and the grid paints again a moment later with the next batch.
local gridIconsQueued = false
local function gridIcon(name, started)
  local k = Grid.ICON .. ":" .. tostring(name)
  if icons[k] ~= nil or os.clock() - started < 0.006 then return iconPath(name, Grid.ICON), true end
  if not gridIconsQueued then
    gridIconsQueued = true
    after(0, guarded("grid", function()
      gridIconsQueued = false
      if gridOn then render() end
    end))
  end
  return nil, false
end

-- One app: its icon and its name under it, on a tile the selection fills (the rows' primary).
local function gridCell(r, index, started)
  local selected = index == gridSel
  local fg = selected and "on_primary" or "on_surface"
  local path, known = gridIcon(r.icon, started)
  local icon
  if path then
    icon = ui.image({ path = path, width = Grid.ICON, height = Grid.ICON, fit = "contain" })
  else
    icon = ui.row({ width = Grid.ICON, height = Grid.ICON, align = "center", justify = "center" }, {
      ui.glyph({ name = r.glyph or "app-window", size = 40, color = fg, opacity = known and 1 or 0.4 }),
    })
  end
  return ui.column({
    key = "cell:" .. index, width = Grid.CELL_W, height = Grid.CELL_H, radius = 14, paddingH = 6, paddingV = 10,
    gap = 8, align = "center", justify = "start", fill = selected and "primary/0.9" or nil,
    onClick = guarded("click", function()
      gridSel = index
      activateRow(r, false, nil)
    end),
    onHover = guarded("hover", function(hovered)
      if hovered ~= false and not closing and gridSel ~= index and os.clock() - touched > HOVER_QUIET then
        gridSel = index
        render()
      end
    end),
  }, {
    icon,
    ui.label({ text = r.title or "", fontSize = px(13), fontFamily = FONT, color = fg, maxLines = 2,
               maxWidth = Grid.CELL_W - 12, textAlign = "center" }),
  })
end

renderGrid = function()
  local started = os.clock()
  local n = #gridApps
  if gridSel > n then gridSel = math.max(n, 1) end
  local lead = modeGlyph("layout-grid")
  local bodyH = Grid.bodyHeight(n)
  local body
  if n == 0 then
    local term = noctalia.string.trim(text)
    body = ui.column({ key = "grid", height = bodyH, align = "center", justify = "center" }, {
      ui.label({ text = term == "" and "Reading apps…" or ("No apps match “" .. term .. "”"), fontSize = px(15),
                 fontFamily = FONT, color = "on_surface_variant" }),
    })
  else
    local lines = {}
    for i, span in Grid.rows(n) do
      local cells = {}
      for j = span[1], span[2] do table.insert(cells, gridCell(gridApps[j], j, started)) end
      table.insert(lines, ui.row({ key = "gridrow:" .. i, height = Grid.CELL_H, gap = 0, align = "start" }, cells))
    end
    -- the scroll pads its content 8 px top and bottom and 4 a side of its own (LIST_MARGIN), and grows to fit its
    -- content unless something holds it: a column of the body's height, the scroll filling it
    body = ui.column({ key = "gridbody", height = bodyH, align = "stretch" }, {
      ui.scroll({ key = "grid", flexGrow = 1, paddingH = Grid.PAD - 4, paddingV = Grid.PAD - LIST_MARGIN, gap = 0,
                  revealKey = "cell:" .. gridSel }, lines),
    })
  end
  local r = gridApps[gridSel]
  local left = r and (r.title .. ((r.subtitle and r.subtitle ~= "Application") and ("  ·  " .. r.subtitle) or ""))
    or (n .. " apps")
  content = {
    searchBar("Search apps", lead),
    ui.box({ height = 1, fill = "outline/0.25" }),
    body,
    ui.box({ height = 1, fill = "outline/0.25" }),
    ui.row({ key = "footer", height = FOOTER_H, paddingH = 16, align = "center", gap = 10 }, {
      ui.glyph({ name = "layout-grid", size = 14, color = "on_surface_variant" }),
      ui.label({ text = left, fontSize = px(12), fontFamily = FONT, color = "on_surface_variant", maxLines = 1,
                 flexGrow = 1 }),
      ui.label({ text = "Open  ↵   ·   Move  ← ↑ ↓ →   ·   Back  Esc", fontSize = px(12), fontFamily = FONT,
                 color = "on_surface_variant", opacity = 0.8, maxLines = 1 }),
    }),
  }
  local now = noctalia.nowMs()
  retarget(cardW, Grid.width(), 180, "outQuart", now)
  retarget(cardH, BAR_H + 1 + bodyH + 1 + FOOTER_H, 180, "outQuart", now)
  paint()
  setSubmap()
end

-- term: the search to start with (">apps fire" opens it on "fire"). Back (Escape, Backspace on an empty bar) goes
-- to an empty search.
openGrid = function(term)
  gridOn = true
  seq += 1   -- answers still coming for the search are dropped
  answers, flat = {}, {}
  actionsOn, confirm = false, nil
  gridApps, gridSel = {}, 1
  text = term or ""
  inputGen += 1
  gridSearch()
end

closeGrid = function()
  gridOn = false
  gridGen += 1
  gridApps = {}
  text = ""
  inputGen += 1
  run()
end

local function renderCrash()
  content = {
    searchBar("Spotlight Search", ui.glyph({ name = "alert-triangle", size = px(22), color = "error" })),
    ui.box({ height = 1, fill = "outline/0.25" }),
    ui.column({ key = "crash", paddingH = 20, paddingV = 14, gap = 6 }, {
      ui.label({ text = "Spotlight hit an error", fontSize = px(15), fontFamily = FONT, color = "error" }),
      ui.label({ text = crashed, fontSize = 12, fontFamily = MONO, color = "on_surface_variant", maxLines = 6,
                 maxWidth = LIST_W - 40 }),
      ui.label({ text = "Enter or Esc closes it. Details are in Noctalia's log.", fontSize = px(12), fontFamily = FONT,
                 color = "on_surface_variant" }),
    }),
  }
  local now = noctalia.nowMs()
  retarget(cardW, LIST_W, 180, "outQuart", now)
  retarget(cardH, BAR_H + 1 + 130, 180, "outQuart", now)
  paint()
  setSubmap()
end

-- ---- what the list shows ----

local function homeSections()
  local out = {}
  local favs, shown = {}, {}
  for _, key in P.favorites do
    local src, id = key:match("^([^:]+):(.*)$")
    local s = src and BY_ID[src]
    if s and s.lookup and not P.disabled[key] then
      local r = s.lookup(id)
      if r then
        r.source, r.cmd, r.alias = src, key, P.aliases[key]
        table.insert(favs, r)
        shown[key] = true
      end
    end
  end
  if #favs > 0 then table.insert(out, { key = "favorites", title = "Favourites", rows = favs }) end
  local sugg = {}
  for _, key in Commands.suggestions(Ctx.usage, os.time(), 8, shown, P.disabled) do
    local src, id = key:match("^([^:]+):(.*)$")
    local s = src and BY_ID[src]
    if s and s.lookup and #sugg < 5 then
      local r = s.lookup(id)
      if r then
        r.source, r.cmd, r.alias = src, key, P.aliases[key]
        table.insert(sugg, r)
      end
    end
  end
  if #sugg > 0 then table.insert(out, { key = "suggestions", title = "Suggestions", rows = sugg }) end
  return out
end

-- Raycast's fallback commands: the search handed to the web, the files search or Lumen (Settings → Advanced), and
-- quicklinks marked as fallbacks. Never the Top Hit; when nothing else matched, the first is selected.
local function fallbackSection(term)
  local rows = {}
  for _, f in P.fallbacks do
    if f == "web" then
      local q = noctalia.string.urlEncode(term)
      table.insert(rows, { source = "web", id = Web.engine():gsub("%%s", function() return q end),
                           title = "Search the web for “" .. term .. "”", glyph = "world-search", noTop = true,
                           subtitle = "Web" })
    elseif f == "files" and BY_ID.files then
      table.insert(rows, { source = "fallback", id = "files", title = "Search files for “" .. term .. "”",
                           glyph = "file-search", noTop = true, subtitle = "Files" })
    elseif f == "lumen" and BY_ID.lumen then
      table.insert(rows, { source = "lumen", id = term, title = "Ask Lumen: “" .. term .. "”", glyph = "sparkles",
                           noTop = true, subtitle = "Lumen" })
    end
  end
  for _, q in P.quicklinks do
    if q.fallback then
      local r = BY_ID.quicklinks.row(q, term, nil)
      r.source, r.noTop = "quicklinks", true
      table.insert(rows, r)
    end
  end
  if #rows == 0 then return nil end
  return { key = "fallbacks", title = "Use “" .. term .. "” with…", rows = rows }
end

render = function()
  if closing then return end   -- answers arriving during the close don't regrow the card
  if crashed then
    renderCrash()
    return
  end
  if faceOn then
    renderFace()
    return
  end
  if output then
    renderOutput()
    return
  end
  if lumen then
    renderLumen()
    return
  end
  if timerOn then
    renderTimer()
    return
  end
  if gridOn then
    renderGrid()
    return
  end
  local sections
  local composing = parsed.source == "lumen" and not argRow
  if argRow or composing then
    sections = {}   -- "? …": just the question in the bar; Enter answers under it (renderLumen)
  elseif parsed.source == nil and parsed.term == "" and (P.onOpen == "home" or homeShown) then
    sections = homeSections()
  else
    sections = Rank.merge(answers, SOURCES, parsed.source)
    if parsed.source == nil and parsed.term ~= "" then
      local fb = fallbackSection(parsed.term)
      if fb then table.insert(sections, fb) end
    end
  end
  flat = Rank.flatten(sections)
  if keepId then
    for i, r in ipairs(flat) do
      if r.id == keepId then
        sel, picked, keepId = i, true, nil
        break
      end
    end
  end
  if not picked then
    -- start on the first row Enter may run without a second look: never a session action or fallback (noTop) that
    -- only leads because nothing else matched. If every row is one, the first is still selected.
    sel = 1
    for i, r in ipairs(flat) do
      if r.id ~= "" and not r.noTop then
        sel = i
        break
      end
    end
  end
  if sel > #flat then sel = math.max(#flat, 1) end
  local body = {}
  local rowsH = 2 * LIST_MARGIN
  local src = parsed.source and BY_ID[parsed.source]
  if not argRow and not composing and src and parsed.term == "" and not src.emptyLists then
    table.insert(body, ui.row({ key = "hint", height = ROW_H, paddingH = 14, align = "center" }, {
      ui.label({ text = src.symbol .. " " .. src.hint, fontSize = px(13), fontFamily = FONT,
                 color = "on_surface_variant", opacity = 0.7 }),
    }))
    rowsH += ROW_H
  end
  local index = 0
  for _, s in sections do
    -- the Top Hit is the first row, with no header above it (as on tsukiyo: it's obvious what it is)
    if s.key ~= "top" then
      table.insert(body, header(s.title))
      rowsH += HEADER_H
    end
    for _, r in s.rows do
      index += 1
      table.insert(body, row(r, index))
      rowsH += ROW_H
    end
  end
  local selected = flat[sel]
  local real = selected ~= nil and selected.id ~= ""
  if actionsOn and not real then actionsOn = false end
  if real and P.preview and hasDetail(selected) then sideSeq = seq end
  local showSide = real and (actionsOn or (P.preview and sideSeq == seq))
  local targetH = barHeight()
  local lead
  if argRow then
    -- the argument field: the command's glyph before it, and its name (with what to type) as the placeholder
    lead = modeGlyph(argRow.glyph or "forms")
  elseif composing then
    lead = modeGlyph("sparkles")
  elseif parsed.source == "web" or (real and selected.source == "web") then
    -- ! Web, or the web search row picked: Enter hands the text to the browser, so a globe in place of the lens
    lead = modeGlyph("world")
  else
    lead = modeGlyph("search")
  end
  local argName = argRow and (argRow.argName or argRow.title)
  local argText = argRow and ((argRow.argHint and argRow.argHint ~= argName) and (argName .. ": " .. argRow.argHint)
                              or (argName .. "…"))
  local cardList = { searchBar(argText or (composing and "Ask Lumen…" or "Spotlight Search"), lead) }
  if #body > 0 then
    -- & Fonts' preview (the face big, a pangram, digits, icons) needs more room than the others
    local sideMin = (flat[1] and flat[1].source == "fonts") and FONT_PREVIEW_MIN_H or PREVIEW_MIN_H
    local bodyH = math.min(math.max(rowsH, showSide and sideMin or 0), BODY_MAX_H)
    if actionsOn then bodyH = math.max(bodyH, math.min(BODY_MAX_H, 30 + 12 + 38 * #actList)) end
    table.insert(cardList, ui.box({ height = 1, fill = "outline/0.25" }))
    -- paddingH 4: the scroll adds 4 of its own, so rows sit 8 px in (and headers 22) as on tsukiyo; LIST_MARGIN is
    -- its own top and bottom padding
    local list = ui.scroll({ key = "results", paddingH = 4, paddingV = 0, gap = 0, flexGrow = 1,
                             revealKey = #flat > 0 and ("row:" .. sel) or "" }, body)
    local side = showSide and (actionsOn and actionPanel() or preview(selected)) or nil
    table.insert(cardList, ui.row({ key = "body", height = bodyH, align = "stretch" }, side and { list, side } or { list }))
    table.insert(cardList, ui.box({ height = 1, fill = "outline/0.25" }))
    table.insert(cardList, footer(selected))
    targetH += 1 + bodyH + 1 + FOOTER_H
  elseif argRow or composing then
    local hint
    if argRow then
      hint = (PRIMARY[argRow.source] or "Run") .. "  ↵   ·   Back  Esc"
    elseif not Lumen.installed() then
      hint = "Lumen isn't installed (~/.local/bin/lumen)"
    elseif parsed.term == "" then
      hint = "Back to search  ⌫"
    else
      hint = "Ask  ↵   ·   In Lumen's window  Ctrl ↵   ·   Back  Esc"
    end
    table.insert(cardList, ui.box({ height = 1, fill = composing and "primary/0.5" or "outline/0.25" }))
    local kids = {}
    if composing then
      table.insert(kids, ui.glyph({ name = "sparkles", size = 14, color = "primary" }))
      table.insert(kids, ui.label({ text = "AI answer from Lumen", fontSize = px(12), fontFamily = FONT,
                                    color = "on_surface_variant", maxLines = 1 }))
    end
    table.insert(kids, ui.label({ text = hint, fontSize = px(12), fontFamily = FONT, color = "on_surface_variant",
                                  flexGrow = 1, textAlign = "end" }))
    table.insert(cardList, ui.row({ key = "footer", height = FOOTER_H, paddingH = 16, align = "center", gap = 10 }, kids))
    targetH += 1 + FOOTER_H
  end
  content = cardList
  local now = noctalia.nowMs()
  retarget(cardW, showSide and LIST_W + PREVIEW_W or LIST_W, 180, "outQuart", now)
  retarget(cardH, targetH, 180, "outQuart", now)
  paint()
  setSubmap()
end

-- Draws the card at the tweens' current values: only the outer frame changes from frame to frame. The layer covers the
-- monitor (over the bar), so it draws the dim itself, around the card (card.luau).
paint = function()
  Card.configure(P)
  local now = noctalia.nowMs()
  local o = { open = openP, w = cardW, h = cardH, screenW = SCREEN_W, screenH = SCREEN.h, dim = P.dim,
              content = content, onClose = guarded("outside", close) }
  if FLOATING then
    o.fill = Card.solid()
    layer.render(Card.floating(o, now))
  else
    o.fill = Card.glass()
    layer.render(Card.frame(o, now))
  end
  if closing and not moving(openP, now) then
    hideAll()
    return
  end
  local anyMoving = moving(openP, now) or moving(cardW, now) or moving(cardH, now)
  if anyMoving ~= ticking then
    ticking = anyMoving
    layer.setNeedsFrameTick(anyMoving)
  end
end

local frameTick = guarded("frame", function() paint() end)
function onFrameTick(_deltaMs)
  frameTick()
end

run = function()
  touched = os.clock()
  seq += 1
  local mine = seq
  answers = {}
  sel = 1
  picked = false
  homeShown = false
  actionsOn = false
  confirm = nil
  if not argRow and not asking and not gridOn then
    local term = Grid.match(text)
    if term then
      openGrid(term)
      return
    end
  end
  if not asking and text:sub(1, 1) == "?" and BY_ID.lumen and not argRow then
    asking = true
    text = (text:sub(2):gsub("^%s+", ""))
    inputGen += 1   -- the field, made anew, shows the question without its "?"
  end
  parsed = Rank.parse(asking and ("?" .. text) or text, SYMBOLS)
  local targets = {}
  if parsed.source then
    local s = BY_ID[parsed.source]
    if parsed.term ~= "" or s.emptyLists then targets = { s } end
  elseif parsed.term ~= "" then
    for _, s in SOURCES do
      if s.global and P.root[s.id] ~= false then table.insert(targets, s) end
    end
  end
  local now = os.time()
  -- Answers that come while the loop below runs are drawn once, at its end, not once per source.
  local inLoop = false
  local function show()
    if not inLoop then render() end
  end
  local function ask(s)
    local function done(rows)
      if mine ~= seq then return end
      rows = rows or {}
      for _, r in rows do r.source = s.id end
      rows = Commands.adjust(rows, parsed.term, P, Ctx.usage, now)
      -- with a term, best first (an alias or frecency can move a row up); a bare prefix keeps the source's order
      if parsed.term ~= "" then rows = Rank.sortStable(rows) end
      answers[s.id] = rows
      touched = os.clock()
      show()
    end
    -- pcall only covers the part of query that runs right now. A source wraps its runAsync callbacks in guard(fn):
    -- an error in one becomes this source's "couldn't answer" row (if the search is still the current one).
    local function guard(fn)
      return function(...)
        local ok, e = pcall(fn, ...)
        if not ok and mine == seq then
          answers[s.id] = { failRow(s, e) }
          show()
        end
      end
    end
    local ok, err = pcall(s.query, parsed.term, guard(done), parsed.source ~= nil, guard)
    if not ok then answers[s.id] = { failRow(s, err) } end
  end
  -- Noctalia gives each callback 25 ms of CPU and stops a script that goes over. A cold first search (indexes still
  -- being built) can cost more than that across all sources, so after ~8 ms the rest go on in a callback of their
  -- own; a warm search never gets there.
  local function from(i)
    if mine ~= seq then return end
    local start = os.clock()
    inLoop = true
    while i <= #targets do
      ask(targets[i])
      i += 1
      if i <= #targets and noctalia.ext and os.clock() - start > 0.008 then
        local nexti = i
        after(0, guarded("search", function() from(nexti) end))
        break
      end
    end
    inLoop = false
    render()
  end
  from(1)
end

-- A fullOutput script: run it here and show what it prints. ANSI colour codes are taken out.
local function runOutput(o)
  output = { title = o.title, text = "", running = true }
  text = ""
  inputGen += 1
  render()
  noctalia.runAsync(o.argv, guarded("script", function(result)
    if output == nil or closing then return end
    local out = (result.stdout or "") .. ((result.stderr or "") ~= "" and ("\n" .. result.stderr) or "")
    out = out:gsub("\27%[[%d;]*[A-Za-z]", ""):gsub("%s+$", "")
    output.text = out
    output.running = false
    output.failed = (result.exitCode ~= nil and result.exitCode ~= 0) and result.exitCode or nil
    render()
  end), 30000)
end

-- Runs a row: asks for the second Enter first when it's dangerous, for its argument when one is required and not
-- given, then counts the run (frecency) and closes, unless the source wants Spotlight to stay (Tankobon's face, a
-- script's output).
activateRow = function(r, alt, args)
  if closing or r == nil or r.id == "" then return end
  local key = keyOf(r)
  if not alt and P.confirmDanger and (r.danger or r.confirm) then
    local now = noctalia.nowMs()
    if not (confirm and confirm.key == key and now - confirm.at < CONFIRM_SECS * 1000) then
      confirm = { key = key, at = now }
      render()
      return
    end
  end
  confirm = nil
  if r.script and args == nil and r.args == nil and Scripts.missing(r.script, nil) then
    argRow, argFrom = r, text
    text = ""
    inputGen += 1
    render()
    return
  end
  if r.source == "fallback" then   -- "Search files for …": the files search, typed
    text = "/" .. parsed.term
    inputGen += 1
    run()
    return
  end
  local s = BY_ID[r.source]
  if s == nil then return end
  local ok, res = pcall(s.activate, r, alt, args)
  if not ok then
    answers[s.id] = { failRow(s, res) }
    argRow = nil
    render()
    return
  end
  if lookupable(r) then
    Commands.record(Ctx.usage, key, args ~= nil and argFrom or parsed.term, os.time())
    pcall(Prefs.saveUsage, Ctx.usage)
  end
  -- a source may answer { face = arg }: Tankobon's face on that show (Ctrl+Enter on a show) instead of closing
  if type(res) == "table" and res.face ~= nil then
    openFace(res.face, text)
    return
  end
  if type(res) == "table" and res.timer then
    openTimer(text)
    return
  end
  if type(res) == "table" and res.grid then
    openGrid("")
    return
  end
  if type(res) == "table" and res.search ~= nil then   -- > Fonts: the "&" list
    text = res.search
    inputGen += 1
    run()
    return
  end
  if type(res) == "table" and res.stay then   -- & Fonts' Ctrl+Enter star: the list again, on the same row
    keepId = r.id
    run()
    return
  end
  if type(res) == "table" and res.lumen ~= nil then
    startLumen(res.lumen)
    return
  end
  if type(res) == "table" and res.output ~= nil then
    argRow = nil
    runOutput(res.output)
    return
  end
  close()
end

activate = function(index, alt)
  if actionsOn then
    local a = actList[actSel]
    if a and flat[sel] then runAction(flat[sel], a) end
    return
  end
  activateRow(flat[index], alt, nil)
end

local OPEN = noctalia.pluginDir() .. "/../tankobon/open.sh"
local faceEnv = {
  render = function() render() end,
  go = function(route)
    if not noctalia.fileExists(OPEN) then
      Face.note("Tankobon's open.sh is missing (plugins/tankobon/open.sh)")
      render()
      return
    end
    noctalia.runAsync({ OPEN, route })
    close()
  end,
  openPath = function(path)
    noctalia.openPath(path)
    close()
  end,
  openUrl = function(url)
    noctalia.runAsync({ "xdg-open", url })
    close()
  end,
}

-- from: the text to go back to (the search the face was opened from; "" for `~`).
openFace = function(arg, from)
  faceOn = true
  faceFrom = from or ""
  seq += 1   -- answers still coming for the search are dropped
  answers = {}
  flat = {}
  text = ""
  inputGen += 1
  Face.start(arg or "", faceEnv)
  render()
end

closeFace = function()
  faceOn = false
  Face.stop()
  text = faceFrom
  inputGen += 1
  setSubmap()
  run()
end

-- Escape inside a nested state: one step back out.
local function back()
  if crashed then
    close()
  elseif confirm then
    confirm = nil
    render()
  elseif actionsOn then
    actionsOn = false
    render()
  elseif output then
    output = nil
    run()
  elseif lumen then
    lumenLeave()
  elseif timerOn then
    closeTimer()
  elseif gridOn then
    closeGrid()
  elseif argRow then
    leaveArg()
  elseif asking then
    leaveAsk()
  else
    close()
  end
end

-- Keys come from Hyprland's spotlight submaps (desk/binds.lua): a layer gets none of its own. "text" sets the search
-- as if it was typed and "submit" presses Enter (for scripted checks: `noctalia msg plugin yoake/spotlight:search all
-- text kit`).
local ipc = guarded("ipc", function(event, payload)
  if closing then return end
  if event == "close" then          -- Super, Super+Space: close from anywhere, the face included
    close()
    return
  end
  if event == "settings" then       -- Ctrl+,
    local r = flat[sel]
    openSettings(r and r.id ~= "" and lookupable(r) and keyOf(r) or nil)
    return
  end
  if event == "faceWith" then       -- open the face on a show: `… faceWith anime:-42` (or manga:7)
    local arg = payload ~= nil and tostring(payload) or ""
    if arg:match("^anime:%-?%d+$") or arg:match("^manga:%-?%d+$") then
      if faceOn then
        Face.start(arg, faceEnv)
        render()
      else
        openFace(arg, text)
      end
      setSubmap()
    end
    return
  end
  if faceOn and event ~= "text" then
    if event == "alt" then
      Face.enter(true)
    elseif not Face.key(event) then
      closeFace()
    end
    setSubmap()
    return
  end
  if timerOn and (event == "up" or event == "down" or event == "tab" or event == "alt" or event == "left"
                  or event == "right") then
    if event == "tab" or event == "left" or event == "right" then
      if event == "tab" then TimerSet.nextUnit() else TimerSet.move(event == "left" and -1 or 1) end
      if TimerSet.state().unit == TimerSet.NAME then inputGen += 1 end   -- the bar, made anew, takes the focus
    elseif event == "alt" then
      if TimerSet.submit() then close() end
      return
    else
      TimerSet.adjust(event == "up" and 1 or -1)
    end
    touched = os.clock()
    render()
    return
  end
  if gridOn and (event == "up" or event == "down" or event == "left" or event == "right" or event == "alt") then
    if event == "alt" then
      activateRow(gridApps[gridSel], true, nil)
      return
    end
    gridSel = Grid.step(gridSel, #gridApps, event)
    touched = os.clock()
    render()
    return
  end
  if event == "escape" or event == "backspace" then
    if event == "backspace" and not argRow and not asking and not gridOn then return end
    back()
  elseif event == "down" or event == "up" then
    local dir = event == "down" and 1 or -1
    local bare = P.onOpen == "down" and not argRow and parsed.source == nil and parsed.term == ""
    if actionsOn then
      actSel = Rank.step(actSel, #actList, dir)
    elseif bare and not homeShown then
      -- When opened → "On ↓": the bar opens clean, ↓ shows favourites and suggestions under it
      if dir < 0 then return end
      homeShown = true
      sel, picked = 1, false
    elseif bare and dir < 0 and sel == 1 then
      -- ↑ from the first row folds them away again
      homeShown = false
    else
      if #flat == 0 then return end
      sel = Rank.step(sel, #flat, dir)
      picked = true
      confirm = nil
    end
    touched = os.clock()
    render()
  elseif event == "alt" then
    if lumen or (parsed.source == "lumen" and parsed.term ~= "") then
      -- Ctrl+Enter: the chat (or the question) in Lumen's own window
      local bin = noctalia.expandPath(Lumen.BIN)
      if lumen and lumen.conv then
        noctalia.runAsync({ bin, "open", lumen.conv })
      elseif lumen and lumen.turns[1] then
        noctalia.runAsync({ bin, "open", "--ask", lumen.turns[#lumen.turns].question })
      else
        noctalia.runAsync({ bin, "open", "--ask", parsed.term })
      end
      close()
    elseif argRow then
      activateRow(argRow, true, text)
    else
      activate(sel, true)
    end
  elseif event == "actions" then   -- Ctrl+K
    local r = flat[sel]
    if actionsOn or output or argRow then
      actionsOn = false
    elseif r and r.id ~= "" then
      actList = buildActions(r)
      actSel = 1
      actionsOn = true
    end
    render()
  elseif event == "tab" then
    local r = flat[sel]
    if not argRow and r and r.takesArgs then
      argRow, argFrom = r, text
      text = ""
      inputGen += 1
      actionsOn = false
      render()
    end
  elseif event == "text" then
    inputGen += 1
    onChange(payload ~= nil and tostring(payload) or "")
  elseif event == "submit" then     -- Enter, for scripted checks (`… search all submit`)
    onSubmit(text)
  end
end)

function onIpc(event, payload)
  ipc(event, payload)
end

-- Every show starts a new runtime, so this runs on each open: the sources told, just the bar (or the home view),
-- unfolding out of the top bar or into the floating card. The search the last close left, if Settings → Keep last
-- search says to; a request from svc.luau (a hotkey for a command with an argument) goes straight to its field.
-- The keyboard first: Noctalia doesn't give a shown layer the manifest's keyboard = "exclusive", so without this the
-- search field shows a caret but every key goes to the focused window.
pcall(noctalia.layer.configure, "search", { keyboard = "exclusive" })
for _, s in SOURCES do
  if s.open then
    local ok, err = pcall(s.open)
    if not ok then answers[s.id] = { failRow(s, err) } end
  end
end
if P.onOpen ~= "bar" and P.favorites[1] then
  Apps.whenLoaded(function()
    if not closing and text == "" and not argRow and (P.onOpen == "home" or homeShown) then render() end
  end)
end
retarget(openP, 1, 200, "outCubic", noctalia.nowMs())
local start = guarded("open", function()
  local last = noctalia.state.get("lastSearch")
  local keep = P.keepSearch
  if type(last) == "table" and type(last.text) == "string" and keep ~= 0
     and (keep < 0 or noctalia.nowMs() - (last.at or 0) < keep * 1000) then
    text = last.text
  end
  if type(req.text) == "string" then text = req.text end
  inputGen += 1
  run()
  -- a hotkey (svc.luau) for a command that takes an argument (arg: straight into its field) or shows its output
  -- (run: run here), once its source knows it
  local want = type(req.arg) == "string" and req.arg or (type(req.run) == "string" and req.run or nil)
  if want then
    local src, id = want:match("^([^:]+):(.*)$")
    local s = src and BY_ID[src]
    local tries = 0
    local function enter()
      tries += 1
      local r = s and s.lookup and s.lookup(id)
      if closing then return end
      if not r then
        if tries < 10 then after(0.2, guarded("arg", enter)) end
        return
      end
      r.source, r.cmd = src, want
      if req.arg then
        argRow, argFrom = r, ""
        text = ""
        inputGen += 1
        render()
      else
        activateRow(r, false, nil)
      end
    end
    enter()
  end
end)
start()
