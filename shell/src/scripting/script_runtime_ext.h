#pragma once

// yoake: how ScriptRuntime delivers noctalia.ext calls (luau_ext.h) to its host. Templates over the runtime's private
// State, so script_runtime.cpp only needs a hook line in processLoad and one in processEvent.

#include "scripting/luau_host.h"
#include "scripting/script_runtime_types.h"

#include <chrono>
#include <memory>
#include <optional>

namespace scripting {

  inline constexpr auto kExtCallBudget = std::chrono::milliseconds(25);

  // The host's ExtEventHandler: queues each call as an Ext event on the runtime that owns the host.
  template <class State> LuauHost::ExtEventHandler extEventHandler(std::weak_ptr<State> weak) {
    return [weak = std::move(weak)](std::uint64_t hostId, LuauHost::ExtCall call) {
      if (auto state = weak.lock()) {
        ScriptEvent event;
        event.kind = ScriptEventKind::Ext;
        event.hostId = hostId;
        event.budget = kExtCallBudget;
        event.extCall = std::move(call);
        state->enqueue(std::move(event));
      }
    };
  }

  // Runs an Ext event on the worker thread. Calls meant for an earlier host (before a reload) are dropped.
  template <class State>
  std::optional<ScriptResult> processExtEvent(State& state, LuauHost& host, const ScriptEvent& event) {
    if (event.hostId != host.hostId() || !event.extCall) {
      return std::nullopt;
    }
    state.bindingContext.beginCallback();
    const std::optional<bool> ok = event.extCall(host, event.budget);
    if (!ok.has_value()) {
      return std::nullopt;
    }
    return state.collectResult(event, "ext callback", *ok);
  }

} // namespace scripting
