--!nonstrict
-- Raycast's dynamic placeholders, for quicklinks and snippets:
--   {query} {argument} {argument name="…" default="…"} %s   what's typed after the command (Tab, or its alias + space)
--   {clipboard}  the clipboard's text          {selection}  the primary selection (Linux's highlighted text)
--   {date} {time} {datetime} {day}             now, e.g. 2026-12-17, 14:05, 2026-12-17 14:05, Thursday
--   {date format="%d.%m.%Y"}                   now in a strftime format
--   {uuid}                                     a random UUID
--   {cursor}                                   (snippets) dropped: where the caret would go
-- Pure: vars carries every value (tests/spotlight_test.luau).
local M = {}

-- Does the template use the typed text?
function M.takesQuery(template)
  return template:find("%%s") ~= nil or template:find("{query}", 1, true) ~= nil
    or template:find("{argument[^}]*}") ~= nil
end

local function attr(body, name)
  return body:match(name .. '%s*=%s*"([^"]*)"')
end

-- template: the text. vars: { query, clipboard, selection, now (unix s), uuid }. enc: how inserted text is escaped
-- (URL-encoding for a link, shell quoting for a command, nil for a snippet). Returns the text.
function M.expand(template, vars, enc)
  local function e(s)
    s = s or ""
    return enc and enc(s) or s
  end
  local now = vars.now or os.time()
  local out = template:gsub("%%s", function() return e(vars.query) end)
  out = out:gsub("{(%a+)([^}]*)}", function(name, rest)
    if name == "query" then return e(vars.query) end
    if name == "argument" then
      local q = vars.query or ""
      if q == "" then q = attr(rest, "default") or "" end
      return e(q)
    end
    if name == "clipboard" then return e(vars.clipboard) end
    if name == "selection" then return e(vars.selection) end
    if name == "date" then
      local f = attr(rest, "format")
      return os.date(f or "%Y-%m-%d", now)
    end
    if name == "time" then return os.date("%H:%M", now) end
    if name == "datetime" then return os.date("%Y-%m-%d %H:%M", now) end
    if name == "day" then return os.date("%A", now) end
    if name == "uuid" then return vars.uuid or "" end
    if name == "cursor" then return "" end
    return nil   -- unknown: left as written
  end)
  return out
end

-- Does the template need the clipboard or the selection read first?
function M.needs(template)
  return { clipboard = template:find("{clipboard", 1, true) ~= nil, selection = template:find("{selection", 1, true) ~= nil }
end

-- A random version-4 UUID (math.random is good enough for a snippet).
function M.uuid()
  local t = "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx"
  return (t:gsub("[xy]", function(c)
    local v = c == "x" and math.random(0, 15) or math.random(8, 11)
    return string.format("%x", v)
  end))
end

return M
