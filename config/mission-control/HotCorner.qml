// The top-left hot corner: the pointer resting in the monitor's top-left corner for a moment opens Mission Control.
// Only where that corner is a corner of the whole layout (no monitor to the left of it or above it, so the pointer
// stops there instead of crossing over), and never over a fullscreen window.
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

PanelWindow {
    id: corner
    required property var ov
    readonly property var mon: Hyprland.monitorFor(screen)

    readonly property bool isCorner: {
        const m = mon
        if (!m) return false
        const x = m.x, y = m.y
        for (const o of Hyprland.monitors.values) {
            if (o === m) continue
            const w = o.lastIpcObject?.width ?? 0, h = o.lastIpcObject?.height ?? 0
            const t = o.lastIpcObject?.transform ?? 0, sc = o.lastIpcObject?.scale ?? 1
            const lw = (t % 2 ? h : w) / sc, lh = (t % 2 ? w : h) / sc
            const inside = (px, py) => px >= o.x && px < o.x + lw && py >= o.y && py < o.y + lh
            if (inside(x - 1, y) || inside(x, y - 1) || inside(x - 1, y - 1)) return false
        }
        return true
    }
    readonly property bool fullscreen: mon?.activeWorkspace?.lastIpcObject?.hasfullscreen === true

    visible: isCorner && !fullscreen
    color: "transparent"
    anchors { top: true; left: true }
    implicitWidth: 3
    implicitHeight: 3
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "yoake-mission-control-corner"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    Component.onCompleted: Hyprland.refreshMonitors()   // the monitors' sizes (lastIpcObject) for isCorner
    HoverHandler {
        id: hover
        onHoveredChanged: if (hovered) dwell.restart(); else dwell.stop()
    }
    // 120 ms: a pointer flung across the corner doesn't open it; one that stops there does. Once per visit.
    Timer { id: dwell; interval: 120; onTriggered: corner.ov.toggle() }
}
