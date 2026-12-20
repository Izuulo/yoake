--!nonstrict
-- Streamless in Spotlight (config/noctalia/plugins/spotlight/slpanel.luau): formatting, # / #name / #> rows and the
-- plain search, on streamless-query's JSON shapes. Run: tests/luau-run.sh tests/streamless_test.luau
local S = require("../config/noctalia/plugins/spotlight/slpanel")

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

local function ch(login, live, viewers, game)
  return { login = login, name = login:sub(1, 1):upper() .. login:sub(2), live = live, viewers = viewers or 0,
           game = game or "", title = "a stream", uptime = live and 11100 or 0,
           avatar = "/cache/avatars/" .. login .. ".img", thumbnail = live and ("/cache/thumbnails/" .. login .. ".jpg") or "",
           link = "streamless://channel/" .. login, web = "https://www.twitch.tv/" .. login }
end

-- formatting
eq("viewers small", S.viewers(950), "950")
eq("viewers 1.2K", S.viewers(1234), "1.2K")
eq("viewers 1K", S.viewers(1000), "1K")
eq("viewers 24K", S.viewers(24034), "24K")
eq("viewers 1.3M", S.viewers(1350000), "1.3M")
eq("uptime minutes", S.uptime(42 * 60), "42m")
eq("uptime hours", S.uptime(3 * 3600 + 5 * 60), "3h 05m")
eq("uptime none", S.uptime(0), "")
eq("subtitle live", S.subtitle(ch("alpha", true, 1234, "Elden Ring")), "Elden Ring · 1.2K · 3h 05m")
eq("subtitle no game", S.subtitle(ch("alpha", true, 5)), "5 · 3h 05m")
eq("subtitle offline", S.subtitle(ch("alpha", false)), "Offline")

-- a row
do
  local r = S.row(ch("alpha", true, 10))
  eq("row id is the link", r.id, "streamless://channel/alpha")
  eq("row icon is the avatar file", r.icon, "/cache/avatars/alpha.img")
  eq("row title", r.title, "Alpha")
  check("row carries the preview's bits", r.live and r.thumbnail == "/cache/thumbnails/alpha.jpg" and r.streamTitle == "a stream")
  eq("row alt", r.altHint, "Open on twitch.tv")
  local bare = S.row({ login = "x", live = false, avatar = "" })
  eq("no avatar: no icon", bare.icon, nil)
  eq("no link: built", bare.id, "streamless://channel/x")
end

-- modes
eq("# alone", S.mode("").mode, "follows")
eq("#> commands", S.mode(">fol").mode, "commands")
eq("#> text", S.mode("> fol").text, "fol")
eq("#name", S.mode(" kit ").text, "kit")

-- # : live first in the given order, then offline, capped
do
  local list = { ch("big", true, 900), ch("small", true, 5), ch("off1", false), ch("off2", false), ch("off3", false) }
  local rows = S.followRows(list, 2)
  eq("follows count", #rows, 4)
  eq("follows live first", rows[1].login, "big")
  eq("follows offline after", rows[3].login, "off1")
  eq("follows empty", #S.followRows({}, 5), 0)
end

-- #name: matches best first, live ahead on a tie, then the search row
do
  local list = { ch("kitsune", false), ch("kitty", true, 50), ch("zed", true, 99, "Elden Ring") }
  local rows = S.filterRows(list, "kit", 8)
  eq("filter count (2 + search)", #rows, 3)
  eq("filter live ahead", rows[1].login, "kitty")
  eq("filter search last", rows[3].id, "streamless://search?q=kit")
  check("search row isn't a top hit", rows[3].noTop == true)
  local byGame = S.filterRows(list, "elden", 8)
  eq("filter by a live channel's game", byGame[1].login, "zed")
  eq("search encodes", S.searchRow("elden ring").id, "streamless://search?q=elden%20ring")
end

-- plain search: live only, max 3, never top
do
  local list = { ch("kitA", true, 1), ch("kitb", true, 2), ch("kitc", true, 3), ch("kitd", true, 4), ch("kitoff", false) }
  local rows = S.plainRows(list, "kit")
  eq("plain max 3", #rows, 3)
  check("plain never top", rows[1].noTop == true)
  for _, r in rows do check("plain live only", r.live) end
  eq("plain needs 2 chars", #S.plainRows(list, "k"), 0)
end

-- commands
do
  local all = S.commandRows("")
  eq("all commands", #all, #S.COMMANDS)
  eq("open command id", all[1].id, "streamless:")
  local f = S.commandRows("follow")
  eq("filtered command", f[1] and f[1].id, "streamless://following")
  local st = S.commandRows("settings")
  eq("settings command", st[1] and st[1].id, "streamless://settings")
end

-- parse
check("parse channels", #S.parse({ channels = { ch("a", true) } }).channels == 1)
eq("parse error", S.parse({ error = { kind = "login", message = "Log in" } }).error.kind, "login")
check("parse junk", S.parse("nope").error ~= nil)
eq("missing binary row", S.errorRow({ kind = "missing" }).title, "streamless-query isn't installed")

-- # with history: live follows, recently watched (channels not listed live, unfinished videos), offline follows
do
  local follows = { ch("alpha", true, 500), ch("bravo", false), ch("charlie", false) }
  local recent = {
    { kind = "channel", login = "alpha", name = "Alpha", live = true, link = "streamless://channel/alpha" },
    { kind = "video", id = "123", title = "a long vod", name = "Bravo", left = 3 * 3600 + 5 * 60,
      link = "streamless://video/123", web = "https://www.twitch.tv/videos/123" },
    { kind = "channel", login = "bravo", name = "Bravo", live = false, link = "streamless://channel/bravo" },
    { kind = "channel", login = "delta", name = "Delta", live = false, link = "streamless://channel/delta" },
  }
  local rows = S.homeRows(follows, recent, 10, 6)
  eq("home count", #rows, 5)
  eq("home live first", rows[1].id, "streamless://channel/alpha")
  eq("home video", rows[2].id, "streamless://video/123")
  eq("home video subtitle", rows[2].subtitle, "Bravo · 3h 05m left")
  eq("home video glyph", rows[2].glyph, "player-play")
  eq("home recent channel", rows[3].id, "streamless://channel/bravo")
  eq("home recent subtitle", rows[3].subtitle, "Recently watched")
  eq("home non-follow", rows[4].id, "streamless://channel/delta")
  eq("home offline follow last", rows[5].id, "streamless://channel/charlie")
  eq("home recent cap", #S.homeRows(follows, recent, 10, 1), 4)
  eq("home no history", #S.homeRows(follows, nil, 10, 6), 3)
end

if failures > 0 then
  error(failures .. " streamless test(s) failed")
end
print("streamless_test: ok")
