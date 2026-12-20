--!nonstrict
-- Spotlight Settings: a window in the manner of Raycast's settings, opened with Ctrl+, in Spotlight, `> Spotlight
-- Settings`, or `noctalia msg panel-toggle yoake/spotlight:settings`. Tabs along the top:
--   General     where Spotlight opens (attached to the bar, floating, or Auto: floating over a fullscreen window), its
--               width, the preview, what an empty open shows, how long a search is kept, the web engine
--   Appearance  Match kitty (overrides all but the border), the fade round Spotlight (on/off, opacity), the blur
--               behind it, the card's border (on/off, width)
--   Commands    every app, action, quicklink, snippet and script command, like Raycast's Extensions table: give one
--               an alias or a hotkey, star it as a favourite, hide it from search
--   Quicklinks  named links and commands, with {query} where a search goes
--   Snippets    saved text with placeholders, pasted from Spotlight
--   Advanced    which kinds of results answer a plain search, fallback commands, ranking, script folders, reset
-- Every change is saved at once (prefs.luau, prefs.json); a hotkey is saved when it's applied, which also reloads
-- Hyprland so desk/spotlight.lua binds it.
local Prefs = require("./prefs.luau")
local Commands = require("./commands.luau")
local Apps = require("./apps.luau")
local Actions = require("./actions.luau")
local Scripts = require("./scripts.luau")
local Ctx = require("./ctx.luau")
local Fonts = require("./fonts.luau")

local FONT = Fonts.uiFont("Adwaita Sans")   -- Spotlight's, as layer.luau
local DETAIL_W = 300
-- opened from Spotlight's "Set Alias or Hotkey…": the cursor starts in that command's Alias box
local focusAlias = false

local P = Prefs.defaults()
local usage = {}
local tab = "general"
local filter = ""
local selKey = nil               -- Commands: the selected command's key
local selQuick = nil             -- Quicklinks: the id being edited
local selSnip = nil              -- Snippets: the id being edited
local hotkeyDraft = {}           -- [key] = text typed in the hotkey field, until applied
local notice = nil               -- { text, error } shown at the bottom
local confirmReset = false
local newDir = ""
local gen = 0                    -- bumped to recreate the inputs (after a reset, or a new selection)

local render

local function save(what)
  if Prefs.save(P) then
    notice = { text = what and ("Saved: " .. what) or "Saved" }
  else
    notice = { text = "Couldn't write " .. Prefs.dir() .. "/prefs.json", error = true }
  end
end

-- ---- building blocks ----

local function label(text, size, color, extra)
  local p = { text = text or "", fontSize = size or 14, fontFamily = FONT, color = color or "on_surface" }
  for k, v in (extra or {}) do p[k] = v end
  return ui.label(p)
end

-- A settings row as Raycast has them: the name and what it does on the left, the control on the right.
-- `off`: greyed out, as a setting another one overrides.
local function field(name, desc, control, key, off)
  return ui.row({ key = key or ("f:" .. name), gap = 16, align = "center", paddingV = 8, opacity = off and 0.45 or 1 }, {
    ui.column({ flexGrow = 1, gap = 3 }, {
      label(name, 14, "on_surface", { fontWeight = "medium" }),
      desc and label(desc, 12, "on_surface_variant", { maxWidth = 460, maxLines = 3 }) or nil,
    }),
    control,
  })
end

local function heading(text)
  return ui.column({ key = "h:" .. text, paddingV = 6 }, {
    label(string.upper(text), 11, "on_surface_variant", { fontWeight = "semibold", opacity = 0.8 }),
  })
end

local function seg(options, current, onPick, width)
  local opts, idx = {}, 0
  for i, o in options do
    table.insert(opts, { label = o[2], value = o[1] })
    if o[1] == current then idx = i - 1 end
  end
  return ui.segmented({ options = opts, selectedIndex = idx, width = width,
                        onChange = function(_i, value) onPick(value) end })
end

local function toggle(checked, onFlip, enabled)
  return ui.toggle({ checked = checked, enabled = enabled ~= false, onChange = function(v) onFlip(v == "true") end })
end

-- A slider with its value beside it. Saved as it moves (prefs.json is small); an open Spotlight picks it up next open.
local function slider(value, min, max, unit, onPick, enabled)
  return ui.row({ gap = 10, align = "center" }, {
    ui.slider({ min = min, max = max, step = 1, value = value, width = 220, enabled = enabled ~= false,
                onChange = function(v)
                  local n = math.floor((tonumber(v) or value) + 0.5)
                  if n ~= value then onPick(n) end
                end }),
    ui.row({ width = 52, justify = "end" }, {
      label(tostring(value) .. unit, 13, enabled == false and "on_surface_variant" or "on_surface"),
    }),
  })
end

-- ---- Appearance ----

local function appearance()
  -- Match kitty overrides the fade, the blur and the card's opacity (card.luau, kitty.luau); the border still applies.
  local k = P.kittyLook
  return {
    heading("Look"),
    field("Match kitty", "Draw the card like a kitty window: kitty's background colour, which follows the wallpaper, at "
          .. "kitty's opacity, over Hyprland's own blur, with no fade round it. Only the border below still applies.",
          toggle(k, function(v) P.kittyLook = v; save("match kitty"); render() end)),
    heading("Fade"),
    field("Fade the screen", "Cover everything around Spotlight with a grey glass while it's open, like a terminal "
          .. "window.",
          toggle(P.dim, function(v) P.dim = v; save("fade"); render() end, not k), nil, k),
    field("Opacity", "How solid the fade is: 0% leaves just the blur, 100% hides the screen.",
          slider(P.fadeOpacity, 0, 100, "%", function(n) P.fadeOpacity = n; save("fade opacity"); render() end,
                 P.dim and not k),
          "f:fadeOpacity", k),
    field("Blur", "How strongly the screen behind Spotlight is blurred. 0 is none; 6 is Hyprland's own blur, as behind "
          .. "a kitty window. Lower values leave text behind half-readable.",
          slider(P.blurSize, 0, Prefs.BLUR_MAX, "", function(n) P.blurSize = n; save("blur"); render() end, not k),
          nil, k),
    heading("Card"),
    field("Opacity", "How solid the floating card is: lower lets the blurred screen show through. Attached to the "
          .. "bar, the card matches the bar instead.",
          slider(P.cardOpacity, 0, 100, "%", function(n) P.cardOpacity = n; save("card opacity"); render() end,
                 P.placement ~= "attached" and not k), "f:cardOpacity", k),
    heading("Border"),
    field("Border", "An outline round the card in Hyprland's focused-window colour.",
          toggle(P.border, function(v) P.border = v; save("border"); render() end)),
    field("Width", nil,
          slider(P.borderWidth, 1, Prefs.BORDER_MAX, " px", function(n) P.borderWidth = n; save("border width"); render() end,
                 P.border), "f:borderWidth"),
  }
end

-- ---- General ----

local function engineIndex()
  for i, e in Prefs.ENGINES do
    if e.url == P.engine then return i end
  end
  return #Prefs.ENGINES + 1
end

local function general()
  local engines = {}
  for _, e in Prefs.ENGINES do table.insert(engines, e.name) end
  table.insert(engines, "Custom…")
  local ei = engineIndex()
  local kids = {
    heading("Window"),
    field("Position", "Attached hangs from the top bar; Floating is a card in the upper part of the screen. Auto is "
          .. "attached, and floats over a fullscreen window (a game, a video) so it never has to lift the bar.",
          seg({ { "auto", "Auto" }, { "attached", "Attached to bar" }, { "floating", "Floating" } }, P.placement,
              function(v) P.placement = v; save("position"); render() end)),
    field("Width", nil, seg({ { "compact", "Compact" }, { "regular", "Regular" }, { "wide", "Wide" } }, P.width,
          function(v) P.width = v; save("width"); render() end), "f:cardWidth"),
    field("Preview pane", "The selected result, big, beside the list.",
          toggle(P.preview, function(v) P.preview = v; save("preview"); render() end)),
    heading("Opening"),
    field("When opened", "Search bar only, your favourites and the commands you use most under it, or the bar with "
          .. "those a ↓ away.",
          seg({ { "bar", "Search bar" }, { "down", "On ↓" }, { "home", "Favourites & suggestions" } }, P.onOpen,
              function(v) P.onOpen = v; save("when opened"); render() end)),
    field("Keep last search", "How long Spotlight keeps what you typed after it closes (Raycast's Pop to Root).",
          seg({ { "0", "Never" }, { "30", "30 s" }, { "90", "90 s" }, { "300", "5 min" }, { "-1", "Always" } },
              tostring(P.keepSearch), function(v) P.keepSearch = tonumber(v) or 0; save("keep last search"); render() end)),
    field("Hotkey", "Tap Super, or Super+Space. Set in config/hypr/desk/spotlight.lua.",
          label("Super  ·  Super+Space", 13, "on_surface_variant")),
    heading("Web"),
    field("Search engine", "Where ! and the “Search the web” fallback go. %s is the search.",
          ui.select({ options = engines, selectedIndex = ei - 1, width = 220,
                      onChange = function(i)
                        local n = (tonumber(i) or 0) + 1
                        if Prefs.ENGINES[n] then
                          P.engine = Prefs.ENGINES[n].url
                          save("search engine")
                        end
                        render()
                      end })),
  }
  if ei > #Prefs.ENGINES then
    table.insert(kids, field("Custom engine", nil, ui.input({
      key = "engine:" .. gen, value = P.engine, width = 360, controlSize = "sm",
      onSubmit = function(v)
        if v ~= "" then P.engine = v; save("search engine") end
        render()
      end,
      onChange = function(v) if v:find("%%s") then P.engine = v; save("search engine") end end,
    })))
  end
  return kids
end

-- ---- Commands ----

local TYPE = { apps = "Application", actions = "Action", quicklinks = "Quicklink", snippets = "Snippet",
               scripts = "Script" }
local GLYPH = { apps = "app-window", actions = "bolt", quicklinks = "world", snippets = "text-caption",
                scripts = "script" }

local function allCommands()
  local out = {}
  local function add(src, rows)
    for _, r in rows do
      r.source = src
      r.key = src .. ":" .. tostring(r.id)
      table.insert(out, r)
    end
  end
  add("apps", Apps.all())
  local acts = {}
  for _, a in Actions.ACTIONS do table.insert(acts, Actions.lookup(a[1])) end
  add("actions", acts)
  local ql = {}
  for _, q in P.quicklinks do table.insert(ql, { id = q.id, title = q.name, glyph = q.glyph }) end
  add("quicklinks", ql)
  local sn = {}
  for _, s in P.snippets do table.insert(sn, { id = s.id, title = s.name, glyph = "text-caption" }) end
  add("snippets", sn)
  add("scripts", Scripts.all())
  return out
end

local function iconFor(r, size, color)
  if r.source == "apps" then
    local p = noctalia.appIconPath(r.id, size * 2)
    if p and p ~= "" then return ui.image({ path = p, width = size, height = size, fit = "contain" }) end
  end
  if r.emoji then return label(r.emoji, size * 0.8) end
  return ui.glyph({ name = r.glyph or GLYPH[r.source] or "point", size = size * 0.75, color = color or "on_surface_variant" })
end

local function commandDetail(r)
  if r == nil then
    return ui.column({ width = DETAIL_W, padding = 24, justify = "center", align = "center" }, {
      label("Select a command to give it an alias, a hotkey or a star.", 13, "on_surface_variant",
            { maxWidth = DETAIL_W - 48, textAlign = "center" }),
    })
  end
  local key = r.key
  local fav = Commands.isFavorite(P, key)
  local draft = hotkeyDraft[key]
  local hk = P.hotkeys[key]
  -- the Apply button, or Enter in the box
  local function applyHotkey()
    local v = hotkeyDraft[key] or hk or ""
    if v == "" then
      P.hotkeys[key] = nil
    else
      local h = Prefs.cleanHotkey(v)
      if not h then
        notice = { text = "A hotkey is modifiers and a key: SUPER + ALT + F", error = true }
        render()
        return
      end
      P.hotkeys[key] = h
    end
    hotkeyDraft[key] = nil
    save(v == "" and "hotkey removed" or "hotkey, Hyprland reloaded")
    noctalia.runAsync({ "hyprctl", "reload" })
    gen += 1
    render()
  end
  local kids = {
    ui.row({ gap = 12, align = "center" }, {
      ui.row({ width = 44, height = 44, align = "center", justify = "center" }, { iconFor(r, 40) }),
      ui.column({ flexGrow = 1, gap = 2 }, {
        label(r.title, 16, "on_surface", { fontWeight = "semibold", maxLines = 2, maxWidth = DETAIL_W - 100 }),
        label(TYPE[r.source] or r.source, 12, "on_surface_variant"),
      }),
    }),
    ui.box({ height = 6 }),
    label("Alias", 12, "on_surface_variant"),
    ui.input({ key = "alias:" .. key .. ":" .. gen, value = P.aliases[key] or "", placeholder = "e.g. ff",
               controlSize = "sm", focus = focusAlias,
               onChange = function(v)
                 local a = Prefs.cleanAlias(v)
                 if v == "" then
                   P.aliases[key] = nil
                   save("alias removed")
                 elseif a then
                   P.aliases[key] = a
                   save("alias “" .. a .. "”")
                 else
                   notice = { text = "An alias is letters, digits, spaces and - _ .", error = true }
                 end
                 render()
               end }),
    label("Typed exactly, it makes this the Top Hit. Words after it go to a quicklink or script.", 11,
          "on_surface_variant", { maxWidth = DETAIL_W - 48, maxLines = 2 }),
    ui.box({ height = 4 }),
    label("Hotkey", 12, "on_surface_variant"),
    ui.row({ gap = 8, align = "center" }, {
      ui.input({ key = "hotkey:" .. key .. ":" .. gen, value = hk or "", placeholder = "SUPER + ALT + F",
                 controlSize = "sm", flexGrow = 1,
                 onChange = function(v) hotkeyDraft[key] = v end,
                 onSubmit = function(v)
                   hotkeyDraft[key] = v
                   applyHotkey()
                 end }),
      ui.button({ text = "Apply", controlSize = "sm", variant = "primary", onClick = applyHotkey }),
    }),
    label(draft and draft ~= (hk or "") and "Apply to bind it (Hyprland reloads)." or
          "Works anywhere, Spotlight closed. Modifiers, then the key.", 11, "on_surface_variant",
          { maxWidth = DETAIL_W - 48, maxLines = 2 }),
    ui.box({ height = 4 }),
    ui.row({ align = "center", gap = 10 }, {
      label("Favourite", 13, "on_surface", { flexGrow = 1 }),
      toggle(fav, function(_v) Commands.toggleFavorite(P, key); save("favourites"); render() end),
    }),
    ui.row({ align = "center", gap = 10 }, {
      label("Show in search", 13, "on_surface", { flexGrow = 1 }),
      toggle(not P.disabled[key], function(v)
        P.disabled[key] = (not v) or nil
        save(v and "shown in search" or "hidden from search")
        render()
      end),
    }),
  }
  if fav then
    table.insert(kids, ui.row({ gap = 8 }, {
      ui.button({ text = "Move up", glyph = "arrow-up", controlSize = "sm", variant = "outline",
                  onClick = function() Commands.moveFavorite(P, key, -1); save("favourites"); render() end }),
      ui.button({ text = "Move down", glyph = "arrow-down", controlSize = "sm", variant = "outline",
                  onClick = function() Commands.moveFavorite(P, key, 1); save("favourites"); render() end }),
    }))
  end
  if usage[key] then
    table.insert(kids, ui.button({ text = "Reset ranking (" .. tostring(usage[key].n or 0) .. " runs)",
                                   glyph = "arrow-back-up", controlSize = "sm", variant = "ghost",
                                   onClick = function()
                                     usage[key] = nil
                                     Prefs.saveUsage(usage)
                                     notice = { text = "Ranking reset" }
                                     render()
                                   end }))
  end
  return ui.column({ key = "detail", width = DETAIL_W, paddingH = 20, paddingV = 16, gap = 6 }, kids)
end

local LIST_MAX = 160

local function commandsTab()
  local all = allCommands()
  local f = filter:lower()
  local shown = {}
  local selected = nil
  for _, r in all do
    local key = r.key
    local hay = (r.title .. " " .. (P.aliases[key] or "") .. " " .. (TYPE[r.source] or "")):lower()
    if f == "" or hay:find(f, 1, true) then
      table.insert(shown, r)
    end
    if key == selKey then selected = r end
  end
  local rows = {}
  for i, r in shown do
    if i > LIST_MAX then
      table.insert(rows, ui.row({ key = "more", height = 34, paddingH = 12, align = "center" }, {
        label((#shown - LIST_MAX) .. " more: type to narrow the list", 12, "on_surface_variant"),
      }))
      break
    end
    local key = r.key
    local isSel = key == selKey
    local off = P.disabled[key]
    local fg = isSel and "on_primary" or "on_surface"
    local sub = isSel and "on_primary" or "on_surface_variant"
    table.insert(rows, ui.row({
      key = "c:" .. key, height = 36, radius = 8, paddingH = 10, gap = 10, align = "center",
      fill = isSel and "primary/0.9" or nil, opacity = off and 0.5 or 1,
      onClick = function() selKey = key; focusAlias = false; render() end,
    }, {
      ui.row({ width = 22, height = 22, align = "center", justify = "center" }, { iconFor(r, 20, isSel and fg or nil) }),
      label(r.title, 13, fg, { maxLines = 1, flexGrow = 1, maxWidth = 260 }),
      ui.row({ width = 84 }, { label(TYPE[r.source] or "", 11, sub, { maxLines = 1 }) }),
      ui.row({ width = 56 }, { label(P.aliases[key] or "", 12, fg, { maxLines = 1 }) }),
      ui.row({ width = 96 }, { label(P.hotkeys[key] or "", 11, sub, { maxLines = 1 }) }),
      ui.row({ width = 18 }, { Commands.isFavorite(P, key) and ui.glyph({ name = "star", size = 13, color = fg }) or nil }),
    }))
  end
  local list = ui.column({ flexGrow = 1, gap = 6 }, {
    ui.input({ key = "filter:" .. gen, value = filter, placeholder = "Search commands, aliases…", controlSize = "sm",
               focus = not focusAlias,
               onChange = function(v) filter = v; render() end }),
    ui.row({ height = 22, paddingH = 10, gap = 10, align = "center" }, {
      ui.box({ width = 22 }),
      label("NAME", 10, "on_surface_variant", { flexGrow = 1 }),
      ui.row({ width = 84 }, { label("TYPE", 10, "on_surface_variant") }),
      ui.row({ width = 56 }, { label("ALIAS", 10, "on_surface_variant") }),
      ui.row({ width = 96 }, { label("HOTKEY", 10, "on_surface_variant") }),
      ui.box({ width = 18 }),
    }),
    ui.scroll({ key = "cmdlist", flexGrow = 1, gap = 1 }, rows),
  })
  return { ui.row({ flexGrow = 1, align = "stretch", gap = 0 }, {
    ui.column({ flexGrow = 1, paddingH = 16, paddingV = 12 }, { list }),
    ui.box({ width = 1, fill = "outline/0.25" }),
    commandDetail(selected),
  }) }
end

-- ---- Quicklinks and snippets (a list and the item's form) ----

local function itemList(items, selId, onPick, newText, onNew, glyphOf)
  local rows = {}
  for _, it in items do
    local isSel = it.id == selId
    local fg = isSel and "on_primary" or "on_surface"
    table.insert(rows, ui.row({
      key = "i:" .. it.id, height = 36, radius = 8, paddingH = 10, gap = 10, align = "center",
      fill = isSel and "primary/0.9" or nil, onClick = function() onPick(it.id) end,
    }, {
      ui.glyph({ name = glyphOf(it), size = 16, color = fg }),
      label(it.name, 13, fg, { maxLines = 1, flexGrow = 1 }),
    }))
  end
  if #rows == 0 then
    table.insert(rows, ui.row({ height = 36, paddingH = 10, align = "center" }, {
      label("None yet", 13, "on_surface_variant"),
    }))
  end
  return ui.column({ width = 260, paddingH = 12, paddingV = 12, gap = 8 }, {
    ui.button({ text = newText, glyph = "plus", controlSize = "sm", variant = "primary", onClick = onNew }),
    ui.scroll({ key = "items", flexGrow = 1, gap = 1 }, rows),
  })
end

local function find(items, id)
  for i, it in items do
    if it.id == id then return it, i end
  end
  return nil, nil
end

local function textField(name, value, key, onSet, opts)
  opts = opts or {}
  return ui.column({ gap = 4 }, {
    label(name, 12, "on_surface_variant"),
    ui.input({ key = key .. ":" .. gen, value = value or "", placeholder = opts.placeholder, controlSize = "sm",
               multiline = opts.multiline, height = opts.height, onChange = onSet }),
    opts.help and label(opts.help, 11, "on_surface_variant", { maxWidth = 520, maxLines = 3 }) or nil,
  })
end

local function quicklinksTab()
  local q = find(P.quicklinks, selQuick)
  local form
  if q == nil then
    form = ui.column({ flexGrow = 1, padding = 28, gap = 10, justify = "center", align = "center" }, {
      ui.glyph({ name = "world", size = 40, color = "on_surface_variant" }),
      label("Quicklinks open a link or run a command from Spotlight.", 14, "on_surface"),
      label("Put {query} in the link where a search goes: type the quicklink's alias and the search "
            .. "(“gh noctalia”), or press Tab on it in Spotlight.", 12, "on_surface_variant",
            { maxWidth = 460, textAlign = "center", maxLines = 3 }),
    })
  else
    local key = "quicklinks:" .. q.id
    form = ui.scroll({ key = "qform:" .. q.id, flexGrow = 1, paddingH = 24, paddingV = 16, gap = 12 }, {
      textField("Name", q.name, "qn:" .. q.id, function(v) if v ~= "" then q.name = v; save() end end),
      ui.column({ gap = 4 }, {
        label("Kind", 12, "on_surface_variant"),
        seg({ { "link", "Link" }, { "command", "Command" } }, q.kind,
            function(v) q.kind = v; save("kind"); render() end, 220),
      }),
      textField(q.kind == "command" and "Command" or "Link", q.link, "ql:" .. q.id,
                function(v) if v ~= "" then q.link = v; save() end end,
                { placeholder = q.kind == "command" and "kitty --directory ~/{query}" or "https://github.com/search?q={query}",
                  help = "{query} (or %s): what's typed for it, " .. (q.kind == "command" and "shell-quoted" or "URL-encoded")
                         .. ". Also {clipboard}, {date}, {time}, {uuid}." }),
      textField("Alias", P.aliases[key], "qa:" .. q.id, function(v)
        local a = Prefs.cleanAlias(v)
        P.aliases[key] = a
        save()
      end, { placeholder = "gh", help = "Type it in Spotlight, then a space and the search." }),
      q.kind == "link" and textField("Open with", q.openWith, "qo:" .. q.id, function(v)
        q.openWith = v ~= "" and v or nil
        save()
      end, { placeholder = "default browser", help = "A command to open it with, e.g. brave --incognito." }) or nil,
      textField("Icon", q.glyph, "qg:" .. q.id, function(v) q.glyph = v ~= "" and v or nil; save() end,
                { placeholder = "world", help = "A Tabler icon name (tabler.io/icons)." }),
      ui.row({ align = "center", gap = 10 }, {
        ui.column({ flexGrow = 1, gap = 2 }, {
          label("Fallback command", 13, "on_surface"),
          label("Offer it under “Use … with” for every search.", 11, "on_surface_variant"),
        }),
        toggle(q.fallback == true, function(v) q.fallback = v or nil; save("fallback"); render() end),
      }),
      ui.row({ gap = 8 }, {
        ui.button({ text = "Delete Quicklink", glyph = "trash", variant = "destructive", controlSize = "sm",
                    onClick = function()
                      local _, i = find(P.quicklinks, q.id)
                      if i then table.remove(P.quicklinks, i) end
                      P.aliases[key], P.hotkeys[key], P.disabled[key] = nil, nil, nil
                      selQuick = nil
                      save("quicklink deleted")
                      render()
                    end }),
      }),
    })
  end
  return { ui.row({ flexGrow = 1, align = "stretch" }, {
    itemList(P.quicklinks, selQuick, function(id) selQuick = id; gen += 1; render() end, "New Quicklink", function()
      local id = Prefs.newId(P.quicklinks, "quicklink")
      table.insert(P.quicklinks, { id = id, name = "New Quicklink", link = "https://example.com/search?q={query}",
                                   kind = "link" })
      selQuick = id
      gen += 1
      save("new quicklink")
      render()
    end, function(it) return it.glyph or (it.kind == "command" and "terminal-2" or "world") end),
    ui.box({ width = 1, fill = "outline/0.25" }),
    form,
  }) }
end

local function snippetsTab()
  local s = find(P.snippets, selSnip)
  local form
  if s == nil then
    form = ui.column({ flexGrow = 1, padding = 28, gap = 10, justify = "center", align = "center" }, {
      ui.glyph({ name = "text-caption", size = 40, color = "on_surface_variant" }),
      label("Snippets are text you paste from Spotlight.", 14, "on_surface"),
      label("Give one a keyword to find it by name. Enter pastes it into the window you were in (with wtype; "
            .. "Ctrl+Enter only copies it).", 12, "on_surface_variant",
            { maxWidth = 460, textAlign = "center", maxLines = 3 }),
    })
  else
    local key = "snippets:" .. s.id
    form = ui.column({ key = "sform:" .. s.id, flexGrow = 1, paddingH = 24, paddingV = 16, gap = 12 }, {
      textField("Name", s.name, "sn:" .. s.id, function(v) if v ~= "" then s.name = v; save() end end),
      textField("Keyword", P.aliases[key], "sk:" .. s.id, function(v)
        P.aliases[key] = Prefs.cleanAlias(v)
        save()
      end, { placeholder = "addr", help = "Typed exactly in Spotlight, this snippet is the Top Hit." }),
      textField("Text", s.text, "st:" .. s.id, function(v) s.text = v; save() end,
                { multiline = true, height = 170,
                  help = "{clipboard}, {date}, {time}, {datetime}, {day}, {date format=\"%d.%m.%Y\"}, {uuid}, "
                         .. "{cursor} (dropped)." }),
      ui.row({ gap = 8 }, {
        ui.button({ text = "Delete Snippet", glyph = "trash", variant = "destructive", controlSize = "sm",
                    onClick = function()
                      local _, i = find(P.snippets, s.id)
                      if i then table.remove(P.snippets, i) end
                      P.aliases[key], P.hotkeys[key], P.disabled[key] = nil, nil, nil
                      selSnip = nil
                      save("snippet deleted")
                      render()
                    end }),
      }),
    })
  end
  return { ui.row({ flexGrow = 1, align = "stretch" }, {
    itemList(P.snippets, selSnip, function(id) selSnip = id; gen += 1; render() end, "New Snippet", function()
      local id = Prefs.newId(P.snippets, "snippet")
      table.insert(P.snippets, { id = id, name = "New Snippet", text = "" })
      selSnip = id
      gen += 1
      save("new snippet")
      render()
    end, function(_it) return "text-caption" end),
    ui.box({ width = 1, fill = "outline/0.25" }),
    form,
  }) }
end

-- ---- Advanced ----

local ROOT_NAMES = { apps = "Applications", windows = "Open windows", actions = "Actions and window commands",
                     quicklinks = "Quicklinks", snippets = "Snippets", scripts = "Script commands",
                     calc = "Calculator (when the search looks like a sum)",
                     timers = "Timers (timer 10m tea, timer 3pm)" }
local FALLBACK_NAMES = { web = "Search the web", files = "Search files", lumen = "Ask Lumen" }

local function hasFallback(id)
  for _, f in P.fallbacks do
    if f == id then return true end
  end
  return false
end

local function advanced()
  local kids = { heading("Plain search answers with") }
  for _, id in Prefs.ROOT do
    table.insert(kids, field(ROOT_NAMES[id], nil, toggle(P.root[id] ~= false, function(v)
      P.root[id] = v
      save(ROOT_NAMES[id])
      render()
    end), "root:" .. id))
  end
  table.insert(kids, ui.label({ text = "Prefixes still reach each one: , quicklinks · ; snippets · $ scripts · > actions · "
                                       .. "@ windows · / files · = calculator · ! web · ? Lumen · ~ Tankobon · # Streamless",
                                fontSize = 11, fontFamily = FONT, color = "on_surface_variant", maxWidth = 760 }))
  table.insert(kids, heading("Fallback commands"))
  table.insert(kids, ui.label({ text = "Listed under every search as “Use … with”, and selected when nothing else "
                                       .. "matches. Quicklinks can be fallbacks too (Quicklinks tab).",
                                fontSize = 12, fontFamily = FONT, color = "on_surface_variant", maxWidth = 760 }))
  for _, id in Prefs.FALLBACKS do
    table.insert(kids, field(FALLBACK_NAMES[id], nil, toggle(hasFallback(id), function(v)
      local out = {}
      for _, f in Prefs.FALLBACKS do
        if (f == id and v) or (f ~= id and hasFallback(f)) then table.insert(out, f) end
      end
      P.fallbacks = out
      save("fallbacks")
      render()
    end), "fb:" .. id))
  end
  table.insert(kids, heading("Ranking"))
  table.insert(kids, field("Learn from use", "What you open most, and the letters you open it with, rank first "
                           .. "next time (frecency).", toggle(P.frecency, function(v)
    P.frecency = v
    save("ranking")
    render()
  end)))
  table.insert(kids, field("Rows per section", tostring(P.perSection), ui.slider({
    min = 3, max = 12, step = 1, value = P.perSection, width = 220,
    onChange = function(v) P.perSection = math.floor(tonumber(v) or 5); render() end,
    onDragEnd = function() save("rows per section") end,
  })))
  table.insert(kids, field("Confirm restart, shut down and log out", "Enter twice for those, and for scripts that ask.",
                           toggle(P.confirmDanger, function(v) P.confirmDanger = v; save("confirmation"); render() end)))
  table.insert(kids, field("Forget all rankings", nil, ui.button({ text = "Reset", controlSize = "sm",
    variant = "outline", onClick = function()
      usage = {}
      Prefs.saveUsage(usage)
      notice = { text = "Rankings reset" }
      render()
    end })))
  table.insert(kids, heading("Script command folders"))
  for i, d in P.scriptDirs do
    table.insert(kids, ui.row({ key = "dir:" .. i, gap = 8, align = "center", paddingV = 2 }, {
      ui.glyph({ name = "folder", size = 16, color = "on_surface_variant" }),
      label(d, 13, "on_surface", { flexGrow = 1 }),
      ui.button({ glyph = "folder-open", controlSize = "sm", variant = "ghost", tooltip = "Open",
                  onClick = function()
                    local path = noctalia.expandPath(d)
                    noctalia.mkdirAll(path)
                    noctalia.openPath(path)
                  end }),
      ui.button({ glyph = "x", controlSize = "sm", variant = "ghost", tooltip = "Remove",
                  onClick = function() table.remove(P.scriptDirs, i); save("script folders"); render() end }),
    }))
  end
  table.insert(kids, ui.row({ gap = 8, align = "center" }, {
    ui.input({ key = "newdir:" .. gen, value = "", placeholder = "Add a folder: ~/scripts", controlSize = "sm",
               flexGrow = 1, onChange = function(v) newDir = v end,
               onSubmit = function(v) newDir = v end }),
    ui.button({ text = "Add", controlSize = "sm", onClick = function()
      if newDir ~= "" then
        table.insert(P.scriptDirs, newDir)
        newDir = ""
        gen += 1
        save("script folders")
        render()
      end
    end }),
  }))
  table.insert(kids, label("Executable files with Raycast's @raycast.title comments (github.com/raycast/script-commands).",
                           11, "on_surface_variant"))
  table.insert(kids, heading("Data"))
  table.insert(kids, field("Settings folder", Prefs.dir(), ui.button({ text = "Open", controlSize = "sm",
    variant = "outline", onClick = function() noctalia.openPath(Prefs.dir()) end })))
  table.insert(kids, field("Reset all settings", "Aliases, hotkeys, favourites, quicklinks and snippets go too.",
    ui.button({ text = confirmReset and "Click again to reset" or "Reset…", controlSize = "sm",
                variant = "destructive", onClick = function()
                  if not confirmReset then
                    confirmReset = true
                    render()
                    return
                  end
                  confirmReset = false
                  P = Prefs.defaults()
                  gen += 1
                  save("everything reset")
                  noctalia.runAsync({ "hyprctl", "reload" })
                  render()
                end })))
  return kids
end

-- ---- the window ----

local TABS = {
  { "general", "General", "settings" },
  { "appearance", "Appearance", "palette" },
  { "commands", "Commands", "list-search" },
  { "quicklinks", "Quicklinks", "world" },
  { "snippets", "Snippets", "text-caption" },
  { "advanced", "Advanced", "adjustments" },
}

local function toolbar()
  local items = {}
  for _, t in TABS do
    local on = t[1] == tab
    local fg = on and "primary" or "on_surface_variant"
    table.insert(items, ui.column({
      key = "tab:" .. t[1], width = 92, height = 56, radius = 10, gap = 4, align = "center", justify = "center",
      fill = on and "primary/0.14" or nil,
      onClick = function()
        tab = t[1]
        confirmReset = false
        notice = nil
        render()
      end,
    }, {
      ui.glyph({ name = t[3], size = 20, color = fg }),
      label(t[2], 12, fg, { fontWeight = on and "semibold" or "normal" }),
    }))
  end
  return ui.row({ height = 72, align = "center", paddingH = 12 }, {
    ui.row({ width = 140, align = "center", gap = 8 }, {
      ui.glyph({ name = "search", size = 18, color = "primary" }),
      label("Spotlight", 15, "on_surface", { fontWeight = "semibold" }),
    }),
    ui.row({ flexGrow = 1, justify = "center", gap = 4 }, items),
    ui.row({ width = 140, justify = "end" }, {
      ui.button({ glyph = "x", variant = "ghost", controlSize = "sm", tooltip = "Close (Esc)",
                  onClick = function() panel.close() end }),
    }),
  })
end

render = function()
  local body
  if tab == "general" then
    body = { ui.scroll({ key = "general", flexGrow = 1, paddingH = 48, paddingV = 12, gap = 2 }, general()) }
  elseif tab == "appearance" then
    body = { ui.scroll({ key = "appearance", flexGrow = 1, paddingH = 48, paddingV = 12, gap = 2 }, appearance()) }
  elseif tab == "commands" then
    body = commandsTab()
  elseif tab == "quicklinks" then
    body = quicklinksTab()
  elseif tab == "snippets" then
    body = snippetsTab()
  else
    body = { ui.scroll({ key = "advanced", flexGrow = 1, paddingH = 48, paddingV = 12, gap = 2 }, advanced()) }
  end
  local status = ui.row({ height = 28, paddingH = 16, align = "center" }, {
    label(notice and notice.text or "Changes are saved as you make them.", 11,
          notice and notice.error and "error" or "on_surface_variant", { flexGrow = 1, maxLines = 1 }),
    label("Esc closes", 11, "on_surface_variant"),
  })
  local kids = { toolbar(), ui.box({ height = 1, fill = "outline/0.25" }) }
  table.insert(kids, ui.column({ flexGrow = 1, align = "stretch" }, body))
  table.insert(kids, ui.box({ height = 1, fill = "outline/0.25" }))
  table.insert(kids, status)
  panel.render(ui.column({ flexGrow = 1, align = "stretch" }, kids))
end

function onOpen(context)
  Ctx.refresh()
  P = Prefs.load()
  usage = Prefs.loadUsage()
  gen += 1
  notice = nil
  confirmReset = false
  focusAlias = false
  -- "Set Alias or Hotkey…" (Ctrl+K in Spotlight) or Ctrl+, on a row: straight to that command
  local focus = noctalia.state.get("settingsFocus")
  if type(focus) == "table" and type(focus.key) == "string" and noctalia.nowMs() - (focus.at or 0) < 5000 then
    tab = "commands"
    selKey = focus.key
    filter = ""
    focusAlias = true
    noctalia.state.set("settingsFocus", nil)
  elseif type(context) == "string" and context ~= "" then
    for _, t in TABS do
      if t[1] == context then tab = context end
    end
  end
  -- apps and scripts come from the same readers Spotlight uses; re-render once they're in
  pcall(Apps.open)
  pcall(Scripts.open)
  Apps.whenLoaded(function() render() end)
  Scripts.whenLoaded(function() render() end)
  render()
end
