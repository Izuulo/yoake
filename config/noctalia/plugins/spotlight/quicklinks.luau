--!nonstrict
-- , Quicklinks (also in plain search), Raycast's: a named link or command, made in Spotlight Settings → Quicklinks.
-- The link may hold {query} (or %s, {argument}): what's typed for it goes there, URL-encoded for a link and
-- shell-quoted for a command. Two ways to type it: the quicklink's alias then a space ("gh noctalia"), or Tab on its
-- row, which turns the search bar into its argument field. Without a query a link opens its site's home page.
-- {clipboard}, {selection}, {date} and the rest: placeholders.luau. "," alone lists them all.
-- M.rows is pure, so tests/spotlight_test.luau runs it without Noctalia.
local Ph = require("./placeholders.luau")
local Commands = require("./commands.luau")
local Ctx = require("./ctx.luau")
local Rank = require("./rank.luau")

local M = { id = "quicklinks", section = "Quicklinks", symbol = ",", hint = "Your quicklinks", global = true,
            emptyLists = true }

-- "https://github.com/search?q=%s" -> "https://github.com"; what a link opens with nothing typed for it
function M.home(url)
  return url:match("^(%a[%w+.-]*://[^/?#]+)") or url
end

-- For the shell: 'it''s' quoting, so the words typed can't run anything
function M.quote(s)
  return "'" .. s:gsub("'", "'\\''") .. "'"
end

-- One quicklink as a row. args: what was typed for it, or nil (then the row is the quicklink itself).
function M.row(q, args, score)
  local takes = Ph.takesQuery(q.link)
  local title
  if args and args ~= "" and takes then
    title = q.name .. ": " .. args
  elseif q.kind == "command" then
    title = "Run " .. q.name
  else
    title = "Open " .. q.name
  end
  -- with words typed after the alias, the link they make (what Enter opens), not the template
  local shown = q.link
  if args and args ~= "" and takes then
    local ok, t = pcall(M.target, { kind = q.kind, link = q.link }, args, nil)
    if ok and type(t) == "string" then shown = t end
  end
  return {
    id = q.id, title = title, glyph = q.glyph or (q.kind == "command" and "terminal-2" or "world"),
    subtitle = shown, score = score, link = q.link, kind = q.kind, openWith = q.openWith, args = args,
    takesArgs = takes, argName = q.name,
  }
end

-- term: what was typed (after "," when prefixed). prefs: prefs.luau's. fuzzy(term, text) -> 0..1.
-- A quicklink's alias typed exactly, or with words after it, scores 100 (the Top Hit) and carries the words.
-- Otherwise its name is matched. Under "," with nothing typed, all of them in their order.
function M.rows(term, prefs, fuzzy, prefixed)
  local out = {}
  for _, q in prefs.quicklinks do
    local key = "quicklinks:" .. q.id
    local args = Commands.aliasArgs(prefs, key, term)
    if args ~= nil then
      local r = M.row(q, args, 100)
      r.aliasTyped = true
      table.insert(out, r)
    elseif term == "" then
      if prefixed then table.insert(out, M.row(q, nil, nil)) end
    else
      local s = fuzzy(term, q.name)
      if s > 0 then table.insert(out, M.row(q, nil, s)) end
    end
  end
  if #out == 0 and prefixed then
    local none = term == "" and "No quicklinks yet: add them in Spotlight Settings (Ctrl+,)" or "No quicklink matches"
    out[1] = { id = "", title = none, subtitle = term, glyph = "bookmark" }
  end
  return out
end

-- The URL or command a row runs, with what was typed (args) and the clipboard / selection (vars).
function M.target(row, args, vars)
  local v = table.clone(vars or {})
  v.query = args or ""
  if row.kind == "command" then
    return Ph.expand(row.link, v, M.quote)
  end
  if (args == nil or args == "") and Ph.takesQuery(row.link) then return M.home(row.link) end
  return Ph.expand(row.link, v, noctalia and noctalia.string.urlEncode or nil)
end

function M.query(term, done, prefixed)
  done(M.rows(term, Ctx.prefs, function(t, text) return Rank.norm(noctalia.fuzzyScore(t, text), t) end, prefixed))
end

-- Runs one: alt (Ctrl+Enter) copies the link instead. args: from the argument field (layer.luau), else the row's own.
function M.activate(row, alt, args)
  local a = args or row.args
  local need = Ph.needs(row.link)
  local vars = {
    clipboard = need.clipboard and (noctalia.clipboardText() or "") or "",
    selection = "",
  }
  local target = M.target(row, a, vars)
  if alt then
    noctalia.copyToClipboard(target, "text/plain")
    return
  end
  if row.kind == "command" then
    noctalia.runAsync({ "sh", "-c", target })
  elseif row.openWith then
    noctalia.runAsync({ "sh", "-c", row.openWith .. ' "$1"', "sh", target })
  else
    noctalia.runAsync({ "xdg-open", target })
  end
end

-- Ctrl+K: the row's other actions (layer.luau adds the ones every command has)
function M.actions(row)
  return {
    { id = "copy", title = "Copy Link", glyph = "copy", key = "Ctrl+Enter" },
  }
end

function M.runAction(row, id)
  if id == "copy" then M.activate(row, true) end
end

-- A command key -> its row (favourites, suggestions, hotkeys)
function M.lookup(id)
  for _, q in Ctx.prefs.quicklinks do
    if q.id == id then return M.row(q, nil, nil) end
  end
  return nil
end

return M
