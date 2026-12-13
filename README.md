# noctalia-desk

A [kigae](https://github.com/Izuulo/kigae) profile: Hyprland (0.57, Lua config) with the
[Noctalia](https://noctalia.dev) shell (package `noctalia` 5.7) instead of Caelestia, with the same look, monitors
and keys as tsukiyo.

| Path | Linked from |
|---|---|
| `~/.config/noctalia` | `config/noctalia` (Noctalia's hand-written `config.toml`) |
| `~/.config/hypr` | `config/hypr` (a self-contained Hyprland config; linked last) |

Noctalia's own runtime state (`~/.local/state/noctalia`: what its Settings window changes, the storage key) and
cache (`~/.cache/noctalia`) are not part of the profile: only Noctalia uses them, they are written while it runs,
and keeping them between switches is what you want.

## Add it

```sh
kigae add ~/noctalia-desk --as noctalia   # without --as the profile is named after the folder (noctalia-desk)
kigae check noctalia                      # noctalia installed, Hyprland config loads, config.toml validates
kigae plan noctalia                       # what a switch would do
tests/kigae-safe.sh --nested              # (in kigae's checkout) everything, sandboxed, before a real switch
kigae switch noctalia                     # and back: kigae switch tsukiyo, or Super+Ctrl+Alt+T
```

## What it does differently from tsukiyo

- **Shell:** `noctalia` is started by Hyprland (`config/hypr/desk/execs.lua`). It is the bar, launcher,
  notifications, OSD, clipboard history, lock screen and wallpaper. Nothing of Caelestia or Quickshell runs.
- **Keys:** tsukiyo's (`hypr/shared/binds-shared.lua` and the Caelestia keys it kept), with Caelestia's actions
  replaced by `noctalia msg ...`: tap Super / Super+Space launcher, Super+V clipboard, Super+. emoji, Super+Alt+N
  control centre, Super+Alt+, settings, Alt+X wallpaper, Super+L lock, Super+Shift+L lock and sleep,
  Ctrl+Alt+Delete session menu, Alt+Tab window switcher, Print / Super+Shift+S / Alt+Print / Super+Shift+A
  screenshots, volume/brightness keys with Noctalia's OSD, Ctrl+Super+Alt+R restarts Noctalia,
  Ctrl+Shift+Alt+Delete leaves Hyprland if the shell is gone. Linked workspaces (Super+K) as on tsukiyo.
- **Colours:** fixed (tsukiyo's monochrome scheme). Noctalia's theme templates are off, so it writes no
  GTK/Qt/kdeglobals/terminal/Hyprland colour files.
- **Leaves the rest of the system alone** (`config/noctalia/config.toml`): no GNOME colour-scheme sync, no theme
  templates, no plugin auto-updates, no setup wizard, its own polkit agent off (KDE's runs, as on tsukiyo), and its
  encrypted storage keeps its key in `~/.local/state/noctalia/storage.key` (created on first start) instead of the
  Secret Service, so saved logins stay on KWallet and Noctalia never touches it.

Check Noctalia's config by hand with `noctalia config validate ~/.config/noctalia/config.toml`.
