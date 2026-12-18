# Spotlight: timers, Lumen in the card, a card that keeps its width

Status: **built 2026-12-18**, checked on the desktop (screenshots over IPC, see below).

## What I asked for

- Set timers from Spotlight and see them in the top left of Noctalia's bar, as a native widget I can add.
- Lumen should answer in Spotlight's own window: the prompt wraps and the window grows, instead of a list opening
  under it and the answer going off to Lumen's window.
- Typing made the card grow a column on the right (the preview) with the real list on the left. Unless there's
  something worth showing there (quicklinks, actions), the card should keep its size and only grow when it has more to
  show. It felt tacked on.

## Timers

A plugin of its own, `config/noctalia/plugins/timers` (`yoake/timers`):

- `svc.luau`, the service: keeps the list in `timers.json` in its data folder (so timers outlive a shell restart; one
  that ran out while the shell was down rings on start), ticks once a second while one runs, and when one ends sends a
  notification and plays the freedesktop `alarm-clock-elapsed` sound (`canberra-gtk-play`). IPC: `add <seconds>
  [label]`, `cancel <id|all>`, `pause` / `resume` / `toggle <id>`. It shares the list with the widget and the panel
  through `noctalia.state` ("timers").
- `widget.luau`, `yoake/timers:timers`: a Noctalia bar widget (it's in the widget picker like any other): the soonest
  timer as a ring of how much has gone by and its countdown, `+N` for more; hidden while none runs. Hover lists them;
  click opens the panel; right-click pauses or resumes the soonest.
- `panel.luau`: each timer with its countdown, a progress bar, pause / resume and cancel.
- `store.luau`: the pure part (formatting, ordering, reading a hand-edited file safely).

Spotlight's side is a source, `spotlight/timers.luau`, in plain search (Spotlight Settings → Advanced can turn it
off): `timer 10m tea`, `tea 10m`, `25 min`, `timer 1h30m`, `timer 1.5h`, `timer 5` (minutes), `set a timer for 10
minutes`, `pasta in 12 minutes`, `timer half an hour`, `timer 3pm`, `timer at 3:30pm call`, `timer 15:30`. With the
word "timer" the row scores 0.98 (Top Hit); a bare length (`10m`) 0.8. `timer` alone lists the running ones from
`timers.json`: Enter pauses or resumes, Ctrl+Enter (or Ctrl+K → Cancel Timer) cancels. Starting one is `noctalia msg
plugin yoake/timers:svc all add …`, so the two plugins share no code.

The bar layout lives in `settings.toml` once Noctalia's Settings window has saved it (it wins over `config.toml`), so
the widget was added there too, after the workspaces; `config.toml` has it in `start` for a fresh state.

### The timer setter (`> Timer`)

Added the same day: a **Timer** action (`actions.luau`, so it has an alias, a hotkey and a favourite like any other)
whose Enter grows the card into a setter instead of running a command, the way `~` grows it into Tankobon's face
(`timerset.luau` holds the state and builds the body; `layer.luau`'s `renderTimer` draws it):

- One row, `HH : MM : SS`: three fields you type into, empty (placeholder `00`) when it opens, the cursor in
  hours. Tab moves hours → minutes → seconds → the bar (the timer's optional name) → hours; ← → move between the
  three fields (→ from seconds: the name; there ← → are the caret's again: a submap of its own, `spotlight-timer`,
  sends ← → to the card only while a field has the cursor); ↑ ↓ nudge the field you're in. Only digits count, two at most. The field you're in is lit. No presets, no chevrons, no list: the bar
  widget and its panel show the running timers. (A first version had big tiles with chevrons, presets and the
  running list; it was too busy.)
- The footer says what Enter will start ("Start 10 minutes · tea"). Enter starts it and closes; Esc goes back to the
  search. The submap is `spotlight-nested`, so Tab, ↑ ↓ and Esc reach the card. A hotkey on Timer opens Spotlight
  straight in the setter (`svc.luau`).

## Lumen in the card

`lumen ask <question>` (and `ask --in <id>` for a follow-up) prints JSON lines: `searching`, `sources`, `chunk`s,
`done` (the whole answer), `saved` (the chat's id). Spotlight runs it with `noctalia.runStream`, stderr folded into
stdout and the exit status printed last as `{"type":"exit"}` (runStream reports no exit), and `lumen.luau`'s pure
`apply` turns each line into the turn's state.

- `? question` shows just the bar (sparkles glyph) and a slim footer, no rows. The field turns multiline (Enter still
  submits) and the bar grows a line at a time, up to 6 lines, measured with `noctalia.ext.measureText`.
- Enter: the bar empties ("Lumen is answering…", then "Ask a follow-up…"), and under it the question, the status
  (Thinking / Searching the web / Reading N sources), then the answer as Markdown as it streams (redrawn at most every
  50 ms), and its sources by host. The card keeps the list's width and grows with the answer to 520 px, then scrolls
  (kept at the bottom). Its height only grows while the chat is open, so a streaming answer doesn't make it bob.
- In the chat: Enter with text asks a follow-up in the same chat; Enter on the empty bar copies the last answer and
  closes; Ctrl+Enter opens the chat in Lumen's window; Esc goes back to the search (a second Esc closes).
- The "Ask Lumen: …" fallback row under every search does the same; Ctrl+Enter on it still asks in Lumen's window.

## The card's width

The preview column only opens for a row with something more than its icon and title (`hasDetail`): a quicklink's
link, a snippet's text, a script's description, a Tankobon show. Once open it stays for that search, so moving
through rows doesn't make the card jump. Apps, windows, actions, files, calculator and timers keep the card the width
of its list. Ctrl+K's action column is unchanged. Settings → General → Preview still turns it off entirely.

## How it was checked

- `tests/run.sh`: `tests/timers_test.luau` (the parser, clock times, the store) and Lumen's event handling, quoting
  and the command line in `tests/spotlight_test.luau`; plugin lint; luau-analyze.
- On the desktop, over IPC (`… search all text …`, and a new `submit` event that presses Enter for scripted checks:
  `wtype` can't be used, since its virtual keyboard plugging in closes Spotlight): screenshots of `timer 10m tea`,
  `firefox` (no column), `gh` (a quicklink: the column), `timer` (the running ones), `? hi`, a two-line `?`
  question, and a streamed answer; a timer started from Spotlight in `timers.json`, the bar and the panel.
