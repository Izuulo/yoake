--!nonstrict
-- = : the calculator, through qalc (libqalculate, like tsukiyo's Spotlight): "=3*7", "=5 ft to cm", "=20 usd to eur".
-- Enter copies the answer.

-- Answers only when the plain search starts with "=": no "/" needed (the provider has no prefix and joins the
-- global search). Anything else gets no rows from here.
local SYMBOL = "="
local function strip(query)
  if query:sub(1, #SYMBOL) == SYMBOL then return query:sub(#SYMBOL + 1) end
  return nil
end

function onQuery(query)
  local rest = strip(query)
  if not rest then
    launcher.setResults(query, {})
    return
  end
  local expr = noctalia.string.trim(rest)
  if expr == "" then
    launcher.setResults(query, {
      { id = "", title = "Calculator", subtitle = "Type a sum, a conversion (5 ft to cm) or a date", glyph = "calculator" },
    })
    return
  end
  noctalia.runAsync({ "qalc", "-t", expr }, function(result)
    local answer = noctalia.string.trim(result.stdout or "")
    if result.exitCode ~= 0 or answer == "" then
      launcher.setResults(query, { { id = "", title = "…", subtitle = expr, glyph = "calculator" } })
      return
    end
    launcher.setResults(query, {
      { id = answer, title = "= " .. answer, subtitle = expr .. "  ·  Enter copies it", glyph = "calculator", score = 100 },
    })
  end)
end

function onActivate(id)
  if id == "" then
    launcher.setQuery(SYMBOL)
    return
  end
  noctalia.copyToClipboard(id, "text/plain")
end
