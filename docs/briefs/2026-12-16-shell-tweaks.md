# Brief: first round of shell tweaks (yoake's Noctalia fork)

yoake now builds its own Noctalia from `shell/` (upstream plus small tweaks, kept up to date with upstream's releases).
**Read `CLAUDE.md` first**: it covers the live-desktop rules, where a change goes, the build/update tools and the git
workflow. `shell/YOAKE.md` lists the tweaks so far (only the wallpaper picker's trash and open-folder actions).

Below are five places where yoake works around Noctalia from the outside. Each one could be done better inside the
shell. They're independent: one branch and PR each, in any order. For each, first read the workaround and the
Noctalia code it fights, and confirm the shell change really is better. If it isn't (or Hyprland, not Noctalia,
is the real limit), say so and skip it. Keep each change small and generic (no yoake paths or names; a switch is a
config key only if upstream would want it, otherwise an environment variable set in `config/noctalia/bin/noctalia`),
add it to `shell/YOAKE.md`, and remove the workaround it replaces.

## 1. Bar blur without the yoake/glass plugin

- **Today:** `config/noctalia/plugins/glass` draws the bar's blur on its own layer under the bar, and the bar runs
  with `compositor_blur = false` and `shadow = false` (`config/noctalia/config.toml`, `[bar.default]`). Without it, a
  panel or Spotlight meeting the bar showed a dark band along the join, and the bar's shadow fell across Spotlight's
  card. The layer order that makes this work is explained in `config/hypr/desk/rules.lua`. It also shows a faint
  step over bright wallpapers where the bar (0.45) meets the panels.
- **Idea:** fix the seam in the shell: the bar and its attached panels share one blur region (or the bar's blur
  leaves out the area a panel covers), and the shadow is cut out under any surface that meets the bar, not only
  Noctalia's own attached panels. Then drop yoake/glass and turn `compositor_blur` back on.
- **Done when:** with yoake/glass disabled, a panel and Spotlight opening from the bar show no band or line at the join,
  over a white and a dark window, on both monitors.

## 2. Bar and Spotlight over a fullscreen window

- **Today:** `config/hypr/desk/binds.lua` (top, `over_fullscreen` / `lifted`) moves the bar and the glass layer to the
  overlay layer and back (`bar-layer-set`, and a `relayer` IPC in `glass/svc.luau`), toggling Hyprland's
  `layers:allow_new_top_layers_over_existing_fullscreen`, so Spotlight can show over a fullscreen video without
  resizing it (PRs #37, #38). Rule: never resize or un-fullscreen the window.
- **Idea:** check whether the shell can do this itself, e.g. a bar/panel option to come up on the overlay layer
  while a panel or launcher is open over a fullscreen window, and go back after. This one may be mostly Hyprland's
  limit; if the shell version isn't simpler or more reliable than the Lua, leave it and write down why.
- **Done when:** Super over a fullscreen YouTube video in Brave shows the bar and Spotlight with no black flash and no
  resize, and closing Spotlight puts the video back on top, with the Lua workaround gone or smaller.

## 3. Lock screen: no login box on DP-1

- **Today:** Noctalia puts a login box on every screen the lock shows on. Leaving DP-1 out of `[lockscreen] monitors`
  makes it black, so DP-1 gets a transparent login box, as small as Noctalia allows, in its bottom-right corner
  (`config/noctalia/config.toml`, the `[lockscreen]` / `[lockscreen_widgets]` sections).
- **Idea:** a per-monitor option to show the wallpaper (and widgets) with no login box at all.
- **Done when:** Super+L shows the clock and the password field on DP-3 only, and just the wallpaper on DP-1. This one is
  generic enough to offer upstream.

## 4. Lock screen layout: settings.toml overrides config.toml

- **Today:** Noctalia keeps a copy of the `[lockscreen]` section in `~/.local/state/noctalia/settings.toml`, which wins
  over `config.toml`. After changing the layout in the repo you have to delete it there by hand (the comment above
  `[lockscreen]` in `config.toml` says so).
- **Idea:** find out why that copy is written (the lock-screen widget editor? a migration?) and stop it, or have
  settings.toml keep only the keys someone actually changed, so config.toml edits take effect.
- **Done when:** editing a lock-screen position in `config.toml` shows up on the next lock with no hand cleanup, and
  the Settings window still works.

## 5. Video and Workshop tiles in the wallpaper picker

- **Today:** the picker's Videos/ and Workshop/ folders are links to stills in `~/.cache/wallfx/` (built by
  `config/hypr/scripts/wallsync`, which also records what each still stands for in the library's `.index.json`). They
  look like plain pictures, and **Open containing folder** on one opens the library folder, not `~/videowalls` or the
  Workshop item.
- **Idea:** a small, generic hook, e.g. an environment variable naming a command that maps a wallpaper path to
  "badge" and "reveal" info, or reading a sidecar file. Use it to put a video/scene badge on those tiles and make Open
  containing folder go to the real file. `wallsync` gains the yoake side (it already has the index).
- **Done when:** Videos/ and Workshop/ tiles show a badge, and Open containing folder on a video opens `~/videowalls`
  with that file.

## After each

`tools/shell-build`, restart the shell (the command in `CLAUDE.md`; not while I'm typing), check it by hand,
`tests/run.sh`, then a PR, merged right away. Don't drive panels with simulated keys while I might be typing: they
take the keyboard.
