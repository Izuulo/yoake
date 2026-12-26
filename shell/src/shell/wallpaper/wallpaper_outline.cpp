// yoake: the Outline wallpaper transition (shell/YOAKE.md, "Outline wallpaper transition"): its maps, and the
// Wallpaper methods that wait for them before an Outline change starts.

#include "shell/wallpaper/wallpaper_outline.h"

#include "config/config_service.h"
#include "config/config_types.h"
#include "core/deferred_call.h"
#include "core/log.h"
#include "core/random.h"
#include "render/render_context.h"
#include "shell/render/wallpaper_types.h"
#include "shell/wallpaper/wallpaper.h"
#include "shell/wallpaper/wallpaper_instance.h"
#include "system/process.h"
#include "util/string_utils.h"

#include <algorithm>
#include <cstdlib>
#include <optional>
#include <string_view>
#include <utility>
#include <vector>

namespace {

  constexpr Logger kLog("wallpaper");

  // Finding a subject the first time can take a while (a cut-out on the GPU); the old wallpaper stays up meanwhile.
  constexpr auto kCommandTimeout = std::chrono::seconds(30);
  constexpr auto kRetryFailedAfter = std::chrono::seconds(20);
  constexpr std::size_t kMaxEntries = 6;

  std::optional<Color> parseHexColor(std::string_view text) {
    if (text.size() != 7 || text[0] != '#') {
      return std::nullopt;
    }
    float channels[3];
    for (int i = 0; i < 3; ++i) {
      int value = 0;
      for (int j = 0; j < 2; ++j) {
        const char ch = text[1 + (i * 2) + j];
        int digit = 0;
        if (ch >= '0' && ch <= '9') {
          digit = ch - '0';
        } else if (ch >= 'a' && ch <= 'f') {
          digit = ch - 'a' + 10;
        } else if (ch >= 'A' && ch <= 'F') {
          digit = ch - 'A' + 10;
        } else {
          return std::nullopt;
        }
        value = (value * 16) + digit;
      }
      channels[i] = static_cast<float>(value) / 255.0F;
    }
    return rgba(channels[0], channels[1], channels[2], 1.0F);
  }

  std::vector<std::string> splitTabs(std::string_view line) {
    std::vector<std::string> parts;
    std::size_t start = 0;
    while (true) {
      const std::size_t tab = line.find('\t', start);
      parts.emplace_back(line.substr(start, tab == std::string_view::npos ? std::string_view::npos : tab - start));
      if (tab == std::string_view::npos) {
        break;
      }
      start = tab + 1;
    }
    return parts;
  }

} // namespace

std::string WallpaperOutlineMaps::command() {
  const char* custom = std::getenv("NOCTALIA_WALLPAPER_OUTLINE_COMMAND");
  return custom != nullptr ? std::string(custom) : std::string{};
}

WallpaperOutlineMaps::WallpaperOutlineMaps(
    SharedTextureCache& cache, RenderBackend* backend, std::function<void(const std::string& path)> onReady
)
    : m_cache(cache), m_backend(backend), m_onReady(std::move(onReady)) {}

WallpaperOutlineMaps::~WallpaperOutlineMaps() = default;

WallpaperOutlineMaps::Status
WallpaperOutlineMaps::request(const std::string& path, const std::unordered_set<std::string>& keep) {
  if (auto it = m_entries.find(path); it != m_entries.end()) {
    Entry& entry = it->second;
    entry.lastUse = ++m_useCounter;
    switch (entry.state) {
    case State::Ready:
      return Status::Ready;
    case State::Running:
    case State::Loading:
      return Status::Pending;
    case State::Failed:
      if (std::chrono::steady_clock::now() - entry.failedAt < kRetryFailedAfter) {
        return Status::Failed;
      }
      m_entries.erase(it);
      break;
    }
  }

  const std::string base = command();
  if (base.empty()) {
    return Status::Failed;
  }
  trim(keep);

  process::RunOptions options;
  options.timeout = kCommandTimeout;
  options.maxOutputBytes = 8192;
  const std::weak_ptr<int> alive = m_alive;
  const bool launched = process::runAsync(
      base + " " + StringUtils::shellQuote(path),
      process::RunCallbacks{
          .onExit =
              [this, alive, path](process::RunResult result) {
                const bool ok = static_cast<bool>(result);
                if (!ok) {
                  kLog.warn(
                      "outline maps for {}: command failed (exit {}{}): {}", path, result.exitCode,
                      result.timedOut ? ", timed out" : "", result.err
                  );
                }
                DeferredCall::callLater([this, alive, path, ok, out = std::move(result.out)] {
                  if (!alive.expired()) {
                    onCommandDone(path, ok, out);
                  }
                });
              },
      },
      options
  );
  if (!launched) {
    kLog.warn("outline maps for {}: could not run the command", path);
    return Status::Failed;
  }
  Entry& entry = m_entries[path];
  entry.state = State::Running;
  entry.lastUse = ++m_useCounter;
  return Status::Pending;
}

bool WallpaperOutlineMaps::fill(const std::string& path, TransitionParams& params) const {
  const auto it = m_entries.find(path);
  if (it == m_entries.end() || it->second.state != State::Ready) {
    return false;
  }
  const Entry& entry = it->second;
  const TextureHandle field = entry.field.texture();
  const TextureHandle line = entry.line.texture();
  if (!field.valid() || !line.valid()) {
    return false;
  }
  params.outlineField = field.id;
  params.outlineLine = line.id;
  params.outlineFieldWidth = static_cast<float>(field.width);
  params.outlineFieldHeight = static_cast<float>(field.height);
  params.outlineLineWidth = static_cast<float>(line.width);
  params.outlineLineHeight = static_cast<float>(line.height);
  params.outlineInk = entry.ink;
  return true;
}

void WallpaperOutlineMaps::onCommandDone(const std::string& path, bool ok, const std::string& out) {
  const auto it = m_entries.find(path);
  if (it == m_entries.end() || it->second.state != State::Running) {
    return;
  }
  Entry& entry = it->second;

  const std::string_view text(out);
  const std::string_view firstLine = text.substr(0, text.find('\n'));
  const auto parts = splitTabs(firstLine);
  if (!ok || parts.size() < 2 || parts[0].empty() || parts[1].empty()) {
    if (ok) {
      kLog.warn("outline maps for {}: expected `FIELD<TAB>LINE<TAB>#rrggbb`, got \"{}\"", path, firstLine);
    }
    fail(path, entry);
    return;
  }
  if (parts.size() >= 3) {
    if (const auto ink = parseHexColor(StringUtils::trim(parts[2])); ink.has_value()) {
      entry.ink = *ink;
    }
  }

  entry.state = State::Loading;
  // Full resolution (no coverage): the maps are read as numbers, and their size sets the shader's scale.
  entry.field = m_cache.acquire(
      SharedTextureRequest{.path = parts[0]}, m_backend, [this, path] { onTextureChanged(path); }
  );
  entry.line = m_cache.acquire(
      SharedTextureRequest{.path = parts[1]}, m_backend, [this, path] { onTextureChanged(path); }
  );
  onTextureChanged(path);
}

void WallpaperOutlineMaps::onTextureChanged(const std::string& path) {
  const auto it = m_entries.find(path);
  if (it == m_entries.end() || it->second.state != State::Loading) {
    return;
  }
  Entry& entry = it->second;
  if (entry.field.empty() || entry.line.empty() || entry.field.failed() || entry.line.failed()) {
    kLog.warn("outline maps for {}: could not load the maps", path);
    fail(path, entry);
    return;
  }
  if (!entry.field.texture().valid() || !entry.line.texture().valid()) {
    return;
  }
  entry.state = State::Ready;
  m_onReady(path);
}

void WallpaperOutlineMaps::fail(const std::string& path, Entry& entry) {
  entry.state = State::Failed;
  entry.failedAt = std::chrono::steady_clock::now();
  entry.field.reset();
  entry.line.reset();
  m_onReady(path);
}

void WallpaperOutlineMaps::trim(const std::unordered_set<std::string>& keep) {
  while (m_entries.size() >= kMaxEntries) {
    auto oldest = m_entries.end();
    for (auto it = m_entries.begin(); it != m_entries.end(); ++it) {
      if (keep.contains(it->first) || it->second.state == State::Running || it->second.state == State::Loading) {
        continue;
      }
      if (oldest == m_entries.end() || it->second.lastUse < oldest->second.lastUse) {
        oldest = it;
      }
    }
    if (oldest == m_entries.end()) {
      return;
    }
    m_entries.erase(oldest);
  }
}

// ───────────────────────────── Wallpaper's side ─────────────────────────────

bool Wallpaper::prepareOutlineTransition(
    WallpaperInstance& instance, WallpaperTransition& picked, TransitionParams& params
) {
  if (picked != WallpaperTransition::Outline) {
    return true;
  }
  // A fresh seed for the cells' jitter. It also changes a field WallpaperNode compares, so the node takes the new
  // maps even when the last change was an Outline too.
  params.angle = Random::randomFloat(0.0F, 360.0F);
  if (instance.nextSourceKind != WallpaperSourceKind::Image
      || instance.pendingPath.empty()
      || m_textureCache == nullptr
      || WallpaperOutlineMaps::command().empty()) {
    picked = WallpaperTransition::Fade;
    return true;
  }
  if (m_outlineMaps == nullptr) {
    m_outlineMaps = std::make_unique<WallpaperOutlineMaps>(
        *m_textureCache, m_renderContext != nullptr ? &m_renderContext->backend() : nullptr,
        [this](const std::string& path) { onOutlineMapsReady(path); }
    );
  }

  std::unordered_set<std::string> keep;
  for (const auto& other : m_instances) {
    if (!other->pendingPath.empty()) {
      keep.insert(other->pendingPath);
    }
  }
  switch (m_outlineMaps->request(instance.pendingPath, keep)) {
  case WallpaperOutlineMaps::Status::Ready:
    if (!m_outlineMaps->fill(instance.pendingPath, params)) {
      picked = WallpaperTransition::Fade;
    }
    return true;
  case WallpaperOutlineMaps::Status::Failed:
    picked = WallpaperTransition::Fade;
    return true;
  case WallpaperOutlineMaps::Status::Pending:
    // The old wallpaper stays up; onOutlineMapsReady() starts the change. A newer change replaces pendingPath.
    return false;
  }
  return true;
}

void Wallpaper::onOutlineMapsReady(const std::string& path) {
  for (const auto& instance : m_instances) {
    if (instance->transitioning
        || instance->pendingPath != path
        || instance->nextSourceKind != WallpaperSourceKind::Image
        || instance->surface == nullptr) {
      continue;
    }
    if (m_config != nullptr && m_config->getWallpaperPath(instance->connectorName) != path) {
      // Changed again while the maps were made, back to the shown wallpaper or on to one still loading.
      discardPendingWallpaper(*instance);
      updateRendererState(*instance);
      continue;
    }
    TransitionParams params;
    if (instance->surface->height() > 0) {
      params.aspectRatio =
          static_cast<float>(instance->surface->width()) / static_cast<float>(instance->surface->height());
    }
    params.angle = Random::randomFloat(0.0F, 360.0F);
    const bool ready = m_outlineMaps != nullptr && m_outlineMaps->fill(path, params);
    instance->activeTransition = ready ? WallpaperTransition::Outline : WallpaperTransition::Fade;
    instance->transitionParams = params;
    startTransitionAnimation(*instance, 0.0F, WallpaperTransitionDirection::Forward);
  }
}
