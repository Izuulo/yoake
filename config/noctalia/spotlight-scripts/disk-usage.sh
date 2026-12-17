#!/bin/sh
# @raycast.schemaVersion 1
# @raycast.title Disk Usage
# @raycast.mode fullOutput
# @raycast.icon 💾
# @raycast.packageName System
df -h -x tmpfs -x devtmpfs -x efivarfs 2>/dev/null || df -h
