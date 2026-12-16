--!nonstrict
-- Tankobon's face: Spotlight's card grown into yomichi's Tankobon panel (plugins/tankobon/Face.qml, copied 1:1 as far
-- as Noctalia's ui.* allows). Your library on the left (Continue · Anime · Manga · Folders · Calendar, Folders holding
-- Tankobon's library folders, or search results while you type in the bar), the selected show on the right: its hero
-- art, facts and actions, then a seasons bar over episode thumbnails (anime) or Tankobon's volume layout with read
-- volumes folded away (manga). Everything is read through `tankobon-query`; everything that acts opens a
-- `tankobon://` link (Get… opens Tankobon's Get sheet: nothing downloads from here). Logic: tkpanel.luau.
-- layer.luau hosts it: the bar is its search box, and keys come from Hyprland's spotlight-face submaps (desk/binds.lua).
local P = require("./tkpanel.luau")

local M = {}
local Col, Row   -- ui.column / ui.row with one-sided paddings (below)

M.W = 1100
M.H = 640
M.HINT = "Search Tankobon, or filter: tv, movie, completed, airing…"

-- The look: Face.qml's sizes, with its fonts at the old Spotlight's text scale (0.94).
local K = 0.94
local function px(n) return math.floor(n * K + 0.5) end
local FONT = "Adwaita Sans"
local LEFT_W = 380
local RIGHT_W = M.W - LEFT_W - 1
local HERO_H = 226
-- Noctalia's ui.scroll pads its content by itself (4 px left and right, 8 top and bottom) and keeps room for its bar on
-- the right: the margins around each scroll are Face.qml's minus these, so the rows land where the ListViews put them.
local SCROLL_H = 4
local SCROLL_V = 8
local GREEN = noctalia.isDarkMode() and "#46c86e" or "#1e8a45"   -- Tankobon's done tick, darker on a light scheme

local BIN = noctalia.getenv("TANKOBON_QUERY") or noctalia.expandPath("~/.local/bin/tankobon-query")

-- ---- state (Face.qml's properties) ----
local env                      -- { render, go(route), openPath(path), openUrl(url) } from layer.luau
local S                        -- everything below, fresh on every open

local function fresh()
  return {
    tab = "continue",
    tabAnswers = {},            -- tab -> its parsed answers
    folderOf = {},              -- tab -> the open library folder's id
    libItems = nil,             -- anime + manga library items, for the filter words
    query = "",
    searchRes = nil,
    malRes = nil,
    malKind = "anime",
    rows = {},                  -- the list now shown
    li = 0,                     -- its selected row
    col = "list",               -- "list" or "show": where the keys go
    show = nil,                 -- { kind, id, detailKind, title, alt, cover }
    details = {},               -- "dk:id" -> detail item
    contentsOf = {},            -- "dk:id" -> contents answer
    seasonOf = {},              -- "dk:id" -> the picked season
    unfoldedOf = {},            -- "dk:id" -> read volumes unfolded
    ti = 0,                     -- the selected episode or chapter cell
    chose = false,              -- you picked a row since the last keystroke: rebuilds keep it
    argShow = false,            -- opened on a show (arg): the list doesn't replace it until you move
    hover = nil,                -- the key under the pointer
    jobs = {},                  -- job name -> the key it last asked for (older answers are dropped)
    seq = 0,
    lastClick = nil,            -- { key, at }: two clicks on one thing in 0.4 s = a double-click
    thumbShown = {},            -- episode frame path -> true once it's on screen (yoake's Noctalia: image onLoad)
  }
end

-- ---- derived (Face.qml's readonly properties) ----
local function showKey() return S.show and (S.show.detailKind .. ":" .. P.num(S.show.id)) or "" end
local function isAnime() return S.show ~= nil and S.show.kind == "anime" end
local function detail() local k = showKey(); return k ~= "" and S.details[k] or nil end
local function contents() local k = showKey(); return k ~= "" and S.contentsOf[k] or nil end
local function seasons() local c = contents(); return (isAnime() and c) and P.seasonTabs(c) or {} end
local function season()
  local k = showKey()
  if k == "" then return "" end
  local c = contents()
  return S.seasonOf[k] or (c and P.defaultSeason(c) or "")
end
local function eps() local c = contents(); return (isAnime() and c) and P.episodeRows(c, season()) or {} end
local function layout()
  local c = contents()
  if not isAnime() and c then return P.mangaLayout(c, not not S.unfoldedOf[showKey()]) end
  return { blocks = {}, cells = {} }
end
local function bodyCount() return isAnime() and #eps() or #layout().cells end
local function chips()
  if not S.show then return {} end
  local d = detail()
  return P.actions(S.show, (d and not d.error) and d or {})
end
local function filtering() return P.filtering(S.query) end
local function inFolder() return S.query == "" and S.folderOf[S.tab] ~= nil end

-- ---- talking to tankobon-query ----

local function decode(stdout)
  local ok, v = pcall(noctalia.json.decode, stdout or "")
  return P.parse(ok and v or nil)
end

-- Runs argv for job `name` under `key`; cb(parsed) runs only if no newer request for that job came since.
local function job(name, key, argv, cb)
  S.seq += 1
  local token = S.seq
  local mine = S
  S.jobs[name] = token
  noctalia.runAsync(argv, function(result)
    if S ~= mine or S.jobs[name] ~= token then return end
    cb(key, decode(result and result.stdout))
  end)
end

-- Several calls at once: their answers in order, once all are in.
local function jobs(name, key, calls, cb)
  S.seq += 1
  local token = S.seq
  local mine = S
  S.jobs[name] = token
  local out, left = {}, #calls
  if left == 0 then cb(key, out); return end
  for i, argv in calls do
    noctalia.runAsync(argv, function(result)
      if S ~= mine or S.jobs[name] ~= token then return end
      out[i] = decode(result and result.stdout)
      left -= 1
      if left == 0 then cb(key, out) end
    end)
  end
end

-- After `secs`, unless asked again for the same name.
local function later(name, secs, fn)
  S.seq += 1
  local token = S.seq
  local mine = S
  S.jobs[name] = token
  local function run()
    if S == mine and S.jobs[name] == token then fn() end
  end
  -- yoake's Noctalia has timers (noctalia.ext); a stock one gets a sleep process
  if noctalia.ext then noctalia.ext.after(secs * 1000, run) else noctalia.runAsync({ "sleep", tostring(secs) }, run) end
end

local function now() return os.time() end
local function rowsFor(t) return P.listRows(t, S.tabAnswers[t] or {}, now(), S.folderOf[t]) end

local pick, loadShow, rebuildSearch

-- Show `r` as the list, keeping the selection on `keepKey` when it's still there.
local function setRows(r, keepKey)
  S.rows = r
  local k = 0
  if keepKey and keepKey ~= "" then
    for i, x in r do
      if x.key == keepKey then k = i; break end
    end
  end
  S.li = k > 0 and k or P.step(r, 0, 1)
  if S.li > 0 and not S.argShow then pick(r[S.li]) end
end

local function loadTab(t)
  if t ~= S.tab then
    S.col = "list"
    S.argShow = false
  end
  S.tab = t
  if S.query ~= "" then return end
  setRows(rowsFor(t), "")
  jobs("list", t, P.tabCalls(BIN, t), function(tab, answers)
    S.tabAnswers[tab] = answers
    if tab ~= S.tab or S.query ~= "" then env.render(); return end
    local keep = S.li > 0 and S.rows[S.li] and S.rows[S.li].key or ""
    setRows(rowsFor(tab), keep)
    env.render()
  end)
end

local function openFolder(id)
  S.folderOf[S.tab] = id
  setRows(rowsFor(S.tab), "")
end

local function closeFolder()
  local id = S.folderOf[S.tab]
  S.folderOf[S.tab] = nil
  setRows(rowsFor(S.tab), "folder:" .. P.num(id))
end

pick = function(r)
  if not r or not r.selectable then return end
  local s = r.show or ((r.kind ~= nil and r.id ~= nil) and r or nil)
  if not s then return end
  if S.show and S.show.kind == s.kind and S.show.id == s.id then return end
  S.show = { kind = s.kind, id = s.id, detailKind = P.detailKind(s.kind), title = r.title or "", alt = r.alt or "",
             cover = r.cover or "" }
  S.ti = 0
  if S.col == "show" then S.col = "list" end
  later("showWait", 0.09, loadShow)
end

loadShow = function()
  if not S.show then return end
  local key = showKey()
  local dk, id = S.show.detailKind, P.num(S.show.id)
  if S.details[key] == nil then
    job("detail", key, { BIN, "detail", dk, id }, function(k, r)
      S.details[k] = r.error and { error = r.error } or (r.item or {})
      env.render()
    end)
  end
  if S.contentsOf[key] == nil then
    job("contents", key, { BIN, "contents", dk, id }, function(k, r)
      S.contentsOf[k] = r
      env.render()
    end)
  end
end

-- ---- the bar ----

local function askMal()
  later("malWait", 0.3, function()
    local q = P.mode(S.query, true)
    if S.query == "" or q.mode == "commands" or filtering() then return end
    local want = q.mode == "mal" and q.text ~= "" or (q.mode ~= "mal" and P.wantsMal(S.query, S.searchRes))
    if not want then return end
    job("mal", S.query, { BIN, "mal", S.malKind, q.mode == "mal" and q.text or S.query, "--limit", "6" }, function(k, r)
      if k ~= S.query then return end
      S.malRes = r
      rebuildSearch()
      env.render()
    end)
  end)
end

rebuildSearch = function()
  if S.query == "" then return end
  local keep = (S.chose and S.li > 0 and S.rows[S.li]) and S.rows[S.li].key or ""
  if filtering() then
    setRows(S.libItems and P.filteredList(S.libItems, P.keywords(S.query)) or {}, keep)
    return
  end
  local q = P.mode(S.query, true)
  -- the first letter: wait for the library's answer instead of showing Commands alone, which then get pushed down
  if not S.searchRes and q.mode ~= "mal" and q.mode ~= "commands" then return end
  local text = (q.mode == "commands" or q.mode == "mal") and (q.text ~= "" and q.text or S.query) or S.query
  setRows(P.searchList(text, S.searchRes, S.malRes, S.malKind), keep)
end

-- Every edit of the bar's text.
function M.setText(text)
  S.query = P.trim(text)
  S.chose = false
  if S.query ~= "" then S.argShow = false end
  S.malRes = nil
  S.jobs.malWait = nil
  if S.query == "" then
    S.searchRes = nil
    loadTab(S.tab)
    env.render()
    return
  end
  if filtering() then
    if not S.libItems then
      jobs("all", "all", { { BIN, "library", "anime", "--sort", "activity", "--limit", "1000" },
                           { BIN, "library", "manga", "--sort", "activity", "--limit", "1000" } }, function(_, answers)
        S.libItems = {}
        for _, a in answers do
          if a and not a.error and type(a.items) == "table" then
            for _, it in a.items do table.insert(S.libItems, it) end
          end
        end
        rebuildSearch()
        env.render()
      end)
    end
    rebuildSearch()
    env.render()
    return
  end
  local q = P.mode(S.query, true)
  S.malKind = q.mode == "mal" and q.kind or "anime"
  local words = (q.mode == "mal" or q.mode == "commands") and q.text or S.query
  if q.mode == "mal" or q.mode == "commands" then S.searchRes = { v = 1, items = {} } end
  if words ~= "" and q.mode ~= "mal" and q.mode ~= "commands" then
    job("search", S.query, { BIN, "search", S.query, "--limit", "12" }, function(k, r)
      if k ~= S.query then return end
      S.searchRes = r
      rebuildSearch()
      askMal()
      env.render()
    end)
  end
  askMal()
  rebuildSearch()
  env.render()
end

-- ---- keys ----

local function bodyStart() return isAnime() and P.episodeStart(eps()) or P.gridStart(layout()) end

local function toShow()
  local n = bodyCount()
  if n == 0 then return false end
  S.col = "show"
  if S.ti < 1 or S.ti > n then S.ti = bodyStart() end
  return true
end

local function switchCol()
  if S.col == "list" then toShow() else S.col = "list" end
end

local function move(d)
  S.argShow = false
  if S.col == "list" then
    S.chose = true
    local j = P.step(S.rows, S.li, d)
    if j > 0 then
      S.li = j
      pick(S.rows[j])
    end
    return
  end
  if isAnime() then
    S.ti = math.max(1, math.min(#eps(), S.ti + d))
  else
    S.ti = P.gridMove(layout(), S.ti, d > 0 and "down" or "up")
  end
end

local function setSeason(key)
  local k = showKey()
  if k == "" or key == season() then return end
  S.seasonOf[k] = key
  S.ti = P.episodeStart(P.episodeRows(contents(), key))
end

local function stepSeason(d)
  local ss, cur, i = seasons(), season(), 0
  for j, s in ss do
    if s.key == cur then i = j end
  end
  local j = i + d
  if j < 1 or j > #ss then return false end
  setSeason(ss[j].key)
  return true
end

-- ←/→ in the list switch the tabs (wrapping); while typing they never get here (the bar's cursor has them).
local function stepTab(d)
  if S.query ~= "" then return end
  local n = #P.TABS
  loadTab(P.TABS[(P.tabIndex(S.tab) - 1 + d + n) % n + 1].id)
end

local function arrowRight()
  if S.col == "list" then stepTab(1); return end
  if isAnime() then stepSeason(1) else S.ti = P.gridMove(layout(), S.ti, "right") end
end

local function arrowLeft()
  if S.col == "list" then stepTab(-1); return end
  if isAnime() then
    if not stepSeason(-1) then S.col = "list" end
    return
  end
  local j = P.gridMove(layout(), S.ti, "left")
  if j < 1 then S.col = "list" else S.ti = j end
end

local function unfold()
  S.unfoldedOf[showKey()] = true
  S.ti = 1
end

local function go(route) env.go(route) end

local function doChip(a)
  if a.route then go(a.route)
  elseif a.path then env.openPath(a.path)
  elseif a.url then env.openUrl(a.url) end
end

local function chip(id)
  for _, a in chips() do
    if a.id == id then
      doChip(a)
      return true
    end
  end
  return false
end

function M.enter(ctrl)
  if S.col == "show" then
    if ctrl and S.show then go(P.pageRoute(S.show)); return end
    if isAnime() then
      local e = eps()[S.ti]
      if e and e.route ~= "" then go(e.route) end
      return
    end
    local cell = layout().cells[S.ti]
    if not cell then return end
    if cell.folded then unfold(); env.render()
    elseif cell.route ~= "" then go(cell.route) end
    return
  end
  local r = S.rows[S.li]
  if not r or not r.selectable then return end
  if r.folder then
    openFolder(r.folder.id)
    env.render()
    return
  end
  if r.url and ctrl then env.openUrl(r.url); return end
  if r.route and r.route ~= "" and not (r.kind ~= nil and r.id ~= nil) then go(r.route); return end
  -- as yomichi's: Ctrl opens the row's page (a show without its kind opens as a series)
  if ctrl and r.id ~= nil then go(P.pageRoute(r)); return end
  if not toShow() and r.next and r.next ~= "" then go(r.next); return end
  env.render()
end

-- A key from Hyprland's submap. Returns false for a "back" the face has nothing left to go back from (the host then
-- leaves the face).
function M.key(ev)
  if ev == "down" or ev == "up" then
    move(ev == "down" and 1 or -1)
  elseif ev == "tab" then
    switchCol()
  elseif ev == "right" then
    arrowRight()
  elseif ev == "left" then
    arrowLeft()
  elseif ev:match("^tab%d$") then
    local t = P.TABS[tonumber(ev:sub(4))]
    if t then loadTab(t.id) end
  elseif ev == "folder" then
    local _ = chip("folder0") or chip("server-folder")
  elseif ev == "get" then
    chip("get")
  elseif ev == "mal" then
    chip("mal")
  elseif ev == "escape" or ev == "backspace" then
    if S.col == "show" then
      S.col = "list"
    elseif inFolder() then
      closeFolder()
    else
      return false
    end
  else
    return true
  end
  env.render()
  return true
end

-- ←/→ are the face's (not the bar's text cursor) on the show, or while nothing is typed; Backspace is the face's
-- (back) only while nothing is typed. layer.luau picks the submap from these.
function M.arrowsOurs() return S.col == "show" or S.query == "" end
function M.empty() return S.query == "" end

-- ---- open ----

-- arg: "" (Continue), a tab id, or "anime:<id>" / "manga:<id>" (opens on that show).
function M.start(arg, hostEnv)
  env = hostEnv
  S = fresh()
  local a = P.parseArg(arg)
  if a and a.tab then S.tab = a.tab end
  if a and a.kind then
    pick({ kind = a.kind, id = a.id, title = "", selectable = true })
    S.argShow = true
  end
  loadTab(S.tab)
end

-- A line shown over the list (the host can't do what was asked, e.g. Tankobon's open.sh is missing).
function M.note(text)
  if S then S.note = text end
end

function M.stop() S = nil end
function M.active() return S ~= nil end

-- ---- drawing ----

-- Noctalia's rows and columns take padding, paddingH and paddingV only: paddingTop/Right/Bottom/Left (Face.qml's
-- one-sided margins) become empty boxes around the node instead. The outer column keeps its size, fill, clicks and key.
local OUTER = { "key", "width", "height", "minWidth", "minHeight", "fill", "radius", "border", "borderWidth", "onClick",
                "onHover", "opacity", "translateX", "translateY", "scale", "clip", "flexGrow", "visible", "tooltip" }
local function boxed(ctor, props, kids)
  local t, r, b, l = props.paddingTop, props.paddingRight, props.paddingBottom, props.paddingLeft
  if not (t or r or b or l) then return ctor(props, kids) end
  local all = props.padding or 0
  t = t or props.paddingV or all
  b = b or props.paddingV or all
  l = l or props.paddingH or all
  r = r or props.paddingH or all
  props.paddingTop, props.paddingRight, props.paddingBottom, props.paddingLeft = nil, nil, nil, nil
  props.padding, props.paddingH, props.paddingV = nil, nil, nil
  local outer = { align = "stretch", gap = 0 }
  for _, k in OUTER do
    outer[k] = props[k]
    props[k] = nil
  end
  props.flexGrow = 1
  local mid = {}
  if l > 0 then table.insert(mid, ui.box({ width = l })) end
  table.insert(mid, ctor(props, kids))
  if r > 0 then table.insert(mid, ui.box({ width = r })) end
  local out = {}
  if t > 0 then table.insert(out, ui.box({ height = t })) end
  -- the middle grows only into a height the outer column has (a fixed one, or its share of its parent's)
  local grow = (outer.height ~= nil or outer.flexGrow ~= nil) and 1 or nil
  table.insert(out, ui.row({ flexGrow = grow, align = "stretch", gap = 0 }, mid))
  if b > 0 then table.insert(out, ui.box({ height = b })) end
  return ui.column(outer, out)
end
Col = function(props, kids) return boxed(ui.column, props, kids) end
Row = function(props, kids) return boxed(ui.row, props, kids) end

local function T(text, size, color, extra)
  local p = { text = text or "", fontSize = px(size), fontFamily = FONT, color = color or "on_surface", maxLines = 1 }
  if extra then
    for k, v in extra do p[k] = v end
  end
  return ui.label(p)
end

-- Layers drawn over each other in a w × h box: Noctalia only lays out rows and columns, so each layer is laid out
-- after the one before it and then moved back up over it (translateY paints only). Each layer is { h, node }.
local function stack(props, layers)
  local kids, y = {}, 0
  for _, l in layers do
    table.insert(kids, Col({ height = l[1], minHeight = l[1], translateY = -y, align = "stretch" }, { l[2] }))
    y += l[1]
  end
  props.clip = true
  props.align = props.align or "stretch"
  return Col(props, kids)
end

local function hoverable(key, props)
  props.onHover = function(h)
    local on = h == true or h == "true"
    if on then
      if S.hover ~= key then S.hover = key; env.render() end
    elseif S.hover == key then
      S.hover = nil
      env.render()
    end
  end
  return props
end

-- A click; a second on the same key within 0.4 s also runs double().
local function clicks(key, single, double)
  return function()
    local t = noctalia.nowMs()
    local l = S.lastClick
    S.lastClick = { key = key, at = t }
    single()
    if double and l and l.key == key and t - l.at < 400 then
      S.lastClick = nil
      double()
    end
    env.render()
  end
end

-- Tankobon's done tick: a green disc with a check.
local function tick(s)
  return Row({ width = s, height = s, radius = s / 2, fill = GREEN, align = "center", justify = "center" }, {
    ui.label({ text = "✓", fontSize = math.floor(s * 0.7 + 0.5), fontWeight = "bold", color = "#0b1a10" }),
  })
end

-- A cover: a faint box with the image over it.
local function cover(path, w, h, radius, opacity)
  local kids = {}
  if path and path ~= "" then
    table.insert(kids, ui.image({ path = path, width = w, height = h, radius = radius, fit = "cover" }))
  end
  return Col({ width = w, height = h, radius = radius, fill = "on_surface/0.06", opacity = opacity or 1 }, kids)
end

-- Tankobon's text tabs: plain words, the picked one bold, full colour, lifted a little.
local function textTab(key, text, on, dim, onClick)
  local hovered = S.hover == key
  return Col(hoverable(key, { key = key, onClick = onClick, align = "start" }), {
    T(text, 14, (on or hovered) and "on_surface" or "on_surface_variant",
      { fontWeight = on and "bold" or "normal", translateY = on and 0 or 3, opacity = (dim and not on) and 0.55 or 1 }),
    ui.box({ height = 6 }),
  })
end

-- ---- the left column ----

local function listRow(r, i)
  if r.header and r.back then
    local key = "back"
    return Row(hoverable(key, { key = "fr:" .. i, height = 40, paddingLeft = 12, align = "center",
                                   onClick = function() closeFolder(); env.render() end }), {
      T("‹  " .. (r.title or ""), 15, S.hover == key and "primary" or "on_surface", { fontWeight = "bold" }),
    })
  end
  if r.header then
    return Col({ key = "fr:" .. i, height = 30, justify = "end", align = "start", paddingLeft = 12, paddingBottom = 6 }, {
      T(string.upper(r.title or ""), 11, "on_surface_variant", { fontWeight = "semibold" }),
    })
  end
  local selected = i == S.li
  local key = "row:" .. r.key
  local fill
  if selected then
    fill = S.col == "list" and "primary/0.22" or "primary/0.09"
  elseif S.hover == key then
    fill = "on_surface/0.05"
  end
  local fold = r.folder ~= nil
  local lead
  if fold then
    local cells = {}
    for k = 1, 4 do
      table.insert(cells, cover((r.covers or {})[k], 18, 18, 3))
    end
    lead = Col({ width = 42, height = 42, radius = 6, fill = "on_surface/0.08", align = "center", justify = "center",
                       gap = 2 }, {
      Row({ gap = 2, height = 18 }, { cells[1], cells[2] }),
      Row({ gap = 2, height = 18 }, { cells[3], cells[4] }),
    })
  elseif r.done then
    -- the cover faded, Tankobon's tick over its corner
    lead = stack({ width = 35, height = 48 }, {
      { 48, Col({ paddingTop = 3 }, { cover(r.cover, 30, 42, 4, 0.45) }) },
      { 48, Col({ paddingTop = 35, paddingLeft = 21, align = "start" }, { tick(14) }) },
    })
  else
    lead = cover(r.cover, 30, 42, 4)
  end
  local textW = (LEFT_W - 16 - 4) - 60 - (fold and 30 or 10)
  local text = { T(r.title, 14, "on_surface", { fontWeight = fold and "semibold" or "normal", maxWidth = textW }) }
  if r.note and r.note ~= "" then
    table.insert(text, T(r.note, 12, "on_surface_variant", { maxWidth = textW }))
  end
  local kids = {
    lead,
    Col({ width = textW, gap = 2, opacity = r.done and 0.5 or 1, align = "start" }, text),
  }
  if fold then
    table.insert(kids, ui.spacer({ flexGrow = 1 }))
    table.insert(kids, T("›", 18, "on_surface_variant"))
  end
  return Row(hoverable(key, {
    key = "fr:" .. i, height = 52, radius = 10, fill = fill, align = "center",
    paddingLeft = fold and 10 or 16, paddingRight = 16, gap = fold and 10 or (r.done and 11 or 16),
    onClick = clicks(key, function()
      S.col = "list"
      S.li = i
      S.chose = true
      if fold then openFolder(r.folder.id) else pick(r) end
    end, function() M.enter(false) end),
  }), kids)
end

local function emptyText()
  if filtering() then return S.libItems and "Nothing matches" or "Loading…" end
  if S.query ~= "" then return "Nothing found" end
  if inFolder() then return "This folder is empty" end
  if S.tab == "calendar" then return "Nothing airing this week" end
  return "Loading…"
end

local function leftColumn()
  local top
  if S.query == "" then
    local tabs = {}
    for _, t in P.TABS do
      table.insert(tabs, textTab("tab:" .. t.id, t.title, S.tab == t.id, false, function()
        loadTab(t.id)
        env.render()
      end))
    end
    top = Col({ height = 50 - SCROLL_V, paddingLeft = 20, paddingTop = 14, align = "start" }, { Row({ gap = 13 }, tabs) })
  else
    top = Col({ height = 50 - SCROLL_V, paddingLeft = 20, paddingTop = 17, align = "start" }, {
      T(filtering() and "Filtered" or "Results", 14, "on_surface", { fontWeight = "bold" }),
    })
  end
  if S.note then
    top = Col({ height = 50 - SCROLL_V, paddingLeft = 20, paddingTop = 17, align = "start" }, {
      T(S.note, 13, "primary", { maxLines = 1, maxWidth = LEFT_W - 40 }),
    })
  end
  local onlyHeader = #S.rows == 1 and S.rows[1].header
  local body
  if #S.rows == 0 or onlyHeader then
    local kids = {}
    if onlyHeader then table.insert(kids, listRow(S.rows[1], 1)) end
    table.insert(kids, Col({ flexGrow = 1, align = "center", justify = "center", paddingH = 20 }, {
      T(emptyText(), 13, "on_surface_variant", { maxLines = 3, maxWidth = LEFT_W - 56, textAlign = "center" }),
    }))
    body = Col({ flexGrow = 1 }, kids)
  else
    local rows = {}
    for i, r in S.rows do table.insert(rows, listRow(r, i)) end
    body = ui.scroll({ key = "face-list:" .. S.tab .. ":" .. (S.query ~= "" and "q" or "t"), flexGrow = 1, paddingH = 0,
                       paddingV = 0, gap = 0, revealKey = S.li > 0 and ("fr:" .. S.li) or "" }, rows)
  end
  return Col({ width = LEFT_W, height = M.H, align = "stretch" }, {
    top,
    Col({ flexGrow = 1, paddingLeft = 8 - SCROLL_H, paddingRight = 0, paddingBottom = 0, align = "stretch" }, { body }),
  })
end

-- ---- the right column ----

-- The hero's fade to the card: Face.qml's gradient (surface at 0, 0.35 at 55%, 0.95 at the foot) as thin bands.
local BAND = 6
local function gradient(h)
  local bands = {}
  local n = math.ceil(h / BAND)
  for i = 1, n do
    local p = (i - 0.5) / n
    local a = p < 0.55 and 0.35 * p / 0.55 or 0.35 + (0.95 - 0.35) * (p - 0.55) / 0.45
    table.insert(bands, ui.box({ height = math.min(BAND, h - (i - 1) * BAND), fill = string.format("surface/%.3f", a) }))
  end
  return Col({ height = h, gap = 0, align = "stretch" }, bands)
end

local function chipNode(a, i)
  local primary = i == 1 and a.id == "next"
  local key = "chip:" .. a.id
  local hovered = S.hover == key
  local onClick = function() doChip(a) end
  if primary then
    return Row(hoverable(key, { key = key, height = 30, radius = 15, paddingH = 14, align = "center",
                                   fill = hovered and "on_surface/0.88" or "on_surface", onClick = onClick }), {
      T(a.title, 13, "surface", { fontWeight = "semibold" }),
    })
  end
  return Row(hoverable(key, { key = key, height = 30, align = "center", onClick = onClick }), {
    T(a.title, 13, hovered and "on_surface" or "on_surface_variant", { fontWeight = "semibold", translateY = hovered and -1 or 0 }),
  })
end

local function hero()
  local d = detail()
  local info = (d and not d.error) and d or nil
  local art = P.heroArt(info or (S.show and { cover = S.show.cover } or nil))
  local level = (info and ((info.backdrop and info.backdrop ~= "") or (info.banner and info.banner ~= ""))) and 0.7 or 0.28
  local coverPath = info and ((info.coverLarge ~= nil and info.coverLarge ~= "") and info.coverLarge or info.cover) or nil
  if not coverPath or coverPath == "" then coverPath = S.show.cover end
  local textW = RIGHT_W - (22 + 108 + 18) - 22
  local heroText = {
    T(info and info.title or S.show.title, 24, "on_surface", { fontWeight = "bold", maxLines = 2, maxWidth = textW }),
  }
  local alt = info and info.subtitle or S.show.alt
  if alt and alt ~= "" then table.insert(heroText, T(alt, 13, "on_surface_variant", { maxWidth = textW })) end
  local bits = {}
  local f = P.facts(info, now())
  if f ~= "" then table.insert(bits, f) end
  if info and type(info.genres) == "table" and #info.genres > 0 then
    local g = {}
    for k = 1, math.min(4, #info.genres) do g[k] = info.genres[k] end
    table.insert(bits, table.concat(g, ", "))
  end
  if #bits > 0 then table.insert(heroText, T(table.concat(bits, "   ·   "), 13, "on_surface", { maxWidth = textW })) end
  local cs = {}
  for i, a in chips() do table.insert(cs, chipNode(a, i)) end
  table.insert(heroText, Col({ paddingTop = 8, align = "start" }, { Row({ gap = 18, align = "center" }, cs) }))
  local layers = {}
  if art ~= "" then
    table.insert(layers, { HERO_H, ui.image({ key = "hero-art", path = art, width = RIGHT_W, height = HERO_H, fit = "cover",
                                             opacity = level }) })
  end
  table.insert(layers, { HERO_H, gradient(HERO_H) })
  table.insert(layers, { HERO_H, Row({ height = HERO_H, paddingLeft = 22, gap = 18, align = "stretch" }, {
    Col({ height = HERO_H, justify = "end", paddingBottom = 14 }, { cover(coverPath, 108, 154, 8) }),
    Col({ width = textW, height = HERO_H, justify = "end", paddingBottom = 16, gap = 4, align = "start" }, heroText),
  }) })
  return stack({ width = RIGHT_W, height = HERO_H }, layers)
end

local function episodeRow(e, i)
  local selected = S.col == "show" and S.ti == i
  local key = "ep:" .. e.key
  local fill = selected and "primary/0.22" or (S.hover == key and "on_surface/0.05" or nil)
  -- the episode's number shows until its frame does: yoake's Noctalia says when an image is on screen (onLoad); a stock
  -- one can't, so there the number only shows without a frame
  local numbered = e.thumb == "" or (noctalia.ext ~= nil and not S.thumbShown[e.thumb])
  local thumbLayers = {
    { 72, Col({ width = 128, height = 72, radius = 6, fill = "on_surface/0.07", align = "center", justify = "center" },
              numbered and { T((e.label:gsub("^Episode ", "")), 18, "on_surface_variant/0.6", { fontWeight = "bold" }) } or {}) },
  }
  if e.thumb ~= "" then
    local thumb = e.thumb
    local img = { key = "thumb:" .. e.key, path = thumb, width = 128, height = 72, radius = 6, fit = "cover" }
    if noctalia.ext then
      img.onLoad = function(ok)
        if S and (ok == true or ok == "true") and not S.thumbShown[thumb] then
          S.thumbShown[thumb] = true
          env.render()
        end
      end
    end
    table.insert(thumbLayers, { 72, ui.image(img) })
  end
  if e.current then
    table.insert(thumbLayers, { 72, Col({ justify = "end", align = "start" }, {
      ui.box({ height = 3, width = math.floor(128 * math.max(0.05, e.progress) + 0.5), fill = "primary" }),
    }) })
  end
  if e.done then
    table.insert(thumbLayers, { 72, Col({ paddingTop = 4, paddingLeft = 128 - 22, align = "start" }, { tick(18) }) })
  end
  local noteW = 90
  local textW = (RIGHT_W - 24) - 10 - 128 - 16 - 12 - noteW - 14
  local text = {
    T((e.current and "▶  " or "") .. e.label, 14, e.current and "primary" or "on_surface",
      { fontWeight = "semibold", maxWidth = textW }),
  }
  if e.title ~= "" then table.insert(text, T(e.title, 13, "on_surface_variant", { maxWidth = textW })) end
  return Row(hoverable(key, {
    -- the note sits 14 from the right in Face.qml: 3 less here, where the scroll keeps a gutter for its bar
    key = "ep:" .. i, height = 84, radius = 10, fill = fill, align = "center", paddingLeft = 10, paddingRight = 14 - 3, gap = 16,
    onClick = clicks(key, function()
      S.col = "show"
      S.ti = i
    end, function() M.enter(false) end),
  }), {
    stack({ width = 128, height = 72, opacity = e.done and 0.45 or (e.missing and 0.35 or 1) }, thumbLayers),
    Col({ flexGrow = 1, gap = 3, align = "start", opacity = e.done and 0.5 or (e.missing and 0.45 or 1) }, text),
    T(e.note, 12, "on_surface_variant", { opacity = e.done and 0.6 or 1 }),
  })
end

local CELL_H = 32
local HEAD_H = 50

local function chapterCell(L, k, colW)
  local c = L.cells[k]
  local selected = S.col == "show" and S.ti == k
  local key = "cell:" .. c.key
  local fill = selected and "primary/0.22" or (S.hover == key and "on_surface/0.05" or nil)
  local label = c.label .. (c.title ~= "" and ("  " .. c.title) or "")
  local right = { T(c.note, 11, "on_surface_variant", { opacity = c.done and 0.7 or 1 }) }
  if c.done then table.insert(right, ui.label({ text = "✓", fontSize = px(13), fontWeight = "bold", color = GREEN })) end
  -- the chapter you're in: Tankobon's underline under its name (measured in yoake's Noctalia, estimated in a stock one)
  local name = T(label, 13, c.done and "on_surface_variant" or "on_surface",
                 { fontWeight = c.state == "in_progress" and "semibold" or "normal", opacity = c.done and 0.7 or (c.missing and 0.45 or 1),
                   maxWidth = colW - 16 - 70 })
  local nameCol = name
  if c.state == "in_progress" then
    local w = noctalia.ext and noctalia.ext.measureText(label, { fontSize = px(13), fontWeight = "semibold", fontFamily = FONT })
              or #label * px(13) * 0.55
    local est = math.min(colW - 16 - 70, math.floor(w + 0.5))
    nameCol = Col({ gap = 1, align = "start" }, { name, ui.box({ width = est, height = 2, radius = 1, fill = "on_surface" }) })
  end
  return Row(hoverable(key, {
    key = "cell:" .. k, width = colW, height = CELL_H - 2, radius = 7, fill = fill, paddingH = 8, align = "center",
    onClick = clicks(key, function()
      S.col = "show"
      S.ti = k
    end, function() M.enter(false) end),
  }), {
    nameCol,
    ui.spacer({ flexGrow = 1 }),
    Row({ gap = 5, align = "center" }, right),
  })
end

local function volumeBlock(L, b, bi, w)
  local selHere = false
  if S.col == "show" and L.cells[S.ti] and L.cells[S.ti].block == bi then selHere = true end
  if b.type == "folded" then
    local key = "folded"
    local strip = {}
    for k = 1, math.min(8, #b.covers) do table.insert(strip, cover(b.covers[k], 32, 46, 3)) end
    local hovered = S.hover == key
    return Row(hoverable(key, {
      key = "blk:" .. bi, height = 62, radius = 10, paddingLeft = 10, paddingRight = 14, gap = 16, align = "center",
      fill = selHere and "primary/0.22" or (hovered and "on_surface/0.05" or nil),
      onClick = function() unfold(); env.render() end,
    }), {
      Row({ gap = 3, align = "center" }, strip),
      Col({ gap = 3, align = "start", flexGrow = 1 }, {
        Row({ gap = 8, align = "center" }, { T(b.label, 14, "on_surface", { fontWeight = "semibold" }), tick(15) }),
        T(b.note, 12, "on_surface_variant"),
      }),
      T("Show", 12, hovered and "on_surface" or "on_surface_variant"),
    })
  end
  local hasCover = b.cover ~= ""
  local bodyX = hasCover and (6 + 92 + 18) or 6
  local bodyW = w - bodyX - 4
  local colW = math.floor((bodyW - 2 * 12) / 3)
  local nRows = math.ceil(#b.cells / 3)
  local h = math.max(hasCover and 140 or 0, HEAD_H + nRows * CELL_H + 6)
  local grid = {}
  for r = 1, nRows do
    local cells = {}
    for c = 1, 3 do
      local k = b.cells[(r - 1) * 3 + c]
      if k then table.insert(cells, chapterCell(L, k, colW)) end
    end
    table.insert(grid, Row({ height = CELL_H, gap = 12, align = "start" }, cells))
  end
  local body = Col({ width = bodyW, align = "start" }, {
    Col({ height = 22, paddingTop = 4, align = "start" }, { T(b.label, 16, "on_surface", { fontWeight = "bold" }) }),
    Col({ height = 24, align = "start" }, { T(b.note, 12, "on_surface_variant") }),
    Col({ align = "start" }, grid),
  })
  local kids = {}
  if hasCover then
    local layers = { { 132, cover(b.cover, 92, 132, 6, b.done and 0.5 or 1) } }
    if b.done then
      table.insert(layers, { 132, Col({ paddingTop = 4, paddingLeft = 92 - 22, align = "start" }, { tick(18) }) })
    end
    table.insert(kids, Col({ paddingLeft = 6, paddingTop = 4, paddingRight = 18, align = "start" }, {
      stack({ width = 92, height = 132 }, layers),
    }))
  else
    table.insert(kids, ui.box({ width = 6 }))
  end
  table.insert(kids, body)
  return Row({ key = "blk:" .. bi, height = h, align = "start" }, kids)
end

local function bodyText()
  local c = contents()
  if not c then return "Loading…" end
  if c.error and c.error.kind == "usage" then return "This Tankobon can't list episodes yet (needs M209)" end
  if c.error then return c.error.message ~= "" and c.error.message or "Tankobon couldn't answer" end
  return "Nothing here yet"
end

local function rightColumn()
  if not S.show then
    return Col({ width = RIGHT_W, height = M.H, align = "center", justify = "center" }, {
      T("Pick a show", 14, "on_surface_variant"),
    })
  end
  local kids = { hero() }
  local d = detail()
  local syn = d and type(d.synopsis) == "string" and d.synopsis:gsub("%s+", " ") or ""
  if syn ~= "" then
    table.insert(kids, Col({ paddingLeft = 22, paddingRight = 22, paddingTop = 4, align = "start" }, {
      T(syn, 12, "on_surface_variant", { maxLines = 2, maxWidth = RIGHT_W - 44, textAlign = "start" }),
    }))
  end
  -- 12 in Face.qml; Noctalia's label boxes sit 2 px shorter than Qt's here, so the seasons bar and episodes land 2 px
  -- high without the extra 2
  table.insert(kids, ui.box({ height = 14 }))
  if bodyCount() == 0 then
    table.insert(kids, Col({ paddingLeft = 22, paddingRight = 22, paddingTop = 30, align = "center" }, {
      T(bodyText(), 13, "on_surface_variant", { maxLines = 3, maxWidth = RIGHT_W - 44, textAlign = "center" }),
    }))
  elseif isAnime() then
    local ss = seasons()
    if #ss > 0 then
      local tabs, cur = {}, season()
      for _, s in ss do
        table.insert(tabs, textTab("season:" .. s.key, s.label, s.key == cur, s.done, function()
          setSeason(s.key)
          env.render()
        end))
      end
      table.insert(kids, Col({ paddingLeft = 22, align = "start" }, { Row({ gap = 20 }, tabs) }))
      table.insert(kids, ui.box({ height = 8 - SCROLL_V }))
    end
    local rows = {}
    for i, e in eps() do table.insert(rows, episodeRow(e, i)) end
    table.insert(kids, Col({ flexGrow = 1, paddingLeft = 12 - SCROLL_H, paddingRight = 0, align = "stretch" }, {
      ui.scroll({ key = "eps:" .. showKey() .. ":" .. season(), flexGrow = 1, paddingH = 0, paddingV = 0, gap = 0,
                  revealKey = S.col == "show" and S.ti > 0 and ("ep:" .. S.ti) or "" }, rows),
    }))
  else
    local L = layout()
    local blocks = {}
    local w = RIGHT_W - 24
    for bi, b in L.blocks do table.insert(blocks, volumeBlock(L, b, bi, w)) end
    local reveal = ""
    if S.col == "show" and L.cells[S.ti] then
      reveal = L.cells[S.ti].folded and "blk:1" or ("cell:" .. S.ti)
    end
    table.insert(kids, ui.box({ height = math.max(0, 0 - SCROLL_V) }))
    table.insert(kids, Col({ flexGrow = 1, paddingLeft = 12 - SCROLL_H, paddingRight = 0, align = "stretch" }, {
      ui.scroll({ key = "vols:" .. showKey(), flexGrow = 1, paddingH = 0, paddingV = 0, gap = 10, revealKey = reveal }, blocks),
    }))
  end
  return Col({ width = RIGHT_W, height = M.H, align = "stretch", clip = true }, kids)
end

-- The face under the bar: M.W × M.H.
function M.view()
  return Row({ key = "face", width = M.W, height = M.H, align = "stretch" }, {
    leftColumn(),
    ui.box({ width = 1, fill = "outline/0.25" }),
    rightColumn(),
  })
end

return M
