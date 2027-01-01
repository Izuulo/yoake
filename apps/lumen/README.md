# Lumen

A desktop AI search app: ask a question, Lumen searches the web with Perplexity Search and writes a cited answer through the Perplexity Orchestrator (any model your key can call).
It needs one key: a Perplexity API key, saved in the system keyring or set as `PERPLEXITY_API_KEY`.
The window is frosted glass that follows your kitty colours live.

## Run it

Needs Rust, Node + npm, `cargo install tauri-cli`, and webkit2gtk-4.1.

```bash
scripts/lumen-dev
```

## Install

Builds a release binary and adds Lumen to your app launcher (`~/.local/bin`, `~/.local/share`):

```bash
scripts/lumen-install
```

`scripts/lumen-install --uninstall` removes it. To change the icon, run `scripts/lumen-icon path/to/icon.png` and install again.

## Spotlight

yoake's Spotlight asks Lumen itself (`?` and a question; `config/noctalia/plugins/spotlight/lumen.luau`), no setup needed.

For tsukiyo's Quickshell Spotlight, `scripts/lumen-install` links the plugin into
`~/.config/quickshell/spotlight/plugins/lumen`, unless a working link is there already. Restart Spotlight once
(`qs kill -c spotlight; qs -c spotlight -d -n`), then:

- `?` and a question answers it right in Spotlight. Without the `?`, an "Ask Lumen" row sits near the bottom.
- Enter answers in Spotlight. Ctrl+Enter (on the row or the answer) opens it in the Lumen window.
- Every question is a normal Lumen chat, in the sidebar, the Ctrl+K palette and Stats.

Other launchers can use the same commands:

- `lumen ask <question>` prints the answer as JSON lines (`searching`, `sources`, `chunk`, `done` or `error`, then `saved`) and saves the chat.
- `lumen open <id>`, `lumen open --ask <question>` and `lumen open --settings` show things in the running window.

Spotlight needs two small hooks in its `shell.qml`: `openFace(id, arg)` and Ctrl on activate.

## Glass check

Hyprland blurs anything behind see-through windows, so Lumen only has to be transparent.
Tested on Hyprland with WebKitGTK 2.54: transparent and blurred with no GPU env vars.
If the window turns blank or white on another machine, see the fallbacks in `scripts/lumen-dev`.

## Status

Glass shell, live kitty theme, Perplexity search and answers, history sidebar and Ctrl+K palette, settings and stats are in.
A real CSP, a model and Fast/Deep picker in the question box, file attachments, a personality prompt and a full-page Settings screen with window opacity are in. Next: Tankobon themes and the remaining error lines.
