# Claude usage rings in the bar

Status: **built 2026-12-13** (brief item 4). The panel reset line uses `on_surface_variant/0.7` (Noctalia deprecated `outline`).

## What I want

Two small rings in the Noctalia bar for Claude Code's rate limits: one for the **5 hour window**, one for the
**weekly** window. They show the same numbers as tsukiyo's `claudeLimits` bar entry, but they look like Noctalia's
widgets, not a copy of Caelestia's.

- **Where:** right side of the bar, the first item there (before `media`).
- **Hover:** a tooltip with both windows, the used percentage and when each one resets, e.g.
  `5 hour: 8% · resets in 2h 10m` / `Weekly: 17% · resets in 4d 3h`.
- **Click:** a small panel attached to the bar, like tsukiyo's popout: a title, then per window a label, the
  percentage, a progress bar and "Resets in …" (or "Window reset").

## Where the numbers come from

Same source as tsukiyo (`~/tsukiyo/shell/services/ClaudeLimits.qml`): Claude Code passes its rate limits to the
statusline, and ari keeps the newest copy per session in
`${XDG_STATE_HOME:-~/.local/state}/ari/sessions/<id>/usage.json`. The newest file wins. The part that matters:

```json
"rate_limits": {
  "five_hour": { "used_percentage": 8,  "resets_at": 1797190200 },
  "seven_day": { "used_percentage": 17, "resets_at": 1797642000 }
}
```

`used_percentage` is 0–100 and `resets_at` is unix seconds. The numbers only move while a Claude Code session is
running. Otherwise they stay at the last value ari saw.

Rules, the same as tsukiyo's:
- A window whose `resets_at` has passed counts as **0%** until a session reports again.
- No file, or no `rate_limits` in it: no data. The rings show empty and dimmed, the tooltip and panel say
  "No Claude Code session has reported yet."
- A file that doesn't parse leaves the last good numbers in place.

Nothing is written anywhere. The plugin only reads ari's files, so it can't leak into tsukiyo (§4 of the brief).

## How it's built: a local plugin, `yoake/claude`

Like the other yoake plugins: `config/noctalia/plugins/claude/`, installed as a path source, enabled in
`config.toml` **and** with `noctalia msg plugins enable yoake/claude` (settings.toml's list wins).

```
plugins/claude/
  plugin.toml      widget "rings" + panel "limits"
  limits.luau      shared: read the newest usage.json, parse, the 0%-after-reset rule, countdown text
  widget.luau      the two rings + tooltip; click toggles the panel
  panel.luau       the detail panel
```

- **plugin.toml:** a `[[widget]]` entry `rings` (`entry = "widget.luau"`) and a `[[panel]]` entry `limits`
  (`placement = "attached"`, `height = "content"` with a `max_height`, `keyboard_focus = "none"`). The bar entry in
  `config.toml` becomes `end = ["yoake/claude:rings", "media", …]`.
- **Reading:** every **5 s** (the widget's `update()`, interval set from the script) it runs the same one-liner as
  tsukiyo through `noctalia.runAsync`: `ls -t …/ari/sessions/*/usage.json | head -n1` and `cat` it. Luau can't list
  a directory, so the shell does that part. Only the latest answer is used (a sequence number, like the Tankobon
  panel).
- **Rings:** two `ui.ring` side by side in a `ui.row` (the bar is horizontal), sized to the bar's other icons, with a
  thin stroke. 5 hour on the left, weekly on the right. If the bar is ever vertical (`widget.isVertical()`), they
  stack in a `ui.column` like tsukiyo.
- **Colours: Noctalia's own roles.** 5 hour uses `primary` and weekly uses `tertiary`. The track is the same role, faint.
  At **90% or more** a ring turns `error`. tsukiyo also has an amber step at 75%, but Noctalia's palette has no
  warning colour, so there's no 75% step here. Ask me if you want one.
- **Tooltip:** `widget.setTooltip(...)` with the two lines above, refreshed on each read and once a minute for the
  countdown.
- **Panel:** `ui.label` title "Claude limits", then per window a row (label left, `NN%` right), a `ui.progress` bar
  with the same colour rules, and the reset line. When there's no data, the empty-state sentence. The panel reads
  `limits.luau` itself when it opens, so it doesn't wait up to 5 s.

## Testing

- `tests/run.sh`: the new plugin passes `noctalia plugins lint`, config validate stays clean.
- `limits.luau` gets a few fixed cases (a normal file, a window past `resets_at`, no `rate_limits`, broken JSON,
  countdown text for minutes / hours / days), if the plugin tests can load a module without the shell. If they can't,
  I'll check those cases by hand with a fake `XDG_STATE_HOME`.
- Live: restart Noctalia, screenshot the bar (rings visible, sane values next to `ari`'s statusline), hover for the
  tooltip, click for the panel, and screenshot both. Then point `XDG_STATE_HOME` at an empty folder in a nested run
  to see the dimmed no-data state.

## Not in this

- No dashboard copy of the rings (tsukiyo's `ClaudeRings` on the dashboard). That can come later if I want it.
- No notifications when a limit gets close.
- No reading of Anthropic's API directly. ari's file is the only source.
