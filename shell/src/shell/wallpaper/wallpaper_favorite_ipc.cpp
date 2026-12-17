#include "shell/wallpaper/wallpaper_favorite_ipc.h"

#include "cli/schema_msg.h"
#include "config/config_service.h"
#include "ipc/ipc_service.h"
#include "util/file_utils.h"
#include "util/string_utils.h"

#include <filesystem>
#include <string>
#include <system_error>

void registerWallpaperFavoriteIpc(IpcService& ipc, ConfigService* config) {
  const IpcService::HandlerOptions hidden{.actionEditorVisibility = IpcService::ActionEditorVisibility::Hidden};

  ipc.bind(
      noctalia::cli::msg::wallpaperFavorites,
      [config](const std::string& /*args*/) -> std::string {
        if (config == nullptr) {
          return "error: config service not initialized\n";
        }
        std::string out;
        for (const auto& favorite : config->wallpaperFavorites()) {
          out += favorite.path;
          out.push_back('\n');
        }
        return out;
      },
      hidden
  );

  ipc.bind(
      noctalia::cli::msg::wallpaperFavorite,
      [config](const std::string& args) -> std::string {
        if (config == nullptr) {
          return "error: config service not initialized\n";
        }
        constexpr const char* kUsage = "error: usage: wallpaper-favorite <on|off|toggle> <path>\n";
        const std::string trimmed = StringUtils::trim(args);
        const auto space = trimmed.find_first_of(" \t");
        if (space == std::string::npos) {
          return kUsage;
        }
        const std::string mode = trimmed.substr(0, space);
        const std::string path = FileUtils::normalizeWallpaperPath(StringUtils::trim(trimmed.substr(space + 1)));
        if (path.empty() || !path.starts_with('/')) {
          return "error: path must be absolute\n";
        }

        const bool isFavorite = config->isWallpaperFavorite(path);
        bool want = false;
        if (mode == "on") {
          want = true;
        } else if (mode == "off") {
          want = false;
        } else if (mode == "toggle") {
          want = !isFavorite;
        } else {
          return kUsage;
        }

        if (want && !isFavorite) {
          std::error_code ec;
          if (!std::filesystem::is_regular_file(path, ec)) {
            return "error: path does not exist or is not a regular file\n";
          }
          config->setWallpaperFavorite(path);
          if (!config->isWallpaperFavorite(path)) {
            return "error: favorites can't be saved (no settings file)\n";
          }
        } else if (!want && isFavorite) {
          config->removeWallpaperFavorite(path);
        }
        return want ? "on\n" : "off\n";
      },
      hidden
  );
}
