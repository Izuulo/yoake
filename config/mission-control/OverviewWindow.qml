// One monitor's Mission Control: Noctalia's top bar unfolds into a sheet of the same glass, holding the row of this
// monitor's desktops and the current desktop's windows spread out below it.
import QtQuick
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
    // a fullscreen window hides the bar (and covers the top layer): the sheet goes on the overlay layer and floats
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
    Timer { id: settleTimer; interval: win.ov.dur(220) + 120; onTriggered: win.settled = true }
    Connections {
        target: win.ov
        function onOpenChanged() { if (win.ov.open) settleTimer.restart(); else { settleTimer.stop(); win.settled = false } }
    }
    // the sheet unfolds (OutCubic, as Noctalia's attached panels) and folds back up (InOutQuad)
    Behavior on p { NumberAnimation { duration: win.ov.dur(win.ov.open ? 220 : 180); easing.type: win.ov.open ? Easing.OutCubic : Easing.InOutQuad } }
    // the windows' part of the motion: starts a quarter in on the way open (the desktop row comes first), and is done
    // a quarter before the end on the way closed, so the thumbs are back on their windows while the sheet still folds
    readonly property real pt: Math.max(0, Math.min(1, (p - 0.25) / 0.75))

    visible: ov.open || p > 0.001
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: fullscreen ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.namespace: "yoake-mission-control"
    WlrLayershell.keyboardFocus: ov.open && isFocused ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    // ---------- the sheet: the bar, grown down ----------
    readonly property var bar: fullscreen ? null : (ov.bars[screen?.name ?? ""] ?? null)
    readonly property real barR: Math.min(ov.barRadius, (bar?.h ?? 0) / 2)
    readonly property real sheetX: bar ? bar.x : 89
    readonly property real sheetW: bar ? bar.w : width - 2 * sheetX
    readonly property real sheetTop: bar ? bar.y + bar.h : 24
    readonly property real sheetH: Math.max(0, height - sheetTop - 24)
    readonly property real radius: 18
    readonly property real shownH: Math.round(sheetH * p)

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
    // in monitor coordinates, inside the sheet: the desktop row at its top, the spread below
    readonly property real stripH: cardH + 56
    readonly property real cardH: height > width ? 150 : Math.round(Math.min(104, sheetH * 0.08 + 20))   // portrait: taller, as the cards are narrow
    readonly property real cardW: cardH * width / Math.max(1, height)
    readonly property rect area: Qt.rect(sheetX + 64, sheetTop + stripH + 16, sheetW - 128, sheetH - stripH - 64)

    // Pick the row count that lets the windows be as big as possible; never upscale.
    function layout(list) {
        const n = list.length
        if (n === 0) return []
        const gap = 36
        let best = null
        for (let rows = 1; rows <= n; rows++) {
            const cols = Math.ceil(n / rows)
            const cw = (area.width - gap * (cols - 1)) / cols
            const ch = (area.height - gap * (rows - 1) - 34 * rows) / rows   // 34 = title under each
            if (cw <= 0 || ch <= 0) continue
            let total = 0
            const sizes = list.map(t => {
                const g = geom(t)
                const s = Math.min(1, cw / g.w, ch / g.h)
                total += g.w * s * g.h * s
                return { w: g.w * s, h: g.h * s }
            })
            if (!best || total > best.total) best = { rows, cols, cw, ch, sizes, total }
        }
        if (!best) return list.map(t => geom(t))
        const out = []
        const rowH = best.ch + 34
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

    // ---------- the sheet ----------
    // Glass like the bar's: the palette's surface colour at the bar's opacity, blurred by Hyprland (desk/rules.lua puts
    // this layer under the bar's tint, as Spotlight). Its height unfolds from the bar's bottom edge; the corner pieces fill
    // the bar's rounded bottom corners, so bar and sheet read as one shape.
    readonly property color glass: Qt.alpha(c.surface, ov.barOpacity)
    Rectangle {
        id: sheet
        x: win.sheetX; y: win.sheetTop
        width: win.sheetW; height: win.shownH
        visible: height > 0
        color: win.glass
        topLeftRadius: win.bar ? 0 : Math.min(win.radius, height / 2)
        topRightRadius: topLeftRadius
        bottomLeftRadius: Math.min(win.radius, height / 2)
        bottomRightRadius: bottomLeftRadius
    }
    Repeater {   // left and right: the square beside the bar's bottom corner, less the bar's quarter circle
        model: win.bar && win.barR > 0 ? 2 : 0
        Shape {
            required property int index
            readonly property real r: win.barR
            visible: win.shownH > 0
            x: index === 0 ? win.sheetX : win.sheetX + win.sheetW - r
            y: win.sheetTop - r
            width: r; height: r
            transform: Scale { origin.x: width / 2; xScale: index === 0 ? 1 : -1 }
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: -1
                fillColor: win.glass
                startX: 0; startY: 0
                PathLine { x: 0; y: r }
                PathLine { x: r; y: r }
                PathArc { x: 0; y: 0; radiusX: r; radiusY: r; direction: PathArc.Clockwise }
            }
        }
    }

    // ---------- inside the sheet: clipped to it as it unfolds ----------
    Item {
        id: clipBox
        x: win.sheetX; y: win.sheetTop
        width: win.sheetW; height: win.shownH
        clip: true
        Item {
            // monitor coordinates inside
            x: -win.sheetX; y: -win.sheetTop
            width: win.width; height: win.height

            // ---------- the desktop strip ----------
            Item {
                id: strip
                height: win.stripH
                x: win.sheetX
                width: win.sheetW
                y: win.sheetTop - win.stripH * 0.3 * (1 - win.p)
                opacity: Math.min(1, win.p * 2)

                Row {
                    id: cards
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 24
                    spacing: 22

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

            // the windows, flying from where they really are (WindowThumb, p = win.pt)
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

        }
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
