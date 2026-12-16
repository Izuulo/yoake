#include "shell/wallpaper/panel/wallpaper_entry_info.h"

#include "core/log.h"
#include "system/process.h"
#include "util/string_utils.h"

#include <chrono>
#include <cstdlib>
#include <string_view>
#include <unordered_map>

namespace {

  constexpr Logger kLog("wp-scan");

} // namespace

void applyWallpaperEntryInfo(const std::string& dir, std::vector<WallpaperEntry>& entries) {
  const char* command = std::getenv("NOCTALIA_WALLPAPER_INFO_COMMAND");
  if (command == nullptr || *command == '\0' || entries.empty()) {
    return;
  }

  process::RunOptions options;
  options.timeout = std::chrono::seconds(5);
  options.maxOutputBytes = 4 * 1024 * 1024;
  const process::RunResult result =
      process::runSync(std::string(command) + " " + StringUtils::shellQuote(dir), options);
  if (!result) {
    kLog.warn(
        "wallpaper info command failed (exit {}): {}", result.exitCode,
        result.timedOut ? std::string_view("timed out") : StringUtils::trimView(result.err)
    );
    return;
  }

  std::unordered_map<std::string, WallpaperEntry*> byPath;
  byPath.reserve(entries.size());
  for (auto& entry : entries) {
    if (!entry.isDir) {
      byPath.emplace(entry.absPath.string(), &entry);
    }
  }

  std::string_view rest = result.out;
  while (!rest.empty()) {
    const std::size_t eol = rest.find('\n');
    std::string_view line = rest.substr(0, eol);
    rest = eol == std::string_view::npos ? std::string_view{} : rest.substr(eol + 1);

    const std::size_t tab1 = line.find('\t');
    const auto it = byPath.find(std::string(line.substr(0, tab1)));
    if (tab1 == std::string_view::npos || it == byPath.end()) {
      continue;
    }
    line.remove_prefix(tab1 + 1);
    const std::size_t tab2 = line.find('\t');
    const std::string_view glyph = StringUtils::trimView(line.substr(0, tab2));
    const std::string_view reveal =
        tab2 == std::string_view::npos ? std::string_view{} : StringUtils::trimView(line.substr(tab2 + 1));
    it->second->badgeGlyph = std::string(glyph);
    if (!reveal.empty()) {
      it->second->revealPath = std::filesystem::path(reveal);
    }
  }
}
