--!nonstrict
-- ? Lumen: Enter opens Lumen's window with the question (`lumen open --ask`).
local M = { id = "lumen", section = "Lumen", symbol = "?", hint = "Ask Lumen" }

local LUMEN = noctalia.expandPath("~/.local/bin/lumen")

function M.query(term, done)
  if not noctalia.fileExists(LUMEN) then
    done({ { id = "", title = "Lumen isn't installed", subtitle = "Expected at ~/.local/bin/lumen", glyph = "alert-triangle" } })
    return
  end
  done({ { id = term, title = "Ask Lumen: “" .. term .. "”", subtitle = "Opens the answer in Lumen", glyph = "sparkles" } })
end

-- Everything after --ask is the question (lumen joins it), so a term starting with "-" is just text. `--ask=...` isn't a form lumen knows.
function M.activate(row)
  noctalia.runAsync({ LUMEN, "open", "--ask", row.id })
end

return M
