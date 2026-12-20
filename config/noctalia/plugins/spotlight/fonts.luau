--!nonstrict
-- & Fonts: the installed fonts, each row in its own face, and Nerd Fonts' to get. "Fonts" in > Actions opens it.
--   &            ★ Favourites, Installed, Get from Nerd Fonts (the ones not installed yet)
--   &fira        the same three, only what matches
--   Enter        a font: use it (Noctalia, Spotlight, apps started from now on; the terminal too if it's monospaced)
--                a Nerd Font: download it (the service runs it; a notification says when it's there)
--   Ctrl+Enter   star / unstar a font
--   Ctrl+K       interface only, terminal only, favourite, copy the name, reset; a Nerd Font's page
-- The work is config/hypr/scripts/yoake-font's (what "use" changes, and why nothing tsukiyo shares is written).
-- The stars live in fonts.json in Spotlight's data folder (prefs.luau).
local Prefs = require("./prefs.luau")
local Rank = require("./rank.luau")

local M = { id = "fonts", section = "Fonts", symbol = "&", hint = "Fonts", emptyLists = true }

local BIN = noctalia.getenv("YOAKE_FONT") or noctalia.expandPath("~/.config/hypr/scripts/yoake-font")
local CHOICE = (noctalia.getenv("XDG_STATE_HOME") or noctalia.expandPath("~/.local/state")) .. "/yoake/fonts.json"
-- a looser fuzzy hit isn't a match: "iose" scattered through "LIberatiOn SErif" scores ~0.6 (rank.luau's TOP_MIN)
local MIN = 0.75

M.SAMPLE = "The quick brown fox jumps over the lazy dog"
M.DIGITS = "0123456789  {} [] () <> != => &@#"
M.NERD = "\u{e7c5}  \u{f121}  \u{e702}  \u{f07b}  \u{f303}  \u{e62b}  \u{f0e7}"

-- The interface font picked here (Spotlight's own text follows it), or `fallback` before anything was picked.
function M.uiFont(fallback)
  if not noctalia.fileExists(CHOICE) then return fallback end
  local ok, v = pcall(noctalia.json.decode, noctalia.readFile(CHOICE) or "")
  if ok and type(v) == "table" and type(v.ui) == "string" and v.ui ~= "" then return v.ui end
  return fallback
end

-- ---- stars ----

local favs = nil   -- { [family] = true }
local function loadFavs()
  if favs then return favs end
  favs = {}
  local raw = Prefs.readJson("fonts.json")
  if raw and type(raw.favorites) == "table" then
    for _, f in raw.favorites do
      if type(f) == "string" then favs[f] = true end
    end
  end
  return favs
end

local function toggleFav(family)
  local f = loadFavs()
  f[family] = (not f[family]) or nil
  local list = {}
  for k in f do table.insert(list, k) end
  table.sort(list)
  Prefs.writeJson("fonts.json", { favorites = list })
end

-- ---- what yoake-font answers (kept for this open; the catalog is cached on disk by yoake-font itself) ----

local installed = nil   -- { current = { ui, mono }, families = { { family, mono, styles, user, variants } } }
local catalog = nil     -- { { name, family, original, description, license, mono, installed } }

local function fetch(args, cb)
  noctalia.runAsync({ BIN, table.unpack(args) }, function(result)
    local ok, v = pcall(noctalia.json.decode, result.stdout or "")
    cb(ok and type(v) == "table" and v or nil, result)
  end)
end

local function inUse(family, current)
  if type(current) ~= "string" or current == "" then return false end
  -- "FiraCode Nerd Font Light" is FiraCode Nerd Font at one weight
  return current == family or current:sub(1, #family + 1) == family .. " "
end

local function score(term, ...)
  if term == "" then return 1 end
  local best = 0
  for _, s in { ... } do
    if type(s) == "string" and s ~= "" then
      local v = Rank.norm(noctalia.fuzzyScore(term, s), term)
      local low, t = s:lower(), term:lower()
      if low:sub(1, #t) == t then v = math.max(v, 0.98) end
      for w in low:gmatch("%S+") do
        if w:sub(1, #t) == t then v = math.max(v, 0.9) end
      end
      best = math.max(best, v)
    end
  end
  return best >= MIN and best or 0
end

local function fontRow(f, s, current, starred)
  local ui, mono = inUse(f.family, current.ui), inUse(f.family, current.mono)
  local bits = {}
  if ui and mono then table.insert(bits, "In use")
  elseif ui then table.insert(bits, "Interface")
  elseif mono then table.insert(bits, "Terminal") end
  table.insert(bits, f.mono and "Monospaced" or "Proportional")
  local n = type(f.styles) == "table" and #f.styles or 0
  if n > 0 then table.insert(bits, n == 1 and "1 style" or (tostring(n) .. " styles")) end
  return {
    id = "font:" .. f.family, title = f.family, font = f.family, glyph = "typography", subtitle = table.concat(bits, " · "),
    family = f.family, mono = f.mono, styles = f.styles, variants = f.variants, star = starred or nil,
    inUse = (ui or mono) or nil, score = s, altHint = starred and "Unstar" or "Star",
    group = starred and "★ Favourites" or "Installed", groupAt = starred and 1 or 2,
  }
end

local function nerdRow(n, s)
  return {
    id = "get:" .. n.name, title = n.family, glyph = "download", nerd = n, score = s, primary = "Get Font",
    subtitle = "Nerd Fonts" .. (n.description ~= "" and (" · " .. n.description) or ""),
    group = "Get from Nerd Fonts", groupAt = 3,
  }
end

local function build(term)
  local out = {}
  local f = loadFavs()
  local current = installed and installed.current or {}
  for _, fam in (installed and installed.families or {}) do
    if type(fam) == "table" and type(fam.family) == "string" then
      local s = score(term, fam.family)
      if s > 0 then table.insert(out, fontRow(fam, s, current, f[fam.family] == true)) end
    end
  end
  for _, n in (catalog or {}) do
    if type(n) == "table" and type(n.name) == "string" and not n.installed then
      local s = score(term, n.family, n.original, n.name)
      if s > 0 then table.insert(out, nerdRow(n, s * 0.99)) end
    end
  end
  if #out == 0 then
    out[1] = { id = "", title = term ~= "" and "No fonts match" or "No fonts found", subtitle = term, glyph = "typography" }
  end
  return out
end

function M.query(term, done, _prefixed, guard)
  if not noctalia.fileExists(BIN) then
    done({ { id = "", title = "yoake-font isn't there", subtitle = BIN, glyph = "alert-triangle" } })
    return
  end
  -- a bare "&" reads them afresh (a font got since the last open shows up); typing after it reuses them
  if installed and catalog and term ~= "" then
    done(build(term))
    return
  end
  local waiting = 2
  local function one()
    waiting -= 1
    if waiting == 0 then done(build(term)) end
  end
  fetch({ "list" }, guard(function(v)
    installed = v or { current = {}, families = {} }
    one()
  end))
  fetch({ "catalog" }, guard(function(v)
    catalog = v or {}
    one()
  end))
end

-- The service runs it (svc.luau), so it outlives Spotlight closing; mode "silent": its last line shows in the OSD.
local function job(args, title)
  local argv = { BIN }
  for _, a in args do table.insert(argv, a) end
  noctalia.state.set("job", { argv = argv, title = title, mode = "silent", at = noctalia.nowMs() })
end

function M.activate(row, alt)
  if row.nerd then
    if alt then
      noctalia.runAsync({ "xdg-open", "https://www.nerdfonts.com/font-downloads" })
      return nil
    end
    -- a download can take a minute (Iosevka, Noto): detached, it tells when it's done with a notification
    noctalia.runAsync({ "setsid", "-f", BIN, "get", row.nerd.name })
    noctalia.notify("Fonts", "Getting " .. row.nerd.family .. "…")
    return nil
  end
  if alt then
    toggleFav(row.family)
    return { stay = true }
  end
  job({ "apply", row.family }, "Fonts")
  if installed then installed.current = { ui = row.family, mono = row.mono and row.family or installed.current.mono } end
  return nil
end

function M.actions(row)
  if row.nerd then
    return {
      { id = "site", title = "Show on nerdfonts.com", glyph = "world", key = "Ctrl ↵" },
      { id = "copy", title = "Copy Font Name", glyph = "copy" },
    }
  end
  local out = {
    { id = "star", title = row.star and "Remove from Favourites" or "Add to Favourites",
      glyph = row.star and "star-off" or "star", key = "Ctrl ↵" },
    { id = "ui", title = "Use for the Interface Only", glyph = "layout-navbar" },
  }
  if row.mono then table.insert(out, { id = "mono", title = "Use for the Terminal Only", glyph = "terminal-2" }) end
  table.insert(out, { id = "copy", title = "Copy Font Name", glyph = "copy" })
  table.insert(out, { id = "reset", title = "Reset to the Default Fonts", glyph = "arrow-back-up" })
  return out
end

-- -> { stay = true } keeps Spotlight open (layer.luau).
function M.runAction(row, id)
  if id == "copy" then
    noctalia.copyToClipboard(row.family or (row.nerd and row.nerd.family) or row.title, "text/plain")
  elseif id == "site" then
    noctalia.runAsync({ "xdg-open", "https://www.nerdfonts.com/font-downloads" })
  elseif id == "star" then
    toggleFav(row.family)
    return { stay = true }
  elseif id == "ui" then
    job({ "apply", row.family, "--ui" }, "Fonts")
  elseif id == "mono" then
    job({ "apply", row.family, "--mono" }, "Fonts")
  elseif id == "reset" then
    job({ "reset" }, "Fonts")
  end
  return nil
end

return M
