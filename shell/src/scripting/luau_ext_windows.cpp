// noctalia.ext.windows / ext.focusWindow / ext.closeWindow (see luau_ext.h).

#include "compositors/compositor_detect.h"
#include "compositors/compositor_platform.h"
#include "compositors/hyprland/hyprland_window_id.h"
#include "core/deferred_call.h"
#include "core/log.h"
#include "lua.h"
#include "lualib.h"
#include "scripting/luau_ext.h"
#include "system/app_identity.h"
#include "system/desktop_entry.h"
#include "util/string_utils.h"

#include <charconv>
#include <memory>
#include <string>
#include <system_error>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace scripting::ext {
  namespace {

    constexpr Logger kLog("luau-ext");

    // Main thread only: set by the application, or by a test.
    std::shared_ptr<const WindowSource> g_windowSource;

    void setString(lua_State* L, const char* key, const std::string& value) {
      lua_pushlstring(L, value.data(), value.size());
      lua_setfield(L, -2, key);
    }

    int pushWindows(lua_State* L, const std::vector<WindowInfo>& windows) {
      lua_createtable(L, static_cast<int>(windows.size()), 0);
      int n = 0;
      for (const auto& window : windows) {
        lua_createtable(L, 0, 7);
        setString(L, "id", window.id);
        setString(L, "title", window.title);
        setString(L, "appId", window.appId);
        setString(L, "icon", window.icon);
        setString(L, "workspace", window.workspace);
        lua_pushboolean(L, window.focused ? 1 : 0);
        lua_setfield(L, -2, "focused");
        lua_pushboolean(L, window.minimized ? 1 : 0);
        lua_setfield(L, -2, "minimized");
        lua_rawseti(L, -2, ++n);
      }
      return 1;
    }

    // noctalia.ext.windows(fn): fn(windows), listed on the main loop.
    int ext_windows(lua_State* L) {
      luaL_checktype(L, 1, LUA_TFUNCTION);
      auto* host = hostFor(L);
      if (host == nullptr) {
        return 0;
      }
      const std::uint64_t id = addPending(L, *host, 1, "noctalia.ext.windows");
      DeferredCall::callLater([post = host->extPoster(), id] {
        auto windows = g_windowSource != nullptr && g_windowSource->list ? g_windowSource->list()
                                                                          : std::vector<WindowInfo>{};
        answerPending(post, id, [windows = std::move(windows)](lua_State* T) { return pushWindows(T, windows); });
      });
      return 0;
    }

    // noctalia.ext.focusWindow(id) / ext.closeWindow(id): run on the main loop; nothing for an unknown id.
    template <bool Close> int ext_windowAction(lua_State* L) {
      size_t len = 0;
      const char* idArg = luaL_checklstring(L, 1, &len);
      if (len == 0) {
        return 0;
      }
      DeferredCall::callLater([id = std::string(idArg, len)] {
        if (g_windowSource == nullptr) {
          return;
        }
        const auto& action = Close ? g_windowSource->close : g_windowSource->focus;
        if (!action || !action(id)) {
          kLog.warn("{}: no window '{}'", Close ? "closeWindow" : "focusWindow", id);
        }
      });
      return 0;
    }

    bool sameWindowId(const std::string& a, const std::string& b) {
      if (a == b) {
        return true;
      }
      return compositors::isHyprland() && compositors::hyprland::windowIdsEqual(a, b);
    }

    // The window's icon name: its desktop entry's Icon, else the app id (as the launcher's window list does).
    std::string iconFor(const std::string& appId) {
      if (appId.empty()) {
        return {};
      }
      if (const auto entry = app_identity::findDesktopEntry(appId, desktopEntries());
          entry.has_value() && !entry->icon.empty()) {
        return entry->icon;
      }
      return appId;
    }

    // The wlr handle behind "wlr:<handle>" or a compositor window id, if it is still live.
    zwlr_foreign_toplevel_handle_v1* liveWlrHandle(const CompositorPlatform& platform, const std::string& id) {
      zwlr_foreign_toplevel_handle_v1* handle = nullptr;
      if (toplevel_identity::isWlr(id)) {
        std::uintptr_t value = 0;
        const std::string_view digits = std::string_view(id).substr(toplevel_identity::wlrPrefix.size());
        if (std::from_chars(digits.data(), digits.data() + digits.size(), value).ec == std::errc{}) {
          handle = reinterpret_cast<zwlr_foreign_toplevel_handle_v1*>(value);
        }
      } else {
        handle = platform.toplevelHandleForCompositorWindowId(id);
      }
      return handle != nullptr && platform.containsWlrToplevelHandle(handle) ? handle : nullptr;
    }

  } // namespace

  std::vector<WindowInfo> windowsFromAssignments(
      const std::vector<WorkspaceWindowAssignment>& assignments, const std::vector<Workspace>& workspaces,
      const std::string& focusedId
  ) {
    std::unordered_map<std::string, std::string> workspaceNames;
    for (const auto& workspace : workspaces) {
      workspaceNames.try_emplace(workspace.id, workspace.name.empty() ? workspace.id : workspace.name);
    }
    std::vector<WindowInfo> windows;
    windows.reserve(assignments.size());
    std::unordered_set<std::string> seen;
    for (const auto& assignment : assignments) {
      if (assignment.windowId.empty() || !seen.insert(assignment.windowId).second) {
        continue;
      }
      WindowInfo window;
      window.id = assignment.windowId;
      window.title = assignment.title;
      window.appId = assignment.appId;
      if (const auto it = workspaceNames.find(assignment.workspaceKey); it != workspaceNames.end()) {
        window.workspace = it->second;
      } else {
        window.workspace = assignment.workspaceKey;
      }
      window.focused = !focusedId.empty() && sameWindowId(window.id, focusedId);
      window.minimized = assignment.minimizeState.has_value() && assignment.minimizeState->minimized;
      windows.push_back(std::move(window));
    }
    return windows;
  }

  WindowSource compositorWindowSource(CompositorPlatform& platform) {
    WindowSource source;
    source.list = [&platform] {
      // Every output and workspace, plus toplevels the workspace backend doesn't place (as the launcher's list).
      auto assignments = platform.workspaceWindowAssignments();
      std::unordered_set<std::string> ids;
      for (const auto& assignment : assignments) {
        ids.insert(assignment.windowId);
      }
      const auto addToplevels = [&](const std::vector<ToplevelInfo>& toplevels) {
        for (const auto& toplevel : toplevels) {
          if (!toplevel.minimizeState.has_value()) {
            continue;
          }
          auto id = toplevel.handle != nullptr ? toplevel_identity::wlr(reinterpret_cast<std::uintptr_t>(toplevel.handle))
                                               : toplevel.identifier;
          if (id.empty() || !ids.insert(id).second) {
            continue;
          }
          assignments.push_back(
              WorkspaceWindowAssignment{
                  .windowId = std::move(id),
                  .appId = toplevel.appId,
                  .title = toplevel.title,
                  .minimizeState = toplevel.minimizeState,
              }
          );
        }
      };
      for (const auto& appId : platform.runningAppIds()) {
        const auto lower = StringUtils::toLower(appId);
        addToplevels(platform.enrichedWindowsForApp(lower, lower));
      }
      addToplevels(platform.enrichedWindowsWithoutAppId());

      auto windows =
          windowsFromAssignments(assignments, platform.workspaces(), platform.focusedCompositorWindowId().value_or(""));
      for (auto& window : windows) {
        window.icon = iconFor(window.appId);
      }
      return windows;
    };
    source.focus = [&platform](const std::string& id) {
      // The compositor's own focus (IPC on Hyprland, which also raises it and switches workspace).
      if (toplevel_identity::isWlr(id) && liveWlrHandle(platform, id) == nullptr) {
        return false;
      }
      platform.focusCompositorWindow(id);
      return true;
    };
    source.close = [&platform](const std::string& id) {
      auto* handle = liveWlrHandle(platform, id);
      if (handle == nullptr) {
        return false;
      }
      platform.closeToplevel(handle);
      return true;
    };
    return source;
  }

  void setWindowSource(WindowSource source) {
    g_windowSource = std::make_shared<const WindowSource>(std::move(source));
  }

  void registerWindows(lua_State* L) {
    lua_pushcfunction(L, ext_windows, "windows");
    lua_setfield(L, -2, "windows");
    lua_pushcfunction(L, ext_windowAction<false>, "focusWindow");
    lua_setfield(L, -2, "focusWindow");
    lua_pushcfunction(L, ext_windowAction<true>, "closeWindow");
    lua_setfield(L, -2, "closeWindow");
  }

} // namespace scripting::ext
