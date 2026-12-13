# wallfx's outline transition as a setting in Noctalia

Status: **built 2026-12-13** (default off). Noctalia-picker changes are caught by wallsync's 0.5 s poll; in the live test wallfx was running the outline by the second frame, with no visible Noctalia transition at the screen edges, so no fallback and no fade/duration change were needed. wallfx's side: Izuulo/tsukiyo `wallfx/noctalia-outline`. Builds on `2026-12-13-wallpaper-sync-design.md`.

## What I want

A switch in Noctalia's Settings window: **"Outline transition (wallfx)"**. Off = Noctalia's own transitions, as
today. On = wallpaper changes play tsukiyo's wallfx outline (a line traces the subject, fills, the new picture grows
out) instead. Never both on one change.

## How it fits together

### The switch: a small local Noctalia plugin, `yoake/wallfx`

Noctalia's Settings window only shows extra options for plugins, so the switch is a plugin's setting:

- `config/noctalia/plugins/wallfx/plugin.toml`: one bool setting, `outline` (default **off**), label and description
  in `translations/en.json`. Shown under Settings → Plugins → yoake wallfx (`noctalia msg settings-open-plugin`).
- One tiny `service` entry (Luau) that does nothing but exist, if a plugin needs an entry to load.
- Installed from this repo as a **path source** (`[plugins] source`, never GitHub), enabled in `config.toml`.
  `noctalia plugins lint` joins `tests/run.sh`.
- The setting itself lives in `settings.toml` like every Settings-window value. wallsync already watches that file.

### Playing the outline: wallsync + wallfx

wallfx's QML already draws on the Bottom layer, above Noctalia's wallpaper, and fades away once the new picture is up
underneath. Today its `noctalia` target skips the outline and just calls `noctalia msg wallpaper-set`.

New, in tsukiyo's `wallfx` (only when it is asked to, so tsukiyo and the switch-off case don't change):

1. `wallfx apply` with `_outline: true` on the `noctalia` target builds the maps as for Caelestia/skwd and plays the
   outline over the **old** picture.
2. When the outline has covered the screen, the QML's swap calls `noctalia msg wallpaper-set [output] NEW` (a new
   `noctalia` branch next to awww and caelestia), then **holds** for Noctalia's `transition_duration` so Noctalia's own
   transition runs unseen underneath, then fades out as it does today.

In yoake's wallsync:

- **skwd picker (Super+Alt+X) and `wallfx apply`**: when the switch is on, pass `_outline: true`. This path is clean:
  wallfx starts before Noctalia changes anything.
- **Noctalia's own picker (Alt+X), next/random**: Noctalia starts its transition first. wallsync sees the change
  (Noctalia's `wallpaper_changed` hook, instant, instead of the 0.5 s poll), puts the **old** picture back on screen
  through wallfx right away and plays the outline from there. **Risk:** wallfx needs a moment to build its maps
  (CUDA), so the first fraction of a second of Noctalia's transition may show before the outline covers it. Mitigation
  while the switch is on: Noctalia's transition set to plain `fade` with a long duration, so that flash is just a slight
  fade. If that still looks wrong, the outline only plays for changes from my picker.

## Not touched

- tsukiyo's own wallfx behaviour (Caelestia/awww targets), its picker, and its config.
- Videos and Workshop scenes keep today's behaviour (outline then hand over to skwd-daemon, as tsukiyo does), only when
  the switch is on.

## Checks

`tests/run.sh` (plugin lint included). Live: switch off → Noctalia transition only. Switch on → outline from the skwd
picker, from Noctalia's picker, and `wallpaper-random`; screen recordings/screenshots mid-transition. tsukiyo: switch
desktops and check wallfx still plays there unchanged (kigae safe check first).

## Questions

1. Default off, as above?
2. If Noctalia's own picker can't get a clean outline (the flash), is "outline only for changes from the skwd picker"
   fine?
