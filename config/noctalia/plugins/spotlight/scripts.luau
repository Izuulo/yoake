--!nonstrict
-- $ Script commands (also in plain search), Raycast's format, so scripts from github.com/raycast/script-commands work
-- as they are: any executable file in a script folder (Spotlight Settings → Advanced; yoake's own are in
-- config/noctalia/spotlight-scripts) with these comments in its first lines:
--   # @raycast.schemaVersion 1
--   # @raycast.title Weather                       (required)
--   # @raycast.mode fullOutput                     (silent | compact | fullOutput | inline; inline runs as compact)
--   # @raycast.packageName Web                     (the subtitle; else the folder's name)
--   # @raycast.icon 🌦                              (an emoji, or an icon file)
--   # @raycast.argument1 { "type": "text", "placeholder": "City", "optional": true }   (up to 3)
--   # @raycast.needsConfirmation true              (Enter twice)
--   # @raycast.currentDirectoryPath ~              (where it runs)
--   # @raycast.description …
-- (@spotlight.* works too.) silent and compact run in the background and show the last line of output as a
-- notification; fullOutput keeps Spotlight open with the output in it. Arguments are typed like a quicklink's: its
-- alias then a space, or Tab on its row; several are split at spaces, the last one taking the rest.
local Rank = require("./rank.luau")
local Commands = require("./commands.luau")
local Ctx = require("./ctx.luau")

local M = { id = "scripts", section = "Script Commands", symbol = "$", hint = "Script commands", global = true,
            emptyLists = true }

local list = {}
local loaded = false
local waiting = nil
local onLoad = {}

-- One script's header -> { title, mode, ... }, or nil if it isn't a script command. Pure (tests).
function M.parse(text, path)
  local meta = {}
  local args = {}
  local n = 0
  for line in text:gmatch("[^\n]+") do
    n += 1
    if n > 60 then break end
    local key, value = line:match("@raycast%.(%w+)%s*(.-)%s*$")
    if not key then key, value = line:match("@spotlight%.(%w+)%s*(.-)%s*$") end
    if key then
      local i = key:match("^argument(%d)$")
      if i then
        args[tonumber(i)] = value
      else
        meta[key] = value
      end
    end
  end
  if not meta.title or meta.title == "" then return nil end
  local mode = meta.mode or "compact"
  if mode ~= "silent" and mode ~= "compact" and mode ~= "fullOutput" then mode = "compact" end
  local s = {
    path = path, title = meta.title, mode = mode, package = meta.packageName, icon = meta.icon,
    description = meta.description, confirm = meta.needsConfirmation == "true", cwd = meta.currentDirectoryPath,
    args = {},
  }
  for i = 1, 3 do
    if args[i] then
      local placeholder = args[i]:match('"placeholder"%s*:%s*"([^"]*)"') or ("argument " .. i)
      local optional = args[i]:match('"optional"%s*:%s*true') ~= nil
      table.insert(s.args, { placeholder = placeholder, optional = optional })
    end
  end
  return s
end

-- "a b c d" for 3 arguments -> { "a", "b", "c d" }
function M.splitArgs(text, n)
  local out = {}
  local rest = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  for i = 1, n do
    if rest == "" then break end
    if i == n then
      out[i] = rest
      rest = ""
    else
      local w, r = rest:match("^(%S+)%s*(.*)$")
      out[i] = w
      rest = r
    end
  end
  return out
end

-- Required arguments not given yet?
function M.missing(s, given)
  local got = M.splitArgs(given or "", #s.args)
  for i, a in s.args do
    if not a.optional and (got[i] == nil or got[i] == "") then return true end
  end
  return false
end

local function folder(path)
  return path:match("([^/]+)/[^/]+$") or ""
end

local function isEmoji(s)
  return s and s ~= "" and s:byte(1) >= 0xE2 and #s <= 8
end

function M.row(s, args, score)
  local r = {
    id = s.path, title = s.title, subtitle = s.package or s.description or folder(s.path), score = score,
    glyph = "script", script = s, args = args, takesArgs = #s.args > 0, argName = s.title, confirm = s.confirm,
  }
  if isEmoji(s.icon) then
    r.emoji = s.icon
  elseif s.icon and s.icon:sub(1, 1) == "/" then
    r.icon = s.icon
  end
  if args and args ~= "" then r.title = s.title .. ": " .. args end
  if #s.args > 0 then r.argHint = s.args[1].placeholder end
  return r
end

-- Pure: tests
function M.rows(term, scripts, prefs, fuzzy, prefixed)
  local out = {}
  for _, s in scripts do
    local key = "scripts:" .. s.path
    local args = Commands.aliasArgs(prefs, key, term)
    if args ~= nil then
      table.insert(out, M.row(s, args, 100))
    elseif term == "" then
      if prefixed then table.insert(out, M.row(s, nil, nil)) end
    else
      local sc = math.max(fuzzy(term, s.title), 0.8 * fuzzy(term, s.package or ""))
      if sc > 0 then table.insert(out, M.row(s, nil, sc)) end
    end
  end
  if #out == 0 and prefixed then
    local none = term == "" and "No script commands: put Raycast-style scripts in ~/.config/noctalia/spotlight-scripts"
      or "No script command matches"
    out[1] = { id = "", title = none, subtitle = term, glyph = "script" }
  end
  return out
end

local function dirs()
  local out = {}
  for _, d in Ctx.prefs.scriptDirs do table.insert(out, noctalia.expandPath(d)) end
  return out
end

local function answerWaiting()
  local fns = onLoad
  onLoad = {}
  for _, fn in fns do pcall(fn) end
  if waiting then
    local w = waiting
    waiting = nil
    M.query(w.term, w.done, w.prefixed)
  end
end

-- Every executable file in the folders (not hidden, not in subfolders), each as \30path\n + its first 60 lines.
function M.open()
  local argv = { "sh", "-c",
                 'for d in "$@"; do [ -d "$d" ] || continue; for f in "$d"/*; do [ -f "$f" ] && [ -x "$f" ] || continue; printf "\\036%s\\n" "$f"; head -n 60 "$f"; done; done',
                 "sh" }
  for _, d in dirs() do table.insert(argv, d) end
  noctalia.runAsync(argv, function(result)
    local found = {}
    for rec in (result.stdout or ""):gmatch("\30([^\30]*)") do
      local path, text = rec:match("^([^\n]*)\n?(.*)$")
      local s = path and M.parse(text, path)
      if s then table.insert(found, s) end
    end
    table.sort(found, function(a, b) return a.title:lower() < b.title:lower() end)
    list = found
    loaded = true
    answerWaiting()
  end)
end

function M.query(term, done, prefixed)
  if not loaded then
    waiting = { term = term, done = done, prefixed = prefixed }
    return
  end
  done(M.rows(term, list, Ctx.prefs, function(t, text) return Rank.norm(noctalia.fuzzyScore(t, text), t) end, prefixed))
end

-- The argv that runs it, in its folder (or currentDirectoryPath).
function M.argv(s, args)
  local cwd = s.cwd and s.cwd ~= "" and noctalia.expandPath(s.cwd) or (s.path:match("^(.*)/[^/]*$") or "/")
  local argv = { "sh", "-c", 'cd "$1" || exit 1; shift; exec "$@"', "sh", cwd, s.path }
  for _, a in M.splitArgs(args or "", #s.args) do table.insert(argv, a) end
  return argv
end

-- fullOutput: { output = { title, argv } } for layer.luau to run and show. silent / compact: handed to the service
-- (svc.luau), which outlives Spotlight's runtime, waits for the script and notifies its last line.
function M.activate(row, _alt, args)
  local s = row.script
  local argv = M.argv(s, args or row.args)
  if s.mode == "fullOutput" then
    return { output = { title = s.title, argv = argv } }
  end
  noctalia.state.set("job", { argv = argv, title = s.title, mode = s.mode, at = noctalia.nowMs() })
  return nil
end

function M.actions(row)
  return {
    { id = "reveal", title = "Show Script in File Manager", glyph = "folder" },
    { id = "edit", title = "Open Script", glyph = "edit" },
  }
end

function M.runAction(row, id)
  if id == "reveal" then noctalia.revealPath(row.script.path) end
  if id == "edit" then noctalia.openPath(row.script.path) end
end

-- Every script command as a row (Spotlight Settings → Commands), after open() has read them
function M.all()
  local out = {}
  for _, s in list do table.insert(out, M.row(s, nil, nil)) end
  return out
end

function M.whenLoaded(fn)
  if loaded then fn() else table.insert(onLoad, fn) end
end

function M.lookup(id)
  if not loaded then
    return nil
  end
  for _, s in list do
    if s.path == id then return M.row(s, nil, nil) end
  end
  return nil
end

return M
