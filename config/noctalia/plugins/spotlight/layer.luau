--!nonstrict
-- Spotlight (yoake's launcher), drawn whole as a layer: a card that unfolds out of the top bar's bottom edge, the way
-- Noctalia's attached panels do, with the screen under the bar dimmed. Just the search bar when it opens; typing grows it into sections (Top Hit first) and the preview of the selected row.
-- A symbol first searches one thing: = @ > / ! ~ ? ,. ↑ ↓ pick a row, Enter runs it, Ctrl+Enter runs its other action,
-- Escape or a click outside closes. Each kind of result is a module next to this one (apps.luau, windows.luau, ...);
-- rank.luau turns their answers into sections.
-- Open: `noctalia msg plugin yoake/spotlight:svc all open` (svc.luau).
local Rank = require("./rank.luau")
local Face = require("./face.luau")
local TkP = require("./tkpanel.luau")
local Geom = require("./geom.luau")

-- Display order of the sections.
local SOURCES = {
  require("./shortcuts.luau"),
  require("./apps.luau"),
  require("./windows.luau"),
  require("./actions.luau"),
  require("./files.luau"),
  require("./web.luau"),
  require("./tankobon.luau"),
  require("./lumen.luau"),
  require("./calc.luau"),
}

local BY_ID, SYMBOLS = {}, {}
for _, s in SOURCES do
  BY_ID[s.id] = s
  if s.symbol then SYMBOLS[s.symbol] = s.id end
end

-- The look inside the card, from tsukiyo's Spotlight (Panel.qml, SearchBar.qml, ResultList.qml, ResultRow.qml,
-- DefaultPreview.qml) with its settings: textSize 0.94, dim 0.3. The card itself is the bar's: see paint.
local SCALE = 0.94
local function px(n) return math.floor(n * SCALE + 0.5) end
local FONT = "Adwaita Sans"   -- the old one's; Noctalia's own is sans-serif (Noto Sans)
local BAR_H = 56
local ROW_H = 44
local HEADER_H = 28
local LIST_W = 680
local PREVIEW_W = 380
local PREVIEW_MIN_H = 240
local BODY_MAX_H = 440
local LIST_MARGIN = 8   -- Noctalia's scroll pads its content 8 px top and bottom (tsukiyo's list had 6)
local RADIUS = 18       -- the card's bottom corners, and the flares where it meets the bar

local text = ""                              -- what's in the search field
local parsed = { source = nil, term = "" }
local answers = {}                           -- { [sourceId] = rows } for the current text
local seq = 0                                -- the current search; answers for older ones are dropped
local flat = {}                              -- the rows on screen, top to bottom
local sel = 1                                -- the selected row in flat
local picked = false                         -- true once ↑ ↓ or the pointer chose a row (until the search changes)
local inputGen = 0                           -- bumped when the text is set from outside: a new key shows it
-- When keys, IPC or typing last moved the selection or changed the rows. A pointer resting over the list gets a
-- hover event on every re-render, which would steal the selection back; hovers this soon after are ignored.
local touched = -1
local HOVER_QUIET = 0.4
local icons = {}                             -- "size:name" -> file path, or false when there's none

local render, run, activate, paint

-- Tankobon's face (face.luau): `~` typed into an empty search, or Ctrl+Enter on a Tankobon show, grows the card into
-- it; the bar is its search box. Back (Escape, Backspace on an empty bar, the arrow) leaves it for the text it was
-- opened from.
local faceOn = false
local faceFrom = ""
-- The Hyprland submap holding the keyboard (svc.luau entered "spotlight"); the face has its own (desk/binds.lua):
-- "spotlight-face" with nothing typed (←/→ the tabs, Backspace goes back), "spotlight-face-typing" while typing in
-- the list (←/→ and Backspace edit the text), "spotlight-face-show" while typing with the keys on the show.
-- Dispatches go one at a time (the next from the last one's callback), always to the latest wanted submap, so two
-- hyprctl calls can never land out of order. close() makes "reset" the last one; nothing changes it after that.
local submap = "spotlight"                   -- what Hyprland was last told (or is being told)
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

-- Motion: the card unfolds down out of the bar as Noctalia's attached panels do (200 ms OutCubic; folds back up in
-- 200 ms InOutQuad), its height growing from the bar's edge with the content fading in as it fills, and the dim coming
-- in with it. The card's width and height follow the results and the preview (180 ms OutQuart, as tsukiyo's
-- Spotlight). Each value is a tween run from onFrameTick, which is only asked for while one is moving: a resting
-- Spotlight costs no frames.
local function outCubic(t) return 1 - (1 - t) ^ 3 end
local function inOutQuad(t) return t < 0.5 and 2 * t * t or 1 - (-2 * t + 2) ^ 2 / 2 end
local function outQuart(t) return 1 - (1 - t) ^ 4 end

-- Noctalia's own animation settings ([shell.animation], Settings > Appearance): off makes every tween instant, the
-- speed divides the times.
local ANIMATE = noctalia.getSetting("shell.animation.enabled") ~= false
local SPEED = tonumber(noctalia.getSetting("shell.animation.speed")) or 1
if SPEED <= 0 then SPEED = 1 end

local function tween(v) return { from = v, to = v, t0 = 0, dur = 0, ease = outCubic } end
local function valueOf(a, now)
  if a.dur <= 0 or now >= a.t0 + a.dur then return a.to end
  return a.from + (a.to - a.from) * a.ease((now - a.t0) / a.dur)
end
local function moving(a, now) return a.dur > 0 and now < a.t0 + a.dur end
-- Run a to `to` from wherever it is now (so a new target mid-way turns smoothly).
local function retarget(a, to, ms, ease, now)
  if to == a.to and (moving(a, now) or valueOf(a, now) == to) then return end
  a.from = valueOf(a, now)
  a.to = to
  a.t0 = now
  a.dur = ANIMATE and ms / SPEED or 0
  a.ease = ease
end

local openP = tween(0)                       -- how far the card has unfolded (its height times p), the dim and the
                                             -- content's opacity
local cardW = tween(LIST_W)
local cardH = tween(BAR_H)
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

-- The keyboard is given back at once; the card folds back into the bar and the layer hides when that ends (paint). Should frame
-- ticks stop coming, a sleep a little longer than the animation (at least 0.4 s) hides it anyway; a hidden runtime's
-- callbacks never fire, so it can't hide a newer one. A new open while this runs is svc's hide + show: a new runtime.
local function close()
  if closing then return end
  closing = true
  wantMap("reset", true)
  local wait = string.format("%.2f", math.max(0.4, 0.2 / SPEED + 0.3))
  noctalia.runAsync({ "sleep", wait }, function() noctalia.layer.hide("search") end)
  retarget(openP, 0, 200, inOutQuad, noctalia.nowMs())
  paint()
end

-- This monitor's width in logical px (the layer's own units). noctalia.outputs() gives width and pixelWidth (both after
-- rotation: the portrait monitor here reads 1440 wide); pixelWidth / scaleFactor is logical whatever width turns out
-- to be, so that comes first. The layer's output not listed: the focused one (the layer opens there), then the first;
-- nothing at all: 1920.
local function screenWidth()
  local outs = noctalia.outputs() or {}
  local function find(name)
    if name == nil or name == "" then return nil end
    for _, o in outs do
      if o.name == name or o.connector == name then return o end
    end
    return nil
  end
  local focused = noctalia.focusedOutputName and noctalia.focusedOutputName() or nil
  local out = find(layer.outputName()) or find(focused) or outs[1]
  if out == nil then return 1920 end
  local w = (out.pixelWidth and out.scaleFactor and out.scaleFactor > 0) and out.pixelWidth / out.scaleFactor
            or out.width
  if w == nil or w <= 0 then return 1920 end
  return math.floor(w + 0.5)
end
-- Once: a layer runtime lives on one output, from show to hide.
local SCREEN_W = screenWidth()
local BAR_EDGE = Geom.barBottom(noctalia.getSetting)   -- the card hangs from here (geom.luau)
-- The card is the bar's glass: its surface colour at the bar's opacity, blurred by the same compositor blur, so the two
-- read as one piece. Not below 0.33: desk/rules.lua's blur skips pixels at 0.32 alpha or less (to keep the dim sharp).
local GLASS = string.format("surface/%.2f",
  math.max(0.33, math.min(1, tonumber(noctalia.getSetting("bar.default.background_opacity")) or 0.45)))

local function failRow(s, err)
  return { id = "", title = s.section .. " couldn't answer", subtitle = tostring(err), glyph = "alert-triangle" }
end

-- One result (ResultRow.qml): the icon (or a glyph) and the title; the dim subtitle only on the selected row.
local function row(r, index)
  local selected = index == sel
  local hint = r.id == ""
  local fg = selected and "on_primary" or (hint and "on_surface_variant" or "on_surface")
  local path = iconPath(r.icon)
  -- the subtitle shows on the selected row only, and only then does the title make room for it (160 px, as tsukiyo)
  local showSub = selected and r.subtitle ~= nil and r.subtitle ~= ""
  local listW = LIST_W - 16
  local labels = {
    ui.label({ text = r.title or "", fontSize = px(15), fontFamily = FONT, color = fg, maxLines = 1,
               maxWidth = listW - 64 - (showSub and 160 or 0) }),
  }
  if showSub then
    table.insert(labels, ui.label({ text = r.subtitle, fontSize = px(12), fontFamily = FONT, color = fg, opacity = 0.6,
                                  maxLines = 1, flexGrow = 1 }))
  end
  return ui.row({
    key = "row:" .. index, height = ROW_H, radius = 10, paddingH = 12, gap = 12, align = "center",
    fill = selected and "primary/0.9" or nil,
    onClick = function() activate(index, false) end,
    onHover = function(hovered)
      if hovered ~= false and not closing and sel ~= index and os.clock() - touched > HOVER_QUIET then
        sel = index
        picked = true
        render()
      end
    end,
  }, {
    path and ui.image({ path = path, width = 28, height = 28, fit = "contain" })
      or ui.row({ width = 28, height = 28, align = "center", justify = "center" },
                { ui.glyph({ name = r.glyph or "file", size = px(20), color = fg }) }),
    ui.row({ gap = 10, align = "center", flexGrow = 1 }, labels),
  })
end

-- A section's header (ResultList.qml): uppercase, small and dim, at the foot of its 28 px.
local function header(title)
  return ui.column({ height = HEADER_H, justify = "end", align = "start", paddingH = 22 - 8 }, {
    ui.label({ text = string.upper(title or ""), fontSize = px(11), fontFamily = FONT, fontWeight = "semibold",
               color = "on_surface_variant", opacity = 0.7, maxLines = 1 }),
    ui.box({ height = 5 }),
  })
end

-- The selected row, big (DefaultPreview.qml): its icon at 96 px and its title under it.
-- ---- Tankobon's preview (yomichi's plugins/tankobon/Preview.qml) ----
-- A library show: cover, names, progress, what's next, the MyAnimeList score and status, the airing countdown, genres
-- and the synopsis (from `tankobon-query detail`, fetched once per show). A MyAnimeList result: its picture (downloaded
-- once to the plugin's data folder), type, year and score.
local TK_BIN = noctalia.getenv("TANKOBON_QUERY") or noctalia.expandPath("~/.local/bin/tankobon-query")
local tkDetails = {}                         -- "kind:id" -> the detail item, { error }, or false while it's asked for
local malPics = {}                           -- malId -> local path, or false while it downloads

-- The fetch waits 90 ms (as yomichi's Preview did) so moving through the rows doesn't ask for every show passed.
local detailWait = nil                       -- the show whose fetch is waiting
local function tkDetail(r)
  local dk = r.kind == "anime" and "anime" or "series"
  local k = dk .. ":" .. TkP.num(r.itemId)
  if tkDetails[k] == nil and detailWait ~= k then
    detailWait = k
    noctalia.runAsync({ "sleep", "0.09" }, function()
      if detailWait ~= k or tkDetails[k] ~= nil then return end
      detailWait = nil
      local cur = flat[sel]
      if not cur or cur.itemId == nil or (cur.kind == "anime" and "anime" or "series") .. ":" .. TkP.num(cur.itemId) ~= k then
        render()   -- moved on: the row now shown asks for its own
        return
      end
      tkDetails[k] = false
      noctalia.runAsync({ TK_BIN, "detail", dk, TkP.num(r.itemId) }, function(result)
        local ok, v = pcall(noctalia.json.decode, result and result.stdout or "")
        local res = TkP.parse(ok and v or nil)
        tkDetails[k] = res.error and { error = res.error } or (res.item or {})
        render()
      end)
    end)
  end
  return tkDetails[k] or nil
end

local function malPicture(r)
  local pic = r.picture or ""
  if pic:sub(1, 1) == "/" then return pic end
  if not pic:match("^https?://") or r.malId == nil then return nil end
  local id = TkP.num(r.malId)
  if malPics[id] == nil then
    local dir = (noctalia.pluginDataDir() or "/tmp") .. "/mal"
    local dest = dir .. "/" .. id .. (pic:match("%.%a+$") or ".jpg")
    if noctalia.fileExists(dest) then
      malPics[id] = dest
    else
      -- into a .part first, renamed when whole; a failed download is forgotten so the next query tries again
      malPics[id] = false
      noctalia.mkdirAll(dir)
      local part = dest .. ".part"
      noctalia.download(pic, part, function(ok)
        if not ok then
          malPics[id] = nil
          return
        end
        noctalia.runAsync({ "mv", "-f", part, dest }, function(result)
          if result and result.exitCode ~= nil and result.exitCode ~= 0 then
            malPics[id] = nil
            return
          end
          malPics[id] = dest
          render()
        end)
      end)
    end
  end
  return malPics[id] or nil
end

local function tankobonPreview(r)
  local info
  if r.itemId ~= nil then
    local d = tkDetail(r)
    if d and not d.error then info = d end
  end
  local art = (info and type(info.coverLarge) == "string" and info.coverLarge ~= "" and info.coverLarge)
    or (r.icon and r.icon:sub(1, 1) == "/" and noctalia.fileExists(r.icon) and r.icon)
    or (r.malId ~= nil and malPicture(r)) or nil
  local w = PREVIEW_W - 40
  local function line(t, size, color, extra)
    local p = { text = t, fontSize = size, fontFamily = FONT, color = color, maxWidth = w, textAlign = "center", maxLines = 4 }
    for k, v in (extra or {}) do p[k] = v end
    return ui.label(p)
  end
  local kids = {
    ui.box({ height = 19 - 10 }),
    art and ui.image({ path = art, width = math.min(w, 180), height = 260, fit = "contain" })
      or ui.glyph({ name = r.glyph or "device-tv", size = 64, color = "on_surface_variant" }),
    line(info and info.title or r.title or "", 18, "on_surface", { fontWeight = "semibold" }),
  }
  local alt = info and info.subtitle or r.alt
  if alt and alt ~= "" then table.insert(kids, line(alt, 13, "on_surface_variant")) end
  local lines = {}
  if info then
    local p = info.progress
    if type(p) == "table" and p.total and p.total ~= 0 then
      table.insert(lines, (r.kind == "anime" and "Watched " or "Read ") .. TkP.num(p.done or 0) .. " / " .. TkP.num(p.total))
    end
    if type(info.next) == "table" and info.next.label then table.insert(lines, "Next: " .. info.next.label) end
    local mal = {}
    if type(info.score) == "number" then table.insert(mal, string.format("MAL ★ %.2f", info.score)) end
    if info.myStatus and info.myStatus ~= "" then table.insert(mal, (tostring(info.myStatus):gsub("_", " "))) end
    if type(info.myScore) == "number" and info.myScore > 0 then table.insert(mal, "your score " .. TkP.num(info.myScore)) end
    if #mal > 0 then table.insert(lines, table.concat(mal, " · ")) end
    if type(info.airing) == "table" and info.airing.at then
      table.insert(lines, (info.airing.episode and ("E" .. TkP.num(info.airing.episode)) or "Next episode") .. " airs "
                          .. TkP.untilText(info.airing.at, os.time()))
    end
    if info.onServer then table.insert(lines, "On server") end
    if type(info.genres) == "table" and #info.genres > 0 then
      local g = {}
      for k = 1, math.min(5, #info.genres) do g[k] = info.genres[k] end
      table.insert(lines, table.concat(g, ", "))
    end
  elseif r.subtitle and r.subtitle ~= "" then
    table.insert(lines, r.subtitle)
  end
  for _, l in lines do table.insert(kids, line(l, 13, "on_surface")) end
  if info and type(info.synopsis) == "string" and info.synopsis ~= "" then
    table.insert(kids, ui.label({ text = info.synopsis, fontSize = 12, fontFamily = FONT, color = "on_surface_variant",
                                  maxWidth = w, maxLines = 6 }))
  end
  return ui.row({ width = PREVIEW_W, align = "stretch" }, {
    ui.box({ width = 1, fill = "outline/0.25" }),
    -- Preview.qml's Flickable, as a clipped column (a ui.scroll would show its bar, the original none): the cover 19 px
    -- down, as on the old one
    ui.column({ key = "tk-preview", flexGrow = 1, paddingH = 20, gap = 10, align = "center", clip = true }, kids),
  })
end

local function preview(r)
  if r.source == "tankobon" and (r.itemId ~= nil or r.malId ~= nil) then return tankobonPreview(r) end
  local path = iconPath(r.icon, 192)
  return ui.row({ width = PREVIEW_W, align = "stretch" }, {
    ui.box({ width = 1, fill = "outline/0.25" }),
    ui.column({ flexGrow = 1, padding = 20, gap = 12, align = "center", justify = "center" }, {
      path and ui.image({ path = path, width = 96, height = 96, fit = "contain" })
        or ui.glyph({ name = r.glyph or "file", size = 64, color = "on_surface_variant" }),
      ui.label({ text = r.title or "", fontSize = 20, fontFamily = FONT, fontWeight = "semibold", color = "on_surface",
                 maxLines = 2, maxWidth = PREVIEW_W - 40, textAlign = "center" }),
    }),
  })
end

local function setSubmap()
  if closing then return end
  local want = "spotlight"
  if faceOn then
    want = text == "" and "spotlight-face" or (Face.arrowsOurs() and "spotlight-face-show" or "spotlight-face-typing")
  end
  wantMap(want)
end

local openFace, closeFace

local function onChange(newText)
  if closing then return end
  local previous = text
  text = newText or ""
  if faceOn then
    Face.setText(text)
    setSubmap()
    return
  end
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
  activate(sel, false)
end

local function faceBack()
  if faceOn then closeFace() end
end

local function renderFace()
  content = {
    ui.row({ key = "bar", height = BAR_H, gap = 0, align = "center", paddingH = 18 }, {
      ui.row({ onClick = faceBack, align = "center" }, {
        ui.glyph({ name = "arrow-left", size = px(22), color = "on_surface_variant" }),
      }),
      ui.input({ key = "search:" .. inputGen, value = text, placeholder = Face.HINT, fontSize = px(22),
                 frameVisible = false, focus = true, flexGrow = 1, translateX = -4, onChange = onChange, onSubmit = onSubmit }),
    }),
    ui.box({ height = 1, fill = "outline/0.25" }),
    Face.view(),
  }
  local now = noctalia.nowMs()
  retarget(cardW, Face.W, 180, outQuart, now)
  retarget(cardH, BAR_H + 1 + Face.H, 180, outQuart, now)
  paint()
  setSubmap()
end

render = function()
  if closing then return end   -- answers arriving during the close don't regrow the card
  if faceOn then
    renderFace()
    return
  end
  local sections = Rank.merge(answers, SOURCES, parsed.source)
  flat = Rank.flatten(sections)
  if not picked then
    -- start on the first row Enter may run without a second look: never a session action (noTop) that only
    -- leads because nothing else matched. If every row is one, the first is still selected.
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
  if src and parsed.term == "" and not src.emptyLists then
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
  local showPreview = selected ~= nil and selected.id ~= ""
  local targetH = BAR_H
  local cardList = {
    -- 18 / 0 / -4 put the glyph and the text where tsukiyo's were (20 px in, text 14 px after the glyph): Noctalia's
    -- input has its own inner padding.
    ui.row({ key = "bar", height = BAR_H, gap = 0, align = "center", paddingH = 18 }, {
      ui.glyph({ name = "search", size = px(22), color = "on_surface_variant" }),
      ui.input({ key = "search:" .. inputGen, value = text, placeholder = "Spotlight Search", fontSize = px(22),
                 frameVisible = false, focus = true, flexGrow = 1, translateX = -4, onChange = onChange, onSubmit = onSubmit }),
    }),
  }
  if #body > 0 then
    local bodyH = math.min(math.max(rowsH, showPreview and PREVIEW_MIN_H or 0), BODY_MAX_H)
    table.insert(cardList, ui.box({ height = 1, fill = "outline/0.25" }))
    -- paddingH 4: the scroll adds 4 of its own, so rows sit 8 px in (and headers 22) as on tsukiyo; LIST_MARGIN is
    -- its own top and bottom padding
    local list = ui.scroll({ key = "results", paddingH = 4, paddingV = 0, gap = 0, flexGrow = 1,
                             revealKey = #flat > 0 and ("row:" .. sel) or "" }, body)
    table.insert(cardList, ui.row({ key = "body", height = bodyH, align = "stretch" },
                                  showPreview and { list, preview(selected) } or { list }))
    targetH += 1 + bodyH
  end
  content = cardList
  local now = noctalia.nowMs()
  retarget(cardW, showPreview and LIST_W + PREVIEW_W or LIST_W, 180, outQuart, now)
  retarget(cardH, targetH, 180, outQuart, now)
  paint()
end

-- Draws the card at the tweens' current values: only the outer frame changes from frame to frame.
-- The layer covers the monitor (over the bar), so it draws the dim itself, around the card and only under the bar's
-- edge: dim | flare | card | flare | dim, with nothing under the card's glass but the screen (dim under it would make it
-- darker than the bar). The card's top corners are square where it meets the bar and its bottom ones round; the flares
-- beside its top corners curve it into the bar (Noctalia's concave corners). geom.luau cuts both kinds of corner out
-- of plain rounded boxes, since a plugin box only has one radius. No outline: the bar has none (border_width 0), and one would
-- draw a line across the join.
paint = function()
  local now = noctalia.nowMs()
  local p = valueOf(openP, now)
  local w = math.floor(valueOf(cardW, now) + 0.5)
  local fullH = math.floor(valueOf(cardH, now) + 0.5)
  local h = math.floor(fullH * p + 0.5)   -- unfolded so far
  local rf = Geom.flareRadius(h, RADIUS)
  -- the dim: 0x4d (0.30). desk/rules.lua's ignore_alpha (0.32) must stay just above it, or the whole screen blurs
  local dim = string.format("#000000%02x", math.floor(0x4d * p + 0.5))
  local cols = Geom.columns(SCREEN_W, w, RADIUS)
  -- a corner cut (geom.luau): `inside` in the quarter circle, `outside` around it; the row lets the circle be wider
  -- than the square (a column would squeeze its child to its own width)
  local function cut(r, g, inside, outside)
    return ui.column({ width = r, height = r, clip = true, onClick = function() end }, {
      ui.row({ height = g.size }, {
        ui.column({ width = g.size, height = g.size, radius = g.radius, fill = inside, border = outside,
                    borderWidth = g.border, translateX = g.x, translateY = g.y }, {}),
      }),
    })
  end
  local function flare(side)
    local kids = {}
    if rf > 0 then
      local top = { cut(rf, Geom.flare(rf, side), dim, GLASS) }
      if rf < RADIUS then
        table.insert(top, side == "left" and 1 or 2, ui.box({ width = RADIUS - rf, height = rf, fill = dim }))
      end
      table.insert(kids, ui.row({ height = rf }, top))
    end
    table.insert(kids, ui.box({ flexGrow = 1, fill = dim }))
    return ui.column({ width = RADIUS, height = h, align = "stretch" }, kids)
  end
  -- the card: glass with square top corners (the bar's edge) and round bottom ones, cut the same way so the dim fills
  -- in behind them; the content goes over it at its full height while the card unfolds (clipped, not squeezed)
  local glass = {}
  if h > rf then table.insert(glass, ui.box({ height = h - rf, fill = GLASS })) end
  if rf > 0 then
    table.insert(glass, ui.row({ height = rf, align = "stretch" }, {
      cut(rf, Geom.bottomCorner(rf, "left"), GLASS, dim),
      ui.box({ flexGrow = 1, fill = GLASS }),
      cut(rf, Geom.bottomCorner(rf, "right"), GLASS, dim),
    }))
  end
  local card = ui.column({ key = "card", width = w, height = h, clip = true, align = "stretch",
                           onClick = function() end }, {
    ui.column({ height = h, align = "stretch" }, glass),
    ui.column({ height = fullH, align = "stretch", opacity = p, translateY = -h }, content),
  })
  layer.render(ui.column({ flexGrow = 1, align = "stretch", onClick = close }, {
    ui.box({ height = BAR_EDGE }),   -- the bar: not dimmed
    ui.row({ flexGrow = 1, align = "stretch" }, {
      ui.box({ width = cols.left, fill = dim }),
      ui.column({ width = cols.mid, align = "stretch" }, {
        ui.row({ height = h, align = "stretch" }, { flare("left"), card, flare("right") }),
        ui.box({ flexGrow = 1, fill = dim }),
      }),
      ui.box({ flexGrow = 1, fill = dim }),
    }),
  }))
  if closing and not moving(openP, now) then
    noctalia.layer.hide("search")
    return
  end
  local anyMoving = moving(openP, now) or moving(cardW, now) or moving(cardH, now)
  if anyMoving ~= ticking then
    ticking = anyMoving
    layer.setNeedsFrameTick(anyMoving)
  end
end

function onFrameTick(_deltaMs)
  paint()
end

run = function()
  touched = os.clock()
  seq += 1
  local mine = seq
  answers = {}
  sel = 1
  picked = false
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
    local function done(rows)
      if mine ~= seq then return end
      rows = rows or {}
      for _, r in rows do r.source = s.id end
      answers[s.id] = rows
      touched = os.clock()
      render()
    end
    -- pcall only covers the part of query that runs right now. A source wraps its runAsync callbacks in guard(fn):
    -- an error in one becomes this source's "couldn't answer" row (if the search is still the current one).
    local function guard(fn)
      return function(...)
        local ok, e = pcall(fn, ...)
        if not ok and mine == seq then
          answers[s.id] = { failRow(s, e) }
          render()
        end
      end
    end
    local ok, err = pcall(s.query, parsed.term, done, parsed.source ~= nil, guard)
    if not ok then answers[s.id] = { failRow(s, err) } end
  end
  render()
end

activate = function(index, alt)
  if closing then return end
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
  -- a source may answer { face = arg }: Tankobon's face on that show (Ctrl+Enter on a show) instead of closing
  if type(err) == "table" and err.face ~= nil then
    openFace(err.face, text)
    return
  end
  close()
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

-- Keys come from Hyprland's "spotlight" submap (desk/binds.lua): a layer gets none of its own. "text" sets the
-- search as if it was typed (for scripted checks: `noctalia msg plugin yoake/spotlight:search all text kit`).
function onIpc(event, payload)
  if closing then return end
  if event == "close" then          -- Super, Super+Space: close from anywhere, the face included
    close()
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
  if event == "down" or event == "up" then
    if #flat == 0 then return end
    sel = Rank.step(sel, #flat, event == "down" and 1 or -1)
    picked = true
    touched = os.clock()
    render()
  elseif event == "alt" then
    activate(sel, true)
  elseif event == "escape" then
    close()
  elseif event == "text" then
    inputGen += 1
    onChange(payload ~= nil and tostring(payload) or "")
  end
end

-- Every show starts a new runtime, so this runs on each open: an empty search, the sources told, just the bar,
-- unfolding out of the top bar.
-- The keyboard first: Noctalia doesn't give a shown layer the manifest's keyboard = "exclusive", so without this the
-- search field shows a caret but every key goes to the focused window.
pcall(noctalia.layer.configure, "search", { keyboard = "exclusive" })
for _, s in SOURCES do
  if s.open then
    local ok, err = pcall(s.open)
    if not ok then answers[s.id] = { failRow(s, err) } end
  end
end
retarget(openP, 1, 200, outCubic, noctalia.nowMs())
render()
