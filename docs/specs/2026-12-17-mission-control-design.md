# Mission Control in yoake, grown out of the bar

Status: **approved and built 2026-12-17** (branch `mission-control`). Brief: `docs/briefs/2026-12-17-mission-control-from-bar.md`.

## Decisions already made (asked 2026-12-17)

- Exposé goes, and so does **Switch Magic**: the whole plugin host (`config/plugins-host`, `scripts/plugins-host`,
  `tools/plugins-host-install`, its test) is removed. Alt+Tab goes back to `noctalia msg window-switcher`.
- Mission Control gets a **top-left hot corner**.
- It opens on **every monitor** at once, as yomichi's did, so window drags still cross monitors.
- **Five fixed desktops per monitor.** There is no add (+) or close (×). Reordering by drag stays.

## Architecture: (a), Quickshell drawn as part of the bar

- **Option (a)** is to keep it in Quickshell. The live previews need screencopy, which Noctalia's Luau can't do. All of
  the drag logic is QML already. Option (b) means two processes animating in step, which isn't worth it while (a) can
  match the glass (see "Glass"). Option (c) is weeks of C++.
- **Source:** `config/mission-control/`, copied from `~/yomichi/shell/overview/` (yomichi and tsukiyo are left
  untouched). It keeps `shell.qml`, `OverviewWindow.qml`, `Spread.qml`, `WindowThumb.qml`, `DesktopCard.qml`, and
  `gbm-shim/shim.c`, moved from `config/plugins-host/gbm-shim/` so there's only one copy.
  - **Dropped:** `LinkBar.qml`, because Noctalia's bar shows each monitor's workspaces on DP-1 too.
  - **Dropped:** `EdgeBounce.qml`, because nothing in yoake calls it.
- **Launcher:** `config/hypr/scripts/mission-control`, started from `desk/execs.lua` (replacing the plugins-host
  line). It does the following:
  - builds the shim into `~/.cache/yoake/qs-gbm-shim.so` when it's missing or stale (`QS_DISABLE_DMABUF=1` if `gcc`
    fails);
  - runs `env -u QT_QPA_PLATFORMTHEME -u QT_STYLE_OVERRIDE LD_PRELOAD=… qs -n -p config/mission-control`;
  - exits with Noctalia (15 s grace), like wallsync;
  - takes subcommands `ipc …`, `log`, `restart`, `toggle`.
- **Keys:**
  - Super+Tab is `hl.dsp.global("yoake:mission-control")`, a GlobalShortcut with appid `yoake`, so the name can't
    clash with tsukiyo's `quickshell:overview`.
  - IPC target `mission-control` (`toggle`/`open`/`close`/`refresh`).
  - The bound processes are found through `/proc/*/cmdline`, never `pkill -f`.
- **Hot corner:** a 1×1 px Overlay layer at the top-left of each monitor whose top-left is a real corner of the layout
  (both are here: DP-1 sits above DP-3's top edge). It opens Mission Control after the pointer stays there 120 ms, and
  does nothing over a fullscreen window.

## Workspace model (`desk/workspaces.lua`)

- **Fixed `LINK = 5`.** Only the reorder half of yomichi's functions is ported, as globals for `hyprctl repl`:
  - `spaces_swap(a, b, mon)`;
  - `spaces_move(from, to, mon)`.

  While the two monitors are linked these act on both of them; while unlinked, only on `mon`. There is no
  `spaces_add`/`remove`/`count`, and no `~/.cache/hypr-spaces`.
- **Unlinked flag:** yoake's `~/.cache/tsukiyo-workspaces-unlinked`. `toggle_link` pokes
  `scripts/mission-control ipc call mission-control refresh`.
- **Main/side monitors:** come from `TSUKIYO_MAIN`/`TSUKIYO_SIDE`, as now. Mission Control still reads offsets from
  `hyprctl workspacerules -j`, as before (DP-3 gives 1–5, DP-1 gives 6–10).
- **Tests:** `tests/workspaces_test.lua` runs `workspaces.lua` under a stub `hl` (fake monitors, workspaces and
  windows). It checks that swap and move round-trip (a move followed by the reverse move restores every window),
  linked versus unlinked scope, and that windows on other monitors are left alone. A launcher test covers `bash -n`,
  the `env -u` order, `qs -n -p`, and the usage text.

## How it looks


```
 ┌╮ 1 2 3 4 5            20:51            ◔◔ … ⏻ ╭┐   ← the bar (unchanged, not dimmed)
 │                                            │   ← the bar's sides carry straight down
 │   [ 1 ][ 2 ][ 3 ][ 4 ][ 5 ]                │      desktop cards (live minis), centred
 │                                            │
 │     ┌──────────┐   ┌──────────┐            │
 │     │  window  │   │  window  │            │      the spread: live previews
 │     └──────────┘   └──────────┘            │
 │       title           title                │
 ╰────────────────────────────────────────────╯   ← rounded bottom corners
```

- **Size:** the sheet has **exactly the bar's width and x**, from the bar's bottom edge down to 24 px above the screen's
  bottom. It's the bar growing taller, not a card hung under it.
  - The bar's straight sides continue down, so there is no join to flare. The bar's own top flares into the screen edge
    stay, and the sheet's bottom corners take the 18 px Spotlight radius.
  - On DP-3 that is x 89–2471, y 34–1416. On DP-1 (portrait) it is x 89–1351, y 34–2536.
  - The thin strips beside and below the sheet get no dim; I'll decide that after the screenshots.
  - Alternative, if you'd rather: a narrower card with concave flares at the join, as Spotlight has. I'd only do this if
    the full-width sheet feels too heavy.
- **Geometry from the bar, not constants.** The daemon reads it itself:
  - `hyprctl layers -j` gives the `noctalia-bar-default` layer's x, width and height per monitor (the bar has no
    shadow, so its surface is its shape);
  - `noctalia msg config-get bar.default.radius` / `background_opacity` give the rest;
  - these are re-read on `configreloaded`, on monitor changes and on every open.
- **Glass:** a Hyprland layer rule gives the Mission Control layer `blur`, `ignore_alpha` and **order 1 on the top
  layer**, as for Spotlight and Noctalia's panels.
  - Its blur therefore sees the bar's area blurred but untinted (yoake/glass at order 2), so there's no dark band along
    the join.
  - The sheet's fill is the palette's `surface` at the bar's `background_opacity` (0.6 now, read live), so the bar and
    the sheet are one tint.
  - The sheet has no outline across the join.
  - Over a fullscreen window the bar is hidden. The layer then goes to Overlay, and the sheet hangs from the screen
    top with rounded top corners too.
- **Calm elements:**
  - No connector names, monitor labels, `+` or `×`, and no near-black text.
  - Desktop cards are live minis on the monitor's own wallpaper (`noctalia msg wallpaper-get <output>`). There is one
    radius for every card and thumb (12). The current desktop gets a 2 px `primary` ring. A drop target grows with a
    `primary` ring, not the old green badge.
  - Window titles are one line in `on_surface`, under each thumb, in fontconfig `monospace` (FiraCode Nerd Font) at
    one size.
- **Colours:** `~/.local/state/yoake/skwd-colors.json` is already hex (`primary`, `surface`, `on_surface`, …) and is
  watched by a FileView. Any value that isn't `#rrggbb` is ignored, falling back to the defaults, so a role name can
  never reach a QML colour (the black-text trap from Exposé).

## Motion

The timings below scale by `shell.animation.speed`. `shell.animation.enabled = false` makes them all instant. Both are
read from `noctalia msg config-get` at start and when `settings.toml` changes.

- **Open (≈ 220 ms):** the sheet's height unfolds from 0 to full (OutCubic), with everything inside clipped to it.
  - The desktop-card row rides the unfolding edge and fades in over the first half.
  - About 60 ms in, the window thumbs fly from their windows' real positions into the spread (OutQuart, as now).
  - Because everything is clipped to the sheet, nothing that differs from the real windows is on screen at p = 0.
    That makes the existing snap rule (no difference between thumb and real window at p = 0) hold by construction.
    The `opacity: min(1, p*2.5)` ramp stays.
- **Close (≈ 170 ms):** the reverse. The thumbs fly back to their windows while the sheet folds up into the bar
  (InOutQuad), uncovering the real windows under its retreating edge.
  - The `closing` timer still holds off data refreshes until the close is done.
  - Opening and closing quickly reverses the animation from wherever it is.
- **Everything else carries over unchanged:**
  - shared captures through ShaderEffectSource;
  - sticky last frame;
  - capture retries;
  - `pendingSwap` / `reorderHold`;
  - global drag coordinates across monitors;
  - the slide between desktops on scroll or ←/→;
  - Esc, Enter, and 1–5.

## Removing Exposé and Switch Magic

- **Remove:**
  - `config/plugins-host/` (gbm-shim moves first);
  - `config/hypr/scripts/plugins-host`;
  - `tools/plugins-host-install`;
  - `tests/plugins_host_test.sh` and its line in `tests/run.sh`;
  - the `.gitignore` entry;
  - the README sections and key table.
- **Restore** `ALT + TAB` to `nmsg("window-switcher")` only (its comment about Switch Magic's lease goes).
- **Mark** `docs/specs/2026-12-17-expose-switch-magic-design.md` as "replaced by Mission Control
  (2026-12-17-mission-control-design.md)".
- **After merge,** delete the git-ignored `config/plugins-host/omarchy/plugins/` checkouts from `~/yoake` and stop the
  running host (by PID from `/proc`). Also remove the stale `expose-system-font` worktree (already merged as #85).

## Testing

- Run the daemon from the worktree (`qs -n -p <worktree>/config/mission-control`) beside the live one.
- Open and close over IPC only.
- Take `grim -o DP-3` / `-o DP-1` shots, plus a grim burst for the open and close frames, then close straight away.
- Check drags with `ydotool` (started for the test, stopped after) on scratch windows on silent workspaces.
- Run `tests/run.sh` before every commit.
