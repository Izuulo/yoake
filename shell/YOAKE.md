# yoake's changes to Noctalia

`shell/` is upstream [Noctalia](https://github.com/noctalia-dev/noctalia-shell) (MIT, see `LICENSE` here), merged in
as a squashed git subtree, plus the small changes listed below. Everything else in this folder is upstream's and stays
as upstream wrote it.

- Based on: the release in `VERSION` (`tools/shell-update --check` compares it with upstream's newest).
- Every change yoake made: `tools/shell-diff` (`--stat` for the file list).
- Build and install: `tools/shell-build` (into `~/.local/opt/noctalia-yoake`; `config/noctalia/bin/noctalia` runs it).
- Check: `tools/shell-check` runs the checks below that need no eyes against the running shell (build, version,
  environment, plugins, favourites IPC, the info command, the lock-screen copy; `--unit` adds the unit tests) and
  lists what's left to look at by hand. Add a scriptable check there with each new change.

Keep each change small and self-contained, so upstream merges stay easy. Add a line here for each one: what it does,
which files it touches, and how to check it still works after an update.

**Keep upstream's files nearly untouched.** Upstream releases every few days, and every line yoake changes in one of
its files can conflict. So yoake's code goes in files of its own (new classes, or a separate `.cpp` holding an upstream
class's extra methods), and upstream's files only get one-line hooks: an include, a call, a declaration block at the
end of the class. New source files go in `meson.build` next to the file they extend.

## Changes

### Wallpaper picker: trash and open folder (2026-12-16)

- Right-click a tile: **Open containing folder** (a folder tile opens itself) and, for wallpapers, **Move to trash…**
  (red, with its <kbd>Del</kbd> shortcut). <kbd>Delete</kbd> does the same for the selected wallpaper. A toolbar
  button (folder icon, next to the monitor select) opens the folder being browsed.
- Trashing asks first: a card rises over the grid (scrim behind it) with a large preview, the file name, what will
  happen, and Cancel / Move to trash. <kbd>Enter</kbd> or <kbd>Delete</kbd> confirms, <kbd>Esc</kbd> or a click on
  the scrim cancels. While the command runs the preview drains to grey; on success the card drops away over the
  refreshed grid, on failure it shakes and shows the reason.
- Trashing runs `gio trash <path>`, or `$NOCTALIA_WALLPAPER_TRASH_COMMAND` with the path appended (yoake sets it to
  `wallsync trash` in `config/noctalia/bin/noctalia`), asynchronously (up to 90 s). If
  `$NOCTALIA_WALLPAPER_TRASH_DESCRIBE_COMMAND` is set, it runs with the path appended when the card opens: the first
  line of its output becomes the action (button and title), the rest the explanation; a non-zero exit disables the
  button and shows its stderr. A trashed favourite is unfavourited, and the selection stays where the removed tile was.
- Files (yoake's own): `src/shell/wallpaper/panel/wallpaper_trash_confirm.{h,cpp}` (the card and the commands),
  `wallpaper_panel_actions.cpp` (the panel's menu, open-folder, Delete key and trash hooks).
- Hooks in upstream's files: `wallpaper_panel.h` (a declaration block at the end of the class, two forward
  declarations), `wallpaper_panel.cpp` (two includes, the grid adapter's right-click callback, one line each in
  `create`, `doLayout`, `onClose`, `handleGlobalKey`, `onScanComplete`, `handleKeyEvent`), `meson.build`,
  `assets/translations/en.json` (`wallpaper.panel.open-folder`, `.trash-failed`, `.trash-confirm.*`, `.context-menu.*`).
- Check: Alt+X, right-click a picture → both entries; Move to trash… → the card, Esc closes it. Delete on a Workshop
  still → "Delete and unsubscribe?". The toolbar folder button opens a file manager.

### Wallpaper picker: badges and reveal targets from a command (2026-12-16)

- `$NOCTALIA_WALLPAPER_INFO_COMMAND`, when set, runs once per folder scan (on the scan thread, 5 s timeout) with the
  folder appended. Each output line is `path<TAB>glyph<TAB>reveal path`: the tile for `path` gets a small badge
  with that Tabler glyph in its top-left corner, and **Open containing folder** shows `reveal path` selected in the
  file manager (`FileManager1.ShowItems`) instead of the wallpaper's own folder. yoake sets it to `wallsync info`
  (videos: `movie` + the video file; Workshop items: `brand-steam` + the item's `project.json`).
- Files (yoake's own): `src/shell/wallpaper/panel/wallpaper_entry_info.{h,cpp}` (runs the command, fills the entries).
- Hooks in upstream's files: `wallpaper_scanner.cpp` (an include and one call), `wallpaper_scanner.h` (two fields on
  `WallpaperEntry`), `wallpaper_tile.{h,cpp}` (the badge), `meson.build`.
- Check: Alt+X, open Videos/ and Workshop/: each tile has a badge; right-click a video → Open containing folder opens
  `~/videowalls` with the video selected.

### Wallpaper favourites over IPC (2026-12-17)

- `noctalia msg wallpaper-favorites` prints the favourite wallpapers' paths, one per line;
  `noctalia msg wallpaper-favorite <on|off|toggle> <path>` adds or removes one (saved in `settings.toml` like the
  picker's heart; a new one has no theme preset) and prints `on` or `off`. yoake's skwd picker (Super+Alt+X) shares
  Noctalia's favourites through them (`wallsync favourites` / `wallsync favourite`).
- Files (yoake's own): `src/shell/wallpaper/wallpaper_favorite_ipc.{h,cpp}` (the handlers),
  `src/cli/schema_msg_yoake.h` (the two commands).
- Hooks in upstream's files: `src/cli/schema_msg.h` (an include, two lines in `kMsgSubcommands`),
  `wallpaper.cpp` (an include, one call in `registerIpc`), `meson.build`.
- Check: `noctalia msg wallpaper-favorites` lists the hearts of Noctalia's picker;
  `noctalia msg wallpaper-favorite toggle <one of them>` twice: `off`, then `on`, and the heart follows (reopen Alt+X).

### Outline wallpaper transition (2026-12-18)

- A wallpaper transition, **Outline** (Settings → Wallpaper → Transition; `"trace"` in `[wallpaper] transition`, since
  upstream's config migration rewrites every string value `"outline"` to the palette role `"outline_variant"`), next
  to upstream's: a thin line in the new picture's lightest tone draws its subject's outline like a pen stroke, the
  subject fills in from it in small square cells while the old picture steps back (a little darker and greyer), then
  the rest of the new picture spreads out of the subject. Ported from tsukiyo's wallfx `perfil` (originally
  pocket-dots' by diegoMalagrida), which yoake used to lay over Noctalia's own transition from a plugin.
- The subject comes from `$NOCTALIA_WALLPAPER_OUTLINE_COMMAND`, run (asynchronously, 30 s at most) with the new
  picture's path appended. It prints one line `FIELD<TAB>LINE<TAB>#rrggbb`: two map images in the picture's own space
  (field: G depth inside the subject, B signed distance to its outline, ±16 map px; line: R the pen's order along
  the outline, G/B the order the rest arrives in as a 16-bit value) and the line's colour. The old wallpaper stays
  up until the maps are on the GPU (the six newest are kept); a change with no variable, a failed command (retried
  after 20 s), a colour wallpaper or a missing texture plays a plain fade instead. yoake sets it to
  `wallsync outline` (wallfx's cached cut-out, else `wallfx choose`).
  If the wallpaper is changed again meanwhile, the waiting change is dropped when its maps arrive.
- Noctalia's progress is eased (EaseInOutCubic); the shader undoes that, since each phase has its own curve.
- Files (yoake's own): `src/shell/render/programs/wallpaper_outline_program.{h,cpp}` (the shader and
  `drawWallpaperOutline`), `src/shell/wallpaper/wallpaper_outline.{h,cpp}` (`WallpaperOutlineMaps`: the command and
  the textures; Wallpaper's `prepareOutlineTransition` and `onOutlineMapsReady`).
- Hooks in upstream's files: `config_types.h` (`WallpaperTransition::Outline = 12`, one line in
  `kWallpaperTransitions` naming it `trace`), `wallpaper_types.h` (the maps' fields at the end of `TransitionParams`),
  `wallpaper_program.cpp` (an include, the `drawWallpaperOutline` call in `drawWallpaper`), `wallpaper.h` (a forward
  declaration, a declaration block at the end of the class), `wallpaper.cpp` (an include, the
  `prepareOutlineTransition` call in `startTransition`), `meson.build`, `assets/translations/en.json`
  (`settings.options.wallpaper.transition.outline`). The transition's seed rides in `TransitionParams::angle`, so
  `WallpaperNode::setTransition` (which compares the upstream fields only) notices each new set of maps.
- If upstream adds a transition, it takes the next number: move Outline past it (its number is only in memory and
  in the shader dispatch, never saved; the config stores the name).
- Check: `tools/shell-check` (the variable, `transition = ["trace"]` validates, the command's output for the
  current wallpaper). By eye: Outline as the only transition, pick a picture in Alt+X: the line, the fill, the
  spread, on both monitors; a picture never cut out before shows wallfx's "Preparing" notification first.

### Lock screen widgets: no automatic copy in settings.toml (2026-12-16)

- The lock-screen widget layout is only written to the overrides file (`settings.toml`) when someone changes it in the
  editor. Upstream also wrote it whenever widget positions were rescaled for an output's size, which happens on every
  start for a rotated monitor (before its logical size arrives it reports the unrotated one); that copy then shadowed
  every later edit to `config.toml`. Positions are now re-derived from the config on each load and output change, and
  closing the editor without changes saves nothing.
- Files: `src/shell/lockscreen/lockscreen_widgets_controller.cpp`.
- Check: delete `[lockscreen_widgets]` from `~/.local/state/noctalia/settings.toml`, restart the shell: it stays gone.
  Change a `cy` under `[lockscreen_widgets.widget.*]` in `config.toml`: the next lock shows it.

### Plugin API: `noctalia.ext` (2026-12-16)

- An extra table on `noctalia` for plugin APIs upstream doesn't have. Plugins feature-detect it
  (`if noctalia.ext then … else <stock workaround> end`), so they still run under a packaged Noctalia. Whatever a
  plugin asks for through it is dropped with its host (reload, layer hide, disable).
- `ext.after(ms, fn) -> id`, `ext.cancel(id) -> bool`: a one-shot timer on the main loop's `TimerManager`, its callback
  run on the plugin's own thread (64 pending per entry). Replaces the `sleep` processes Spotlight used for delays.
- `ext.apps(fn)`: `fn(apps)` with the apps Noctalia's launcher lists (`desktopEntries()`), after the main loop has
  rescanned the app folders if they changed; each `{ id, name, genericName, comment, icon, exec, path, terminal,
  categories, keywords }`. `ext.launchApp(id) -> bool` launches one the way the launcher does (its systemd-service and
  custom-command settings). Spotlight uses them instead of reading `.desktop` files and `gtk-launch`.
- `ext.watchFile(path, fn) -> id`, `ext.unwatch(id) -> bool`: `fn()` when the file changes, appears or is replaced,
  100 ms after the writes settle (16 per entry; paths as for `readFile`). Uses the shell's `FileWatcher` (it watches
  the parent folder). The Claude rings watch the newest `usage.json` with it.
- `ext.measureText(text, { fontSize, fontWeight, fontFamily }?) -> width, height`: one line of text as a plugin
  panel or layer label draws it (the shell font and `accessibility.font_scale` unless given), synchronously: each
  script worker thread has its own measuring-only `CairoTextRenderer`. The Tankobon face sizes the current chapter's
  underline with it.
- `ext.windows(fn)`: `fn(windows)` with the open windows the compositor reports, on every output and workspace (the
  workspace backend's windows, plus toplevels it doesn't place, as the launcher's window list); each `{ id, title,
  appId, icon, workspace, focused, minimized }`. `id` is the compositor's window id (Hyprland: the address in hex,
  without `hyprctl clients`' 0x), `icon` the app's desktop-entry icon, `workspace` the workspace's name.
  `ext.focusWindow(id)` focuses one the way the window switcher's compositor path does (Hyprland: `hl.dsp.focus` and
  a raise, over IPC); `ext.closeWindow(id)` closes one through its foreign-toplevel handle. Spotlight's Windows
  section uses them instead of `hyprctl clients` / `hyprctl dispatch`.
- `ext.barGeometry(fn)`: `fn(bars)` with each bar as drawn, per output: `{ output, bar, position, layer, x, y, width,
  height, radius = { topLeft, topRight, bottomRight, bottomLeft }, concave = { … }, visible, autoHide }`. `x`/`y`/
  `width`/`height` are the body in the output's logical px (read from the bar's background box: its surface's
  anchors and margins plus the box less the concave corners' inset), `concave` the corners that flare out of it,
  `layer` where it is now (`top`, or `overlay` after `bar-layer-set` or while an Auto bar's panel is open), `visible`
  false while auto-hide or `bar-hide` has it hidden. `ext.watchBar(fn) -> id`: `fn(bars)` each time that list changes;
  `ext.unwatch(id)` stops it. yoake/glass draws the bar's blur from them instead of re-deriving the shape from the
  settings, and hides it with the bar.
- `onLoad` on the `image` node: `onLoad(ok)` once the picture is on screen (`"true"`) or failed (`"false"`), each
  time its path changes; called at once when it was already decoded. Not under `ext`: plugins pass it only when
  `noctalia.ext` exists (a stock reconciler warns about the unknown prop). The Tankobon face shows an episode's number
  until its frame is up.
- How calls get back to a plugin: a generic `Ext` script event carrying a closure run against the host on its worker
  thread (`LuauHost::ExtCall`); every `ext` API uses it.
- Files (yoake's own), in `src/scripting/`: `luau_ext.{h,cpp}` (the table, timers, per-host pending callbacks,
  LuauHost's ext methods), `luau_ext_apps.cpp` (apps), `luau_ext_watch.cpp` (file watches), `luau_ext_text.cpp`
  (measuring), `luau_ext_windows.cpp` (windows), `luau_ext_bar.cpp` (bar geometry and its watches),
  `script_runtime_ext.h` (queueing and running `Ext` events); `src/shell/bar/bar_ext_geometry.cpp` (Bar's
  `extGeometry` and `extNoteGeometry`); `tests/plugin_ext_test.cpp`.
- Hooks in upstream's files: `ui_tree_reconciler.cpp` (`onLoad` in the image's known props; in the image branch
  the `onLoad` lambda, a call in the async-ready callback and one after `setSourceFile`), `luau_host.h` (a forward
  declaration, a declaration block at the end of the class),
  `luau_host.cpp` (an include, the `registerExtLib` call in `registerNoctaliaLib`), `script_runtime_types.h` (a
  forward declaration, `ScriptEventKind::Ext`, the `extCall` field), `script_runtime.cpp` (an include, one line in
  `processLoad`, the `Ext` branch in `processEvent`), `application_services.cpp` (an include, the
  `ext::setFileWatcher`, `ext::setWindowSource` and `ext::setBarGeometrySource` calls), `bar.h` (a forward
  declaration, a declaration block at the end of the class), `bar.cpp` (an `extNoteGeometry()` line at the end of
  `syncBarSurfaceChrome`, `syncInstances` and `setBarLayerIpc`), `meson.build` (the sources and the test).
- Check: `meson test -C shell/build-test plugin_ext` (`tools/shell-build --test`). Open and close Spotlight with
  `watch -n0.2 pgrep -x sleep` running: no `sleep` appears. Spotlight lists apps; install or remove a `.desktop` file
  in `~/.local/share/applications` and the next open shows the change. Hover the Claude rings while a Claude Code
  session works: the tooltip follows each new reply. In the Tankobon face, an anime's episode numbers give way to
  their frames as they load. Spotlight's `@` lists the open windows with their workspaces; Enter focuses one on
  another workspace, Close Window closes one. The bar's blur (yoake/glass) sits exactly under the bar on both
  monitors, and `noctalia msg bar-hide` / `bar-show` takes it away and back with the bar.

### Plugin UI: a multiline input follows a changed `height` (2026-12-18)

- A multiline `ui.input` kept the height it was first laid out at (`Input` prefers its laid-out size over the control
  height when multiline), so a plugin growing it a line at a time got a field one line tall that scrolled its earlier
  lines out of view. The reconciler now resizes a multiline input when its `height` prop is set.
- Files: `src/scripting/ui/ui_tree_reconciler.cpp` (one line after the input's `setControlHeight`).
- Check: Spotlight, `?` and a question long enough to wrap onto three lines: every line stays in the bar as it grows.

### Media tab: album art centred beside the visualizer (2026-12-19)

- With the visualizer on, upstream capped the Now Playing column (art, titles, progress, buttons) at 11 layout units
  and left it against the card's left edge, so on a wider card the art and the buttons sat left of centre. The column
  now takes the card's full width, as it already did with the visualizer off.
- Files: `src/shell/control_center/tabs/media_tab.cpp` (the `mediaWidth` line in `doLayout`).
- Check: Control center → Media with something playing and the visualizer on: the art, play button and progress bar
  are centred in the Now Playing card.
