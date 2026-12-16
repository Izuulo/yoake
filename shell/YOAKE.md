# yoake's changes to Noctalia

`shell/` is upstream [Noctalia](https://github.com/noctalia-dev/noctalia-shell) (MIT, see `LICENSE` here), merged in
as a squashed git subtree, plus the small changes listed below. Everything else in this folder is upstream's and stays
as upstream wrote it.

- Based on: the release in `VERSION` (`tools/shell-update --check` compares it with upstream's newest).
- Every change yoake made: `tools/shell-diff` (`--stat` for the file list).
- Build and install: `tools/shell-build` (into `~/.local/opt/noctalia-yoake`; `config/noctalia/bin/noctalia` runs it).

Keep each change small and self-contained, so upstream merges stay easy. Add a line here for each one: what it does,
which files it touches, and how to check it still works after an update. A change that would suit everyone can also be
offered upstream as a PR; once upstream has it, drop it from here.

## Changes

### Wallpaper picker: trash and open folder (2026-12-16)

- Right-click a tile: **Open containing folder** (a folder tile opens itself) and, for wallpapers, **Move to trash**.
  <kbd>Delete</kbd> trashes the selected wallpaper. A toolbar button (folder icon, next to the monitor select) opens
  the folder being browsed.
- Trashing runs `gio trash <path>`, or `$NOCTALIA_WALLPAPER_TRASH_COMMAND` with the path appended (yoake sets it to
  `wallsync trash` in `config/noctalia/bin/noctalia`). On failure the command's stderr becomes a notification. A
  trashed favourite is unfavourited, and the selection stays where the removed tile was.
- Files: `src/shell/wallpaper/panel/wallpaper_panel.{h,cpp}`, `assets/translations/en.json`
  (`wallpaper.panel.open-folder`, `.trash-failed`, `.context-menu.*`).
- Check: Alt+X, right-click a picture → both entries; the toolbar folder button opens a file manager.

### Wallpaper picker: badges and reveal targets from a command (2026-12-16)

- `$NOCTALIA_WALLPAPER_INFO_COMMAND`, when set, runs once per folder scan (on the scan thread, 5 s timeout) with the
  folder appended. Each output line is `path<TAB>glyph<TAB>reveal path`: the tile for `path` gets a small badge
  with that Tabler glyph in its top-left corner, and **Open containing folder** shows `reveal path` selected in the
  file manager (`FileManager1.ShowItems`) instead of the wallpaper's own folder. yoake sets it to `wallsync info`
  (videos: `movie` + the video file; Workshop items: `brand-steam` + the item's `project.json`).
- The trash command now uses `StringUtils::shellQuote` instead of a local copy.
- Files: `src/shell/wallpaper/panel/wallpaper_scanner.{h,cpp}`, `wallpaper_tile.{h,cpp}`, `wallpaper_panel.cpp`.
- Check: Alt+X, open Videos/ and Workshop/: each tile has a badge; right-click a video → Open containing folder opens
  `~/videowalls` with the video selected.

### Lock screen widgets: no automatic copy in settings.toml (2026-12-16)

- The lock-screen widget layout is only written to the overrides file (`settings.toml`) when someone changes it in the
  editor. Upstream also wrote it whenever widget positions were rescaled for an output's size, which happens on every
  start for a rotated monitor (before its logical size arrives it reports the unrotated one); that copy then shadowed
  every later edit to `config.toml`. Positions are now re-derived from the config on each load and output change, and
  closing the editor without changes saves nothing.
- Files: `src/shell/lockscreen/lockscreen_widgets_controller.cpp`.
- Check: delete `[lockscreen_widgets]` from `~/.local/state/noctalia/settings.toml`, restart the shell: it stays gone.
  Change a `cy` under `[lockscreen_widgets.widget.*]` in `config.toml`: the next lock shows it.
