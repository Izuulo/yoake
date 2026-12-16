#pragma once

// noctalia.ext: extra plugin APIs of this build (yoake). Plugins feature-detect the table
// (`if noctalia.ext then ... end`), so the same script also runs under a stock Noctalia.
//
//   ext.after(ms, fn) -> id     call fn() once, after ms milliseconds (on the plugin's own thread)
//   ext.cancel(id) -> bool      drop a pending ext.after; false when it already ran or was cancelled
//   ext.apps(fn)                fn(apps): the desktop apps Noctalia's launcher lists, rescanned if their folders
//                               changed. Each: { id, name, genericName, comment, icon, exec, path, terminal,
//                               categories = {..}, keywords = {..} }
//   ext.launchApp(id) -> bool   launch a desktop app the way Noctalia's launcher does; false for an unknown id
//
// Everything a host asks for here is dropped with the host (reload, hide, disable).

#include "scripting/luau_host.h"

#include <chrono>
#include <cstdint>
#include <functional>
#include <optional>
#include <unordered_map>

struct lua_State;

namespace scripting {

  // Adds the `ext` table to the table on top of the stack (`noctalia`).
  void registerExtLib(lua_State* L);

  // One host's ext bookkeeping. Lives on the host's worker thread, like the VM.
  class LuauExtState {
  public:
    static constexpr std::size_t kMaxPending = 64;

    // One-shot callbacks waiting for their answer (timers, async results): id -> registry ref.
    std::unordered_map<std::uint64_t, int> pending;
    std::uint64_t nextId = 1;
  };

  namespace ext {

    // The host owning the calling Luau thread, or null.
    LuauHost* hostFor(lua_State* L);

    // Keeps the function at `index` as a pending one-shot callback; raises a Luau error past kMaxPending.
    std::uint64_t addPending(lua_State* L, LuauHost& host, int index, const char* api);

    // Pushes the arguments for a callback onto the host's thread and returns how many.
    using PushArgs = std::function<int(lua_State* L)>;

    // Worker thread: calls pending callback `id` (removed first) with what `pushArgs` pushes. nullopt when it was
    // cancelled or already ran.
    std::optional<bool>
    firePending(LuauHost& host, std::uint64_t id, std::chrono::milliseconds budget, const PushArgs& pushArgs = {});

    // From any thread: post pending callback `id` back to its host with `pushArgs` (run on the host's thread).
    void answerPending(const std::function<void(LuauHost::ExtCall)>& post, std::uint64_t id, PushArgs pushArgs = {});

    // Feature files add their functions to the `ext` table on top of the stack.
    void registerApps(lua_State* L);

  } // namespace ext

} // namespace scripting
