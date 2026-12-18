// One desktop's windows, spread out. OverviewWindow keeps two of these so switching desktops slides
// the old one out and the new one in (like Ctrl+←/→ in macOS Mission Control).
import QtQuick
import Quickshell

Item {
    id: spread
    required property var win
    property int wsId: -1
    readonly property var wins: wsId > 0 ? win.windowsOn(wsId) : []
    readonly property var slots: win.layout(wins)
    // a dropped swap has landed (the two windows traded places in the order): the thumbs can follow their real slots again
    onWinsChanged: {
        const ps = win.ov.pendingSwap
        if (!ps || ps.aIdx < 0 || ps.bIdx < 0) return
        const a = wins[ps.bIdx], b = wins[ps.aIdx]
        if (a && b && String(a.address).replace(/^0x/, "") === String(ps.a).replace(/^0x/, "")
                   && String(b.address).replace(/^0x/, "") === String(ps.b).replace(/^0x/, ""))
            win.ov.pendingSwap = null
    }

    width: win.width
    height: win.height

    function thumbAt(gx, gy, exceptAddress) {
        for (let i = 0; i < rep.count; i++) {
            const t = rep.itemAt(i)
            if (t && t.address !== exceptAddress && t.slotHit(gx, gy)) return t
        }
        return null
    }

    Repeater {
        id: rep
        model: ScriptModel { values: spread.wins }   // diffs the list, so thumbs survive refreshes
        WindowThumb {
            required property var modelData
            required property int index
            toplevel: modelData
            win: spread.win
            from: spread.win.geom(modelData)
            to: spread.slots[index] ?? spread.win.geom(modelData)
        }
    }

    Text {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: spread.win.stripH / 2
        visible: spread.wsId > 0 && spread.wins.length === 0
        opacity: 0.7 * spread.win.pt
        text: "empty desktop"
        color: spread.win.c.on_surface
        font.family: spread.win.ov.font
        font.pixelSize: 18
    }
}
