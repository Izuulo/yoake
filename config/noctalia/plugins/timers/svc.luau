--!nonstrict
-- The timers' service: keeps the list (timers.json in the plugin's data folder, so timers outlive a shell restart),
-- shares it with the bar widget and the panel (noctalia.state "timers"), and when one runs out, notifies and plays
-- the freedesktop alarm sound.
--   add <seconds> [label]   start a timer (Spotlight: "timer 10m tea")
--   cancel <id|all>         remove one, or all
--   pause <id> / resume <id> / toggle <id>
--   restart <id>            back to its full length, running
-- `noctalia msg plugin yoake/timers:svc all add 600 tea`
local Store = require("./store.luau")

local timers = {}
local nextId = 1
local ticking = false

local function dir()
  return noctalia.pluginDataDir() or noctalia.expandPath("~/.local/state/noctalia/plugins/data/yoake/timers")
end

local function after(ms, fn)
  if noctalia.ext then
    noctalia.ext.after(ms, fn)
  else
    noctalia.runAsync({ "sleep", string.format("%.2f", ms / 1000) }, fn)
  end
end

-- Written to a temporary file and renamed, so Spotlight (which reads it to list the timers) never sees half a file.
local function save()
  local d = dir()
  noctalia.mkdirAll(d)
  local text = noctalia.json.encode(timers, true) or "[]"
  if #timers == 0 then text = "[]" end
  if noctalia.writeFile(d .. "/.timers.json.tmp", text) then
    noctalia.renameFile(d .. "/.timers.json.tmp", d .. "/timers.json")
  end
end

local tick

local function publish()
  noctalia.state.set("timers", { list = timers, at = noctalia.nowMs() })
  save()
  if #timers > 0 and not ticking then
    ticking = true
    after(1000, tick)
  end
end

local function ring(t)
  noctalia.notify("Timer done", Store.name(t) .. " · " .. Store.words(t.total))
  if noctalia.commandExists("canberra-gtk-play") then
    noctalia.runAsync({ "canberra-gtk-play", "-i", "alarm-clock-elapsed", "-d", "Timer" })
  end
end

tick = function()
  local now = os.time()
  local kept, done = {}, {}
  for _, t in timers do
    if not Store.paused(t) and Store.left(t, now) <= 0 then
      table.insert(done, t)
    else
      table.insert(kept, t)
    end
  end
  if #done > 0 then
    timers = kept
    for _, t in done do ring(t) end
    publish()
  end
  local running = false
  for _, t in timers do
    if not Store.paused(t) then running = true end
  end
  if running then
    after(1000, tick)
  else
    ticking = false
  end
end

local function find(id)
  for i, t in timers do
    if t.id == id then return i, t end
  end
  return nil, nil
end

local function load()
  local path = dir() .. "/timers.json"
  if noctalia.fileExists(path) then
    local ok, raw = pcall(noctalia.json.decode, noctalia.readFile(path) or "")
    timers = Store.normalize(ok and raw or nil)
  end
  for _, t in timers do nextId = math.max(nextId, t.id + 1) end
end

function onIpc(event, payload)
  local arg = payload ~= nil and tostring(payload) or ""
  local now = os.time()
  if event == "add" then
    local secs, label = arg:match("^%s*(%d+)%s*(.-)%s*$")
    secs = tonumber(secs)
    if not secs or secs <= 0 or secs > Store.MAX_SECS then return end
    if #timers >= Store.MAX then table.remove(Store.sorted(timers, now)) end
    table.insert(timers, { id = nextId, label = label or "", total = secs, ends = now + secs })
    nextId += 1
    publish()
  elseif event == "cancel" then
    if noctalia.string.trim(arg) == "all" then
      timers = {}
    else
      local i = find(tonumber(arg))
      if i then table.remove(timers, i) end
    end
    publish()
  elseif event == "restart" then
    local _, t = find(tonumber(arg))
    if not t then return end
    t.ends, t.left = now + t.total, nil
    publish()
  elseif event == "pause" or event == "resume" or event == "toggle" then
    local _, t = find(tonumber(arg))
    if not t then return end
    local pause = event == "pause" or (event == "toggle" and not Store.paused(t))
    if pause and not Store.paused(t) then
      t.left, t.ends = Store.left(t, now), nil
    elseif not pause and Store.paused(t) then
      t.ends, t.left = now + t.left, nil
    end
    publish()
  end
end

-- a timer that ran out while the shell was down rings on the first tick
load()
publish()
