--!nonstrict
-- The Tankobon face's logic (Spotlight's big library view, yomichi's plugins/tankobon/panel.js and the parts of
-- tankobon.js it uses), with no noctalia.* calls: tests/tankobon_face_test.luau runs it with the plain luau binary.
-- The tabs' tankobon-query calls, their answers as list rows, a show's contents (seasons and episodes, or the volume
-- layout with read volumes folded), the show's actions and the hero's facts, the face's search sections and the filter
-- words. Indexes are 1-based; 0 means "none" (where panel.js used -1).
local M = {}

M.TABS = {
  { id = "continue", title = "Continue" },
  { id = "anime", title = "Anime" },
  { id = "manga", title = "Manga" },
  { id = "folders", title = "Folders" },
  { id = "calendar", title = "Calendar" },
}

local function trim(s)
  return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end
M.trim = trim

local function words(s)
  local out = {}
  for w in tostring(s or ""):gmatch("%S+") do table.insert(out, w) end
  return out
end

local function slice(list, from, to)
  local out = {}
  for i = from, math.min(to, #list) do table.insert(out, list[i]) end
  return out
end

local function concat(a, b)
  local out = table.clone(a)
  for _, x in b do table.insert(out, x) end
  return out
end

local function isList(v) return type(v) == "table" end

-- A number as JavaScript prints it: 3, 27.5.
local function num(n)
  if type(n) ~= "number" then return tostring(n or "") end
  if n == math.floor(n) and math.abs(n) < 1e15 then return string.format("%d", n) end
  return tostring(n)
end
M.num = num

-- ---- matching (yomichi's lib/match.js) ----

-- Fuzzy match score in [0, 1]; 0 = no match.
-- exact 1 > prefix 0.9+ > word start 0.75+ > initials 0.7 > substring 0.55+ > subsequence <= 0.4
function M.score(query, text)
  local q = trim(query):lower()
  local t = tostring(text or ""):lower()
  if q == "" or t == "" then return 0 end
  if t == q then return 1 end
  if t:sub(1, #q) == q then return 0.9 + 0.09 * (#q / #t) end
  local initials = ""
  for w in t:gmatch("[^%s%-_%./;,:]+") do
    if w:sub(1, #q) == q then return 0.75 + 0.05 * (#q / #t) end
    initials ..= w:sub(1, 1)
  end
  if initials:sub(1, #q) == q then return 0.7 end
  if t:find(q, 1, true) then return 0.55 + 0.05 * (#q / #t) end
  local from, last, gaps = 1, 0, 0
  for i = 1, #q do
    local f = t:find(q:sub(i, i), from, true)
    if not f then return 0 end
    if last > 0 and f > last + 1 then gaps += 1 end
    last = f
    from = f + 1
  end
  return math.max(0.05, 0.4 - 0.05 * gaps)
end

-- Best score over several fields (name first); fields after the first count 0.8.
function M.best(query, fields)
  local s = 0
  for i, f in fields do
    if f and f ~= "" then s = math.max(s, M.score(query, f) * (i == 1 and 1 or 0.8)) end
  end
  return s
end

-- ---- what the text asks for (tankobon.js mode) ----

-- Prefixed ("~…"): "" -> continue, ">…" -> commands, "mal …" / "m …" -> MyAnimeList ("mal manga …" for manga),
-- anything else -> library search. Without the prefix: library search only, from 3 characters.
function M.mode(term, prefixed)
  local t = trim(term)
  if not prefixed then
    if #t >= 3 and t:sub(1, 1) ~= ">" then return { mode = "search", text = t, limit = 3 } end
    return { mode = "none" }
  end
  if t == "" then return { mode = "continue", text = "" } end
  if t:sub(1, 1) == ">" then return { mode = "commands", text = trim(t:sub(2)) } end
  local lower = t:lower()
  local rest
  if lower == "mal" or lower == "m" then
    rest = ""
  else
    local p = lower:match("^(mal)%s") or lower:match("^(m)%s")
    if p then rest = trim(t:sub(#p + 1)) end
  end
  if rest then
    local k = rest:match("^(%a+)")
    local kl = k and k:lower()
    if (kl == "anime" or kl == "manga") and (#rest == #k or rest:sub(#k + 1, #k + 1):match("%s")) then
      return { mode = "mal", kind = kl, text = trim(rest:sub(#k + 1)) }
    end
    return { mode = "mal", kind = "anime", text = rest }
  end
  return { mode = "search", text = t, limit = 8 }
end

-- "frieren s2e3" -> "frieren": the show's name, for matching titles (Tankobon resolves the episode itself). What's cut
-- off the end: s2e3, season 2 ep 3, ep 3 / episode 3 / e3, ch 27 / chapter 27.5, vol 3 / volume 3 / v3, or a number.
local TARGETS = { "s%d+%s*e%d+", "season%s*%d+%s*episode%.?%s*%d+", "season%s*%d+%s*ep%.?%s*%d+",
                  "season%s*%d+%s*%.?%s*%d+", "episode%.?%s*%d+", "ep%.?%s*%d+", "e%.?%s*%d+",
                  "chapter%.?%s*%d+%.?%d*", "ch%.?%s*%d+%.?%d*", "volume%.?%s*%d+", "vol%.?%s*%d+", "v%.?%s*%d+",
                  "%d+%.?%d*" }
function M.nameOnly(text)
  local t = trim(text)
  local lower = t:lower()
  for _, p in TARGETS do
    local at = lower:find("%s+" .. p .. "$")
    if at then
      local name = trim(t:sub(1, at - 1))
      return name ~= "" and name or t
    end
  end
  return t
end

-- A decoded tankobon-query answer -> itself, or { error = { kind, message } }. nil (no JSON) means the tool didn't run.
function M.parse(v)
  if type(v) ~= "table" then return { error = { kind = "missing", message = "" } } end
  if v.error then
    return { error = { kind = tostring(v.error.kind or ""), message = tostring(v.error.message or "") } }
  end
  if v.v ~= 1 then return { error = { kind = "version", message = "" } } end
  return v
end

-- ---- Tankobon's commands, MyAnimeList rows, error rows (tankobon.js) ----

-- tankobon://go/..., tankobon://run/..., in the in-app box's order, with extra words to match on.
M.COMMANDS = {
  { "Sync now", "run/sync-now", "refresh synchronise synchronize" },
  { "Check for updates", "run/check-updates", "update upgrade version" },
  { "Home", "go/home", "start continue" },
  { "Anime library", "go/library/anime", "shows watch" },
  { "Manga library", "go/library/manga", "read books" },
  { "MyAnimeList", "go/mal", "mal lists discover" },
  { "Downloads", "go/downloads", "torrents getting" },
  { "Stats", "go/stats", "statistics activity time watched" },
  { "Bookmarks", "go/bookmarks", "favorites favourites starred" },
  { "Settings", "go/settings", "preferences options config" },
  { "Settings: Appearance", "go/settings/appearance", "theme dark light title language" },
  { "Settings: Reading", "go/settings/reading", "reader credit pages" },
  { "Settings: Anime", "go/settings/anime", "player skip intro credits" },
  { "Settings: Online details", "go/settings/online-details", "anilist metadata local only" },
  { "Settings: MyAnimeList", "go/settings/myanimelist", "mal sign in client id" },
  { "Settings: Sync", "go/settings/sync", "devices sync" },
  { "Settings: Devices", "go/settings/devices", "pairing pair iphone ipad" },
  { "Settings: Downloads", "go/settings/downloads", "storage folder" },
  { "Settings: Watched folders", "go/settings/watched-folders", "folders import" },
  { "Settings: Backup", "go/settings/backup", "backups export restore" },
  { "Settings: Updates", "go/settings/updates", "version upgrade" },
}

-- Commands matching text (all of them, in order, for ""), best first: { id, title, route, score }.
function M.commandRows(text)
  local q = trim(text)
  local out = {}
  for i, c in M.COMMANDS do
    local s = q ~= "" and M.best(q, { c[1], (c[1]:gsub("^Settings: ", "")), c[3] }) or 0.9 - i * 0.001
    if s >= (q ~= "" and 0.5 or 0) then
      table.insert(out, { id = "tankobon:cmd:" .. c[2], title = c[1], route = "tankobon://" .. c[2],
                          score = q ~= "" and s - i * 0.0001 or s, i = i })
    end
  end
  table.sort(out, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return a.i < b.i
  end)
  return out
end

-- MyAnimeList's media_type as it comes from the API ("tv", "light_novel") -> what a person reads.
M.MAL_TYPES = { tv = "TV", ova = "OVA", ona = "ONA", movie = "Movie", special = "Special", tv_special = "TV Special",
                music = "Music", cm = "CM", pv = "PV", manga = "Manga", novel = "Novel", light_novel = "Light novel",
                one_shot = "One-shot", doujinshi = "Doujinshi", manhwa = "Manhwa", manhua = "Manhua", oel = "OEL" }
function M.malType(t)
  local s = tostring(t or "")
  if s == "" then return "" end
  local known = M.MAL_TYPES[s:lower()]
  if known then return known end
  local w = s:gsub("_", " ")
  if s == s:lower() then return w:sub(1, 1):upper() .. w:sub(2) end
  return w
end

-- MyAnimeList's answer -> { id, title, subtitle, picture, route, url, malId }.
function M.malRows(res, kind)
  local out = {}
  if not res or res.error then return out end
  for _, it in (isList(res.items) and res.items or {}) do
    local parts = {}
    if it.type then table.insert(parts, M.malType(it.type)) end
    if it.year then table.insert(parts, num(it.year)) end
    if type(it.score) == "number" then table.insert(parts, string.format("★ %.1f", it.score)) end
    if it.inLibrary then table.insert(parts, "In library") end
    if it.offline then table.insert(parts, "Offline") end
    table.insert(out, {
      id = "tankobon:mal:" .. kind .. ":" .. num(it.malId), title = it.title or "",
      subtitle = table.concat(parts, " · "), picture = type(it.picture) == "string" and it.picture or "",
      malId = it.malId, route = "tankobon://mal/" .. kind .. "/" .. num(it.malId),
      url = "https://myanimelist.net/" .. kind .. "/" .. num(it.malId),
    })
  end
  return out
end

-- A failed query as one quiet row (only with the prefix: plain searches never nag).
function M.errorRows(res, prefixed)
  if not prefixed or not res or not res.error then return {} end
  local e = res.error
  local title = e.kind == "missing" and "Install Tankobon's query tool (tankobon-query)"
    or e.kind == "version" and "tankobon-query is a different version: reinstall Tankobon"
    or e.kind == "mal-not-set-up" and "MyAnimeList isn't set up in Tankobon"
    or (e.message ~= nil and e.message ~= "" and e.message) or "Tankobon couldn't answer"
  local sub = e.kind == "missing" and "scripts/install-linux.sh desktop in the Tankobon repo"
    or e.kind == "mal-not-set-up" and "Enter opens Settings › MyAnimeList in Tankobon"
    or (e.message and e.message ~= "" and e.message ~= title and e.message) or ""
  local fix = e.kind == "mal-not-set-up" and "tankobon://go/settings/myanimelist" or ""
  return { { id = "tankobon:error", title = title, subtitle = sub, route = fix } }
end

-- ---- the rows of `~…` and the plain search (tankobon.js) ----
-- Each row: { id, title, subtitle, icon, kind, itemId, alt, route, ctrlRoute, score, noTop }; Enter opens route,
-- Ctrl+Enter the face on a show (kind + itemId), else ctrlRoute.

local function kindWord(kind)
  if kind == "anime" then return "Anime" elseif kind == "novel" then return "Novel" end
  return "Manga"
end

local function itemRow(it, score)
  local parts = {}
  if it.onServer then table.insert(parts, "On server") end
  table.insert(parts, kindWord(it.kind))
  local nx = type(it.next) == "table" and it.next or nil
  if nx and nx.label then
    table.insert(parts, "Next: " .. nx.label)
  elseif type(it.progress) == "table" and it.progress.total and it.progress.total ~= 0 then
    table.insert(parts, num(it.progress.done or 0) .. " / " .. num(it.progress.total))
  end
  local page = M.pageRoute(it)
  return {
    id = "tankobon:" .. tostring(it.kind) .. ":" .. num(it.id), title = it.title or "", subtitle = table.concat(parts, " · "),
    icon = it.cover or "", kind = it.kind, itemId = it.id, alt = it.subtitle or "",
    route = page, ctrlRoute = nx and nx.route or page, score = score,
  }
end

-- Library search. Tankobon ranks the items; the score decides where the section's rows sit among Spotlight's others.
-- Without the prefix: at most 3 rows, never the Top Hit, and only real matches of the name (>= 0.5).
function M.searchRows(res, term, prefixed)
  if not res or res.error then return {} end
  local name = M.nameOnly(term)
  local items = isList(res.items) and res.items or {}
  local rows = {}
  for i, it in items do
    local s = M.best(name, { it.title, it.subtitle })
    -- an alias hit (no match on the shown names) keeps Tankobon's order, under the real matches
    table.insert(rows, itemRow(it, prefixed and math.max(s, 0.5) - (i - 1) * 0.001 or s - (i - 1) * 0.001))
  end
  if not prefixed then
    local kept = {}
    for _, r in rows do
      if r.score >= 0.5 and #kept < 3 then
        r.noTop = true
        table.insert(kept, r)
      end
    end
    rows = kept
  end
  local tg = type(res.target) == "table" and res.target or nil
  if tg and tg.route and (prefixed or #rows > 0) then
    if not prefixed then rows = slice(rows, 1, 2) end   -- still 3 rows in all
    local show
    for _, it in items do
      if it.id == tg.seriesId and ((it.kind == "anime") == (tg.seriesKind == "anime")) then
        show = it
        break
      end
    end
    local top = 0
    for _, r in rows do top = math.max(top, r.score) end
    table.insert(rows, 1, {
      id = "tankobon:target:" .. tg.route, title = tg.label or "", subtitle = show and show.title or "",
      icon = show and show.cover or "", target = true, kind = tg.seriesKind == "anime" and "anime" or "manga",
      itemId = tg.seriesId, route = tg.route, ctrlRoute = M.pageRoute({ kind = tg.seriesKind, id = tg.seriesId }),
      score = prefixed and 1 or top + 0.01, noTop = not prefixed or nil,
    })
  end
  if prefixed and name ~= "" then
    table.insert(rows, { id = "tankobon:mal-search", title = "Search MyAnimeList for “" .. name .. "”",
                         subtitle = "Opens in Tankobon", mal = true, name = name, route = "", ctrlRoute = "",
                         score = 0.01, noTop = true })
  end
  return rows
end

-- The bare prefix: Continue watching, then Continue reading. Enter resumes, Ctrl+Enter opens the page.
function M.continueRows(res)
  if not res or res.error then return {} end
  local out = {}
  local function add(list, verb)
    for _, it in (isList(list) and list or {}) do
      local r = itemRow(it, 0.9 - #out * 0.01)
      local nx = type(it.next) == "table" and it.next or nil
      r.subtitle = (it.onServer and "On server · " or "") .. verb .. ((nx and nx.label) and (" · " .. nx.label) or "")
      local page = r.route
      r.route = nx and nx.route or page
      r.ctrlRoute = page
      table.insert(out, r)
    end
  end
  add(res.watching, "Continue watching")
  add(res.reading, "Continue reading")
  return out
end

-- ---- the tabs ----

function M.tabCalls(bin, tab)
  if tab == "continue" then return { { bin, "continue", "--limit", "30" } } end
  if tab == "anime" or tab == "manga" then return { { bin, "library", tab, "--sort", "activity", "--limit", "300" } } end
  if tab == "folders" then return { { bin, "folders", "anime" }, { bin, "folders", "manga" } } end
  if tab == "calendar" then return { { bin, "calendar", "--days", "7" } } end
  return {}
end

function M.tabIndex(tab)
  for i, t in M.TABS do
    if t.id == tab then return i end
  end
  return 0
end

-- The query's kind -> what `detail`/`contents` take.
function M.detailKind(kind) return kind == "anime" and "anime" or "series" end

-- Watched or read to the end (Tankobon's done look: faded, a green tick).
function M.isComplete(it)
  local p = it and it.progress
  return type(p) == "table" and type(p.total) == "number" and p.total > 0 and (p.done or 0) >= p.total
end

function M.showRow(it, note)
  local n = note
  if n == nil then
    if type(it.next) == "table" and it.next.label then
      n = it.next.label
    elseif type(it.progress) == "table" and it.progress.total and it.progress.total ~= 0 then
      n = num(it.progress.done or 0) .. " / " .. num(it.progress.total)
    else
      n = ""
    end
  end
  return {
    key = tostring(it.kind) .. ":" .. num(it.id), kind = it.kind, id = it.id, detailKind = M.detailKind(it.kind),
    title = it.title or "", alt = it.subtitle or "", cover = it.cover or "", selectable = true, note = n,
    next = type(it.next) == "table" and it.next.route or "",
    done = M.isComplete(it),
  }
end

-- A library folder (Tankobon's M150 folders: labels, not folders on disk) as a list row.
function M.folderRow(f)
  local n = f.count ~= nil and f.count or #(f.items or {})
  local covers = {}
  for _, c in (f.covers or {}) do
    if c and c ~= "" and #covers < 4 then table.insert(covers, c) end
  end
  return { key = "folder:" .. num(f.id), folder = { id = f.id, name = f.name or "" }, title = f.name or "",
           selectable = true, covers = covers,
           note = n ~= 0 and (num(n) .. (n == 1 and " show" or " shows")) or "Empty" }
end

-- `folders anime` and `folders manga` answer the same folders (same ids), each with only that kind's shows:
-- one folder per id, its anime then its manga, in the order they first come.
function M.mergeFolders(answers)
  local out, byId = {}, {}
  for _, a in (answers or {}) do
    if type(a) == "table" and not a.error and isList(a.folders) then
      for _, f in a.folders do
        local items = f.items or {}
        local n = f.count ~= nil and f.count or #items
        local m = byId[f.id]
        if not m then
          m = { id = f.id, name = f.name, count = n, covers = table.clone(f.covers or {}), items = table.clone(items) }
          byId[f.id] = m
          table.insert(out, m)
        else
          m.count += n
          m.covers = concat(m.covers, f.covers or {})
          m.items = concat(m.items, items)
        end
      end
    end
  end
  return out
end

local function pad(n) return string.format("%02d", n) end
local DAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
local function ymd(t) return string.format("%04d-%02d-%02d", t.year, t.month, t.day) end

-- "2026-12-06" -> "Today", "Tomorrow", or "Tue 8 Dec", against now (Unix seconds) in local time.
function M.dayTitle(date, now)
  local today = os.date("*t", math.floor(now))
  local tomorrow = os.date("*t", os.time({ year = today.year, month = today.month, day = today.day + 1, hour = 12 }))
  if date == ymd(today) then return "Today" end
  if date == ymd(tomorrow) then return "Tomorrow" end
  local y, mo, d = tostring(date):match("^(%d+)-(%d+)-(%d+)$")
  if not y then return tostring(date) end
  local t = os.date("*t", os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = 12 }))
  return DAYS[t.wday] .. " " .. t.day .. " " .. MONTHS[t.month]
end

-- Continue: the first SHORT anime under an "Anime" header, then the manga under "Manga"; an empty kind gets no header.
local SHORT = 5
local function byKind(anime, manga)
  local out = {}
  local function part(id, title, items)
    if #items == 0 then return end
    table.insert(out, { key = "sec:" .. id, header = true, title = title, selectable = false })
    for i = 1, math.min(SHORT, #items) do table.insert(out, M.showRow(items[i])) end
  end
  part("anime", "Anime", anime)
  part("manga", "Manga", manga)
  return out
end

-- One tab's answers (parsed, one per tabCalls call) -> rows for the list. Calendar rows carry day headers.
-- Folders: one list of folders, anime and manga together; `folder` (an id) lists that folder's shows.
function M.listRows(tab, answers, now, folder)
  answers = answers or {}
  if tab == "folders" then
    local fs = M.mergeFolders(answers)
    if folder ~= nil then
      for _, f in fs do
        if f.id == folder then
          local out = { { key = "back:" .. num(f.id), header = true, back = true, title = f.name or "", selectable = false } }
          for _, it in f.items do table.insert(out, M.showRow(it)) end
          return out
        end
      end
      return {}
    end
    local out = {}
    for _, f in fs do table.insert(out, M.folderRow(f)) end
    return out
  end
  local ok = {}
  for _, a in answers do
    if type(a) == "table" and not a.error then table.insert(ok, a) end
  end
  if #ok == 0 then return {} end
  if tab == "continue" then return byKind(ok[1].watching or {}, ok[1].reading or {}) end
  if tab == "calendar" then
    local out = {}
    for _, day in (ok[1].days or {}) do
      local items = isList(day.items) and day.items or {}
      if #items > 0 then
        table.insert(out, { key = "day:" .. tostring(day.date), header = true, title = M.dayTitle(day.date, now),
                            selectable = false })
        for _, it in items do
          local t = os.date("*t", math.floor(it.at or 0))
          local bits = {}
          if it.episode then table.insert(bits, "E" .. num(it.episode)) end
          table.insert(bits, pad(t.hour) .. ":" .. pad(t.min))
          if it.autoGet then table.insert(bits, "auto-get") end
          local r = M.showRow(it.show or {}, table.concat(bits, " · "))
          r.key = "cal:" .. num(it.at) .. ":" .. r.key
          table.insert(out, r)
        end
      end
    end
    return out
  end
  local out = {}
  for _, a in ok do
    for _, it in (isList(a.items) and a.items or {}) do table.insert(out, M.showRow(it)) end
  end
  return out
end

-- ---- a show's contents ----

function M.clock(secs)
  local s = math.max(0, math.floor(secs + 0.5))
  local h, m = math.floor(s / 3600), math.floor(s % 3600 / 60)
  return (h > 0 and (h .. ":" .. pad(m)) or tostring(m)) .. ":" .. pad(s % 60)
end

local function isDone(state) return state == "watched" or state == "read" end

-- ---- manga: Tankobon's volume layout ----

M.COLS = 3

local function range(list)
  local lo, hi = math.huge, -math.huge
  for _, x in list do
    local n = type(x.number) == "number" and tonumber(x.number) or nil
    if n then
      lo = math.min(lo, n)
      hi = math.max(hi, n)
    end
  end
  if lo == math.huge then return "" end
  return lo == hi and ("Chapter " .. num(lo)) or ("Chapters " .. num(lo) .. "–" .. num(hi))
end

local function chapterCell(ch)
  local note = ""
  if ch.missing then
    note = "Missing"
  elseif ch.state == "in_progress" and (ch.lastPage or 0) > 0 and ch.pageCount and ch.pageCount ~= 0 then
    note = "Page " .. num(ch.lastPage) .. " of " .. num(ch.pageCount)
  elseif ch.pageCount and ch.pageCount ~= 0 then
    note = num(ch.pageCount) .. " pages"
  end
  return { key = "i:" .. num(ch.id), label = ch.label or "", title = ch.title or "", note = note, state = ch.state or "",
           done = isDone(ch.state), missing = not not ch.missing, route = ch.route or "" }
end

-- A `contents` answer for manga -> { blocks, cells }. Leading fully read volumes (two or more) fold into one block
-- unless `unfolded`; every other volume (and the loose chapters) is a block whose chapters sit in COLS columns.
-- `cells` is every selectable thing in reading order; a block's `cells` are indexes into it; a cell's `block` is its
-- block's index, `row` and `col` its place (0-based) in the block's grid.
function M.mangaLayout(c, unfolded)
  local blocks, cells = {}, {}
  if type(c) ~= "table" or c.error then return { blocks = blocks, cells = cells } end
  local vols = isList(c.volumes) and c.volumes or {}
  local lead = 0
  while lead < #vols and (vols[lead + 1].chapterCount or 0) > 0
        and (vols[lead + 1].readCount or 0) >= vols[lead + 1].chapterCount do
    lead += 1
  end
  local fold = not unfolded and lead >= 2
  if fold then
    local chapters, covers = 0, {}
    for i = 1, lead do
      chapters += vols[i].chapterCount or 0
      if vols[i].cover and vols[i].cover ~= "" then table.insert(covers, vols[i].cover) end
    end
    local label = "Volumes " .. num(vols[1].volume) .. "–" .. num(vols[lead].volume)
    table.insert(cells, { key = "folded", label = label, folded = true, done = true, block = 1, row = 0, col = 0,
                          route = "" })
    table.insert(blocks, { key = "folded", type = "folded", label = label,
                           note = lead .. " volumes read · " .. chapters .. " chapters", covers = covers,
                           cells = { #cells } })
  end
  local function add(key, label, cover, list, route)
    local read = 0
    for _, ch in list do
      if isDone(ch.state) then read += 1 end
    end
    local bits = {}
    local r = range(list)
    if r ~= "" then table.insert(bits, r) end
    table.insert(bits, read == 0 and "Unread" or (read .. " of " .. #list .. " read"))
    local b = { key = key, type = "volume", label = label, cover = cover or "", route = route or "",
                note = table.concat(bits, " · "), done = #list > 0 and read == #list, cells = {} }
    for i, ch in list do
      local cell = chapterCell(ch)
      cell.block = #blocks + 1
      cell.row = math.floor((i - 1) / M.COLS)
      cell.col = (i - 1) % M.COLS
      table.insert(cells, cell)
      table.insert(b.cells, #cells)
    end
    table.insert(blocks, b)
  end
  for i, v in vols do
    if not (fold and i <= lead) then
      add("v" .. num(v.volume), v.label or ("Volume " .. num(v.volume)), v.cover, v.chapters or {}, v.route)
    end
  end
  if isList(c.loose) and #c.loose > 0 then add("loose", "Chapters", "", c.loose, "") end
  return { blocks = blocks, cells = cells }
end

-- Where the keys start in the grid: the chapter you're in, else the first unread, else the first.
function M.gridStart(L)
  if not L or #L.cells == 0 then return 0 end
  for i, x in L.cells do
    if x.state == "in_progress" then return i end
  end
  for i, x in L.cells do
    if not x.done and not x.missing and not x.folded then return i end
  end
  return 1
end

-- An arrow in the grid: left/right one cell (0 past the first: back to the list), up/down one row (into the
-- neighbouring block at the edges, column clamped). Stays put at the ends.
function M.gridMove(L, i, dir)
  if not L or #L.cells == 0 then return 0 end
  if i < 1 then return M.gridStart(L) end
  if dir == "left" then return i - 1 end
  if dir == "right" then return math.min(i + 1, #L.cells) end
  local c = L.cells[i]
  local function rowsOf(b)
    local out = {}
    for _, k in L.blocks[b].cells do
      local r = L.cells[k].row + 1
      out[r] = out[r] or {}
      table.insert(out[r], k)
    end
    return out
  end
  local d = dir == "down" and 1 or -1
  local b, r = c.block, c.row + 1 + d
  local rows = rowsOf(b)
  if r < 1 or r > #rows then
    b += d
    while b >= 1 and b <= #L.blocks and #L.blocks[b].cells == 0 do b += d end
    if b < 1 or b > #L.blocks then return i end
    rows = rowsOf(b)
    r = d > 0 and 1 or #rows
  end
  local row = rows[r]
  return row[math.min(c.col + 1, #row)]
end

-- ---- anime: the seasons bar and its episodes ----

local function seasonList(c)
  local out = {}
  if type(c) ~= "table" or c.error then return out end
  for _, s in (c.seasons or {}) do
    table.insert(out, { key = "s" .. num(s.season), label = s.label or ("Season " .. num(s.season)), eps = s.episodes or {} })
  end
  if isList(c.extras) and #c.extras > 0 then table.insert(out, { key = "extras", label = "Extras", eps = c.extras }) end
  return out
end

function M.seasonTabs(c)
  local out = {}
  for _, s in seasonList(c) do
    local done = #s.eps > 0
    for _, e in s.eps do
      if not isDone(e.state) then done = false end
    end
    table.insert(out, { key = s.key, label = s.label, done = done })
  end
  return out
end

-- The season you're in, else the first not finished, else the first.
function M.defaultSeason(c)
  local ss = seasonList(c)
  if #ss == 0 then return "" end
  for _, s in ss do
    for _, e in s.eps do
      if e.state == "in_progress" then return s.key end
    end
  end
  for _, s in ss do
    for _, e in s.eps do
      if not isDone(e.state) and not e.missing then return s.key end
    end
  end
  return ss[1].key
end

function M.episodeRows(c, key)
  local s
  for _, x in seasonList(c) do
    if x.key == key then s = x end
  end
  if not s then return {} end
  local out = {}
  for _, e in s.eps do
    local n = tostring(e.label or ""):match("^E(%d+%.?%d*)$")
    local note = ""
    if e.missing then
      note = "Missing"
    elseif e.state == "in_progress" and (e.positionSecs or 0) > 0 and e.durationSecs and e.durationSecs ~= 0 then
      note = M.clock(e.durationSecs - e.positionSecs) .. " left"
    elseif e.durationSecs and e.durationSecs ~= 0 then
      note = M.clock(e.durationSecs)
    end
    table.insert(out, {
      key = "i:" .. num(e.id), label = n and ("Episode " .. n) or (e.label or ""), title = e.title or "", note = note,
      state = e.state or "", done = isDone(e.state), current = e.state == "in_progress", missing = not not e.missing,
      thumb = e.thumb or "", route = e.route or "", selectable = true,
      progress = (e.state == "in_progress" and e.durationSecs and e.durationSecs ~= 0)
        and math.min(1, (e.positionSecs or 0) / e.durationSecs) or 0,
    })
  end
  return out
end

-- Where the keys start in a season: the episode you're on, else the first unwatched, else the first.
function M.episodeStart(rows)
  if not rows or #rows == 0 then return 0 end
  for i, r in rows do
    if r.current then return i end
  end
  for i, r in rows do
    if not r.done and not r.missing then return i end
  end
  return 1
end

-- ---- the show ----

function M.pageRoute(show)
  return "tankobon://" .. (show.kind == "anime" and "anime" or "series") .. "/" .. num(show.id)
end

-- The actions under the hero: resume, the page, Get (opens Tankobon's Get sheet: nothing downloads from here), the
-- folder (this machine's, else the server's file manager in Tankobon), MyAnimeList.
function M.actions(show, d)
  local out = {}
  d = d or {}
  local anime = show.kind == "anime"
  if type(d.next) == "table" and d.next.route then
    table.insert(out, { id = "next", title = (anime and "Play " or "Read ") .. tostring(d.next.label or ""), route = d.next.route })
  end
  table.insert(out, { id = "page", title = "Show page", route = M.pageRoute(show) })
  table.insert(out, { id = "get", title = "Get…", route = "tankobon://get/" .. (anime and "anime" or "series") .. "/" .. num(show.id) })
  local folders = isList(d.folders) and d.folders or {}
  local here = {}
  for _, f in folders do
    if type(f) == "table" and f.here and f.path then table.insert(here, f) end
  end
  if #here > 0 then
    for i, f in here do
      table.insert(out, { id = "folder" .. (i - 1), title = #here > 1 and ("Folder: " .. tostring(f.name)) or "Folder",
                          path = f.path })
    end
  elseif #folders > 0 then
    table.insert(out, { id = "server-folder", title = "Server folder", route = "tankobon://go/server" })
  end
  if d.malId then
    table.insert(out, { id = "mal", title = "MyAnimeList",
                        url = "https://myanimelist.net/" .. (anime and "anime" or "manga") .. "/" .. num(d.malId) })
  end
  return out
end

function M.untilText(at, now)
  local s = at - now
  if s <= 0 then return "now" end
  local h = math.floor(s / 3600)
  local dd = math.floor(h / 24)
  if dd >= 1 then return "in " .. dd .. (dd == 1 and " day" or " days") end
  if h >= 1 then return "in " .. h .. " h" end
  return "in " .. math.max(1, math.floor(s / 60 + 0.5)) .. " min"
end

function M.facts(d, now)
  if not d then return "" end
  local bits = {}
  if type(d.score) == "number" then table.insert(bits, string.format("★ %.2f", d.score)) end
  if d.myStatus and d.myStatus ~= "" then table.insert(bits, (tostring(d.myStatus):gsub("_", " "))) end
  if type(d.myScore) == "number" and d.myScore > 0 then table.insert(bits, "your " .. num(d.myScore)) end
  if type(d.airing) == "table" and d.airing.at then
    table.insert(bits, (d.airing.episode and ("E" .. num(d.airing.episode)) or "Next") .. " " .. M.untilText(d.airing.at, now))
  end
  return table.concat(bits, " · ")
end

-- The hero's art: the backdrop or banner, else the big cover, else the cover. "" for none.
function M.heroArt(d)
  if not d then return "" end
  for _, k in { "backdrop", "banner", "coverLarge", "cover" } do
    if type(d[k]) == "string" and d[k] ~= "" then return d[k] end
  end
  return ""
end

-- The face's arg: "anime:-42" opens on that show, a tab id opens that tab.
function M.parseArg(arg)
  local s = trim(arg)
  if s == "" then return nil end
  if M.tabIndex(s) > 0 then return { tab = s } end
  local k, id = s:match("^(%a+):(%-?%d+)$")
  if k and (k == "anime" or k == "manga" or k == "novel" or k == "series") then
    return { kind = k == "series" and "manga" or k, id = tonumber(id) }
  end
  return nil
end

-- The next selectable row from i in direction d (wrapping), or 0.
function M.step(rows, i, d)
  local n = rows and #rows or 0
  if i < 1 and d > 0 then
    for j, r in rows or {} do
      if r.selectable then return j end
    end
    return 0
  end
  for k = 1, n do
    local j = ((i - 1 + d * k) % n) + 1
    if rows[j].selectable then return j end
  end
  return 0
end

-- ---- the face's search: one box for everything ----

-- Searching (text typed in the bar) -> list rows under section headers: Go to (an episode/chapter/volume target),
-- Library, Commands, MyAnimeList. `search` and `mal` are parsed answers (or nil while they run).
function M.searchList(text, search, mal, malKind)
  local t = trim(text)
  if t == "" then return {} end
  local out = {}
  local function section(title, rows)
    if #rows == 0 then return end
    table.insert(out, { key = "sec:" .. title, header = true, title = title, selectable = false })
    for _, r in rows do table.insert(out, r) end
  end
  local ok = search and not search.error
  local tg = ok and type(search.target) == "table" and search.target.route and search.target or nil
  if tg then
    section("Go to", { { key = "target:" .. tg.route, title = tg.label or "", note = "", route = tg.route, selectable = true,
                         show = { kind = tg.seriesKind == "anime" and "anime" or "manga", id = tg.seriesId } } })
  end
  local lib = {}
  if ok and isList(search.items) then
    for _, it in search.items do table.insert(lib, M.showRow(it)) end
  end
  section("Library", lib)
  local cmds = {}
  for _, c in slice(M.commandRows(t), 1, 4) do
    table.insert(cmds, { key = c.id, title = c.title, note = "Tankobon", route = c.route, selectable = true })
  end
  section("Commands", cmds)
  local mrows = {}
  if mal and not mal.error then
    for _, r in M.malRows(mal, malKind or "anime") do
      table.insert(mrows, { key = r.id, title = r.title, note = r.subtitle, route = r.route, url = r.url, selectable = true })
    end
  end
  section("MyAnimeList", mrows)
  if search and search.error and #out == 0 then
    local er = {}
    for _, r in M.errorRows(search, true) do
      table.insert(er, { key = r.id, title = r.title, note = r.subtitle, route = r.route, selectable = r.route ~= "" })
    end
    section("Tankobon", er)
  end
  return out
end

-- Whether to ask MyAnimeList too: "mal …" always, otherwise once the library has fewer than 3 matches.
function M.wantsMal(text, search)
  local t = trim(text)
  local lower = t:lower()
  if lower == "mal" or lower == "m" or lower:match("^mal%s") or lower:match("^m%s") then return true end
  if #t < 3 or not search or search.error then return false end
  return not isList(search.items) or #search.items < 3
end

-- ---- filter words: filter the whole library from the bar ----

M.KEYWORDS = {
  { words = { "tv" }, label = "TV", test = function(it) return it.format == "tv" end },
  { words = { "movie", "movies", "film" }, label = "Movie", test = function(it) return it.format == "movie" end },
  { words = { "ova" }, label = "OVA", test = function(it) return it.format == "ova" end },
  { words = { "ona" }, label = "ONA", test = function(it) return it.format == "ona" end },
  { words = { "special", "specials" }, label = "Special", test = function(it) return it.format == "special" end },
  { words = { "oneshot", "one-shot" }, label = "One-shot", test = function(it) return it.format == "oneshot" end },
  { words = { "novel", "novels", "ln" }, label = "Novel",
    test = function(it) return it.format == "novel" or it.kind == "novel" end },
  { words = { "anime" }, label = "Anime", test = function(it) return it.kind == "anime" end },
  { words = { "manga" }, label = "Manga", test = function(it) return it.kind == "manga" or it.format == "manga" end },
  { words = { "completed", "complete", "done" }, label = "Completed", test = function(it) return M.isComplete(it) end },
  { words = { "watching", "reading" }, label = "In progress",
    test = function(it) return type(it.progress) == "table" and (it.progress.done or 0) > 0 and not M.isComplete(it) end },
  { words = { "unstarted", "unwatched", "unread" }, label = "Not started",
    test = function(it)
      return type(it.progress) == "table" and (it.progress.total or 0) > 0 and (it.progress.done or 0) == 0
    end },
  { words = { "airing", "ongoing", "publishing" }, label = "Airing", test = function(it) return it.status == "airing" end },
  { words = { "finished", "ended" }, label = "Finished", test = function(it) return it.status == "finished" end },
  { words = { "upcoming" }, label = "Upcoming", test = function(it) return it.status == "upcoming" end },
}

-- The bar's text -> { filters, words }: whole words naming a filter, and what's left to match titles with.
function M.keywords(text)
  local filters, rest = {}, {}
  for _, w in words(text) do
    local k
    for _, x in M.KEYWORDS do
      if table.find(x.words, w:lower()) then
        k = x
        break
      end
    end
    if k then
      if not table.find(filters, k) then table.insert(filters, k) end
    else
      table.insert(rest, w)
    end
  end
  return { filters = filters, words = table.concat(rest, " ") }
end

function M.filterLibrary(items, k)
  local ws = words(k.words:lower())
  local out = {}
  for _, it in (items or {}) do
    local ok = true
    for _, f in k.filters do
      if not f.test(it) then
        ok = false
        break
      end
    end
    if ok then
      local title, sub = tostring(it.title or ""):lower(), tostring(it.subtitle or ""):lower()
      for _, w in ws do
        if not title:find(w, 1, true) and not sub:find(w, 1, true) then
          ok = false
          break
        end
      end
    end
    if ok then table.insert(out, it) end
  end
  return out
end

-- The filtered library as list rows under one header naming the filters.
function M.filteredList(items, k)
  local labels = {}
  for _, f in k.filters do table.insert(labels, f.label) end
  local out = { { key = "sec:filters", header = true, selectable = false, title = table.concat(labels, " · ") } }
  for _, it in M.filterLibrary(items, k) do table.insert(out, M.showRow(it)) end
  return out
end

-- Whether the bar's text filters the library (a filter word, and not "mal …" or ">…").
function M.filtering(text)
  local q = trim(text)
  if q == "" then return false end
  if #M.keywords(q).filters == 0 then return false end
  local m = M.mode(q, true).mode
  return m ~= "mal" and m ~= "commands"
end

return M
