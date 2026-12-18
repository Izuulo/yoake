# plugins-host

yoake's small, separate Quickshell config that runs two Omarchy shell plugins without Omarchy, next to Noctalia
(which doesn't run QML). Taken from [batou-shell](https://github.com/garpu-ng/batou-shell)'s `omarchy-plugins-shell`.
Design: `docs/specs/2026-12-17-expose-switch-magic-design.md`.

| Plugin | Keys | Author | Upstream | Pin | Licence |
|---|---|---|---|---|---|
| `expose.window-overview` (Exposé) | Super+Tab, top-left hot corner | Kristoffer Risanger | <https://github.com/kristofferr/omarchy-expose> | `ca5aeff` | MIT |
| `renanmt.switch-magic` (Switch Magic) | Alt+Tab, Alt+Shift+Tab, Alt+Super+Tab | Renan Tonheiro | <https://github.com/renanmt/switch-magic> | `936b6a3` | MIT |

Exposé: every window as a live preview; type to search, Space = Quick Look (Shift+Space in slow motion), Tab = all
windows / this workspace, 1-9 = a workspace, drag a window onto a workspace to move it. Switch Magic: hold Alt, Tab
through the cards, release to switch; F2 = its settings.

## Install / update

```sh
tools/plugins-host-install            # clone both plugins at the pins into omarchy/plugins/ (git-ignored), patch, build the shim
tools/plugins-host-install --update   # after changing a pin in that script (and in the table above)
config/hypr/scripts/plugins-host restart
```

## Files

- `shell.qml`: the host. Loads `$OMARCHY_CONFIG_DIR/plugins/{expose.window-overview,renanmt.switch-magic}` and injects
  the `shell` object (hide/updateEntryInline shim, writes back to `$OMARCHY_CONFIG_DIR/shell.json`) and `manifest`.
- `Commons/`, `Ui/`: copied from [Omarchy](https://github.com/basecamp/omarchy) 4.6.1 (MIT, `LICENSE.omarchy`), as
  batou-shell ships them. yoake's change: `Commons/Color.qml` reads Noctalia's wallpaper scheme from
  `~/.local/state/yoake/skwd-colors.json` (watched: a wallpaper change recolours both plugins live).
- `theme/shell.toml`: surface roles, named by role (`accent`, `background`, `foreground`) so they follow the palette.
- `omarchy/shell.json`: the plugins' settings (committed). Their settings panels write here
  (`plugins-host ipc call expose settings`, `plugins-host ipc call switch-magic settings`, or F2 in Switch Magic).
- `patch-plugins.py`: idempotent; (1) qualifies `Color.` as `Commons.Color.` (Qt 6.12 shadows it); (2) points the
  plugins' hard-coded `~/.config/omarchy` at `$OMARCHY_CONFIG_DIR` and Exposé's wallpaper at `$EXPOSE_BACKGROUND`.
  `--check` changes nothing. Exits 1 and names the snippet if upstream changed it.
- `gbm-shim/shim.c`: forces implicit-modifier GBM buffers, without which Quickshell's dmabuf screencopy fails on NVIDIA
  (previews turn into icons). Built to `~/.cache/yoake/qs-gbm-shim.so`.

## Running

`config/hypr/scripts/plugins-host` (started by `desk/execs.lua`) sets `OMARCHY_CONFIG_DIR` to `omarchy/` here (never
`~/.config/omarchy`, which batou-shell's hyprswap profile owns), keeps `$XDG_RUNTIME_DIR/yoake/expose-background`
linked to Noctalia's DP-3 wallpaper, preloads the shim, and exits with Noctalia (a hyprswap switch).

- `plugins-host ipc call expose toggle|open|close|settings`, `plugins-host ipc call -- switch-magic show all|monitor|spaces`
- `plugins-host log`, `plugins-host restart`
- Switch Magic binds its keys at runtime and restores yoake's own Alt+Tab (Noctalia's window switcher) when the host
  stops, so don't bind its chords in `binds.lua`. Ctrl+Alt+Tab stays yoake's "next tab in the group".

## Not available without Omarchy

Exposé's Desktop/Show Desktop, the Notifications/Apps/Screensaver/Lock corner actions and its toasts call Omarchy
commands. All windows / App windows / Command corners work.
