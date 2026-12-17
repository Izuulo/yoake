#pragma once

// yoake: msg commands that upstream Noctalia doesn't have (see YOAKE.md). Included by schema_msg.h; the commands are
// listed in its kMsgSubcommands.

#include "cli/schema.h"

#include <array>
#include <string_view>

namespace noctalia::cli {

  inline constexpr std::array<std::string_view, 3> kMsgWallpaperFavoriteModeChoices{"on", "off", "toggle"};
  inline constexpr std::array kMsgWallpaperFavoritePositionals{
      Positional{"mode", {}, kMsgWallpaperFavoriteModeChoices, true, false, false},
      Positional{"path", {}, {}, true, false, true},
  };

  namespace msg {

    inline constexpr Command wallpaperFavorite{
        "wallpaper-favorite",
        "Add, remove or toggle a favorite wallpaper (persisted); prints on or off",
        {},
        {},
        {},
        kMsgWallpaperFavoritePositionals,
        {},
        false
    };
    inline constexpr Command wallpaperFavorites{
        "wallpaper-favorites", "Print the favorite wallpapers' paths, one per line", {}, {}, {}, {}, {}, false
    };

  } // namespace msg

} // namespace noctalia::cli
