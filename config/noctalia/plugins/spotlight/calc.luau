--!nonstrict
-- = Calculator, through qalc (libqalculate): "=3*7", "=5 ft to cm", "=20 usd to eur". Enter copies the answer.
local M = { id = "calc", section = "Calculator", symbol = "=", hint = "Calculate: a sum, a conversion (5 ft to cm) or a date",
            global = true }

-- Plain search asks qalc only when the text looks like a sum or a conversion (Raycast's inline calculator): a digit
-- and an operator, or "<number> <unit> to|in <unit>". "firefox", "2048" or "v1.2" alone don't. Pure (tests).
function M.looksLikeMath(t)
  if not t:find("%d") then return false end
  if t:match("^[%d%s%.,]+$") then return false end                       -- a plain number
  if t:match("^[%d%s%.,%+%-%*/%^%%%(%)x×÷]+$") and t:find("[%+%-%*/%^%%x×÷]") then
    return t:match("[%d%)]%s*$") ~= nil or t:match("%%$") ~= nil         -- "3*7", "52%", not "3*"
  end
  if t:match("^%-?[%d%.,]+%s*%a[%a%s°$€£]*%s+[ti][on]%s+%a+") then return true end   -- "5 ft to cm", "20 usd in eur"
  if t:match("^[%d%.,]+%s*%%%s+of%s+[%d%.,]+$") then return true end     -- "52% of 900"
  if t:match("^sqrt%s*%(?[%d%.]") then return true end
  return false
end

function M.query(term, done, prefixed, guard)
  if not prefixed and not M.looksLikeMath(term) then
    done({})
    return
  end
  -- "--": a term like "-h" is an expression, not an option
  noctalia.runAsync({ "qalc", "-t", "--", term }, guard(function(result)
    local answer = noctalia.string.trim(result.stdout or "")
    if result.exitCode ~= 0 or answer == "" or answer == term then
      done(prefixed and { { id = "", title = "…", subtitle = term, glyph = "calculator" } } or {})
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
