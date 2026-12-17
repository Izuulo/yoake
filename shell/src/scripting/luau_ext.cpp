#include "scripting/luau_ext.h"

#include "core/deferred_call.h"
#include "core/timer_manager.h"
#include "lua.h"
#include "lualib.h"

#include <cmath>
#include <memory>
#include <optional>
#include <utility>

namespace scripting {
  namespace ext {

    // luau_host.cpp keeps the owning host in this thread global (its kHostKey).
    constexpr const char* kHostKey = "__noctalia_host";

    LuauHost* hostFor(lua_State* L) {
      lua_getglobal(L, kHostKey);
      auto* host = static_cast<LuauHost*>(lua_touserdata(L, -1));
      lua_pop(L, 1);
      return host;
    }

    std::uint64_t addPending(lua_State* L, LuauHost& host, int index, const char* api) {
      auto& state = host.ext();
      if (state.pending.size() >= LuauExtState::kMaxPending) {
        luaL_error(L, "%s: at most %d pending ext calls per entry", api, static_cast<int>(LuauExtState::kMaxPending));
      }
      const std::uint64_t id = state.nextId++;
      state.pending.emplace(id, lua_ref(L, index));
      return id;
    }

    std::optional<bool>
    firePending(LuauHost& host, std::uint64_t id, std::chrono::milliseconds budget, const PushArgs& pushArgs) {
      auto& pending = host.ext().pending;
      const auto it = pending.find(id);
      if (it == pending.end()) {
        return std::nullopt;
      }
      const int ref = it->second;
      pending.erase(it);
      const int nargs = pushArgs ? pushArgs(host.state()) : 0;
      const bool ok = host.callExtRef(ref, nargs, budget);
      lua_unref(host.state(), ref);
      return ok;
    }

    void answerPending(const std::function<void(LuauHost::ExtCall)>& post, std::uint64_t id, PushArgs pushArgs) {
      post([id, pushArgs = std::move(pushArgs)](LuauHost& host, std::chrono::milliseconds budget) {
        return firePending(host, id, budget, pushArgs);
      });
    }

  } // namespace ext

  namespace {

    constexpr double kMaxTimerDelayMs = 24.0 * 60.0 * 60.0 * 1000.0;

    // noctalia.ext.after(ms, fn) -> id
    int ext_after(lua_State* L) {
      const double ms = luaL_checknumber(L, 1);
      luaL_checktype(L, 2, LUA_TFUNCTION);
      if (!std::isfinite(ms) || ms < 0.0 || ms > kMaxTimerDelayMs) {
        luaL_error(L, "noctalia.ext.after: ms must be between 0 and 86400000");
      }
      auto* host = ext::hostFor(L);
      if (host == nullptr) {
        lua_pushnil(L);
        return 1;
      }
      const std::uint64_t id = ext::addPending(L, *host, 2, "noctalia.ext.after");

      // TimerManager belongs to the main loop; the firing comes back to this host's thread as an Ext event.
      const auto delay = std::chrono::milliseconds(static_cast<std::int64_t>(std::ceil(ms)));
      DeferredCall::callLater([post = host->extPoster(), delay, id] {
        TimerManager::instance().start(0, delay, [post, id] { ext::answerPending(post, id); });
      });
      lua_pushnumber(L, static_cast<double>(id));
      return 1;
    }

    // noctalia.ext.cancel(id) -> bool
    int ext_cancel(lua_State* L) {
      const auto id = static_cast<std::uint64_t>(luaL_checknumber(L, 1));
      auto* host = ext::hostFor(L);
      if (host == nullptr) {
        lua_pushboolean(L, 0);
        return 1;
      }
      auto& pending = host->ext().pending;
      const auto it = pending.find(id);
      if (it == pending.end()) {
        lua_pushboolean(L, 0);
        return 1;
      }
      // The main-loop timer still fires; finding no entry, it does nothing.
      lua_unref(L, it->second);
      pending.erase(it);
      lua_pushboolean(L, 1);
      return 1;
    }

    const luaL_Reg kExtLib[] = {
        {"after", ext_after},
        {"cancel", ext_cancel},
        {nullptr, nullptr},
    };

  } // namespace

  LuauExtState::~LuauExtState() {
    if (releaseWatchesOnExit) {
      ext::releaseWatches(hostId);
    }
  }

  void registerExtLib(lua_State* L) {
    lua_createtable(L, 0, 0);
    luaL_register(L, nullptr, kExtLib);
    ext::registerApps(L);
    ext::registerWatch(L);
    ext::registerText(L);
    ext::registerWindows(L);
    ext::registerBar(L);
    ext::refreshSystemFontFamily();
    lua_setfield(L, -2, "ext");
  }

} // namespace scripting

// LuauHost's ext methods (declared at the end of the class in luau_host.h).

std::function<void(LuauHost::ExtCall)> LuauHost::extPoster() const {
  return [handler = m_extEventHandler, hostId = m_hostId](ExtCall call) {
    if (handler) {
      handler(hostId, std::move(call));
    }
  };
}

scripting::LuauExtState& LuauHost::ext() {
  if (!m_ext) {
    m_ext = std::make_unique<scripting::LuauExtState>(m_hostId);
  }
  return *m_ext;
}

bool LuauHost::callExtRef(int ref, int nargs, std::chrono::milliseconds budget) {
  if (m_thread == nullptr) {
    return false;
  }
  lua_getref(m_thread, ref);
  if (!lua_isfunction(m_thread, -1)) {
    lua_pop(m_thread, nargs + 1);
    return false;
  }
  lua_insert(m_thread, -(nargs + 1));
  return callWithBudget("ext callback", nargs, 0, budget);
}
