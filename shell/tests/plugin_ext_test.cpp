// yoake: noctalia.ext (src/scripting/luau_ext.h).
#include "core/deferred_call.h"
#include "core/timer_manager.h"
#include "scripting/plugin_state_store.h"
#include "scripting/script_api_context.h"
#include "scripting/script_runtime.h"
#include "tests/test_check.h"

#include <chrono>
#include <functional>
#include <string>
#include <string_view>
#include <thread>

namespace {

  bool hasState(std::string_view pluginId, std::string_view key) {
    return scripting::PluginStateStore::instance().get(std::string(pluginId), std::string(key)).has_value();
  }

  // Runs the main loop's deferred calls and timers until `predicate` holds or `timeout` passes.
  bool pumpUntil(const std::function<bool()>& predicate, std::chrono::milliseconds timeout) {
    const auto deadline = std::chrono::steady_clock::now() + timeout;
    while (std::chrono::steady_clock::now() < deadline) {
      for (auto& callback : DeferredCall::takePending()) {
        callback();
      }
      TimerManager::instance().tick();
      if (predicate()) {
        return true;
      }
      std::this_thread::sleep_for(std::chrono::milliseconds(2));
    }
    return false;
  }

  void pumpFor(std::chrono::milliseconds duration) {
    (void)pumpUntil([] { return false; }, duration);
  }

} // namespace

int main() {
  scripting::ScriptApiContext api;

  {
    scripting::ScriptRuntime runtime("test/ext:timers", {}, api, {});
    runtime.start(
        "=timers",
        "noctalia.state.set('hasExt', noctalia.ext ~= nil)\n"
        "noctalia.ext.after(10, function() noctalia.state.set('fired', true) end)\n"
        "local id = noctalia.ext.after(10, function() noctalia.state.set('cancelled', true) end)\n"
        "noctalia.state.set('cancel', noctalia.ext.cancel(id))\n"
        "noctalia.state.set('cancelAgain', noctalia.ext.cancel(id))\n"
        "noctalia.ext.after(40, function()\n"
        "  noctalia.state.set('late', true)\n"
        "  noctalia.ext.after(0, function() noctalia.state.set('chained', true) end)\n"
        "end)\n"
        "noctalia.ext.after(5, function() error('boom') end)\n",
        {}
    );
    TEST_CHECK(pumpUntil([] { return hasState("test/ext", "chained"); }, std::chrono::seconds(2)));
    auto& store = scripting::PluginStateStore::instance();
    TEST_CHECK(store.get("test/ext", "hasExt") == "true");
    TEST_CHECK(store.get("test/ext", "fired") == "true");
    TEST_CHECK(store.get("test/ext", "late") == "true");
    TEST_CHECK(store.get("test/ext", "cancel") == "true");
    TEST_CHECK(store.get("test/ext", "cancelAgain") == "false");
    TEST_CHECK(!hasState("test/ext", "cancelled"));
  }

  {
    // A reload drops the old host's timers.
    scripting::ScriptRuntime runtime("test/extreload:timers", {}, api, {});
    runtime.start(
        "=reload", "noctalia.ext.after(40, function() noctalia.state.set('stale', true) end)\n", {}
    );
    runtime.reload("=reload", "noctalia.state.set('reloaded', true)\n", {});
    TEST_CHECK(pumpUntil([] { return hasState("test/extreload", "reloaded"); }, std::chrono::seconds(2)));
    pumpFor(std::chrono::milliseconds(150));
    TEST_CHECK(!hasState("test/extreload", "stale"));
  }

  {
    // At most kMaxTimers pending per host.
    scripting::ScriptRuntime runtime("test/extlimit:timers", {}, api, {});
    runtime.start(
        "=limit",
        "for i = 1, 64 do noctalia.ext.after(60000, function() end) end\n"
        "noctalia.state.set('over', (pcall(noctalia.ext.after, 1, function() end)))\n",
        {}
    );
    TEST_CHECK(pumpUntil([] { return hasState("test/extlimit", "over"); }, std::chrono::seconds(2)));
    TEST_CHECK(scripting::PluginStateStore::instance().get("test/extlimit", "over") == "false");
  }

  return 0;
}
