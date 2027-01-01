// yoake's Mission Control: every window of the current desktop spread out as a live preview, a row of the desktops
// above, on every monitor: tsukiyo's Super+Tab (Caelestia's drawer + spread), hung from Noctalia's top bar.
// Ported from my earlier Quickshell overview (2026-12-04); spec: docs/specs/2026-12-17-mission-control-design.md.
//
// Daemon:  config/hypr/scripts/mission-control (started by desk/execs.lua, with the GBM shim preloaded)
// Toggle:  Super+Tab = hl.dsp.global("yoake:mission-control"), the top-left hot corner, or
//          scripts/mission-control toggle (= qs -p <this folder> ipc call mission-control toggle)
//
// Desktops are linked pairs (1-5 on the main monitor <-> 6-10 on the side one; which monitor has which comes from
// Hyprland's workspace rules), five per monitor, fixed. Reordering them goes through desk/workspaces.lua
// (spaces_swap / spaces_move, called with `hyprctl repl`).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

ShellRoot {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property int link: 5      // desktops per monitor (LINK in desk/workspaces.lua)
    readonly property int spaces: link
    // monitor -> offset of its desktops (offset+1 .. offset+5): the lowest numbered workspace Hyprland's rules bind
    // to it, minus 1. A monitor without numbered rules has offset 0.
    property var offsets: ({})
    Process {
        id: rules
        command: ["hyprctl", "workspacerules", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const out = {}
                    for (const r of JSON.parse(text)) {
                        if (!r || !r.monitor || !/^\d+$/.test(String(r.workspaceString))) continue
                        const off = parseInt(r.workspaceString) - 1
                        if (!(r.monitor in out) || off < out[r.monitor]) out[r.monitor] = off
                    }
                    root.offsets = out
                } catch (e) {}
            }
        }
    }
    function offsetFor(monitorName) { return offsets[monitorName] || 0 }

    // ---- the bar it grows out of ----
    // bars[monitor] = { x, y, w, h } of Noctalia's top bar in monitor coordinates (from `hyprctl layers -j`: the bar
    // has no shadow here, so its surface is its shape). A monitor without one: the drawer hangs from the screen top.
    property var bars: ({})
    Process {
        id: layers
        command: ["hyprctl", "layers", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const mons = {}
                    for (const m of Hyprland.monitors.values) mons[m.name] = m
                    const out = {}
                    const all = JSON.parse(text)
                    for (const name in all) {
                        const m = mons[name]
                        for (const lvl in all[name].levels) for (const l of all[name].levels[lvl]) {
                            if (l.namespace !== "noctalia-bar-default" || l.h <= 0 || l.h > l.w) continue   // a top bar
                            out[name] = { x: l.x - (m?.x ?? 0), y: l.y - (m?.y ?? 0), w: l.w, h: l.h }
                        }
                    }
                    root.bars = out
                } catch (e) {}
            }
        }
    }
    // Noctalia's settings this follows: the bar's tint, and the animation switch and speed
    property real barOpacity: 0.6
    property real barRadius: 11
    property bool animate: true
    property real speed: 1
    function dur(ms) { return animate ? ms / speed : 0 }
    Process {
        id: settings
        command: ["sh", "-c", "for k in bar.default.background_opacity shell.animation.enabled shell.animation.speed bar.default.radius; "
                            + "do printf '%s\\n' \"$(noctalia msg config-get \"$k\" 2>/dev/null)\"; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = text.split("\n")
                const o = parseFloat(v[0]); if (o >= 0 && o <= 1) root.barOpacity = o
                root.animate = v[1] !== "false"
                const s = parseFloat(v[2]); root.speed = s > 0 ? s : 1
                const r = parseFloat(v[3]); if (r >= 0) root.barRadius = r
            }
        }
    }
    FileView {   // Settings window changes land here
        path: root.home + "/.local/state/noctalia/settings.toml"
        watchChanges: true
        printErrors: false
        onFileChanged: if (!settings.running) settings.running = true
    }
    // each monitor's wallpaper (Noctalia's), for the desktop cards
    property var wallpapers: ({})
    Process {
        id: walls
        command: ["sh", "-c", "for m in $(hyprctl monitors -j | jq -r '.[].name'); do "
                            + "printf '%s\\t%s\\n' \"$m\" \"$(noctalia msg wallpaper-get \"$m\" 2>/dev/null)\"; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = {}
                for (const line of text.split("\n")) {
                    const i = line.indexOf("\t")
                    if (i > 0 && line.slice(i + 1).startsWith("/")) out[line.slice(0, i)] = "file://" + line.slice(i + 1)
                }
                root.wallpapers = out
            }
        }
    }
    function wallpaperFor(monitorName) { return wallpapers[monitorName] || "" }

    function reloadLooks() {
        if (!rules.running) rules.running = true
        if (!layers.running) layers.running = true
        if (!settings.running) settings.running = true
        if (!walls.running) walls.running = true
    }
    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            if (ev.name === "configreloaded" || ev.name === "monitoraddedv2" || ev.name === "monitorremovedv2") root.reloadLooks()
        }
    }

    // workspaces unlinked (Super+K)? desk/workspaces.lua pokes `ipc call mission-control refresh` when it toggles
    property bool unlinked: false
    Process {
        id: linkCheck
        command: ["test", "-e", root.home + "/.cache/tsukiyo-workspaces-unlinked"]
        onExited: code => root.unlinked = code === 0
    }
    Component.onCompleted: { linkCheck.running = true; reloadLooks() }

    // ---- colours: Noctalia's wallpaper scheme, as hex (its yoake_skwd template writes this file) ----
    // Only "#rrggbb" values get through: a role name handed to a QML colour draws black.
    readonly property var defaultColors: ({
        primary: "#bac7e3", on_primary: "#243147", primary_container: "#5a6780", secondary: "#c2c6d3",
        tertiary: "#debdd8", surface: "#131315", surface_container: "#1f1f21", surface_container_high: "#2a2a2c",
        on_surface: "#e4e2e4", on_surface_variant: "#c5c6cd", outline: "#8f9097", error: "#ffb4ab"
    })
    property var colors: defaultColors
    FileView {
        path: root.home + "/.local/state/yoake/skwd-colors.json"
        watchChanges: true
        onFileChanged: reload()
        printErrors: false
        onLoaded: {
            try {
                const read = JSON.parse(text()), out = Object.assign({}, root.defaultColors)
                for (const k in out) if (/^#[0-9a-fA-F]{6}$/.test(String(read[k] || ""))) out[k] = read[k]
                root.colors = out
            } catch (e) {}
        }
    }
    readonly property string font: "monospace"   // fontconfig's (FiraCode Nerd Font here)

    property bool open: false
    // bumped on every open so thumbnails re-capture
    property int openSerial: 0

    // ---- talking to Hyprland (Lua config) ----
    function hypr(lua) { Quickshell.execDetached(["hyprctl", "dispatch", lua]) }
    function hyprRepl(lua) { Quickshell.execDetached(["hyprctl", "repl", lua]) }

    function focusWindow(address) {
        hypr('hl.dsp.focus({ window = "address:' + address + '" })')
        close()
    }
    function moveWindow(address, wsId) {
        hypr('hl.dsp.window.move({ workspace = ' + wsId + ', window = "address:' + address + '", follow = false })')
        refreshSoon.restart()
    }
    function closeWindow(address) {
        hypr('hl.dsp.window.close({ window = "address:' + address + '" })')
        refreshSoon.restart()
    }
    function gotoWorkspace(wsId, andClose) {
        hypr('hl.dsp.focus({ workspace = ' + wsId + ' })')
        if (andClose) close()
        else refreshSoon.restart()
    }
    function swapWindows(a, b) {   // reorder: the two windows trade places in the tiling layout
        hypr('hl.dsp.window.swap({ window = "address:' + a + '", other = "address:' + b + '" })')
        refreshSoon.restart()
    }
    // a window swap that was dropped but Hyprland hasn't reported back yet: { a, b, aSlot, bSlot, aIdx, bIdx }.
    // The two thumbs hold their swapped spots from the moment of the drop, so they don't bounce back to the
    // old spots and then animate again when the new order arrives. Spread clears it once the order has changed.
    property var pendingSwap: null
    Timer { id: pendingTimeout; interval: 1500; onTriggered: root.pendingSwap = null }
    function holdSwap(info) { pendingSwap = info; pendingTimeout.restart() }
    // drag-reorder: desktop `from` goes to position `to`, the ones between shift by one (workspaces.lua spaces_move).
    // reorderHold keeps the row drawn in the new order until the refreshed contents arrive, so nothing bounces.
    property var reorderHold: null        // { from, to, mon }
    Timer { id: reorderHoldEnd; interval: 420; onTriggered: root.reorderHold = null }
    function moveDesktop(from, to, monitorName) {
        reorderHold = { from: from, to: to, mon: monitorName }; reorderHoldEnd.restart()
        hyprRepl('return spaces_move(' + from + ', ' + to + ', "' + monitorName + '")'); refreshSoon.restart()
    }

    // ---- dragging, shared by every monitor's overlay ----
    // Wayland keeps sending the pointer to the surface where the drag started, even over the other monitor,
    // so the source reports global (layout) coordinates here and every overlay hit-tests its own targets.
    property string dragKind: ""          // "" | "window" | "desktop"
    property var dragData: null           // window: { address, wsId, mon, appId }   desktop: { num, mon }
    property real dragX: -1e9
    property real dragY: -1e9
    signal dropped(string kind, var data, real gx, real gy)
    function dragMove(kind, data, gx, gy) { dragKind = kind; dragData = data; dragX = gx; dragY = gy }
    function dragEnd() {
        const k = dragKind, d = dragData, x = dragX, y = dragY
        dragKind = ""; dragData = null; dragX = -1e9; dragY = -1e9
        dropResult = ""
        if (k !== "") dropped(k, d, x, y)
        return dropResult     // what the drop did: "" (nothing, spring back) | "move" | "swap"
    }
    property string dropResult: ""

    function refresh() {
        Hyprland.refreshMonitors()
        Hyprland.refreshWorkspaces()
        Hyprland.refreshToplevels()
    }
    Timer {
        id: refreshSoon; interval: 120
        onTriggered: {
            if (closing.running) { restart(); return }   // never rebuild the thumbnails mid-close (= twitch)
            root.refresh(); if (root.open) root.openSerial++
        }
    }
    // the close animation's length (+ margin); data refreshes wait until it's done
    Timer { id: closing; interval: root.dur(200) + 60 }

    function show() {
        if (open) return
        closing.stop(); refresh(); reloadLooks(); linkCheck.running = true
        openSerial++; open = true
    }
    function close() { if (!open) return; dragKind = ""; dragData = null; closing.restart(); open = false }
    function toggle() { if (open) close(); else show() }

    // Keep geometry fresh while open (windows move, close, open)
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            const n = event.name
            if (n === "openwindow" || n === "closewindow" || n === "movewindow" || n === "movewindowv2"
                || n === "changefloatingmode" || n === "fullscreen" || n === "workspace" || n === "workspacev2"
                || n === "createworkspace" || n === "destroyworkspace")
                refreshSoon.restart()
        }
    }

    // Super+Tab: desk/binds.lua binds hl.dsp.global("yoake:mission-control") straight to this (no process spawn)
    GlobalShortcut {
        appid: "yoake"
        name: "mission-control"
        description: "Toggle Mission Control"
        onPressed: root.toggle()
    }

    IpcHandler {
        target: "mission-control"
        function toggle(): void { root.toggle() }
        function open(): void { root.show() }
        function close(): void { root.close() }
        // the link state changed (Super+K), or the bar / settings did
        function refresh(): void { linkCheck.running = true; root.reloadLooks(); refreshSoon.restart() }
    }

    // the top-left hot corner, on each monitor whose top-left is a corner of the whole layout (YOAKE_MC_NO_CORNER=1:
    // none, for a test daemon run beside the real one)
    Variants {
        model: Quickshell.env("YOAKE_MC_NO_CORNER") ? [] : Quickshell.screens
        HotCorner {
            required property var modelData
            screen: modelData
            ov: root
        }
    }

    Variants {
        model: Quickshell.screens
        OverviewWindow {
            required property var modelData
            screen: modelData
            ov: root
        }
    }
}
