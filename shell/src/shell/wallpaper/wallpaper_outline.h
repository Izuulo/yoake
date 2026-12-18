#pragma once

// yoake: the Outline wallpaper transition's maps (shell/YOAKE.md, "Outline wallpaper transition").
//
// The transition needs two maps of the new picture (its subject's outline, see
// shell/render/programs/wallpaper_outline_program.h) and a colour for the line. Noctalia can't find a picture's
// subject itself, so a command does: $NOCTALIA_WALLPAPER_OUTLINE_COMMAND, run with the picture's path appended, prints
// one line `FIELD<TAB>LINE<TAB>#rrggbb` (the two maps as image files, and the line's colour, optional). Without the
// variable the Outline transition is a plain fade.

#include "render/core/color.h"
#include "render/core/shared_texture_cache.h"

#include <chrono>
#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <unordered_map>
#include <unordered_set>

class RenderBackend;
struct TransitionParams;

class WallpaperOutlineMaps {
public:
  enum class Status : std::uint8_t {
    Ready,   // the maps are on the GPU: fill() the params
    Pending, // the command runs or the maps upload: onReady(path) follows
    Failed,  // no maps for this picture (play another transition)
  };

  // The command, or empty when the variable isn't set.
  static std::string command();

  WallpaperOutlineMaps(
      SharedTextureCache& cache, RenderBackend* backend, std::function<void(const std::string& path)> onReady
  );
  ~WallpaperOutlineMaps();
  WallpaperOutlineMaps(const WallpaperOutlineMaps&) = delete;
  WallpaperOutlineMaps& operator=(const WallpaperOutlineMaps&) = delete;

  // Starts the command for PATH unless it has run (a failure is retried after a while). Pictures not in KEEP may be
  // dropped to make room.
  Status request(const std::string& path, const std::unordered_set<std::string>& keep);
  // Writes PATH's maps into PARAMS; false unless PATH is Ready.
  bool fill(const std::string& path, TransitionParams& params) const;

private:
  enum class State : std::uint8_t {
    Running,
    Loading,
    Ready,
    Failed,
  };
  struct Entry {
    State state = State::Running;
    SharedTextureCache::Lease field;
    SharedTextureCache::Lease line;
    Color ink = rgba(1.0F, 1.0F, 1.0F, 1.0F);
    std::uint64_t lastUse = 0;
    std::chrono::steady_clock::time_point failedAt;
  };

  void onCommandDone(const std::string& path, bool ok, const std::string& out);
  void onTextureChanged(const std::string& path);
  void fail(const std::string& path, Entry& entry);
  void trim(const std::unordered_set<std::string>& keep);

  SharedTextureCache& m_cache;
  RenderBackend* m_backend = nullptr;
  std::function<void(const std::string&)> m_onReady;
  std::unordered_map<std::string, Entry> m_entries;
  std::uint64_t m_useCounter = 0;
  std::shared_ptr<int> m_alive = std::make_shared<int>(0);
};
