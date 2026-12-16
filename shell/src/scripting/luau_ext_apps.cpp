// noctalia.ext.apps / ext.launchApp (see luau_ext.h).

#include "config/toml.h"
#include "core/deferred_call.h"
#include "core/log.h"
#include "lua.h"
#include "lualib.h"
#include "scripting/luau_ext.h"
#include "scripting/script_api_context.h"
#include "system/desktop_entry.h"
#include "system/desktop_entry_launch.h"

#include <algorithm>
#include <memory>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace scripting::ext {
  namespace {

    constexpr Logger kLog("luau-ext");

    void setString(lua_State* L, const char* key, const std::string& value) {
      lua_pushlstring(L, value.data(), value.size());
      lua_setfield(L, -2, key);
    }

    // "a;b;;c;" -> { "a", "b", "c" } under `key`.
    void setList(lua_State* L, const char* key, std::string_view value) {
      lua_createtable(L, 0, 0);
      int n = 0;
      while (!value.empty()) {
        const auto end = value.find(';');
        const std::string_view item = value.substr(0, end);
        if (!item.empty()) {
          lua_pushlstring(L, item.data(), item.size());
          lua_rawseti(L, -2, ++n);
        }
        if (end == std::string_view::npos) {
          break;
        }
        value.remove_prefix(end + 1);
      }
      lua_setfield(L, -2, key);
    }

    int pushApps(lua_State* L, const std::vector<DesktopEntry>& entries) {
      lua_createtable(L, static_cast<int>(entries.size()), 0);
      int n = 0;
      for (const auto& entry : entries) {
        lua_createtable(L, 0, 10);
        setString(L, "id", entry.id);
        setString(L, "name", entry.name);
        setString(L, "genericName", entry.genericName);
        setString(L, "comment", entry.comment);
        setString(L, "icon", entry.icon);
        setString(L, "exec", entry.exec);
        setString(L, "path", entry.path);
        lua_pushboolean(L, entry.terminal ? 1 : 0);
        lua_setfield(L, -2, "terminal");
        setList(L, "categories", entry.categories);
        setList(L, "keywords", entry.keywords);
        lua_rawseti(L, -2, ++n);
      }
      return 1;
    }

    // noctalia.ext.apps(fn): fn(apps) once the main loop has rescanned the app folders if they changed.
    int ext_apps(lua_State* L) {
      luaL_checktype(L, 1, LUA_TFUNCTION);
      auto* host = hostFor(L);
      if (host == nullptr) {
        return 0;
      }
      const std::uint64_t id = addPending(L, *host, 1, "noctalia.ext.apps");
      DeferredCall::callLater([post = host->extPoster(), id] {
        refreshDesktopEntriesIfSourcesChanged();
        checkDesktopEntryReload();
        (void)desktopEntries(); // rescans when dirty
        answerPending(post, id, [entries = desktopEntriesSnapshot()](lua_State* T) { return pushApps(T, *entries); });
      });
      return 0;
    }

    // noctalia.ext.launchApp(id) -> bool
    int ext_launchApp(lua_State* L) {
      size_t len = 0;
      const char* idArg = luaL_checklstring(L, 1, &len);
      std::string id(idArg, len);
      auto* host = hostFor(L);
      const auto entries = desktopEntriesSnapshot();
      if (host == nullptr
          || entries == nullptr
          || std::ranges::none_of(*entries, [&id](const DesktopEntry& e) { return e.id == id; })) {
        lua_pushboolean(L, 0);
        return 1;
      }
      desktop_entry_launch::LaunchOptions options;
      if (const auto config = host->api().configSnapshot(); config != nullptr) {
        options.runAsSystemdService = config->at_path("shell.launch_apps_as_systemd_services").value_or(false);
        options.customCommand = config->at_path("shell.launch_apps_custom_command").value_or(std::string{});
      }
      DeferredCall::callLater([id = std::move(id), options = std::move(options)] mutable {
        const auto& all = desktopEntries();
        const auto it = std::ranges::find_if(all, [&id](const DesktopEntry& e) { return e.id == id; });
        if (it == all.end()) {
          kLog.warn("launchApp: no desktop entry '{}'", id);
          return;
        }
        options.dbusActivatable = it->dbusActivatable;
        options.dbusAppId = it->id;
        if (!desktop_entry_launch::launchEntry(*it, options)) {
          kLog.warn("launchApp: failed to launch '{}'", id);
        }
      });
      lua_pushboolean(L, 1);
      return 1;
    }

  } // namespace

  void registerApps(lua_State* L) {
    lua_pushcfunction(L, ext_apps, "apps");
    lua_setfield(L, -2, "apps");
    lua_pushcfunction(L, ext_launchApp, "launchApp");
    lua_setfield(L, -2, "launchApp");
  }

} // namespace scripting::ext
