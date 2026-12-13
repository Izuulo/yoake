--!nonstrict
-- @ : open windows (hyprctl clients), matched on title and app. Enter focuses the window, on whatever workspace.

-- Answers only when the plain search starts with "@": no "/" needed (the provider has no prefix and joins the
-- global search). Anything else gets no rows from here.
local SYMBOL = "@"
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
  local term = noctalia.string.trim(rest)
  noctalia.runAsync({ "hyprctl", "clients", "-j" }, function(result)
    local ok, clients = pcall(noctalia.json.decode, result.stdout or "")
    local out = {}
    if ok and type(clients) == "table" then
      for i, c in clients do
        if c.mapped ~= false and (c.title or "") ~= "" then
          local app = c.class or ""
          local s = 1 - i * 0.001
          if term ~= "" then
            s = math.max(noctalia.fuzzyScore(term, c.title) or 0, noctalia.fuzzyScore(term, app) or 0)
          end
          if term == "" or s > 0 then
            local ws = c.workspace and c.workspace.name or ""
            table.insert(out, {
              id = c.address, title = c.title, subtitle = app .. (ws ~= "" and ("  ·  workspace " .. ws) or ""),
              icon = app:lower(), glyph = "app-window", score = s,
            })
          end
        end
      end
    end
    if #out == 0 then out[1] = { id = "", title = "No windows match", subtitle = term, glyph = "app-window" } end
    launcher.setResults(query, out)
  end)
end

function onActivate(id)
  if id == "" then
    launcher.setQuery(SYMBOL)
    return
  end
  noctalia.runAsync({ "hyprctl", "dispatch", 'hl.dsp.focus({ window = "address:' .. id .. '" })' })
end
