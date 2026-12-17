// noctalia.ext.barGeometry / ext.watchBar (see luau_ext.h).

#include "core/deferred_call.h"
#include "lua.h"
#include "lualib.h"
#include "scripting/luau_ext.h"

#include <functional>
#include <memory>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace scripting::ext {
  namespace {

    // Main thread: where the bars come from, and each host's ext.watchBar ids with the way back to it.
    std::function<std::vector<BarGeometry>()> g_barSource;
    struct BarWatchers {
      std::function<void(LuauHost::ExtCall)> post;
      std::unordered_set<std::uint64_t> ids;
    };
    std::unordered_map<std::uint64_t, BarWatchers>& barWatchers() {
      static std::unordered_map<std::uint64_t, BarWatchers> watchers;
      return watchers;
    }

    void setNumber(lua_State* L, const char* key, float value) {
      lua_pushnumber(L, static_cast<double>(value));
      lua_setfield(L, -2, key);
    }

    void setString(lua_State* L, const char* key, const std::string& value) {
      lua_pushlstring(L, value.data(), value.size());
      lua_setfield(L, -2, key);
    }

    void setBool(lua_State* L, const char* key, bool value) {
      lua_pushboolean(L, value ? 1 : 0);
      lua_setfield(L, -2, key);
    }

    int pushBars(lua_State* L, const std::vector<BarGeometry>& bars) {
      lua_createtable(L, static_cast<int>(bars.size()), 0);
      int n = 0;
      for (const auto& bar : bars) {
        lua_createtable(L, 0, 13);
        setString(L, "output", bar.output);
        setString(L, "bar", bar.bar);
        setString(L, "position", bar.position);
        setString(L, "layer", bar.layer);
        setNumber(L, "x", bar.x);
        setNumber(L, "y", bar.y);
        setNumber(L, "width", bar.width);
        setNumber(L, "height", bar.height);
        lua_createtable(L, 0, 4);
        setNumber(L, "topLeft", bar.radiusTopLeft);
        setNumber(L, "topRight", bar.radiusTopRight);
        setNumber(L, "bottomRight", bar.radiusBottomRight);
        setNumber(L, "bottomLeft", bar.radiusBottomLeft);
        lua_setfield(L, -2, "radius");
        lua_createtable(L, 0, 4);
        setBool(L, "topLeft", bar.concaveTopLeft);
        setBool(L, "topRight", bar.concaveTopRight);
        setBool(L, "bottomRight", bar.concaveBottomRight);
        setBool(L, "bottomLeft", bar.concaveBottomLeft);
        lua_setfield(L, -2, "concave");
        setBool(L, "visible", bar.visible);
        setBool(L, "autoHide", bar.autoHide);
        lua_rawseti(L, -2, ++n);
      }
      return 1;
    }

    std::vector<BarGeometry> currentBars() { return g_barSource ? g_barSource() : std::vector<BarGeometry>{}; }

    // noctalia.ext.barGeometry(fn): fn(bars), read on the main loop.
    int ext_barGeometry(lua_State* L) {
      luaL_checktype(L, 1, LUA_TFUNCTION);
      auto* host = hostFor(L);
      if (host == nullptr) {
        return 0;
      }
      const std::uint64_t id = addPending(L, *host, 1, "noctalia.ext.barGeometry");
      DeferredCall::callLater([post = host->extPoster(), id] {
        answerPending(post, id, [bars = currentBars()](lua_State* T) { return pushBars(T, bars); });
      });
      return 0;
    }

    // noctalia.ext.watchBar(fn) -> id: fn(bars) after every change; ext.unwatch(id) stops it.
    int ext_watchBar(lua_State* L) {
      luaL_checktype(L, 1, LUA_TFUNCTION);
      auto* host = hostFor(L);
      if (host == nullptr) {
        lua_pushnil(L);
        return 1;
      }
      auto& state = host->ext();
      if (state.watches.size() >= LuauExtState::kMaxWatches) {
        luaL_error(L, "noctalia.ext.watchBar: at most %d watches per entry", static_cast<int>(LuauExtState::kMaxWatches));
      }
      const std::uint64_t id = state.nextId++;
      state.watches.emplace(id, lua_ref(L, 1));
      state.releaseWatchesOnExit = true;
      DeferredCall::callLater([post = host->extPoster(), hostId = host->hostId(), id] {
        auto& watchers = barWatchers()[hostId];
        watchers.post = post;
        watchers.ids.insert(id);
      });
      lua_pushnumber(L, static_cast<double>(id));
      return 1;
    }

  } // namespace

  void setBarGeometrySource(std::function<std::vector<BarGeometry>()> source) { g_barSource = std::move(source); }

  void barGeometryChanged(const std::vector<BarGeometry>& bars) {
    if (barWatchers().empty()) {
      return;
    }
    auto shared = std::make_shared<const std::vector<BarGeometry>>(bars);
    for (const auto& [hostId, watchers] : barWatchers()) {
      for (const std::uint64_t id : watchers.ids) {
        watchers.post([id, shared](LuauHost& host, std::chrono::milliseconds budget) {
          return fireWatch(host, id, budget, [shared](lua_State* T) { return pushBars(T, *shared); });
        });
      }
    }
  }

  void releaseBarWatch(std::uint64_t hostId, std::uint64_t id) {
    const auto it = barWatchers().find(hostId);
    if (it == barWatchers().end()) {
      return;
    }
    it->second.ids.erase(id);
    if (it->second.ids.empty()) {
      barWatchers().erase(it);
    }
  }

  void releaseBarWatches(std::uint64_t hostId) { barWatchers().erase(hostId); }

  void registerBar(lua_State* L) {
    lua_pushcfunction(L, ext_barGeometry, "barGeometry");
    lua_setfield(L, -2, "barGeometry");
    lua_pushcfunction(L, ext_watchBar, "watchBar");
    lua_setfield(L, -2, "watchBar");
  }

} // namespace scripting::ext
