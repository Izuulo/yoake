--!nonstrict
-- Spotlight's search logic without Noctalia: which source a text goes to, and how the sources' answers become
-- sections. No noctalia.* calls, so tests/spotlight_test.luau can run it with the plain luau binary.
local M = {}

M.PER_SECTION = 5   -- rows per section in plain search
-- The Top Hit needs a clean match: a score per typed letter (norm) of at least this. Measured with Noctalia's
-- fuzzyScore: letters matched in a row score ~0.97 each ("term"/Terminal, "fire"/Firefox), initials ~0.8
-- ("vsc"/Visual Studio Code), letters scattered through a word ~0.6 ("kit"/KWrite, "sus"/Disk Usage Statistics).
M.TOP_MIN = 0.75

-- noctalia.fuzzyScore grows with the length of the search; this makes it a score per typed letter, 0..1
function M.norm(raw, term)
  if raw == nil or raw <= 0 then return 0 end
  return math.min(1, raw / math.max(#term, 1))
end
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

-- Highest score first; equal scores keep their order in the source list (table.sort alone doesn't keep it).
-- The source's rows aren't touched: the sort runs on wrappers that remember each row's position.
local function sortStable(list)
  local wrapped = {}
  for i, r in list do wrapped[i] = { row = r, i = i } end
  table.sort(wrapped, function(a, b)
    local sa, sb = a.row.score or 0, b.row.score or 0
    if sa ~= sb then return sa > sb end
    return a.i < b.i
  end)
  local out = {}
  for i, w in wrapped do out[i] = w.row end
  return out
end
M.sortStable = sortStable

-- A prefixed source's rows as sections: one titled src.section, or, when rows carry a group (fonts.luau: Favourites,
-- Installed, Get), one per group, ordered by groupAt (then first seen); rows keep their order inside a group.
function M.groups(list, src)
  local named, order = {}, {}
  for _, r in list do
    local g = r.group or src.section
    if named[g] == nil then
      named[g] = {}
      table.insert(order, { name = g, at = r.groupAt or 0, first = #order + 1 })
    end
    table.insert(named[g], r)
  end
  table.sort(order, function(a, b)
    if a.at ~= b.at then return a.at < b.at end
    return a.first < b.first
  end)
  local out = {}
  for _, g in order do
    local key = #order == 1 and src.id or (src.id .. ":" .. g.name)
    table.insert(out, { key = key, title = g.name, rows = take(named[g.name], M.PREFIXED) })
  end
  return out
end

-- answers: { [sourceId] = rows }. order: the sources in display order ({ id, section }).
-- prefixed: the one source under a prefix (its rows keep their order), or nil for plain search: then each section
-- is sorted by score and cut to PER_SECTION, and the best row scoring at least TOP_MIN (never a hint row, id "", and
-- never a row marked noTop) moves to a "Top Hit" section first. -> { { key, title, rows } }
function M.merge(answers, order, prefixed)
  local out = {}
  if prefixed then
    for _, src in order do
      local list = answers[src.id]
      if src.id == prefixed and list and #list > 0 then
        for _, g in M.groups(list, src) do table.insert(out, g) end
      end
    end
    return out
  end
  local sorted = {}
  local top, topSource, topAt = nil, nil, nil
  for _, src in order do
    local list = answers[src.id]
    if list and #list > 0 then
      local copy = sortStable(list)
      sorted[src.id] = copy
      -- the first row that can be a Top Hit: a real row (not a hint, not noTop) scoring at least TOP_MIN
      for i, r in copy do
        if r.id ~= "" and not r.noTop and (r.score or 0) >= M.TOP_MIN then
          if top == nil or r.score > top.score then
            top, topSource, topAt = r, src.id, i
          end
          break
        end
      end
    end
  end
  if top then
    table.insert(out, { key = "top", title = "Top Hit", rows = { top } })
    table.remove(sorted[topSource], topAt)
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
