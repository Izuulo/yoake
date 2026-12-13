--!nonstrict
-- ? : ask Lumen. Enter opens Lumen's window with the question (`lumen open --ask`).

-- Answers only when the plain search starts with "?": no "/" needed (the provider has no prefix and joins the
-- global search). Anything else gets no rows from here.
local SYMBOL = "?"
local function strip(query)
  if query:sub(1, #SYMBOL) == SYMBOL then return query:sub(#SYMBOL + 1) end
  return nil
end

local LUMEN = noctalia.expandPath("~/.local/bin/lumen")

function onQuery(query)
  local rest = strip(query)
  if not rest then
    launcher.setResults(query, {})
    return
  end
  local q = noctalia.string.trim(rest)
  if q == "" then
    launcher.setResults(query, {
      { id = "", title = "Ask Lumen", subtitle = "Type a question, then press Enter", glyph = "sparkles" },
    })
    return
  end
  if not noctalia.fileExists(LUMEN) then
    launcher.setResults(query, {
      { id = "", title = "Lumen isn't installed", subtitle = "Expected at ~/.local/bin/lumen", glyph = "alert-triangle" },
    })
    return
  end
  launcher.setResults(query, {
    { id = q, title = "Ask Lumen: “" .. q .. "”", subtitle = "Opens the answer in Lumen", glyph = "sparkles" },
  })
end

function onActivate(id)
  if id == "" then
    launcher.setQuery("?")
    return
  end
  noctalia.runAsync({ LUMEN, "open", "--ask", id })
end
