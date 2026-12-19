--!nonstrict
-- Running wallpaper jobs: $XDG_RUNTIME_DIR/wallpaper-jobs/*.json, one file per job, removed when it ends.
-- { kind = "widen" | "upscale", title, started (unix s), progress (0..1) or null, expected (s) or null, pid }
local M = {}

M.STALE = 600   -- s without a write: the job's process died without cleaning up

function M.dir()
  local rt = noctalia.getenv("XDG_RUNTIME_DIR")
  if rt == nil or rt == "" then rt = "/tmp" end
  return rt .. "/wallpaper-jobs"
end

-- A job from its file's decoded JSON, or nil.
function M.job(v)
  if type(v) ~= "table" or type(v.kind) ~= "string" then return nil end
  return {
    kind = v.kind,
    title = type(v.title) == "string" and v.title or "",
    started = tonumber(v.started) or 0,
    progress = tonumber(v.progress),
    expected = tonumber(v.expected),
    pid = tonumber(v.pid),
  }
end

-- How far along: the job's own progress, else the time gone by against how long it usually takes (never past 95%).
function M.progress(job, now)
  if job.progress then return math.clamp(job.progress, 0, 1) end
  if job.expected and job.expected > 0 then
    return math.clamp((now - job.started) / job.expected, 0, 0.95)
  end
  return 0
end

function M.verb(job)
  if job.kind == "widen" then return "Widening" end
  if job.kind == "upscale" then return "Upscaling" end
  return job.kind
end

function M.percent(p)
  return tostring(math.floor(p * 100 + 0.5)) .. "%"
end

-- Is process PID still there? (A job killed along with skwd-daemon, which started it, leaves its file behind.)
function M.alive(pid)
  return noctalia.fileInfo("/proc/" .. tostring(math.floor(pid))) ~= nil
end

-- The running jobs, newest first. FILES: { { data (decoded JSON or nil), mtime } }. ALIVE(pid): is it running.
function M.list(files, now, alive)
  local out = {}
  for _, f in files do
    local job = M.job(f.data)
    if job and now - (f.mtime or now) < M.STALE and not (job.pid and alive and not alive(job.pid)) then
      table.insert(out, job)
    end
  end
  table.sort(out, function(a, b) return a.started > b.started end)
  return out
end

function M.read(now)
  local dir = M.dir()
  local names = noctalia.listDir(dir) or {}
  local files = {}
  for _, name in names do
    if string.sub(name, -5) == ".json" then
      local path = dir .. "/" .. name
      local info = noctalia.fileInfo(path)
      if info and not info.isDir then
        local ok, v = pcall(noctalia.json.decode, noctalia.readFile(path) or "")
        table.insert(files, { data = ok and v or nil, mtime = info.mtime })
      end
    end
  end
  return M.list(files, now, M.alive)
end

return M
