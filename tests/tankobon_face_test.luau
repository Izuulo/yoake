--!nonstrict
-- Spotlight's Tankobon face logic (config/noctalia/plugins/spotlight/tkpanel.luau), with the plain luau binary: the
-- cases of yomichi's plugins/tankobon/tests/panel.test.mjs and panel-v2.test.mjs, on the same fixtures.
-- Run: luau tests/tankobon_face_test.luau  (tests/run.sh runs it when luau is installed)
local P = require("../config/noctalia/plugins/spotlight/tkpanel")
local FX = require("./tankobon_fixtures")

local failures = 0
local function check(name, cond)
  if not cond then
    failures += 1
    print("FAIL: " .. name)
  end
end
local function eq(name, got, want)
  if got ~= want then
    failures += 1
    print("FAIL: " .. name .. ": got " .. tostring(got) .. ", want " .. tostring(want))
  end
end
local function map(list, f)
  local out = {}
  for i, x in list do out[i] = f(x, i) end
  return out
end
local function join(list) return table.concat(map(list, tostring), "|") end
local function title(r) return r.title end

-- tabs
do
  eq("continue call", join(P.tabCalls("/b/tq", "continue")[1]), "/b/tq|continue|--limit|30")
  eq("manga call", join(P.tabCalls("/b/tq", "manga")[1]), "/b/tq|library|manga|--sort|activity|--limit|300")
  eq("unknown tab", #P.tabCalls("/b/tq", "recent"), 0)
  eq("calendar call", join(P.tabCalls("/b/tq", "calendar")[1]), "/b/tq|calendar|--days|7")
  local f = P.tabCalls("/b/tq", "folders")
  eq("folders calls", join(f[1]) .. " " .. join(f[2]), "/b/tq|folders|anime /b/tq|folders|manga")
end

-- list: Anime and Manga
do
  local rows = P.listRows("manga", { FX["library-manga"] }, 0)
  eq("manga titles", join(map(rows, title)), "Berserk")
  eq("manga kind", rows[1].kind, "manga")
  eq("manga detailKind", rows[1].detailKind, "series")
  eq("manga note", rows[1].note, "Ch. 27 · p. 14")
  eq("progress note", P.listRows("anime", { FX["library-anime"] }, 0)[2].note, "0 / 4")
  eq("anime: every show, filed or not", join(map(P.listRows("anime", { FX["library-anime"] }, 0), title)),
     "Frieren: Beyond Journey's End|Frieren Specials|Your Name")
  eq("done flags", join(map(P.listRows("anime", { FX["library-anime"] }, 0), function(r) return r.done end)),
     "false|false|true")
  eq("error answer: no rows", #P.listRows("anime", { { error = { kind = "missing" } } }, 0), 0)
end

-- list: Continue
do
  local rows = P.listRows("continue", { FX.continue }, 0)
  eq("continue rows", join(map(rows, function(r) return r.title .. "=" .. (r.note or "") end)),
     "Anime=|Frieren: Beyond Journey's End=S2 E3 · 12:40 left|Manga=|Berserk=Ch. 27 · p. 14")
  eq("continue row selectable", rows[2].selectable, true)
  check("continue header not selectable", rows[1].header and not rows[1].selectable)
  local many = {}
  for i = 0, 7 do many[i + 1] = { kind = "anime", id = i, title = "A" .. i } end
  eq("5 of each kind", join(map(P.listRows("continue", { { v = 1, watching = many, reading = {} } }, 0), title)),
     "Anime|A0|A1|A2|A3|A4")
  eq("empty kind skipped", join(map(P.listRows("continue", { { v = 1, watching = {},
     reading = { { kind = "manga", id = 1, title = "M" } } } }, 0), title)), "Manga|M")
end

-- list: Calendar
do
  local now = os.time({ year = 2026, month = 12, day = 6, hour = 12 })
  local rows = P.listRows("calendar", { FX.calendar }, now)
  eq("calendar rows", join(map(rows, function(r) return r.header and ("# " .. r.title) or r.title end)),
     "# Today|Frieren: Beyond Journey's End|# Tue 8 Dec|Dandadan")
  eq("day header not selectable", rows[1].selectable, false)
  check("calendar note with auto-get", rows[2].note:match("^E13 · %d%d:%d%d · auto%-get$") ~= nil)
  check("calendar note", rows[4].note:match("^E5 · %d%d:%d%d$") ~= nil)
  eq("tomorrow", P.dayTitle("2026-12-07", now), "Tomorrow")
end

-- folders
do
  local manga = { v = 1, folders = {
    { id = 1, name = "Frieren", count = 1, covers = { "/covers/manga.webp" },
      items = { { kind = "manga", id = 9, title = "Frieren (manga)" } } },
    { id = 5, name = "Seinen", count = 2, covers = {}, items = {} } } }
  local rows = P.listRows("folders", { FX["folders-anime"], manga }, 0)
  eq("folders merged", join(map(rows, title)), "Frieren|Empty|Seinen")
  eq("folder key", rows[1].key, "folder:1")
  eq("folder id", rows[1].folder.id, 1)
  eq("folder covers", join(rows[1].covers), "/covers/specials.webp|/covers/manga.webp")
  eq("folder note", rows[1].note, "2 shows")
  eq("empty folder note", rows[2].note, "Empty")
  local open = P.listRows("folders", { FX["folders-anime"], manga }, 0, 1)
  eq("open folder", join(map(open, title)), "Frieren|Frieren Specials|Frieren (manga)")
  check("open folder back header", open[1].header and open[1].back and not open[1].selectable)
  eq("missing folder", #P.listRows("folders", { FX["folders-anime"], FX["folders-manga"] }, 0, 9), 0)
  eq("old Tankobon: no folders", #P.listRows("folders", { { error = { kind = "usage" } }, { error = { kind = "usage" } } }, 0), 0)
end

-- the show
do
  local d = FX["detail-anime"].item
  local a = P.actions({ kind = "anime", id = -42 }, d)
  eq("actions", join(map(a, title)), "Play S2 E3 · 12:40 left|Show page|Get…|Folder|MyAnimeList")
  eq("resume route", a[1].route, "tankobon://resume/anime/-42")
  eq("page route", a[2].route, "tankobon://anime/-42")
  eq("get route", a[3].route, "tankobon://get/anime/-42")
  eq("folder path", a[4].path, "/home/u/Videos/Frieren")
  eq("mal url", a[5].url, "https://myanimelist.net/anime/52991")
  local m = P.actions({ kind = "manga", id = 7 }, { malId = 2, folders = { { name = "Server", path = "/srv/x", here = false } } })
  eq("manga actions", join(map(m, title)), "Show page|Get…|Server folder|MyAnimeList")
  eq("series page", m[1].route, "tankobon://series/7")
  eq("server folder", m[3].route, "tankobon://go/server")
  eq("manga mal", m[4].url, "https://myanimelist.net/manga/2")
  local now = 1796600000 - 2 * 86400 - 60
  eq("facts", P.facts(d, now), "★ 9.30 · watching · your 10 · E13 in 2 days")
  eq("no facts", P.facts({}, now), "")
  eq("hero backdrop", P.heroArt({ backdrop = "/b.webp", banner = "/a.webp", cover = "/c.webp" }), "/b.webp")
  eq("hero banner", P.heroArt({ banner = "/a.webp" }), "/a.webp")
  eq("hero big cover", P.heroArt({ coverLarge = "/l.webp", cover = "/c.webp" }), "/l.webp")
  eq("hero none", P.heroArt(nil), "")
end

-- arg, step
do
  local a = P.parseArg("anime:-42")
  check("arg anime", a.kind == "anime" and a.id == -42)
  check("arg manga", P.parseArg("manga:7").kind == "manga")
  check("arg series is manga", P.parseArg("series:7").kind == "manga")
  eq("arg tab", P.parseArg("calendar").tab, "calendar")
  eq("arg junk", P.parseArg("anime:x"), nil)
  eq("arg empty", P.parseArg(""), nil)
  local rows = { { selectable = false }, { selectable = true }, { selectable = false }, { selectable = true } }
  eq("step down", P.step(rows, 2, 1), 4)
  eq("step wraps", P.step(rows, 4, 1), 2)
  eq("step up wraps", P.step(rows, 2, -1), 4)
  eq("step from none", P.step(rows, 0, 1), 2)
  eq("step empty", P.step({}, 1, 1), 0)
end

-- the face's search
do
  local rows = P.searchList("frieren s2e3", FX.search, FX.mal, "anime")
  local heads = {}
  for _, r in rows do
    if r.header then table.insert(heads, r.title) end
  end
  eq("search sections", join(heads), "Go to|Library|MyAnimeList")
  eq("target route", rows[2].route, "tankobon://watch/1234")
  check("target show", rows[2].show.kind == "anime" and rows[2].show.id == -42)
  eq("library row key", rows[4].key, "anime:-42")
  local malAt
  for i, r in rows do
    if r.title == "MyAnimeList" then malAt = i end
  end
  eq("mal route", rows[malAt + 1].route, "tankobon://mal/anime/52991")
  eq("mal url", rows[malAt + 1].url, "https://myanimelist.net/anime/52991")
  local cmds = P.searchList("sync", { v = 1, items = {} }, nil)
  eq("commands section", cmds[1].title .. "|" .. cmds[2].title, "Commands|Sync now")
  eq("blank search", #P.searchList("  ", nil, nil), 0)
  eq("no junk commands for a title", #P.searchList("frieren", FX.search, nil), 3 + #FX.search.items)
  local miss = P.searchList("zzzz", { error = { kind = "missing", message = "" } }, nil)
  check("missing tool row", miss[2].title:find("tankobon-query", 1, true) ~= nil)
  eq("wants mal: asked", P.wantsMal("mal frieren", nil), true)
  eq("wants mal: enough library", P.wantsMal("frieren", FX.search), false)
  eq("wants mal: thin library", P.wantsMal("frieren", { v = 1, items = {} }), true)
  eq("wants mal: short", P.wantsMal("fr", { v = 1, items = {} }), false)
end

-- modes (tankobon.js)
do
  eq("continue mode", P.mode("", true).mode, "continue")
  local c = P.mode("> sync", true)
  check("commands mode", c.mode == "commands" and c.text == "sync")
  local m = P.mode("mal manga berserk", true)
  check("mal manga", m.mode == "mal" and m.kind == "manga" and m.text == "berserk")
  local m2 = P.mode("m frieren", true)
  check("m frieren", m2.mode == "mal" and m2.kind == "anime" and m2.text == "frieren")
  eq("mal alone", P.mode("mal", true).text, "")
  eq("malice is a search", P.mode("malice", true).mode, "search")
  eq("mangaka stays the text", P.mode("mal mangaka", true).text, "mangaka")
  eq("unprefixed short", P.mode("fr", false).mode, "none")
  eq("unprefixed", P.mode("frieren", false).limit, 3)
  eq("name of s2e3", P.nameOnly("frieren s2e3"), "frieren")
  eq("name of ch 27.5", P.nameOnly("Berserk ch 27.5"), "Berserk")
  eq("name of vol 3", P.nameOnly("berserk vol. 3"), "berserk")
  eq("name of season 2 ep 3", P.nameOnly("frieren season 2 ep 3"), "frieren")
  eq("name of a number", P.nameOnly("kaiju 8"), "kaiju")
  eq("name alone", P.nameOnly("frieren"), "frieren")
  eq("only a target", P.nameOnly("3"), "3")
  eq("mal type", P.malType("light_novel"), "Light novel")
  eq("mal type unknown", P.malType("radio_drama"), "Radio drama")
end

-- filter words
do
  local k = P.keywords("tv completed frieren")
  eq("filters", join(map(k.filters, function(f) return f.label end)), "TV|Completed")
  eq("words", k.words, "frieren")
  eq("Movie", P.keywords("Movie").filters[1].label, "Movie")
  eq("no filter", #P.keywords("frieren").filters, 0)
  eq("whole words only", #P.keywords("tvs").filters, 0)
  local items = table.clone(FX["library-anime"].items)
  for _, it in FX["library-manga"].items do table.insert(items, it) end
  local function t(q) return join(map(P.filterLibrary(items, P.keywords(q)), title)) end
  eq("movie", t("movie"), "Your Name")
  eq("completed", t("completed"), "Your Name")
  eq("tv", t("tv"), "Frieren: Beyond Journey's End")
  eq("airing", t("airing"), "Frieren: Beyond Journey's End|Berserk")
  eq("airing manga", t("airing manga"), "Berserk")
  eq("watching", t("watching"), "Frieren: Beyond Journey's End|Berserk")
  eq("unstarted", t("unstarted"), "Frieren Specials")
  eq("finished kimi", t("finished kimi"), "Your Name")
  eq("movie tv", t("movie tv"), "")
  local rows = P.filteredList(FX["library-anime"].items, P.keywords("completed"))
  check("filtered header", rows[1].header and rows[1].title == "Completed")
  check("filtered row", rows[2].title == "Your Name" and rows[2].done)
  eq("filtered empty", join(map(P.filteredList({}, P.keywords("movie")), title)), "Movie")
  eq("filtering", P.filtering("tv frieren"), true)
  eq("not filtering mal", P.filtering("mal tv"), false)
  eq("not filtering a title", P.filtering("frieren"), false)
end

-- volumes
do
  local L = P.mangaLayout(FX["contents-manga-long"], false)
  eq("blocks", join(map(L.blocks, function(b) return b.type .. ":" .. b.label end)),
     "folded:Volumes 1–2|volume:Volume 3|volume:Volume 4|volume:Chapters")
  local f = L.blocks[1]
  eq("folded note", f.note, "2 volumes read · 6 chapters")
  eq("folded covers", join(f.covers), "/vol/1.webp|/vol/2.webp")
  local v3 = L.blocks[2]
  eq("v3 note", v3.note, "Chapters 7–10 · 2 of 4 read")
  eq("v3 cover", v3.cover, "/vol/3.webp")
  eq("v3 cells", #v3.cells, 4)
  local c = L.cells[v3.cells[3]]
  eq("cell label", c.label, "Chapter 9")
  eq("cell note", c.note, "Page 6 of 20")
  eq("cell state", c.state, "in_progress")
  check("cell place", c.row == 0 and c.col == 2)
  eq("second row", L.cells[v3.cells[4]].row, 1)
  eq("read cell", L.cells[v3.cells[1]].done, true)
  eq("pages note", L.cells[v3.cells[1]].note, "20 pages")
  eq("folded cell", L.cells[f.cells[1]].folded, true)
  local U = P.mangaLayout(FX["contents-manga-long"], true)
  eq("unfolded", join(map(U.blocks, function(b) return b.label end)), "Volume 1|Volume 2|Volume 3|Volume 4|Chapters")
  local S = P.mangaLayout(FX["contents-manga"], false)
  eq("one read volume isn't folded", join(map(S.blocks, function(b) return b.label end)), "Vol. 1|Vol. 2|Chapters")
  eq("start on the chapter you're in", S.cells[P.gridStart(S)].label, "Ch. 5")
  eq("loose range", S.blocks[3].note, "Chapter 27.5 · Unread")
  eq("long start", L.cells[P.gridStart(L)].label, "Chapter 9")
  local function at(label)
    for i, x in L.cells do
      if x.label == label then return i end
    end
    return 0
  end
  local function lab(i) return i < 1 and i or L.cells[i].label end
  eq("right", lab(P.gridMove(L, at("Chapter 7"), "right")), "Chapter 8")
  eq("down a short row", lab(P.gridMove(L, at("Chapter 9"), "down")), "Chapter 10")
  eq("down into the next volume", lab(P.gridMove(L, at("Chapter 10"), "down")), "Chapter 11")
  eq("up", lab(P.gridMove(L, at("Chapter 10"), "up")), "Chapter 7")
  eq("up into the folded row", L.cells[P.gridMove(L, at("Chapter 7"), "up")].folded, true)
  eq("left out of the grid", P.gridMove(L, 1, "left"), 0)
  eq("up at the top", P.gridMove(L, 1, "up"), 1)
  eq("down at the end", P.gridMove(L, #L.cells, "down"), #L.cells)
end

-- seasons
do
  local c = FX["contents-anime"]
  eq("season tabs", join(map(P.seasonTabs(c), function(s) return s.key .. "/" .. s.label .. "/" .. tostring(s.done) end)),
     "s1/Season 1/true|s2/Season 2/false|extras/Extras/false")
  eq("default season", P.defaultSeason(c), "s2")
  eq("no seasons", P.defaultSeason({ v = 1, seasons = {} }), "")
  local rows = P.episodeRows(c, "s2")
  eq("episodes", join(map(rows, function(r) return r.label end)), "Episode 1|Episode 3|Episode 4")
  eq("thumb", rows[1].thumb, "/thumbs/201.webp")
  eq("watched", rows[1].done, true)
  eq("left", rows[2].note, "12:40 left")
  eq("current", rows[2].current, true)
  check("progress", math.abs(rows[2].progress - 680 / 1440) < 1e-9)
  eq("no progress", rows[1].progress, 0)
  eq("no thumb", rows[3].thumb, "")
  eq("missing", rows[3].note, "Missing")
  eq("episode start", P.episodeStart(rows), 2)
  eq("extras", P.episodeRows(c, "extras")[1].label, "OP")
  eq("start of nothing", P.episodeStart({}), 0)
  eq("clock", P.clock(1420.064), "23:40")
  eq("clock hours", P.clock(3725), "1:02:05")
end

-- tankobon.js: parse, rows, commands, matching, countdowns
do
  eq("parse: no JSON", P.parse(nil).error.kind, "missing")
  eq("parse: other version", P.parse({ v = 2, items = {} }).error.kind, "version")
  local e = P.parse({ v = 1, error = { kind = "offline", message = "No network" } })
  check("parse: an error object", e.error.kind == "offline" and e.error.message == "No network")
  eq("parse: an answer", #P.parse({ v = 1, items = {} }).items, 0)
  eq("page: anime", P.pageRoute({ kind = "anime", id = -42 }), "tankobon://anime/-42")
  eq("page: novel", P.pageRoute({ kind = "novel", id = 9 }), "tankobon://series/9")

  local rows = P.searchRows(FX.search, "frieren s2e3", true)
  eq("target first", rows[1].title, "Play S2 E3 · The Land Where Souls Rest")
  eq("target route", rows[1].route, "tankobon://watch/1234")
  eq("target ctrl", rows[1].ctrlRoute, "tankobon://anime/-42")
  check("target on top", not rows[1].noTop)
  local show
  for _, r in rows do
    if r.id == "tankobon:anime:-42" then show = r end
  end
  eq("show route", show.route, "tankobon://anime/-42")
  eq("show ctrl", show.ctrlRoute, "tankobon://resume/anime/-42")
  eq("show icon", show.icon, "/home/u/.local/share/dev.tankobon.app/thumbs/ab.webp")
  eq("show subtitle", show.subtitle, "On server · Anime · Next: S2 E3 · 12:40 left")
  check("target above show", rows[1].score > show.score)
  check("mal search last", rows[#rows].mal and rows[#rows].name == "frieren" and rows[#rows].noTop)
  for _, r in rows do
    if r.id == "tankobon:manga:7" then
      eq("manga ctrl", r.ctrlRoute, "tankobon://series/7")
      eq("manga subtitle", r.subtitle, "Manga · 3 / 10")
    end
  end

  local plain = P.searchRows(FX.search, "frieren", false)
  check("plain: at most 3", #plain <= 3 and #plain > 0)
  local target
  for _, r in plain do
    check("plain: never Top Hit", r.noTop)
    check("plain: real matches only", r.score >= 0.5)
    check("plain: no MAL row", not r.mal and r.title ~= "Nothing Alike")
    if r.id:sub(1, 16) == "tankobon:target:" then target = r end
  end
  if target then
    for _, r in plain do check("plain: target above its show", r == target or r.score < target.score) end
  end
  eq("plain: an error is nothing", #P.searchRows({ error = { kind = "missing" } }, "frieren", false), 0)

  local cont = P.continueRows(FX.continue)
  eq("continue ids", cont[1].id .. "|" .. cont[2].id, "tankobon:anime:-42|tankobon:manga:7")
  eq("continue resumes", cont[1].route, "tankobon://resume/anime/-42")
  eq("continue ctrl page", cont[1].ctrlRoute, "tankobon://anime/-42")
  eq("continue watching", cont[1].subtitle, "On server · Continue watching · S2 E3 · 12:40 left")
  eq("continue reading", cont[2].subtitle, "Continue reading · Ch. 27 · p. 14")
  check("continue order", cont[1].score > cont[2].score)

  local mal = P.malRows(FX.mal, "anime")
  eq("mal route", mal[1].route, "tankobon://mal/anime/52991")
  eq("mal subtitle", mal[1].subtitle, "TV · 2023 · ★ 9.3 · In library")
  eq("mal offline", mal[2].subtitle, "Movie · 2024 · Offline")
  eq("mal type one-shot", P.malType("one_shot"), "One-shot")
  eq("mal type kept", P.malType("Movie"), "Movie")
  eq("mal type none", P.malType(nil), "")

  local all = P.commandRows("")
  check("all commands, in order", all[1].title == "Sync now" and #all > 10)
  eq("sync", P.commandRows("sync")[1].route, "tankobon://run/sync-now")
  eq("online", P.commandRows("online")[1].route, "tankobon://go/settings/online-details")
  eq("no command", #P.commandRows("zzzz"), 0)
  eq("error weird", P.errorRows({ error = { kind = "weird", message = "Something odd" } }, true)[1].title, "Something odd")
  eq("error plain", #P.errorRows({ error = { kind = "offline", message = "x" } }, false), 0)

  eq("score exact", P.score("frieren", "Frieren"), 1)
  check("score prefix", P.score("fri", "Frieren") > 0.9)
  check("score word start", math.abs(P.score("journey", "Frieren: Beyond Journey") - (0.75 + 0.05 * 7 / 23)) < 1e-9)
  eq("score initials", P.score("fbj", "Frieren Beyond Journey"), 0.7)
  check("score substring", P.score("ieren", "frieren") >= 0.55 and P.score("ieren", "frieren") < 0.7)
  check("score subsequence", P.score("frn", "frieren") > 0 and P.score("frn", "frieren") <= 0.4)
  eq("score none", P.score("xyz", "frieren"), 0)
  eq("best: later fields count 0.8", P.best("frieren", { "Sousou", "Frieren" }), 0.8)

  eq("until now", P.untilText(100, 200), "now")
  eq("until days", P.untilText(1000 + 2 * 86400 + 60, 1000), "in 2 days")
  eq("until a day", P.untilText(1000 + 86400, 1000), "in 1 day")
  eq("until hours", P.untilText(1000 + 3 * 3600 + 5, 1000), "in 3 h")
  eq("until minutes", P.untilText(1000 + 90, 1000), "in 2 min")
end

if failures > 0 then
  print(failures .. " failure(s)")
  error("tankobon face tests failed")
end
print("tankobon face: ok")
