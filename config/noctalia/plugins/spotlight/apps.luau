--!nonstrict
-- Applications: every visible .desktop app, matched on its name, generic name and keywords. Enter launches it.
-- The list is read when Spotlight opens, at most once a minute (find + awk; desktop.luau parses).
local Desktop = require("./desktop.luau")

local M = { id = "apps", section = "Applications", global = true }

local DESKTOP = "Hyprland"
local entries = {}
local readAt = nil
local readError = nil   -- why the last read failed, until one works
local waiting = nil   -- { term, done } asked before the first read finished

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

-- awk keeps only what desktop.luau reads from each file (group headers and the [Desktop Entry] keys it uses): reading
-- and parsing every whole file in Luau ran past Noctalia's CPU budget for one callback. Each file comes out as
-- "\30" (record separator), its path inside the folder, a newline, then its kept lines. Folders in priority order.
local AWK = [[
FNR == 1 { sub(/^\357\273\277/, ""); printf "\036%s\n", substr(FILENAME, 3); g = "" }
/^\[.*\][ \t]*$/ { g = $0; sub(/[ \t]*$/, "", g); print g; next }
g == "[Desktop Entry]" && /^(Type|Name|GenericName|Keywords|Icon|NoDisplay|Hidden|OnlyShowIn|NotShowIn)[ \t]*=/ { print }
]]

local function read()
  local argv = { "sh", "-c",
                 'awkp=$1; shift; for d in "$@"; do [ -d "$d" ] && (cd "$d" && find -L . -type f -name "*.desktop" -exec awk "$awkp" {} +); done',
                 "sh", AWK }
  for _, d in dirs() do table.insert(argv, d) end
  noctalia.runAsync(argv, function(result)
    local ok, err = pcall(function()
      local files = {}
      for rec in (result.stdout or ""):gmatch("\30([^\30]*)") do
        local rel, text = rec:match("^([^\n]*)\n?(.*)$")
        if rel and rel ~= "" then table.insert(files, { rel = rel, text = text }) end
      end
      entries = Desktop.collect(files, DESKTOP)
    end)
    if ok then
      readAt = os.time()
      readError = nil
    else
      readError = err
    end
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
    if readError then
      done({ { id = "", title = "Applications couldn't be read", subtitle = tostring(readError),
               glyph = "alert-triangle" } })
    else
      waiting = { term = term, done = done }
    end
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
