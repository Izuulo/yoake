#pragma once

class ConfigService;
class IpcService;

// yoake: `noctalia msg wallpaper-favorites` and `wallpaper-favorite <on|off|toggle> <path>`, so another wallpaper
// picker can share the favorites of Noctalia's (the same list, in settings.toml).
void registerWallpaperFavoriteIpc(IpcService& ipc, ConfigService* config);
