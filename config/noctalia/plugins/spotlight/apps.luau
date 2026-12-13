--!nonstrict
-- Applications: every visible .desktop app, matched on its name, generic name and keywords. Enter launches it.
-- The list is read when Spotlight opens, at most once a minute (find + readFile; desktop.luau parses).
local Desktop = require("./desktop.luau")

local M = { id = "apps", section = "Applications", global = true }

local DESKTOP = "Hyprland"
local entries = {}
local readAt = nil
local waiting = nil   -- { term, done } asked before the first read finished

local function dirs()
  local home = noctalia.getenv("XDG_DATA_HOME") or noctalia.expandPath("~/.local/share")
  local out = { home .. "/applications" }
  for d in (noctalia.getenv("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"):gmatch("[^:]+") do
    table.insert(out, d .. "/applications")
  end
  return out
end

local function read()
  -- One line per file: its path inside the folder, a tab, the full path. Folders in priority order.
  local argv = { "sh", "-c",
                 'for d in "$@"; do [ -d "$d" ] && find -L "$d" -name "*.desktop" -printf "%P\\t%p\\n"; done', "sh" }
  for _, d in dirs() do table.insert(argv, d) end
  noctalia.runAsync(argv, function(result)
    local files = {}
    for line in (result.stdout or ""):gmatch("[^\n]+") do
      local rel, path = line:match("^(.-)\t(.+)$")
      if rel then table.insert(files, { rel = rel, text = noctalia.readFile(path) or "" }) end
    end
    entries = Desktop.collect(files, DESKTOP)
    readAt = os.time()
    if waiting then
      local w = waiting
      waiting = nil
      M.query(w.term, w.done)
    end
  end)
end

function M.open()
  if readAt == nil or os.time() - readAt > 60 then read() end
end

local function fz(term, text)
  if text == nil or text == "" then return 0 end
  return noctalia.fuzzyScore(term, text) or 0
end

function M.query(term, done)
  if readAt == nil then
    waiting = { term = term, done = done }
    return
  end
  local out = {}
  for _, e in entries do
    local s = math.max(fz(term, e.name), 0.8 * fz(term, e.generic), 0.8 * fz(term, e.keywords))
    if s > 0 then
      table.insert(out, { id = e.id, title = e.name, subtitle = e.generic ~= "" and e.generic or "Application",
                          icon = e.id, glyph = "app-window", score = s })
    end
  end
  done(out)
end

function M.activate(row)
  noctalia.runAsync({ "gtk-launch", row.id })
end

return M
