--!nonstrict
-- ! : search the web (Brave Search), or open what was typed when it looks like a URL. Opens in the default browser.

-- Answers only when the plain search starts with "!": no "/" needed (the provider has no prefix and joins the
-- global search). Anything else gets no rows from here.
local SYMBOL = "!"
local function strip(query)
  if query:sub(1, #SYMBOL) == SYMBOL then return query:sub(#SYMBOL + 1) end
  return nil
end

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

function onQuery(query)
  local rest = strip(query)
  if not rest then
    launcher.setResults(query, {})
    return
  end
  local term = noctalia.string.trim(rest)
  if term == "" then
    launcher.setResults(query, {
      { id = "", title = "Search the web", subtitle = "Type a search, or a site like github.com", glyph = "world-search" },
    })
    return
  end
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
  launcher.setResults(query, out)
end

function onActivate(id)
  if id == "" then
    launcher.setQuery("!")
    return
  end
  noctalia.runAsync({ "xdg-open", id })
end
