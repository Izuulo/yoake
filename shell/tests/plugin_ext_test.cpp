// yoake: noctalia.ext (src/scripting/luau_ext.h).
#include "core/deferred_call.h"
#include "core/files/file_watcher.h"
#include "compositors/workspace_backend.h"
#include "core/timer_manager.h"
#include "render/text/cairo_text_renderer.h"
#include "scripting/luau_ext.h"
#include "scripting/plugin_state_store.h"
#include "scripting/script_api_context.h"
#include "scripting/script_runtime.h"
#include "tests/test_check.h"

#include <chrono>
#include <cmath>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <functional>
#include <string>
#include <string_view>
#include <thread>
#include <vector>
#include <unistd.h>

namespace {

  FileWatcher gWatcher;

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
      gWatcher.dispatch();
      if (predicate()) {
        return true;
      }
      std::this_thread::sleep_for(std::chrono::milliseconds(2));
    }
    return false;
  }

  void writeDesktop(const std::filesystem::path& dir, const std::string& id, const std::string& name) {
    std::filesystem::create_directories(dir);
    std::ofstream(dir / (id + ".desktop")) << "[Desktop Entry]\nType=Application\nName=" << name
                                           << "\nExec=true\nIcon=" << id << "\nKeywords=one;two;\n";
  }

  void pumpFor(std::chrono::milliseconds duration) {
    (void)pumpUntil([] { return false; }, duration);
  }

} // namespace

int main() {
  const auto root = std::filesystem::temp_directory_path() / ("noctalia-plugin-ext-" + std::to_string(::getpid()));
  const auto apps = root / "share" / "applications";
  writeDesktop(apps, "ext-alpha", "Alpha");
  setenv("XDG_DATA_HOME", (root / "share").c_str(), 1);
  setenv("XDG_DATA_DIRS", (root / "none").c_str(), 1);

  scripting::ScriptApiContext api;
  scripting::ext::setFileWatcher(&gWatcher);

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

  {
    // ext.apps lists the launcher's apps, and sees one installed after the first call.
    scripting::ScriptRuntime runtime("test/extapps:apps", {}, api, {});
    runtime.start(
        "=apps",
        "local function names(list)\n"
        "  local out = {}\n"
        "  for _, a in list do\n"
        "    if a.id:sub(1, 4) == 'ext-' then\n"
        "      table.insert(out, a.id .. '=' .. a.name .. '/' .. a.icon .. '/' .. table.concat(a.keywords, ','))\n"
        "    end\n"
        "  end\n"
        "  table.sort(out)\n"
        "  return table.concat(out, ' ')\n"
        "end\n"
        "noctalia.ext.apps(function(list) noctalia.state.set('first', names(list)) end)\n"
        "function again() noctalia.ext.apps(function(list) noctalia.state.set('second', names(list)) end) end\n"
        "noctalia.state.set('unknown', noctalia.ext.launchApp('ext-nope'))\n",
        {}
    );
    TEST_CHECK(pumpUntil([] { return hasState("test/extapps", "first"); }, std::chrono::seconds(2)));
    auto& store = scripting::PluginStateStore::instance();
    TEST_CHECK(store.get("test/extapps", "first") == R"("ext-alpha=Alpha/ext-alpha/one,two")");
    TEST_CHECK(store.get("test/extapps", "unknown") == "false");
    writeDesktop(apps, "ext-beta", "Beta");
    TEST_CHECK(runtime.enqueueCall("again", {}));
    TEST_CHECK(pumpUntil([] { return hasState("test/extapps", "second"); }, std::chrono::seconds(2)));
    TEST_CHECK(
        store.get("test/extapps", "second") == R"("ext-alpha=Alpha/ext-alpha/one,two ext-beta=Beta/ext-beta/one,two")"
    );
  }

  {
    // ext.watchFile fires once per burst of writes, also for a file replaced by a rename; unwatch stops it.
    const auto dir = root / "watch";
    std::filesystem::create_directories(dir);
    setenv("EXT_WATCH_DIR", dir.c_str(), 1);
    scripting::ScriptRuntime runtime("test/extwatch:watch", {}, api, {});
    runtime.start(
        "=watch",
        "local dir = noctalia.getenv('EXT_WATCH_DIR')\n"
        "local n = 0\n"
        "local id\n"
        "id = noctalia.ext.watchFile(dir .. '/data.json', function()\n"
        "  n += 1\n"
        "  noctalia.state.set('seen', n .. ':' .. (noctalia.readFile(dir .. '/data.json') or ''))\n"
        "end)\n"
        "function stop() noctalia.state.set('unwatched', noctalia.ext.unwatch(id)) end\n"
        "noctalia.state.set('ready', true)\n",
        {}
    );
    auto& store = scripting::PluginStateStore::instance();
    TEST_CHECK(pumpUntil([] { return hasState("test/extwatch", "ready"); }, std::chrono::seconds(2)));
    pumpFor(std::chrono::milliseconds(20)); // the watch is set up on the main loop
    {
      std::ofstream out(dir / "data.json");
      out << "one";
      out.flush();
      out << "two";
    }
    TEST_CHECK(pumpUntil([&store] { return store.get("test/extwatch", "seen") == R"("1:onetwo")"; }, std::chrono::seconds(2)));
    pumpFor(std::chrono::milliseconds(250));
    TEST_CHECK(store.get("test/extwatch", "seen") == R"("1:onetwo")");
    std::ofstream(dir / "data.json.tmp") << "three";
    std::filesystem::rename(dir / "data.json.tmp", dir / "data.json");
    TEST_CHECK(pumpUntil([&store] { return store.get("test/extwatch", "seen") == R"("2:three")"; }, std::chrono::seconds(2)));
    TEST_CHECK(runtime.enqueueCall("stop", {}));
    TEST_CHECK(pumpUntil([] { return hasState("test/extwatch", "unwatched"); }, std::chrono::seconds(2)));
    TEST_CHECK(store.get("test/extwatch", "unwatched") == "true");
    pumpFor(std::chrono::milliseconds(20));
    std::ofstream(dir / "data.json") << "four";
    pumpFor(std::chrono::milliseconds(300));
    TEST_CHECK(store.get("test/extwatch", "seen") == R"("2:three")");
  }

  {
    // ext.measureText measures like the renderer.
    scripting::ScriptRuntime runtime("test/exttext:text", {}, api, {});
    runtime.start(
        "=text",
        "local w, h = noctalia.ext.measureText('Hello world', { fontSize = 16, fontFamily = 'sans-serif' })\n"
        "local bw = noctalia.ext.measureText('Hello world', { fontSize = 16, fontFamily = 'sans-serif', fontWeight = 'bold' })\n"
        "local w2 = noctalia.ext.measureText('Hello world', { fontSize = 32, fontFamily = 'sans-serif' })\n"
        "local dw = noctalia.ext.measureText('Hello world')\n"
        "local ok = pcall(noctalia.ext.measureText, 'x', { fontWeight = 'chunky' })\n"
        "noctalia.state.set('m', { w = w, h = h, bw = bw, w2 = w2, dw = dw, badWeight = ok })\n",
        {}
    );
    TEST_CHECK(pumpUntil([] { return hasState("test/exttext", "m"); }, std::chrono::seconds(5)));
    const auto json = scripting::PluginStateStore::instance().get("test/exttext", "m").value_or("");
    const auto num = [&json](std::string_view key) {
      const auto at = json.find("\"" + std::string(key) + "\":");
      return at == std::string::npos ? -1.0 : std::stod(json.substr(at + key.size() + 3));
    };
    CairoTextRenderer reference;
    reference.initialize(nullptr, nullptr);
    const auto expected = reference.measure(1.0F, "Hello world", 16.0F, TextFont{.family = "sans-serif"}, 0.0F, 1);
    TEST_CHECK(std::abs(num("w") - expected.width) < 0.01);
    TEST_CHECK(std::abs(num("h") - (expected.bottom - expected.top)) < 0.01);
    TEST_CHECK(num("bw") > num("w"));
    TEST_CHECK(num("w2") > num("w") * 1.8);
    TEST_CHECK(num("dw") > 0.0);
    TEST_CHECK(json.find("\"badWeight\":false") != std::string::npos);
  }

  {
    // windowsFromAssignments names workspaces, marks the focused window (Hyprland ids compare loosely only there).
    const std::vector<WorkspaceWindowAssignment> assignments{
        {.windowId = "0xa", .workspaceKey = "1", .appId = "kitty", .title = "shell"},
        {.windowId = "0xa", .workspaceKey = "1", .appId = "kitty", .title = "duplicate"},
        {.windowId = "0xb", .workspaceKey = "special:magic", .appId = "firefox", .title = "web",
         .minimizeState = WindowMinimizeState{.minimized = true, .minimizable = true}},
        {.windowId = "", .workspaceKey = "1", .appId = "ghost"},
    };
    const std::vector<Workspace> workspaces{{.id = "1", .name = "one"}, {.id = "2", .name = ""}};
    const auto windows = scripting::ext::windowsFromAssignments(assignments, workspaces, "0xb");
    TEST_CHECK(windows.size() == 2);
    TEST_CHECK(windows[0].id == "0xa" && windows[0].title == "shell" && windows[0].workspace == "one");
    TEST_CHECK(!windows[0].focused && !windows[0].minimized);
    TEST_CHECK(windows[1].workspace == "special:magic" && windows[1].focused && windows[1].minimized);
  }

  {
    // ext.windows lists the source's windows on the main loop; focusWindow / closeWindow reach it.
    std::vector<std::string> actions;
    scripting::ext::setWindowSource({
        .list = [] {
          return std::vector<scripting::ext::WindowInfo>{
              {.id = "0x1", .title = "Shell", .appId = "kitty", .icon = "kitty", .workspace = "2", .focused = true},
              {.id = "0x2", .title = "Web", .appId = "firefox", .icon = "firefox", .workspace = "3"},
          };
        },
        .focus = [&actions](const std::string& id) { actions.push_back("focus " + id); return id == "0x1"; },
        .close = [&actions](const std::string& id) { actions.push_back("close " + id); return true; },
    });
    scripting::ScriptRuntime runtime("test/extwin:windows", {}, api, {});
    runtime.start(
        "=windows",
        "noctalia.ext.windows(function(list)\n"
        "  local out = {}\n"
        "  for _, w in list do\n"
        "    table.insert(out, w.id .. '=' .. w.title .. '/' .. w.appId .. '/' .. w.icon .. '/' .. w.workspace\n"
        "      .. '/' .. tostring(w.focused) .. '/' .. tostring(w.minimized))\n"
        "  end\n"
        "  noctalia.state.set('list', table.concat(out, ' '))\n"
        "  noctalia.ext.focusWindow(list[1].id)\n"
        "  noctalia.ext.closeWindow(list[2].id)\n"
        "  noctalia.ext.focusWindow('')\n"
        "end)\n",
        {}
    );
    TEST_CHECK(pumpUntil([] { return hasState("test/extwin", "list"); }, std::chrono::seconds(2)));
    TEST_CHECK(
        scripting::PluginStateStore::instance().get("test/extwin", "list")
        == R"("0x1=Shell/kitty/kitty/2/true/false 0x2=Web/firefox/firefox/3/false/false")"
    );
    TEST_CHECK(pumpUntil([&actions] { return actions.size() >= 2; }, std::chrono::seconds(2)));
    pumpFor(std::chrono::milliseconds(20));
    TEST_CHECK((actions == std::vector<std::string>{"focus 0x1", "close 0x2"}));
    scripting::ext::setWindowSource({});
  }

  {
    // ext.barGeometry reads the source on the main loop; ext.watchBar gets every change until ext.unwatch.
    scripting::ext::BarGeometry top{
        .output = "DP-3", .bar = "default", .position = "top", .layer = "top", .x = 100.0F, .y = 0.0F,
        .width = 2360.0F, .height = 34.0F, .radiusTopLeft = 11.0F, .radiusTopRight = 11.0F,
        .radiusBottomRight = 11.0F, .radiusBottomLeft = 11.0F, .concaveTopLeft = true, .concaveTopRight = true,
    };
    scripting::ext::setBarGeometrySource([&top] { return std::vector<scripting::ext::BarGeometry>{top}; });
    scripting::ScriptRuntime runtime("test/extbar:bar", {}, api, {});
    runtime.start(
        "=bar",
        "local function describe(bars)\n"
        "  local out = {}\n"
        "  for _, b in bars do\n"
        "    table.insert(out, string.format('%s/%s/%s/%s %d,%d %dx%d r%d,%d c%s,%s,%s v%s a%s', b.output, b.bar,\n"
        "      b.position, b.layer, b.x, b.y, b.width, b.height, b.radius.topLeft, b.radius.bottomLeft,\n"
        "      tostring(b.concave.topLeft), tostring(b.concave.topRight), tostring(b.concave.bottomLeft),\n"
        "      tostring(b.visible), tostring(b.autoHide)))\n"
        "  end\n"
        "  return table.concat(out, ' ')\n"
        "end\n"
        "local n = 0\n"
        "local id = noctalia.ext.watchBar(function(bars) n += 1; noctalia.state.set('watch', n .. ':' .. describe(bars)) end)\n"
        "function stop() noctalia.state.set('unwatched', noctalia.ext.unwatch(id)) end\n"
        "noctalia.ext.barGeometry(function(bars) noctalia.state.set('now', describe(bars)) end)\n",
        {}
    );
    auto& store = scripting::PluginStateStore::instance();
    TEST_CHECK(pumpUntil([] { return hasState("test/extbar", "now"); }, std::chrono::seconds(2)));
    TEST_CHECK(
        store.get("test/extbar", "now") == R"("DP-3/default/top/top 100,0 2360x34 r11,11 ctrue,true,false vtrue afalse")"
    );
    pumpFor(std::chrono::milliseconds(20)); // the watch is registered on the main loop
    top.visible = false;
    top.layer = "overlay";
    scripting::ext::barGeometryChanged({top});
    TEST_CHECK(pumpUntil([] { return hasState("test/extbar", "watch"); }, std::chrono::seconds(2)));
    TEST_CHECK(
        store.get("test/extbar", "watch")
        == R"("1:DP-3/default/top/overlay 100,0 2360x34 r11,11 ctrue,true,false vfalse afalse")"
    );
    TEST_CHECK(runtime.enqueueCall("stop", {}));
    TEST_CHECK(pumpUntil([] { return hasState("test/extbar", "unwatched"); }, std::chrono::seconds(2)));
    TEST_CHECK(store.get("test/extbar", "unwatched") == "true");
    pumpFor(std::chrono::milliseconds(20));
    scripting::ext::barGeometryChanged({});
    pumpFor(std::chrono::milliseconds(50));
    TEST_CHECK(store.get("test/extbar", "watch").value_or("").starts_with(R"("1:)"));
    scripting::ext::setBarGeometrySource({});
  }

  std::filesystem::remove_all(root);
  return 0;
}
