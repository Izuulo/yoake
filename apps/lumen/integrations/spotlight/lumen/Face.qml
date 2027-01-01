// Lumen face: streams `lumen ask <question>` into Spotlight with numbered sources.
// Once an answer is saved, Spotlight's bar takes a follow-up ("Ask follow up", Spotlight hook 3: barHint,
// barSubmit, barKey); it's asked with `lumen ask --in <chat>` and added to the thread under the earlier answers.
// Ctrl+Enter opens the saved chat in the Lumen window, Ctrl+C copies the latest answer, Enter retries after an error,
// Esc stops a running answer (SIGTERM, so it's saved as stopped) and then folds back to the search.
// lumen runs behind a small sh wrapper: Quickshell hard-kills a Process when its owner is destroyed (Spotlight
// reopening), and that kill must hit the wrapper, not lumen, so the turn still finishes and is saved.
// Everything from the web (answer, source titles and URLs) is untrusted: links open only if they are http(s),
// and source rows, the question and status lines are plain text.
import QtQuick
import QtQuick.Controls
import Quickshell.Io
import "lumen.js" as Lumen

FocusScope {
    id: face
    property var api: null
    property string arg: ""                 // the question (Spotlight hook 1)
    readonly property var c: api ? api.colors : ({})
    readonly property string font: api ? api.font : ""
    readonly property string bin: api ? api.home + "/.local/bin/lumen" : "lumen"
    implicitWidth: 720
    implicitHeight: 520

    property var st: Lumen.initial()      // the latest turn
    property var past: []                   // earlier turns in this face: [{ question, st }]
    property var conversation: null         // the saved chat follow-ups go into
    property bool gone: false               // it exited without a `saved` line
    property int exitCode: -1               // the wrapper's exit status (lumen's, or 127 when lumen is missing)
    property bool closing: false            // Esc while streaming: fold once saved
    property bool openWhenSaved: false      // Ctrl+Enter while streaming: open once saved
    readonly property bool streaming: proc.running && !st.saved
    readonly property bool notInstalled: gone && exitCode === 127 && st.phase === "starting"
    // Enter asks again after an error, or when the process went away without saving (not installed, crashed).
    readonly property bool canRetry: !proc.running && question !== "" && (st.phase === "error" || gone)
    // `sh -c`: $0 is lumen, then `ask`'s arguments ([--in <chat>] question). A missing binary exits 127 with no
    // output. setsid keeps lumen out of the wrapper's session; the wrapper forwards TERM/INT, then waits until lumen
    // is really gone and exits with its status.
    readonly property string wrapper: '[ -x "$0" ] || exit 127; setsid "$0" ask "$@" & p=$!; '
        + 'trap "kill -TERM $p" TERM INT; wait $p; s=$?; '
        + 'while kill -0 $p 2>/dev/null; do wait $p; s=$?; done; exit $s'
    property string question: arg.trim()
    // Spotlight's bar takes a follow-up once the answer is saved into a chat; "" keeps the bar read-only.
    readonly property string barHint: !proc.running && st.saved && conversation !== null ? "Ask follow up" : ""

    function ask() {
        if (!question || proc.running) return
        st = Lumen.initial(); gone = false; exitCode = -1
        proc.command = ["sh", "-c", wrapper, bin].concat(
            conversation !== null ? ["--in", String(conversation), question] : [question])
        proc.running = true
    }
    // The bar's Enter: ask `text` as a follow-up. False leaves the text in the bar.
    function barSubmit(text) {
        const q = text.trim()
        if (!q || !barHint) return false
        past = past.concat([{ question: question, st: st }])
        question = q
        ask()
        flick.toEnd()
        return true
    }
    // Keys typed in the bar while it shows this face; true when the face used the key.
    function barKey(event) { return handleKey(event) }
    function stop() { if (proc.running) proc.signal(15) }
    function openInLumen() {
        if (streaming) { openWhenSaved = true; stop(); return }
        if (st.error && st.error.action === "settings") api.run([bin, "open", "--settings"])
        else if (conversation !== null) api.run([bin, "open", String(conversation)])
        else return
        api.close()
    }
    function openUrl(url) {
        if (Lumen.isWebUrl(url)) api.run(["xdg-open", url])
    }
    // A link from the rendered answer: lumen-cite:N (N is an existing source) or a web URL. Anything else is ignored.
    function openLink(link, sources) {
        const m = /^lumen-cite:(\d+)$/.exec(link)
        if (m) {
            const n = Number(m[1])
            const s = n >= 1 ? sources[n - 1] : null
            if (s && typeof s === "object") openUrl(s.url)
            return
        }
        openUrl(link)
    }
    function onLine(line) {
        const ev = Lumen.parseLine(line)
        if (!ev) return
        st = Lumen.apply(st, ev)
        if (ev.type !== "saved") return
        if (st.conversation !== null) conversation = st.conversation
        if (closing) api.closeFace()
        else if (openWhenSaved) { openWhenSaved = false; openInLumen() }
    }

    Process {
        id: proc
        stdout: SplitParser { onRead: data => face.onLine(data) }
        onExited: code => face.exitCode = code
        onRunningChanged: if (!running) {
            if (!face.st.saved) face.gone = true
            // Died without `saved`: there's no chat to open, so drop the pending Ctrl+Enter (the error line stays).
            if (face.openWhenSaved && face.conversation === null) face.openWhenSaved = false
        }
    }
    Timer { id: foldTimer; interval: 1000; onTriggered: face.api.closeFace() }
    Component.onCompleted: ask()
    // Spotlight reopening drops the face: ask lumen to stop so it's saved as stopped. Best effort only, since the
    // destruction kills the wrapper right away; lumen itself carries on and saves the turn.
    Component.onDestruction: stop()

    focus: true
    Keys.onPressed: event => { if (handleKey(event)) event.accepted = true }
    function handleKey(event) {
        const ctrl = event.modifiers & Qt.ControlModifier
        if (event.key === Qt.Key_Escape) {
            if (streaming) { closing = true; stop(); foldTimer.start() }
            else api.closeFace()
        } else if (ctrl && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
            openInLumen()
        } else if (ctrl && event.key === Qt.Key_C) {
            if (st.text) api.copy(st.text)
        } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && canRetry) {
            if (!event.isAutoRepeat) ask()
        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_PageDown) {
            flick.flick(0, -1200)
        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_PageUp) {
            flick.flick(0, 1200)
        } else return false
        return true
    }

    // One question and its answer. Earlier turns are frozen; the latest also shows the status line.
    component TurnView: Column {
        id: turn
        property string question: ""
        property var st: Lumen.initial()
        property bool latest: false
        spacing: 8

        Text {
            width: parent.width
            textFormat: Text.PlainText
            text: turn.question || "Type ? and a question in Spotlight to ask Lumen"
            color: face.c.on_surface
            font.family: face.font; font.pixelSize: 15; font.weight: Font.DemiBold
            wrapMode: Text.Wrap
        }
        Text {
            width: parent.width
            textFormat: Text.PlainText
            visible: text !== ""
            text: !turn.latest ? (turn.st.phase === "stopped" ? "Stopped" : "")
                : face.notInstalled ? "Lumen isn't installed. Run scripts/lumen-install"
                : face.gone ? "Lumen stopped unexpectedly"
                : turn.st.saved && turn.st.conversation === null && turn.st.phase !== "error" ? "Couldn't save this chat"
                : turn.question ? Lumen.statusLine(turn.st) : ""
            color: face.c.on_surface_variant
            font.family: face.font; font.pixelSize: 12
        }
        Text {
            id: answer
            width: parent.width
            visible: text !== ""
            textFormat: turn.st.phase === "error" ? Text.PlainText : Text.MarkdownText
            text: turn.st.phase === "error" ? turn.st.error.message
                : Lumen.answerMarkdown(turn.st.text, turn.st.sources.length)
            color: turn.st.phase === "error" ? face.c.on_surface_variant : face.c.on_surface
            linkColor: face.c.primary
            font.family: face.font; font.pixelSize: 13
            wrapMode: Text.Wrap
            onLinkActivated: link => face.openLink(link, turn.st.sources)
            HoverHandler { cursorShape: answer.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
        }
        Column {
            id: sourceList
            width: parent.width
            spacing: 2
            Repeater {
                model: turn.st.sources.slice(0, 5)
                Text {
                    required property var modelData
                    required property int index
                    width: sourceList.width
                    textFormat: Text.PlainText
                    text: Lumen.sourceLabel(modelData, index)
                    visible: text !== ""
                    color: face.c.on_surface_variant
                    font.family: face.font; font.pixelSize: 11
                    elide: Text.ElideRight
                    MouseArea {
                        anchors.fill: parent
                        enabled: !!modelData && Lumen.isWebUrl(modelData.url)
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: face.openUrl(modelData.url)
                    }
                }
            }
        }
    }

    Column {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 10

        Flickable {
            id: flick
            width: parent.width
            height: parent.height - footer.height - parent.spacing
            contentHeight: thread.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            property bool pinned: false     // a follow-up was just asked: keep its question in view as it grows
            function toEnd() { pinned = true }
            Column {
                id: thread
                width: flick.width - 12
                spacing: 22
                Repeater {
                    model: face.past
                    TurnView {
                        required property var modelData
                        width: thread.width
                        question: modelData.question
                        st: modelData.st
                    }
                }
                TurnView {
                    id: latestTurn
                    width: thread.width
                    question: face.question
                    st: face.st
                    latest: true
                }
            }
            // Follow the stream while the reader is at the bottom, but never scroll the new question out of view.
            onContentHeightChanged: {
                if (!face.streaming) return
                if (pinned) contentY = Math.max(0, Math.min(contentHeight - height, latestTurn.y))
                else if (contentY >= contentHeight - height - 60) contentY = Math.max(0, contentHeight - height)
            }
            onMovementStarted: pinned = false
        }

        Row {
            id: footer
            spacing: 14
            Text {
                id: openBtn
                readonly property bool can: face.streaming || face.conversation !== null
                    || (face.st.error !== null && face.st.error.action === "settings")
                visible: can
                text: (face.st.error && face.st.error.action === "settings" ? "Open Lumen settings" : "Open in Lumen") + "  Ctrl+Enter"
                color: face.c.primary
                font.family: face.font; font.pixelSize: 12
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: face.openInLumen() }
            }
            Text {
                visible: face.st.text !== ""
                text: "Copy  Ctrl+C"
                color: face.c.on_surface_variant
                font.family: face.font; font.pixelSize: 12
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: face.api.copy(face.st.text) }
            }
            Text {
                text: face.canRetry ? "Enter retry · Esc close" : "Esc close"
                color: face.c.outline
                font.family: face.font; font.pixelSize: 12
            }
        }
    }
}
