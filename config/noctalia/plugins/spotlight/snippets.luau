--!nonstrict
-- ; Snippets (also in plain search), Raycast's: saved text, made in Spotlight Settings → Snippets. Enter pastes it
-- into the window that was focused (copied, then Ctrl+V once Spotlight has closed; wtype types the keys), Ctrl+Enter
-- only copies it. A snippet's keyword (its alias) typed exactly makes it the Top Hit. Placeholders ({clipboard},
-- {date}, {uuid}, ...): placeholders.luau. ";" alone lists them all.
local Ph = require("./placeholders.luau")
local Commands = require("./commands.luau")
local Ctx = require("./ctx.luau")
local Rank = require("./rank.luau")

local M = { id = "snippets", section = "Snippets", symbol = ";", hint = "Your snippets", global = true,
            emptyLists = true }

local function preview(text)
  local one = (text:gsub("%s+", " "))
  if one:len() > 80 then one = one:sub(1, 77) .. "…" end
  return one
end

function M.row(s, score)
  return { id = s.id, title = s.name, subtitle = preview(s.text), glyph = "text-caption", score = score,
           text = s.text, previewText = s.text }
end

-- Pure: tests/spotlight_test.luau
function M.rows(term, prefs, fuzzy, prefixed)
  local out = {}
  for _, s in prefs.snippets do
    local key = "snippets:" .. s.id
    if Commands.aliasArgs(prefs, key, term) == "" then
      table.insert(out, M.row(s, 100))
    elseif term == "" then
      if prefixed then table.insert(out, M.row(s, nil)) end
    else
      local sc = math.max(fuzzy(term, s.name), prefixed and 0.7 * fuzzy(term, s.text) or 0)
      if sc > 0 then table.insert(out, M.row(s, sc)) end
    end
  end
  if #out == 0 and prefixed then
    local none = term == "" and "No snippets yet: add them in Spotlight Settings (Ctrl+,)" or "No snippet matches"
    out[1] = { id = "", title = none, subtitle = term, glyph = "text-caption" }
  end
  return out
end

function M.query(term, done, prefixed)
  done(M.rows(term, Ctx.prefs, function(t, text) return Rank.norm(noctalia.fuzzyScore(t, text), t) end, prefixed))
end

function M.expand(row)
  return Ph.expand(row.text or "", {
    clipboard = Ph.needs(row.text or "").clipboard and (noctalia.clipboardText() or "") or "",
    uuid = Ph.uuid(),
  }, nil)
end

function M.activate(row, alt)
  local text = M.expand(row)
  noctalia.copyToClipboard(text, "text/plain")
  if alt then return end
  if noctalia.commandExists("wtype") then
    -- detached: it outlives Spotlight's runtime, and waits for the window under it to have the keyboard again
    noctalia.runAsync({ "sh", "-c", "sleep 0.3; wtype -M ctrl v -m ctrl" })
  else
    noctalia.notify("Snippet copied", "Install wtype to have Spotlight paste it for you.")
  end
end

function M.actions(row)
  return { { id = "copy", title = "Copy to Clipboard", glyph = "copy", key = "Ctrl+Enter" } }
end

function M.runAction(row, id)
  if id == "copy" then M.activate(row, true) end
end

function M.lookup(id)
  for _, s in Ctx.prefs.snippets do
    if s.id == id then return M.row(s, nil) end
  end
  return nil
end

return M
