# Spotlight's apps (apps.luau): keeps only what desktop.luau reads from each .desktop file, so Luau never parses whole
# files (that ran past Noctalia's CPU budget for one callback). Run inside an applications folder on "./"-relative
# paths: each file comes out as \036 (record separator), its path inside the folder, a newline, then its group headers
# and the unlocalised [Desktop Entry] keys desktop.luau uses. CRLF line ends and a leading BOM are removed first.
{ sub(/\r$/, "") }
FNR == 1 { sub(/^\357\273\277/, ""); printf "\036%s\n", substr(FILENAME, 3); g = "" }
/^\[.*\][ \t]*$/ { g = $0; sub(/[ \t]*$/, "", g); print g; next }
g == "[Desktop Entry]" && /^(Type|Name|GenericName|Keywords|Icon|NoDisplay|Hidden|OnlyShowIn|NotShowIn)[ \t]*=/ { print }
