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
local onLoad = {}     -- callbacks for when the list is read (whenLoaded)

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
  local fns = onLoad
  onLoad = {}
  for _, fn in fns do pcall(fn) end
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
      table.insert(out, { id = a.id, name = a.name, generic = a.genericName, keywords = a.keywords, icon = a.icon,
                          path = a.path })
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
-- Noctalia's index that hasn't answered in 1.5 s (or failed to start) gives way to reading the files, so a stuck
-- index never leaves Spotlight without apps.
function M.open()
  if noctalia.ext then
    local ok = pcall(readIndex)
    if ok then
      noctalia.ext.after(1500, function()
        if not loaded then pcall(read) end
      end)
      return
    end
  end
  local ok, err = pcall(read)
  if not ok then readError = err end
end

-- fn() once the list is read (at once if it is)
function M.whenLoaded(fn)
  if loaded then fn() else table.insert(onLoad, fn) end
end

local function rowOf(e, s)
  return { id = e.id, title = e.name, subtitle = (e.generic and e.generic ~= "") and e.generic or "Application",
           icon = e.id, glyph = "app-window", score = s, path = e.path }
end

-- Every app as a row (Spotlight Settings → Commands)
function M.all()
  local out = {}
  for _, e in entries do table.insert(out, rowOf(e, nil)) end
  return out
end

function M.lookup(id)
  for _, e in entries do
    if e.id == id then return rowOf(e, nil) end
  end
  return nil
end

local function fz(term, text)
  if text == nil or text == "" then return 0 end
  return Rank.norm(noctalia.fuzzyScore(term, text), term)
end

-- The generic name and keywords count only when one of their words starts with the term (as Raycast's keywords do):
-- a loose fuzzy match across "Slideshow;PowerPoint" mustn't put LibreOffice under "spo".
local function wordPrefix(term, text)
  if text == nil or text == "" then return false end
  local low = term:lower()
  for w in text:lower():gmatch("[%w]+") do
    if w:sub(1, #low) == low then return true end
  end
  return false
end

local function prefixAny(term, list)
  if type(list) == "string" then return wordPrefix(term, list) end
  for _, k in list or {} do
    if wordPrefix(term, k) then return true end
  end
  return false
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
    local s = fz(term, e.name)
    if (wordPrefix(term, e.generic) or prefixAny(term, e.keywords)) then s = math.max(s, 0.8) end
    if s > 0 then
      local r = rowOf(e, s)
      -- scattered letters ("fire" in LibreOffice Impress) score under 0.5; real hits, word starts included, 0.85+
      if s < 0.5 then r.weak = true end
      table.insert(out, r)
    end
  end
  done(out)
end

function M.actions(row)
  local out = { { id = "copy-name", title = "Copy Name", glyph = "copy" } }
  if row.path and row.path ~= "" then
    table.insert(out, { id = "reveal", title = "Show Desktop File", glyph = "folder" })
  end
  return out
end

function M.runAction(row, id)
  if id == "copy-name" then noctalia.copyToClipboard(row.title, "text/plain") end
  if id == "reveal" and row.path then noctalia.revealPath(row.path) end
end

function M.activate(row)
  if noctalia.ext then
    noctalia.ext.launchApp(row.id)
  else
    noctalia.runAsync({ "gtk-launch", row.id })
  end
end

return M
