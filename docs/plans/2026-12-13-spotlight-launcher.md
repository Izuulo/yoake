# Spotlight Launcher Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the look of Noctalia's launcher with tsukiyo's Spotlight: a `yoake/spotlight` Noctalia panel plugin, a search bar that grows into sectioned results, with Spotlight's prefixes.

**Architecture:** One Noctalia plugin with one floating `[[panel]]` (`height = "content"`). `panel.luau` owns the search state and draws it. Each kind of result is a small module at the plugin root (`apps.luau`, `calc.luau`, …) with the same shape. Pure logic (prefix parsing, sections, Top Hit, `.desktop` parsing) lives in `rank.luau` and `desktop.luau`, which use no `noctalia.*` calls so the plain `luau` binary can test them.

**Tech Stack:** Noctalia 5.7 Luau plugins (`plugin_api = 61`), `ui.*` declarative UI, Hyprland Lua binds, plain `luau` CLI for tests, `tests/run.sh`.

**Spec:** `docs/specs/2026-12-13-spotlight-launcher-design.md`

## Global Constraints

- Plugin id `yoake/spotlight`, panel id `search` → toggled with `noctalia msg panel-toggle yoake/spotlight:search`.
- Panel: `width = 640`, `height = "content"`, `max_height = 560`, `placement = "floating"`, `keyboard_focus = "exclusive"`.
- Opens as just the search bar: no pinned apps, no preview pane.
- Placeholder text exactly `Spotlight Search`; search field `fontSize = 22`.
- Rows: 44 px high, radius 10, 28 px icon, title 15 px; selected row `fill = "primary/0.9"` with `on_primary` text, subtitle (12 px, 60% opacity) only on the selected row.
- Plain search: up to 5 rows per section, Top Hit first. Under a prefix: only that source, up to 50 rows, no Top Hit.
- Section order: Applications, Windows, Actions, Files, Web, Tankobon, Lumen, Calculator.
- Prefixes: `=` calc, `@` windows, `>` actions, `/` files, `!` web, `~` Tankobon, `?` Lumen. Only apps, windows and actions answer plain search.
- `~` typed into an empty search opens the Tankobon panel (`yoake/tankobon:library`) and closes Spotlight.
- Unchanged: Super+. (`launcher /emo`), Super+/ (`launcher /keys`), Super+V clipboard; `plugins/keys` stays.
- No personal details in committed files (no `/home/<user>/` paths): `tests/run.sh` greps for them.
- `~/.config/noctalia` points at this checkout, so every edit is live in the running shell.
- Commit messages follow the repo's style: one plain sentence saying what changed, no `feat:` prefixes.

## Spec adjustments made while planning

Three spec details turned out wrong or unneeded once the code was laid out; Task 6 writes them into the spec:
1. **Results scroll.** Top Hit plus three full sections is taller than 560 px, so the results sit in a `ui.scroll` that keeps the selected row in view (`revealKey`). The spec's "nothing scrolls" goes.
2. **Top Hit** is the best row with a score above 0, not ≥ 0.5: `noctalia.fuzzyScore`'s scale isn't documented, so a fixed threshold can't be trusted.
3. **No 80 ms debounce.** Noctalia's plugin API has no timer; stale answers are already dropped by the sequence number, and the only per-keystroke processes are `hyprctl clients` (plain search) and the prefixed sources.
4. **Flat layout.** Modules sit at the plugin root (`apps.luau`, not `sources/apps.luau`): `require("./x.luau")` is the form proven in `plugins/claude`; parent-relative requires inside Noctalia are untested.

## File Structure

```
config/noctalia/plugins/spotlight/
  plugin.toml          -- manifest: the one [[panel]]
  panel.luau           -- search state, rendering, keys, activation
  rank.luau            -- pure: parse(text, symbols), merge(answers, order, prefixed), flatten, step
  desktop.luau         -- pure: .desktop parsing, ids, collect (first directory wins)
  apps.luau            -- Applications (global)
  windows.luau         -- @ Windows (global)
  actions.luau         -- > Actions (global)
  calc.luau            -- = Calculator
  web.luau             -- ! Web
  files.luau           -- / Files
  tankobon.luau        -- ~ Tankobon
  lumen.luau           -- ? Lumen
  tankobon-open.sh     -- copy of plugins/tankobon/open.sh
tests/spotlight_test.luau   -- rank + desktop tests (plain luau)
tests/run.sh                -- runs the test when luau is installed
```

Deleted in Task 6: `plugins/calc`, `windows`, `actions`, `web`, `files`, `lumen`; `plugins/tankobon/provider.luau` and its `[[launcher_provider]]`.

### The source module shape (every result module returns this table)

```lua
{
  id = "windows",             -- answers[id], BY_ID[id]
  section = "Windows",        -- section header
  symbol = "@",               -- prefix (nil for apps)
  hint = "Open windows",      -- shown under the bar when only the prefix is typed
  global = true,              -- also answers plain search (apps, windows, actions)
  emptyLists = true,          -- the bare prefix lists rows instead of showing the hint (windows, actions, tankobon)
  open = function() end,      -- optional: called on every panel open
  query = function(term, done, prefixed) end,  -- calls done(rows) one or more times
  activate = function(row, alt) end,           -- runs the row; the panel closes afterwards
}
-- row: { id: string, title: string, subtitle: string?, icon: string?, glyph: string?, score: number?, alt: string? }
-- id == "" marks a hint/error row: shown dim, never activated. The panel adds row.source = module id.
```

---

### Task 1: rank.luau and its tests

**Files:**
- Create: `config/noctalia/plugins/spotlight/rank.luau`
- Create: `tests/spotlight_test.luau`
- Modify: `tests/run.sh` (before the `# Plugins (Luau, …)` block)

**Interfaces:**
- Produces: `Rank.trim(s) -> string`; `Rank.parse(text, symbols) -> { source: string?, term: string }` (symbols: `{ [char] = id }`); `Rank.merge(answers, order, prefixed) -> { { key, title, rows } }` (order: list of `{ id, section }`, prefixed: id or nil); `Rank.flatten(sections) -> rows`; `Rank.step(sel, n, dir) -> number`; `Rank.PER_SECTION = 5`, `Rank.PREFIXED = 50`.

- [ ] **Step 1: Make sure `luau` is installed**

Run: `command -v luau`
Expected: a path. If empty, stop and ask the user to run `sudo pacman -S luau` (don't run sudo yourself).

- [ ] **Step 2: Write the failing test**

`tests/spotlight_test.luau`:

```lua
--!nonstrict
-- Spotlight's pure logic (config/noctalia/plugins/spotlight): rank.luau and desktop.luau, with the plain luau binary.
-- Run: luau tests/spotlight_test.luau  (tests/run.sh runs it when luau is installed)
local Rank = require("../config/noctalia/plugins/spotlight/rank")

local failures = 0
local function check(name, cond)
  if not cond then
    failures += 1
    print("FAIL: " .. name)
  end
end

local SYMBOLS = { ["="] = "calc", ["@"] = "windows", [">"] = "actions", ["/"] = "files", ["!"] = "web",
                  ["~"] = "tankobon", ["?"] = "lumen" }
local ORDER = {
  { id = "apps", section = "Applications" }, { id = "windows", section = "Windows" },
  { id = "actions", section = "Actions" }, { id = "calc", section = "Calculator" },
}

-- parse
do
  local p = Rank.parse("  firefox ", SYMBOLS)
  check("plain text has no source", p.source == nil and p.term == "firefox")
  for sym, id in SYMBOLS do
    local q = Rank.parse(sym .. " term ", SYMBOLS)
    check("prefix " .. sym .. " -> " .. id, q.source == id and q.term == "term")
    local bare = Rank.parse(sym, SYMBOLS)
    check("bare prefix " .. sym, bare.source == id and bare.term == "")
  end
  check("prefix only at the start", Rank.parse("a=b", SYMBOLS).source == nil)
  check("~ keeps the rest", Rank.parse("~mal frieren", SYMBOLS).term == "mal frieren")
end

local function rows(prefix, n, scoreOf)
  local out = {}
  for i = 1, n do out[i] = { id = prefix .. i, title = prefix .. i, score = scoreOf(i) } end
  return out
end

-- merge, plain search
do
  local answers = {
    apps = rows("app", 8, function(i) return 0.5 - i * 0.01 end),
    windows = rows("win", 2, function(i) return i == 2 and 0.9 or 0.1 end),
    actions = {},
  }
  local s = Rank.merge(answers, ORDER, nil)
  check("top hit first", s[1].key == "top" and s[1].title == "Top Hit" and #s[1].rows == 1)
  check("top hit is the best row", s[1].rows[1].id == "win2")
  check("sections follow the order", s[2].key == "apps" and s[3].key == "windows")
  check("PER_SECTION per section", #s[2].rows == Rank.PER_SECTION)
  check("sorted by score", s[2].rows[1].id == "app1")
  check("top hit taken out of its section", #s[3].rows == 1 and s[3].rows[1].id == "win1")
  check("empty sections dropped", #s == 3)
  check("answers untouched", #answers.windows == 2)
end

-- merge: no top hit without a positive score, none for hint rows
do
  local s = Rank.merge({ apps = { { id = "", title = "hint", score = 5 }, { id = "a", title = "a", score = 0 } } },
                       ORDER, nil)
  check("no top hit for hints or zero scores", s[1].key == "apps")
end

-- merge, prefixed
do
  local s = Rank.merge({ actions = rows("act", 60, function(i) return i end) }, ORDER, "actions")
  check("prefixed: one section, no top hit", #s == 1 and s[1].key == "actions" and s[1].title == "Actions")
  check("prefixed: up to 50 rows", #s[1].rows == 50)
  check("prefixed: source order kept", s[1].rows[1].id == "act1")
  check("prefixed: nothing -> no sections", #Rank.merge({}, ORDER, "calc") == 0)
end

-- flatten and step
do
  local s = Rank.merge({ apps = rows("app", 2, function() return 0.3 end),
                         windows = rows("win", 1, function() return 0.1 end) }, ORDER, nil)
  local flat = Rank.flatten(s)
  check("flatten keeps display order", #flat == 3 and flat[1].id == "app1" and flat[3].id == "win1")
  check("step down", Rank.step(1, 3, 1) == 2)
  check("step wraps down", Rank.step(3, 3, 1) == 1)
  check("step wraps up", Rank.step(1, 3, -1) == 3)
  check("step with nothing", Rank.step(1, 0, 1) == 1)
end

if failures > 0 then error(failures .. " check(s) failed") end
print("OK")
```

- [ ] **Step 3: Run it to make sure it fails**

Run: `luau tests/spotlight_test.luau`
Expected: an error that `rank` can't be found.

- [ ] **Step 4: Write rank.luau**

`config/noctalia/plugins/spotlight/rank.luau`:

```lua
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
```

- [ ] **Step 5: Run the test**

Run: `luau tests/spotlight_test.luau`
Expected: `OK`

- [ ] **Step 6: Run it from tests/run.sh**

In `tests/run.sh`, insert right before the line `# Plugins (Luau, config/noctalia/plugins), when there are any: no lint errors or warnings`:

```bash
# Spotlight's search logic (config/noctalia/plugins/spotlight): plain Luau, no Noctalia needed
if command -v luau >/dev/null; then
    out=$(luau "$R/tests/spotlight_test.luau" 2>&1) || bad "tests/spotlight_test.luau: $out"
else
    echo "skip: luau not installed"
fi

```

Run: `bash tests/run.sh`
Expected: last line `yoake: ok`. (Plugin lint ignores a folder with no `plugin.toml`; if it complains about `spotlight/`, do Task 3's `plugin.toml` step now.)

- [ ] **Step 7: Commit**

```bash
git add config/noctalia/plugins/spotlight/rank.luau tests/spotlight_test.luau tests/run.sh
git commit -m "Spotlight's search logic: prefixes, sections, Top Hit, with a plain-luau test run from tests/run.sh"
```

---

### Task 2: desktop.luau (the .desktop parser) and its tests

**Files:**
- Create: `config/noctalia/plugins/spotlight/desktop.luau`
- Modify: `tests/spotlight_test.luau`

**Interfaces:**
- Produces: `Desktop.parse(text, desktopName) -> { name, generic, keywords, icon }?`; `Desktop.id(relPath) -> string` (`"org.gnome/Foo.desktop"` → `"org.gnome-Foo"`); `Desktop.collect(files, desktopName) -> { { id, name, generic, keywords, icon } }` (files: list of `{ rel, text }` in XDG priority order; first id wins; sorted by name).

- [ ] **Step 1: Write the failing tests**

In `tests/spotlight_test.luau`, add under the `Rank` require:

```lua
local Desktop = require("../config/noctalia/plugins/spotlight/desktop")
```

and before the final `if failures > 0` line:

```lua
-- desktop entries
do
  local firefox = "[Desktop Entry]\nType=Application\nName=Firefox\nName[de]=Feuerfuchs\nGenericName=Web Browser\n" ..
                  "Keywords=internet;www;\nIcon=firefox\nExec=firefox %u\n\n[Desktop Action new]\nName=New Window\n"
  local e = Desktop.parse(firefox, "Hyprland")
  check("parses an app", e ~= nil and e.name == "Firefox" and e.generic == "Web Browser" and e.icon == "firefox")
  check("localised names ignored", e ~= nil and e.name == "Firefox")
  check("action groups ignored", e ~= nil and e.name ~= "New Window")
  check("keywords as words", e ~= nil and e.keywords == "internet www ")
  check("NoDisplay hidden", Desktop.parse("[Desktop Entry]\nType=Application\nName=X\nNoDisplay=true\n", "Hyprland") == nil)
  check("Hidden hidden", Desktop.parse("[Desktop Entry]\nType=Application\nName=X\nHidden=true\n", "Hyprland") == nil)
  check("links aren't apps", Desktop.parse("[Desktop Entry]\nType=Link\nName=X\n", "Hyprland") == nil)
  check("no name, no app", Desktop.parse("[Desktop Entry]\nType=Application\n", "Hyprland") == nil)
  check("OnlyShowIn other desktop",
        Desktop.parse("[Desktop Entry]\nType=Application\nName=X\nOnlyShowIn=KDE;\n", "Hyprland") == nil)
  check("OnlyShowIn this desktop",
        Desktop.parse("[Desktop Entry]\nType=Application\nName=X\nOnlyShowIn=KDE;Hyprland;\n", "Hyprland") ~= nil)
  check("NotShowIn this desktop",
        Desktop.parse("[Desktop Entry]\nType=Application\nName=X\nNotShowIn=Hyprland;\n", "Hyprland") == nil)
  check("id from path", Desktop.id("kde/org.kde.dolphin.desktop") == "kde-org.kde.dolphin")
  local list = Desktop.collect({
    { rel = "zed.desktop", text = "[Desktop Entry]\nType=Application\nName=Zed\n" },
    { rel = "brave.desktop", text = "[Desktop Entry]\nType=Application\nName=Brave Mine\n" },
    { rel = "gone.desktop", text = "[Desktop Entry]\nType=Application\nName=Gone\nHidden=true\n" },
    { rel = "brave.desktop", text = "[Desktop Entry]\nType=Application\nName=Brave System\n" },
    { rel = "gone.desktop", text = "[Desktop Entry]\nType=Application\nName=Gone System\n" },
  }, "Hyprland")
  check("first directory wins, hidden override hides", #list == 2)
  check("sorted by name, ids kept", list[1].name == "Brave Mine" and list[1].id == "brave" and list[2].id == "zed")
end
```

- [ ] **Step 2: Run to make sure it fails**

Run: `luau tests/spotlight_test.luau`
Expected: an error that `desktop` can't be found.

- [ ] **Step 3: Write desktop.luau**

`config/noctalia/plugins/spotlight/desktop.luau`:

```lua
--!nonstrict
-- .desktop files -> the apps Spotlight lists. Noctalia's plugin API can't list apps, so apps.luau reads the files and
-- this turns them into entries. No noctalia.* calls (tests/spotlight_test.luau runs it with plain luau).
local M = {}

local function listHas(list, name)
  for item in list:gmatch("[^;]+") do
    if item:lower() == name:lower() then return true end
  end
  return false
end

-- The [Desktop Entry] group of one file -> { name, generic, keywords, icon }, or nil when it isn't a visible app
-- here (not Type=Application, no Name, NoDisplay/Hidden, OnlyShowIn without this desktop, NotShowIn with it).
-- Localised keys (Name[de]) and action groups are skipped.
function M.parse(text, desktopName)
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
  local keywords = (f.Keywords or ""):gsub(";", " ")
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
  table.sort(out, function(a, b) return a.name:lower() < b.name:lower() end)
  return out
end

return M
```

- [ ] **Step 4: Run the test**

Run: `luau tests/spotlight_test.luau`
Expected: `OK`

- [ ] **Step 5: Commit**

```bash
git add config/noctalia/plugins/spotlight/desktop.luau tests/spotlight_test.luau
git commit -m "Spotlight reads .desktop files itself (Noctalia can't list apps): visible apps only, first folder wins"
```

---

### Task 3: The panel, with Applications

**Files:**
- Create: `config/noctalia/plugins/spotlight/plugin.toml`
- Create: `config/noctalia/plugins/spotlight/apps.luau`
- Create: `config/noctalia/plugins/spotlight/panel.luau`
- Modify: `config/noctalia/config.toml` (`[plugins] enabled`)

**Interfaces:**
- Consumes: `Rank.parse/merge/flatten/step`, `Desktop.collect`.
- Produces: the source module shape above; `panel.luau`'s `SOURCES` list (later tasks add requires to it).

- [ ] **Step 1: The manifest**

`config/noctalia/plugins/spotlight/plugin.toml`:

```toml
id = "yoake/spotlight"
name = "Spotlight"
version = "1.0.0"
plugin_api = 61
icon = "search"
description = "yoake's launcher, with tsukiyo's Spotlight look: one search bar that grows into results. = @ > / ! ~ ?"

# Super / Super+Space: `noctalia msg panel-toggle yoake/spotlight:search`. Just the bar when it opens; it grows
# with the results (height = "content", up to max_height).
[[panel]]
id = "search"
entry = "panel.luau"
width = 640
height = "content"
max_height = 560
placement = "floating"
position = "top_center"
keyboard_focus = "exclusive"
# ↑ ↓ move the selection, Ctrl+Enter runs a row's other action (panel.luau onKey). Enter stays with the field.
capture_keys = ["up", "down", "ctrl+Return"]
```

Run: `noctalia plugins lint config/noctalia/plugins/spotlight`
Expected: `0 errors, 0 warnings`. If it rejects `position = "top_center"`, use the anchor name the error lists for the top middle; if none, `"center"`.

- [ ] **Step 2: apps.luau**

`config/noctalia/plugins/spotlight/apps.luau`:

```lua
--!nonstrict
-- Applications: every visible .desktop app, matched on its name, generic name and keywords. Enter launches it.
-- The list is read when Spotlight opens, at most once a minute (find + readFile; desktop.luau parses).
local Desktop = require("./desktop.luau")

local M = { id = "apps", section = "Applications", global = true }

local DESKTOP = "Hyprland"
local entries = {}
local readAt = nil
local waiting = nil   -- { term, done } asked before the first read finished

local function dirs()
  local home = noctalia.getenv("XDG_DATA_HOME") or noctalia.expandPath("~/.local/share")
  local out = { home .. "/applications" }
  for d in (noctalia.getenv("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"):gmatch("[^:]+") do
    table.insert(out, d .. "/applications")
  end
  return out
end

local function read()
  -- One line per file: its path inside the folder, a tab, the full path. Folders in priority order.
  local argv = { "sh", "-c",
                 'for d in "$@"; do [ -d "$d" ] && find -L "$d" -name "*.desktop" -printf "%P\\t%p\\n"; done', "sh" }
  for _, d in dirs() do table.insert(argv, d) end
  noctalia.runAsync(argv, function(result)
    local files = {}
    for line in (result.stdout or ""):gmatch("[^\n]+") do
      local rel, path = line:match("^(.-)\t(.+)$")
      if rel then table.insert(files, { rel = rel, text = noctalia.readFile(path) or "" }) end
    end
    entries = Desktop.collect(files, DESKTOP)
    readAt = os.time()
    if waiting then
      local w = waiting
      waiting = nil
      M.query(w.term, w.done)
    end
  end)
end

function M.open()
  if readAt == nil or os.time() - readAt > 60 then read() end
end

local function fz(term, text)
  if text == nil or text == "" then return 0 end
  return noctalia.fuzzyScore(term, text) or 0
end

function M.query(term, done)
  if readAt == nil then
    waiting = { term = term, done = done }
    return
  end
  local out = {}
  for _, e in entries do
    local s = math.max(fz(term, e.name), 0.8 * fz(term, e.generic), 0.8 * fz(term, e.keywords))
    if s > 0 then
      table.insert(out, { id = e.id, title = e.name, subtitle = e.generic ~= "" and e.generic or "Application",
                          icon = e.id, glyph = "app-window", score = s })
    end
  end
  done(out)
end

function M.activate(row)
  noctalia.runAsync({ "gtk-launch", row.id })
end

return M
```

- [ ] **Step 3: panel.luau**

`config/noctalia/plugins/spotlight/panel.luau`:

```lua
--!nonstrict
-- Spotlight (yoake's launcher): tsukiyo's Spotlight look in Noctalia. Just the search bar when it opens; typing grows
-- it into sections (Top Hit first). A symbol first searches one thing: = @ > / ! ~ ?. ↑ ↓ pick a row, Enter runs it,
-- Ctrl+Enter runs its other action, Escape closes (Noctalia's). Each kind of result is a module next to this one
-- (apps.luau, windows.luau, ...); rank.luau turns their answers into sections.
-- Open: `noctalia msg panel-toggle yoake/spotlight:search` (Super, Super+Space).
local Rank = require("./rank.luau")

-- Display order of the sections.
local SOURCES = {
  require("./apps.luau"),
}

local BY_ID, SYMBOLS = {}, {}
for _, s in SOURCES do
  BY_ID[s.id] = s
  if s.symbol then SYMBOLS[s.symbol] = s.id end
end

local ROW_H = 44
local WIDTH = 640

local text = ""                              -- what's in the search field
local parsed = { source = nil, term = "" }
local answers = {}                           -- { [sourceId] = rows } for the current text
local seq = 0                                -- the current search; answers for older ones are dropped
local flat = {}                              -- the rows on screen, top to bottom
local sel = 1                                -- the selected row in flat
local inputGen = 0                           -- bumped on open: a new field key gives an empty field
local icons = {}                             -- icon name -> file path, or false when there's none

local render, run, activate

local function iconPath(name)
  if name == nil or name == "" then return nil end
  if icons[name] == nil then
    local p
    if name:sub(1, 1) == "/" then
      p = noctalia.fileExists(name) and name or nil
    else
      p = noctalia.appIconPath(name, 56)
    end
    icons[name] = (p and p ~= "") and p or false
  end
  return icons[name] or nil
end

local function failRow(s, err)
  return { id = "", title = s.section .. " couldn't answer", subtitle = tostring(err), glyph = "alert-triangle" }
end

local function row(r, index)
  local selected = index == sel
  local hint = r.id == ""
  local fg = selected and "on_primary" or (hint and "on_surface_variant" or "on_surface")
  local path = iconPath(r.icon)
  local children = {
    path and ui.image({ path = path, width = 28, height = 28, fit = "contain" })
      or ui.glyph({ name = r.glyph or "file", size = 22, color = fg }),
    ui.label({ text = r.title or "", fontSize = 15, color = fg, maxLines = 1,
               maxWidth = selected and 360 or WIDTH - 100 }),
  }
  if selected and r.subtitle and r.subtitle ~= "" then
    table.insert(children, ui.label({ text = r.subtitle, fontSize = 12, color = fg, opacity = 0.6, maxLines = 1,
                                      flexGrow = 1 }))
  end
  return ui.row({
    key = "row:" .. index, height = ROW_H, radius = 10, paddingH = 12, gap = 12, align = "center",
    fill = selected and "primary/0.9" or nil,
    onClick = function() activate(index, false) end,
    onHover = function(hovered)
      if hovered ~= false and sel ~= index then
        sel = index
        render()
      end
    end,
  }, children)
end

local function onChange(newText)
  local previous = text
  text = newText or ""
  -- "~" typed into an empty search opens Tankobon's panel instead (backspacing down to "~" lists Continue as rows)
  if text == "~" and previous == "" and BY_ID.tankobon then
    noctalia.runAsync({ "noctalia", "msg", "panel-open", "yoake/tankobon:library" })
    panel.close()
    return
  end
  run()
end

local function onSubmit(_text)
  activate(sel, false)
end

render = function()
  local sections = Rank.merge(answers, SOURCES, parsed.source)
  flat = Rank.flatten(sections)
  if sel > #flat then sel = math.max(#flat, 1) end
  local body = {}
  local src = parsed.source and BY_ID[parsed.source]
  if src and parsed.term == "" and not src.emptyLists then
    table.insert(body, ui.label({ key = "hint", text = src.symbol .. " " .. src.hint, fontSize = 13,
                                  color = "on_surface_variant/0.7" }))
  end
  local index = 0
  for _, s in sections do
    local children = { ui.label({ text = s.title, fontSize = 11, fontWeight = "medium", color = "on_surface_variant" }) }
    for _, r in s.rows do
      index += 1
      table.insert(children, row(r, index))
    end
    table.insert(body, ui.column({ key = "section:" .. s.key, gap = 2 }, children))
  end
  local tree = {
    ui.row({ key = "bar", gap = 14, align = "center", paddingH = 8 }, {
      ui.glyph({ name = "search", size = 22, color = "on_surface_variant" }),
      ui.input({ key = "search:" .. inputGen, value = text, placeholder = "Spotlight Search", fontSize = 22,
                 frameVisible = false, focus = true, flexGrow = 1, onChange = onChange, onSubmit = onSubmit }),
    }),
  }
  if #body > 0 then
    table.insert(tree, ui.separator({}))
    table.insert(tree, ui.scroll({ key = "results", gap = 10, flexGrow = 1,
                                   revealKey = #flat > 0 and ("row:" .. sel) or "" }, body))
  end
  panel.render(ui.column({ gap = 10, align = "stretch" }, tree))
end

run = function()
  seq += 1
  local mine = seq
  answers = {}
  sel = 1
  parsed = Rank.parse(text, SYMBOLS)
  local targets = {}
  if parsed.source then
    local s = BY_ID[parsed.source]
    if parsed.term ~= "" or s.emptyLists then targets = { s } end
  elseif parsed.term ~= "" then
    for _, s in SOURCES do
      if s.global then table.insert(targets, s) end
    end
  end
  for _, s in targets do
    local ok, err = pcall(s.query, parsed.term, function(rows)
      if mine ~= seq then return end
      rows = rows or {}
      for _, r in rows do r.source = s.id end
      answers[s.id] = rows
      render()
    end, parsed.source ~= nil)
    if not ok then answers[s.id] = { failRow(s, err) } end
  end
  render()
end

activate = function(index, alt)
  local r = flat[index]
  if r == nil or r.id == "" then return end
  local s = BY_ID[r.source]
  if s == nil then return end
  local ok, err = pcall(s.activate, r, alt)
  if not ok then
    answers[s.id] = { failRow(s, err) }
    render()
    return
  end
  panel.close()
end

function onOpen(_context)
  text = ""
  parsed = { source = nil, term = "" }
  answers = {}
  sel = 1
  seq += 1
  inputGen += 1
  for _, s in SOURCES do
    if s.open then pcall(s.open) end
  end
  render()
end

function onKey(chord, pressed, _repeated)
  if not pressed then return end
  if chord == "down" or chord == "up" then
    if #flat == 0 then return end
    sel = Rank.step(sel, #flat, chord == "down" and 1 or -1)
    render()
  elseif chord == "ctrl+Return" then
    activate(sel, true)
  end
end
```

- [ ] **Step 4: Enable the plugin**

In `config/noctalia/config.toml`, change the `[plugins]` `enabled` list to add `"yoake/spotlight"` after `"yoake/wallfx"`:

```toml
enabled = ["yoake/wallfx", "yoake/spotlight", "yoake/calc", "yoake/windows", "yoake/actions", "yoake/files",
           "yoake/web", "yoake/tankobon", "yoake/lumen", "yoake/keys", "yoake/claude"]
```

- [ ] **Step 5: Lint and test**

Run: `noctalia plugins lint config/noctalia/plugins && bash tests/run.sh`
Expected: lint `0 errors, 0 warnings`; run.sh `yoake: ok`.

- [ ] **Step 6: Try it**

Run: `noctalia msg config-reload; noctalia msg plugins list | grep spotlight; noctalia msg panel-toggle yoake/spotlight:search`
Expected: `yoake/spotlight [yoake] 1.0.0 enabled`, and a panel with only the search bar shows near the top middle of the screen. If the plugin isn't listed, restart the shell: `pkill -x noctalia; sleep 0.5; setsid -f noctalia >/dev/null 2>&1`.

Check (ask the user to look, or take a screenshot with `grim`):
- Typing `fire` (or any installed app's name) shows Top Hit and Applications, rows with app icons.
- ↑ ↓ move the highlight (primary fill, subtitle on the selected row only), wrapping at the ends.
- Enter launches the selected app and closes the panel; Escape closes it; reopening starts empty.
- The panel's height follows the results. **If the results area is empty or the panel is always 560 px high**, `ui.scroll` doesn't size to its content in a `"content"` panel: replace the `ui.scroll(...)` in `render` with `ui.column({ key = "results", gap = 10 }, body)` and set `M.PER_SECTION = 3` in `rank.luau` (Top Hit + three sections of 3 then fit in 560 px; the test reads `Rank.PER_SECTION`, so it still passes), and write that into the spec instead of adjustment 1.
- Watch Noctalia's log for Luau errors: `journalctl --user -n 50 | grep -i -E 'spotlight|luau'` (or the terminal Noctalia runs in).

- [ ] **Step 7: Commit**

```bash
git add config/noctalia/plugins/spotlight config/noctalia/config.toml
git commit -m "Spotlight panel (yoake/spotlight:search): the search bar grows into Top Hit and Applications, arrows pick a row"
```

---

### Task 4: Windows, Actions, Calculator, Web and Lumen

**Files:**
- Create: `config/noctalia/plugins/spotlight/windows.luau`, `actions.luau`, `calc.luau`, `web.luau`, `lumen.luau`
- Modify: `config/noctalia/plugins/spotlight/panel.luau` (`SOURCES`)

**Interfaces:**
- Consumes: the source module shape; `panel.luau` passes `query(term, done, prefixed)`.

- [ ] **Step 1: windows.luau**

```lua
--!nonstrict
-- @ Windows (also in plain search): open windows (hyprctl clients), matched on title and app. Enter focuses it, on
-- whatever workspace. "@" alone lists them all.
local M = { id = "windows", section = "Windows", symbol = "@", hint = "Open windows", global = true, emptyLists = true }

function M.query(term, done, prefixed)
  noctalia.runAsync({ "hyprctl", "clients", "-j" }, function(result)
    local ok, clients = pcall(noctalia.json.decode, result.stdout or "")
    local out = {}
    if ok and type(clients) == "table" then
      for i, c in clients do
        if c.mapped ~= false and (c.title or "") ~= "" then
          local app = c.class or ""
          local s = 1 - i * 0.001
          if term ~= "" then
            s = math.max(noctalia.fuzzyScore(term, c.title) or 0, noctalia.fuzzyScore(term, app) or 0)
          end
          if term == "" or s > 0 then
            local ws = c.workspace and c.workspace.name or ""
            table.insert(out, {
              id = c.address, title = c.title, subtitle = app .. (ws ~= "" and ("  ·  workspace " .. ws) or ""),
              icon = app:lower(), glyph = "app-window", score = s,
            })
          end
        end
      end
    end
    if #out == 0 and prefixed then out[1] = { id = "", title = "No windows match", subtitle = term, glyph = "app-window" } end
    done(out)
  end)
end

function M.activate(row)
  noctalia.runAsync({ "hyprctl", "dispatch", 'hl.dsp.focus({ window = "address:' .. row.id .. '" })' })
end

return M
```

- [ ] **Step 2: actions.luau**

```lua
--!nonstrict
-- > Actions (also in plain search): the desktop's jobs, the same as yoake's keys. ">" alone lists them all.
-- Screenshot and colour picker wait a moment so Spotlight has faded before they freeze the screen.
local M = { id = "actions", section = "Actions", symbol = ">", hint = "Actions", global = true, emptyLists = true }

-- { id, title, extra words to match, glyph, command }
local ACTIONS = {
  { "lock", "Lock Screen", "lock", "lock", "noctalia msg session lock" },
  { "suspend", "Suspend", "sleep lock", "moon", "noctalia msg session lock-and-suspend" },
  { "logout", "Log Out", "logout sign out exit", "logout", "noctalia msg session logout" },
  { "reboot", "Restart", "reboot", "refresh", "noctalia msg session reboot" },
  { "shutdown", "Shut Down", "power off poweroff", "power", "noctalia msg session shutdown" },
  { "theme", "Toggle Dark / Light", "theme mode colours colors", "contrast", "noctalia msg theme-mode-toggle" },
  { "wall-random", "Random Wallpaper", "wallpaper background", "photo", "noctalia msg wallpaper-random" },
  { "wall-picker", "Wallpaper Picker", "wallpaper background", "photo", "noctalia msg panel-open wallpaper" },
  { "skwd", "skwd's Full Picker", "wallpaper background skwd views wallhaven workshop", "layout-grid", "skwd wall toggle" },
  { "shot", "Screenshot Region", "screenshot capture", "screenshot", "sleep 0.4; noctalia msg screenshot-region" },
  { "picker", "Colour Picker", "color pick hex", "color-picker", "sleep 0.4; noctalia msg color-pick" },
  { "settings", "Noctalia Settings", "preferences config", "settings", "noctalia msg settings-toggle" },
}

function M.query(term, done, prefixed)
  local out = {}
  for i, a in ACTIONS do
    local s = 1 - i * 0.001
    if term ~= "" then
      s = math.max(noctalia.fuzzyScore(term, a[2]) or 0, noctalia.fuzzyScore(term, a[3]) or 0)
    end
    if term == "" or s > 0 then
      table.insert(out, { id = a[1], title = a[2], subtitle = "Action", glyph = a[4], score = s })
    end
  end
  if #out == 0 and prefixed then out[1] = { id = "", title = "No actions match", subtitle = term, glyph = "bolt" } end
  done(out)
end

function M.activate(row)
  for _, a in ACTIONS do
    if a[1] == row.id then noctalia.runAsync(a[5]) end
  end
end

return M
```

- [ ] **Step 3: calc.luau**

```lua
--!nonstrict
-- = Calculator, through qalc (libqalculate): "=3*7", "=5 ft to cm", "=20 usd to eur". Enter copies the answer.
local M = { id = "calc", section = "Calculator", symbol = "=", hint = "Calculate: a sum, a conversion (5 ft to cm) or a date" }

function M.query(term, done)
  noctalia.runAsync({ "qalc", "-t", term }, function(result)
    local answer = noctalia.string.trim(result.stdout or "")
    if result.exitCode ~= 0 or answer == "" then
      done({ { id = "", title = "…", subtitle = term, glyph = "calculator" } })
      return
    end
    done({ { id = answer, title = "= " .. answer, subtitle = term .. "  ·  Enter copies it", glyph = "calculator", score = 100 } })
  end)
end

function M.activate(row)
  noctalia.copyToClipboard(row.id, "text/plain")
end

return M
```

- [ ] **Step 4: web.luau**

```lua
--!nonstrict
-- ! Web: search the web (Brave Search), or open what was typed when it looks like a URL. Opens in the default browser.
local M = { id = "web", section = "Web", symbol = "!", hint = "Search the web, or enter a URL" }

local ENGINE = "https://search.brave.com/search?q="

-- "github.com", "https://x.y/z", "localhost:3000" -> a URL to open; anything with spaces or without a dot -> nil.
local function toUrl(text)
  if text:find("%s") then return nil end
  if text:match("^%a[%w+.-]*://") then return text end
  if text:match("^localhost[:/]?") or text:match("^[%w-]+%.[%w.-]+[:/]?") then
    if text:match("^[%d.]+$") then return nil end   -- a number like 3.14 isn't a site
    return "https://" .. text
  end
  return nil
end

function M.query(term, done)
  local out = {}
  local url = toUrl(term)
  if url then
    table.insert(out, { id = url, title = "Open " .. term, subtitle = url, glyph = "external-link" })
  end
  table.insert(out, {
    id = ENGINE .. noctalia.string.urlEncode(term),
    title = "Search the web for “" .. term .. "”",
    subtitle = "Brave Search",
    glyph = "world-search",
  })
  done(out)
end

function M.activate(row)
  noctalia.runAsync({ "xdg-open", row.id })
end

return M
```

- [ ] **Step 5: lumen.luau**

```lua
--!nonstrict
-- ? Lumen: Enter opens Lumen's window with the question (`lumen open --ask`).
local M = { id = "lumen", section = "Lumen", symbol = "?", hint = "Ask Lumen" }

local LUMEN = noctalia.expandPath("~/.local/bin/lumen")

function M.query(term, done)
  if not noctalia.fileExists(LUMEN) then
    done({ { id = "", title = "Lumen isn't installed", subtitle = "Expected at ~/.local/bin/lumen", glyph = "alert-triangle" } })
    return
  end
  done({ { id = term, title = "Ask Lumen: “" .. term .. "”", subtitle = "Opens the answer in Lumen", glyph = "sparkles" } })
end

function M.activate(row)
  noctalia.runAsync({ LUMEN, "open", "--ask", row.id })
end

return M
```

- [ ] **Step 6: Add them to SOURCES**

In `panel.luau`, replace the `SOURCES` table with (files and tankobon come in Task 5, in their places):

```lua
local SOURCES = {
  require("./apps.luau"),
  require("./windows.luau"),
  require("./actions.luau"),
  require("./web.luau"),
  require("./lumen.luau"),
  require("./calc.luau"),
}
```

- [ ] **Step 7: Lint, test, try**

Run: `noctalia plugins lint config/noctalia/plugins && bash tests/run.sh`
Expected: `0 errors, 0 warnings`, `yoake: ok`.

Then `noctalia msg panel-toggle yoake/spotlight:search` and check:
- `kit` shows Applications and, with a kitty window open, Windows; `lock` shows Actions with Lock Screen.
- `@` alone lists every window; Enter focuses the selected one.
- `>` alone lists all twelve actions.
- `=` alone shows the dim hint `= Calculate: …`; `=3*7` shows `= 21`; Enter copies 21 (`wl-paste` prints it).
- `!github.com` shows "Open github.com" and "Search the web for …"; Enter opens the browser.
- `?hello` shows the Ask Lumen row (or "Lumen isn't installed").

- [ ] **Step 8: Commit**

```bash
git add config/noctalia/plugins/spotlight
git commit -m "Spotlight: @ windows and > actions (in plain search too), = calculator, ! web, ? Lumen"
```

---

### Task 5: Files and Tankobon

**Files:**
- Create: `config/noctalia/plugins/spotlight/files.luau`, `tankobon.luau`, `tankobon-open.sh`
- Modify: `config/noctalia/plugins/spotlight/panel.luau` (`SOURCES`)

**Interfaces:**
- Consumes: the source module shape; `activate(row, alt)` with `alt = true` from Ctrl+Enter; `row.alt` holds the resume route.

- [ ] **Step 1: files.luau**

```lua
--!nonstrict
-- / Files under $HOME. Searches tsukiyo's plocate index of the home folder (~/.cache/spotlight/home.db, kept fresh by
-- spotlight-index.timer); nothing here writes to it. One word matches file names; several words must each appear
-- somewhere in the path. Enter opens it.
local M = { id = "files", section = "Files", symbol = "/", hint = "Files: part of a name (two letters or more)" }

local DB = noctalia.expandPath("~/.cache/spotlight/home.db")
local HOME = noctalia.expandPath("~")

local function words(text)
  local out = {}
  for w in text:gmatch("%S+") do table.insert(out, w) end
  return out
end

local function basename(path)
  return path:match("([^/]+)/?$") or path
end

local function tilde(dir)
  if dir:sub(1, #HOME) == HOME then return "~" .. dir:sub(#HOME + 1) end
  return dir
end

-- Hidden folders (.cache, .local, ...) only when the search itself asks for a dot.
local function hidden(path)
  return path:sub(#HOME + 1):find("/%.") ~= nil
end

local function depth(path)
  local _, n = path:gsub("/", "")
  return n
end

local function rows(term, output)
  local wantHidden = term:find("%.") ~= nil
  local ranked = {}
  for line in output:gmatch("[^\n]+") do
    local kind, path = line:match("^(.-)|(.+)$")
    if path and (wantHidden or not hidden(path)) then
      local name = basename(path)
      local s = noctalia.fuzzyScore(term, name) or 0
      if s <= 0 then s = noctalia.fuzzyScore(term, path) or 0 end
      table.insert(ranked, { path = path, name = name, dir = kind == "directory", score = s - depth(path) * 0.001 })
    end
  end
  table.sort(ranked, function(a, b) return a.score > b.score end)
  local out = {}
  for i = 1, math.min(#ranked, 50) do
    local f = ranked[i]
    table.insert(out, {
      id = f.path,
      title = f.name,
      subtitle = tilde(f.path:match("^(.*)/[^/]*$") or ""),
      glyph = f.dir and "folder" or "file",
      score = f.score,
    })
  end
  if #out == 0 then
    out[1] = { id = "", title = "No files match", subtitle = "Searches file names under ~", glyph = "file-off" }
  end
  return out
end

function M.query(term, done)
  if #term < 2 then
    done({})
    return
  end
  if not noctalia.fileExists(DB) then
    done({ { id = "", title = "No file index yet",
             subtitle = "tsukiyo's spotlight-index.timer builds ~/.cache/spotlight/home.db", glyph = "alert-triangle" } })
    return
  end
  local ws = words(term)
  -- plocate, then stat: marks folders, follows links and drops files deleted since the last index.
  local argv = { "sh", "-c", 'plocate "$@" | head -n 1000 | xargs -r -d "\\n" stat -L -c "%F|%n" 2>/dev/null', "sh",
                 "-d", DB, "-i", "-l", "1000" }
  if #ws == 1 then table.insert(argv, "-b") end
  table.insert(argv, "--")
  for _, w in ws do table.insert(argv, w) end
  noctalia.runAsync(argv, function(result)
    done(rows(term, result.stdout or ""))
  end)
end

function M.activate(row)
  noctalia.openPath(row.id)
end

return M
```

- [ ] **Step 2: tankobon-open.sh**

Run: `cp config/noctalia/plugins/tankobon/open.sh config/noctalia/plugins/spotlight/tankobon-open.sh && chmod +x config/noctalia/plugins/spotlight/tankobon-open.sh`
Then change its first comment line to `# tankobon-open.sh <tankobon://…>: hands the link to Tankobon (starting it if needed), then focuses its window.` (the rest stays as it is; `plugins/tankobon/open.sh` stays for the Tankobon panel).

- [ ] **Step 3: tankobon.luau**

```lua
--!nonstrict
-- ~ Tankobon, through `tankobon-query` (read-only JSON) and tankobon:// links.
--   ~ typed into an empty search opens the Tankobon panel (panel.luau does that); backspacing to "~" lists Continue
--   ~frieren        your library (s2e3, ch 27, vol 3 after a name jump to that episode or chapter); Enter opens its
--                   page, Ctrl+Enter resumes it
--   ~mal frieren    MyAnimeList ("mal manga ..." for manga); Enter opens the MAL page in Tankobon
--   ~> sync         Tankobon's commands and Settings pages
-- tankobon-open.sh hands a link to Tankobon (starting it if needed) and focuses its window.
local M = { id = "tankobon", section = "Tankobon", symbol = "~", hint = "Tankobon", emptyLists = true }

local BIN = noctalia.getenv("TANKOBON_QUERY") or noctalia.expandPath("~/.local/bin/tankobon-query")
local OPEN = noctalia.pluginDir() .. "/tankobon-open.sh"

-- Tankobon's own commands (tankobon://go/..., tankobon://run/...), with extra words to match on.
local COMMANDS = {
  { "Sync now", "run/sync-now", "refresh synchronise synchronize" },
  { "Check for updates", "run/check-updates", "update upgrade version" },
  { "Home", "go/home", "start continue" },
  { "Anime library", "go/library/anime", "shows watch" },
  { "Manga library", "go/library/manga", "read books" },
  { "MyAnimeList", "go/mal", "mal lists discover" },
  { "Downloads", "go/downloads", "torrents getting" },
  { "Stats", "go/stats", "statistics activity time watched" },
  { "Bookmarks", "go/bookmarks", "favorites favourites starred" },
  { "Settings", "go/settings", "preferences options config" },
  { "Settings: Appearance", "go/settings/appearance", "theme dark light title language" },
  { "Settings: Reading", "go/settings/reading", "reader credit pages" },
  { "Settings: Anime", "go/settings/anime", "player skip intro credits" },
  { "Settings: Online details", "go/settings/online-details", "anilist metadata local only" },
  { "Settings: MyAnimeList", "go/settings/myanimelist", "mal sign in client id" },
  { "Settings: Sync", "go/settings/sync", "devices sync" },
  { "Settings: Devices", "go/settings/devices", "pairing pair iphone ipad" },
  { "Settings: Downloads", "go/settings/downloads", "storage folder" },
  { "Settings: Watched folders", "go/settings/watched-folders", "folders import" },
  { "Settings: Backup", "go/settings/backup", "backups export restore" },
  { "Settings: Updates", "go/settings/updates", "version upgrade" },
}

local MAL_TYPES = { tv = "TV", ova = "OVA", ona = "ONA", movie = "Movie", special = "Special", tv_special = "TV Special",
                    music = "Music", manga = "Manga", novel = "Novel", light_novel = "Light novel",
                    one_shot = "One-shot", doujinshi = "Doujinshi", manhwa = "Manhwa", manhua = "Manhua", oel = "OEL" }

local function mode(text)
  if text == "" then return { mode = "continue" } end
  if text:sub(1, 1) == ">" then return { mode = "commands", text = noctalia.string.trim(text:sub(2)) } end
  local lower = text:lower()
  local rest = lower:match("^mal%s+(.*)$") or lower:match("^m%s+(.*)$")
  if lower == "mal" or lower == "m" then rest = "" end
  if rest then
    local orig = noctalia.string.trim(text:gsub("^%S+%s*", "", 1))
    local kind = "anime"
    local k, after = orig:match("^(%a+)%s*(.*)$")
    if k and (k:lower() == "anime" or k:lower() == "manga") then
      kind = k:lower()
      orig = after
    end
    return { mode = "mal", kind = kind, text = noctalia.string.trim(orig) }
  end
  return { mode = "search", text = text }
end

local function pageRoute(kind, id)
  return "tankobon://" .. (kind == "anime" and "anime" or "series") .. "/" .. tostring(id)
end

local function kindWord(kind)
  if kind == "anime" then return "Anime" elseif kind == "novel" then return "Novel" end
  return "Manga"
end

local function glyphFor(kind)
  return kind == "anime" and "device-tv" or "book"
end

local function itemRow(it, subtitle, route, alt)
  return {
    id = route,
    title = it.title or "",
    subtitle = subtitle,
    icon = it.cover or nil,
    glyph = glyphFor(it.kind),
    alt = alt,
  }
end

local function searchSubtitle(it)
  local parts = {}
  if it.onServer then table.insert(parts, "On server") end
  table.insert(parts, kindWord(it.kind))
  if it.next and it.next.label then
    table.insert(parts, "Next: " .. it.next.label .. "  ·  Ctrl+Enter resumes")
  elseif it.progress and it.progress.total then
    table.insert(parts, tostring(it.progress.done) .. " / " .. tostring(it.progress.total))
  end
  return table.concat(parts, " · ")
end

local function hint(title, subtitle, glyph)
  return { id = "", title = title, subtitle = subtitle or "", glyph = glyph or "alert-triangle" }
end

local function errorRow(err)
  local kind = err and err.kind or "missing"
  if kind == "missing" then
    return hint("Install Tankobon's query tool (tankobon-query)", "scripts/install-linux.sh desktop in the Tankobon repo")
  elseif kind == "version" then
    return hint("tankobon-query is a different version: reinstall Tankobon")
  elseif kind == "mal-not-set-up" then
    return { id = "tankobon://go/settings/myanimelist", title = "MyAnimeList isn't set up in Tankobon",
             subtitle = "Enter opens Settings › MyAnimeList in Tankobon", glyph = "alert-triangle" }
  end
  return hint((err and err.message ~= "" and err.message) or "Tankobon couldn't answer")
end

local function parse(stdout)
  local ok, v = pcall(noctalia.json.decode, stdout or "")
  if not ok or type(v) ~= "table" then return nil, { kind = "missing" } end
  if v.error then return nil, { kind = tostring(v.error.kind or ""), message = tostring(v.error.message or "") } end
  if v.v ~= 1 then return nil, { kind = "version" } end
  return v, nil
end

local function continueRows(res)
  local out = {}
  local function add(list, verb)
    for _, it in (list or {}) do
      local sub = (it.onServer and "On server · " or "") .. verb
      if it.next and it.next.label then sub = sub .. " · " .. it.next.label end
      local route = (it.next and it.next.route) or pageRoute(it.kind, it.id)
      table.insert(out, itemRow(it, sub, route, nil))
    end
  end
  add(res.watching, "Continue watching")
  add(res.reading, "Continue reading")
  if #out == 0 then out[1] = hint("Nothing to continue", "Type a title to search your library", "device-tv") end
  return out
end

local function searchRows(res, text)
  local out = {}
  local items = res.items or {}
  local tg = res.target
  if tg and tg.route then
    local show
    for _, it in items do
      if it.id == tg.seriesId and ((it.kind == "anime") == (tg.seriesKind == "anime")) then show = it end
    end
    table.insert(out, {
      id = tg.route, title = tg.label or "", subtitle = show and show.title or "",
      icon = show and show.cover or nil, glyph = tg.kind == "episode" and "device-tv" or "book",
    })
  end
  for _, it in items do
    table.insert(out, itemRow(it, searchSubtitle(it), pageRoute(it.kind, it.id), it.next and it.next.route or nil))
  end
  table.insert(out, {
    id = "tankobon://mal/search?kind=anime&q=" .. noctalia.string.urlEncode(text),
    title = "Search MyAnimeList for “" .. text .. "”", subtitle = "Opens in Tankobon", glyph = "search",
  })
  return out
end

local function malRows(res, kind)
  local out = {}
  for _, it in (res.items or {}) do
    local parts = {}
    if it.type then table.insert(parts, MAL_TYPES[tostring(it.type):lower()] or tostring(it.type)) end
    if it.year then table.insert(parts, tostring(it.year)) end
    if type(it.score) == "number" then table.insert(parts, string.format("★ %.1f", it.score)) end
    if it.inLibrary then table.insert(parts, "In library") end
    local pic = type(it.picture) == "string" and it.picture or ""
    table.insert(out, {
      id = "tankobon://mal/" .. kind .. "/" .. tostring(it.malId), title = it.title or "",
      subtitle = table.concat(parts, " · "), icon = pic:sub(1, 1) == "/" and pic or nil, glyph = "search",
    })
  end
  if #out == 0 then out[1] = hint("Nothing on MyAnimeList for that", "", "search") end
  return out
end

local function commandRows(text)
  local out = {}
  for i, c in COMMANDS do
    local s = 1 - i * 0.001
    if text ~= "" then
      s = math.max(noctalia.fuzzyScore(text, c[1]) or 0, noctalia.fuzzyScore(text, c[3]) or 0)
    end
    if text == "" or s > 0 then
      table.insert(out, { id = "tankobon://" .. c[2], title = c[1], subtitle = "Tankobon", glyph = "terminal-2", score = s })
    end
  end
  table.sort(out, function(a, b) return a.score > b.score end)
  return out
end

function M.query(term, done)
  local q = mode(term)
  if q.mode == "commands" then
    done(commandRows(q.text))
    return
  end
  if q.mode == "mal" and q.text == "" then
    done({ hint("Search MyAnimeList", "Type a title after “mal” (“mal manga …” for manga)", "search") })
    return
  end
  if not noctalia.fileExists(BIN) then
    done({ errorRow({ kind = "missing" }) })
    return
  end
  local argv
  if q.mode == "continue" then
    argv = { BIN, "continue", "--limit", "6" }
  elseif q.mode == "mal" then
    argv = { BIN, "mal", q.kind, q.text, "--limit", "8" }
    done({ hint("Searching MyAnimeList…", q.text, "search") })
  else
    argv = { BIN, "search", q.text, "--limit", "8" }
  end
  noctalia.runAsync(argv, function(result)
    local res, err = parse(result.stdout)
    if err then
      done({ errorRow(err) })
    elseif q.mode == "continue" then
      done(continueRows(res))
    elseif q.mode == "mal" then
      done(malRows(res, q.kind))
    else
      done(searchRows(res, q.text))
    end
  end)
end

function M.activate(row, alt)
  local route = (alt and row.alt) or row.id
  noctalia.runAsync({ OPEN, route })
end

return M
```

- [ ] **Step 4: Add them to SOURCES**

In `panel.luau`, replace the `SOURCES` table with the full display order:

```lua
local SOURCES = {
  require("./apps.luau"),
  require("./windows.luau"),
  require("./actions.luau"),
  require("./files.luau"),
  require("./web.luau"),
  require("./tankobon.luau"),
  require("./lumen.luau"),
  require("./calc.luau"),
}
```

- [ ] **Step 5: Lint, test, try**

Run: `noctalia plugins lint config/noctalia/plugins && bash tests/run.sh`
Expected: `0 errors, 0 warnings`, `yoake: ok`.

Then `noctalia msg panel-toggle yoake/spotlight:search` and check:
- `/` alone shows the dim files hint; `/yoake` lists files and folders; Enter opens one.
- `~` typed into the empty bar opens the Tankobon panel and closes Spotlight.
- Typing `~f` then backspacing to `~` lists Continue watching / reading rows.
- `~frieren` (any title in the library): Enter opens its page; Ctrl+Enter resumes it. If Ctrl+Enter does nothing (Noctalia didn't hand the chord over while the field has focus), make Enter resume when there is something to resume: in `searchRows` pass `it.next and it.next.route or pageRoute(it.kind, it.id)` as the route and `nil` as alt, drop `"ctrl+Return"` from `capture_keys`, drop `"  ·  Ctrl+Enter resumes"` from `searchSubtitle`, note it in the spec's Keys section, and in Task 6's README text write `<kbd>Enter</kbd> runs (in Tankobon it resumes)` instead of the Ctrl+Enter sentence.
- `~> sync` shows Tankobon's commands; `~mal frieren` searches MyAnimeList.

- [ ] **Step 6: Commit**

```bash
git add config/noctalia/plugins/spotlight
git commit -m "Spotlight: / files (tsukiyo's plocate index) and ~ Tankobon; ~ into an empty bar opens the Tankobon panel, Ctrl+Enter resumes"
```

---

### Task 6: Switch over to Spotlight

**Files:**
- Modify: `config/hypr/desk/binds.lua:16-17`
- Delete: `config/noctalia/plugins/{calc,windows,actions,web,files,lumen}/`, `config/noctalia/plugins/tankobon/provider.luau`
- Modify: `config/noctalia/plugins/tankobon/plugin.toml`, `config/noctalia/plugins/tankobon/panel.luau:2` (comment)
- Modify: `config/noctalia/config.toml` (`[shell.launcher]` block, `[plugins]` block)
- Modify: `README.md` (the "A launcher like tsukiyo's Spotlight" section)
- Modify: `docs/specs/2026-12-13-spotlight-launcher-design.md`

- [ ] **Step 1: Binds**

In `config/hypr/desk/binds.lua`, replace lines 16–17:

```lua
bind("SUPER + SUPER_L", nmsg("panel-toggle yoake/spotlight:search"), { release = true })   -- tap Super: Spotlight
bind("SUPER + Space", nmsg("panel-toggle yoake/spotlight:search"))   -- Spotlight (search apps, windows, actions, …)
```

Run: `luac -p config/hypr/desk/binds.lua && hyprctl reload`
Expected: no output from luac, `ok` from hyprctl. Tap Super: Spotlight opens.

- [ ] **Step 2: Remove the old launcher plugins**

```bash
git rm -r -q config/noctalia/plugins/calc config/noctalia/plugins/windows config/noctalia/plugins/actions \
  config/noctalia/plugins/web config/noctalia/plugins/files config/noctalia/plugins/lumen \
  config/noctalia/plugins/tankobon/provider.luau
```

In `config/noctalia/plugins/tankobon/plugin.toml`, change the description and delete the provider block, so the file reads:

```toml
id = "yoake/tankobon"
name = "Tankobon"
version = "1.0.0"
plugin_api = 59
icon = "device-tv"
description = "Your Tankobon library: Continue watching / reading and a library search as cover cards (~ in Spotlight)."

# The panel: cover cards for Continue watching / reading and library search. "~" typed into an empty Spotlight opens it.
[[panel]]
id = "library"
entry = "panel.luau"
width = 1000
height = 700
placement = "floating"
position = "center"
keyboard_focus = "exclusive"
# Arrow keys move between the cards (onKey in panel.luau); Enter stays with the search field.
capture_keys = ["left", "right", "up", "down"]
```

In `config/noctalia/plugins/tankobon/panel.luau` line 2, replace `-- The Tankobon panel: typing "~" in the launcher opens it` with `-- The Tankobon panel: typing "~" into an empty Spotlight opens it`.

- [ ] **Step 3: config.toml**

Replace everything from `# Launcher (tap Super or Super+Space): …` through the end of the `# Search modes like tsukiyo's Spotlight …` comment block (the `[shell.launcher]` table, its `pinned` list and the comment after it) with:

```toml
# The launcher is Spotlight (yoake/spotlight, config/noctalia/plugins/spotlight), on Super and Super+Space: one search
# bar that grows into results. = calculator, @ windows, > actions, / files, ! web, ~ Tankobon, ? Lumen.
# Noctalia's own launcher only opens for its emoji (/emo, Super+.) and yoake's keys list (/keys, Super+/).
```

and replace the `[plugins]` comment's last line and `enabled` list with:

```toml
# spotlight is the launcher, tankobon its ~ panel, keys the /keys list in Noctalia's launcher, claude the bar's rings.
[plugins]
auto_update = "none"
enabled = ["yoake/wallfx", "yoake/spotlight", "yoake/tankobon", "yoake/keys", "yoake/claude"]
```

(keep the two comment lines above it that start `# Plugins: only my own…` and `# auto-updates. yoake/wallfx…`.)

Run: `noctalia config validate config/noctalia/config.toml`
Expected: valid, no `WARN`.

- [ ] **Step 4: README**

Replace the section from `### A launcher like tsukiyo's Spotlight` up to (not including) `### Every wallpaper in one picker` with:

```markdown
### Spotlight as the launcher
<kbd>Super</kbd> or <kbd>Super</kbd>+<kbd>Space</kbd> opens tsukiyo's Spotlight look, rebuilt as a Noctalia plugin
([`config/noctalia/plugins/spotlight`](config/noctalia/plugins/spotlight)): just a search bar, which grows into
results as you type (Top Hit, then apps, windows and actions). <kbd>↑</kbd> <kbd>↓</kbd> pick, <kbd>Enter</kbd> runs,
<kbd>Ctrl</kbd>+<kbd>Enter</kbd> resumes in Tankobon. Start with a symbol to search one thing:

| Type | Searches |
|---|---|
| `=` | calculator (qalc: sums, units, currencies); Enter copies |
| `@` | open windows; Enter focuses |
| `>` | actions: lock, sleep, log out, restart, wallpaper, screenshot, … |
| `/` | files in `~` (tsukiyo's plocate index) |
| `!` | the web (Brave Search), or opens a URL |
| `~` | [Tankobon](https://github.com/Izuulo/tankobon): `~` alone opens a panel of cover cards (Continue watching / reading, library search); `~frieren`, `~mal …`, `~> …` search as rows |
| `?` | asks Lumen |

Noctalia's own launcher is still there for emoji (<kbd>Super</kbd>+<kbd>.</kbd>) and the desktop's keys
(<kbd>Super</kbd>+<kbd>/</kbd>). Design: [`docs/specs/2026-12-13-spotlight-launcher-design.md`](docs/specs/2026-12-13-spotlight-launcher-design.md).

```

- [ ] **Step 5: Spec**

In `docs/specs/2026-12-13-spotlight-launcher-design.md`:
- Status line → `Status: **built 2026-12-13**.`
- Replace the bullet starting `- Nothing scrolls:` with `- Results scroll when they're taller than the panel (\`ui.scroll\`), keeping the selected row in view.`
- In "How it's built": replace the tree with the flat layout from this plan's File Structure, replace `Top Hit = the highest score over all rows when that score is ≥ 0.5` with `Top Hit = the best row with a score above 0 (fuzzyScore's scale isn't documented)`, and replace `Typing is debounced 80 ms before querying.` with `There's no debounce (Noctalia plugins have no timer); stale answers are dropped instead.`
- If Task 3's or Task 5's fallbacks were used, say so where the scroll and Ctrl+Enter are described.

- [ ] **Step 6: Everything**

Run: `bash tests/run.sh`
Expected: `yoake: ok`.

Run: `noctalia msg config-reload; noctalia msg plugins list`
Expected: exactly wallfx, spotlight, tankobon, keys, claude. (Restart the shell with Ctrl+Super+Alt+R if removed plugins are still listed.)

By hand: tap Super and Super+Space (bar only), `fire` (Top Hit + Applications), every prefix once, ↑ ↓ wrap, hover and click, Escape, reopen empty, `~` alone opens the Tankobon panel, Super+. still opens Noctalia's emoji, Super+/ still lists the keys, Super+V still opens the clipboard.

- [ ] **Step 7: Commit**

```bash
git add -A config/hypr/desk/binds.lua config/noctalia README.md docs/specs/2026-12-13-spotlight-launcher-design.md
git commit -m "Super and Super+Space open Spotlight; the old launcher-mode plugins go, Tankobon keeps its panel"
```
