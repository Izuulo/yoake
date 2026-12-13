--!nonstrict
-- = Calculator, through qalc (libqalculate): "=3*7", "=5 ft to cm", "=20 usd to eur". Enter copies the answer.
local M = { id = "calc", section = "Calculator", symbol = "=", hint = "Calculate: a sum, a conversion (5 ft to cm) or a date" }

function M.query(term, done, _prefixed, guard)
  -- "--": a term like "-h" is an expression, not an option
  noctalia.runAsync({ "qalc", "-t", "--", term }, guard(function(result)
    local answer = noctalia.string.trim(result.stdout or "")
    if result.exitCode ~= 0 or answer == "" then
      done({ { id = "", title = "…", subtitle = term, glyph = "calculator" } })
      return
    end
    done({ { id = answer, title = "= " .. answer, subtitle = term .. "  ·  Enter copies it", glyph = "calculator", score = 100 } })
  end))
end

function M.activate(row)
  -- qalc writes a real minus sign (U+2212); what's pasted should be an ASCII "-" that other tools can read
  local plain = row.id:gsub("\u{2212}", "-")
  noctalia.copyToClipboard(plain, "text/plain")
end

return M
