--!nonstrict
-- ~ : Tankobon, through `tankobon-query` (read-only JSON) and tankobon:// links, ported from tsukiyo's Spotlight
-- plugin (~/tsukiyo/spotlight/plugins/tankobon/tankobon.js).
--   ~               opens the Tankobon panel (panel.luau); backspacing to "~" lists Continue here, Enter resumes
--   ~frieren        your library (s2e3, ch 27, vol 3 after a name jump to that episode or chapter); Enter opens it
--   ~mal frieren    MyAnimeList ("mal manga ..." for manga); Enter opens the MAL page in Tankobon
--   ~> sync         Tankobon's commands and Settings pages
-- open.sh hands a link to Tankobon (starting it if needed) and focuses its window.

-- Answers only when the plain search starts with "~": no "/" needed (the provider has no prefix and joins the
-- global search). Anything else gets no rows from here.
local SYMBOL = "~"
local function strip(query)
  if query:sub(1, #SYMBOL) == SYMBOL then return query:sub(#SYMBOL + 1) end
  return nil
end

local BIN = noctalia.getenv("TANKOBON_QUERY") or noctalia.expandPath("~/.local/bin/tankobon-query")
local OPEN = noctalia.pluginDir() .. "/open.sh"

-- Tankobon's own commands (tankobon://go/..., tankobon://run/...), with extra words to match on.
local COMMANDS = {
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

local MAL_TYPES = { tv = "TV", ova = "OVA", ona = "ONA", movie = "Movie", special = "Special", tv_special = "TV Special",
                    music = "Music", manga = "Manga", novel = "Novel", light_novel = "Light novel",
                    one_shot = "One-shot", doujinshi = "Doujinshi", manhwa = "Manhwa", manhua = "Manhua", oel = "OEL" }

local function mode(text)
  if text == "" then return { mode = "continue" } end
  if text:sub(1, 1) == ">" then return { mode = "commands", text = noctalia.string.trim(text:sub(2)) } end
  local lower = text:lower()
  local rest = lower:match("^mal%s+(.*)$") or lower:match("^m%s+(.*)$")
  if lower == "mal" or lower == "m" then rest = "" end
  if rest then
    local orig = noctalia.string.trim(text:gsub("^%S+%s*", "", 1))
    local kind = "anime"
    local k, after = orig:match("^(%a+)%s*(.*)$")
    if k and (k:lower() == "anime" or k:lower() == "manga") then
      kind = k:lower()
      orig = after
    end
    return { mode = "mal", kind = kind, text = noctalia.string.trim(orig) }
  end
  return { mode = "search", text = text }
end

local function pageRoute(kind, id)
  return "tankobon://" .. (kind == "anime" and "anime" or "series") .. "/" .. tostring(id)
end

local function kindWord(kind)
  if kind == "anime" then return "Anime" elseif kind == "novel" then return "Novel" end
  return "Manga"
end

local function glyphFor(kind)
  return kind == "anime" and "device-tv" or "book"
end

local function itemRow(it, subtitle, route)
  return {
    id = route,
    title = it.title or "",
    subtitle = subtitle,
    icon = it.cover or nil,
    glyph = glyphFor(it.kind),
  }
end

local function searchSubtitle(it)
  local parts = {}
  if it.onServer then table.insert(parts, "On server") end
  table.insert(parts, kindWord(it.kind))
  if it.next and it.next.label then
    table.insert(parts, "Next: " .. it.next.label)
  elseif it.progress and it.progress.total then
    table.insert(parts, tostring(it.progress.done) .. " / " .. tostring(it.progress.total))
  end
  return table.concat(parts, " · ")
end

local function hint(title, subtitle, glyph)
  return { id = "", title = title, subtitle = subtitle or "", glyph = glyph or "alert-triangle" }
end

local function errorRow(err)
  local kind = err and err.kind or "missing"
  if kind == "missing" then
    return hint("Install Tankobon's query tool (tankobon-query)", "scripts/install-linux.sh desktop in the Tankobon repo")
  elseif kind == "version" then
    return hint("tankobon-query is a different version: reinstall Tankobon")
  elseif kind == "mal-not-set-up" then
    return { id = "tankobon://go/settings/myanimelist", title = "MyAnimeList isn't set up in Tankobon",
             subtitle = "Enter opens Settings › MyAnimeList in Tankobon", glyph = "alert-triangle" }
  end
  return hint((err and err.message ~= "" and err.message) or "Tankobon couldn't answer")
end

local function parse(stdout)
  local ok, v = pcall(noctalia.json.decode, stdout or "")
  if not ok or type(v) ~= "table" then return nil, { kind = "missing" } end
  if v.error then return nil, { kind = tostring(v.error.kind or ""), message = tostring(v.error.message or "") } end
  if v.v ~= 1 then return nil, { kind = "version" } end
  return v, nil
end

local function continueRows(res)
  local out = {}
  local function add(list, verb)
    for _, it in (list or {}) do
      local sub = (it.onServer and "On server · " or "") .. verb
      if it.next and it.next.label then sub = sub .. " · " .. it.next.label end
      local route = (it.next and it.next.route) or pageRoute(it.kind, it.id)
      table.insert(out, itemRow(it, sub, route))
    end
  end
  add(res.watching, "Continue watching")
  add(res.reading, "Continue reading")
  if #out == 0 then out[1] = hint("Nothing to continue", "Type a title to search your library", "device-tv") end
  return out
end

local function searchRows(res, text)
  local out = {}
  local items = res.items or {}
  local tg = res.target
  if tg and tg.route then
    local show
    for _, it in items do
      if it.id == tg.seriesId and ((it.kind == "anime") == (tg.seriesKind == "anime")) then show = it end
    end
    table.insert(out, {
      id = tg.route, title = tg.label or "", subtitle = show and show.title or "",
      icon = show and show.cover or nil, glyph = tg.kind == "episode" and "device-tv" or "book",
    })
  end
  for _, it in items do
    table.insert(out, itemRow(it, searchSubtitle(it), pageRoute(it.kind, it.id)))
  end
  table.insert(out, {
    id = "tankobon://mal/search?kind=anime&q=" .. noctalia.string.urlEncode(text),
    title = "Search MyAnimeList for “" .. text .. "”", subtitle = "Opens in Tankobon", glyph = "search",
  })
  return out
end

local function malRows(res, kind)
  local out = {}
  for _, it in (res.items or {}) do
    local parts = {}
    if it.type then table.insert(parts, MAL_TYPES[tostring(it.type):lower()] or tostring(it.type)) end
    if it.year then table.insert(parts, tostring(it.year)) end
    if type(it.score) == "number" then table.insert(parts, string.format("★ %.1f", it.score)) end
    if it.inLibrary then table.insert(parts, "In library") end
    local pic = type(it.picture) == "string" and it.picture or ""
    table.insert(out, {
      id = "tankobon://mal/" .. kind .. "/" .. tostring(it.malId), title = it.title or "",
      subtitle = table.concat(parts, " · "), icon = pic:sub(1, 1) == "/" and pic or nil, glyph = "search",
    })
  end
  if #out == 0 then out[1] = hint("Nothing on MyAnimeList for that", "", "search") end
  return out
end

local function commandRows(text)
  local out = {}
  for i, c in COMMANDS do
    local s = 1 - i * 0.001
    if text ~= "" then
      s = math.max(noctalia.fuzzyScore(text, c[1]) or 0, noctalia.fuzzyScore(text, c[3]) or 0)
    end
    if text == "" or s > 0 then
      table.insert(out, { id = "tankobon://" .. c[2], title = c[1], subtitle = "Tankobon", glyph = "terminal-2", score = s })
    end
  end
  table.sort(out, function(a, b) return a.score > b.score end)
  return out
end

-- "~" typed into an empty launcher opens the panel (panel.luau); backspacing down to "~" lists Continue as rows.
-- This provider sees every plain search, so the previous text says which of the two happened.
local lastQuery, lastAt = "", 0

function onQuery(query)
  local previous, previousAt = lastQuery, lastAt
  lastQuery, lastAt = query, os.time()
  local rest = strip(query)
  if not rest then
    launcher.setResults(query, {})
    return
  end
  local fresh = previous == "" or previous:sub(1, 1) ~= SYMBOL or os.time() - previousAt > 3
  if rest == "" and fresh then
    launcher.setResults(query, { hint("Opening Tankobon…", "", "device-tv") })
    noctalia.runAsync({ "noctalia", "msg", "panel-open", "yoake/tankobon:library" })
    return
  end
  local text = noctalia.string.trim(rest)
  local q = mode(text)
  if q.mode == "commands" then
    launcher.setResults(query, commandRows(q.text))
    return
  end
  if q.mode == "mal" and q.text == "" then
    launcher.setResults(query, { hint("Search MyAnimeList", "Type a title after “mal” (“mal manga …” for manga)", "search") })
    return
  end
  if not noctalia.fileExists(BIN) then
    launcher.setResults(query, { errorRow({ kind = "missing" }) })
    return
  end
  local argv
  if q.mode == "continue" then
    argv = { BIN, "continue", "--limit", "6" }
  elseif q.mode == "mal" then
    argv = { BIN, "mal", q.kind, q.text, "--limit", "8" }
    launcher.setResults(query, { hint("Searching MyAnimeList…", q.text, "search") })
  else
    argv = { BIN, "search", q.text, "--limit", "8" }
  end
  noctalia.runAsync(argv, function(result)
    local res, err = parse(result.stdout)
    if err then
      launcher.setResults(query, { errorRow(err) })
    elseif q.mode == "continue" then
      launcher.setResults(query, continueRows(res))
    elseif q.mode == "mal" then
      launcher.setResults(query, malRows(res, q.kind))
    else
      launcher.setResults(query, searchRows(res, q.text))
    end
  end)
end

function onActivate(id)
  if id == "" then
    launcher.setQuery("~")
    return
  end
  noctalia.runAsync({ OPEN, id })
end
