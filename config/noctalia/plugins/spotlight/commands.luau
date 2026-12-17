--!nonstrict
-- Every row Spotlight can run is a command with a key ("apps:firefox.desktop", "quicklinks:gh", "actions:lock"): the
-- key the Settings window gives an alias, a hotkey, a favourite star or "disabled", and the key usage.json counts
-- runs under. This module applies those to the sources' answers, as Raycast ranks its root search:
--   1. a disabled command is never listed;
--   2. its alias typed exactly is the Top Hit (100); the start of an alias ranks it high (0.9);
--   3. a search that once opened it (learned prefix: "obs" opened Obsidian) ranks it high next time (0.92);
--   4. frecency: how often and how lately it ran lifts its score up to 30%.
-- Pure (no noctalia.*): tests/spotlight_test.luau runs it.
local M = {}

M.HALF_LIFE_DAYS = 14   -- a run counts half as much after two weeks
M.MAX_QUERIES = 6       -- searches remembered per command (learned prefixes)

function M.key(row)
  if row.cmd then return row.cmd end
  return (row.source or "?") .. ":" .. tostring(row.id)
end

-- 0..1: grows with the number of runs (log), fades with the time since the last one.
function M.frecency(u, now)
  if type(u) ~= "table" or not u.n or u.n <= 0 then return 0 end
  local days = math.max(0, (now - (u.t or now)) / 86400)
  local f = math.min(1, math.log(1 + u.n, 2) / 5)
  return f * 0.5 ^ (days / M.HALF_LIFE_DAYS)
end

local function learned(u, term)
  if type(u) ~= "table" or type(u.q) ~= "table" or term == "" then return false end
  for _, q in u.q do
    if type(q) == "string" and q:sub(1, #term) == term then return true end
  end
  return false
end

-- rows: one source's answer (each with source set). term: what was searched (lowercase compare). prefs: prefs.luau's
-- table; usage: { [key] = { n, t, q } }; now: unix seconds. Returns a new list; rows are copied when changed.
function M.adjust(rows, term, prefs, usage, now)
  local out = {}
  local t = (term or ""):lower()
  for _, r in rows do
    local key = M.key(r)
    if r.id == "" or not (prefs.disabled and prefs.disabled[key]) then
      if r.id ~= "" and t ~= "" and r.score ~= nil then
        local s = r.score
        local alias = prefs.aliases and prefs.aliases[key]
        local u = usage and usage[key]
        local lifted = false
        if alias and alias == t then
          s = math.max(s, 100)
        elseif alias and #t >= 1 and alias:sub(1, #t) == t then
          s = math.max(s, 0.9)
          lifted = true
        end
        if prefs.frecency ~= false and u then
          if learned(u, t) then
            s = math.max(s, 0.92)
            lifted = true
          end
          if s < 100 then s = s * (1 + 0.3 * M.frecency(u, now)) end
        end
        -- a weak match (a source's loose fuzzy hit) is dropped unless an alias or a learned prefix lifts it
        if r.weak and not lifted and s < 100 then
          r = nil
        elseif s ~= r.score or alias then
          local c = table.clone(r)
          c.score = s
          c.alias = alias
          r = c
        end
      elseif prefs.aliases and prefs.aliases[key] then
        local c = table.clone(r)
        c.alias = prefs.aliases[key]
        r = c
      end
      if r then table.insert(out, r) end
    end
  end
  return out
end

-- Count a run of `key` searched with `term` into usage (changed in place, returned).
function M.record(usage, key, term, now)
  local u = usage[key]
  if type(u) ~= "table" then
    u = { n = 0, t = now, q = {} }
    usage[key] = u
  end
  u.n = (u.n or 0) + 1
  u.t = now
  if type(u.q) ~= "table" then u.q = {} end
  local q = (term or ""):lower()
  if q ~= "" then
    for i = #u.q, 1, -1 do
      if u.q[i] == q then table.remove(u.q, i) end
    end
    table.insert(u.q, 1, q)
    while #u.q > M.MAX_QUERIES do table.remove(u.q) end
  end
  return usage
end

-- The keys used most, best first, leaving out those in `skip` and disabled ones: the "Suggestions" on an empty open.
function M.suggestions(usage, now, n, skip, disabled)
  local list = {}
  for key, u in usage do
    if not (skip and skip[key]) and not (disabled and disabled[key]) then
      local f = M.frecency(u, now)
      if f > 0 then table.insert(list, { key = key, f = f }) end
    end
  end
  table.sort(list, function(a, b)
    if a.f ~= b.f then return a.f > b.f end
    return a.key < b.key
  end)
  local out = {}
  for i = 1, math.min(n, #list) do out[i] = list[i].key end
  return out
end

function M.isFavorite(prefs, key)
  for _, k in prefs.favorites or {} do
    if k == key then return true end
  end
  return false
end

-- Add or take out a favourite (prefs changed in place). Returns whether it is one now.
function M.toggleFavorite(prefs, key)
  for i, k in prefs.favorites do
    if k == key then
      table.remove(prefs.favorites, i)
      return false
    end
  end
  table.insert(prefs.favorites, key)
  return true
end

-- Move a favourite one place up (dir -1) or down (1).
function M.moveFavorite(prefs, key, dir)
  local f = prefs.favorites
  for i, k in f do
    if k == key then
      local j = i + dir
      if j >= 1 and j <= #f then f[i], f[j] = f[j], f[i] end
      return
    end
  end
end

-- The command keyed `key` with its alias and the words after it: "gh rust lang" with gh an alias -> "rust lang".
-- For sources whose commands take an argument (quicklinks, scripts). nil when the first word isn't key's alias.
function M.aliasArgs(prefs, key, term)
  local alias = prefs.aliases and prefs.aliases[key]
  if not alias then return nil end
  local t = (term or ""):gsub("^%s+", "")
  local low = t:lower()
  if low == alias then return "" end
  if low:sub(1, #alias + 1) == alias .. " " then
    return (t:sub(#alias + 2):gsub("^%s+", ""):gsub("%s+$", ""))
  end
  return nil
end

return M
