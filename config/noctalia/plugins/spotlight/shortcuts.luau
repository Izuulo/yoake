--!nonstrict
-- , Shortcuts (also in plain search): your own words for websites and commands, set in Settings -> Plugins ->
-- Spotlight. The first word typed is the shortcut, the rest goes where its URL or command has %s:
-- "gh noctalia" opens GitHub's search for noctalia, "gh" alone opens github.com, "dots" runs its command.
-- "," alone lists them all. The matching (M.rows) is pure, so tests/spotlight_test.luau runs it without Noctalia.
local M = { id = "shortcuts", section = "Shortcuts", symbol = ",", hint = "Your shortcuts", global = true,
            emptyLists = true }

-- "gh  rust lang " -> "gh", "rust lang"
function M.split(term)
  local word, rest = term:match("^%s*(%S+)%s*(.-)%s*$")
  return word or "", rest or ""
end

-- The URL or command with %s replaced by fill(rest); none if it has no %s (then the rest is ignored).
function M.fill(template, rest, fill)
  local out = template:gsub("%%s", function() return fill(rest) end)
  return out
end

-- "https://github.com/search?q=%s" -> "https://github.com"; what a website shortcut opens with nothing after it
function M.home(url)
  return url:match("^(%a[%w+.-]*://[^/?#]+)") or url
end

-- For the shell: 'it''s' quoting, so the words typed can't run anything
function M.quote(s)
  return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function sorted(map)
  local names = {}
  if type(map) == "table" then
    for name, v in map do
      if type(name) == "string" and type(v) == "string" and v ~= "" then table.insert(names, name) end
    end
  end
  table.sort(names)
  return names
end

-- term: what was typed (after "," when prefixed). web, cmds: { name = URL or command }. encode: URL-encodes.
-- The shortcut typed exactly scores 100 (the Top Hit); while still typing a shortcut's name it's listed lower
-- (0.5, under Rank.TOP_MIN, so a half-typed "g" never takes Enter). -> rows; activate reads row.kind and row.run.
function M.rows(term, web, cmds, encode, prefixed)
  local word, rest = M.split(term)
  local key = word:lower()
  local out = {}
  local function add(name, kind, target)
    local lname = name:lower()
    local exact = lname == key
    local listed = term == "" or exact or (rest == "" and lname:sub(1, #key) == key)
    if not listed then return end
    local row = { title = name, kind = kind, score = exact and 100 or 0.5 }
    if term == "" then row.score = nil end
    local args = exact and rest or ""
    if kind == "web" then
      local takes = target:find("%%s") ~= nil
      local url = target
      if takes then url = args ~= "" and M.fill(target, args, encode) or M.home(target) end
      row.run, row.glyph = url, "world"
      row.title = (takes and args ~= "") and (name .. ": " .. args) or ("Open " .. name)
      row.subtitle = url
    else
      local cmd = M.fill(target, args, M.quote)
      row.run, row.glyph = cmd, "terminal-2"
      row.title = "Run " .. name .. (args ~= "" and (" " .. args) or "")
      row.subtitle = cmd
    end
    row.id = kind .. ":" .. row.run
    table.insert(out, row)
  end
  for _, n in sorted(web) do add(n, "web", web[n]) end
  for _, n in sorted(cmds) do add(n, "cmd", cmds[n]) end
  if #out == 0 and prefixed then
    local none = term == "" and "No shortcuts yet: add them in Settings → Plugins → Spotlight" or "No shortcut matches"
    out[1] = { id = "", title = none, subtitle = term, glyph = "bookmark" }
  end
  return out
end

function M.query(term, done, prefixed)
  done(M.rows(term, noctalia.getConfig("web_shortcuts"), noctalia.getConfig("command_shortcuts"),
              noctalia.string.urlEncode, prefixed))
end

function M.activate(row)
  if row.kind == "web" then
    noctalia.runAsync({ "xdg-open", row.run })
  else
    noctalia.runAsync(row.run)
  end
end

return M
