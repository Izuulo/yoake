#pragma once

#include "shell/wallpaper/panel/wallpaper_scanner.h"

#include <string>
#include <vector>

// $NOCTALIA_WALLPAPER_INFO_COMMAND (a shell command, given the scanned folder as its last word) describes entries
// that stand for something else, e.g. a still of a video. It prints one line per such file, tab-separated: the
// file's path, a glyph name for a badge on its tile, and the file "Open containing folder" should show. Empty or
// missing fields are left alone; files it doesn't print are plain wallpapers. Runs on the scan thread.
void applyWallpaperEntryInfo(const std::string& dir, std::vector<WallpaperEntry>& entries);
