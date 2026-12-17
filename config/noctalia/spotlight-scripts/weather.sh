#!/bin/sh
# @raycast.schemaVersion 1
# @raycast.title Weather
# @raycast.mode fullOutput
# @raycast.icon 🌦
# @raycast.packageName Web
# @raycast.argument1 { "type": "text", "placeholder": "City (blank: here)", "optional": true }
# @raycast.description Three days of weather from wttr.in.
curl -fsS --max-time 10 "https://wttr.in/$(printf %s "$1" | sed 's/ /+/g')?T&n&2" || echo "wttr.in didn't answer"
