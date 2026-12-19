--!nonstrict
-- yoake/jobs: reading the wallpaper job files and how far along they are (plugins/jobs/jobs.luau), with the plain
-- luau binary. Run: tests/luau-run.sh tests/jobs_test.luau
local J = require("../config/noctalia/plugins/jobs/jobs")

local failures = 0
local function check(name, cond)
  if not cond then
    failures += 1
    print("FAIL: " .. name)
  end
end

local now = 1000
check("nothing is no job", J.job(nil) == nil)
check("no kind is no job", J.job({ title = "x" }) == nil)

local own = J.job({ kind = "upscale", title = "a", started = 990, progress = 0.5 })
check("own progress wins", J.progress(own, now) == 0.5)

local est = J.job({ kind = "widen", title = "b", started = 990, expected = 40 })
check("estimate from time", math.abs(J.progress(est, now) - 0.25) < 1e-9)
check("estimate stops at 95%", J.progress(est, 2000) == 0.95)
check("verbs", J.verb(est) == "Widening" and J.verb(own) == "Upscaling")
check("percent", J.percent(0.254) == "25%")

local list = J.list({
  { data = { kind = "widen", title = "old", started = 900 }, mtime = 990 },
  { data = { kind = "upscale", title = "new", started = 995 }, mtime = 999 },
  { data = { kind = "widen", title = "dead", started = 10 }, mtime = 10 },
  { data = nil, mtime = 999 },
}, now)
check("stale and bad files are dropped", #list == 2)
check("newest first", list[1].title == "new")

-- a job whose process is gone (killed with skwd-daemon, say) goes at once, not after STALE
local alive = function(pid) return pid ~= 42 end
local live = J.list({
  { data = { kind = "widen", title = "killed", started = 995, pid = 42 }, mtime = 999 },
  { data = { kind = "widen", title = "running", started = 990, pid = 7 }, mtime = 999 },
  { data = { kind = "upscale", title = "no pid", started = 980 }, mtime = 999 },
}, now, alive)
check("a job whose process is gone is dropped", #live == 2 and live[1].title == "running")

if failures > 0 then error(failures .. " failed") end
print("OK")
