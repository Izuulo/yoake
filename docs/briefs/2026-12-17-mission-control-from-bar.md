# Brief: replace Exposé with our Mission Control, grown out of the Noctalia bar

You are picking up work on **`~/yoake`** (github.com/Izuulo/yoake): my second desktop, Hyprland with its own build of
the Noctalia shell. Read `CLAUDE.md` first (the live-desktop rules, where a change goes, git flow), then
`docs/AGENT-BRIEF.md` §0–§1, then `docs/briefs/2026-12-13-spotlight-grows-from-bar.md`. That brief solved the same
"unfold out of the bar" problem for Spotlight, and its result (`config/noctalia/plugins/spotlight/card.luau`,
`layer.luau`) is the look and motion to match.

## Background

- **Today (2026-12-17):** Super+Tab is **Exposé** and Alt+Tab is **Switch Magic**. Both are Omarchy plugins, run in
  yoake's own small Quickshell host `config/plugins-host` (spec `docs/specs/2026-12-17-expose-switch-magic-design.md`,
  PRs #83–#85).
- **What I think of it:** I'm not happy with Exposé: overall how it behaves, and the look is a little messy. It doesn't
  understand yoake's linked desktops either.
- **Our Mission Control** was built for tsukiyo/yomichi on 2026-12-04. It's a `qs -c overview` daemon, source in
  `~/yomichi/shell/overview/` (shell.qml, OverviewWindow.qml, Spread.qml, WindowThumb.qml, DesktopCard.qml,
  EdgeBounce.qml, LinkBar.qml, gbm-shim/), about 1300 lines. It has a Mac-style spread of every window as a live preview,
  a row of desktop cards, drag window → desktop / window → window (swap) / desktop → desktop (insert-reorder), add and
  close desktops, and linked ASUS↔LG pairs. My memory file `quickshell-overview-mission-control.md` (in Claude's
  memory) lists every hard-won gotcha: shared captures via ShaderEffectSource, the sticky-frame flicker fix, opacity
  ramps at open/close, pendingSwap/reorderHold, and the global drag coordinates because Wayland has no cross-surface DnD.
  **Don't re-learn them: carry the code over and keep those fixes.**

## The goal

1. **Remove Exposé** from yoake completely. Super+Tab opens **our Mission Control** instead.
2. **Make Mission Control grow out of Noctalia's top bar**, the way Spotlight does now and Noctalia's attached panels
   (control centre) do. It should look like the bar unfolding into Mission Control, not a separate window dropped over
   the screen.
3. **It must work with yoake's desktops** (linked pairs, Super+K) and feel at home in yoake: Noctalia's wallpaper colours,
   glass, font and animation settings.

## 1. Remove Exposé (keep Switch Magic unless I say otherwise)

- The plugin host stays, because Switch Magic (Alt+Tab, Alt+Shift+Tab, Alt+Super+Tab) runs in it. Drop Exposé from it:
  - `shell.qml`: Exposé's Loader, manifest and PluginShell.
  - `tools/plugins-host-install`: its PIN.
  - `patch-plugins.py`: its patches.
  - `omarchy/shell.json`: its settings entry.
  - `scripts/plugins-host`: the `EXPOSE_*` exports, the wallpaper-link watcher, and the display labels if nothing else
    uses them.
  - The README, the yoake README section/key table, `tests/plugins_host_test.sh`, and the spec (mark Exposé
    "replaced by Mission Control").
- Delete the local checkout `config/plugins-host/omarchy/plugins/expose.window-overview` (git-ignored) after the change
  lands.
- Exposé's top-left hot corner goes away with it. Ask me whether Mission Control should get a hot corner. Don't add
  one unasked.
- **Ask me once** whether to keep Switch Magic. If I drop it too, remove the whole plugin host and restore Alt+Tab to
  `noctalia msg window-switcher` (it's still bound in `desk/binds.lua`).

## 2. Bring Mission Control into yoake

- **Copy, don't link.** Move the overview into yoake (e.g. `config/mission-control/`, with the GBM shim; there is already
  a copy at `config/plugins-host/gbm-shim/`, so share one). Never edit `~/yomichi` or `~/tsukiyo`: tsukiyo keeps
  running its own copy, and its `~/.config/quickshell/overview` link must keep working there.
- Start it from `desk/execs.lua` with the shim preloaded, like `config/hypr/scripts/plugins-host` does:
  - `env -u` options go **before** `VAR=value` (`env VAR=x -u FOO cmd` runs `-u` as the command).
  - Use `qs -n -p <dir>`, not `-c overview`, so it doesn't collide with tsukiyo's config name.
  - Exit with Noctalia, like wallsync and plugins-host do.
  Bind Super+Tab to whatever the daemon listens to (it used `hl.dsp.global("quickshell:overview")`).
- **yoake's workspace model differs from yomichi's.** Reconcile these, in yoake's Lua (`desk/workspaces.lua`):
  - **Desktop count.** The overview calls `spaces_add`, `spaces_remove`, `spaces_count`, `spaces_swap` and `spaces_move`
    through `hyprctl repl`, and reads the count from `~/.cache/hypr-spaces`. yoake has none of these: it has a fixed
    `LINK = 5` (main 1–5, side 6–10). Port those functions from `~/yomichi/config/hypr/hyprland.lua` (lines ~150–300,
    with the WorkspaceRule `:set_enabled()` trick). Or, if you think dynamic desktops don't fit yoake, propose
    hiding add/close and **ask me**.
  - **Unlinked flag.** yoake uses `~/.cache/tsukiyo-workspaces-unlinked`; the overview checks
    `~/.cache/hypr-workspaces-unlinked`. Make them agree (yoake's name wins), and have yoake's Super+K toggle poke the
    overview to refresh, as yomichi did with `ipc call linkbar refresh`.
  - **LinkBar** (the LG workspace pill while unlinked) probably isn't needed, because Noctalia's bar shows workspaces on
    both monitors. Check, and drop it if it's redundant.
  - Main/side monitors come from `TSUKIYO_MAIN`/`TSUKIYO_SIDE` (DP-3 ASUS 2560×1440, DP-1 LG portrait 1440×2560).
- **Colours, glass, font.**
  - Colours: Noctalia's wallpaper scheme at `~/.local/state/yoake/skwd-colors.json` (watch it, as
    `config/plugins-host/Commons/Color.qml` does; m3-monochrome greys).
  - Font: fontconfig `monospace` (FiraCode Nerd Font).
  - Animations: respect Noctalia's `shell.animation.enabled`/`speed`.
  - **Gotcha from Exposé:** a colour given as a role *name* and handed to Qt raw draws black. Resolve roles to hex
    before they reach QML colour properties.

## 3. Grow it out of the bar (the main design work)

What "grows out of the bar" means. This is my intent; use judgement on the details, and **show me before polishing**:

- **Joined to the bar.** Mission Control's surface starts at the bar's bottom edge, with no seam, and Noctalia's concave
  flared corners where it meets the bar (copy them from `card.luau`/Noctalia's attached panel; check
  `hyprctl layers` for `noctalia-attached-panel`). **The bar itself stays visible and undimmed** above it. Get the
  bar's height and insets from Noctalia's settings or `hyprctl layers` (on DP-3 the bar was `76 0 2408 48`), never a
  hard-coded 48.
- **Motion.** Open: the panel unfolds downward from the bar. The desktop-card row comes first, then the window spread
  fills in (the spread's thumbs can still fly from the windows' real positions, as they do now). Close: it folds back
  up into the bar. Keep the existing close-animation smoothness rules (anything that differs between thumb and real
  window at p=0 shows as a snap).
- **Size.** Your call, but propose it before building: a full-height panel under the bar that covers the screen below
  it, or a tall attached card with margins. Both monitors have the bar; DP-1 is portrait. It opens on every monitor
  as it did, or only on the focused one: ask me.
- **Glass match.** The bar is see-through (`background_opacity` ~0.45–0.6, blur drawn by `yoake/glass`, see
  `config/noctalia/plugins/glass` and `desk/rules.lua` for the layer order). Mission Control's panel has to read as the
  same piece of glass, with no colour step or dark line at the join. The Noctalia panel blur-seam notes in Claude's
  memory (`noctalia-panel-blur-seam.md`) explain the layer-order trap.
- **Tidy look** (this is why Exposé lost). Fewer, calmer elements: no connector names, no tiny glyphs, no dim near-black
  text, consistent radii and icon sizes. Light text on glass.

**Architecture: decide first and tell me.** Noctalia's Luau plugins can't show live window captures (no screencopy in
`shell/src/scripting`), so a pure Noctalia plugin would mean icons, not previews. Options I see:

- (a) Keep Mission Control in Quickshell, drawn as a top-anchored layer that visually attaches to the bar. This is
  probably the right one: it keeps the live previews and all the drag logic.
- (b) A Noctalia attached panel or plugin for the frame, with the Quickshell layer drawing only the previews inside. Two
  processes have to stay in step, so it's only worth it if (a) can't match the bar's look.
- (c) Native in `shell/` (C++). Very large; only if you find something that makes it cheap.

Write a short spec in `docs/specs/` with the chosen option, the size/motion choices, and the workspace-model decisions.
Get my OK, then build.

## Constraints

- **The live desktop is whatever `~/yoake` has checked out.** Work in a git worktree on a branch, test by running the
  daemon from the worktree, and open a PR. yoake's CLAUDE.md lets you merge right away, but **show me screenshots of
  open/close and get my OK on the look first**.
- Never open overlays to test while I'm typing. Take screenshots with `grim -o DP-3` (and `-o DP-1`), open and close
  over IPC, and close straight after.
- Find PIDs through `/proc/*/cmdline`, not `pgrep -f`/`pkill -f`, which match your own shell. Stop only processes
  you started.
- `tests/run.sh` before every commit. Extend `tests/` for the new pieces: the Lua `spaces_*` functions round-trip, and
  the launcher's syntax.
- No personal details in commits (home paths, e-mail): `tests/run.sh` checks for them.
- Don't run `kigae`/`hyprswap` switches or `skwd-daemon`.

## Done means

- Super+Tab opens Mission Control unfolding out of the bar on yoake, with live previews on NVIDIA. Every drag action
  works with linked and unlinked desktops. Close folds back into the bar with no flicker.
- Exposé is gone (code, pins, docs, keys, local checkout). Switch Magic is still there or removed, as I chose.
- `tests/run.sh` passes. README and specs are updated. A memory note says what changed.
