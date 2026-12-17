#!/bin/sh
# @raycast.schemaVersion 1
# @raycast.title Kill Process
# @raycast.mode compact
# @raycast.icon 💀
# @raycast.packageName System
# @raycast.argument1 { "type": "text", "placeholder": "Process name" }
# @raycast.needsConfirmation true
pkill -x -- "$1" && echo "Stopped $1" || { echo "No process called $1"; exit 1; }
