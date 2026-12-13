--!nonstrict
-- ! Web: search the web (Brave Search), or open what was typed when it looks like a URL. Opens in the default browser.
local M = { id = "web", section = "Web", symbol = "!", hint = "Search the web, or enter a URL" }

local ENGINE = "https://search.brave.com/search?q="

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
  table.insert(out, {
    id = ENGINE .. noctalia.string.urlEncode(term),
    title = "Search the web for “" .. term .. "”",
    subtitle = "Brave Search",
    glyph = "world-search",
  })
  done(out)
end

function M.activate(row)
  noctalia.runAsync({ "xdg-open", row.id })
end

return M
