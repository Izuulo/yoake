--!nonstrict
-- `>apps`: every app as a grid of icons (macOS Launchpad's), searched from the bar. layer.luau draws it; this is its
-- arithmetic, as plain numbers (no Noctalia calls), so tests/spotlight_test.luau can check it.
local M = {}

M.COLS = 7          -- icons per row
M.CELL_W = 124      -- one app: its icon and name under it
M.CELL_H = 118
M.ICON = 56
M.PAD = 14          -- around the grid, inside the card
M.VISIBLE_ROWS = 4  -- rows shown before it scrolls

-- The command that opens it: ">apps", and ">apps fire" (opens it already searching for "fire"). nil for anything else.
function M.match(text)
  local low = (text or ""):lower()
  local rest = low:match("^>%s*apps$") and "" or low:match("^>%s*apps%s+(.*)$")
  if rest == nil then return nil end
  return (text:sub(#text - #rest + 1):gsub("%s+$", ""))
end

-- The grid's width and its body's height (the scroll under the bar) for n apps.
function M.width()
  return M.COLS * M.CELL_W + 2 * M.PAD
end

function M.bodyHeight(n)
  local rows = math.max(1, math.ceil(n / M.COLS))
  return math.min(rows, M.VISIBLE_ROWS) * M.CELL_H + 2 * M.PAD
end

-- The list cut into rows of COLS: { { first, last } } as indexes into it.
function M.rows(n)
  local out = {}
  local i = 1
  while i <= n do
    table.insert(out, { i, math.min(n, i + M.COLS - 1) })
    i += M.COLS
  end
  return out
end

-- The selection after an arrow key, in a grid of n cells (sel: 1..n). ← → step through the apps in order, carrying
-- over to the next or previous row (no wrap past either end); ↑ ↓ move a row, and ↓ onto a last row shorter than this
-- column lands on its last app. ↑ on the top row and ↓ on the bottom one stay put.
function M.step(sel, n, dir)
  if n <= 0 then return 1 end
  sel = math.clamp(sel, 1, n)
  if dir == "left" then return math.max(1, sel - 1) end
  if dir == "right" then return math.min(n, sel + 1) end
  local row = (sel - 1) // M.COLS
  local lastRow = (n - 1) // M.COLS
  if dir == "up" then
    if row == 0 then return sel end
    return sel - M.COLS
  end
  if dir == "down" then
    if row == lastRow then return sel end
    return math.min(n, sel + M.COLS)
  end
  return sel
end

-- Apps with no search: alphabetical, as Launchpad's pages are alphabetical once tidied. rows: apps.luau's rows.
function M.sortByName(rows)
  local out = table.clone(rows)
  table.sort(out, function(a, b)
    local an, bn = (a.title or ""):lower(), (b.title or ""):lower()
    if an ~= bn then return an < bn end
    return tostring(a.id) < tostring(b.id)
  end)
  return out
end

return M
