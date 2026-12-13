--!nonstrict
-- Spotlight's search logic without Noctalia: which source a text goes to, and how the sources' answers become
-- sections. No noctalia.* calls, so tests/spotlight_test.luau can run it with the plain luau binary.
local M = {}

M.PER_SECTION = 5   -- rows per section in plain search
M.PREFIXED = 50     -- rows under a prefix

function M.trim(s)
  local t = s:gsub("^%s+", "")
  t = t:gsub("%s+$", "")
  return t
end

-- "@ term" -> { source = "windows", term = "term" }; plain text -> { source = nil, term = text }.
-- symbols: { ["@"] = "windows", ... }, one character each.
function M.parse(text, symbols)
  local id = symbols[text:sub(1, 1)]
  if id then return { source = id, term = M.trim(text:sub(2)) } end
  return { source = nil, term = M.trim(text) }
end

local function take(list, n)
  local out = {}
  for i = 1, math.min(#list, n) do out[i] = list[i] end
  return out
end

local function byScore(a, b)
  return (a.score or 0) > (b.score or 0)
end

-- answers: { [sourceId] = rows }. order: the sources in display order ({ id, section }).
-- prefixed: the one source under a prefix (its rows keep their order), or nil for plain search: then each section
-- is sorted by score and cut to PER_SECTION, and the best row with a score above 0 (never a hint row, id "")
-- moves to a "Top Hit" section first. -> { { key, title, rows } }
function M.merge(answers, order, prefixed)
  local out = {}
  if prefixed then
    for _, src in order do
      local list = answers[src.id]
      if src.id == prefixed and list and #list > 0 then
        table.insert(out, { key = src.id, title = src.section, rows = take(list, M.PREFIXED) })
      end
    end
    return out
  end
  local sorted = {}
  local top, topSource = nil, nil
  for _, src in order do
    local list = answers[src.id]
    if list and #list > 0 then
      local copy = table.clone(list)
      table.sort(copy, byScore)
      sorted[src.id] = copy
      local best = copy[1]
      if best.id ~= "" and (best.score or 0) > 0 and (top == nil or best.score > top.score) then
        top, topSource = best, src.id
      end
    end
  end
  if top then
    table.insert(out, { key = "top", title = "Top Hit", rows = { top } })
    table.remove(sorted[topSource], 1)
  end
  for _, src in order do
    local list = sorted[src.id]
    if list and #list > 0 then
      table.insert(out, { key = src.id, title = src.section, rows = take(list, M.PER_SECTION) })
    end
  end
  return out
end

-- The rows as they're shown, top to bottom: what ↑ ↓ move through.
function M.flatten(sections)
  local out = {}
  for _, s in sections do
    for _, r in s.rows do table.insert(out, r) end
  end
  return out
end

-- Move the selection by dir (1 or -1) through n rows, wrapping.
function M.step(sel, n, dir)
  if n <= 0 then return 1 end
  return ((sel - 1 + dir) % n) + 1
end

return M
