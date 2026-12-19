# yoake's changes to Noctalia Greeter

`greeter/` is upstream [Noctalia Greeter](https://github.com/noctalia-dev/noctalia-greeter) (MIT, see `LICENSE`
here), merged in as a squashed git subtree, plus the small changes listed below. Everything else in this folder is
upstream's and stays as upstream wrote it. It is the login screen after yoake (`config/greeter/greeter-select`); the
packaged `noctalia-greeter` stays installed as its fallback.

- Based on: the version in `meson.build` (`tools/greeter-update --check` compares it with upstream's newest).
- Every change yoake made: `tools/greeter-diff` (`--stat` for the file list).
- Build and install: `tools/greeter-build` (into `/opt/noctalia-greeter-yoake`, with sudo; `--status` tells whether
  the installed build is this checkout's).
- Look at it without logging out: `tools/greeter-preview` (a headless run of a patched copy, screenshotted).
- Update: `tools/greeter-update`, then `tools/greeter-build`, `tools/greeter-preview`, and the checks below.

The same rules as `shell/` (`shell/YOAKE.md`): yoake's code goes in files of its own, upstream's files only get
one-line hooks, and new source files go in `meson.build` next to the file they extend.

## Changes

### Lock-screen layout (2026-12-19)

- With `NOCTALIA_GREETER_LOCKSCREEN_LAYOUT` set, the password step looks like Noctalia's lock screen instead of the
  greeter's card: no avatar, user name, session picker or login button; a compact translucent box (480 px, 60 %
  surface) holding only the password field, its text centred and without the reveal button; the clock and date
  centred where the lock screen's widgets are; messages ("wrong password") in a box of their own above the login box.
  The user picker step (several users and no default) keeps the greeter's own layout.
- Positions and fonts come from the environment (`greeter-select` sets them from yoake's lock screen):
  `NOCTALIA_GREETER_CLOCK_Y`, `_DATE_Y`, `_LOGIN_Y` (centres, as fractions of the screen's height) and
  `NOCTALIA_GREETER_CLOCK_FONT`, `_DATE_FONT`. The rest is ordinary greeter settings in `config/greeter/greeter.toml`
  (clock format and sizes, wallpaper tint, hidden logo and buttons, UI scale 1).
- Clicking inside the centred password text puts the cursor by the uncentred positions (typing is unaffected).
- Files (yoake's own): `src/greeter/greeter_surface_lockscreen.cpp`, `src/ui/controls/input_centered.cpp`.
- Hooks in upstream's files: `greeter_surface.h` (a declaration block at the end of the class), `greeter_surface.cpp`
  (an `applyLockscreenLayout()` call at the end of `layoutScene()`'s layout, after the focus ring is built),
  `input.h` (a declaration block at the end of the class), `input.cpp` (an `applyCenteredText()` call at the end of
  `doLayout()`), `meson.build` (the two files).
- Check: `tools/greeter-preview` shows the clock and date high up, the small "Password" box low, nothing else; the
  next real login screen after yoake looks the same, takes the password and starts the desktop.
