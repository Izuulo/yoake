# Brief: make Noctalia feel like my desktop

You are picking up work on **`~/yoake`** (was `~/noctalia-desk`), a [kigae](https://github.com/Izuulo/kigae) profile that runs
Hyprland with the **Noctalia shell (package `noctalia` 5.7, CachyOS)** instead of my main desktop, **tsukiyo**
(`~/tsukiyo`, Caelestia's shell, forked). The profile works today. It has the same keys, monitors and
monochrome colours as tsukiyo, but Noctalia is almost stock: its theme templates, plugins and wizard are off.

**The goal:** make Noctalia *mine*, the way I did with Caelestia. Bring tsukiyo's look, habits and features over to
Noctalia, using Noctalia's own extension points instead of a fork, and keep it safe to switch back and forth.

Read this whole file before you start, then `~/yoake/README.md`, `config/noctalia/config.toml` and
`config/hypr/`.

---

## 0. Where things stand (2026-12-13, read first)

- **Repo:** `~/yoake` = github.com/Izuulo/yoake (default branch `master`). Everything is merged; work on branches,
  open PRs, and merge only with my OK. `~/.config/hypr` and `~/.config/noctalia` link into this repo (through the old
  `~/noctalia-desk` link), so **whatever branch is checked out is the live desktop.**
- **Done:** repo setup (item 0), kitty tiling fix, wallpaper sync (item 1: yoake#3 + tsukiyo#7), look pass (item 2:
  yoake#5–#14: glass, see-through bar, attached panels, m3-monochrome wallpaper colours, wallfx switch), the
  Spotlight launcher (item 3). The wallsync watcher runs from `desk/execs.lua`;
  `config/hypr/scripts/wallsync status` shows what it sees.
- **Item 3, Spotlight (2026-12-13):** `config/noctalia/plugins/spotlight` (`yoake/spotlight`; spec in `docs/specs/`)
  replaces Noctalia's launcher for Super and Super+Space. A `[[service]]` (`svc.luau`) shows the `search` layer and
  enters Hyprland's `spotlight` submap, which sends the layer its keys as IPC. One module per source: apps, windows,
  actions, files, web, tankobon, lumen, calc. Prefixes `=` `@` `>` `/` `!` `~` `?`; `~` typed into an empty bar grows
  the card into Tankobon's face (`spotlight/face.luau`, yomichi's 1:1). No pinned apps. Noctalia's own launcher stays only for Super+. (`/emo`)
  and Super+/ (`/keys`, the `keys` plugin). Enabling a new plugin needs `noctalia msg plugins enable yoake/<name>`
  too: settings.toml keeps its own `[plugins] enabled` list, which wins over config.toml.
- **Still open from item 2:** README gallery screenshots.
- **Still to do from item 0:**
  1. kigae still has this profile as `noctalia` (pointing through `~/noctalia-desk`). Rename it: switch to tsukiyo
     (I have to agree first: it restarts Hyprland), `kigae remove noctalia`, `kigae add ~/yoake` (named `yoake`),
     `kigae check yoake`, `kigae plan yoake`, kigae's safe check, then delete the `~/noctalia-desk` link and switch
     back with `kigae switch yoake`. Until then `kigae switch noctalia` is how you get here.
  2. Ask me whether to rename the default branch `master` -> `main`.
- **Item 4 built 2026-12-13:** Claude usage rings, `plugins/claude` (`yoake/claude:rings` before media; spec in `docs/specs/`). **Item 5 dropped 2026-12-13** (see item 5 below). **Next feature:** item 6, but ask first whether it's wanted at all (§6). **Decided 2026-12-13:** make yoake native to Noctalia, not a copy of tsukiyo:
  when Noctalia has a setting for something, use it. Colours come from Noctalia's built-in wallpaper scheme. The
  bar stays on DP-1 (the vertical monitor), so ignore "no bar on DP-1" below.
- **Watch out:** `~/tsukiyo` has someone's uncommitted picker work (46 files: smart folders, full-res previews, ...).
  Never stash, reset or discard it. To pull tsukiyo, apply the incoming diff on top and `git reset` (mixed) to the
  new commit, as was done for tsukiyo#7. Never run `skwd-daemon` bare: it has no `--help`, and it starts a second
  daemon that takes over the players.

## 1. What Noctalia is (and why that changes the approach)

- **Native C++, no Qt or QML.** It is one binary (`/usr/bin/noctalia`) drawing with cairo/pango and OpenGL ES straight
  onto Wayland. In tsukiyo I forked Caelestia's QML (`~/tsukiyo/shell/`) and edited it directly.
  **Update 2026-12-16:** yoake now carries its own Noctalia build (`shell/`, a git subtree of upstream plus small
  tweaks, kept up to date with upstream's releases). The ways below still come first; see `CLAUDE.md` for when a
  change goes in `shell/` instead.
- **How to customise it, in order of preference:**
  1. **`~/.config/noctalia/config.toml`**: hand-written, linked from `config/noctalia/config.toml`. Noctalia never
     rewrites it. Validate every edit with `noctalia config validate config/noctalia/config.toml`. kigae's `check=`
     also fails on any `WARN`.
  2. **Runtime settings** in `~/.local/state/noctalia/settings.toml` (written by the Settings window, wins over
     config.toml). It is **not** part of the profile. When something I set there is worth keeping, move it into
     config.toml and say so.
  3. **Luau plugins** (`plugin.toml` + `.luau` files). Check them with `noctalia plugins lint <path>`, manage them with
     `noctalia msg plugins …`, and send them events with `noctalia msg plugin <author/plugin:entry> <target> <event>`.
     Keep my plugins **in this repo** (local source), never auto-updated from GitHub.
  4. **Script-backed bar widgets** and **desktop / lock-screen widgets** (`noctalia msg desktop-widgets-edit`,
     `lockscreen-widgets-edit`).
  5. **IPC from Hyprland binds**: `noctalia msg <command>`. Run `noctalia msg --help` for the full list (panels,
     launcher contexts, wallpaper-set, theme-mode, screenshots, window switcher, OSD, …).
  6. **Theme templates** (`/usr/share/noctalia/assets/templates/`: kitty, gtk, btop, cava, ghostty, foot, hyprland,
     kde, luciole, …): these are **off on purpose** right now. See §4.
- Docs: `/usr/share/doc/noctalia/README.md`, https://noctalia.dev, `noctalia <cmd> --help`. Look things up there
  before you guess; Noctalia 5 is a rewrite, and older Quickshell-era Noctalia guides don't apply.
- Unrelated gotcha: the system `qs` is **noctalia-qs**, the old Quickshell fork. skwd-wall/skwd-daemon still run on
  it. That has nothing to do with the native `noctalia` binary.

## 2. What I did to Caelestia (the taste you're carrying over)

All of this is in `~/tsukiyo` (≈150 commits, 2026-12-09 → 12-13). `git log` there is a good read. The parts that
matter here:

### Look
- **Glass:** see-through panels (Caelestia transparency base 0.5, layers 0.4), lighter blur, borders tinted by the
  wallpaper. A dark glass that follows the wallpaper behind the panels. Media windows are opaque.
- **Flat and quiet:** I stripped Material-You decoration everywhere. No card behind each element (one panel behind
  the group instead), no pills behind bar workspaces/status icons, no blob/cookie/wave shapes, no visualiser rings,
  no bongo cat, no drifting background shapes. Everything uses **one tight corner radius** (Caelestia's
  `rounding.medium`). Circles stay plain circles (pfp, today marker, buttons), progress bars are straight lines,
  media buttons are borderless, gauges are a thin line under the number.
- **CachyOS logo** instead of the shell's own logo (flat, one colour).
- **Fonts/icons:** WhiteSur icon theme (dark/light per mode), not Papirus.
- A **readable light mode** (more opaque glass in light mode, a crossfade when the mode flips).

### Colour
- One scheme for everything, **from the wallpaper** (matugen + Caelestia "smart"/dynamic scheme, pastel), or
  **monochrome**. Light or dark. `tm` / `Super+Shift+T` flips monochrome ⇄ wallpaper colours.
- What follows it in tsukiyo: Hyprland borders, shell, kitty, Neovim, GTK 3/4, Qt (Kvantum/qt6ct), fastfetch, btop,
  cava, starship, Spotify (spicetify), Brave, Obsidian, Luciole, Tankobon, lock screen + greeter, Wooting RGB.
  Templates live in `~/tsukiyo/themes/matugen/templates/`.

### Bar (tsukiyo `config/shell.json`)
- Workspaces · spacer · (no active window) · spacer · **Claude usage rings** (two same-size rings stacked
  vertically: 5-hour on top, weekly below, hover card) · clock · status icons. No logo, no tray, no power button.
- **No bar on DP-1** (the rotated portrait monitor). That screen shows a **page indicator pill** instead, but only
  when workspaces are unlinked (`config/tsukiyo.json`).

### Launcher = Spotlight
- Tap Super / Super+Space opens a Spotlight-style search bar that grows into results (`~/tsukiyo/spotlight/`,
  Quickshell, hosted in Caelestia's launcher). Prefixes: `=` calc (qalc), `@` windows, `>` actions, `/` files,
  `!` web/URL (Brave), `#` clipboard (Super+V), `~` Tankobon/MAL, `:` Pokémon party, `?` Lumen.
  yoake rebuilds the look as the `yoake/spotlight` plugin (item 3), without `#`, `:` or pinned apps.

### Wallpapers
- **Alt+X wallpaper strip:** All / Still / Animated / Recent (last 24h), search by colour words, tags and `fav`.
  Wallhaven and Steam Workshop downloads in it. Video and Wallpaper Engine scenes play through **skwd-daemon** /
  linux-wallpaperengine. Right-click opens a per-wallpaper panel (favourite, delete, which unsubscribes on Steam, scene
  options).
- **wallfx** (`~/tsukiyo/wallpaper/wallfx/`): animated transitions (a line traces the subject, fills, the picture grows
  out) with subject-aware crops per monitor.
- A new picture recolours everything.

### Workspaces / windows (from yomichi, ported to tsukiyo)
- **Linked workspaces** across monitors (Super+K toggles). LG-style page pill when unlinked.
- **Alt+Tab page switcher** (top strip of page cards, shows after 150 ms held, a quick tap flips) and **Super+Tab
  Mission Control** (windows spread over the wallpaper, drag onto page cards, every monitor, reorder/remove pages).
  Spec: `~/tsukiyo/docs/superpowers/specs/2026-12-12-page-switcher-design.md`.

### Dashboard / lock / login
- Dashboard tab: profile picture (`~/.face`, circle) + name, calendar, media, two Claude usage circles. Performance
  tab: one row of CPU/GPU/memory/storage circles. Weather: today plus five days.
- Lock screen: login UI **only on the main monitor** (largest landscape). Other screens show the dimmed wallpaper,
  never a screen capture. Weather, clock, stats, media.
- Login: greetd + a Quickshell greeter styled like the lock screen, kept in sync by `tsukiyo-greeter-sync.path`.

### Small habits
- Terminal kitty, files Luciole, browser Brave, editor Neovim/Zed. Clipboard is cliphist. Notifications belong to the
  shell (mako masked).
- fastfetch greeting through my `cachyfetch.sh` wrapper. termfx clock follows the scheme's primary colour.

## 3. What I want in Noctalia (priorities)

Work through these roughly in order. Check with me before each numbered item (see §6), and show screenshots.

Already done (2026-12-13): new kitty windows tile next to existing ones instead of opening maximized over them
(`config/noctalia/kitty.conf` has `remember_window_size no`, and `desk/env.lua` points kitty's `${CAELESTIA_KITTY}`
include at it).

0. **Rice repo: set up 2026-12-13.** The folder is now `~/yoake` (夜明け, "dawn"; GPL-3.0), with a link left at
   `~/noctalia-desk` because the live session and kigae still point there. Done: README in tsukiyo's style, LICENSE,
   `install.sh` (`--dry-run`, `--links`; `kigae add` or plain links, backs up and never deletes), `tests/run.sh`
   (config validate without warnings, Lua syntax, profile sources exist, plugin lint, no personal details), monitors in
   an uncommitted `config/hypr/local.lua` (`local.example.lua` committed). Still open:
   - Commit e-mail: done, GitHub no-reply (repo-local `user.email`).
   - GitHub: I run `! gh repo create Izuulo/yoake --public --source ~/yoake --push`. After that: branches + PRs,
     merge only with my OK.
   - From tsukiyo: `kigae remove noctalia`, `kigae add ~/yoake` (profile name `yoake`), `kigae check/plan yoake`, then remove the `~/noctalia-desk`
     link. Don't do it while yoake is the running desktop.
   - README gallery: screenshots once the look pass (item 2) is done.

1. **Wallpaper switcher, working with Noctalia's own wallpaper system. This is the first feature.**
   What I have today (tsukiyo): the **skwd-wall based picker** (`~/tsukiyo/wallpaper/`, my fork
   github.com/Izuulo/skwd-wall-minimal, runs under `skwd-daemon` on the system `qs`/noctalia-qs). It has full-screen
   views (coverflow, filmstrip, slices, hex, …), Wallhaven and Steam Workshop downloads, tags, favourites, colour
   search, video wallpapers (`~/videowalls`) and Wallpaper Engine scenes (linux-wallpaperengine), plus **wallfx**
   transitions. Pictures live in `~/Pictures/Wallpapers`. Settings are in `~/.config/skwd-wall/config.json`
   (`wallpaperPerMonitor = true` is required, or scenes silently do nothing). In tsukiyo, Alt+X opens Caelestia's
   strip and Super+Alt+X opens the full-screen views.
   What Noctalia has natively: a wallpaper service and picker (`[wallpaper]` in config: directory, light/dark
   directories, per-monitor directories, fill mode, a dozen built-in transitions, automation), IPC
   (`noctalia msg wallpaper-set [connector] <path>`, `wallpaper-get`, `-next/-previous/-random`), and wallpaper colours
   (`color-scheme-set wallpaper …`).
   **Goal: one wallpaper state, whichever side changes it.**
   - Picking a **picture** in my picker should go through `noctalia msg wallpaper-set` (per monitor if the picker
     chose per monitor), so Noctalia draws it, uses its transition and recolours from it.
   - Picking in **Noctalia's own picker** (or `wallpaper-next/random`) must not get undone by skwd-daemon's restore.
     The picker should show the current wallpaper as selected (read `wallpaper-get`).
   - **Videos and scenes:** Noctalia can't play them. When one is applied, Noctalia's wallpaper should step aside (or
     show the video's first frame as its picture, for the colours, as tsukiyo does) while skwd-daemon plays it. Applying
     a picture again stops the player. tsukiyo solved this for Caelestia (`WallVideoSync`, `videoOn/videoOff`; look in
     `~/tsukiyo/shell/` and `wallpaper/`), so reuse that logic.
   - Point Noctalia's `[wallpaper] directory` at `~/Pictures/Wallpapers` so both pickers show the same files.
   - Keys: Alt+X opens my picker (decide with me which view replaces the Caelestia strip), and Noctalia's picker gets
     its own key.
   - **wallfx vs Noctalia transitions:** pick one per change, never both. Ask me which I prefer once both work.
   - Changes to the picker go in the skwd-wall-minimal fork or a Noctalia-specific layer in the rice repo. tsukiyo's
     copy must keep working unchanged, so check by switching back.
   - Write a spec first (`docs/specs/`) and get my OK.

2. **Look pass in config.toml only:** glass/transparency, blur, one corner radius, flat widgets, no decorative
   shapes, CachyOS logo, WhiteSur icons if Noctalia uses an icon theme, my pfp (`~/.face`) wherever it shows a user.
   Bar layout like tsukiyo's (workspaces left, clock and status right, no tray/power/active window), and **no bar on
   DP-1**.
3. **Launcher: done 2026-12-13.** `yoake/spotlight` (see §0). Super+V clipboard stays a Noctalia panel, Pokémon skipped.
   Plugin API docs: https://docs.noctalia.dev/noctalia/plugins/development/.
4. **Claude usage rings** in the bar (5h + weekly): a plugin or script-backed widget. Reuse the data source from
   tsukiyo's `claudeLimits` bar entry (find it under `~/tsukiyo/shell/`).
5. **Colours from the wallpaper: dropped 2026-12-13, not worth it.** Noctalia uses its wallpaper scheme
   (`m3-monochrome`), and kitty and skwd's full picker follow it through yoake-owned templates. Other apps (btop,
   cava, GTK, Luciole, Tankobon, Brave, …) are not themed from yoake. Their colour files are shared with tsukiyo and
   would need hooks in tsukiyo, Luciole and Tankobon. Known and accepted: skwd-daemon (shared by both desktops) runs
   `matugen -c ~/.config/matugen/config.toml` on every wallpaper apply, so under yoake it still rewrites tsukiyo's
   shared colour files from the current wallpaper. Don't pick this up again unless I ask.
6. **Linked workspaces + page indicator, Alt+Tab pages, Super+Tab Mission Control:** only after 1–4. Find out first
   what Noctalia's window switcher and workspace widget can do, then propose. Don't start a big port unasked.
   **2026-12-17:** Super+Tab and Alt+Tab are done the other way: Exposé + Switch Magic from batou-shell in
   `config/plugins-host` (spec `docs/specs/2026-12-17-expose-switch-magic-design.md`). tsukiyo's Mission Control isn't
   ported. Linked workspaces / page indicator are still open.
   **2026-12-17 (later):** Exposé and Switch Magic are gone (the whole plugin host). Super+Tab is yomichi's Mission
   Control after all, ported to `config/mission-control` and grown out of the bar (spec
   `docs/specs/2026-12-17-mission-control-design.md`); Alt+Tab is Noctalia's window switcher again.
7. **Lock screen built 2026-12-13** (bold monospace clock + date on DP-3, slim password field low down, wallpaper sharp and darker on both; README "A quiet lock screen"). Greeter still as below.
   **Lock screen + greeter (original ask):** login box only on the main monitor (DP-3), weather/media like tsukiyo. Noctalia has
   `greeter-sync` and its own greeter. **My real login is tsukiyo's greetd greeter. Don't replace it.**
   **Changed 2026-12-19:** the login screen now follows the last desktop (Noctalia's greeter after yoake, tsukiyo's
   otherwise, tsukiyo's as the fallback): README "A login screen that follows the desktop", `tools/greeter-setup`.

## 4. Hard rules

- **Never write another desktop's files.** Both desktops share `~/.config/{gtk-3.0,gtk-4.0,kitty,btop,cava,…}`, the
  GNOME color-scheme key, KWallet, polkit and `~/.local/bin`. Anything Noctalia generates must land in a place only
  this profile owns, or be undone when switching back. Theme templates stay off until we agree on where their output
  goes. kigae's safe check catches leaks: run it.
- **Before any real switch:** `~/Documents/projects/kigae/tests/kigae-safe.sh --nested` (must say all passed +
  "unchanged"), plus `kigae check yoake` and `kigae plan yoake`. Then switch with `kigae switch yoake` and
  back with `kigae switch tsukiyo` / Super+Ctrl+Alt+T. If the fingerprint says CHANGED after I picked a wallpaper, that's
  skwd/Caelestia recolouring, not a leak: rerun without touching the wallpaper.
- **Keep the KDE polkit agent** (Noctalia's `polkit_agent = false`), KWallet for secrets, storage key in a file.
- **Never test wrong passwords against the real PAM** (faillock locks me out). Use the preview/self-test paths.
- **Root steps:** `sudo` has no TTY here, so use `pkexec` and verify the result.
- **Hyprland config is Lua** (0.57): `config/hypr/hyprland.lua` + `desk/*.lua`. `hyprctl reload` after edits.
  Keep binds commented with a trailing `-- description` like tsukiyo's `hypr/shared/binds-shared.lua`.
- **No personal details** (home paths like `/home/<user>/`, emails) in anything that could be published. Use
  `$HOME`/`~`.
- **Don't run `kigae` against the real home** for experiments. Use its sandbox/overlay tests.

## 5. How I like to work

- **Git:** the repo is `~/yoake` (item 0). Run `tests/run.sh` before every commit. Commit each finished step with a plain message that says
  what changed and why (see tsukiyo's log for the style). Use a branch for anything big. Ask before creating a GitHub
  repo, since `gh repo create` is blocked in auto mode. Give me the `!` command instead.
- **Small, verified steps:** validate config, restart Noctalia (`Ctrl+Super+Alt+R` or a kigae nested run),
  screenshot it (`noctalia msg screenshot-fullscreen …` or spectacle), look at the screenshot, then tell me.
- For features (items 1, 4, 6), write a short spec first, the way `~/tsukiyo/docs/superpowers/specs/` does, and
  get my OK.
- Write in plain words. Don't claim something works until you've seen it work.

## 6. Questions to ask me before starting

- Glass level: as see-through as tsukiyo, or a bit more solid for Noctalia?
- (decided: wallpaper colours, Noctalia's own scheme)
- (decided: commits use the GitHub no-reply address, set in the repo config)
- Which picker view should Alt+X open, and wallfx or Noctalia's transitions (item 1)?
- Is Mission Control/page switching wanted here at all, or should this desktop stay simpler?
