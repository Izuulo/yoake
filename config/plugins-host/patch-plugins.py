#!/usr/bin/env python3
"""Idempotent fixes applied to the Omarchy plugins this host runs (from batou-shell's, minus its look patches).

1. Qt 6.12's QtQuick exports its own `Color` singleton, which shadows the qs.Commons `Color` for unqualified uses.
   Qualify them as `Commons.Color`.
2. Paths: the plugins hard-code ~/.config/omarchy (their settings and checkouts) and Omarchy's wallpaper link.
   yoake keeps both in its own folder (OMARCHY_CONFIG_DIR, set by config/hypr/scripts/plugins-host), so another
   desktop that owns ~/.config/omarchy (batou-shell) is never touched, and the wallpaper is Noctalia's
   (EXPOSE_BACKGROUND).

Each entry replaces an exact snippet: one that already carries the new text is skipped, one whose old text is gone is
reported (upstream changed it: look at the file and adapt the entry), and the script exits 1.

  patch-plugins.py [PLUGINS_DIR]     default: $OMARCHY_CONFIG_DIR/plugins, else this folder's omarchy/plugins
  patch-plugins.py --check [DIR]     change nothing; exit 1 if a patch is missing or can't apply
"""
import os, re, sys
from pathlib import Path

args = [a for a in sys.argv[1:] if a != '--check']
check = '--check' in sys.argv[1:]
here = Path(__file__).resolve().parent
root = Path(args[0]) if args else Path(os.environ.get('OMARCHY_CONFIG_DIR') or here / 'omarchy') / 'plugins'

SM = 'renanmt.switch-magic'
EX = 'expose.window-overview'
failed = 0
pending = 0


def write(path, text, why):
    global pending
    if check:
        print('would patch', path, f'({why})')
        pending += 1
    else:
        path.write_text(text)
        print('patched', path, f'({why})')


# ---------------------------------------------------------------- 1. Color
pattern = re.compile(r'(?<![.\w])Color\.')
for plugin in (EX, SM):
    for path in (root / plugin).rglob('*.qml'):
        if '/tests/' in str(path):
            continue
        text = path.read_text()
        if 'import qs.Commons' not in text or not pattern.search(text):
            continue
        new = pattern.sub('Commons.Color.', text)
        if not re.search(r'^import qs\.Commons as Commons\s*$', new, re.M):
            new = re.sub(r'^(import qs\.Commons\s*)$', r'\1\nimport qs.Commons as Commons', new, count=1, flags=re.M)
        write(path, new, 'Color')

# ---------------------------------------------------------------- 2. paths
CFG = '(Quickshell.env("OMARCHY_CONFIG_DIR") || (Quickshell.env("HOME") + "/.config/omarchy"))'
PATCHES = [
    (EX, 'Overview.qml',
     '(Quickshell.env("HOME") + "/.config/omarchy/plugins/" + root.pluginId))',
     '(' + CFG + ' + "/plugins/" + root.pluginId)) /* yoake */'),
    (EX, 'Overview.qml',
     'path: Quickshell.env("HOME") + "/.config/omarchy/shell.json"',
     'path: ' + CFG + ' + "/shell.json" /* yoake */'),
    (SM, 'SwitchMagic.qml',
     'path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/shell.json"',
     'path: ' + CFG + ' + "/shell.json" /* yoake */'),
    (EX, 'WallpaperSource.qml',
     'property string backgroundLink: Quickshell.env("HOME") + "/.local/state/omarchy/current/background"',
     'property string backgroundLink: Quickshell.env("EXPOSE_BACKGROUND") || (Quickshell.env("HOME") + "/.local/state/omarchy/current/background") /* yoake */'),
    # Look: a Nerd Font magnifier instead of the tiny ⌕, in the muted text colour (batou-shell does the same)
    (EX, 'Overview.qml',
     '''                                text: "⌕"
                                textFormat: Text.PlainText
                                color: Commons.Color.menu.text''',
     '''                                text: String.fromCodePoint(0xF002) /* yoake */
                                textFormat: Text.PlainText
                                color: Commons.Color.muted'''),
    # Display tiles: "ASUS" / "LG" (EXPOSE_DISPLAY_LABELS, "DP-3=ASUS;DP-1=LG", from scripts/plugins-host) instead of
    # the connector names
    (EX, 'WorkspaceStrip.qml',
     'import QtQuick.Effects\n',
     'import QtQuick.Effects\nimport Quickshell /* yoake */\n'),
    (EX, 'WorkspaceStrip.qml',
     'text: displayTile.modelData.name\n',
     'text: ((";" + (Quickshell.env("EXPOSE_DISPLAY_LABELS") || "") + ";").match(new RegExp(";" + displayTile.modelData.name + "=([^;]+);")) || [0, displayTile.modelData.name])[1] /* yoake */\n'),
]

for plugin, rel, old, new in PATCHES:
    path = root / plugin / rel
    if not path.exists():
        print('missing', path, file=sys.stderr); failed += 1; continue
    text = path.read_text()
    if new in text:
        continue
    if old not in text:
        print('NOT FOUND in', path, '->', old.strip().splitlines()[0][:70], file=sys.stderr)
        failed += 1
        continue
    write(path, text.replace(old, new, 1), 'yoake')

# Anything still pointing at ~/.config/omarchy is a path upstream added since: report it.
for plugin in (EX, SM):
    for path in list((root / plugin).rglob('*.qml')) + list((root / plugin).rglob('*.js')):
        if '/tests/' in str(path):
            continue
        for line in path.read_text().splitlines():
            if '/.config/omarchy' in line and '/* yoake */' not in line and not line.strip().startswith('//'):
                print('unpatched omarchy path in', path, '->', line.strip()[:90], file=sys.stderr)
                failed += 1

sys.exit(1 if failed or pending else 0)
