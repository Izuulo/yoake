# Spotlight, hardened and Raycast-like

Status: **built 2026-12-17** (cloud session; checked headless, see "How it was checked").

## What I asked for

Spotlight looks good, is fast and launches apps, but next to Raycast on the MacBook it doesn't feel solid: I want to
expect it to work every time. I want a dedicated settings window like Raycast's (attach to the bar or not, aliases,
web shortcuts, "whatever you can do with Raycast"), in our own UI. And Super over a fullscreen game was broken: the bar
and Spotlight showed for a split second, then the game took the keyboard back.

## Raycast, and what was ported

From Raycast's manual and github.com/raycast/script-commands (the core is closed; the repo is the extension store
and the script commands):

| Raycast | Spotlight now |
|---|---|
| Root search with frecency; learned prefixes ("obs" keeps opening Obsidian); Reset Ranking | `commands.luau`: usage.json counts runs and the last 6 searches per command; a learned prefix ranks it at 0.92, frecency lifts a score up to 30% (half-life 14 days); Ctrl+K → Reset Ranking |
| Aliases (exact alias = first; alias + space = argument) | one alias map for every command (apps, actions, quicklinks, snippets, scripts); exact = 100 (Top Hit), prefix = 0.9; alias + words fills a quicklink's or script's argument |
| Hotkeys per command | Settings → Commands → Hotkey; `hotkeys.lua` is bound by `desk/spotlight.lua` and runs `svc run <command>`; a command needing an argument opens Spotlight in its argument field |
| Quicklinks (`{argument}`, `{clipboard}`, Open With, icon, as fallback) | `quicklinks.luau` + `placeholders.luau`: `{query}`/`%s`/`{argument}`, `{clipboard}`, `{date …}`, `{uuid}`; link or command; open-with; glyph; fallback flag |
| Snippets (keyword, placeholders, paste) | `snippets.luau`: keyword = alias, Enter pastes (wtype Ctrl+V after the close), Ctrl+Enter copies. No system-wide expansion |
| Calculator inline in root search | `calc.luau` answers plain search when the text looks like a sum or conversion (`looksLikeMath`) |
| Fallback commands | "Use “…” with" section under every plain search: web, files, Lumen, plus quicklinks marked fallback; never the Top Hit, selected when nothing else matched |
| Favorites + Suggestions on an empty root | Settings → When opened → Favourites & suggestions (default stays "Search bar": the look I like) |
| Action Panel (⌘K), primary/secondary actions, shortcuts shown | Ctrl+K swaps the preview column for the row's actions; Enter / Ctrl+Enter shown; per-source actions (copy, reveal, close window, open script…) plus favourite, alias/hotkey, reset ranking, hide |
| Action bar at the bottom | 34 px footer: what the row is, what Enter does, Ctrl+K |
| Arguments with Tab | Tab on a row that takes one: the bar becomes its field, with the command as a chip; Backspace on it empty or Esc goes back |
| Script Commands (`@raycast.*` metadata, modes, arguments, needsConfirmation) | `scripts.luau`: same headers (also `@spotlight.*`), silent/compact via the service and a notification/OSD, fullOutput in the card, up to 3 arguments, confirmation |
| Window Management | `>` Left/Right Half, Center, Almost Maximize, Maximize, Fullscreen, Float, Pin, Close, Reset; halves/sizes through `yoake_window()` in `desk/spotlight.lua` |
| System commands with confirmation | Restart, Shut Down, Log Out: Enter twice (Settings → Advanced can turn it off) |
| Pop to Root Search timing | Settings → Keep last search: Never / 30 s / 90 s / 5 min / Always |
| Escape: back one level, then close | Esc leaves actions, argument field, output, confirmation; at the root it closes from Hyprland itself |
| Emacs navigation | Ctrl+P / Ctrl+N |
| Settings window (General, Extensions table with Alias/Hotkey/Enabled, Advanced) | `settings.luau`, a `[[panel]]` (900×620, floating, centred, overlay): General · Commands · Quicklinks · Snippets · Advanced |
| Window mode, screen | Position: Auto / Attached to bar / Floating; Width: Compact / Regular / Wide |

Left out: Raycast's extension store (a React runtime), AI, clipboard history and emoji (Noctalia's, on Super+V and
Super+.; reachable as `> Clipboard History` / `> Search Emoji`), floating notes, system-wide snippet expansion.

## Fullscreen: what was wrong and the fix

Spotlight's layer moved from `overlay` to `top` (2026-12-13) so its blur would see the bar's area untinted. Hyprland
draws a `top` layer under a fullscreen window and gives the keyboard back to the window: the "split second" and the
game re-taking focus. The old workaround lifted the bar and its glass through the overlay layer and back and toggled
`allow_new_top_layers_over_existing_fullscreen` around the open; it fixed the drawing, not the focus.

Now `desk/spotlight.lua` tells the service whether the focused window is really fullscreen (`open fullscreen`), and
`svc.luau` configures the layer to `overlay` before showing it (`top` otherwise). Overlay is drawn and focused over a
fullscreen window. In Auto placement (the default) the card then floats in the upper part of the screen instead of
hanging from a bar that's hidden under the window; the bar is left alone. The relayer trick and the submap hook are
gone.

## Making it solid

- **Every entry point is guarded** (`guarded()` in layer.luau: typing, Enter, IPC keys, clicks, hovers, frame ticks).
  An error shows on the card ("Spotlight hit an error", Enter/Esc closes) instead of leaving a Spotlight that holds the
  keyboard and answers nothing; an error while showing that closes it.
- **The service is the backstop**: every close (the layer's own, or Esc/Super from Hyprland, which also sends
  `svc closed`) arms a 0.7 s timer in the always-running service that hides the layer if it's still up and nothing
  reopened it. A stuck layer runtime can't keep the keyboard.
- **Esc at the root and Super close from Hyprland**, not from the layer, and reset the submap themselves.
- **Apps never go missing**: if Noctalia's app index (`noctalia.ext.apps`) hasn't answered in 1.5 s, the `.desktop`
  files are read instead.
- **A search never runs past Noctalia's CPU budget**: each script callback gets 25 ms of CPU, and a script that goes
  over is stopped. A cold first search (indexes still being built) could cost more than that across all eleven
  sources, and the last one in the list came back as "couldn't answer". `run()` now draws once per pass instead of
  once per source, and after ~8 ms hands the remaining sources to a fresh callback (`noctalia.ext.after(0)`).
- **Loose matches don't crowd the list**: an app's generic name and keywords count only when one of their words starts
  with what was typed, and a scattered fuzzy hit on its name (under 0.5: "fire" in Libre**O**f**f**ice **I**mp**re**ss) is
  dropped unless an alias or a learned prefix lifts it. Under a prefix (`>win`), a source's rows are sorted by score
  too.
- **Enter always does something**: fallbacks under every plain search; with nothing else matching, the first fallback
  is selected.
- **Dangerous rows need a second Enter** (4 s window), shown in the footer in the error colour.
- **Settings can't be corrupted**: `prefs.json` and `usage.json` are written to a temp file and renamed; on read,
  `Prefs.normalize` drops anything malformed field by field; aliases are `[a-z0-9 ._-]`, hotkeys are modifiers + key in
  `[A-Za-z0-9_]`, and `hotkeys.lua` is loaded by Hyprland with an empty environment and checked again before binding.

## Where things live

```
config/noctalia/plugins/spotlight/
  plugin.toml       service svc, layer search, panel settings (+ the three old settings, read once to import)
  layer.luau        the card: search, sections, preview, actions, footer, argument field, output, confirmation, guards
  card.luau geom.luau   attached frame (bar strip, flares) and the floating card (four cut corners)
  svc.luau          open (layer level, submap), the close backstop, hotkey runs, background script jobs
  settings.luau     Spotlight Settings
  prefs.luau        prefs.json / usage.json / hotkeys.lua; normalize, migrate, cleanAlias, cleanHotkey
  ctx.luau          the prefs and usage one runtime shares
  commands.luau     command keys, aliases, learned prefixes, frecency, favourites, suggestions
  placeholders.luau {query} {clipboard} {date} …
  quicklinks.luau snippets.luau scripts.luau   new sources (quicklinks replaces shortcuts.luau)
  apps windows actions files web calc tankobon lumen   sources (actions grew window commands; apps/files/windows actions)
  tkpreview.luau    Tankobon's preview pane, moved out of layer.luau unchanged
config/noctalia/spotlight-scripts/   example script commands (Raycast format)
config/hypr/desk/spotlight.lua       Super binds, the submaps, yoake_window(), hotkeys.lua
tests/spotlight_test.luau            + quicklinks, placeholders, prefs, commands, scripts, calc
tests/luau-run.sh                    runs a test against a copy of the plugins with `.luau` dropped from requires
```

Submaps: `spotlight` (Esc closes from Hyprland), `spotlight-nested` (Esc goes to the layer: back one step),
`spotlight-nested-empty` (also Backspace: leaves the empty argument field), and the face's three. All of them have
Super / Super+Space close, ↑ ↓, Ctrl+P/N, Ctrl+Enter, the shell restart; the search ones Tab, Ctrl+K, Ctrl+,.

## How it was checked

Screenshots from the run: `docs/screenshots/spotlight-raycast/` (01–12 Spotlight, 13–17 Settings).

The session ran in a cloud container without Hyprland (no GPU node), so:

- yoake's Noctalia was built from `shell/` with Nix and run on **headless sway** (pixman renderer) with a throwaway
  HOME whose `~/.config/noctalia` links to this checkout, sample `.desktop` apps and a `hyprctl` stub that logs what
  Spotlight asks Hyprland for. Spotlight was driven over IPC (`… search all text fire`, `down`, `actions`, `tab`, …)
  and photographed with grim. Sway draws no blur, so the glass looks flatter than on Hyprland.
- `desk/spotlight.lua` was run under plain Lua against a mock `hl` table: fullscreen detection, every submap's keys,
  the halves' geometry, and `hotkeys.lua` loading (malformed entries refused).
- `tests/run.sh` (Luau tests, luau-analyze, plugin lint, config validate, luac).
- A stress run: 40 open / type / close cycles over IPC with random 0–80 ms gaps (reopening mid-close included); it
  ended closed, the next open answered at once, and the log had no errors.

Found by running it, and fixed: the CPU budget above; the first-run import dropping the old keywords as aliases (so
"gh noctalia" stopped working); prefixed results in source order rather than by score; LibreOffice under "spo" and
"fire"; Settings' Commands table cutting names off; the Settings Alias box not focused when opened from Spotlight, and
Enter in the Hotkey box not applying it. Colour emoji (script icons) drew at the font's bitmap size until the
sandbox's fontconfig had the usual `10-scale-bitmap-fonts.conf`, which every distribution ships.

Not checked here, to do on the desktop: the overlay layer over a real fullscreen game on Hyprland, Hyprland's blur on
the floating card, the window commands' sizes on DP-1 (rotated), wtype pasting, and per-command hotkeys after
`hyprctl reload`.
