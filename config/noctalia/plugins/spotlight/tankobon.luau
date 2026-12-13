--!nonstrict
-- ~ Tankobon, through `tankobon-query` (read-only JSON) and tankobon:// links (yomichi's plugins/tankobon/tankobon.js).
--   ~ typed into an empty search opens Tankobon's face (face.luau; layer.luau does that); backspacing to "~" lists
--                   Continue watching, then Continue reading (Enter resumes)
--   ~frieren        your library (s2e3, ch 27, vol 3 after a name jump to that episode or chapter first), then "Search
--                   MyAnimeList for …"; Enter opens the show's page (or plays / reads the target)
--   ~mal frieren    MyAnimeList ("mal manga …" for manga); Enter opens the MAL page in Tankobon, Ctrl+Enter
--                   myanimelist.net
--   ~> sync         Tankobon's commands and Settings pages
--   frieren        (no prefix) up to 3 library matches, never the Top Hit; "tankobon" also offers the face
--   Ctrl+Enter on a show opens the face on it; on other rows its other link (ctrlRoute) when it has one.
-- ../tankobon/open.sh hands a link to Tankobon (starting it if needed) and focuses its window.
local P = require("./tkpanel.luau")

local M = { id = "tankobon", section = "Tankobon", symbol = "~", hint = "Tankobon", emptyLists = true, global = true }

local BIN = noctalia.getenv("TANKOBON_QUERY") or noctalia.expandPath("~/.local/bin/tankobon-query")
local OPEN = noctalia.pluginDir() .. "/../tankobon/open.sh"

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

-- tkpanel's rows (tankobon.js's shapes) as Spotlight rows: id is what Enter opens.
local function asRow(r)
  local route = r.route
  if r.mal then route = "tankobon://mal/search?kind=anime&q=" .. noctalia.string.urlEncode(r.name) end
  return {
    id = route, title = r.title, subtitle = r.subtitle, icon = (r.icon ~= nil and r.icon ~= "") and r.icon or nil,
    glyph = r.mal and "search" or (r.target and (r.kind == "anime" and "device-tv" or "book")) or glyphFor(r.kind),
    kind = r.kind, itemId = r.itemId, alt = r.alt, ctrlRoute = r.ctrlRoute, score = r.score, noTop = r.noTop,
  }
end

local function rowsOf(list)
  local out = {}
  for _, r in list do table.insert(out, asRow(r)) end
  return out
end

local function continueRows(res)
  local out = rowsOf(P.continueRows(res))
  if #out == 0 then out[1] = hint("Nothing to continue", "Type a title to search your library", "device-tv") end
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
    -- the plain search: up to 3 library matches (never the Top Hit), and the face itself by name
    local face = {}
    local s = P.best(term, { "Tankobon" })
    if s >= 0.5 then
      face[1] = { id = "tankobon:face", title = "Tankobon", glyph = "books", face = "", score = s, noTop = true,
                  subtitle = "Your library: Continue, Anime, Manga, Folders, Calendar" }
    end
    local q = P.mode(term, false)
    if q.mode ~= "search" or not noctalia.fileExists(BIN) then
      done(face)
      return
    end
    noctalia.runAsync({ BIN, "search", q.text, "--limit", tostring(q.limit) }, guard(function(result)
      local ok, v = pcall(noctalia.json.decode, result.stdout or "")
      local res = P.parse(ok and v or nil)
      local out = res.error and {} or rowsOf(P.searchRows(res, q.text, false))   -- plain searches never nag
      for _, r in face do table.insert(out, r) end
      done(out)
    end))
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
    argv = { BIN, "search", q.text, "--limit", tostring(q.limit) }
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
      done(rowsOf(P.searchRows(res, q.text, true)))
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
  local route = (alt and row.ctrlRoute ~= nil and row.ctrlRoute ~= "") and row.ctrlRoute or row.id
  if not noctalia.fileExists(OPEN) then error("Tankobon's open.sh isn't at " .. OPEN, 0) end
  noctalia.runAsync({ OPEN, route })
  return nil
end

return M
