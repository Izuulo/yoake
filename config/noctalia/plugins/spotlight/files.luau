--!nonstrict
-- / Files under $HOME. Searches tsukiyo's plocate index of the home folder (~/.cache/spotlight/home.db, kept fresh by
-- spotlight-index.timer); nothing here writes to it. One word matches file names; several words must each appear
-- somewhere in the path. Enter opens it.
local M = { id = "files", section = "Files", symbol = "/", hint = "Files: part of a name (two letters or more)" }

local DB = noctalia.expandPath("~/.cache/spotlight/home.db")
local HOME = noctalia.expandPath("~")

local function words(text)
  local out = {}
  for w in text:gmatch("%S+") do table.insert(out, w) end
  return out
end

local function basename(path)
  return path:match("([^/]+)/?$") or path
end

local function tilde(dir)
  if dir:sub(1, #HOME) == HOME then return "~" .. dir:sub(#HOME + 1) end
  return dir
end

-- Hidden folders (.cache, .local, ...) only when the search itself asks for a dot.
local function hidden(path)
  return path:sub(#HOME + 1):find("/%.") ~= nil
end

local function depth(path)
  local _, n = path:gsub("/", "")
  return n
end

local function rows(term, output)
  local wantHidden = term:find("%.") ~= nil
  local ranked = {}
  for line in output:gmatch("[^\n]+") do
    local kind, path = line:match("^(.-)|(.+)$")
    if path and (wantHidden or not hidden(path)) then
      local name = basename(path)
      local s = noctalia.fuzzyScore(term, name) or 0
      if s <= 0 then s = noctalia.fuzzyScore(term, path) or 0 end
      table.insert(ranked, { path = path, name = name, dir = kind == "directory", score = s - depth(path) * 0.001 })
    end
  end
  table.sort(ranked, function(a, b) return a.score > b.score end)
  local out = {}
  for i = 1, math.min(#ranked, 50) do
    local f = ranked[i]
    table.insert(out, {
      id = f.path,
      title = f.name,
      subtitle = tilde(f.path:match("^(.*)/[^/]*$") or ""),
      glyph = f.dir and "folder" or "file",
      score = f.score,
    })
  end
  if #out == 0 then
    out[1] = { id = "", title = "No files match", subtitle = "Searches file names under ~", glyph = "file-off" }
  end
  return out
end

function M.query(term, done, _prefixed, guard)
  if #term < 2 then
    done({})
    return
  end
  if not noctalia.fileExists(DB) then
    done({ { id = "", title = "No file index yet",
             subtitle = "tsukiyo's spotlight-index.timer builds ~/.cache/spotlight/home.db", glyph = "alert-triangle" } })
    return
  end
  local ws = words(term)
  -- plocate, then stat: marks folders, follows links and drops files deleted since the last index.
  local argv = { "sh", "-c", 'plocate "$@" | head -n 1000 | xargs -r -d "\\n" stat -L -c "%F|%n" 2>/dev/null', "sh",
                 "-d", DB, "-i", "-l", "1000" }
  if #ws == 1 then table.insert(argv, "-b") end
  table.insert(argv, "--")
  for _, w in ws do table.insert(argv, w) end
  noctalia.runAsync(argv, guard(function(result)
    done(rows(term, result.stdout or ""))
  end))
end

function M.activate(row, alt)
  if alt then
    noctalia.revealPath(row.id)
  else
    noctalia.openPath(row.id)
  end
end

function M.actions(row)
  return {
    { id = "reveal", title = "Show in File Manager", glyph = "folder", key = "Ctrl+Enter" },
    { id = "copy-path", title = "Copy Path", glyph = "copy" },
    { id = "terminal", title = "Open Terminal Here", glyph = "terminal-2" },
  }
end

function M.runAction(row, id)
  if id == "reveal" then noctalia.revealPath(row.id) end
  if id == "copy-path" then noctalia.copyToClipboard(row.id, "text/plain") end
  if id == "terminal" then
    local dir = row.glyph == "folder" and row.id or (row.id:match("^(.*)/[^/]*$") or row.id)
    noctalia.runAsync({ "kitty", "--directory", dir })
  end
end

return M
