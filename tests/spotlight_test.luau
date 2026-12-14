--!nonstrict
-- Spotlight's pure logic (config/noctalia/plugins/spotlight): rank.luau and desktop.luau, with the plain luau binary.
-- Run: luau tests/spotlight_test.luau  (tests/run.sh runs it when luau is installed)
local Rank = require("../config/noctalia/plugins/spotlight/rank")
local Desktop = require("../config/noctalia/plugins/spotlight/desktop")
local Shortcuts = require("../config/noctalia/plugins/spotlight/shortcuts")
local Geom = require("../config/noctalia/plugins/spotlight/geom")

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

-- shortcuts.luau: the user's website and command shortcuts
do
  local WEB = { gh = "https://github.com/search?q=%s", Home = "https://example.org/start" }
  local CMDS = { dots = "kitty --directory ~/yoake", say = "notify-send %s" }
  local enc = function(s) return (s:gsub(" ", "+")) end
  local function only(term, prefixed) return Shortcuts.rows(term, WEB, CMDS, enc, prefixed) end

  local a, b = Shortcuts.split("  gh  rust lang ")
  check("split word and rest", a == "gh" and b == "rust lang")

  local r = only("gh rust lang")
  check("exact web shortcut with words", #r == 1 and r[1].kind == "web" and r[1].run == "https://github.com/search?q=rust+lang"
        and r[1].score == 100 and r[1].title == "gh: rust lang")
  r = only("GH")
  check("shortcut alone opens the site, any case", #r == 1 and r[1].run == "https://github.com" and r[1].title == "Open gh")
  r = only("home whatever")
  check("URL without %s ignores the words", #r == 1 and r[1].run == "https://example.org/start")
  r = only("dots")
  check("command shortcut", #r == 1 and r[1].kind == "cmd" and r[1].run == "kitty --directory ~/yoake" and r[1].score == 100)
  r = only("say it's done; rm -rf ~")
  check("command words are shell-quoted", #r == 1 and r[1].run == "notify-send 'it'\\''s done; rm -rf ~'")
  r = only("d")
  check("half-typed name listed but never the Top Hit", #r == 1 and r[1].id ~= "" and r[1].score < Rank.TOP_MIN)
  check("half-typed name with words isn't listed", #only("d x") == 0)
  check("no match in plain search: nothing", #only("firefox") == 0)
  check("no match under the prefix: a hint row", only("firefox", true)[1].id == "")
  r = only("", true)
  check("prefix alone lists all, web then commands", #r == 4 and r[1].title == "Open Home" and r[3].kind == "cmd")
  check("no settings yet", Shortcuts.rows("", nil, nil, enc, true)[1].id == "")
  check("ignores empty and odd entries", #Shortcuts.rows("", { x = "", [1] = "y" }, {}, enc, false) == 0)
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
end

if failures > 0 then error(failures .. " check(s) failed") end
print("OK")
