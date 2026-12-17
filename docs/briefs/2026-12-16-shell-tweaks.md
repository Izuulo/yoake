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

## Outcome (2026-12-16)

- **3. Lock screen: no login box on DP-1** — no shell change needed. Noctalia already has it: each output's login box
  is a widget with `enabled`, and a disabled one leaves just the wallpaper and widgets (`LockSurface::isLoginBoxEnabled`).
  `config.toml` sets `enabled = false` on DP-1's (PR #42).
- **4. settings.toml overriding config.toml** — the copy came from `LockscreenWidgetsController`: it saved the whole
  layout whenever it rescaled positions for an output's size. DP-1 is rotated, and until its xdg-output size arrives
  Noctalia sees the unrotated 2560×1440, so every start rescaled and saved. Fixed in the shell: derived positions are
  never written back, only editor changes are (PR #41, `shell/YOAKE.md`).
- **5. Video and Workshop tiles** — `NOCTALIA_WALLPAPER_INFO_COMMAND` (shell) + `wallsync info` (PR #43).
- **1. Bar blur without yoake/glass — skipped: Hyprland is the limit.** Hyprland blurs each surface on its own from
  what is already drawn, so any glass surface drawn after the bar blurs the bar's tint (the band), and any bar drawn
  after a panel blurs the panel's tint (the same band on the bar's side). The only cure is the order yoake/glass sets
  up: one untinted blur first, then every tint. A client can't choose that order: layer-shell has four layers and no
  stacking inside one, so it takes Hyprland `order` rules whatever draws the blur. A native version would be the glass
  layer moved into `bar.cpp` (a second surface per bar that follows its geometry, layer and auto-hide), still needing
  the same rules: a large change to upstream's busiest file, re-merged every few days, for what ~140 lines of Luau do
  now. Its one real gain would be the bar's exact shape (shape.luau re-derives it from the settings) and following the
  bar's layer on its own (one less IPC in item 2). Worth it only if the shape starts to drift.
  The shadow cut-out has the same problem: Spotlight's layer covers the whole screen (its dim), so "cut the shadow
  under any surface that meets the bar" would mean no shadow while it's open; the bar's shadow stays off.
- **2. Bar and Spotlight over a fullscreen window — skipped: Hyprland is the limit.** The Lua does three things: lets
  new top layers over a fullscreen window, lifts the bar (Noctalia's own `bar-layer-set`) and the glass layer, and
  puts them back. Putting them back is the hard part: Hyprland re-decides "over the fullscreen window or not" on every
  layer change from `layers:allow_new_top_layers_over_existing_fullscreen`, so the trip home has to run with that
  setting off, and only the compositor's config can flip it. Noctalia's `layer = "auto"` (Top, Overlay while an
  attached panel is open) is the shell's version of the lift, but it can't do the put-back either, and Spotlight
  isn't an attached panel. The shell side is already as small as it gets (two IPC calls).
- **Follow-up (2026-12-17):** the glass now takes the bar's shape from the shell instead of re-deriving it:
  `noctalia.ext.barGeometry` / `ext.watchBar` (`shell/YOAKE.md`) report each bar as drawn, and yoake/glass follows it
  (and hides with it). The derivation in `glass/shape.luau` stays as the stock-Noctalia fallback.
