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

## How it looks (redone 2026-12-17: tsukiyo's Super+Tab)

The first build (a full-height sheet the bar's width, the windows inside it) looked like a blurred block dropped over
the screen. Finn wanted tsukiyo's Caelestia Super+Tab (`~/tsukiyo/shell/modules/pages/`) with Noctalia's bar in place
of Caelestia's frame, so it is now that:

- **Backdrop:** the monitor's own Noctalia wallpaper, sharp, under a black scrim at 0.35 (Caelestia's), fading in
  quickly as the windows start to move, so it hides the real windows.
- **Drawer:** the five desktop cards (live minis on the wallpaper, 120 px tall at the screen's aspect, less on the
  portrait DP-1 so they fit), padded, centred under the bar. It slides down out of the bar's bottom edge (clipped
  there) as Caelestia's drawers do, with concave flares into the bar and rounded bottom corners (18).
- **One glass with the bar:** the layer is at Hyprland order 3, under yoake/glass (2), so the bar's glass blurs this
  backdrop. The drawer frosts the same picture in QML: blurred wallpaper, the scrim, Hyprland's default blur contrast
  (0.8916) and brightness (0.8172), then the bar's surface colour at the bar's opacity. Measured at the join: 60 → 60
  (DP-3), 61 → 61 (DP-1).
- **Windows:** at most 75% of their real size, in a grid below the drawer; a thin outline, a primary ring when hovered
  or held, the title in a pill on hover. Current desktop card: a 3 px primary ring.

## Motion

Caelestia's expressive default spatial curve (bezier 0.38, 1.21, 0.22, 1: a slight overshoot), 500 ms, both ways, for
the drawer and the windows together; scaled by `shell.animation.speed`, instant with `shell.animation.enabled = false`.
The windows' copies fade in over the first 40% (p × 2.5), the backdrop over the first third. The rest (shared captures,
sticky frames, pendingSwap / reorderHold, global drag coordinates, desktop slide) is unchanged.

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
