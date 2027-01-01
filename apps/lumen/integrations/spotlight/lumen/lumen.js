.pragma library
// Pure logic for the Lumen face: the `lumen ask` JSON lines, folded into what the face shows.
// Tested with node (tests/lumen.test.mjs), so no Qt APIs here.

function initial() {
    return { phase: "starting", sources: [], text: "", error: null, saved: false, conversation: null }
}

// One stdout line to an event, or null for anything that isn't a typed JSON object.
function parseLine(line) {
    try {
        const v = JSON.parse(line)
        return v && typeof v === "object" && !Array.isArray(v) && typeof v.type === "string" ? v : null
    } catch (e) {
        return null
    }
}

// The state after `event`. Never changes `state`.
function apply(state, event) {
    const s = Object.assign({}, state)
    switch (event.type) {
    case "searching": s.phase = "searching"; break
    case "sources": s.sources = Array.isArray(event.sources) ? event.sources : []; s.phase = "writing"; break
    case "chunk": s.text = s.text + (event.text || ""); s.phase = "writing"; break
    case "done": s.text = event.answer || ""; s.phase = "done"; break
    case "error":
        s.error = { kind: event.kind || "", message: event.message || "Something went wrong", action: event.action || null }
        s.phase = "error"
        break
    case "saved":
        s.saved = true
        s.conversation = typeof event.conversation === "number" ? event.conversation : null
        if (s.phase !== "done" && s.phase !== "error") s.phase = "stopped"
        break
    }
    return s
}

function statusLine(state) {
    switch (state.phase) {
    case "starting":
    case "searching": return "Searching…"
    case "writing": {
        const n = state.sources.length
        // Small talk is answered without searching.
        if (n === 0) return "Writing answer"
        return "Searched " + n + (n === 1 ? " source" : " sources") + " · Writing answer"
    }
    case "stopped": return "Stopped"
    default: return ""
    }
}

// Markdown for Text.MarkdownText: raw HTML is escaped, images become plain links (nothing loads from the web),
// and [n] becomes a lumen-cite:n link when source n exists.
function answerMarkdown(text, count) {
    return text
        .replace(/</g, "&lt;")
        .replace(/!\[/g, "[")
        .replace(/\[(\d+)\](?!\()/g, (m, n) => {
            const i = Number(n)
            return i >= 1 && i <= count ? "[" + n + "](lumen-cite:" + n + ")" : m
        })
}

function isWebUrl(url) {
    return typeof url === "string" && /^https?:\/\//i.test(url)
}

function domain(url) {
    if (!isWebUrl(url)) return ""
    const m = /^https?:\/\/([^\/?#]*)/i.exec(url)
    if (!m) return ""
    // Drop userinfo (everything up to the last @), then the port; a bracketed IPv6 host keeps its brackets.
    const hostport = m[1].replace(/^.*@/, "")
    const h = /^(\[[^\]]*\]|[^:]*)/.exec(hostport)[1]
    return h.toLowerCase().replace(/^www\./, "")
}

// One source row: "n · domain — title". A null entry gives "" (no row); a missing title shows just the domain or
// the url, and an entry with neither shows "Source".
function sourceLabel(source, index) {
    if (!source || typeof source !== "object") return ""
    const url = typeof source.url === "string" ? source.url : ""
    const name = domain(url) || url
    const title = typeof source.title === "string" ? source.title.trim() : ""
    const what = title && name ? name + " — " + title : title || name || "Source"
    return (index + 1) + " · " + what
}
