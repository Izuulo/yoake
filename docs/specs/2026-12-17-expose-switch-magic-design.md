# Exposé and Switch Magic in yoake

Status: **built 2026-12-17** (branch `expose-switch-magic`), **replaced by Mission Control the same day**
(`2026-12-17-mission-control-design.md`): Exposé and Switch Magic and their plugin host are removed.

## What I asked for

batou-shell (`~/Downloads/batou-shell`, a hyprswap profile I tried tonight) does window switching better than yoake
because it uses outside software instead of writing its own. I want yoake to have its Exposé on Super+Tab, its Switch
Magic switchers, and Quick Look previews. Our own Mission Control (yomichi's `qs -c overview`) was never part of
Noctalia/yoake, and isn't brought over. tsukiyo keeps it as it is.

## How batou does it

- **Exposé** ([kristofferr/omarchy-expose](https://github.com/kristofferr/omarchy-expose), MIT) and **Switch Magic**
  ([renanmt/switch-magic](https://github.com/renanmt/switch-magic), MIT) are Omarchy shell plugins (Quickshell QML).
- batou runs them without Omarchy in a small, separate Quickshell config, `omarchy-plugins-shell`. It has a 150-line
  `shell.qml` host that injects the `shell` and `manifest` objects Omarchy would give them, plus Omarchy's `Commons/`
  and `Ui/` (MIT), copied in.
- An install script clones both plugins at pinned commits. `patch-plugins.py` then fixes them up (the Qt 6.12 `Color`
  shadowing, and the look) with exact-snippet patches, and it fails loudly when upstream changes a snippet.
- Settings live in `~/.config/omarchy/shell.json` (shipped in the repo). Switch Magic binds its own keys at runtime.
- Upstream maintains the features (live previews, search, Quick Look, workspace strip, hot corners, grid/fan/carousel
  views). batou only themes them.

## Design

### Where it lives

- `config/plugins-host/`: the host, taken from batou (`shell.qml`, `Commons/`, `Ui/`, `LICENSE.omarchy`, `theme/`,
  `patch-plugins.py`, `README.md`) and adapted as described below.
- `config/plugins-host/omarchy/shell.json`: the plugins' settings (committed; their settings panels write here, so a
  change lands in git).
- `config/plugins-host/omarchy/plugins/<id>`: the plugin checkouts. These are git-ignored and fetched by
  `tools/plugins-host-install`, which clones at the pinned commits, applies the patches and builds the GBM shim.
  Safe to re-run.
- **Not** `~/.config/omarchy`. batou's profile owns that path under hyprswap. The patch script rewrites the plugins'
  hard-coded `~/.config/omarchy` paths to `$OMARCHY_CONFIG_DIR`, which the launcher sets to the folder above.
  `~/.config/hypr` already links into this repo, so the launcher finds it through `~/.config/hypr/../plugins-host`.
  No new profile path, and nothing for hyprswap to track.

### Colours follow the wallpaper

- batou hard-codes its palette. yoake's `Commons/Color.qml` reads `~/.local/state/yoake/skwd-colors.json` instead.
  Noctalia's template rewrites that file on every wallpaper change, and the host watches it.
- Role mapping: `background` = surface, `foreground` = on_surface, `accent` = primary, `muted` = on_surface_variant,
  `urgent` = error, `warning` = tertiary.
- `theme/shell.toml` names roles (`accent`, `background`, `foreground`) instead of hex values, so every surface
  recolours live.
- Font: JetBrainsMono Nerd Font (Noctalia's). Corner radius comes from Hyprland's `rounding`, read live by Omarchy's
  `Style`.
- **Exposé's wallpaper backdrop:** the launcher keeps `$XDG_RUNTIME_DIR/yoake/expose-background` linked to the main
  monitor's (DP-3) picture from Noctalia's `settings.toml` (inotifywait on its folder). The patch points
  `WallpaperSource.backgroundLink` there.

### Keys

| Keys | What |
|---|---|
| Super+Tab | Exposé (Hyprland event `expose.window-overview:toggle`) |
| Alt+Tab | Switch Magic: every workspace (grid) |
| Alt+Shift+Tab | Switch Magic: this monitor (fan) |
| Alt+Super+Tab | Switch Magic: workspaces |
| Ctrl+Alt+Tab | unchanged: next tab in a window group (Switch Magic's "current workspace" view gets no key) |

- Switch Magic registers its keys itself (`hyprctl eval`) and re-registers them after a reload (see the fallback below).
- Exposé's top-left hot corner opens "All windows". No trackpad gestures (there is no trackpad).

### Running it

- `config/hypr/scripts/plugins-host` starts it from `desk/execs.lua` at Hyprland start. It runs
  `qs -n -p <host>` with `OMARCHY_CONFIG_DIR` set, `QT_QPA_PLATFORMTHEME`/`QT_STYLE_OVERRIDE` unset (as batou does), and
  `LD_PRELOAD` set to the GBM shim. On NVIDIA, Quickshell's dmabuf screencopy fails without the shim, and previews fall
  back to icons. The shim's source is copied from yomichi's overview into `config/plugins-host/gbm-shim/shim.c` and
  built to `~/.cache/yoake/qs-gbm-shim.so`. If gcc fails, the launcher falls back to `QS_DISABLE_DMABUF=1` (slower).
- When the plugins aren't installed, it logs that and exits. Super+Tab then does nothing, and Alt+Tab keeps Noctalia's
  switcher (see the fallback below).
- It also keeps the wallpaper link up to date, and exits when Noctalia stops being this session's shell (as wallsync
  does), so it never leaks into tsukiyo after a hyprswap switch.
- **Fallback:** yoake keeps its `ALT + TAB → noctalia msg window-switcher` bind. Switch Magic leases the chord at runtime
  (its `runtime/bindings.lua` saves the bind and puts it back when the host stops), so Noctalia's switcher returns by
  itself whenever the host isn't running.

### Not carried over

- Exposé's "Desktop"/Show Desktop, its Lock/Screensaver/Apps corners and toasts (they call Omarchy commands), and its
  update notice. The patch turns that notice off.

### Other things batou does that yoake doesn't (not in this change)

- A live-tray special workspace for always-running apps. Power menu "Reboot to Windows / UEFI". Clipboard history with
  images: check whether Noctalia's panel already covers it. I'll ask before building any of these.

### Look

batou's look patches (4 px corners, flat selection washes) are left out. yoake uses the plugins' own rounded look, its
custom Switch Magic views get radius 14, a 1 px hairline and a soft shadow (≤ 0.3, the plugin's limit), and a lighter
dim (0.45).

## How it's checked

- `tests/plugins_host_test.sh` (run by `tests/run.sh`):
  - The pinned commits in `tools/plugins-host-install` and the README match.
  - `patch-plugins.py --check` passes on a fresh checkout in a temp folder (skipped offline).
  - `shell.json` is valid JSON with all four Switch Magic keys as designed.
  - No hard-coded `/.config/omarchy` path is left in patched plugins.
- Live: the host starts with no QML errors in `qs log`. Then grim screenshots of Exposé and of Switch Magic on DP-3,
  opened over IPC, never while I'm typing. Then a wallpaper change, and check the colours follow.
