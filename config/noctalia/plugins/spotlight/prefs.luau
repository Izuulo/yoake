--!nonstrict
-- Spotlight's own settings, edited in its Settings window (settings.luau, Ctrl+, in Spotlight or `> Spotlight
-- Settings`): where it opens, aliases, favourites, quicklinks, snippets, script folders, hotkeys and the rest. Kept as
-- JSON in the plugin's data folder (prefs.json, next to usage.json), not in config.toml: Noctalia's settings schema
-- can't hold lists of records, and a key only yoake knows would make `noctalia config validate` warn.
--
-- normalize() is pure (tests/spotlight_test.luau runs it); load/save use noctalia.* and are only called at run time.
local M = {}

M.VERSION = 1

-- Quicklinks before prefs.json existed were the plugin's "Website shortcuts" and "Command shortcuts" settings; these
-- names replace their keys when they're imported (migrate).
local KNOWN = { gh = "GitHub", yt = "YouTube", aur = "AUR", wiki = "Arch Wiki", dots = "yoake Dotfiles" }
local KNOWN_GLYPH = { gh = "brand-github", yt = "brand-youtube", aur = "package", wiki = "book", dots = "terminal-2" }

M.ENGINES = {
  { name = "Brave Search", url = "https://search.brave.com/search?q=%s" },
  { name = "DuckDuckGo", url = "https://duckduckgo.com/?q=%s" },
  { name = "Google", url = "https://www.google.com/search?q=%s" },
  { name = "Kagi", url = "https://kagi.com/search?q=%s" },
  { name = "Startpage", url = "https://www.startpage.com/do/search?q=%s" },
}

M.PLACEMENTS = { "auto", "attached", "floating" }
-- The old Background blur choice, as the Appearance tab's blur strength (Hyprland's blur size; passes in blur.sh)
M.OLD_BLURS = { full = 6, medium = 4, soft = 3, off = 0 }
M.BLUR_MAX = 12
M.BORDER_MAX = 4
M.WIDTHS = { compact = 600, regular = 680, wide = 800 }
M.KEEP = { 0, 30, 90, 300, -1 }   -- seconds the last search is kept after a close; -1 always, 0 never
M.ROOT = { "apps", "windows", "actions", "quicklinks", "snippets", "scripts", "calc", "timers" }   -- may answer plain search
M.FALLBACKS = { "web", "files", "lumen" }

function M.defaults()
  return {
    version = M.VERSION,
    placement = "auto",          -- attached: hangs from the bar; floating: a card in the upper third; auto: attached,
                                 -- floating over a fullscreen window
    width = "regular",
    preview = true,
    dim = true,
    -- Appearance (Settings → Appearance)
    kittyLook = false,           -- the card is a kitty window: kitty's colour, opacity and blur, no fade (kitty.luau);
                                 -- the fade, blur and card opacity below then don't apply, the border does
    blurSize = 6,                -- the blur behind the fade, Hyprland's blur size, 0 (none) to 12 (blur.sh). 6 is
                                 -- Hyprland's own, as behind kitty; softer ones leave windows' text as half-readable ghosts
    fadeOpacity = 35,            -- the fade's opacity, % (card.luau)
    cardOpacity = 90,            -- the floating card's opacity, % (card.luau); attached, it matches the bar
    border = true,               -- the outline round the card (card.luau)
    borderWidth = 1,             -- its width, px, 1 to 4
    onOpen = "bar",              -- bar: just the search bar; home: favourites and suggestions under it; down: the
                                 -- bar, and ↓ shows them
    keepSearch = 0,
    engine = M.ENGINES[1].url,
    root = { apps = true, windows = true, actions = true, quicklinks = true, snippets = true, scripts = true,
             calc = true, timers = true },
    fallbacks = { "web", "files", "lumen" },
    frecency = true,
    perSection = 5,
    confirmDanger = true,         -- Restart, Shut Down, Log Out and scripts that ask: Enter twice
    aliases = {},                 -- { [command key] = "ff" }
    hotkeys = {},                 -- { [command key] = "SUPER + ALT + F" }
    disabled = {},                -- { [command key] = true }: hidden from search
    favorites = {},               -- { command key, ... } in order
    -- their aliases (and snippets' keywords) are in `aliases` too, as "quicklinks:<id>" and "snippets:<id>"
    quicklinks = {},              -- { { id, name, link, glyph?, openWith?, kind = "link"|"command", fallback? } }
    snippets = {},                -- { { id, name, text } }
    scriptDirs = { "~/.config/noctalia/spotlight-scripts", "~/.local/share/spotlight/scripts" },
  }
end

local function str(v, d)
  if type(v) == "string" then return v end
  return d
end

local function oneOf(v, list, d)
  for _, x in list do
    if v == x then return v end
  end
  return d
end

local function map(v, keep)
  local out = {}
  if type(v) ~= "table" then return out end
  for k, x in v do
    if type(k) == "string" and keep(x) then out[k] = x end
  end
  return out
end

local function list(v, keep)
  local out = {}
  if type(v) ~= "table" then return out end
  for _, x in ipairs(v) do
    if keep(x) then table.insert(out, x) end
  end
  return out
end

-- An alias is one or more words of letters, digits and - _ . (what can be typed first in the search).
function M.cleanAlias(a)
  if type(a) ~= "string" then return nil end
  local t = a:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " "):lower()
  if t == "" or t:find("[^%w%-_%. ]") then return nil end
  return t
end

-- A Hyprland key combination: modifiers and one key, "+" between them ("SUPER + ALT + F"). Only these characters,
-- since hotkeys.lua is generated from it.
function M.cleanHotkey(h)
  if type(h) ~= "string" then return nil end
  local parts = {}
  for p in h:gmatch("[^+]+") do
    local t = p:gsub("^%s+", ""):gsub("%s+$", "")
    if t == "" or t:find("[^%w_]") then return nil end
    table.insert(parts, t)
  end
  if #parts < 2 then return nil end   -- a bare key would steal it from every app
  local mods = { SUPER = true, ALT = true, CTRL = true, SHIFT = true, CONTROL = true, MOD4 = true }
  for i = 1, #parts - 1 do
    if not mods[parts[i]:upper()] then return nil end
    parts[i] = parts[i]:upper()
  end
  if #parts[#parts] == 1 then parts[#parts] = parts[#parts]:upper() end   -- "f" and "F" are the same key; show it as F
  return table.concat(parts, " + ")
end

-- Fill in what's missing and drop what's malformed, so the rest of Spotlight can trust every field.
function M.normalize(raw)
  local d = M.defaults()
  if type(raw) ~= "table" then return d end
  local p = d
  p.placement = oneOf(raw.placement, M.PLACEMENTS, d.placement)
  p.width = M.WIDTHS[raw.width] and raw.width or d.width
  p.preview = raw.preview ~= false
  p.dim = raw.dim ~= false
  p.kittyLook = raw.kittyLook == true
  local blur = tonumber(raw.blurSize)
  if blur == nil and type(raw.blur) == "string" then blur = M.OLD_BLURS[raw.blur] end
  p.blurSize = math.clamp(math.floor(blur or d.blurSize), 0, M.BLUR_MAX)
  p.fadeOpacity = math.clamp(math.floor(tonumber(raw.fadeOpacity) or d.fadeOpacity), 0, 100)
  p.cardOpacity = math.clamp(math.floor(tonumber(raw.cardOpacity) or d.cardOpacity), 0, 100)
  p.border = raw.border ~= false
  p.borderWidth = math.clamp(math.floor(tonumber(raw.borderWidth) or d.borderWidth), 1, M.BORDER_MAX)
  p.onOpen = oneOf(raw.onOpen, { "bar", "down", "home" }, d.onOpen)
  p.keepSearch = oneOf(tonumber(raw.keepSearch), M.KEEP, d.keepSearch)
  p.engine = str(raw.engine, d.engine)
  if p.engine == "" then p.engine = d.engine end
  if type(raw.root) == "table" then
    for _, id in M.ROOT do
      if raw.root[id] ~= nil then p.root[id] = raw.root[id] == true end
    end
  end
  if type(raw.fallbacks) == "table" then
    p.fallbacks = list(raw.fallbacks, function(x) return oneOf(x, M.FALLBACKS, nil) ~= nil end)
  end
  p.frecency = raw.frecency ~= false
  p.perSection = math.clamp(math.floor(tonumber(raw.perSection) or d.perSection), 3, 12)
  p.confirmDanger = raw.confirmDanger ~= false
  p.aliases = {}
  for k, v in map(raw.aliases, function(x) return M.cleanAlias(x) ~= nil end) do p.aliases[k] = M.cleanAlias(v) end
  p.hotkeys = {}
  for k, v in map(raw.hotkeys, function(x) return M.cleanHotkey(x) ~= nil end) do p.hotkeys[k] = M.cleanHotkey(v) end
  p.disabled = map(raw.disabled, function(x) return x == true end)
  p.favorites = list(raw.favorites, function(x) return type(x) == "string" and x ~= "" end)
  local seen = {}
  p.quicklinks = {}
  for _, q in list(raw.quicklinks, function(x) return type(x) == "table" end) do
    local name, link = str(q.name, ""), str(q.link, "")
    local id = str(q.id, "")
    if id == "" then id = name:lower():gsub("[^%w]+", "-") end
    if name ~= "" and link ~= "" and not seen[id] then
      seen[id] = true
      table.insert(p.quicklinks, {
        id = id, name = name, link = link, glyph = str(q.glyph, nil),
        openWith = (str(q.openWith, "") ~= "") and q.openWith or nil,
        kind = q.kind == "command" and "command" or "link", fallback = q.fallback == true or nil,
      })
      -- an alias written on the quicklink itself (the import) moves to the one alias map
      local a = M.cleanAlias(q.alias)
      if a and not p.aliases["quicklinks:" .. id] then p.aliases["quicklinks:" .. id] = a end
    end
  end
  seen = {}
  p.snippets = {}
  for _, s in list(raw.snippets, function(x) return type(x) == "table" end) do
    local name, text = str(s.name, ""), str(s.text, "")
    local id = str(s.id, "")
    if id == "" then id = name:lower():gsub("[^%w]+", "-") end
    if name ~= "" and not seen[id] then
      seen[id] = true
      table.insert(p.snippets, { id = id, name = name, text = text })
      local k = M.cleanAlias(s.keyword)
      if k and not p.aliases["snippets:" .. id] then p.aliases["snippets:" .. id] = k end
    end
  end
  if type(raw.scriptDirs) == "table" then
    p.scriptDirs = list(raw.scriptDirs, function(x) return type(x) == "string" and x ~= "" end)
  end
  return p
end

-- The old plugin settings (web_shortcuts, command_shortcuts: { name = URL or command }) as quicklinks.
function M.migrate(web, cmds)
  local out = {}
  local function add(map0, kind)
    local names = {}
    if type(map0) == "table" then
      for k, v in map0 do
        if type(k) == "string" and type(v) == "string" and v ~= "" then table.insert(names, k) end
      end
    end
    table.sort(names)
    for _, k in names do
      table.insert(out, { id = k, name = KNOWN[k] or k, link = map0[k], alias = k, kind = kind,
                          glyph = KNOWN_GLYPH[k] or (kind == "command" and "terminal-2" or "world") })
    end
  end
  add(web, "link")
  add(cmds, "command")
  return out
end

-- A unique id for a new quicklink or snippet called `name` among `items`.
function M.newId(items, name)
  local base = (name or ""):lower():gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
  if base == "" then base = "item" end
  local taken = {}
  for _, x in items do taken[x.id] = true end
  local id, n = base, 1
  while taken[id] do
    n += 1
    id = base .. "-" .. n
  end
  return id
end

-- hotkeys.lua for Hyprland (config/hypr/desk/spotlight.lua loads it with no globals): { { keys, command key }, ... }.
-- Only cleanHotkey's characters reach the keys, and %q quotes the command keys.
function M.hotkeysLua(hotkeys)
  local keys = {}
  for k in hotkeys do table.insert(keys, k) end
  table.sort(keys)
  local lines = { "-- Spotlight's hotkeys, written by its Settings window. Edit them there." , "return {" }
  for _, k in keys do
    local h = M.cleanHotkey(hotkeys[k])
    if h then table.insert(lines, string.format("  { %q, %q },", h, k)) end
  end
  table.insert(lines, "}")
  return table.concat(lines, "\n") .. "\n"
end

-- ---- run time (noctalia.*) ----

function M.dir()
  return noctalia.pluginDataDir() or noctalia.expandPath("~/.local/state/noctalia/plugins/data/yoake/spotlight")
end

local function readJson(name)
  local path = M.dir() .. "/" .. name
  if not noctalia.fileExists(path) then return nil end
  local text = noctalia.readFile(path)
  if not text or text == "" then return nil end
  local ok, v = pcall(noctalia.json.decode, text)
  if ok and type(v) == "table" then return v end
  return nil
end

-- Written to a temporary file and renamed over the old one, so a reader never sees half a file.
local function writeJson(name, value)
  local dir = M.dir()
  noctalia.mkdirAll(dir)
  local text = noctalia.json.encode(value, true)
  if not text then return false end
  local tmp = dir .. "/." .. name .. ".tmp"
  local ok = noctalia.writeFile(tmp, text)
  if not ok then return false end
  return noctalia.renameFile(tmp, dir .. "/" .. name)
end

M.readJson, M.writeJson = readJson, writeJson   -- fonts.luau's stars (fonts.json)

-- The settings. The first time (no prefs.json yet) the old shortcut settings become quicklinks and the engine moves
-- over; that's written at once, so it happens only once.
-- First run: Spotlight's settings as the old plugin settings had them (old(key) reads one). Each old shortcut becomes
-- a quicklink whose alias is its keyword, so "gh noctalia" still works.
function M.fromOld(old)
  local web, cmds = old("web_shortcuts"), old("command_shortcuts")
  local p = M.normalize({ quicklinks = M.migrate(web, cmds) })
  local e = old("search_engine")
  if type(e) == "string" and e ~= "" then p.engine = e end
  return p
end

function M.load()
  local raw = readJson("prefs.json")
  if raw then return M.normalize(raw) end
  local p = M.fromOld(function(key)
    local ok, v = pcall(noctalia.getConfig, key)
    return ok and v or nil
  end)
  M.save(p)
  return p
end

function M.save(p)
  local ok = writeJson("prefs.json", p)
  if ok then
    pcall(noctalia.writeFile, M.dir() .. "/hotkeys.lua", M.hotkeysLua(p.hotkeys))
    -- live entries (the service, an open Spotlight) re-read on this
    noctalia.state.set("prefsRev", noctalia.nowMs())
  end
  return ok
end

function M.loadUsage()
  return readJson("usage.json") or {}
end

function M.saveUsage(u)
  return writeJson("usage.json", u)
end

return M
