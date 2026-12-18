// Minimal host for two Omarchy shell plugins (no Omarchy install needed).
//   expose.window-overview   (overlay, keepLoaded) -> Overview.qml
//   renanmt.switch-magic     (service)             -> SwitchMagic.qml
// Taken from batou-shell's omarchy-plugins-shell. Plugins live in
// $OMARCHY_CONFIG_DIR/plugins/<id>, settings in $OMARCHY_CONFIG_DIR/shell.json
// (plugins[] entries), as on Omarchy; OMARCHY_CONFIG_DIR is this folder's omarchy/
// (set by config/hypr/scripts/plugins-host, the only way it is started).
// Commons/ and Ui/ are copied from omarchy 4.6.1 (MIT); Commons/Color.qml takes
// Noctalia's wallpaper colours. IPC: config/hypr/scripts/plugins-host ipc call expose toggle
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

ShellRoot {
  id: host

  readonly property string home: Quickshell.env("HOME")
  readonly property string omarchyDir: Quickshell.env("OMARCHY_CONFIG_DIR") || Quickshell.shellPath("omarchy")
  readonly property string configPath: omarchyDir + "/shell.json"
  readonly property string pluginsDir: omarchyDir + "/plugins"
  readonly property var pluginIds: ["expose.window-overview", "renanmt.switch-magic"]

  // Force the Commons singletons up front so colours/fonts are ready before
  // the plugins bind to them.
  readonly property color _warmColor: Commons.Color.accent
  readonly property var _warmStyle: Style.font

  FileView {
    id: configFile
    path: host.configPath
    blockLoading: true
    printErrors: false
  }

  function readConfig() {
    configFile.reload()
    var text = String(configFile.text() || "")
    try {
      var parsed = JSON.parse(text)
      if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) return parsed
    } catch (e) {
      console.warn("omarchy-plugins-shell: shell.json unreadable:", e)
    }
    return null
  }

  // Same semantics as Omarchy's shell.updateEntryInline for plugins[] entries:
  // replace the entry with { id, ...settings }; return true when it changed.
  function updateEntryInline(pluginId, settings) {
    var id = String(pluginId || "")
    if (host.pluginIds.indexOf(id) === -1) return false
    var config = host.readConfig()
    if (!config) return false
    if (!Array.isArray(config.plugins)) config.plugins = []
    var next = { id: id }
    for (var k in settings) if (k !== "id") next[k] = settings[k]
    var found = false
    var dirty = false
    for (var i = 0; i < config.plugins.length; i++) {
      if (config.plugins[i] && config.plugins[i].id === id) {
        found = true
        if (JSON.stringify(config.plugins[i]) !== JSON.stringify(next)) {
          config.plugins[i] = next
          dirty = true
        }
      }
    }
    if (!found) { config.plugins.push(next); dirty = true }
    if (!dirty) return false
    configFile.setText(JSON.stringify(config, null, 2) + "\n")
    return true
  }

  function manifestFor(pluginId) {
    var dir = host.pluginsDir + "/" + pluginId
    var file = Qt.createQmlObject('import Quickshell.Io; FileView { blockLoading: true; printErrors: false }', host)
    file.path = dir + "/manifest.json"
    var manifest = null
    try { manifest = JSON.parse(String(file.text() || "")) } catch (e) {
      console.warn("omarchy-plugins-shell: bad manifest for " + pluginId + ": " + e)
    }
    file.destroy()
    if (!manifest) return null
    manifest.__sourceDir = dir
    return manifest
  }

  function entryUrl(manifest, kind) {
    if (!manifest || !manifest.entryPoints || !manifest.entryPoints[kind]) return ""
    return "file://" + manifest.__sourceDir + "/" + manifest.entryPoints[kind]
  }

  // The capability-scoped `shell` object Omarchy injects (PluginShellApi).
  component PluginShell: QtObject {
    required property string pluginId
    property var appLibrary: null
    property var bar: null
    property var barConfig: ({})
    property var idleConfig: ({})
    property bool sessionLocked: false
    function serviceFor(id) { return null }
    function firstPartyServiceFor(id) { return null }
    function pluginShellForBarEntry(ownerId, moduleName) { return null }
    function summon(id, payloadJson) { return false }
    // Exposé manages its own surface; nothing else to unwind here.
    function hide(id) { return true }
    function toggle(id, payloadJson) { return false }
    function isPluginOpen(id) { return false }
    function updateEntryInline(id, settings) {
      return String(id || "") === pluginId ? host.updateEntryInline(id, settings) : false
    }
    function mutateShellConfig(mutator) { return false }
  }

  PluginShell { id: exposeShell; pluginId: "expose.window-overview" }
  PluginShell { id: switchMagicShell; pluginId: "renanmt.switch-magic" }

  readonly property var exposeManifest: manifestFor("expose.window-overview")
  readonly property var switchMagicManifest: manifestFor("renanmt.switch-magic")

  function configure(item, shellApi, manifest) {
    if (!item) return
    if ("shell" in item) item.shell = shellApi
    if ("manifest" in item) item.manifest = JSON.parse(JSON.stringify(manifest))
  }

  Loader {
    id: exposeLoader
    source: host.entryUrl(host.exposeManifest, "overlay")
    active: source !== ""
    onLoaded: host.configure(item, exposeShell, host.exposeManifest)
    onStatusChanged: if (status === Loader.Error) console.warn("omarchy-plugins-shell: Exposé failed to load")
  }

  Loader {
    id: switchMagicLoader
    source: host.entryUrl(host.switchMagicManifest, "service")
    active: source !== ""
    onLoaded: host.configure(item, switchMagicShell, host.switchMagicManifest)
    onStatusChanged: if (status === Loader.Error) console.warn("omarchy-plugins-shell: Switch Magic failed to load")
  }
}
