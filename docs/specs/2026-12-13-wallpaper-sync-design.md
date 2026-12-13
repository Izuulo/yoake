# Wallpaper sync: my skwd picker and Noctalia's own wallpaper, one state

Status: **built 2026-12-13** (brief item 1). Decisions, which override the design below where they differ:

- **Alt+X = Noctalia's picker**, and it shows everything: `[wallpaper] directory` is yoake's library
  (`~/.local/share/yoake/wallpapers`, built by `config/hypr/scripts/wallsync`): `Pictures/` links to
  `~/Pictures/Wallpapers` (Wallhaven downloads), and `Videos/` and `Workshop/` have a still for every video wallpaper and
  playable Workshop subscription (scenes and videos; web items and presets are left out). Picking a still starts that
  video or scene. **Super+Alt+X = skwd's full picker** (`skwd wall toggle`).
- **Noctalia's transitions only.** wallfx's `noctalia` target hands over without the outline.
- **wallfx changes are a tsukiyo PR** (branch `wallfx/noctalia-target`). wallsync needs it, and stops with a message
  when the picker's wallfx has no `noctalia` target.
- **skwd-daemon's restore stays on** (tsukiyo uses it). wallsync corrects it 4 s and 12 s after every daemon
  (re)connect instead: what wallfx recorded comes back, anything else drawing over Noctalia is stopped.
- **Known limit:** a scene is one process for all its screens, and skwd-daemon always restarts it on every screen it
  had. So a picture on one screen stops the scene on both, and the other screen keeps the scene's still as a picture.

## The problem today

On yoake, two programs draw wallpapers and neither knows about the other:

| | Noctalia | skwd (my picker, `~/tsukiyo/wallpaper`) |
|---|---|---|
| Draws | pictures, on the `noctalia-wallpaper` layer (Background) | pictures through **awww**, videos through `skwd-paper`, Wallpaper Engine scenes through `linux-wallpaperengine` (all Bottom, above Noctalia) |
| Remembers | `~/.local/state/noctalia/settings.toml` (`[wallpaper.monitors.<output>] path`) | skwd-daemon's own state; on start it **restores** the last thing applied |
| Changed by | its picker panel (Alt+X now), `noctalia msg wallpaper-set/next/random` | `skwd wall toggle` views, wallfx (`wallfx apply`), DaemonClient `wall.apply` |

What goes wrong:

- **At login**, skwd-daemon restores the last scene. `linux-wallpaperengine` then sits on Bottom over Noctalia's picture
  on both screens (seen 2026-12-13), and Noctalia's picker seems to do nothing.
- **Picking a picture in skwd**: wallfx's target is "skwd" (no Caelestia running), so it starts `awww-daemon` and
  draws the picture there, on top of Noctalia. Noctalia still thinks its old picture is up, and its colours and
  lock screen follow the wrong picture.
- **Picking in Noctalia while a video or scene plays**: the player keeps covering the new picture.

## Goal

One wallpaper state, whichever side changes it:

1. **Noctalia always draws pictures.** On yoake, skwd never starts awww.
2. **skwd plays videos and scenes**, over Noctalia. While one plays, Noctalia shows its still (first frame / Workshop
   preview), so Noctalia's colours, lock screen and greeter sync follow it, as tsukiyo does with Caelestia.
3. **A picture from either side stops the players.** A video/scene from skwd replaces the picture.
4. **Login brings back whatever was last chosen**, from either side, with nothing covering it by mistake.
5. **tsukiyo doesn't change.** Under Caelestia everything behaves exactly as now.

## Design

### A. wallfx gets a third target: `noctalia` (change in tsukiyo, `wallpaper/wallfx/wallfx`)

wallfx already picks who shows the wallpaper: `target()` returns `caelestia` (a running `qs -c caelestia`) or `skwd`.
Add `noctalia`: `WALLFX_TARGET=noctalia`, or a running `noctalia` process of this session (same
`XDG_RUNTIME_DIR` check Caelestia's `stopVideo` uses). Caelestia stays first, so tsukiyo is unaffected.

Under `noctalia`:

- **Picture:** play the outline transition on wallfx's own layer (as today), then
  `noctalia msg wallpaper-set <output> <path>` for each chosen output (or without an output for all). Stop this
  session's video/scene players, and clear the video flag (C). Never start awww.
- **Video / scene:** the outline plays on the still, then `wallpaper-set` the still (so Noctalia's colours follow),
  then `wall.apply` the video/scene through skwd-daemon (it plays on Bottom, above Noctalia). Write the video flag.
- **Transitions, never both:** when wallfx plays its outline, it keeps its last frame up for Noctalia's
  `transition_duration` (read via `noctalia msg config-get wallpaper.transition_duration`), so Noctalia's own
  transition happens unseen underneath, then wallfx fades out. With wallfx off, Noctalia's transition is the only one.
- The picker's `DaemonClient.qml` (non-wallfx path) gets the same branch: picture → `noctalia msg wallpaper-set`
  instead of `wall.apply` static. Its `_tellCaelestiaThen` gets a Noctalia twin.

### B. skwd-daemon must not restore on its own (yoake only)

Its restore is what covers Noctalia at login. **To find out in the plan:** whether skwd-daemon can skip restore
(config key, `wall.restore` only on request, or a state key), or whether yoake has to undo it right after start.
Either way, only for the yoake session. tsukiyo keeps the daemon's restore, which Caelestia's WallVideoSync relies on.

### C. `yoake-wallsync` (new, in this repo: `bin/yoake-wallsync`, started from `desk/execs.lua`)

A small watcher, the yoake version of Caelestia's WallVideoSync:

- **Flag:** `~/.local/state/yoake/wallpaper-video`: `{type: "video", path, outputs}` or
  `{type: "we", we_id, screens}` while skwd plays something, empty otherwise. wallfx (A) writes it.
- **Start of session:** flag set → re-apply that video/scene through skwd-daemon (Noctalia already shows its still).
  Flag empty → make sure nothing covers Noctalia (stop this session's `skwd-paper` / `linux-wallpaperengine`, stop
  awww-daemon if it runs).
- **Noctalia changed on its own** (its panel, `wallpaper-next/random`): watch `settings.toml` (inotify). When an
  output's path changes to something that isn't the flag's still → stop the players on that output and clear the flag
  for it. Polling `noctalia msg wallpaper-get` every few seconds is the fallback if inotify proves flaky.
- **A player dies** (crash on load): Noctalia's still is already underneath, so nothing to draw. Keep the flag, so the
  next login tries again (same as tsukiyo).

### D. Same folder, same keys

- `config.toml`: `[wallpaper] directory = "~/Pictures/Wallpapers"`, so both pickers show the same pictures. Videos
  (`~/videowalls`) and scenes stay skwd-only, since Noctalia can't play them.
- Keys (proposal, see questions): **Alt+X** → skwd's views (`skwd wall toggle`: pictures, videos, scenes, Wallhaven,
  Workshop, tags, favourites). **Super+Alt+X** → Noctalia's own picker panel. Noctalia's `wallpaper-next/random`
  stay usable from the panel.
- skwd's picker shows the current wallpaper as selected: on open, `noctalia msg wallpaper-get <output>` (or the
  flag while a video plays).

## Out of scope here

- Colours from the wallpaper (brief item 5). Noctalia stays monochrome; this only makes sure it *knows* the right
  picture once that's turned on.
- skwd's own matugen integrations (kitty/ghostty/qt6ct/spicetify theme files): skwd writes them on apply on both
  desktops already; that's item 5's problem.
- The Caelestia strip (Alt+X on tsukiyo) has no yoake equivalent; skwd's views replace it.

## Testing

- wallfx: unit tests for `target()` (caelestia beats noctalia beats skwd; another session's noctalia doesn't count),
  and a dry-run mode printing the commands it would run per kind (picture / video / scene) and target.
- yoake-wallsync: run against a temp `settings.toml` and a fake flag. Picture change → "stop players" called; still
  change during a video → nothing.
- Live, on yoake: picture from skwd → Noctalia shows it, no awww/player running. Video from skwd → plays, Noctalia
  holds its first frame. Picture from Noctalia's panel → video stops. Log out and in with each of the three → same
  wallpaper comes back.
- tsukiyo: switch back, apply one of each kind from the Caelestia strip and the views. Must behave as before, and
  kigae's safe check must say "unchanged".

## Questions for me

1. Alt+X: skwd's full-screen views (as proposed), or Noctalia's panel? Which view should it open in?
2. When both could play: wallfx's outline transition, or Noctalia's built-in ones (fade, wipe, disc, …)? The design
   above plays wallfx and hides Noctalia's. The other way round is simpler: wallfx off on yoake.
3. Changes to `wallfx` and `DaemonClient.qml` land in tsukiyo (that's where the picker lives). OK to do them there
   as a tsukiyo PR, or should the picker move to its own repo first (skwd-wall-minimal)?
