--!nonstrict
-- Applications: every visible .desktop app, matched on its name, generic name and keywords. Enter launches it.
-- The list is read every time Spotlight opens: from Noctalia's own app index in yoake's build (noctalia.ext.apps),
-- else from the files (find + desktop-keys.awk; desktop.luau parses).
local Desktop = require("./desktop.luau")
local Rank = require("./rank.luau")

local M = { id = "apps", section = "Applications", global = true }

local DESKTOP = "Hyprland"
local entries = {}
local loaded = false   -- the list has been read (once per open: every show is a fresh runtime)
local readError = nil   -- why the last read failed, until one works
local waiting = nil   -- { term, done, guard } asked before the first read finished

local function dirs()
  local home = noctalia.getenv("XDG_DATA_HOME")
  if home == nil or home == "" then home = noctalia.expandPath("~/.local/share") end
  local out = { home .. "/applications" }
  local data = noctalia.getenv("XDG_DATA_DIRS")
  if data == nil or data == "" then data = "/usr/local/share:/usr/share" end
  for d in data:gmatch("[^:]+") do
    table.insert(out, d .. "/applications")
  end
  return out
end

-- A query asked before the first read finished is answered once it has.
local function answerWaiting()
  if waiting then
    local w = waiting
    waiting = nil
    w.guard(function() M.query(w.term, w.done, nil, w.guard) end)()
  end
end

-- desktop-keys.awk (next to this file) cuts each .desktop file down to what desktop.luau reads; folders in priority order.
local function read()
  local awk = noctalia.pluginDir() .. "/desktop-keys.awk"
  local argv = { "sh", "-c",
                 'awkf=$1; shift; rc=0; for d in "$@"; do if [ -d "$d" ]; then (cd "$d" && find -L . -type f -name "*.desktop" -exec awk -f "$awkf" {} +) || rc=$?; fi; done; exit $rc',
                 "sh", awk }
  for _, d in dirs() do table.insert(argv, d) end
  noctalia.runAsync(argv, function(result)
    local ok, err = pcall(function()
      local stdout, stderr = result.stdout or "", result.stderr or ""
      -- A failed find/awk with nothing read is an error row, not an empty list. With some files read (one bad
      -- folder or a broken link), those apps still show.
      local failed = (result.exitCode ~= nil and result.exitCode ~= 0) or stderr ~= ""
      if failed and not stdout:find("\30", 1, true) then
        error("find/awk failed (exit " .. tostring(result.exitCode) .. "): " .. stderr, 0)
      end
      local files = {}
      for rec in stdout:gmatch("\30([^\30]*)") do
        local rel, text = rec:match("^([^\n]*)\n?(.*)$")
        if rel and rel ~= "" then table.insert(files, { rel = rel, text = text }) end
      end
      entries = Desktop.collect(files, DESKTOP)
    end)
    if ok then
      loaded = true
      readError = nil
    else
      readError = err
    end
    answerWaiting()
  end)
end

-- Noctalia's index -> the entries desktop.luau would make, sorted the same way.
local function readIndex()
  noctalia.ext.apps(function(list)
    local out = {}
    for _, a in list do
      table.insert(out, { id = a.id, name = a.name, generic = a.genericName, keywords = a.keywords, icon = a.icon })
    end
    table.sort(out, function(a, b)
      local an, bn = a.name:lower(), b.name:lower()
      if an ~= bn then return an < bn end
      return a.id < b.id
    end)
    entries = out
    loaded = true
    readError = nil
    answerWaiting()
  end)
end

-- A failure to even start the read (not just one inside its callback) is kept for query to show as the error row.
function M.open()
  local ok, err = pcall(noctalia.ext and readIndex or read)
  if not ok then readError = err end
end

local function fz(term, text)
  if text == nil or text == "" then return 0 end
  return Rank.norm(noctalia.fuzzyScore(term, text), term)
end

local function fzAny(term, list)
  local best = 0
  for _, k in list do best = math.max(best, fz(term, k)) end
  return best
end

function M.query(term, done, _prefixed, guard)
  if not loaded then
    if readError then
      done({ { id = "", title = "Applications couldn't be read", subtitle = tostring(readError),
               glyph = "alert-triangle" } })
    else
      waiting = { term = term, done = done, guard = guard }
    end
    return
  end
  local out = {}
  for _, e in entries do
    local s = math.max(fz(term, e.name), 0.8 * fz(term, e.generic), 0.8 * fzAny(term, e.keywords))
    if s > 0 then
      table.insert(out, { id = e.id, title = e.name, subtitle = e.generic ~= "" and e.generic or "Application",
                          icon = e.id, glyph = "app-window", score = s })
    end
  end
  done(out)
end

function M.activate(row)
  if noctalia.ext then
    noctalia.ext.launchApp(row.id)
  else
    noctalia.runAsync({ "gtk-launch", row.id })
  end
end

return M
