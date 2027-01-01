# yoake

yoake is my second desktop: Hyprland with **its own build of the Noctalia shell**, switched to and from with kigae
(tsukiyo, the Caelestia desktop, is the other one). It has four parts:

- **The shell, `shell/`:** upstream Noctalia (C++, Wayland, OpenGL ES) as a squashed git subtree, plus small yoake
  tweaks. It is kept up to date with upstream's releases. The tweaks are listed in `shell/YOAKE.md`.
- **The login screen after yoake, `greeter/`:** upstream Noctalia Greeter as a squashed git subtree, plus yoake's
  lock-screen layout (`greeter/YOAKE.md`); same rules as `shell/`. `tools/greeter-setup` sets up which login screen
  greetd shows (`config/greeter/`).
- **The rice, `config/`:** Hyprland's Lua config (`config/hypr/`), Noctalia's hand-written config
  (`config/noctalia/config.toml`), yoake's Luau plugins (`config/noctalia/plugins/`), templates and scripts.
  `config/home/` mirrors `~`: files `install.sh` copies in where there are none (cursor theme, KDE colours, desktop
  entries). `config/udev/` has the keyboards' rules. The live copies of both are separate files, so change both.
- **The apps, `apps/`:** `apps/lumen/` is Lumen (Tauri + Svelte), the AI search behind Spotlight's `?`; `apps/luciole/`
  is the glass patch for the Luciole file manager, whose source is cloned and built by `tools/luciole-build`.

Background and history: `README.md`, `docs/AGENT-BRIEF.md` (the original brief), `docs/specs/`, `docs/briefs/`.

## The desktop is live

`~/.config/hypr` and `~/.config/noctalia` link into this checkout, so **whatever branch is checked out is the running
desktop**. Hyprland's config reloads on save. The shell runs `~/.local/opt/noctalia-yoake/bin/noctalia` (built from
`shell/`); `config/noctalia/bin/noctalia` (first on PATH in this Hyprland) picks it, or `/usr/bin/noctalia` if it
isn't built.

- **Restart the shell** only through Hyprland, so it gets the session's environment (never launch it from your own
  shell: it would inherit your PATH):
  `hyprctl dispatch 'hl.dsp.exec_cmd("pkill -x noctalia; sleep 0.5; noctalia")'`.
  The bar blinks; wallsync waits up to 15 s for Noctalia to come back. Hyprland's config is Lua: plain
  `hyprctl dispatch exec …` doesn't work.
- **Don't open panels to test while I'm typing.** Most panels take the keyboard (exclusive focus), so my keystrokes
  land in them. Take screenshots with `grim -o DP-3`, and test logic from the command line where you can.
- Never run `skwd-daemon` bare, and never stash/reset `~/tsukiyo` (it holds uncommitted work).

## Where a change goes

Prefer the lightest layer that can do it:

1. `config/noctalia/config.toml`: Noctalia settings. Validate with `noctalia config validate config/noctalia/config.toml`;
   any `WARN` fails `tests/run.sh` and kigae's check. A key only yoake's build knows would warn under the packaged
   Noctalia, so a tweak's switch goes in an environment variable set in `config/noctalia/bin/noctalia` instead.
2. Luau plugins in `config/noctalia/plugins/` (lint: `noctalia plugins lint config/noctalia/plugins`).
3. Hyprland (`config/hypr/`), IPC binds (`noctalia msg …`), scripts (`config/hypr/scripts/`).
4. **The shell itself (`shell/`)**, when the above can't reach it (native panels, the bar, the lock screen, rendering).
   Keep each change small, in upstream's style (`shell/CONTRIBUTING.md`, `shell/ARCHITECTURE.md`), with no yoake
   paths or names hard-coded: yoake-specific behaviour comes in through an environment variable or a command, as the
   wallpaper trash does. Put yoake's code in files of its own and give upstream's files only one-line hooks, so
   upstream merges rarely conflict (`shell/YOAKE.md` says how). Add the change to `shell/YOAKE.md`. Commit shell
   changes separately from rice changes, with upstream-style messages (`feat(wallpaper): …`). The fork is permanent:
   nothing is offered upstream.

## Commands

```sh
tests/run.sh                 # before every commit: config, Lua, wallsync, plugins, Luau tests, personal details
tools/shell-build            # build shell/ and install it (incremental; the first build takes ~10 min)
tools/shell-build --test     # Noctalia's own unit tests (debug build in shell/build-test)
tools/shell-build --status   # is the installed build (and the running shell) this checkout's shell/?
tools/shell-check [--unit]   # after a build + restart: yoake's tweaks still work (shell/YOAKE.md's scriptable checks)
tools/shell-diff [--stat]    # yoake's changes to upstream Noctalia
tools/shell-update --check   # shell/'s version vs upstream's newest release
tools/shell-update [vX.Y.Z]  # merge a newer upstream release into shell/ (newest by default)
tools/shell-autoupdate       # the daily timer's job: merge, build, test and open the PR (--install / --uninstall the timer)
tools/greeter-build [--status] # build greeter/ and install it into /opt (sudo; the next login screen uses it)
tools/greeter-preview        # screenshot of the login screen, headless (no logout, nothing opens)
tools/greeter-diff, tools/greeter-update [--check]   # like the shell-* ones, for greeter/
tools/luciole-build          # patched Luciole into ~/.local (--no-install: build only)
apps/lumen/scripts/lumen-install   # Lumen into ~/.local; its tests: npm test and cargo test in apps/lumen
hyprctl reload && hyprctl configerrors   # after editing config/hypr/
```

## Keeping up with upstream

Upstream releases every few days. A daily timer (`tools/shell-autoupdate --install`) does the unattended half: a PR
`Update shell/ to Noctalia vX.Y.Z` that merged, built and passed the tests, or a notification about a conflict, left in
`~/.cache/yoake/shell-update`. `tools/shell-update` merges a release into `shell/` with `git subtree pull --squash`
on a branch of its own (`shell-update-vX.Y.Z`). Conflicts are normal merge conflicts in yoake's changed files (see
`tools/shell-diff --stat`): keep upstream's new code and re-apply yoake's change on top. Then `tools/shell-build`,
restart the shell, `tools/shell-check`, run through the checks it leaves for the eyes, `tests/run.sh`, and open the
PR. Never edit `shell/` to "fix" upstream code for any other reason than a yoake change; an upstream bug that bites
yoake is fixed here as a yoake change (listed in `shell/YOAKE.md`, like the lock-screen one), nowhere else.

## Git

- Work on a branch, open a PR on github.com/Izuulo/yoake, and merge it right away (no need to ask).
- Commits that touch `shell/` (or `greeter/`) and commits that touch the rice stay separate.
- Don't commit personal details (home paths, e-mail, LAN addresses); `tests/run.sh` checks yoake's files and yoake's
  diff to `shell/`.

## Taste

- Use Noctalia's own settings for the look; don't copy tsukiyo's.
- The bar is see-through to the windows under it (no xray).
- Never resize fullscreen windows to make room for shell UI; draw over them.
