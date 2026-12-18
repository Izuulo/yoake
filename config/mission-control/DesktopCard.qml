// A desktop in the strip: mini wallpaper + its windows.
// Click = go there, double-click = go there and close,
// drag the card along the strip = reorder (the others slide aside to open a gap), drop a window on it = move the window here.
import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Wayland

Item {
    id: card
    required property int num
    required property int wsId
    required property var win
    readonly property var ov: win.ov
    readonly property var c: win.c
    readonly property bool active: win.activeId === wsId
    readonly property real s: win.cardW / Math.max(1, win.width)
    readonly property Item frameItem: frame
    readonly property bool dragging: dragH.active

    // something droppable is over this card: a window from another desktop, or another desktop card of this strip
    readonly property bool dropHot: {
        const d = ov.dragData
        if (!d || dragging) return false
        const ok = ov.dragKind === "window" ? d.wsId !== wsId
                 : false
        return ok && win.hit(frame, ov.dragX, ov.dragY)
    }

    // drag-reorder: slide one slot aside to open the gap (win.reorder = { from, to } of the dragged desktop)
    readonly property real shift: {
        const r = win.reorder
        if (!r) return 0
        if (num === r.from) return r.live ? 0 : (r.to - r.from) * win.cardStep   // after the drop: sits in its new slot
        if (r.from < r.to && num > r.from && num <= r.to) return -win.cardStep
        if (r.to < r.from && num >= r.to && num < r.from) return win.cardStep
        return 0
    }
    // animate only while a desktop is being dragged; when the post-drop hold ends the shifts snap to 0,
    // because the refreshed contents now match the plain slots
    transform: Translate {
        x: card.shift
        Behavior on x {
            enabled: card.ov.dragKind === "desktop" && !card.dragging && !card.landing
            NumberAnimation { duration: 198; easing.type: Easing.OutCubic }
        }
    }
    property bool landing: false

    width: win.cardW
    height: win.cardH + 26
    z: dragging ? 10 : dropHot ? 5 : 0

    // the part that follows the pointer while the card is being dragged
    Item {
        id: body
        width: card.width
        height: card.height
        // a window held over it: grows to say "drop it in here"
        scale: card.dragging ? 1.06 : tap.pressed ? 0.96 : card.dropHot ? 1.22 : hover.hovered ? 1.03 : 1
        opacity: card.dragging ? 0.9 : 1
        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
        // spring back into the row after a drop (but follow the pointer 1:1 while dragging)
        Behavior on x { enabled: !card.dragging && !card.landing; NumberAnimation { duration: 198; easing.type: Easing.OutCubic } }
        Behavior on y { enabled: !card.dragging && !card.landing; NumberAnimation { duration: 198; easing.type: Easing.OutCubic } }

        ClippingRectangle {
            id: frame
            width: card.win.cardW
            height: card.win.cardH
            radius: 12
            color: card.c.surface_container
            border.width: card.active || card.dropHot || card.dragging ? 2 : 1
            border.color: card.active || card.dropHot || card.dragging ? card.c.primary : Qt.alpha(card.c.on_surface, 0.16)

            Image {
                anchors.fill: parent
                source: card.ov.wallpaperFor(card.win.screen?.name ?? "")
                fillMode: Image.PreserveAspectCrop
                sourceSize: Qt.size(card.win.cardW * 2, card.win.cardH * 2)
                asynchronous: true
            }
            Repeater {
                model: ScriptModel { values: card.win.windowsOn(card.wsId) }
                Item {
                    id: mini
                    required property var modelData
                    readonly property var g: card.win.geom(modelData)
                    x: g.x * card.s; y: g.y * card.s
                    width: g.w * card.s; height: g.h * card.s
                    ShaderEffectSource {   // mirror of the shared capture (OverviewWindow capRep)
                        id: cap
                        readonly property var src: { void card.win.capCount; return card.win.capFor(mini.modelData) }
                        readonly property bool hasContent: !!src && src.hasContent
                        property bool seen: false     // keep the last frame through a failed capture (see WindowThumb)
                        onHasContentChanged: if (hasContent) seen = true
                        onSrcChanged: seen = hasContent
                        anchors.fill: parent
                        sourceItem: src
                        live: card.win.visible && hasContent
                        textureSize: Qt.size(Math.ceil(width * 2), Math.ceil(height * 2))
                        visible: seen
                    }
                    // fallback while there's no frame yet
                    Rectangle {
                        anchors.fill: parent
                        visible: !cap.seen
                        radius: 3
                        color: Qt.alpha(card.c.surface_container_high, 0.9)
                        border.width: 1
                        border.color: Qt.alpha(card.c.primary, 0.4)
                    }
                }
            }
        }

        Text {
            anchors.horizontalCenter: frame.horizontalCenter
            anchors.top: frame.bottom
            anchors.topMargin: 8
            text: card.num
            color: card.c.on_surface
            opacity: card.active ? 1 : 0.7
            font.family: card.ov.font
            font.pixelSize: 13
            font.weight: card.active ? Font.Bold : Font.Normal
        }
    }

    HoverHandler { id: hover; cursorShape: card.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor }
    // click = slide to it (stay in the overview), double-click = go there and close
    TapHandler {
        id: tap
        onTapped: (ev, button) => { if (tapCount === 1) card.ov.gotoWorkspace(card.wsId, false) }
        onDoubleTapped: card.ov.gotoWorkspace(card.wsId, true)
    }
    // drag = reorder desktops
    DragHandler {
        id: dragH
        target: body
                dragThreshold: 10
        onCentroidChanged: {
            if (!active) return
            const g = card.win.toGlobal(card, centroid.position.x, centroid.position.y)
            card.ov.dragMove("desktop", { num: card.num, mon: card.win.screen?.name ?? "" }, g.x, g.y)
        }
        onActiveChanged: {
            if (active) return
            // the drop may give this card a new slot (shift jumps by whole slots): keep it where it was
            // drawn, then glide into the slot (body x/y Behaviors)
            card.landing = true
            const before = card.shift
            card.ov.dragEnd()
            body.x -= card.shift - before
            card.landing = false
            body.x = 0; body.y = 0
        }
    }
}
