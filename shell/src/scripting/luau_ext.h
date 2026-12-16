#pragma once

// noctalia.ext: extra plugin APIs of this build (yoake). Plugins feature-detect the table
// (`if noctalia.ext then ... end`), so the same script also runs under a stock Noctalia.
//
//   ext.after(ms, fn) -> id     call fn() once, after ms milliseconds (on the plugin's own thread)
//   ext.cancel(id) -> bool      drop a pending ext.after; false when it already ran or was cancelled
//
// Everything a host asks for here is dropped with the host (reload, hide, disable).

#include <chrono>
#include <cstdint>
#include <unordered_map>

struct lua_State;
class LuauHost;

namespace scripting {

  // Adds the `ext` table to the table on top of the stack (`noctalia`).
  void registerExtLib(lua_State* L);

  // One host's ext bookkeeping. Lives on the host's worker thread, like the VM.
  class LuauExtState {
  public:
    static constexpr std::size_t kMaxTimers = 64;

    // Pending ext.after timers: id -> registry ref of the callback.
    std::unordered_map<std::uint64_t, int> timers;
    std::uint64_t nextId = 1;
  };

} // namespace scripting
