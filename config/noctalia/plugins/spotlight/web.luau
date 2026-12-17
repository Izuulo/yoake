--!nonstrict
-- ! Web: search the web, or open what was typed when it looks like a URL. Opens in the default browser.
-- The engine is the "Web search engine" setting (Settings -> Plugins -> Spotlight), Brave Search unless changed.
local M = { id = "web", section = "Web", symbol = "!", hint = "Search the web, or enter a URL" }

local Ctx = require("./ctx.luau")

local ENGINE = "https://search.brave.com/search?q=%s"

-- Spotlight Settings → General's engine, or Brave if it's empty; an engine without %s gets the search on the end
function M.engine()
  local e = Ctx.prefs.engine
  if type(e) ~= "string" or noctalia.string.trim(e) == "" then e = ENGINE end
  e = noctalia.string.trim(e)
  if not e:find("%%s") then e ..= "%s" end
  return e
end

-- "github.com", "https://x.y/z", "localhost:3000" -> a URL to open; anything with spaces or without a dot -> nil.
local function toUrl(text)
  if text:find("%s") then return nil end
  if text:match("^%a[%w+.-]*://") then return text end
  if text:match("^localhost[:/]?") or text:match("^[%w-]+%.[%w.-]+[:/]?") then
    if text:match("^[%d.]+$") then return nil end   -- a number like 3.14 isn't a site
    return "https://" .. text
  end
  return nil
end

function M.query(term, done)
  local out = {}
  local url = toUrl(term)
  if url then
    table.insert(out, { id = url, title = "Open " .. term, subtitle = url, glyph = "external-link" })
  end
  local e = M.engine()
  local q = noctalia.string.urlEncode(term)
  table.insert(out, {
    id = e:gsub("%%s", function() return q end),
    title = "Search the web for “" .. term .. "”",
    subtitle = e:match("^%a[%w+.-]*://([^/?#]+)") or e,
    glyph = "world-search",
  })
  done(out)
end

function M.activate(row)
  noctalia.runAsync({ "xdg-open", row.id })
end

return M
