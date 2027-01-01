<div align="center">

# 夜明け &nbsp;yoake

**A Hyprland desktop on its own build of the [Noctalia](https://noctalia.dev) shell**<br>
<sub>the morning after <a href="https://github.com/Izuulo/tsukiyo">tsukiyo</a> · a Noctalia fork with small tweaks, kept up to date · same keys, monitors and glass</sub>

<br>

![last commit](https://img.shields.io/github/last-commit/Izuulo/yoake?style=for-the-badge&logo=git&logoColor=cdd6f4&labelColor=11111b&color=f5c2a7)
![stars](https://img.shields.io/github/stars/Izuulo/yoake?style=for-the-badge&logo=starship&logoColor=cdd6f4&labelColor=11111b&color=f9e2af)
![repo size](https://img.shields.io/github/repo-size/Izuulo/yoake?style=for-the-badge&logo=files&logoColor=cdd6f4&label=size&labelColor=11111b&color=fab387)
![license](https://img.shields.io/badge/license-GPL--3.0-c6a0f6?style=for-the-badge&labelColor=11111b)

<br>

<a href="#the-setup"><kbd> <br> &nbsp;Setup&nbsp; <br> </kbd></a>&ensp;
<a href="#features"><kbd> <br> &nbsp;Features&nbsp; <br> </kbd></a>&ensp;
<a href="#install"><kbd> <br> &nbsp;Install&nbsp; <br> </kbd></a>&ensp;
<a href="#keys"><kbd> <br> &nbsp;Keys&nbsp; <br> </kbd></a>&ensp;
<a href="#credits"><kbd> <br> &nbsp;Credits&nbsp; <br> </kbd></a>

</div>

<br>

## The setup

yoake (夜明け, "dawn") is my second desktop: Hyprland with the **Noctalia** shell, next to
[tsukiyo](https://github.com/Izuulo/tsukiyo) (Caelestia). [kigae](https://github.com/Izuulo/kigae) switches between
them. It is mostly two things in one repo:

- **A Noctalia fork** ([`shell/`](shell)): upstream [Noctalia](https://github.com/noctalia-dev/noctalia-shell) 5
  (native C++, Wayland and OpenGL ES, no Qt) with a few small tweaks, listed in [`shell/YOAKE.md`](shell/YOAKE.md).
  It follows upstream's releases: `tools/shell-update` merges the next one in, keeping the tweaks.
- **The rice** ([`config/`](config)): Hyprland, Noctalia's config, yoake's own Luau plugins and scripts. Most of yoake
  lives here; the fork only covers what config, plugins and IPC can't reach.

The apps I build for it are here too ([`apps/`](apps)): Lumen, the AI search behind Spotlight's `?`, and the glass patch
for the Luciole file manager.

<table>
<tr><td><b>OS</b></td><td><a href="https://cachyos.org">CachyOS</a> (Arch)</td>
    <td><b>Compositor</b></td><td><a href="https://hyprland.org">Hyprland</a> 0.57, Lua config</td></tr>
<tr><td><b>Shell</b></td><td><a href="https://noctalia.dev">Noctalia</a> 5.8, yoake's build</td>
    <td><b>Switcher</b></td><td><a href="https://github.com/Izuulo/kigae">kigae</a></td></tr>
<tr><td><b>Terminal</b></td><td><a href="https://sw.kovidgoyal.net/kitty">kitty</a></td>
    <td><b>Shell</b></td><td><a href="https://fishshell.com">fish</a> + <a href="https://starship.rs">starship</a></td></tr>
<tr><td><b>Files</b></td><td><a href="https://github.com/noctalia-dev/luciole">Luciole</a>, with a glass patch</td>
    <td><b>Browser</b></td><td>Brave</td></tr>
</table>

## Features

### One shell for everything
Noctalia is the bar, launcher, notifications, OSD, clipboard history, emoji picker, control centre, wallpaper, lock
screen, screenshots and session menu. Nothing from Caelestia runs. The one outside piece: Mission Control (below), a
small Quickshell daemon of its own (`config/mission-control`), because Noctalia's plugins can't show live window
previews.

### Mission Control, grown out of the bar
<kbd>Super</kbd>+<kbd>Tab</kbd> (or the pointer resting in the top-left corner) works as tsukiyo's does on Caelestia, on
every monitor: a drawer of that monitor's five desktops (live minis) slides out of the top bar, in the bar's glass,
and the current desktop's windows shrink out of where they are into a spread over the dimmed wallpaper. Click a window to go to it, drag it
onto a desktop to move it there, onto another window to swap the two, or onto the other monitor; drag a desktop along
the row to reorder the desktops (both monitors' halves while they're linked, <kbd>Super</kbd>+<kbd>K</kbd>). Scroll,
<kbd>←</kbd>/<kbd>→</kbd> or <kbd>1</kbd>–<kbd>5</kbd> slide between desktops; <kbd>Esc</kbd> or a click on nothing
puts everything back. It takes Noctalia's wallpaper colours, the bar's opacity and Noctalia's animation settings.
`scripts/mission-control` starts it.

### Spotlight as the launcher
<kbd>Super</kbd> or <kbd>Super</kbd>+<kbd>Space</kbd> opens tsukiyo's Spotlight look, rebuilt as a Noctalia plugin
([`config/noctalia/plugins/spotlight`](config/noctalia/plugins/spotlight)) and grown into a port of what
[Raycast](https://www.raycast.com) does: a search bar that unfolds out of the top bar's bottom edge (like Noctalia's
own attached panels, in the bar's glass), or floats in the upper part of the screen, and grows into results as you
type: Top Hit, then quicklinks, apps, windows, actions, script commands, snippets, and "Use … with" fallbacks
(search the web, search files, ask Lumen), and a footer naming what <kbd>Enter</kbd> and <kbd>Ctrl</kbd>+<kbd>K</kbd>
do. The card stays the width of its list; a preview column opens beside it only for a row with something to show (a
quicklink's link, a snippet's text, a script's description, a Tankobon show) and then stays for that search. A sum or
a conversion (`5 ft to cm`) answers inline. **Timers**: `> Timer` (or `timer`, then Enter on the Timer action) grows
the card into a timer setter: one row, `HH : MM : SS`, three fields you type into (hours, <kbd>Tab</kbd> or <kbd>→</kbd>,
minutes, seconds; <kbd>←</kbd> goes back; <kbd>↑</kbd> <kbd>↓</kbd> nudge the one you're in), the bar above for an optional name, and
<kbd>Enter</kbd> starts it. Typed straight into the search, `timer 10m tea`,
`25 min`, `timer 3pm`, `timer at 15:30 call` start one too. They count down in the bar ([`yoake/timers`](config/noctalia/plugins/timers): the `yoake/timers:timers`
widget, next to the workspaces, hidden while none runs; click it to pause or cancel, right-click pauses the soonest; a
finished one notifies and rings). `timer` alone lists the running ones (<kbd>Enter</kbd> pauses or resumes,
<kbd>Ctrl</kbd>+<kbd>Enter</kbd> cancels).

**Fonts**: `fonts` (Enter on the Fonts action) or `&` lists the installed fonts, each drawn in its own face, with a
preview beside it (a pangram, digits, a Nerd Font's icons): ★ Favourites first, then Installed, then **Get from Nerd
Fonts**, the [Nerd Fonts](https://www.nerdfonts.com) releases not installed yet. Typing filters all three (`&iose`).
<kbd>Enter</kbd> uses a font: Noctalia's shell and bar fonts change at once, Spotlight's own text follows from its next
open, and apps started from then on get it as sans-serif (and in place of the GTK font gsettings names); a monospaced
one becomes kitty's font too, and open kittys reload. <kbd>Ctrl</kbd>+<kbd>Enter</kbd> stars it; <kbd>Ctrl</kbd>+<kbd>K</kbd>
has interface only, terminal only, copy the name, and reset to the fonts from before. <kbd>Enter</kbd> on a Nerd Font
downloads it into `~/.local/share/fonts/NerdFonts/` (a notification says when it's there). All of it is
[`yoake-font`](config/hypr/scripts/yoake-font), which writes only yoake's own files: gsettings, `~/.config/fontconfig`
and kitty's `kitty.conf` are shared with tsukiyo, so this desktop reads its own fontconfig file
([`config/noctalia/fontconfig.conf`](config/noctalia/fontconfig.conf), this session's `FONTCONFIG_FILE`) and kitty
include, and tsukiyo keeps its fonts.

| Key | Does |
|---|---|
| <kbd>↑</kbd> <kbd>↓</kbd> (or <kbd>Ctrl</kbd>+<kbd>P</kbd> <kbd>N</kbd>) | pick a row |
| <kbd>Enter</kbd> | run it (Restart, Shut Down, Log Out and scripts that ask: press it twice) |
| <kbd>Ctrl</kbd>+<kbd>Enter</kbd> | its other action (copy a quicklink, reveal a file, a Tankobon show's face) |
| <kbd>Ctrl</kbd>+<kbd>K</kbd> | all its actions: favourite it, set its alias or hotkey, hide it, reset its ranking, copy, reveal, close a window… |
| <kbd>Tab</kbd> | type an argument for a quicklink or script (the bar becomes its field; <kbd>Backspace</kbd> on it empty goes back) |
| <kbd>Ctrl</kbd>+<kbd>,</kbd> | Spotlight Settings |
| <kbd>Esc</kbd> | one step back (actions, argument, output), else close; a click outside closes |

It learns: what you open most, and the letters you open it with, rank first next time (frecency, as Raycast). An
alias typed exactly is the Top Hit (`ff` → Firefox). Over a fullscreen window (a game, a video) it comes up on the
overlay layer, which Hyprland draws and focuses over the window, floating rather than hanging from the bar, and the
window stays fullscreen and untouched underneath.

Start with a symbol to search one thing:

| Type | Searches |
|---|---|
| `=` | calculator (qalc: sums, units, currencies); Enter copies |
| `@` | open windows; Enter focuses |
| `>` | actions: lock, sleep, log out, restart, wallpaper, screenshot, clipboard, emoji, Spotlight Settings, and window commands (left / right half, center, almost maximize, fullscreen, float, pin, close) |
| `/` | files in `~` (tsukiyo's plocate index) |
| `!` | the web (the engine in Spotlight Settings), or opens a URL |
| `~` | [Tankobon](https://github.com/Izuulo/tankobon): `~` alone grows the card into the Tankobon face (Continue · Anime · Manga · Folders · Calendar, the show with its seasons and episodes or volumes; type to search or filter: `tv`, `completed`, `airing`, …); `~frieren`, `~mal …`, `~> …` search as rows; a plain search also lists up to 3 library matches (never the Top Hit) |
| `?` | asks [Lumen](apps/lumen), my own AI search app, in the card: the question wraps and the bar grows with it; <kbd>Enter</kbd> streams the answer in under it, and the bar takes follow-ups in the same chat (<kbd>Enter</kbd> on it empty copies the answer, <kbd>Ctrl</kbd>+<kbd>Enter</kbd> opens the chat in Lumen's window, <kbd>Esc</kbd> back to the search) |
| `,` | your quicklinks, all of them |
| `;` | your snippets |
| `$` | script commands |

**Spotlight Settings** (<kbd>Ctrl</kbd>+<kbd>,</kbd> in Spotlight, or `> Spotlight Settings`) is its own window, laid
out like Raycast's: **General** (attached to the bar, floating, or Auto: floating over a fullscreen window; width;
preview; dim; what an empty open shows, just the bar or your favourites and suggestions; how long it keeps your last
search; the web engine), **Commands** (every app, action, quicklink, snippet and script in one table: give any of them
an alias or a global hotkey, star it, hide it), **Quicklinks** (a link or command with `{query}` where the search
goes: `gh noctalia`, or <kbd>Tab</kbd> on it), **Snippets** (text with `{clipboard}`, `{date}`, … pasted into the
window you were in), and **Advanced** (which kinds of results answer a plain search, the fallbacks, ranking, script
folders, reset). Everything is saved as you change it, in `~/.local/state/noctalia/plugins/data/yoake/spotlight/`
(`prefs.json`, `usage.json`, and `hotkeys.lua`, which [`desk/spotlight.lua`](config/hypr/desk/spotlight.lua) binds).
The old "Website shortcuts" and "Command shortcuts" settings were imported as quicklinks the first time.

**Script commands** use Raycast's format, so scripts from
[raycast/script-commands](https://github.com/raycast/script-commands) work as they are (if they don't need macOS):
see [`config/noctalia/spotlight-scripts`](config/noctalia/spotlight-scripts) for yoake's (local IP, weather, disk
usage, kill a process).

Noctalia's own launcher is still there for emoji (<kbd>Super</kbd>+<kbd>.</kbd>) and the desktop's keys
(<kbd>Super</kbd>+<kbd>/</kbd>). Design: [`docs/specs/2026-12-13-spotlight-launcher-design.md`](docs/specs/2026-12-13-spotlight-launcher-design.md),
and the Raycast port: [`docs/specs/2026-12-17-spotlight-raycast-design.md`](docs/specs/2026-12-17-spotlight-raycast-design.md).

### Every wallpaper in one picker
Noctalia's picker (<kbd>Alt</kbd>+<kbd>X</kbd>) shows my pictures, video wallpapers and Steam Workshop subscriptions.
Noctalia draws pictures; videos and Wallpaper Engine scenes play through [skwd](https://github.com/liixini/skwd-wall)
on top of their still. [`config/hypr/scripts/wallsync`](config/hypr/scripts/wallsync) keeps the two in step, adds new
downloads and subscriptions on its own, and needs [tsukiyo](https://github.com/Izuulo/tsukiyo)'s wallfx (its
`noctalia` target). Design: [`docs/specs/2026-12-13-wallpaper-sync-design.md`](docs/specs/2026-12-13-wallpaper-sync-design.md).

With yoake's shell build: right-click a wallpaper for **Move to trash** or **Open containing folder**, <kbd>Delete</kbd>
trashes the selected one, and the folder button in the toolbar opens the folder you're browsing. A video's still
trashes the video itself; Workshop items are left to Steam.

**Phone wallpapers on a landscape screen:** in skwd's picker (<kbd>Super</kbd>+<kbd>Alt</kbd>+<kbd>X</kbd>), a portrait
picture's turned-over card has **Widen for landscape screens (FLUX)**. The first click shows what it would do and cost,
the second closes the card and widens it in the background (about 30 s, about $0.40 in `high` mode) with Black Forest
Labs' [FLUX Outpainting](https://docs.bfl.ai/flux_tools/flux_outpainting), which paints the sides. The widened picture
replaces the file (same name and date, so favourites and tags stay, and the picker's thumbnails show it whole) and the
original is kept as its pair in `~/.local/share/yoake/wallpaper-pairs`. When it's done both screens switch at once
(the original on the portrait screen, the widened picture on the landscape one) and a notification says so; from then
on, applying it from either picker puts its original on portrait screens. Now and then FLUX paints plain panels beside
the picture instead of more of the scene; such a result is refused with a notification and the picture stays as it was
(FLUX still charges for it). Its card has an **Expanded** tag and
**Show original**, which puts the original on every screen. From a terminal: `wallsync widen [--check] PICTURE`,
`wallsync original PICTURE`, `wallsync unwiden PICTURE` (undo). The API key goes in `~/.config/yoake/bfl-key`;
[`config/hypr/scripts/widen`](config/hypr/scripts/widen) has the other settings (`fast` mode, a daily limit) and
`widen --spent` shows what this month cost.

**Progress in the bar:** while a picture is being widened or upscaled (the card's Upscale, tsukiyo's
`scripts/upscale`), the bar shows it next to the workspaces: a ring and "Widening 40%" ([`plugins/jobs`](config/noctalia/plugins/jobs),
reading `$XDG_RUNTIME_DIR/wallpaper-jobs/`). Upscaling shows Upscayl's own percentage, widening an estimate. Both
notify when they finish.

### tsukiyo's keys and look
The same keys as tsukiyo (Caelestia's actions mapped to `noctalia msg …`), the same monitors and linked workspaces,
and the same see-through windows with a 2px border. Colours are fixed for now: tsukiyo's monochrome scheme.

### A quiet lock screen
<kbd>Super</kbd>+<kbd>L</kbd> locks to the wallpaper, sharp and a little darker, with a bold monospace clock and the
date under it on the main screen and a slim password field low down that only warns about Caps Lock. The vertical
screen shows just its wallpaper (Noctalia insists on a login box there too, so it is a small transparent one in the
corner). The layout is in `config.toml` under `[lockscreen]` and `[lockscreen_widgets]`.

> [!NOTE]
> Noctalia keeps its own copy of the lock layout in `settings.toml`, and that copy wins. After changing the layout in
> `config.toml`, delete the `[lockscreen_widgets…]` tables from `~/.local/state/noctalia/settings.toml` and run
> `noctalia msg config-reload`.

### A login screen that follows the desktop
After a reboot the login screen is Noctalia's own greeter
([noctalia-greeter](https://github.com/noctalia-dev/noctalia-greeter)) when yoake was the last desktop on, with
yoake's wallpaper and colours (Noctalia syncs them whenever they change), and tsukiyo's Caelestia greeter after
anything else. Either one logs in through kigae's session loop, so switching desktops keeps working. If Noctalia's
greeter fails, the Caelestia one shows, and its own fallback is a text login.

It is a one-time setup that needs sudo: run `tools/greeter-setup` in a terminal (`--status` shows what is set up,
`--uninstall` puts greetd back to the Caelestia greeter alone). The pieces are in `config/greeter/`.

### Stays out of the other desktop's way
yoake shares a home folder with tsukiyo, so Noctalia is set up not to write anything tsukiyo uses
([`config/noctalia/config.toml`](config/noctalia/config.toml)):

- no theme templates (no generated GTK, Qt, kdeglobals, terminal or Hyprland colour files). kitty, skwd's picker,
  btop and cava follow Noctalia's palette through yoake's own templates, rendered into `~/.local/state/yoake/`. btop
  (<kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>Esc</kbd>) also gets its own config, `config/noctalia/btop/btop.conf`,
  so tsukiyo's `~/.config/btop` stays as it is. `config/noctalia/bin` is first on PATH under yoake, and its `btop`
  wrapper applies both, so plain `btop` (a terminal, the app list) gets them too. Its `cava` wrapper does the same
  for cava (<kbd>Super</kbd>+<kbd>A</kbd>) with a whole config rendered from Noctalia's palette; it draws in true
  colour (noncurses), because kitty's palette, which ncurses colours live in, is reset on every wallpaper change.
  `TERMFX_SCHEME` (`config/hypr/desk/env.lua`) points the termfx clock (<kbd>Super</kbd>+<kbd>Alt</kbd>+<kbd>A</kbd>)
  at Noctalia's primary instead of Caelestia's, and the clock repaints when the scheme changes
- the Wooting keyboard's keys follow the wallpaper too (tsukiyo's `wooting-sync`). The Control Center's keyboard tile
  ([`plugins/keyboard`](config/noctalia/plugins/keyboard)) or Spotlight's `> Next Keyboard Lighting` goes through
  **Theme**, **Theme + Fn** (holding <kbd>Fn</kbd> shows the Fn layer's own colours from Wootility, which painted
  colours otherwise cover) and **Own** (the keyboard's own lighting)
- no GNOME colour-scheme sync, no setup wizard, no plugin downloads or auto-updates
- KDE's polkit agent and KWallet stay in charge. Noctalia's encrypted storage keeps its key in
  `~/.local/state/noctalia/storage.key` instead of the Secret Service.

What you change in Noctalia's Settings window goes to `~/.local/state/noctalia/settings.toml` and isn't part of the
repo. Move anything worth keeping into `config.toml`.

## Install

> [!IMPORTANT]
> This is for **Arch / CachyOS with Hyprland 0.57+** (Lua config). It's my own desktop, so some things are tuned to my
> machine: monitors go in `config/hypr/local.lua`, and the keys expect kitty, Brave, Zed and Luciole.

<details open>
<summary><b>1. Packages</b></summary>
<br>

```sh
paru -S --needed hyprland noctalia kitty polkit-kde-agent kwallet-pam pwvucontrol btop cava playerctl
```

`install.sh` (next step) copies the cursor theme (WhiteSur, `~/.icons/WhiteSur-cursors`) and a few small files from
[`config/home`](config/home) to where your home folder has none.

Then build yoake's shell (needs Noctalia's
[build dependencies](shell/BUILDING.md#arch); the first build takes about ten minutes). Until it's built, yoake runs
the packaged Noctalia, without the tweaks:

```sh
~/yoake/tools/shell-build
```

Two more apps are built from here: Luciole (<kbd>Super</kbd>+<kbd>E</kbd>, the file picker) with one glass layer for its
whole window, and [Lumen](apps/lumen/README.md) (Spotlight's `?`; needs Rust, Node and a Perplexity API key):

```sh
~/yoake/tools/luciole-build
~/yoake/apps/lumen/scripts/lumen-install
```

For a Wooting keyboard (the lighting tile) or an MCHOSE one, copy its rule from [`config/udev`](config/udev) to
`/etc/udev/rules.d/`.

</details>

<details open>
<summary><b>2. Clone and install</b></summary>
<br>

```sh
git clone https://github.com/Izuulo/yoake.git ~/yoake
cd ~/yoake
./install.sh --dry-run    # see what would change
./install.sh              # local.lua for your monitors, then add yoake to kigae
```

With [kigae](https://github.com/Izuulo/kigae), yoake is added as the profile `yoake`. Your desktop stays as it is
until you switch:

```sh
kigae check yoake && kigae plan yoake
kigae switch yoake     # and back: kigae switch <your setup>, or Super+Ctrl+Alt+T to tsukiyo
```

Without kigae (or with `--links`), it links `~/.config/hypr` and `~/.config/noctalia` straight away.

> [!TIP]
> `install.sh` never deletes anything. Whatever is already at those paths is moved to
> `~/.local/state/yoake/backup/<date>/`.

</details>

<details>
<summary><b>3. Monitors</b></summary>
<br>

The first run copies `config/hypr/local.example.lua` to `config/hypr/local.lua`. Put this machine's monitors there;
it isn't committed. Linked workspaces pair a main and a side monitor (DP-3 and DP-1 by default, or
`TSUKIYO_MAIN` / `TSUKIYO_SIDE`).

</details>

## Keys

| Keys | Does |
|---|---|
| <kbd>Super</kbd> (tap) / <kbd>Super</kbd>+<kbd>Space</kbd> | Spotlight |
| <kbd>Super</kbd>+<kbd>/</kbd> | every key, searchable |
| <kbd>Super</kbd>+<kbd>V</kbd> · <kbd>Super</kbd>+<kbd>.</kbd> | clipboard history · emoji |
| <kbd>Alt</kbd>+<kbd>X</kbd> | wallpaper picker: pictures, videos and Workshop subscriptions |
| <kbd>Super</kbd>+<kbd>Alt</kbd>+<kbd>X</kbd> | skwd's full picker (views, Wallhaven and Workshop downloads) |
| <kbd>Super</kbd>+<kbd>Alt</kbd>+<kbd>N</kbd> · <kbd>Super</kbd>+<kbd>Alt</kbd>+<kbd>,</kbd> | control centre · Noctalia's settings |
| <kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>T</kbd> | dark ⇄ light |
| <kbd>Super</kbd>+<kbd>Tab</kbd> · top-left corner | Mission Control: every window and the desktops |
| <kbd>Alt</kbd>+<kbd>Tab</kbd> | window switcher (Noctalia's) |
| <kbd>Super</kbd>+<kbd>T</kbd> / <kbd>N</kbd> / <kbd>W</kbd> / <kbd>C</kbd> / <kbd>E</kbd> | kitty / Neovim / browser / editor / files |
| <kbd>Super</kbd>+<kbd>Q</kbd> · <kbd>F</kbd> · <kbd>Alt</kbd>+<kbd>Space</kbd> | close · fullscreen · float |
| <kbd>Super</kbd>+<kbd>1…0</kbd> · <kbd>Super</kbd>+<kbd>Alt</kbd>+<kbd>1…0</kbd> | go to · move to workspace (1–5 main screen, 6–0 side) |
| <kbd>Super</kbd>+<kbd>K</kbd> | link / unlink the two monitors' workspaces |
| <kbd>Super</kbd>+<kbd>S</kbd> / <kbd>M</kbd> / <kbd>D</kbd> | scratchpad / music / chat workspace |
| <kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>S</kbd> · <kbd>Print</kbd> · <kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>A</kbd> | region shot · screen shot · annotate |
| <kbd>Super</kbd>+<kbd>L</kbd> · <kbd>Ctrl</kbd>+<kbd>Alt</kbd>+<kbd>Delete</kbd> | lock · session menu |
| <kbd>Ctrl</kbd>+<kbd>Super</kbd>+<kbd>Alt</kbd>+<kbd>R</kbd> | restart Noctalia |
| <kbd>Super</kbd>+<kbd>Ctrl</kbd>+<kbd>Alt</kbd>+<kbd>T</kbd> | switch to tsukiyo (kigae) |

The full list, with a comment on every key, is in [`config/hypr/desk/binds.lua`](config/hypr/desk/binds.lua).

## Layout

<details>
<summary><b>What's where</b></summary>
<br>

```
yoake/
├── shell/           yoake's Noctalia: upstream's source (git subtree) plus the tweaks in shell/YOAKE.md
├── tools/           shell-build (build and install it), shell-update (merge a newer upstream release),
│                    shell-diff (yoake's changes to upstream), luciole-build (the file manager, patched)
├── apps/            lumen/ (the AI search app behind Spotlight's ?), luciole/ (the glass patch)
├── config/
│   ├── noctalia/    config.toml (Noctalia's hand-written config), kitty.conf and btop/ (kitty and btop settings for
│                    this desktop), templates/ (colour files rendered from Noctalia's palette), bin/ (first on PATH:
│                    noctalia, which runs yoake's build, and the btop and cava wrappers), plugins/ (yoake's Luau
│                    plugins)
│   ├── home/        files copied into ~ by install.sh: the cursor theme, KDE colours, Neovim's and Luciole's entries
│   ├── udev/        rules that let your user reach the keyboards (Wooting, MCHOSE)
│   └── hypr/        hyprland.lua + desk/*.lua (env, monitors, look, input, execs, rules, workspaces, binds),
│                    local.lua (this machine's monitors, not committed)
├── docs/            plans and specs
├── tests/run.sh     config validates, Lua compiles, profile links exist, no personal details
├── kigae.profile    what kigae links when you switch to yoake
└── install.sh       local.lua, then kigae add (or plain links)
```

</details>

<details>
<summary><b>Working on it</b></summary>
<br>

```sh
cd ~/yoake
tests/run.sh                                         # run before every commit
noctalia config validate config/noctalia/config.toml # after editing Noctalia's config
hyprctl reload && hyprctl configerrors               # after editing config/hypr/
tools/shell-build                                    # after changing shell/, then restart the shell
tools/shell-build --status                           # is the installed (and running) build this checkout's shell/?
tools/shell-check                                    # after a build and restart: yoake's tweaks still work
tools/shell-autoupdate --install                     # a daily timer: new upstream release -> merged, built, tested PR
tools/greeter-setup                                  # one time (sudo): the login screen follows the desktop
tools/shell-update                                   # merge upstream Noctalia's newest release into shell/
```

How changes are split between the rice and the shell: [`CLAUDE.md`](CLAUDE.md).

Before switching for real, run kigae's safe check (`tests/kigae-safe.sh --nested` in kigae's checkout).

</details>

## Credits

- [Noctalia](https://github.com/noctalia-dev/noctalia-shell), the shell `shell/` is built from (MIT, `shell/LICENSE`).
- [caelestia-dots](https://github.com/caelestia-dots), whose Hyprland look, rules and keys came here through tsukiyo
  (GPL-3.0).
- [Luciole](https://github.com/noctalia-dev/luciole), the file manager `tools/luciole-build` patches (MIT).
- [WhiteSur cursors](https://github.com/vinceliuice/WhiteSur-cursors) by vinceliuice, in `config/home` (GPL-3.0).
- [Hyprland](https://hyprland.org).

<br>

<div align="center">

<sub>GPL-3.0, see <a href="LICENSE">LICENSE</a> · made at first light by <a href="https://github.com/Izuulo">Izuulo</a></sub>

</div>
