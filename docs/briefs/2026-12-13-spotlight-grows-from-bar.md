# Brief: make Spotlight grow out of the top bar

You are picking up work on **`~/yoake`** (github.com/Izuulo/yoake), my Noctalia 5.7 rice (Hyprland + the native C++
`noctalia` shell, Luau plugins). Read `docs/AGENT-BRIEF.md` §0 and §1 first (what Noctalia is, how to extend it, the
watch-outs), then `docs/specs/2026-12-13-spotlight-launcher-design.md`, then `config/noctalia/plugins/spotlight/layer.luau`.
Note that the brief says it is about tsukiyo/Caelestia in places. This task is **yoake only**.

## The goal

Spotlight (`yoake/spotlight`, my launcher on Super / Super+Space) currently opens as a floating card 22% down a
dimmed screen. I want it to **grow out of the top bar** instead: the card is attached to the bar's bottom edge and
expands downward from it, the way Noctalia's own attached panels (control centre, etc.) do. It should look like the bar
itself unfolded into a launcher, not like a separate window dropped on the screen.

**Everything it does stays exactly as it is.** Prefixes `=` `@` `>` `/` `!` `~` `?` and `,`, Top Hit and sections, the
preview pane, hover and click, ↑/↓/Enter/Ctrl+Enter/Escape through the `spotlight` submap, shortcuts in Settings →
Plugins → Spotlight, the `~` Tankobon face with its own submaps, the fresh-text-on-every-open behaviour, and Noctalia's
animation settings (`shell.animation.enabled` / `speed`). This is a **layout, shape and motion change** to the layer.
Don't touch the sources (`apps.luau`, `calc.luau`, ...), `rank.luau` or the keybinds' behaviour unless the new layout forces it.

## What "grows out of the bar" means (my intent; use judgement on details)

1. **Position.** The card's top edge sits on the bar's bottom edge, horizontally centred on the monitor (under the
   clock). Replace the `TOP = 22% of monitor height` gap with the bar's height.
2. **Joined to the bar.** No visible seam between bar and card. Aim for **concave flared corners** where the card meets
   the bar (as Noctalia's attached panels have), square at the top where it joins, rounded (radius 18) at the bottom.
   Look at how Noctalia draws its own attached panel first (`hyprctl layers` shows `noctalia-attached-panel`) and
   copy the look. If the `ui` API can't draw a flare, say so and propose the closest thing; don't fake it with a hack
   that breaks on another monitor.
3. **Motion.** Open: the card's height grows down from the bar edge (clipped, content fading in as it fills), not the
   current fade + 96% scale. Close: it folds back up into the bar. Keep the 180 ms OutQuart width/height follow for
   typing and the preview, and respect `ANIMATE` / `SPEED`.
4. **The dim.** The layer is `overlay` with `exclusive_zone = -1`, so it covers the bar today. The bar should **not be
   dimmed**: start the dim below the bar, or drop it for a lighter one, and your call after you've seen it. If the dim
   changes, keep `ignore_alpha` in `config/hypr/desk/rules.lua` just above its alpha (it is 0.32 for a 0x4d dim), or
   the whole screen blurs.
5. **Glass match.** The bar is `background_opacity = 0.45`, the card `surface/0.86` plus a blur layer rule, so a
   seam or colour step between them is likely. Fix it (adjust the card fill or the blur rule) so the two read as one
   piece of glass. Keep the 1 px outline only where it doesn't draw a line across the join.
6. **Multi-monitor.** The bar is on every monitor: DP-3 is 2560×1440 horizontal, DP-1 is the vertical 1440×2560. The
   layer opens on the focused one (`output = "focused"`). Get the bar's height and any inset from Noctalia
   (`noctalia.outputs()`, `noctalia.getSetting("bar.default...")`, or measure it from `hyprctl layers`: on DP-3
   the bar is `76 0 2408 48` in monitor coordinates). Don't hardcode 48 if a setting exists. Test on both monitors.

## Constraints

- **Layer, not panel.** The spec chose a full-screen layer because a Noctalia panel's width is fixed and layers get
  no keys. Check the plugin API once more (`/usr/share/doc/noctalia/`, `noctalia plugins --help`) in case an attached
  panel can now be resized and keyboard-driven; if one can, tell me before switching. Otherwise stay on the layer.
- `plugin_api = 60` (Noctalia 5.7.0 rejects 61). No patching or rebuilding Noctalia.
- A hidden layer has no runtime; `svc.luau` still shows it and enters the submap. Every close must still run
  `hl.dsp.submap("reset")`, and Ctrl+Super+Alt+R must still work from inside the submap.
- The Tankobon face (`face.luau`, `tkpanel.luau`) resizes the card by `Face.W` / `Face.H`; make sure it still grows out of
  the bar and its submaps still work.
- **The live desktop is whatever branch `~/yoake` has checked out** (`~/.config/hypr` and `~/.config/noctalia` link
  into it). Work on a branch, open a PR, don't merge without my OK. There's an unrelated uncommitted change in
  `config/hypr/desk/look.lua` (the groupbar font). It is mine: leave it, don't stash or commit it.
- No `kigae` commands on the real home. Don't run `skwd-daemon`.

## Doing it

1. Read the files above and look at `noctalia-attached-panel` and the bar on screen before designing. Tell me the plan
   in a few lines if it changes anything in "What it means" above.
2. Edit `layer.luau` (`paint`, `TOP`, the `retarget` height tweens, the card's shape and the open/close tweens) and
   `rules.lua` where needed.
3. Reload and look: `noctalia msg plugins ...` to reload the plugin, then `noctalia msg plugin yoake/spotlight:svc all open`.
   Take screenshots with whatever of `grim` / `spectacle` is installed: bar alone, just the bar open, typed text
   (`fire`), a prefix (`@`), a row selected with the preview, `~` (the Tankobon face), and mid-animation if you can
   catch it. Do this on **both** monitors. Look at them yourself and don't just assume they match the description.
4. `tests/run.sh` must pass (config validates with no warnings, `noctalia plugins lint`, `luau-analyze`, `spotlight_test.luau`).
   Add or extend tests only for logic you add (a pure sizing/geometry helper is testable; the drawing isn't).
5. Update `docs/specs/2026-12-13-spotlight-launcher-design.md` ("How it looks", "Opening") and `README.md` where
   they describe the card as "22% down", and add the screenshots to the PR.
6. Commit in small steps with messages that say what changed and why, push the branch, open the PR. Report back with
   what you checked on each monitor and anything you couldn't make match the brief.

## Done when

- Open it with Super: a card grows out of the bar's bottom edge with no seam, and the bar isn't dimmed.
- Typing, prefixes, preview, `~`, keyboard, mouse and Escape all behave as before. Closing leaves no stuck submap.
- It looks right on DP-3 and DP-1, and with `shell.animation.enabled = false`.
- `tests/run.sh` passes and the PR is open with screenshots.
