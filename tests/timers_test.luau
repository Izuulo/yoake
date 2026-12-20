--!nonstrict
-- Timers: Spotlight's "timer 10m tea" parser (plugins/spotlight/timers.luau) and yoake/timers' list logic
-- (plugins/timers/store.luau), with the plain luau binary. Run: tests/luau-run.sh tests/timers_test.luau
local T = require("../config/noctalia/plugins/spotlight/timers")
local Store = require("../config/noctalia/plugins/timers/store")
local Set = require("../config/noctalia/plugins/spotlight/timerset")

local failures = 0
local function check(name, cond)
  if not cond then
    failures += 1
    print("FAIL: " .. name)
  end
end

local now = os.time()
local function is(term, secs, label, keyword)
  local p = T.parse(term, now)
  local ok = p ~= nil and p.secs == secs and p.label == label and (keyword == nil or p.keyword == keyword)
  if not ok then
    print(string.format("  %q -> %s", term, p and string.format("secs=%s label=%q keyword=%s", tostring(p.secs),
      p.label, tostring(p.keyword)) or "nil"))
  end
  check("parse " .. term, ok)
end

-- lengths
is("timer 10m tea", 600, "tea", true)
is("tea 10m", 600, "tea", false)
is("10m", 600, "", false)
is("25 min", 1500, "")
is("timer 1h30m pomodoro", 5400, "pomodoro")
is("timer 1h 30m", 5400, "")
is("timer 1.5h", 5400, "")
is("90s", 90, "")
is("timer 5", 300, "", true)
is("set a timer for 10 minutes", 600, "", true)
is("pasta in 12 minutes", 720, "pasta")
is("timer half an hour", 1800, "")
is("timer an hour laundry", 3600, "laundry")
is("countdown 2 hours", 7200, "")
-- not timers
check("app name", T.parse("firefox", now) == nil)
check("plain number", T.parse("2048", now) == nil)
check("minecraft isn't minutes", T.parse("minecraft", now) == nil)
check("for alone", T.parse("for", now) == nil)
check("over a week", T.parse("timer 9000h", now).secs == 0)
local bare = T.parse("timer", now)
check("timer alone lists", bare ~= nil and bare.keyword and bare.secs == 0)

-- clock times: seconds until it next comes round (1..86400)
local function untilAt(h, m)
  local t = os.date("*t", now)
  local d = h * 3600 + m * 60 - (t.hour * 3600 + t.min * 60 + t.sec)
  if d <= 0 then d += 86400 end
  return d
end
is("timer 3pm", untilAt(15, 0), "")
is("timer at 3:30pm call", untilAt(15, 30), "call")
is("timer at 3 pm", untilAt(15, 0), "")
is("timer 15:30", untilAt(15, 30), "")
is("timer at 9", untilAt(9, 0), "")
is("timer 12am", untilAt(0, 0), "")
check("3pm has at", T.parse("timer 3pm", now).at == "3pm")
check("13pm isn't a time", T.parse("13pm", now) == nil)

check("words", T.words(5400) == "1 hour 30 minutes" and T.words(600) == "10 minutes" and T.words(61) == "1 minute 1 second")

-- the store
check("clock", Store.clock(65) == "1:05" and Store.clock(3723) == "1:02:03" and Store.clock(9) == "0:09")
local a = { id = 1, total = 600, ends = now + 300, label = "" }
local b = { id = 2, total = 60, ends = now + 30, label = "tea" }
local c = { id = 3, total = 100, left = 10, label = "" }
check("left", Store.left(a, now) == 300 and Store.left(c, now) == 10 and Store.left(a, now + 999) == 0)
check("progress", math.abs(Store.progress(a, now) - 0.5) < 1e-9)
local s = Store.sorted({ c, a, b }, now)
check("sorted: soonest running first, paused last", s[1].id == 2 and s[2].id == 1 and s[3].id == 3)
check("name", Store.name(b) == "tea" and Store.name(a) == "10 minutes timer")
local n = Store.normalize({ a, { id = "x" }, { id = 4, total = 0, ends = 1 }, c, "junk" })
check("normalize keeps good ones", #n == 2 and n[1].id == 1 and n[2].left == 10)
check("normalize non-table", #Store.normalize(nil) == 0)

-- the "> Timer" setter's state: HH : MM : SS typed in, Tab between them and the name
do
  Set.start()
  check("setter starts empty on hours", Set.secs() == 0 and Set.state().unit == 1)
  check("nothing to start", Set.submit() == false)
  Set.type(1, "0")
  Set.nextUnit()
  check("tab to minutes", Set.state().unit == 2)
  Set.type(2, "10")
  Set.nextUnit()
  Set.type(3, "0")
  check("0 h 10 m 0 s", Set.secs() == 600)
  Set.type(3, "30s")
  check("only digits count", Set.state().s == 30 and Set.secs() == 630)
  Set.type(2, "123")
  check("two digits at most (the last two)", Set.state().m == 23)
  Set.type(2, "")
  check("emptied field is 0", Set.state().m == 0)
  local gen = Set.state().gen
  local v, remake = Set.type(2, "4a")
  check("a letter remakes the field with just the digits", v == 4 and remake and Set.state().shown == "4"
        and Set.state().gen == gen + 1)
  v, remake = Set.type(2, "45")
  check("digits alone leave the field as typed", v == 45 and not remake)
  v, remake = Set.type(2, "456")
  check("a third digit remakes it with the last two", v == 56 and remake and Set.state().shown == "56")
  Set.nextUnit()
  check("moving on forgets what the field showed", Set.state().shown == nil)
  Set.type(2, "")
  Set.type(1, "99"); Set.type(2, "90")
  check("90 minutes still counts", Set.secs() == 99 * 3600 + 5400 or Set.secs() == Set.MAX)
  Set.start()
  Set.nextUnit(); Set.nextUnit(); Set.nextUnit()
  check("fourth stop is the name", Set.state().unit == Set.NAME)
  Set.nextUnit()
  check("then back to hours", Set.state().unit == 1)
  Set.adjust(1)
  check("up on hours", Set.state().h == 1)
  Set.adjust(-1); Set.adjust(-1)
  check("never below 0", Set.state().h == 0)
  local g = Set.state().gen
  Set.nextUnit()
  check("tab remakes the fields", Set.state().gen == g + 1)
  Set.start()
  Set.move(-1)
  check("← on hours stays", Set.state().unit == 1)
  Set.move(1); Set.move(1)
  check("→ → to seconds", Set.state().unit == 3)
  Set.move(1)
  check("→ from seconds to the name", Set.state().unit == Set.NAME)
  local g2 = Set.state().gen
  Set.move(-1)
  check("← in the name is the caret's", Set.state().unit == Set.NAME and Set.state().gen == g2)
  Set.setLabel("tea")
  check("name", Set.state().label == "tea")
end

if failures > 0 then error(failures .. " failure(s)") end
print("timers: ok")
