--!nonstrict
-- yoake/claude's pace mark (config/noctalia/plugins/claude/limits.luau), with the plain luau binary.
-- Run: luau tests/claude_test.luau  (tests/run.sh runs it when luau is installed)
local L = require("../config/noctalia/plugins/claude/limits")

local failures = 0
local function check(name, cond)
  if not cond then
    failures += 1
    print("FAIL: " .. name)
  end
end
local function near(a, b) return a ~= nil and math.abs(a - b) < 1e-9 end

local now = 1000000
-- 5 hour window, 2h 14m in (resets in 2h 46m)
local fiveReset = now + 2 * 3600 + 46 * 60
check("5h elapsed", near(L.elapsed(fiveReset, L.FIVE_HOURS, now), (2 * 3600 + 14 * 60) / L.FIVE_HOURS))
-- week, 4 days 3 hours in
local weekReset = now + 2 * 86400 + 21 * 3600
check("week elapsed", near(L.elapsed(weekReset, L.WEEK, now), (4 * 86400 + 3 * 3600) / L.WEEK))
-- unknown / passed resets: no mark
check("unknown reset", L.elapsed(0, L.WEEK, now) == nil)
check("passed reset", L.elapsed(now - 1, L.WEEK, now) == nil)
-- a reset further out than one window clamps to 0
check("clamped", L.elapsed(now + L.WEEK * 2, L.WEEK, now) == 0)

local ws = L.windows({ fiveUsed = 0.21, fiveResets = fiveReset, weekUsed = 0.54, weekResets = weekReset }, now)
check("windows carry pace", ws[1].pace ~= nil and ws[2].pace ~= nil)
check("5h now line", L.nowLine(ws[1], now) == "Now: 2h 14m of 5h")
check("week now line", L.nowLine(ws[2], now) == "Now: day 5 of 7")
check("first minutes", L.nowLine(L.windows({ fiveUsed = 0, fiveResets = now + L.FIVE_HOURS - 120,
  weekUsed = 0, weekResets = now + 1 }, now)[1], now) == "Now: 2m of 5h")
check("last day", L.nowLine(L.windows({ fiveUsed = 0, fiveResets = 0, weekUsed = 0, weekResets = now + 60 }, now)[2],
  now) == "Now: day 7 of 7")
check("no data: no line", L.nowLine(L.windows(nil, now)[1], now) == "")

-- the newer of the file and the poll wins; a missing one loses
local a, b = { fiveUsed = 0.1 }, { fiveUsed = 0.5 }
check("newer: poll after file", L.newer(a, 100, b, 200) == b)
check("newer: file after poll", L.newer(a, 300, b, 200) == a)
check("newer: no poll yet", L.newer(a, 100, nil, 0) == a)
check("newer: no file", L.newer(nil, 0, b, 200) == b)
check("newer: neither", L.newer(nil, 0, nil, 0) == nil)

if failures > 0 then error(failures .. " failure(s)") end
print("claude: ok")
