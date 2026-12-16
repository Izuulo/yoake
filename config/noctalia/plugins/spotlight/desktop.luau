--!nonstrict
-- .desktop files -> the apps Spotlight lists under a stock Noctalia, whose plugin API can't list apps (yoake's build has
-- noctalia.ext.apps). apps.luau reads the files and this turns them into entries. No noctalia.* calls (tests/spotlight_test.luau runs it with plain luau).
local M = {}

local function listHas(list, name)
  for item in list:gmatch("[^;]+") do
    if item:lower() == name:lower() then return true end
  end
  return false
end

-- The [Desktop Entry] group of one file -> { name, generic, keywords (a list), icon }, or nil when it isn't a visible app
-- here (not Type=Application, no Name, NoDisplay/Hidden, OnlyShowIn without this desktop, NotShowIn with it).
-- Localised keys (Name[de]) and action groups are skipped.
function M.parse(text, desktopName)
  text = text:gsub("^\239\187\191", "")
  local inEntry, f = false, {}
  for line in text:gmatch("[^\r\n]+") do
    local group = line:match("^%[(.-)%]%s*$")
    if group then
      inEntry = group == "Desktop Entry"
    elseif inEntry then
      local k, v = line:match("^([%w%-]+)%s*=%s*(.-)%s*$")
      if k and f[k] == nil then f[k] = v end
    end
  end
  if f.Type ~= "Application" or not f.Name or f.Name == "" then return nil end
  if f.NoDisplay == "true" or f.Hidden == "true" then return nil end
  if f.OnlyShowIn and not listHas(f.OnlyShowIn, desktopName) then return nil end
  if f.NotShowIn and listHas(f.NotShowIn, desktopName) then return nil end
  -- each keyword on its own: scored as one joined string, a long list matches almost any word letter by letter
  local keywords = {}
  for k in (f.Keywords or ""):gmatch("[^;]+") do
    local w = k:match("^%s*(.-)%s*$")
    if w ~= "" then table.insert(keywords, w) end
  end
  return { name = f.Name, generic = f.GenericName or "", keywords = keywords, icon = f.Icon or "" }
end

-- "kde/org.kde.dolphin.desktop" (relative to an applications folder) -> "kde-org.kde.dolphin", the desktop id.
function M.id(rel)
  local id = rel:gsub("/", "-")
  id = id:gsub("%.desktop$", "")
  return id
end

-- files: { { rel, text } } with the user's folder first, then XDG_DATA_DIRS in order. The first file for an id wins,
-- even when it hides the app (that's how a user hides a system app). -> entries with id, sorted by name.
function M.collect(files, desktopName)
  local seen, out = {}, {}
  for _, file in files do
    local id = M.id(file.rel)
    if not seen[id] then
      seen[id] = true
      local e = M.parse(file.text, desktopName)
      if e then
        e.id = id
        table.insert(out, e)
      end
    end
  end
  table.sort(out, function(a, b)
    local an, bn = a.name:lower(), b.name:lower()
    if an ~= bn then return an < bn end
    return a.id < b.id
  end)
  return out
end

return M
