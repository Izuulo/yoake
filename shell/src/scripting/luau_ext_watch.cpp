// noctalia.ext.watchFile / ext.unwatch (see luau_ext.h); ext.unwatch also stops an ext.watchBar.

#include "core/deferred_call.h"
#include "core/files/file_watcher.h"
#include "core/timer_manager.h"
#include "lua.h"
#include "lualib.h"
#include "scripting/luau_ext.h"
#include "util/file_utils.h"

#include <filesystem>
#include <string>
#include <string_view>
#include <unordered_map>
#include <utility>

namespace scripting::ext {
  namespace {

    constexpr auto kDebounce = std::chrono::milliseconds(100);

    // Main thread: the shell's FileWatcher and every host's watches on it.
    struct MainWatch {
      FileWatcher::WatchId watchId = 0;
      TimerManager::TimerId debounce = 0;
    };
    FileWatcher* g_fileWatcher = nullptr;

    std::unordered_map<std::uint64_t, std::unordered_map<std::uint64_t, MainWatch>>& mainWatches() {
      static std::unordered_map<std::uint64_t, std::unordered_map<std::uint64_t, MainWatch>> watches;
      return watches;
    }

    void dropMainWatch(MainWatch& watch) {
      if (g_fileWatcher != nullptr && watch.watchId != 0) {
        g_fileWatcher->unwatch(watch.watchId);
      }
      TimerManager::instance().cancel(watch.debounce);
    }

    // Like luau_host.cpp's resolveHostPath: ~ is $HOME, a relative path is in the plugin's folder.
    std::filesystem::path resolvePath(LuauHost& host, std::string_view path) {
      if (path.starts_with('~')) {
        return FileUtils::expandUserPath(std::string(path));
      }
      if (path.starts_with('/')) {
        return std::filesystem::path(path);
      }
      return host.pluginDir() / path;
    }

    // noctalia.ext.watchFile(path, fn) -> id
    int ext_watchFile(lua_State* L) {
      size_t len = 0;
      const char* pathArg = luaL_checklstring(L, 1, &len);
      luaL_checktype(L, 2, LUA_TFUNCTION);
      auto* host = hostFor(L);
      if (host == nullptr || len == 0) {
        lua_pushnil(L);
        return 1;
      }
      auto& state = host->ext();
      if (state.watches.size() >= LuauExtState::kMaxWatches) {
        luaL_error(L, "noctalia.ext.watchFile: at most %d watches per entry", static_cast<int>(LuauExtState::kMaxWatches));
      }
      const std::uint64_t id = state.nextId++;
      state.watches.emplace(id, lua_ref(L, 2));
      state.releaseWatchesOnExit = true;

      DeferredCall::callLater([post = host->extPoster(), hostId = host->hostId(), id,
                               path = resolvePath(*host, std::string_view(pathArg, len))] {
        if (g_fileWatcher == nullptr) {
          return;
        }
        // The watcher fires on the first change and skips the next 100 ms; the debounce then waits for the writes to
        // settle, so the plugin reads the finished file.
        const auto watchId = g_fileWatcher->watch(path, [post, hostId, id] {
          const auto host = mainWatches().find(hostId);
          if (host == mainWatches().end()) {
            return;
          }
          const auto it = host->second.find(id);
          if (it == host->second.end()) {
            return;
          }
          it->second.debounce = TimerManager::instance().start(it->second.debounce, kDebounce, [post, id] {
            post([id](LuauHost& h, std::chrono::milliseconds budget) { return fireWatch(h, id, budget); });
          });
        });
        if (watchId != 0) {
          mainWatches()[hostId][id] = MainWatch{.watchId = watchId};
        }
      });
      lua_pushnumber(L, static_cast<double>(id));
      return 1;
    }

    // noctalia.ext.unwatch(id) -> bool
    int ext_unwatch(lua_State* L) {
      const auto id = static_cast<std::uint64_t>(luaL_checknumber(L, 1));
      auto* host = hostFor(L);
      if (host == nullptr) {
        lua_pushboolean(L, 0);
        return 1;
      }
      auto& watches = host->ext().watches;
      const auto it = watches.find(id);
      if (it == watches.end()) {
        lua_pushboolean(L, 0);
        return 1;
      }
      lua_unref(L, it->second);
      watches.erase(it);
      DeferredCall::callLater([hostId = host->hostId(), id] {
        releaseBarWatch(hostId, id);
        const auto hostIt = mainWatches().find(hostId);
        if (hostIt == mainWatches().end()) {
          return;
        }
        if (const auto found = hostIt->second.find(id); found != hostIt->second.end()) {
          dropMainWatch(found->second);
          hostIt->second.erase(found);
        }
      });
      lua_pushboolean(L, 1);
      return 1;
    }

  } // namespace

  // Watch callbacks stay until unwatched, so they're called without being removed.
  std::optional<bool>
  fireWatch(LuauHost& host, std::uint64_t id, std::chrono::milliseconds budget, const PushArgs& pushArgs) {
    const auto& watches = host.ext().watches;
    const auto it = watches.find(id);
    if (it == watches.end()) {
      return std::nullopt;
    }
    const int nargs = pushArgs ? pushArgs(host.state()) : 0;
    return host.callExtRef(it->second, nargs, budget);
  }

  void setFileWatcher(FileWatcher* watcher) { g_fileWatcher = watcher; }

  void releaseWatches(std::uint64_t hostId) {
    DeferredCall::callLater([hostId] {
      releaseBarWatches(hostId);
      const auto it = mainWatches().find(hostId);
      if (it == mainWatches().end()) {
        return;
      }
      for (auto& [id, watch] : it->second) {
        dropMainWatch(watch);
      }
      mainWatches().erase(it);
    });
  }

  void registerWatch(lua_State* L) {
    lua_pushcfunction(L, ext_watchFile, "watchFile");
    lua_setfield(L, -2, "watchFile");
    lua_pushcfunction(L, ext_unwatch, "unwatch");
    lua_setfield(L, -2, "unwatch");
  }

} // namespace scripting::ext
