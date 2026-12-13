# Spotlight as yoake's launcher

Status: **designed 2026-12-13**, not built.

## What I want

I like everything about Noctalia except how its launcher looks. tsukiyo's Spotlight (`~/tsukiyo/spotlight/`) fits
this rice better: one search pill that grows into results. Spotlight is Quickshell QML and Noctalia 5.7 runs Luau
plugins, so the QML can't be reused. This is a rebuild of Spotlight's **look and feel** as a Noctalia panel plugin,
`yoake/spotlight`, in Noctalia's colours and glass panel.

Left out, on purpose: the preview pane (a Noctalia panel's width is fixed, so it would make the empty bar ~900 px
wide), faces / FaceHost / BarHost / DockHost (the Caelestia drawer hosting), the `:` Pokémon party, the `#`
clipboard (Super+V stays Noctalia's), Spotlight's own settings file and its Ctrl+/ guide (Super+/ stays Noctalia's
keys list).

## How it looks

- **Panel:** `[[panel]]` `search`, `placement = "floating"`, upper middle of the screen, `width = 640`,
  `height = "content"` with `max_height = 560`. Noctalia draws the panel itself (glass, corners, border); the plugin
  adds no background of its own.
- **Opening:** just the search bar, nothing under it. No pinned apps.
- **Search bar:** a magnifier glyph (`ui.glyph`), then `ui.input` with `fontSize = 22`, `frameVisible = false`,
  `focus = true`, placeholder `Spotlight Search`. The text is fresh on every open.
- **Prefix hint:** when the text is only a prefix (`!`, `=`, …), one dim row under the bar says what it does, e.g.
  `! Search or enter a URL`, `= Calculate`, `@ Open windows`.
- **Sections:** each with a small dim header (`fontSize = 11`, `on_surface_variant`): **Top Hit**, then the sources
  in this order: Applications, Windows, Actions, Files, Web, Tankobon, Lumen, Calculator. Empty sections aren't shown.
  Plain search: up to 5 rows per section. Under a prefix: only that source, up to 50 rows, no Top Hit.
- **Rows:** 44 px high, radius 10, `paddingH = 12`. A 28 px icon (`ui.image` with `noctalia.appIconPath(icon, 56)`,
  cached per name), or `ui.glyph` when there's no icon file. Title 15 px, one line. Selected row: `fill = "primary/0.9"`,
  title and glyph in `on_primary`, the subtitle shown after the title at 12 px and 60% opacity. Not selected: no
  fill, title `on_surface`, no subtitle.
- Nothing scrolls: the panel only ever holds what fits under `max_height` (Top Hit + 5 per section in plain search;
  a prefix list is cut to fit, the selection never leaves the visible rows).

## Keys and mouse

- **Super** (tap) and **Super+Space** open/close it: `noctalia msg panel-toggle yoake/spotlight:search`.
- **↑ / ↓** move the selection, wrapping. The first row is selected after every search.
- **Enter** (`onSubmit`) runs the selected row and closes the panel (unless the source keeps it open, e.g. the web
  source's bare `!` row).
- **Ctrl+Enter** runs the row's alternate action where it has one (Tankobon: resume; otherwise the same as Enter).
- **Escape** closes; Noctalia handles it.
- Hovering a row selects it; clicking runs it.
- `capture_keys = ["up", "down", "ctrl+Return"]`. If `ctrl+Return` can't be captured while the input has focus,
  Ctrl+Enter is dropped and Tankobon rows resume on plain Enter when there's something to resume (what the current
  provider does).
- Unchanged, still Noctalia's: Super+. emoji (`launcher /emo`), Super+/ keys list (`launcher /keys`), Super+V
  clipboard.

## How it's built

```
config/noctalia/plugins/spotlight/
  plugin.toml
  panel.luau          -- the bar, sections, rows, keys; owns query state
  rank.luau           -- prefix parsing, merging sources into sections, Top Hit
  sources/
    apps.luau  calc.luau  windows.luau  actions.luau  web.luau  files.luau  tankobon.luau  lumen.luau
  tankobon-open.sh    -- moved from plugins/tankobon/open.sh (the Tankobon panel keeps its own copy)
tests/spotlight_test.luau
```

Every source module returns the same table:

```lua
{
  id = "windows", section = "Windows", symbol = "@", hint = "Open windows",
  global = true,                      -- answers plain search too (apps, windows, actions; others prefix only)
  query = function(term, done) ... done(rows) end,   -- rows: { id, title, subtitle?, icon?, glyph?, score, alt? }
  activate = function(row, alt) ... return keepOpen end,
}
```

- **apps** (new): lists `*.desktop` in `$XDG_DATA_HOME/applications` and each `$XDG_DATA_DIRS/applications`
  (one `runAsync` of `find`, then `noctalia.readFile` per file). Keeps `Name`, `GenericName`, `Keywords`, `Icon`;
  skips `NoDisplay=true`, `Hidden=true` and entries whose `OnlyShowIn` doesn't include Hyprland. Earlier directories
  win for the same id. The list is read once on the first open and again when the panel opens more than 60 s after
  the last read. Score: `fuzzyScore` on the name, then generic name / keywords at 0.8×. Launch:
  `gtk-launch <id>`.
- **calc, windows, actions, web, files, tankobon, lumen:** the logic of today's `plugins/<name>/provider.luau`,
  turned into this module shape (`launcher.setResults` becomes `done`, `launcher.setQuery` becomes the panel setting
  the text). Files goes back to a plain `/` (the `//` was only for Noctalia's launcher). `~` with nothing after it
  opens the Tankobon panel (`noctalia.togglePanel("yoake/tankobon:library")`) and closes Spotlight.
- **rank.luau:** `parse(text)` → `{ source = id|nil, term }`; `merge(answers, prefixed)` → sections, with Top Hit =
  the highest score over all rows when that score is ≥ 0.5, taken out of its own section.
- **Stale answers:** each keystroke bumps a sequence number; a source's `done` for an older number is dropped.
  Sources answer one by one and the panel re-renders as they come in. Typing is debounced 80 ms before querying.
- **A failing source** (bad JSON, missing tool) answers with one row `<Section> couldn't answer` and the reason as its
  subtitle; the other sections are unaffected.

### What goes away

- `plugins/calc`, `windows`, `actions`, `web`, `files`, `lumen`: deleted, nothing uses them.
- `plugins/tankobon`: the `[[launcher_provider]]` entry and `provider.luau` are removed; the panel stays.
- `plugins/keys`: unchanged (Super+/ uses it through Noctalia's launcher).
- `config.toml`: `[shell.launcher]` loses `default_view` and `pinned`; the launcher comment explains that Spotlight
  is the launcher now and Noctalia's is only opened for `/emo` and `/keys`. The `yoake/spotlight` plugin is enabled
  where the others were.
- `config/hypr/desk/binds.lua`: Super tap and Super+Space point at Spotlight.
- `README.md`: the launcher section and prefix table describe Spotlight (`/` for files).

## Testing

- `tests/run.sh` passes: config validates with no warnings, plugin lint is clean.
- `tests/spotlight_test.luau`, run from `tests/run.sh` when a `luau` binary is there (it isn't installed yet: Arch's
  `luau` package; without it run.sh prints `skip: luau not installed`, like it does for luac): stubs `noctalia`, then checks
  `rank.parse` for every prefix and for plain text, `rank.merge` (5 per section, Top Hit threshold and removal, empty
  sections dropped, prefix mode has no Top Hit), and the apps `.desktop` parser on fixture text (NoDisplay, Hidden,
  OnlyShowIn, earlier directory wins).
- By hand: Super and Super+Space open it as just the bar; typing `fire` shows Top Hit + Applications; each prefix
  answers and its Enter does the right thing; ↑ ↓ wrap; hover and click; Escape closes; a second open starts empty;
  `~` alone opens the Tankobon panel.
