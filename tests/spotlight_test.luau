--!nonstrict
-- Spotlight's pure logic (config/noctalia/plugins/spotlight): ranking, the .desktop parser, quicklinks, placeholders,
-- settings, aliases and frecency, script headers, the card's geometry; with the plain luau binary.
-- Run: luau tests/spotlight_test.luau  (tests/run.sh runs it when luau is installed)
local Rank = require("../config/noctalia/plugins/spotlight/rank")
local Desktop = require("../config/noctalia/plugins/spotlight/desktop")
local Quicklinks = require("../config/noctalia/plugins/spotlight/quicklinks")
local Prefs = require("../config/noctalia/plugins/spotlight/prefs")
local Commands = require("../config/noctalia/plugins/spotlight/commands")
local Ph = require("../config/noctalia/plugins/spotlight/placeholders")
local Scripts = require("../config/noctalia/plugins/spotlight/scripts")
local Calc = require("../config/noctalia/plugins/spotlight/calc")
local Geom = require("../config/noctalia/plugins/spotlight/geom")
local Lumen = require("../config/noctalia/plugins/spotlight/lumen")
local Kitty = require("../config/noctalia/plugins/spotlight/kitty")
local Grid = require("../config/noctalia/plugins/spotlight/grid")

local failures = 0
local function check(name, cond)
  if not cond then
    failures += 1
    print("FAIL: " .. name)
  end
end

local SYMBOLS = { ["="] = "calc", ["@"] = "windows", [">"] = "actions", ["/"] = "files", ["!"] = "web",
                  ["~"] = "tankobon", ["?"] = "lumen" }
local ORDER = {
  { id = "apps", section = "Applications" }, { id = "windows", section = "Windows" },
  { id = "actions", section = "Actions" }, { id = "calc", section = "Calculator" },
}

-- parse
do
  local p = Rank.parse("  firefox ", SYMBOLS)
  check("plain text has no source", p.source == nil and p.term == "firefox")
  for sym, id in SYMBOLS do
    local q = Rank.parse(sym .. " term ", SYMBOLS)
    check("prefix " .. sym .. " -> " .. id, q.source == id and q.term == "term")
    local bare = Rank.parse(sym, SYMBOLS)
    check("bare prefix " .. sym, bare.source == id and bare.term == "")
  end
  check("prefix only at the start", Rank.parse("a=b", SYMBOLS).source == nil)
  check("~ keeps the rest", Rank.parse("~mal frieren", SYMBOLS).term == "mal frieren")
end

local function rows(prefix, n, scoreOf)
  local out = {}
  for i = 1, n do out[i] = { id = prefix .. i, title = prefix .. i, score = scoreOf(i) } end
  return out
end

-- merge, plain search
do
  local answers = {
    apps = rows("app", 8, function(i) return 0.5 - i * 0.01 end),
    windows = rows("win", 2, function(i) return i == 2 and 0.9 or 0.1 end),
    actions = {},
  }
  local s = Rank.merge(answers, ORDER, nil)
  check("top hit first", s[1].key == "top" and s[1].title == "Top Hit" and #s[1].rows == 1)
  check("top hit is the best row", s[1].rows[1].id == "win2")
  check("sections follow the order", s[2].key == "apps" and s[3].key == "windows")
  check("PER_SECTION per section", #s[2].rows == Rank.PER_SECTION)
  check("sorted by score", s[2].rows[1].id == "app1")
  check("top hit taken out of its section", #s[3].rows == 1 and s[3].rows[1].id == "win1")
  check("empty sections dropped", #s == 3)
  check("answers untouched", #answers.windows == 2)
end

-- merge: equal scores keep their source order (table.sort alone scrambles them)
do
  local s = Rank.merge({ apps = rows("app", 12, function() return 0.8 end) }, ORDER, nil)
  check("equal scores: top hit is the earliest", s[1].key == "top" and s[1].rows[1].id == "app1")
  local ids = {}
  for i, r in s[2].rows do ids[i] = r.id end
  check("equal scores: section keeps source order", table.concat(ids, ",") == "app2,app3,app4,app5,app6")
end

-- merge: no top hit without a positive score, none for hint rows
do
  local s = Rank.merge({ apps = { { id = "", title = "hint", score = 0 }, { id = "a", title = "a", score = 0 } } },
                       ORDER, nil)
  check("no top hit for hints or zero scores", s[1].key == "apps")
end

-- merge: a hint row with a higher score doesn't hide the real top hit
do
  local s = Rank.merge({ apps = { { id = "", title = "hint", score = 5 }, { id = "a", title = "a", score = 0.8 } } },
                       ORDER, nil)
  check("hint row does not hide the top hit", s[1].key == "top" and s[1].rows[1].id == "a")
  check("hint row stays in its section", s[2] ~= nil and s[2].key == "apps" and #s[2].rows == 1 and s[2].rows[1].id == "")
end

-- merge: a noTop row is never the Top Hit, even when it scores highest; it stays in its section
do
  local s = Rank.merge({ actions = { { id = "reboot", title = "Restart", score = 0.9, noTop = true } },
                         apps = { { id = "a", title = "a", score = 0.8 } } }, ORDER, nil)
  check("noTop row is not the top hit", s[1].key == "top" and s[1].rows[1].id == "a")
  check("noTop row stays in its section", s[2] ~= nil and s[2].key == "actions" and s[2].rows[1].id == "reboot")
  local only = Rank.merge({ actions = { { id = "reboot", title = "Restart", score = 0.9, noTop = true },
                                        { id = "lock", title = "Lock Screen", score = 0.8 } } }, ORDER, nil)
  check("next row in the same source can be the top hit", only[1].key == "top" and only[1].rows[1].id == "lock")
  local none = Rank.merge({ actions = { { id = "reboot", title = "Restart", score = 0.9, noTop = true } } }, ORDER, nil)
  check("only noTop rows: no top hit", none[1].key == "actions" and #none == 1)
end

-- merge: a loose match is listed but never the Top Hit
do
  local s = Rank.merge({ apps = { { id = "vol", title = "Volume Control", score = 0.31 } } }, ORDER, nil)
  check("loose match: no top hit", s[1].key == "apps" and s[1].rows[1].id == "vol")
  local edge = Rank.merge({ apps = { { id = "a", title = "a", score = Rank.TOP_MIN } } }, ORDER, nil)
  check("score at TOP_MIN is a top hit", edge[1].key == "top")
end

-- norm: fuzzyScore per typed letter, clamped to 0..1
do
  check("norm: nil is 0", Rank.norm(nil, "kit") == 0)
  check("norm: negative is 0", Rank.norm(-0.03, "x") == 0)
  check("norm: per letter", math.abs(Rank.norm(2.89, "kit") - 2.89 / 3) < 1e-9)
  check("norm: clamped to 1", Rank.norm(9, "ab") == 1)
  check("norm: empty term", Rank.norm(0.5, "") == 0.5)
end

-- merge, prefixed
do
  local s = Rank.merge({ actions = rows("act", 60, function(i) return i end) }, ORDER, "actions")
  check("prefixed: one section, no top hit", #s == 1 and s[1].key == "actions" and s[1].title == "Actions")
  check("prefixed: up to 50 rows", #s[1].rows == 50)
  check("prefixed: source order kept", s[1].rows[1].id == "act1")
  check("prefixed: nothing -> no sections", #Rank.merge({}, ORDER, "calc") == 0)
end

-- flatten and step
do
  local s = Rank.merge({ apps = rows("app", 2, function() return 0.3 end),
                         windows = rows("win", 1, function() return 0.1 end) }, ORDER, nil)
  local flat = Rank.flatten(s)
  check("flatten keeps display order", #flat == 3 and flat[1].id == "app1" and flat[3].id == "win1")
  check("step down", Rank.step(1, 3, 1) == 2)
  check("step wraps down", Rank.step(3, 3, 1) == 1)
  check("step wraps up", Rank.step(1, 3, -1) == 3)
  check("step with nothing", Rank.step(1, 0, 1) == 1)
end

-- desktop entries
do
  local firefox = "[Desktop Entry]\nType=Application\nName[de]=Feuerfuchs\nName=Firefox\nGenericName=Web Browser\n" ..
                  "Keywords=internet;www;\nIcon=firefox\nExec=firefox %u\n\n[Desktop Action new]\nName=New Window\n"
  local e = Desktop.parse(firefox, "Hyprland")
  check("parses an app", e ~= nil and e.name == "Firefox" and e.generic == "Web Browser" and e.icon == "firefox")
  check("localised names ignored", e ~= nil and e.name == "Firefox")
  check("action groups ignored", e ~= nil and e.name ~= "New Window")
  local actionFirst = "[Desktop Action new]\nNoDisplay=true\nName=New Window\n\n[Desktop Entry]\nType=Application\nName=Firefox\n"
  local af = Desktop.parse(actionFirst, "Hyprland")
  check("action group before the entry ignored", af ~= nil and af.name == "Firefox")
  check("keywords as a list", e ~= nil and #e.keywords == 2 and e.keywords[1] == "internet" and e.keywords[2] == "www")
  check("NoDisplay hidden", Desktop.parse("[Desktop Entry]\nType=Application\nName=X\nNoDisplay=true\n", "Hyprland") == nil)
  check("Hidden hidden", Desktop.parse("[Desktop Entry]\nType=Application\nName=X\nHidden=true\n", "Hyprland") == nil)
  check("links aren't apps", Desktop.parse("[Desktop Entry]\nType=Link\nName=X\n", "Hyprland") == nil)
  check("no name, no app", Desktop.parse("[Desktop Entry]\nType=Application\n", "Hyprland") == nil)
  check("OnlyShowIn other desktop",
        Desktop.parse("[Desktop Entry]\nType=Application\nName=X\nOnlyShowIn=KDE;\n", "Hyprland") == nil)
  check("OnlyShowIn this desktop",
        Desktop.parse("[Desktop Entry]\nType=Application\nName=X\nOnlyShowIn=KDE;Hyprland;\n", "Hyprland") ~= nil)
  check("NotShowIn this desktop",
        Desktop.parse("[Desktop Entry]\nType=Application\nName=X\nNotShowIn=Hyprland;\n", "Hyprland") == nil)
  check("id from path", Desktop.id("kde/org.kde.dolphin.desktop") == "kde-org.kde.dolphin")
  local list = Desktop.collect({
    { rel = "zed.desktop", text = "[Desktop Entry]\nType=Application\nName=Zed\n" },
    { rel = "brave.desktop", text = "[Desktop Entry]\nType=Application\nName=Brave Mine\n" },
    { rel = "gone.desktop", text = "[Desktop Entry]\nType=Application\nName=Gone\nHidden=true\n" },
    { rel = "brave.desktop", text = "[Desktop Entry]\nType=Application\nName=Brave System\n" },
    { rel = "gone.desktop", text = "[Desktop Entry]\nType=Application\nName=Gone System\n" },
  }, "Hyprland")
  check("first directory wins, hidden override hides", #list == 2)
  check("sorted by name, ids kept", list[1].name == "Brave Mine" and list[1].id == "brave" and list[2].id == "zed")
  local same = Desktop.collect({
    { rel = "b-term.desktop", text = "[Desktop Entry]\nType=Application\nName=Terminal\n" },
    { rel = "a-term.desktop", text = "[Desktop Entry]\nType=Application\nName=Terminal\n" },
  }, "Hyprland")
  check("equal names sort by id", same[1].id == "a-term" and same[2].id == "b-term")
  local bom = Desktop.parse("\239\187\191[Desktop Entry]\nType=Application\nName=Bom\n", "Hyprland")
  check("UTF-8 BOM does not drop the app", bom ~= nil and bom.name == "Bom")
end

-- quicklinks.luau: named links and commands, typed by alias + words
do
  local prefs = Prefs.normalize({
    quicklinks = {
      { id = "gh", name = "GitHub", link = "https://github.com/search?q={query}", alias = "gh" },
      { id = "home", name = "Home", link = "https://example.org/start" },
      { id = "say", name = "Say", link = "notify-send %s", kind = "command", alias = "say" },
    },
  })
  local fuzzy = function(t, text) return text:lower():find(t:lower(), 1, true) and 0.9 or 0 end
  local function only(term, prefixed) return Quicklinks.rows(term, prefs, fuzzy, prefixed) end
  local enc = function(s) return (s:gsub(" ", "+")) end

  check("quicklink alias moved to the alias map", prefs.aliases["quicklinks:gh"] == "gh")
  local r = only("gh rust lang")
  check("alias with words: the Top Hit carrying them", #r == 1 and r[1].score == 100 and r[1].args == "rust lang"
        and r[1].title == "GitHub: rust lang")
  check("words go in URL-encoded", Ph.expand(r[1].link, { query = "rust lang" }, enc) == "https://github.com/search?q=rust+lang")
  check("alias alone opens the site's home", Quicklinks.target(r[1], "", {}) == "https://github.com")
  r = only("GH")
  check("alias in any case", #r == 1 and r[1].score == 100 and r[1].title == "Open GitHub")
  r = only("say it's done; rm -rf ~")
  check("command words are shell-quoted", Quicklinks.target(r[1], r[1].args, {}) == "notify-send 'it'\\''s done; rm -rf ~'")
  r = only("hom")
  check("name matched, under the Top Hit's bar is up to its score", #r == 1 and r[1].id == "home" and r[1].score == 0.9)
  check("no match in plain search: nothing", #only("firefox") == 0)
  check("no match under the prefix: a hint row", only("firefox", true)[1].id == "")
  r = only("", true)
  check("prefix alone lists all in order", #r == 3 and r[1].id == "gh" and r[3].kind == "command")
  check("takesArgs follows {query} and %s", r[1].takesArgs and not r[2].takesArgs and r[3].takesArgs)
  check("no quicklinks yet", Quicklinks.rows("", Prefs.normalize({}), fuzzy, true)[1].id == "")
end

-- placeholders.luau
do
  local v = { query = "a b", clipboard = "clip", now = os.time({ year = 2026, month = 12, day = 17, hour = 14, min = 5 }),
              uuid = "U" }
  check("query and %s", Ph.expand("x={query}&y=%s", v, nil) == "x=a b&y=a b")
  check("argument default", Ph.expand('{argument name="q" default="zz"}', { query = "" }, nil) == "zz")
  -- Luau's os.time{} reads the table as UTC while os.date prints local time, so expect what os.date makes of v.now.
  check("clipboard, date, time", Ph.expand("{clipboard} {date} {time}", v, nil)
        == "clip " .. os.date("%Y-%m-%d %H:%M", v.now))
  check("date format", Ph.expand('{date format="%d.%m.%Y"}', v, nil) == os.date("%d.%m.%Y", v.now))
  check("cursor dropped, unknown kept", Ph.expand("a{cursor}b {nope}", v, nil) == "ab {nope}")
  check("uuid shape", Ph.uuid():match("^%x+%-%x+%-4%x+%-[89ab]%x+%-%x+$") ~= nil)
  check("takesQuery", Ph.takesQuery("a{query}") and Ph.takesQuery("%s") and Ph.takesQuery('{argument name="x"}')
        and not Ph.takesQuery("{clipboard}"))
end

-- prefs.luau: everything malformed falls back, aliases and hotkeys are cleaned, the old settings migrate
do
  local p = Prefs.normalize({ placement = "sideways", width = "wide", keepSearch = 31, perSection = 99,
                              aliases = { ["apps:firefox.desktop"] = " FF ", ["apps:x"] = "bad!alias" },
                              hotkeys = { a = "super + alt + f", b = "F5", c = "SUPER + ALT + F; rm" },
                              root = { files = true, apps = false }, fallbacks = { "web", "nope" } })
  check("bad placement -> auto", p.placement == "auto" and p.width == "wide")
  check("keepSearch only from the list", p.keepSearch == 0)
  check("onOpen: down kept, junk -> bar", Prefs.normalize({ onOpen = "down" }).onOpen == "down"
        and Prefs.normalize({ onOpen = "x" }).onOpen == "bar")
  check("appearance defaults: blur 6, fade 35%, a 1 px border",
        p.blurSize == 6 and p.fadeOpacity == 35 and p.cardOpacity == 90 and p.border == true and p.borderWidth == 1)
  check("the old blur choice carries over", Prefs.normalize({ blur = "soft" }).blurSize == 3
        and Prefs.normalize({ blur = "off" }).blurSize == 0 and Prefs.normalize({ blur = "max" }).blurSize == 6)
  check("blurSize wins over the old choice", Prefs.normalize({ blur = "soft", blurSize = 9 }).blurSize == 9)
  local wild = Prefs.normalize({ blurSize = 40, fadeOpacity = -5, cardOpacity = 140, borderWidth = 9, border = false })
  check("appearance values clamped", wild.blurSize == 12 and wild.fadeOpacity == 0 and wild.cardOpacity == 100 and wild.borderWidth == 4
        and wild.border == false)
  check("perSection clamped", p.perSection == 12)
  check("alias cleaned", p.aliases["apps:firefox.desktop"] == "ff" and p.aliases["apps:x"] == nil)
  check("hotkey cleaned", p.hotkeys.a == "SUPER + ALT + F" and p.hotkeys.b == nil and p.hotkeys.c == nil)
  check("hotkey keeps a named key as typed", Prefs.cleanHotkey("ctrl + Return") == "CTRL + Return")
  check("root: unknown dropped, known set", p.root.files == nil and p.root.apps == false and p.root.windows == true)
  check("fallbacks: unknown dropped", #p.fallbacks == 1 and p.fallbacks[1] == "web")
  check("match kitty off by default, on when saved", Prefs.normalize({}).kittyLook == false
        and Prefs.normalize({ kittyLook = true }).kittyLook == true and Prefs.normalize({ kittyLook = "yes" }).kittyLook == false)
  check("not a table -> defaults", Prefs.normalize("x").placement == "auto")
  local q = Prefs.migrate({ gh = "https://github.com/search?q=%s", zz = "" }, { dots = "kitty" })
  check("migrate web and commands", #q == 2 and q[1].name == "GitHub" and q[1].alias == "gh" and q[2].kind == "command")
  local old = { web_shortcuts = { gh = "https://github.com/search?q=%s" }, command_shortcuts = { dots = "kitty" },
                search_engine = "https://duckduckgo.com/?q=" }
  local first = Prefs.fromOld(function(k) return old[k] end)
  check("first run keeps the old keywords as aliases", first.aliases["quicklinks:gh"] == "gh"
        and first.aliases["quicklinks:dots"] == "dots" and #first.quicklinks == 2)
  check("first run keeps the search engine", first.engine == "https://duckduckgo.com/?q=")
  check("first run with nothing old", #Prefs.fromOld(function() return nil end).quicklinks == 0)
  check("newId unique", Prefs.newId({ { id = "my-link" } }, "My Link") == "my-link-2")
  local lua = Prefs.hotkeysLua({ ["apps:a"] = "SUPER + ALT + A", ["apps:b"] = "rm -rf" })
  local chunk = (loadstring or load)(lua)
  local list = chunk and chunk()
  check("hotkeys.lua loads, bad ones left out", type(list) == "table" and #list == 1 and list[1][1] == "SUPER + ALT + A"
        and list[1][2] == "apps:a")
end

-- commands.luau: aliases, learned prefixes, frecency, disabled, favourites
do
  local prefs = Prefs.normalize({ aliases = { ["apps:ff"] = "ff" }, disabled = { ["apps:hidden"] = true } })
  local now = 1000000000
  local rows = {
    { source = "apps", id = "ff", title = "Firefox", score = 0.3 },
    { source = "apps", id = "hidden", title = "Hidden", score = 0.9 },
    { source = "apps", id = "obs", title = "Obsidian", score = 0.5 },
    { source = "apps", id = "", title = "hint" },
  }
  local usage = {}
  Commands.record(usage, "apps:obs", "Ob", now - 10)
  Commands.record(usage, "apps:obs", "obs", now)
  local out = Commands.adjust(rows, "ff", prefs, usage, now)
  check("disabled dropped, hint kept", #out == 3 and out[3].id == "")
  check("exact alias is the Top Hit", out[1].score == 100 and out[1].alias == "ff")
  check("source rows untouched", rows[1].score == 0.3)
  out = Commands.adjust(rows, "f", prefs, usage, now)
  check("alias prefix ranks high", out[1].score == 0.9)
  out = Commands.adjust(rows, "ob", prefs, usage, now)
  check("learned prefix ranks high (and frecency lifts it)", out[2].id == "obs" and out[2].score > 0.92)
  check("record keeps the last queries, newest first, lowercase", usage["apps:obs"].q[1] == "obs"
        and usage["apps:obs"].q[2] == "ob" and usage["apps:obs"].n == 2)
  check("frecency fades", Commands.frecency({ n = 4, t = now }, now) > Commands.frecency({ n = 4, t = now - 30 * 86400 }, now))
  local off = Prefs.normalize({ frecency = false })
  check("frecency off: no learned boost", Commands.adjust(rows, "ob", off, usage, now)[3].score == 0.5)
  local weak = {
    { source = "apps", id = "impress", title = "LibreOffice Impress", score = 0.47, weak = true },
    { source = "apps", id = "obs", title = "Obsidian", score = 0.4, weak = true },
    { source = "apps", id = "ff", title = "Firefox", score = 0.43, weak = true },
  }
  local kept = Commands.adjust(weak, "ob", prefs, usage, now)
  check("weak match dropped, unless learned", #kept == 1 and kept[1].id == "obs")
  kept = Commands.adjust(weak, "f", prefs, usage, now)
  check("weak match kept by an alias prefix", #kept == 1 and kept[1].id == "ff")
  local sugg = Commands.suggestions(usage, now, 5, {}, {})
  check("suggestions", #sugg == 1 and sugg[1] == "apps:obs")
  check("suggestions skip disabled", #Commands.suggestions(usage, now, 5, {}, { ["apps:obs"] = true }) == 0)
  check("favourite toggles", Commands.toggleFavorite(prefs, "apps:ff") and Commands.isFavorite(prefs, "apps:ff")
        and not Commands.toggleFavorite(prefs, "apps:ff"))
  prefs.favorites = { "a", "b", "c" }
  Commands.moveFavorite(prefs, "c", -1)
  check("move favourite up", prefs.favorites[2] == "c")
  Commands.moveFavorite(prefs, "a", -1)
  check("move first up: unchanged", prefs.favorites[1] == "a")
  check("aliasArgs", Commands.aliasArgs(Prefs.normalize({ aliases = { k = "gh" } }), "k", "GH  rust ") == "rust"
        and Commands.aliasArgs(Prefs.normalize({ aliases = { k = "gh" } }), "k", "ghost") == nil)
end

-- scripts.luau: Raycast script command headers
do
  local s = Scripts.parse([[#!/bin/bash
# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Weather
# @raycast.mode fullOutput
# Optional parameters:
# @raycast.icon 🌦
# @raycast.packageName Web
# @raycast.argument1 { "type": "text", "placeholder": "City", "optional": true }
# @raycast.argument2 { "type": "text", "placeholder": "Days" }
# @raycast.needsConfirmation true
curl wttr.in
]], "/s/weather.sh")
  check("script parsed", s ~= nil and s.title == "Weather" and s.mode == "fullOutput" and s.package == "Web"
        and s.icon == "🌦" and s.confirm)
  check("script arguments", #s.args == 2 and s.args[1].placeholder == "City" and s.args[1].optional
        and not s.args[2].optional)
  check("missing required argument", Scripts.missing(s, "Paris") and not Scripts.missing(s, "Paris 3"))
  check("split args, last takes the rest", table.concat(Scripts.splitArgs("a b c d", 3), "|") == "a|b|c d")
  check("no title: not a script", Scripts.parse("#!/bin/sh\necho hi\n", "/x") == nil)
  check("inline runs as compact", Scripts.parse("# @raycast.title X\n# @raycast.mode inline\n", "/x").mode == "compact")
  check("@spotlight.* works too", Scripts.parse("# @spotlight.title Y\n", "/y").title == "Y")
  local r = Scripts.rows("wea", { s }, Prefs.normalize({}), function(t, text) return text:lower():find(t) and 0.9 or 0 end)
  check("script row", #r == 1 and r[1].emoji == "🌦" and r[1].takesArgs and r[1].confirm)
end

-- calc.luau: when plain search asks the calculator
do
  for _, t in { "3*7", "2 + 2", "(1+2)/3", "52%", "5 ft to cm", "20 usd in eur", "52% of 900", "sqrt(2)", "-3+4" } do
    check("math: " .. t, Calc.looksLikeMath(t))
  end
  for _, t in { "firefox", "2048", "v1.2", "3*", "gh 42", "steam", "1.5", "windows 11" } do
    check("not math: " .. t, not Calc.looksLikeMath(t))
  end
end

-- geom.luau: the card hangs from the bar's bottom edge, and its flares
do
  local function getter(t) return function(key) return t[key] end end
  check("bar edge from thickness and margin", Geom.barBottom(getter({ ["bar.default.position"] = "top",
    ["bar.default.thickness"] = 34, ["bar.default.margin_edge"] = 6 })) == 40)
  check("bar edge: Noctalia's default thickness", Geom.barBottom(getter({ ["bar.default.position"] = "top" })) == 34)
  check("no top bar: the screen's top", Geom.barBottom(getter({ ["bar.default.position"] = "bottom",
    ["bar.default.thickness"] = 34 })) == 0)
  check("disabled bar: the screen's top", Geom.barBottom(getter({ ["bar.default.position"] = "top",
    ["bar.default.enabled"] = false })) == 0)
  check("auto-hidden bar: the screen's top", Geom.barBottom(getter({ ["bar.default.position"] = "top",
    ["bar.default.auto_hide"] = true })) == 0)
  -- the bar's shape, which Spotlight dims around (the screen beside the bar dims too)
  local live = getter({ ["bar.default.position"] = "top", ["bar.default.thickness"] = 34, ["bar.default.margin_ends"] = 100,
    ["bar.default.margin_edge"] = 0, ["bar.default.radius"] = 11, ["bar.default.concave_edge_corners"] = true })
  local b = Geom.barShape(live, 2560)
  check("bar shape: body", b ~= nil and b.x == 100 and b.y == 0 and b.w == 2360 and b.h == 34 and b.r == 11)
  check("bar shape: flared top corners", b ~= nil and b.flare == true)
  check("bar shape: vertical monitor", Geom.barShape(live, 1440).w == 1240)
  check("bar shape: no top bar", Geom.barShape(getter({ ["bar.default.position"] = "bottom" }), 1920) == nil)
  check("bar shape: no flare below a gap", Geom.barShape(getter({ ["bar.default.position"] = "top",
    ["bar.default.margin_edge"] = 6, ["bar.default.margin_ends"] = 100, ["bar.default.radius"] = 11 }), 1920).flare == false)
  check("bar shape: radius at most half the bar", Geom.barShape(getter({ ["bar.default.position"] = "top",
    ["bar.default.thickness"] = 20, ["bar.default.radius"] = 30 }), 1920).r == 10)

  check("flare grows with the card", Geom.flareRadius(0, 18) == 0 and Geom.flareRadius(7.4, 18) == 7
    and Geom.flareRadius(300, 18) == 18)

  local c = Geom.columns(2560, 680, 18)
  check("columns fill the screen, centred", c.mid == 716 and c.left == 922 and c.left + c.mid + c.right == 2560)
  c = Geom.columns(1440, 1060.6, 18)
  check("columns are whole px, odd px on the left", c.mid == 1097 and c.left == 171 and c.right == 172)
  check("a card wider than the screen", Geom.columns(800, 1100, 18).left == 0)

  -- the flare's circle: the hole (border's inner edge, radius - border) has radius r and its centre on the square's
  -- outer bottom corner; the square's far corner is inside the outer edge
  for _, side in { "left", "right" } do
    local r = 18
    local f = Geom.flare(r, side)
    local cx, cy = f.x + f.size / 2, f.y + f.size / 2
    check(side .. " flare hole radius", f.radius - f.border == r and f.size == 2 * f.radius)
    check(side .. " flare hole centre", cy == r and cx == (side == "left" and 0 or r))
    local fx = side == "left" and r or 0
    check(side .. " flare covers the square", math.sqrt((fx - cx) ^ 2 + (0 - cy) ^ 2) < f.radius)
    -- the card's bottom corner: the glass quarter circle around the square's inner top corner
    local b = Geom.bottomCorner(r, side)
    local bx, by = b.x + b.size / 2, b.y + b.size / 2
    check(side .. " bottom corner centre", by == 0 and bx == (side == "left" and r or 0))
    check(side .. " bottom corner radius", b.radius - b.border == r)
  end

  -- the outline's rings: the outer circle's hole and the inner circle share the corner's centre; the line runs from the
  -- inner circle's edge to the hole's, and the outer circle still covers the whole square
  local L = Geom.LINE
  for _, side in { "left", "right" } do
    local r = 18
    local g = Geom.flareRing(r, side, L)
    local cx, cy = g.x + g.size / 2, g.y + g.size / 2
    local ix, iy = g.inner.x + g.inner.size / 2, g.inner.y + g.inner.size / 2
    check(side .. " flare ring's circles meet, never overlap", g.inner.radius == g.radius - g.border)
    check(side .. " flare ring centred like the flare", cy == r and cx == (side == "left" and 0 or r) and ix == cx and iy == cy)
    check(side .. " flare ring: dim to r, the line just past it",
          g.inner.radius - g.inner.border == r and g.inner.radius == r + L)
    local fx = side == "left" and r or 0
    check(side .. " flare ring covers the square", math.sqrt((fx - cx) ^ 2 + (0 - cy) ^ 2) < g.radius)
    local c = Geom.cornerRing(r, side == "left" and r or 0, 0, L)
    check(side .. " corner ring: glass to r - line, the line to r",
          c.inner.radius - c.inner.border == r - L and c.inner.radius == r and c.radius - c.border == r)
  end
  local tiny = Geom.cornerRing(1, 1, 0, L)
  check("a corner smaller than the line is all line", tiny.inner.radius - tiny.inner.border == 0)
end

-- geom.luau: the fade's neutral grey
do
  check("a bluish surface goes neutral at its brightness", Geom.neutral("#1c1e21") == "#1e1e1e")
  check("a warm one too", Geom.neutral("#211d1c") == "#1e1e1e")
  check("grey stays grey", Geom.neutral("#808080") == "#808080")
  check("not a colour: nil", Geom.neutral("surface") == nil and Geom.neutral(nil) == nil)
end

-- Lumen in the card: lumen ask's JSON lines into a turn; the shell line; sizing
do
  -- a tiny decoder for the test's fixed lines (Noctalia passes noctalia.json.decode)
  local FIX = {
    ['{"type":"searching"}'] = { type = "searching" },
    ['{"type":"sources"}'] = { type = "sources", sources = { { url = "https://www.question.com/q/1", title = "Q" }, { url = "x" } } },
    ['{"type":"chunk","text":"Two"}'] = { type = "chunk", text = "Two" },
    ['{"type":"chunk","text":" plus"}'] = { type = "chunk", text = " plus" },
    ['{"type":"done"}'] = { type = "done", answer = "Two plus two is 4." },
    ['{"type":"saved"}'] = { type = "saved", conversation = 1797569517905 },
    ['{"type":"exit","code":0}'] = { type = "exit", code = 0 },
    ['{"type":"exit","code":1}'] = { type = "exit", code = 1 },
  }
  local function decode(l)
    local v = FIX[l]
    if v == nil then error("not json") end
    return v
  end
  local t = Lumen.turn("2+2?")
  check("lumen: thinking first", t.status == "Thinking…")
  Lumen.apply(t, '{"type":"searching"}', decode)
  check("lumen: searching", t.status == "Searching the web…")
  Lumen.apply(t, '{"type":"sources"}', decode)
  check("lumen: sources", #t.sources == 2 and t.status == "Reading 2 sources…")
  Lumen.apply(t, '{"type":"chunk","text":"Two"}', decode)
  Lumen.apply(t, '{"type":"chunk","text":" plus"}', decode)
  check("lumen: chunks stream", t.answer == "Two plus" and t.status == nil)
  Lumen.apply(t, '{"type":"done"}', decode)
  check("lumen: done replaces with the whole answer", t.done and t.answer == "Two plus two is 4.")
  check("lumen: saved names the chat", Lumen.apply(t, '{"type":"saved"}', decode) == "1797569517905")
  Lumen.apply(t, '{"type":"exit","code":0}', decode)
  check("lumen: clean exit", t.finished and t.failed == nil)
  local bad = Lumen.turn("x")
  Lumen.apply(bad, "Error: no API key", decode)
  Lumen.apply(bad, '{"type":"exit","code":1}', decode)
  check("lumen: stderr becomes the failure", bad.finished and bad.failed == "Error: no API key")
  local quiet = Lumen.turn("x")
  Lumen.apply(quiet, '{"type":"exit","code":1}', decode)
  check("lumen: bare exit fails", quiet.failed == "Lumen stopped (exit 1)")
  check("lumen: quote", Lumen.quote("it's") == "'it'\\''s'")
  local cmd = Lumen.command("/b/lumen", "what's up", "42")
  check("lumen: command", cmd:find("'/b/lumen' ask --in '42' 'what'\\''s up' 2>&1; printf", 1, true) == 1)
  check("lumen: command without a chat", Lumen.command("/b/lumen", "-h", nil):find("^'/b/lumen' ask '%-h'") ~= nil)
  check("lumen: host", Lumen.host("https://www.question.com/q/1") == "question.com" and Lumen.host("x") == "x")
  check("lumen: lines", Lumen.lines("", 10) == 1 and Lumen.lines("abcdefghijk", 10) == 2 and Lumen.lines("a\n\nb", 10) == 3)
end

print("OK")

-- kitty's glass (kitty.luau): kitty.conf and its includes, the last value wins
do
  local env = { HOME = "/h", SNIPPET = "/s/snippet.conf" }
  local getenv = function(k) return env[k] end
  local files = {
    ["/h/.config/kitty/kitty.conf"] = "background_opacity  0.82\nbackground #000000\ninclude colors.conf\n"
      .. "include ${SNIPPET}\n# background #ffffff\n",
    ["/h/.config/kitty/colors.conf"] = "foreground #eeeeee\nbackground   #211F1C\nselection_background #2c2926\n",
    ["/s/snippet.conf"] = "remember_window_size no\ninclude ${HOME}/.local/state/k.conf\n",
    ["/h/.local/state/k.conf"] = "background_opacity 0.7\n",
  }
  local look = Kitty.parse(function(p) return files[p] end, getenv)
  check("kitty: background from the include, lower-cased", look.background == "#211f1c")
  check("kitty: opacity from the nested include wins", look.opacity == 0.7)
  check("kitty: config dir from XDG_CONFIG_HOME", Kitty.configDir(function(k) return k == "XDG_CONFIG_HOME" and "/x" or nil end) == "/x/kitty")
  local none = Kitty.parse(function() return nil end, getenv)
  check("kitty: no config -> kitty's default opacity", none.background == nil and none.opacity == 1)
  local loop = Kitty.parse(function() return "include kitty.conf\nbackground_opacity 0.5\n" end, getenv)
  check("kitty: an include loop stops", loop.opacity == 0.5)
end

-- ">apps": the grid of every app (grid.luau)
do
  check("grid: >apps opens it", Grid.match(">apps") == "" and Grid.match("> APPS") == "")
  check("grid: >apps with a search", Grid.match(">apps Fire Fox ") == "Fire Fox")
  check("grid: not >app or >appsx or apps", Grid.match(">app") == nil and Grid.match(">appsx") == nil
        and Grid.match("apps") == nil)
  local C = Grid.COLS
  local n = 2 * C + 3   -- two full rows and three on the last
  check("grid: rows", #Grid.rows(n) == 3 and Grid.rows(n)[3][1] == 2 * C + 1 and Grid.rows(n)[3][2] == n)
  check("grid: right carries to the next row", Grid.step(C, n, "right") == C + 1)
  check("grid: right stops at the end", Grid.step(n, n, "right") == n)
  check("grid: left stops at the start", Grid.step(1, n, "left") == 1)
  check("grid: down a row", Grid.step(2, n, "down") == 2 + C)
  check("grid: down onto a short last row lands on its last app", Grid.step(2 * C - 1, n, "down") == n)
  check("grid: down on the last row stays", Grid.step(n, n, "down") == n)
  check("grid: up on the top row stays", Grid.step(3, n, "up") == 3)
  check("grid: up a row", Grid.step(C + 3, n, "up") == 3)
  check("grid: empty grid", Grid.step(1, 0, "down") == 1)
  check("grid: body grows to VISIBLE_ROWS, then scrolls",
        Grid.bodyHeight(1) < Grid.bodyHeight(C + 1) and Grid.bodyHeight(100) == Grid.bodyHeight(C * Grid.VISIBLE_ROWS))
  local sorted = Grid.sortByName({ { id = "b", title = "zed" }, { id = "a", title = "Alacritty" }, { id = "c", title = "btop" } })
  check("grid: alphabetical, case aside", sorted[1].id == "a" and sorted[2].id == "c" and sorted[3].id == "b")
end

do
  -- a prefixed source whose rows carry groups (fonts.luau): one section per group, by groupAt, order kept inside
  local src = { id = "fonts", section = "Fonts" }
  local list = {
    { id = "font:b", group = "Installed", groupAt = 2 },
    { id = "get:x", group = "Get", groupAt = 3 },
    { id = "font:a", group = "Favourites", groupAt = 1 },
    { id = "font:c", group = "Installed", groupAt = 2 },
  }
  local g = Rank.merge({ fonts = list }, { src }, "fonts")
  check("groups: one section each", #g == 3)
  check("groups: by groupAt", g[1].title == "Favourites" and g[2].title == "Installed" and g[3].title == "Get")
  check("groups: order kept inside", g[2].rows[1].id == "font:b" and g[2].rows[2].id == "font:c")
  local plain = Rank.merge({ fonts = { { id = "a" }, { id = "b" } } }, { src }, "fonts")
  check("groups: none -> the source's one section", #plain == 1 and plain[1].key == "fonts" and #plain[1].rows == 2)
end

if failures > 0 then error(failures .. " check(s) failed") end
