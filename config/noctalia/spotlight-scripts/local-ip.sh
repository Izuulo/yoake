#!/bin/sh
# @raycast.schemaVersion 1
# @raycast.title Copy Local IP Address
# @raycast.mode compact
# @raycast.icon 🌐
# @raycast.packageName Network
# @raycast.description The address this machine has on the LAN, copied to the clipboard.
ip=$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p')
[ -n "$ip" ] || { echo "No network"; exit 1; }
printf %s "$ip" | wl-copy 2>/dev/null
echo "$ip (copied)"
