--!nonstrict
-- /? : ask Lumen. Enter opens Lumen's window with the question (`lumen open --ask`).

local LUMEN = noctalia.expandPath("~/.local/bin/lumen")

function onQuery(query)
  local q = noctalia.string.trim(query)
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
    launcher.setQuery("")
    return
  end
  noctalia.runAsync({ LUMEN, "open", "--ask", id })
end
