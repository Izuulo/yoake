--!nonstrict
-- ~ Tankobon, through `tankobon-query` (read-only JSON) and tankobon:// links (yomichi's plugins/tankobon/tankobon.js).
--   ~ typed into an empty search opens Tankobon's face (face.luau; layer.luau does that); backspacing to "~" lists
--                   Continue watching, then Continue reading (Enter resumes)
--   ~frieren        your library (s2e3, ch 27, vol 3 after a name jump to that episode or chapter first), then "Search
--                   MyAnimeList for …"; Enter opens the show's page (or plays / reads the target)
--   ~mal frieren    MyAnimeList ("mal manga …" for manga); Enter opens the MAL page in Tankobon, Ctrl+Enter
--                   myanimelist.net
--   ~> sync         Tankobon's commands and Settings pages
--   Ctrl+Enter on a show opens the face on it. "tankobon" in the plain search offers the face too.
-- ../tankobon/open.sh hands a link to Tankobon (starting it if needed) and focuses its window.
local P = require("./tkpanel.luau")

local M = { id = "tankobon", section = "Tankobon", symbol = "~", hint = "Tankobon", emptyLists = true, global = true }

local BIN = noctalia.getenv("TANKOBON_QUERY") or noctalia.expandPath("~/.local/bin/tankobon-query")
local OPEN = noctalia.pluginDir() .. "/../tankobon/open.sh"

local function kindWord(kind)
  if kind == "anime" then return "Anime" elseif kind == "novel" then return "Novel" end
  return "Manga"
end

local function glyphFor(kind)
  return kind == "anime" and "device-tv" or "book"
end

local function hint(title, subtitle, glyph)
  return { id = "", title = title, subtitle = subtitle or "", glyph = glyph or "alert-triangle" }
end

local function errorRow(res)
  local r = P.errorRows(res, true)[1]
  if not r then return hint("Tankobon couldn't answer") end
  if r.route ~= "" then
    return { id = r.route, title = r.title, subtitle = r.subtitle, glyph = "alert-triangle", noTop = true }
  end
  return hint(r.title, r.subtitle)
end

-- A library show: Enter opens its page (or `route`), Ctrl+Enter the face on it.
local function itemRow(it, subtitle, route)
  return {
    id = route or P.pageRoute(it), title = it.title or "", subtitle = subtitle, icon = it.cover or nil,
    glyph = glyphFor(it.kind), kind = it.kind, itemId = it.id, alt = it.subtitle or "",
  }
end

local function searchSubtitle(it)
  local parts = {}
  if it.onServer then table.insert(parts, "On server") end
  table.insert(parts, kindWord(it.kind))
  if type(it.next) == "table" and it.next.label then
    table.insert(parts, "Next: " .. it.next.label)
  elseif type(it.progress) == "table" and it.progress.total and it.progress.total ~= 0 then
    table.insert(parts, P.num(it.progress.done or 0) .. " / " .. P.num(it.progress.total))
  end
  return table.concat(parts, " · ")
end

local function continueRows(res)
  local out = {}
  local function add(list, verb)
    for _, it in (list or {}) do
      local sub = (it.onServer and "On server · " or "") .. verb
      if type(it.next) == "table" and it.next.label then sub = sub .. " · " .. it.next.label end
      table.insert(out, itemRow(it, sub, type(it.next) == "table" and it.next.route or nil))
    end
  end
  add(res.watching, "Continue watching")
  add(res.reading, "Continue reading")
  if #out == 0 then out[1] = hint("Nothing to continue", "Type a title to search your library", "device-tv") end
  return out
end

local function searchRows(res, text)
  local out = {}
  local items = type(res.items) == "table" and res.items or {}
  local tg = res.target
  if type(tg) == "table" and tg.route then
    local show
    for _, it in items do
      if it.id == tg.seriesId and ((it.kind == "anime") == (tg.seriesKind == "anime")) then show = it end
    end
    table.insert(out, {
      id = tg.route, title = tg.label or "", subtitle = show and show.title or "",
      icon = show and show.cover or nil, glyph = tg.kind == "episode" and "device-tv" or "book",
      kind = tg.seriesKind == "anime" and "anime" or "manga", itemId = tg.seriesId,
    })
  end
  for _, it in items do table.insert(out, itemRow(it, searchSubtitle(it))) end
  local name = P.nameOnly(text)
  if name ~= "" then
    table.insert(out, {
      id = "tankobon://mal/search?kind=anime&q=" .. noctalia.string.urlEncode(name),
      title = "Search MyAnimeList for “" .. name .. "”", subtitle = "Opens in Tankobon", glyph = "search", noTop = true,
    })
  end
  return out
end

local function malRows(res, kind)
  local out = {}
  for _, r in P.malRows(res, kind) do
    local pic = r.picture
    table.insert(out, { id = r.route, title = r.title, subtitle = r.subtitle, glyph = "search",
                        icon = pic:sub(1, 1) == "/" and pic or nil, picture = pic, malId = r.malId, url = r.url })
  end
  if #out == 0 then out[1] = hint("Nothing on MyAnimeList for that", "", "search") end
  return out
end

local function commandRows(text)
  local out = {}
  for _, c in P.commandRows(text) do
    table.insert(out, { id = c.route, title = c.title, subtitle = "Tankobon", glyph = "terminal-2", score = c.score })
  end
  return out
end

function M.query(term, done, prefixed, guard)
  if not prefixed then
    -- the plain search: the face itself, by name (never the Top Hit: the Tankobon app keeps that)
    local s = P.best(term, { "Tankobon", "library anime manga" })
    if s >= 0.5 then
      done({ { id = "tankobon:face", title = "Tankobon", subtitle = "Your library: Continue, Anime, Manga, Folders, Calendar",
               glyph = "books", face = "", score = s, noTop = true } })
    else
      done({})
    end
    return
  end
  local q = P.mode(term, true)
  if q.mode == "commands" then
    done(commandRows(q.text))
    return
  end
  if q.mode == "mal" and q.text == "" then
    done({ hint("Search MyAnimeList", "Type a title after “mal” (“mal manga …” for manga)", "search") })
    return
  end
  if not noctalia.fileExists(BIN) then
    done({ errorRow({ error = { kind = "missing" } }) })
    return
  end
  local argv
  if q.mode == "continue" then
    argv = { BIN, "continue", "--limit", "6" }
  elseif q.mode == "mal" then
    argv = { BIN, "mal", q.kind, q.text, "--limit", "8" }
    done({ hint("Searching MyAnimeList…", q.text, "search") })
  else
    argv = { BIN, "search", q.text, "--limit", "8" }
  end
  -- tankobon-query takes no "--": a term that is exactly "--limit" or starts with "--" gets its usage error as a row; a single "-" is fine
  noctalia.runAsync(argv, guard(function(result)
    local ok, v = pcall(noctalia.json.decode, result.stdout or "")
    local res = P.parse(ok and v or nil)
    if res.error then
      done({ errorRow(res) })
    elseif q.mode == "continue" then
      done(continueRows(res))
    elseif q.mode == "mal" then
      done(malRows(res, q.kind))
    else
      done(searchRows(res, q.text))
    end
  end))
end

-- Enter: the row's link. Ctrl+Enter: the face on a show (layer.luau opens it from the { face } answer), myanimelist.net
-- for a MyAnimeList result.
function M.activate(row, alt)
  if row.face ~= nil then return { face = row.face } end
  if alt and row.kind ~= nil and row.itemId ~= nil then
    return { face = (row.kind == "anime" and "anime:" or "manga:") .. P.num(row.itemId) }
  end
  if alt and row.url then
    noctalia.runAsync({ "xdg-open", row.url })
    return nil
  end
  if not noctalia.fileExists(OPEN) then error("Tankobon's open.sh isn't at " .. OPEN, 0) end
  noctalia.runAsync({ OPEN, row.id })
  return nil
end

return M
