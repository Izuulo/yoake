// One window in the spread: live capture that glides from where the window really is to its slot.
// Click = focus it. Drag onto a desktop in the strip = move it there. Hover x = close the window.
// (yoake: drop targets say so with a primary ring and growing, no badge; titles always under the window)
import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Wayland

Item {
    id: thumb
    required property var toplevel
    required property var win
    required property var from     // real geometry on the monitor
    required property var to       // slot in the spread
    readonly property var c: win.c
    readonly property real p: win.pt   // the windows' part of the open/close (OverviewWindow)
    readonly property string address: "0x" + toplevel.address.replace(/^0x/, "")
    readonly property Item bodyItem: body
    readonly property var ov: win.ov
    // is a global point inside this thumb's own slot? (the slot, not where the thumb is drawn: while it makes
    // room it moves away from the pointer, and testing the drawn spot would make it flip back and forth)
    function slotHit(gx, gy) {
        if (!parent || !win.isHere(gx, gy)) return false
        const a = parent.mapToItem(null, to.x, to.y)
        const x = gx - win.gx0, y = gy - win.gy0
        return x >= a.x && x <= a.x + to.w && y >= a.y && y <= a.y + to.h
    }
    // another window of this desktop is held over this one: dropping swaps the two (reorder)
    readonly property bool dropHot: ov.dragKind === "window" && !!ov.dragData && ov.dragData.address !== address
        && ov.dragData.wsId === (toplevel.workspace?.id ?? -2) && ov.dragData.mon === (win.screen?.name ?? "")
        && slotHit(ov.dragX, ov.dragY)
    // ...and makes room: it slides into the dragged window's slot (fitted, keeping its own shape), showing the swap
    readonly property var shown: {
        const ps = ov.pendingSwap   // dropped swap, waiting for Hyprland: stay in the swapped spot
        const s = ps && ps.a === address ? ps.bSlot : ps && ps.b === address ? ps.aSlot
                : dropHot ? ov.dragData.slot : null
        if (!s) return to
        const k = Math.min(s.w / Math.max(1, to.w), s.h / Math.max(1, to.h))
        const w = to.w * k, h = to.h * k
        return { x: s.x + (s.w - w) / 2, y: s.y + (s.h - h) / 2, w: w, h: h }
    }
    // the dragged window is over a desktop card it can move to
    readonly property bool overCard: dragging && !away && (() => {
        const cd = win.cardAt(ov.dragX, ov.dragY)
        return !!cd && cd.wsId !== (toplevel.workspace?.id ?? -1)
    })()

    // Laid out once at its final slot; the open/close motion is a pure GPU transform (no per-frame
    // resizing of the capture or re-clipping), so it stays smooth.
    x: shown.x
    y: shown.y
    width: shown.w
    height: shown.h
    transform: [
        Scale {
            origin.x: 0; origin.y: 0
            xScale: thumb.from.w / Math.max(1, thumb.to.w) * (1 - thumb.p) + thumb.p
            yScale: thumb.from.h / Math.max(1, thumb.to.h) * (1 - thumb.p) + thumb.p
        },
        Translate {
            x: (thumb.from.x - thumb.to.x) * (1 - thumb.p)
            y: (thumb.from.y - thumb.to.y) * (1 - thumb.p)
        }
    ]
    // Hovered = the pointer is on the card as drawn (the hover handler sits on the zoomed body, with a margin, so
    // the edge doesn't drop the hover) or on the close x, which hangs half outside the card's top-left corner.
    readonly property bool hovered: hover.hovered || closeHover.hovered
    // hover / drag highlight, animated on its own so it never lags the motion
    property real hl: (thumb.hovered && thumb.win.ov.open) || thumb.dragging || dropHot ? 1 : 0
    Behavior on hl { NumberAnimation { duration: 108 } }
    z: thumb.dragging ? 10 : thumb.hovered ? 2 : 1

    // ---- dragging ----
    // Pick it up and it shrinks toward the pointer (so it ends up centred under it), follows 1:1, and on release
    // either glides back to its slot (dropped on nothing), or fades out where it was dropped (moved away).
    property bool dragging: false
    property bool moved: false          // this press turned into a drag (so it's not a click)
    property bool gone: false           // dropped onto another desktop / monitor: hide until the refresh removes it
    property point press: Qt.point(0, 0)
    property point ptr: Qt.point(0, 0)
    property real grab: 0               // 0 -> 1 right after pickup: from "held where grabbed" to "centred under the pointer"
    NumberAnimation { id: grabAnim; target: thumb; property: "grab"; from: 0; to: 1; duration: 180; easing.type: Easing.OutCubic }
    // after a drop that doesn't move the window away: 0 -> 1 from "small, under the pointer" to "full size in its slot"
    property real land: 1
    readonly property bool landing: land < 1
    property point landFrom: Qt.point(0, 0)      // visual centre at release, in the thumb's parent's coordinates
    property real landScale: 1
    NumberAnimation { id: landAnim; target: thumb; property: "land"; from: 0; to: 1; duration: 306; easing.type: Easing.OutBack; easing.overshoot: 0.6 }
    Timer { id: unGone; interval: 900; onTriggered: thumb.gone = false }   // in case the move didn't happen
    // pointer is over the other monitor: the ghost over there takes over
    readonly property bool away: dragging && !thumb.win.isHere(ov.dragX, ov.dragY) && ov.dragX > -1e8

    // slot changes (a swap, a window closing) glide instead of jumping
    Behavior on x { enabled: thumb.p > 0.99; NumberAnimation { duration: 234; easing.type: Easing.OutCubic } }
    Behavior on y { enabled: thumb.p > 0.99; NumberAnimation { duration: 234; easing.type: Easing.OutCubic } }
    Behavior on width { enabled: thumb.p > 0.99; NumberAnimation { duration: 234; easing.type: Easing.OutCubic } }
    Behavior on height { enabled: thumb.p > 0.99; NumberAnimation { duration: 234; easing.type: Easing.OutCubic } }

    // under the body, so the close button above it gets its clicks first
    MouseArea {
        id: ma
        anchors.fill: parent
        onPressed: mouse => { thumb.press = Qt.point(mouse.x, mouse.y); thumb.moved = false }
        onPositionChanged: mouse => {
            if (!pressed) return
            if (!thumb.dragging) {
                if (Math.hypot(mouse.x - thumb.press.x, mouse.y - thumb.press.y) < 12) return
                thumb.dragging = true; thumb.moved = true; grabAnim.restart()
            }
            thumb.ptr = Qt.point(mouse.x, mouse.y)
            // global position, so the other monitor's overlay can take the drop too
            const g = thumb.win.toGlobal(ma, mouse.x, mouse.y)
            thumb.ov.dragMove("window", { address: thumb.address, wsId: thumb.toplevel.workspace?.id ?? -1,
                mon: thumb.win.screen?.name ?? "", appId: thumb.toplevel.wayland?.appId ?? "", toplevel: thumb.toplevel,
                slot: thumb.to }, g.x, g.y)
        }
        onReleased: {
            if (!thumb.dragging) return
            const r = thumb.ov.dragEnd()
            if (r === "move") { thumb.gone = true; unGone.restart() }
            else {
                // land: grow back to full size out of where it is now (under the pointer), position and size on one curve
                thumb.landFrom = Qt.point(thumb.x + body.x + body.width / 2, thumb.y + body.y + body.height / 2)
                thumb.landScale = body.scale
                thumb.land = 0
                landAnim.restart()
            }
            thumb.dragging = false
        }
        onCanceled: { if (thumb.dragging) { thumb.dragging = false; thumb.ov.dragKind = ""; thumb.ov.dragData = null } }
        onClicked: if (!thumb.moved && !closeHover.hovered) thumb.win.ov.focusWindow(thumb.address)
    }

    // the part that actually moves when dragging
    Item {
        id: body
        width: thumb.width
        height: thumb.height
        // while dragging: offset so the pointer keeps its grip, easing into "centred under the pointer" as it shrinks
        property real dx: thumb.dragging ? (thumb.ptr.x - thumb.press.x) * (1 - thumb.grab) + (thumb.ptr.x - width / 2) * thumb.grab
            : thumb.landing ? (thumb.landFrom.x - thumb.x - width / 2) * (1 - thumb.land) : 0
        property real dy: thumb.dragging ? (thumb.ptr.y - thumb.press.y) * (1 - thumb.grab) + (thumb.ptr.y - height / 2) * thumb.grab
            : thumb.landing ? (thumb.landFrom.y - thumb.y - height / 2) * (1 - thumb.land) : 0
        x: dx; y: dy
        // on the body, not the thumb: the hover zoom grows the card ~12px past the thumb's bounds, and testing the
        // unzoomed bounds dropped the hover (and the x with it) right where the x is drawn
        HoverHandler { id: hover; margin: 14; cursorShape: Qt.PointingHandCursor }
        Behavior on x { enabled: !thumb.dragging && !thumb.gone && !thumb.landing; NumberAnimation { duration: 288; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
        Behavior on y { enabled: !thumb.dragging && !thumb.gone && !thumb.landing; NumberAnimation { duration: 288; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
        // hover zoom is multiplied by p, so while closing it melts away with the motion and the thumb
        // lands at exactly the real window's size (no 3% snap at the end)
        property real hz: thumb.hovered && thumb.win.ov.open ? 1 : 0
        Behavior on hz { NumberAnimation { duration: 153; easing.type: Easing.OutCubic } }
        property real dh: thumb.dropHot ? 1 : 0
        Behavior on dh { NumberAnimation { duration: 153; easing.type: Easing.OutCubic } }
        // shrink to roughly desktop-card size, so it's clear it can be dropped on one
        // and smaller still over a desktop card ("drop it in there")
        property real dragScale: thumb.overCard ? Math.min(0.35, thumb.win.cardW * 0.9 / Math.max(1, thumb.width))
            : thumb.dragging ? Math.min(0.5, thumb.win.cardW * 1.8 / Math.max(1, thumb.width)) : thumb.gone ? 0.3 : 1
        Behavior on dragScale { NumberAnimation { duration: 198; easing.type: Easing.OutCubic } }
        readonly property real zoom: 1 + (0.03 * hz + 0.05 * dh) * thumb.p
        scale: thumb.landing ? thumb.landScale + (zoom - thumb.landScale) * thumb.land : dragScale * zoom
        opacity: thumb.gone || thumb.away ? 0 : thumb.dragging ? 0.92 : 1
        Behavior on opacity { NumberAnimation { duration: 126 } }

        ClippingRectangle {
            anchors.fill: parent
            // on screen the corners go from Hyprland's 8px (closed) to 12px (open); undo the Scale transform
            radius: (8 + 4 * Math.max(0, Math.min(1, thumb.p))) / Math.max(0.01, thumb.from.w / Math.max(1, thumb.to.w) * (1 - thumb.p) + thumb.p)
            // transparent until the first frame arrives: at open the thumb sits right on the real window,
            // so showing nothing is invisible, whereas a grey box + app icon flashed for a frame or two.
            // Also transparent once it HAS a frame: translucent apps (kitty, Luciole) then show the blurred
            // wallpaper behind the overview like Hyprland's blur, instead of going solid over a grey box.
            color: !cap.seen && (noFrame.stale || thumb.p > 0.5) ? thumb.c.surface_container : "transparent"
            // mirror of this window's shared capture (OverviewWindow capRep)
            ShaderEffectSource {
                id: cap
                readonly property var src: { void thumb.win.capCount; return thumb.win.capFor(thumb.toplevel) }
                readonly property bool hasContent: !!src && src.hasContent
                // captures fail at random (NVIDIA) and drop their picture until the retry ~200ms later; instead of
                // blinking to empty/grey, freeze on the last good frame (live off keeps the texture) until it's back
                property bool seen: false
                onHasContentChanged: if (hasContent) seen = true
                onSrcChanged: seen = hasContent
                anchors.fill: parent
                sourceItem: src
                live: hasContent
                visible: seen
                // at p=0 the thumb sits exactly on the real window; a translucent thumb over the translucent real
                // window looked darker for the first/last frames, then popped back as the overlay unmapped.
                // Fade the picture in over the first part of the open, so the ends show only the real window.
                opacity: Math.max(0, Math.min(1, thumb.p * 2.5))
            }
            // still no frame after a while (capture failed) -> app icon
            Timer {
                id: noFrame
                property bool stale: false
                interval: 400
                running: thumb.win.visible && !cap.seen
                onTriggered: stale = true
                onRunningChanged: if (running) stale = false
            }
            IconImage {
                anchors.centerIn: parent
                visible: !cap.seen && noFrame.stale && source != ""
                implicitSize: Math.min(parent.width, parent.height) * 0.35
                source: {
                    const id = thumb.toplevel.wayland?.appId ?? ""
                    const e = DesktopEntries.heuristicLookup(id)
                    return Quickshell.iconPath(e?.icon ?? id, true)
                }
            }
        }

        // outline (tsukiyo's): thin and faint, the primary colour when hovered or held. Inside the body, before the
        // close button, so the button draws over it (drawn after the body, it covered the button)
        Rectangle {
            anchors.fill: parent
            anchors.margins: -2
            radius: 14
            color: "transparent"
            opacity: Math.max(0, Math.min(1, thumb.p))
            border.width: thumb.hl > 0.5 ? 3 : 1
            border.color: Qt.tint(Qt.alpha(thumb.c.outline, 0.4), Qt.alpha(thumb.c.primary, thumb.hl))
        }

        // close window (hover)
        Rectangle {
            visible: thumb.hovered && !thumb.dragging && thumb.p > 0.95
            x: -10; y: -10
            width: 26; height: 26; radius: 13
            color: closeHover.hovered ? thumb.c.error : thumb.c.surface_container_high
            border.width: 1
            border.color: Qt.alpha(thumb.c.outline, 0.6)
            Text {
                anchors.centerIn: parent
                text: "󰅖"
                color: closeHover.hovered ? thumb.c.surface : thumb.c.on_surface
                font.family: thumb.ov.font
                font.pixelSize: 14
            }
            HoverHandler { id: closeHover; cursorShape: Qt.PointingHandCursor }
            // exclusive grab on press, so the thumb's MouseArea underneath can't turn a wobbly click into a drag
            TapHandler {
                gesturePolicy: TapHandler.ReleaseWithinBounds
                onTapped: thumb.win.ov.closeWindow(thumb.address)
            }
        }
    }

    // title under the window, in a pill, on hover
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.bottom
        anchors.topMargin: 8
        visible: thumb.p > 0.9 && !thumb.dragging && !thumb.gone
        opacity: thumb.hovered ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: thumb.ov.dur(150) } }
        width: Math.min(titleText.implicitWidth + 30, Math.max(160, thumb.width))
        height: titleText.implicitHeight + 10
        radius: height / 2
        color: Qt.alpha(thumb.c.surface_container_high, 0.95)
        Text {
            id: titleText
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 30)
            elide: Text.ElideRight
            text: thumb.toplevel.title || thumb.toplevel.wayland?.appId || ""
            color: thumb.c.on_surface
            font.family: thumb.ov.font
            font.pixelSize: 13
        }
    }
}
