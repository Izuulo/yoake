# Spotlight as yoake's launcher

Status: **built 2026-12-13**.

## What I want

I like everything about Noctalia except how its launcher looks. tsukiyo's Spotlight (`~/tsukiyo/spotlight/`) fits
this rice better: one search pill that grows into results. Spotlight is Quickshell QML and Noctalia 5.7 runs Luau
plugins, so the QML can't be reused. This is a rebuild of Spotlight's **look and feel** as a Noctalia plugin,
`yoake/spotlight`, in Noctalia's colours. It is a layer, not a panel: a Noctalia panel's width is fixed, so a
full-screen layer draws the dim, the card and the preview pane itself.

Left out, on purpose: faces / FaceHost / BarHost / DockHost (the Caelestia drawer hosting), the `:` Pokémon party,
the `#` clipboard (Super+V stays Noctalia's), Spotlight's own settings file and its Ctrl+/ guide (Super+/ stays
Noctalia's keys list).

## How it looks

- **Layer:** `[[layer]]` `search` (`layer.luau`), `layer = "overlay"`, anchored on all four edges, `exclusive_zone = -1`
  (over the bar too), `keyboard = "exclusive"`, `output = "focused"`.
- **Grows out of the bar** (2026-12-13, was a floating card 22% down): the card hangs from the top bar's bottom edge
  (`bar.default.margin_edge` + `thickness`, 34 px here; the bar's surface is taller because its shadow hangs below it),
  centred on the monitor under the clock, 680 px wide. Its top corners are square where it meets the bar, with
  concave flares of radius 18 curving it into the bar as Noctalia's attached panels have; its bottom corners are
  round (18). A plugin box has one radius and no concave corners, so `geom.luau` cuts both kinds of corner out of a
  plain rounded box (a circle with a thick border, clipped to a square). The card is the bar's glass: `surface` at
  `bar.default.background_opacity` (0.40 now), blurred by the same Hyprland blur (rules.lua), no outline (the bar has
  none, and one would draw a line across the join). The screen under the bar is dimmed (30% black; a click on it
  closes), drawn around the card so nothing darkens its glass; the bar isn't dimmed.
- **Reads like the bar, no seam, windows showing through:** Hyprland blurs each surface on its own from what is
  already on screen, so a glass surface drawn after another blurs that one's tint (a dark band along the join: over
  white, bar 161 and card top 124). So the blur happens first and the tints after it (rules.lua `order`):
  `yoake/glass` (config/noctalia/plugins/glass) draws the bar's exact shape at alpha 1/255 with Hyprland's blur, under
  everything; Spotlight's `search` layer (on `top`, order 1) and Noctalia's panels blur next and see the bar's area
  blurred but untinted; the bar comes last with its own blur off (`compositor_blur = false`) and only its tint.
  The bar's drop shadow is off (drawn after Spotlight, it fell across the card: 135 against 154) and panels meet the
  bar edge to edge (`panel_overlap = 0`; a 1 px overlap got both tints). Over white the bar runs 158, 154 into the
  card's 153, 153 with no step, and windows behind the card show through blurred. (xray also hid the band, but it
  blurs only the wallpaper, so it was dropped.) With no top bar (disabled, auto-hidden or on another edge) the card
  hangs from the top of the screen.
- **Motion:** opening, the card's height grows down from the bar's edge with the content fading in as it fills (the
  content keeps its size and is clipped, not squeezed), and the flares grow with it; closing folds it back up into the
  bar. 200 ms OutCubic in and 200 ms InOutQuad out, Noctalia's own attached-panel timings. Width and height follow the
  results and the preview over 180 ms OutQuart. `shell.animation.enabled = false` makes all of it instant, and
  `shell.animation.speed` divides the times.
- **Plugin panel instead?** Rechecked for this change: since plugin API 13/42 a `[[panel]]` can capture keys (`onKey`)
  and follow its content's height, but its width is still fixed, and the preview and the Tankobon face resize the
  card's width. So it stays a layer.
- **Preview pane:** with a row selected the card widens by 380 px for a preview of it (its icon at 96 px and its
  title). The empty bar has none.
- **Opening:** just the search bar, unfolding out of the top bar, nothing under it. No pinned apps.
- **Search bar:** a magnifier glyph (`ui.glyph`), then `ui.input` with `fontSize = 22`, `frameVisible = false`,
  `focus = true`, placeholder `Spotlight Search`. The text is fresh on every open.
- **Prefix hint:** when the text is only a prefix (`!`, `=`, …), one dim row under the bar says what it does, e.g.
  `! Search the web, or enter a URL`, `= Calculate: a sum, a conversion (5 ft to cm) or a date`, `? Ask Lumen`.
  Sources with `emptyLists` (`@`, `>`, `~`) list their rows right away instead and show no hint.
- **Sections:** each with a small dim header (`fontSize = 11`, `on_surface_variant`): **Top Hit**, then the sources
  in this order: Applications, Windows, Actions, Files, Web, Tankobon, Lumen, Calculator. Empty sections aren't shown.
  Plain search: up to 5 rows per section. Under a prefix: only that source, up to 50 rows, no Top Hit. A row marked
  `noTop` (Log Out, Restart, Shut Down and Suspend in plain search) is never the Top Hit; it stays in its section.
- **Rows:** 44 px high, radius 10, `paddingH = 12`. A 28 px icon (`ui.image` with `noctalia.appIconPath(icon, 56)`,
  cached per name), or `ui.glyph` when there's no icon file. Title 15 px, one line. Selected row: `fill = "primary/0.9"`,
  title and glyph in `on_primary`, the subtitle shown after the title at 12 px and 60% opacity. Not selected: no
  fill, title `on_surface`, no subtitle.
- Results scroll when they're taller than the card (`ui.scroll`, body at most 440 px), keeping the selected row in view.

## Keys and mouse

- **Super** (tap) and **Super+Space** open it: `noctalia msg plugin yoake/spotlight:svc all open`. A hidden layer has
  no runtime to take IPC, so the `[[service]]` `svc` (`svc.luau`) shows the layer and enters Hyprland's `spotlight`
  submap. A layer gets no keys of its own, so that submap (`config/hypr/desk/binds.lua`) sends Escape, ↑, ↓,
  Ctrl+Enter, a second Super tap and Super+Space to the layer as IPC (`noctalia msg plugin yoake/spotlight:search all
  escape|up|down|alt`). Every close leaves the submap again (`hl.dsp.submap("reset")`), and the shell restart bind
  (Ctrl+Super+Alt+R) works inside it, so a dead Noctalia can't leave the keyboard stuck there.
- **↑ / ↓** move the selection, wrapping. The first row is selected after every search.
- **Enter** (`onSubmit`) runs the selected row and closes Spotlight.
- **Ctrl+Enter** runs the row's alternate action where it has one (Tankobon: resume; otherwise the same as Enter).
- **Escape** closes through the submap (it sends `escape`). A click outside the card closes directly, and leaves the
  submap like every close does.
- Hovering a row selects it; clicking runs it. Hover is ignored for 0.4 s after a key or new rows, so a resting
  pointer doesn't steal the selection back on every re-render.
- No fallbacks were needed: Ctrl+Enter comes through the submap (Tankobon resumes on it), and `ui.scroll` keeps the
  selected row in view with `revealKey`.
- Unchanged, still Noctalia's: Super+. emoji (`launcher /emo`), Super+/ keys list (`launcher /keys`), Super+V
  clipboard.

## How it's built

```
config/noctalia/plugins/spotlight/
  plugin.toml         -- plugin_api 60 (Noctalia 5.7.0 rejects 61); the [[service]] svc and the [[layer]] search
  svc.luau            -- `open`: shows the layer, enters the spotlight submap
  layer.luau          -- the dim, card, bar, sections, rows, preview, IPC keys; owns query state
  card.luau           -- the card's shape, tweens and glass colour
  geom.luau           -- where the card hangs (the bar's edge), the columns, and the corner cuts (flares, round corners)
  rank.luau           -- prefix parsing, merging sources into sections, Top Hit
  desktop.luau  desktop-keys.awk   -- the .desktop parser, and the awk that pre-filters its input
  apps.luau  calc.luau  windows.luau  actions.luau  web.luau  files.luau  tankobon.luau  lumen.luau   -- the sources
  (tankobon.luau runs ../tankobon/open.sh, the Tankobon panel's script, shared: not moved or copied)
tests/spotlight_test.luau  tests/spotlight_awk_test.sh
```

Every source module returns the same table:

```lua
{
  id = "windows", section = "Windows", symbol = "@", hint = "Open windows",
  global = true,                      -- answers plain search too (apps, windows, actions; others prefix only)
  emptyLists = true,                  -- optional: the bare prefix lists rows instead of showing the hint
  open = function() ... end,          -- optional: runs on every open (apps reads its list here)
  query = function(term, done, prefixed, guard) ... done(rows) end,
    -- rows: { id, title, subtitle?, icon?, glyph?, score, alt?, noTop? }; an id of "" is a hint row (never run).
    -- guard(fn) wraps a runAsync callback: an error in it becomes the source's "couldn't answer" row
  activate = function(row, alt) ... end,   -- returns nothing; Spotlight always closes after it (an error keeps it open)
}
```

Activated commands are plain `noctalia.runAsync` calls and outlive the layer's runtime when it is destroyed on close
(checked with a `sleep 2; touch` child; `noctalia.copyToClipboard` too).

- **apps** (new): lists `*.desktop` in `$XDG_DATA_HOME/applications` and each `$XDG_DATA_DIRS/applications`
  (one `runAsync`; `desktop-keys.awk` cuts each file down to the few keys the parser reads, because parsing whole
  files in Luau ran past Noctalia's CPU budget). Keeps `Name`, `GenericName`, `Keywords`, `Icon`;
  skips `NoDisplay=true`, `Hidden=true` and entries whose `OnlyShowIn` doesn't include Hyprland. Earlier directories
  win for the same id. The list is read on every open. Score: `fuzzyScore` on the name, then generic name / keywords at 0.8×. Launch:
  `gtk-launch <id>`.
- **calc, windows, actions, web, files, tankobon, lumen:** the logic of today's `plugins/<name>/provider.luau`,
  turned into this module shape (`launcher.setResults` becomes `done`, `launcher.setQuery` becomes the layer setting
  the text). Files goes back to a plain `/` (the `//` was only for Noctalia's launcher). `~` with nothing after it
  typed into an empty bar grows the card into Tankobon's face (`face.luau`, a copy of yomichi's Tankobon face; logic
  in `tkpanel.luau`), with its own submaps (`spotlight-face*` in desk/binds.lua) for Tab, ←/→, Ctrl+1…5, Ctrl+O/G/M
  and Escape/Backspace going back.
- **rank.luau:** `parse(text)` → `{ source = id|nil, term }`; `merge(answers, prefixed)` → sections, with Top Hit =
  the best row scoring at least 0.75 per typed letter (`fuzzyScore` divided by the search length; see `rank.luau`), taken out of its own section.
- **Stale answers:** each keystroke bumps a sequence number; a source's `done` for an older number is dropped.
  Sources answer one by one and the layer re-renders as they come in. There's no debounce (Noctalia plugins have no
  timer); stale answers are dropped instead.
- **A failing source** (bad JSON, missing tool) answers with one row `<Section> couldn't answer` and the reason as its
  subtitle; the other sections are unaffected. An error inside a source's `runAsync` callback counts too, through the
  `guard` the layer hands each `query`.

### What goes away

- `plugins/calc`, `windows`, `actions`, `web`, `files`, `lumen`: deleted, nothing uses them.
- `plugins/tankobon`: the `[[launcher_provider]]` entry and `provider.luau` are removed; the panel stays.
- `plugins/keys`: unchanged (Super+/ uses it through Noctalia's launcher).
- `config.toml`: the `[shell.launcher]` table (pinned apps) is gone; a comment explains that Spotlight is the launcher
  now and Noctalia's is only opened for `/emo` and `/keys`. `[plugins]` enables wallfx, spotlight, tankobon, keys and
  claude.
- `config/hypr/desk/binds.lua`: Super tap and Super+Space point at Spotlight.
- `README.md`: the launcher section and prefix table describe Spotlight (`/` for files).

## Testing

- `tests/run.sh` passes: config validates with no warnings, plugin lint is clean.
  It also runs `luau-analyze` over the plugins and fails on undefined names (the Noctalia globals and the callbacks it
  calls by name are filtered, explicitly).
- `tests/spotlight_test.luau`, run from `tests/run.sh` when a `luau` binary is there (Arch's `luau` package; without it
  run.sh prints `skip: luau not installed`, like it does for luac): checks
  `rank.parse` for every prefix and for plain text, `rank.merge` (5 per section, Top Hit selection and removal, empty
  sections dropped, prefix mode has no Top Hit), and the apps `.desktop` parser on fixture text (NoDisplay, Hidden,
  OnlyShowIn, earlier directory wins), and `geom.luau`: the bar's edge from the settings (and 0 with no top bar),
  the flares growing with the card, whole-px centred columns, and that each corner cut's circle has its hole of radius
  r on the right corner and covers its square.
- By hand: Super and Super+Space open it as just the bar; typing `fire` shows Top Hit + Applications; each prefix
  answers and its Enter does the right thing; ↑ ↓ wrap; hover and click; Escape closes; a second open starts empty;
  `~` alone opens Tankobon's face.
