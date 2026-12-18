// One monitor's Mission Control, as tsukiyo's Super+Tab on Caelestia: a drawer of this monitor's desktops slides out
// of Noctalia's top bar, and the current desktop's windows shrink out of where they are into a spread over the
// monitor's wallpaper (dimmed), which hides the real windows.
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets

PanelWindow {
    id: win
    readonly property var ovw: win
    required property var ov
    readonly property var c: ov.colors

    readonly property var mon: Hyprland.monitorFor(screen)
    readonly property int off: ov.offsetFor(screen?.name ?? "")
    readonly property int activeId: mon?.activeWorkspace?.id ?? -1
    readonly property bool isFocused: Hyprland.focusedMonitor === mon
    // a fullscreen window hides the bar (and covers the top layer): Mission Control goes on the overlay layer and the
    // drawer hangs from the screen's top edge
    readonly property bool fullscreen: mon?.activeWorkspace?.lastIpcObject?.hasfullscreen === true

    // 0 = closed, 1 = fully open. `go` flips a moment after the surface is mapped, so the animation never runs while
    // nothing is on screen yet.
    property bool go: false
    property real p: ov.open && go ? 1 : 0
    Timer { id: goTimer; interval: 45; onTriggered: win.go = true }
    Connections {
        target: win.ov
        function onOpenChanged() { if (win.ov.open) goTimer.restart(); else { goTimer.stop(); win.go = false } }
    }
    // true once the open animation is done: expensive capture work waits for it
    property bool settled: false
    Timer { id: settleTimer; interval: win.ov.dur(500) + 60; onTriggered: win.settled = true }
    Connections {
        target: win.ov
        function onOpenChanged() { if (win.ov.open) settleTimer.restart(); else { settleTimer.stop(); win.settled = false } }
    }
    // Caelestia's motion (its drawers and tsukiyo's spread): Material's expressive default spatial curve, 500 ms, with
    // a slight overshoot, the same both ways; the drawer and the windows move together on it
    Behavior on p {
        NumberAnimation { duration: win.ov.dur(500); easing.type: Easing.BezierSpline; easing.bezierCurve: [0.38, 1.21, 0.22, 1, 1, 1] }
    }
    readonly property real pt: p
    readonly property real fade: Math.max(0, Math.min(1, p))   // p overshoots a little: opacities stay in 0..1

    visible: ov.open || p > 0.001
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: fullscreen ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.namespace: "yoake-mission-control"
    WlrLayershell.keyboardFocus: ov.open && isFocused ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    // ---------- the bar the drawer hangs from ----------
    // Its bottom edge (`hyprctl layers -j`, shell.qml); over a fullscreen window there's no bar: the screen's top edge.
    readonly property var bar: fullscreen ? null : (ov.bars[screen?.name ?? ""] ?? null)
    readonly property real barBottom: bar ? bar.y + bar.h : 0
    readonly property real radius: 18          // the drawer's bottom corners and its flares into the bar

    // ---------- data ----------
    function windowsOn(wsId) {
        void Hyprland.toplevels.values.length
        return Hyprland.toplevels.values.filter(t => t.workspace && t.workspace.id === wsId
            && t.lastIpcObject && t.lastIpcObject.at && t.lastIpcObject.mapped !== false && !t.lastIpcObject.hidden)
            // reading order of where they really are, so swapping two windows swaps their spots in the spread too
            .sort((a, b) => (a.lastIpcObject.at[1] - b.lastIpcObject.at[1]) || (a.lastIpcObject.at[0] - b.lastIpcObject.at[0]))
    }
    function geom(t) {   // window rect relative to this monitor
        const o = t.lastIpcObject
        return { x: o.at[0] - (mon?.x ?? 0), y: o.at[1] - (mon?.y ?? 0), w: o.size[0], h: o.size[1] }
    }
    readonly property var current: windowsOn(activeId)

    // ---------- layout ----------
    // in monitor coordinates. The drawer: a row of cards (tsukiyo: 120 px tall at the screen's aspect, less on a
    // portrait screen so five fit), padded; the spread below it, windows at most 75% of their real size.
    readonly property real cardH: Math.round(Math.min(120, (width - 2 * pad - 4 * 18) / 5 * height / Math.max(1, width)))
    readonly property real cardW: Math.round(cardH * width / Math.max(1, height))
    readonly property real pad: 18
    readonly property real drawerW: 5 * cardW + 4 * 18 + 2 * pad
    readonly property real drawerH: cardH + 30 + 2 * pad      // 30: the number under each card
    readonly property real drawerX: Math.round((width - drawerW) / 2)
    readonly property real stripH: drawerH
    readonly property rect area: Qt.rect(90, barBottom + drawerH + 45, width - 180, height - barBottom - drawerH - 90)
    readonly property real maxScale: 0.75

    // Pick the row count that lets the windows be as big as possible; never upscale.
    function layout(list) {
        const n = list.length
        if (n === 0) return []
        const gap = 40
        let best = null
        for (let rows = 1; rows <= n; rows++) {
            const cols = Math.ceil(n / rows)
            const cw = (area.width - gap * (cols - 1)) / cols
            const ch = (area.height - gap * (rows - 1) - 30 * rows) / rows   // 30 = room for the hover title
            if (cw <= 0 || ch <= 0) continue
            let total = 0
            const sizes = list.map(t => {
                const g = geom(t)
                const s = Math.min(win.maxScale, cw / g.w, ch / g.h)
                total += g.w * s * g.h * s
                return { w: g.w * s, h: g.h * s }
            })
            if (!best || total > best.total) best = { rows, cols, cw, ch, sizes, total }
        }
        if (!best) return list.map(t => geom(t))
        const out = []
        const rowH = best.ch + 30
        const top = area.y + (area.height - (best.rows * rowH + gap * (best.rows - 1))) / 2
        for (let r = 0; r < best.rows; r++) {
            const items = best.sizes.slice(r * best.cols, (r + 1) * best.cols)
            const rowW = items.reduce((a, s) => a + s.w, 0) + gap * (items.length - 1)
            let x = area.x + (area.width - rowW) / 2
            items.forEach(s => {
                out.push({ x: x, y: top + r * (rowH + gap) + (best.ch - s.h) / 2, w: s.w, h: s.h })
                x += s.w + gap
            })
        }
        return out
    }
    
    // ---------- window captures ----------
    // One live capture per window on this monitor's desktops, kept for the daemon's lifetime. The spread thumbs
    // and the desktop-card minis only mirror these (ShaderEffectSource = GPU texture copy), so a thumb that is
    // (re)created while sliding between desktops, swapping or refreshing has a picture on its very first frame.
    readonly property var capWins: {
        void Hyprland.toplevels.values.length
        return Hyprland.toplevels.values.filter(t => t.wayland && t.workspace && t.workspace.id > off && t.workspace.id <= off + ov.link)
    }
    readonly property int capCount: capRep.count
    function capFor(t) {
        for (let i = 0; i < capRep.count; i++) { const c = capRep.itemAt(i); if (c && c.modelData === t) return c }
        return null
    }
    Item {
        visible: false
        Repeater {
            id: capRep
            model: ScriptModel { values: win.capWins }
            ScreencopyView {
                id: cv
                required property var modelData
                width: Math.max(16, modelData.lastIpcObject?.size?.[0] ?? 800)
                height: Math.max(16, modelData.lastIpcObject?.size?.[1] ?? 500)
                captureSource: kick ? null : modelData.wayland
                live: win.ov.open
                // a capture occasionally fails for good (its context ends): re-create it until a frame arrives
                property bool kick: false
                property int tries: 0
                Timer {
                    interval: 200; repeat: true
                    running: win.ov.open && !cv.hasContent && cv.tries < 8
                    onTriggered: { cv.tries++; cv.kick = true; Qt.callLater(() => cv.kick = false) }
                }
                onHasContentChanged: if (hasContent) tries = 0
                Connections { target: win.ov; function onOpenChanged() { if (!cv.hasContent) cv.tries = 0 } }
            }
        }
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) { win.ov.close(); event.accepted = true }
            else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
                const n = event.key - Qt.Key_0
                if (n <= win.ov.spaces) win.ov.gotoWorkspace(win.off + n, false)
                event.accepted = true
            }
            else if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
                win.step(event.key === Qt.Key_Right ? 1 : -1); event.accepted = true
            }
            else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && win.current.length > 0) {
                win.ov.focusWindow(win.current[0].address); event.accepted = true
            }
        }
        // click on nothing = close (onto the desktop being shown); scroll = slide between desktops
        MouseArea {
            anchors.fill: parent
            onClicked: win.ov.close()
            onWheel: wheel => {
                if (slideAnim.running) return
                const d = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : -wheel.angleDelta.x
                if (d !== 0) win.step(d < 0 ? 1 : -1)
            }
        }
    }

// ---------- the spread-out windows (two layers, so switching desktops slides) ----------
property int shownId: -1
property int prevId: -1
property int dir: 1          // +1 = new desktop comes in from the right
property real slide: 1
NumberAnimation { id: slideAnim; target: win; property: "slide"; from: 0; to: 1; duration: win.ov.dur(win.ov.open ? 342 : 171); easing.type: Easing.OutCubic }
onActiveIdChanged: {
    // also while the close animation runs, so the content never swaps in one frame
    if (visible && shownId > 0 && activeId > 0 && activeId !== shownId) {
        prevId = shownId
        dir = activeId > shownId ? 1 : -1
        shownId = activeId
        slideAnim.restart()
    } else {
        shownId = activeId
    }
}
Component.onCompleted: shownId = activeId
Connections {   // re-sync silently when opening (the desktop may have changed while closed)
    target: win.ov
    function onOpenChanged() { if (win.ov.open) { slideAnim.stop(); win.slide = 1; win.shownId = win.activeId } }
}
function step(d) {   // slide to the neighbouring desktop
    const cur = activeId - off
    const n = cur + d
    if (cur >= 1 && n >= 1 && n <= ov.spaces) ov.gotoWorkspace(off + n, false)
}

    // ---------- the backdrop: the monitor's wallpaper, dimmed, over the real windows ----------
    // (tsukiyo's: Caelestia's scrim at 0.35.) It fades in as the windows shrink away from their real spots, so at 0
    // the copies sit exactly on the real windows. It covers the bar's area too: desk/rules.lua draws this layer under
    // yoake/glass, so the bar blurs this backdrop, and the drawer below frosts the same picture to match it.
    Image {
        id: wall
        anchors.fill: parent
        source: win.ov.wallpaperFor(win.screen?.name ?? "")
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(win.width, win.height)
        asynchronous: true
        // ahead of the windows' own fade (p * 2.5): the real windows are hidden before their copies have moved far
        opacity: Math.min(1, win.fade * 3)
        visible: opacity > 0
    }
    Rectangle { anchors.fill: parent; color: "black"; opacity: 0.35 * Math.min(1, win.fade * 3); visible: opacity > 0 }

    // ---------- the drawer: slides out of the bar's bottom edge ----------
    // Caelestia's drawer motion: it moves down from behind its edge (clipped there) as it fades in. Glass like the
    // bar: the backdrop blurred, dimmed and tinted with the bar's surface colour at the bar's opacity. Square where it
    // meets the bar, with concave flares curving into it; rounded at the bottom.
    readonly property real drawerOff: (-drawerH - 5) * (1 - p)
    readonly property real shownH: Math.max(0, drawerH + drawerOff)      // how much is out below the bar
    // the flares and bottom corners shrink while only a few px are out, so a sliver never hangs 18 px curves
    readonly property real flareR: bar ? Math.min(radius, shownH / 2) : 0
    readonly property real cornerR: Math.min(radius, shownH / 2)
    readonly property color glass: Qt.alpha(c.surface, ov.barOpacity)
    Item {
        id: drawer
        x: win.drawerX - win.flareR
        y: win.barBottom
        width: win.drawerW + 2 * win.flareR
        height: win.shownH
        visible: height > 0.5
        clip: true

        // glass, cut to the drawer's shape below
        Item {
            anchors.fill: parent
            layer.enabled: true
            layer.effect: MultiEffect { maskEnabled: true; maskSource: shapeMask }
            MultiEffect {
                source: wall
                x: -drawer.x
                y: -drawer.y
                width: win.width
                height: win.height
                blurEnabled: true
                blurMax: 64
                blur: 1
                autoPaddingEnabled: false
            }
            Rectangle { anchors.fill: parent; color: "black"; opacity: 0.35 }
            // what Hyprland's blur does to the bar's glass (its defaults, desk/look.lua leaves them): contrast 0.8916
            // around 0.5, then brightness 0.8172, i.e. x * 0.7286 + 0.0443: black at 0.2376, then white at 0.0443
            Rectangle { anchors.fill: parent; color: "black"; opacity: 0.2376 }
            Rectangle { anchors.fill: parent; color: "white"; opacity: 0.0443 }
            Rectangle { anchors.fill: parent; color: win.glass }
        }
        // The shape: the flares (quarter circles cut out beside the top corners), straight sides, rounded bottom.
        Shape {
            id: shapeMask
            anchors.fill: parent
            visible: false
            layer.enabled: true
            preferredRendererType: Shape.CurveRenderer
            readonly property real r: win.flareR
            readonly property real k: win.cornerR
            readonly property real w: width
            readonly property real h: height
            ShapePath {
                strokeWidth: -1
                fillColor: "white"
                startX: 0; startY: 0
                PathLine { x: shapeMask.w; y: 0 }
                PathArc { x: shapeMask.w - shapeMask.r; y: shapeMask.r; radiusX: shapeMask.r; radiusY: shapeMask.r; direction: PathArc.Counterclockwise }
                PathLine { x: shapeMask.w - shapeMask.r; y: shapeMask.h - shapeMask.k }
                PathArc { x: shapeMask.w - shapeMask.r - shapeMask.k; y: shapeMask.h; radiusX: shapeMask.k; radiusY: shapeMask.k; direction: PathArc.Clockwise }
                PathLine { x: shapeMask.r + shapeMask.k; y: shapeMask.h }
                PathArc { x: shapeMask.r; y: shapeMask.h - shapeMask.k; radiusX: shapeMask.k; radiusY: shapeMask.k; direction: PathArc.Clockwise }
                PathLine { x: shapeMask.r; y: shapeMask.r }
                PathArc { x: 0; y: 0; radiusX: shapeMask.r; radiusY: shapeMask.r; direction: PathArc.Counterclockwise }
            }
        }

        // the desktops, sliding down with the drawer
        Row {
            id: cards
            x: win.flareR + win.pad
            y: win.drawerOff + win.pad
            spacing: 18
            Repeater {
                id: cardRep
                model: win.ov.spaces
                DesktopCard {
                    required property int index
                    num: index + 1
                    wsId: win.off + index + 1
                    win: ovw
                }
            }
        }
    }

    // ---------- the windows: shrink out of where they are into the spread (two layers, so desktops slide) ----------
    Spread {
        win: ovw
        wsId: win.prevId
        visible: slideAnim.running
        x: -win.dir * win.width * win.slide
    }
    Spread {
        id: spreadNow
        win: ovw
        wsId: win.shownId
        x: win.dir * win.width * (1 - win.slide)
    }

    // ---------- drag & drop (state lives in ov: a drag may start on one monitor and end on the other) ----------
    readonly property real gx0: mon?.x ?? 0     // this monitor's origin in Hyprland's global layout
    readonly property real gy0: mon?.y ?? 0
    function toGlobal(item, x, y) { const p = item.mapToItem(null, x, y); return Qt.point(p.x + gx0, p.y + gy0) }
    function hit(item, gx, gy) {    // global point inside item as drawn (scale transforms included)?
        if (!item || !item.visible) return false
        const a = item.mapToItem(null, 0, 0), b = item.mapToItem(null, item.width, item.height)
        const x = gx - gx0, y = gy - gy0
        return x >= Math.min(a.x, b.x) && x <= Math.max(a.x, b.x) && y >= Math.min(a.y, b.y) && y <= Math.max(a.y, b.y)
    }
    function isHere(gx, gy) { return gx >= gx0 && gx < gx0 + width && gy >= gy0 && gy < gy0 + height }
    // drag-reorder: the position (1..spaces) a desktop dragged from `num` would take with the pointer at global x `gx`.
    // Uses the Row's own slot positions (not the shifted drawing), so the gap doesn't feed back into the target.
    readonly property real cardStep: cardW + cards.spacing
    function insertIndex(num, gx) {
        let n = 1
        for (let i = 0; i < cardRep.count; i++) {
            const c = cardRep.itemAt(i)
            if (!c || c.num === num) continue
            if (gx > toGlobal(cards, c.x + c.width / 2, 0).x) n++
        }
        return n
    }
    readonly property var reorder: {      // { from, to } while a desktop of this strip is dragged (or just dropped)
        const d = ov.dragData
        if (ov.dragKind === "desktop" && d && d.mon === (screen?.name ?? "")) return { from: d.num, to: insertIndex(d.num, ov.dragX), live: true }
        const h = ov.reorderHold
        if (h && h.mon === (screen?.name ?? "")) return { from: h.from, to: h.to, live: false }
        return null
    }
    function cardAt(gx, gy) {
        for (let i = 0; i < cardRep.count; i++) { const c = cardRep.itemAt(i); if (c && hit(c.frameItem, gx, gy)) return c }
        return null
    }
    Connections {
        target: win.ov
        function onDropped(kind, d, gx, gy) {
            if (!d || !win.isHere(gx, gy)) return
            const card = win.cardAt(gx, gy)
            if (kind === "desktop") {          // reorder desktops (only within the strip it came from)
                if (d.mon !== win.screen.name) return
                const to = win.insertIndex(d.num, gx)
                if (to !== d.num) { win.ov.moveDesktop(d.num, to, d.mon); win.ov.dropResult = "move" }
                return
            }
            if (card) { if (card.wsId !== d.wsId) { win.ov.moveWindow(d.address, card.wsId); win.ov.dropResult = "move" } return }
            const t = spreadNow.thumbAt(gx, gy, d.address)
            if (t && spreadNow.wsId === d.wsId) {   // reorder
                const ws = spreadNow.wins
                win.ov.holdSwap({ a: d.address, b: t.address, aSlot: d.slot, bSlot: t.to,
                                  aIdx: ws.indexOf(d.toplevel), bIdx: ws.indexOf(t.toplevel) })
                win.ov.swapWindows(d.address, t.address); win.ov.dropResult = "swap"; return
            }
            if (win.shownId > 0 && win.shownId !== d.wsId) { win.ov.moveWindow(d.address, win.shownId); win.ov.dropResult = "move" }  // other monitor
        }
    }
    // stand-in for a window dragged over from the other monitor (the real thumb can't leave its own overlay):
    // a live capture of the same window, so it looks like the window itself crossed over
    Item {
        id: ghost
        readonly property bool on: win.ov.dragKind === "window" && !!win.ov.dragData
            && win.ov.dragData.mon !== (win.screen?.name ?? "") && win.isHere(win.ov.dragX, win.ov.dragY)
        readonly property var src: win.ov.dragData?.toplevel ?? null
        readonly property var sz: src?.lastIpcObject?.size ?? [16, 10]
        readonly property real k: Math.min(320 / Math.max(1, sz[0]), 220 / Math.max(1, sz[1]))
        readonly property bool overCard: on && (() => {
            const cd = win.cardAt(win.ov.dragX, win.ov.dragY)
            return !!cd && cd.wsId !== (win.ov.dragData?.wsId ?? -1)
        })()
        visible: on || opacity > 0
        opacity: on ? 0.92 : 0
        scale: !on ? 0.8 : overCard ? Math.min(0.6, win.cardW * 0.9 / Math.max(1, width)) : 1
        Behavior on opacity { NumberAnimation { duration: 108 } }
        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        z: 100
        width: sz[0] * k; height: sz[1] * k
        x: win.ov.dragX - win.gx0 - width / 2
        y: win.ov.dragY - win.gy0 - height / 2
        ClippingRectangle {
            anchors.fill: parent
            radius: 12
            color: ghostCap.hasContent ? "transparent" : win.c.surface_container   // keep translucent apps see-through
            border.width: 2
            border.color: win.c.primary
            // drawn through a ShaderEffectSource: a ScreencopyView drawn directly is treated as opaque by Qt
            // (translucent apps turn solid/dark), while the mirror keeps the capture's alpha
            Item {
                visible: false
                anchors.fill: parent
                ScreencopyView {
                    id: ghostCap
                    anchors.fill: parent
                    captureSource: ghost.on && ghost.src ? ghost.src.wayland : null
                    live: false
                }
            }
            ShaderEffectSource { anchors.fill: parent; sourceItem: ghostCap; live: true; visible: ghostCap.hasContent }
        }
    }
}
