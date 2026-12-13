#!/usr/bin/env bash
# Spotlight's desktop-keys.awk (config/noctalia/plugins/spotlight): fixture .desktop files in, the kept lines out.
# Covers a BOM, CRLF line ends, a localised Name[de] before Name, and an action group before [Desktop Entry].
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/kde"
printf '\357\273\277[Desktop Entry]\nType=Application\nName=Bom\nIcon=bom\nExec=bom\n' > "$T/bom.desktop"
printf '[Desktop Entry]\r\nType=Application\r\nName=Crlf\r\nGenericName=Line ends\r\nComment=dropped\r\n' > "$T/crlf.desktop"
printf '[Desktop Entry]\nName[de]=Lokal\nName=Local\nType=Application\nKeywords=a;b;\n' > "$T/kde/local.desktop"
printf '[Desktop Action new]\nName=New window\n\n[Desktop Entry]\nType=Application\nName=Actions\nNoDisplay=false\n' > "$T/act.desktop"
got=$(cd "$T" && for f in ./bom.desktop ./crlf.desktop ./kde/local.desktop ./act.desktop; do
          awk -f "$R/config/noctalia/plugins/spotlight/desktop-keys.awk" "$f"; done | tr '\036' '|')
want='|bom.desktop
[Desktop Entry]
Type=Application
Name=Bom
Icon=bom
|crlf.desktop
[Desktop Entry]
Type=Application
Name=Crlf
GenericName=Line ends
|kde/local.desktop
[Desktop Entry]
Name=Local
Type=Application
Keywords=a;b;
|act.desktop
[Desktop Action new]
[Desktop Entry]
Type=Application
Name=Actions
NoDisplay=false'
if [ "$got" != "$want" ]; then
    echo "FAIL: desktop-keys.awk"; diff <(printf '%s\n' "$want") <(printf '%s\n' "$got"); exit 1
fi
printf '%s' "$got" | grep -q $'\r' && { echo "FAIL: desktop-keys.awk kept a \\r"; exit 1; }
echo OK
