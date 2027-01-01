// node --test integrations/spotlight/lumen/tests
import { test } from "node:test"
import assert from "node:assert/strict"
import fs from "node:fs"
import vm from "node:vm"

// lumen.js is a QML ".pragma library": load it into a vm context, its functions are the API.
const src = fs.readFileSync(new URL("../lumen.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "")
const L = vm.createContext({})
vm.runInContext(src, L)
const plain = x => JSON.parse(JSON.stringify(x))

test("parseLine accepts typed JSON objects only", () => {
  assert.deepEqual(plain(L.parseLine('{"type":"chunk","text":"hi"}')), { type: "chunk", text: "hi" })
  assert.equal(L.parseLine("not json"), null)
  assert.equal(L.parseLine("[1,2]"), null)
  assert.equal(L.parseLine('{"no":"type"}'), null)
  assert.equal(L.parseLine(""), null)
})

test("apply follows a turn to done and saved", () => {
  let s = L.initial()
  s = L.apply(s, { type: "searching" })
  assert.equal(s.phase, "searching")
  s = L.apply(s, { type: "sources", sources: [{ url: "https://a.com", title: "A" }] })
  assert.equal(s.phase, "writing")
  s = L.apply(s, { type: "chunk", text: "Hi " })
  s = L.apply(s, { type: "chunk", text: "[1]" })
  assert.equal(s.text, "Hi [1]")
  s = L.apply(s, { type: "done", answer: "Hi [1]." })
  assert.equal(s.phase, "done")
  assert.equal(s.text, "Hi [1].")
  s = L.apply(s, { type: "saved", conversation: 42 })
  assert.equal(s.saved, true)
  assert.equal(s.conversation, 42)
})

test("apply marks a turn that saved without done or error as stopped", () => {
  let s = L.apply(L.initial(), { type: "chunk", text: "Half" })
  s = L.apply(s, { type: "saved", conversation: 3 })
  assert.equal(s.phase, "stopped")
  assert.equal(s.text, "Half")
})

test("apply keeps the error and its action", () => {
  let s = L.apply(L.initial(), { type: "error", kind: "missing_key", message: "Add your Perplexity key to search", action: "settings" })
  assert.equal(s.phase, "error")
  assert.deepEqual(plain(s.error), { kind: "missing_key", message: "Add your Perplexity key to search", action: "settings" })
  s = L.apply(s, { type: "saved", conversation: null })
  assert.equal(s.phase, "error")
  assert.equal(s.conversation, null)
})

test("apply ignores unknown events and does not mutate its input", () => {
  const s = L.initial()
  assert.deepEqual(plain(L.apply(s, { type: "mystery" })), plain(s))
  L.apply(s, { type: "chunk", text: "x" })
  assert.equal(s.text, "")
})

test("statusLine", () => {
  const s = (o) => Object.assign(L.initial(), o)
  assert.equal(L.statusLine(s({ phase: "starting" })), "Searching…")
  assert.equal(L.statusLine(s({ phase: "searching" })), "Searching…")
  assert.equal(L.statusLine(s({ phase: "writing", sources: [1, 2, 3, 4] })), "Searched 4 sources · Writing answer")
  assert.equal(L.statusLine(s({ phase: "writing", sources: [1] })), "Searched 1 source · Writing answer")
  assert.equal(L.statusLine(s({ phase: "done" })), "")
  assert.equal(L.statusLine(s({ phase: "stopped" })), "Stopped")
  assert.equal(L.statusLine(s({ phase: "error" })), "")
})

test("answerMarkdown links citations that exist and leaves the rest", () => {
  assert.equal(L.answerMarkdown("Hot [1][2] and [3].", 2), "Hot [1](lumen-cite:1)[2](lumen-cite:2) and [3].")
  assert.equal(L.answerMarkdown("[0] [note] [1](x)", 3), "[0] [note] [1](x)")
})

test("answerMarkdown turns images into plain links so nothing loads remotely", () => {
  assert.equal(L.answerMarkdown("see ![cat](https://x/cat.png)", 0), "see [cat](https://x/cat.png)")
})

test("domain", () => {
  assert.equal(L.domain("https://www.example.com/a?b"), "example.com")
  assert.equal(L.domain("http://sub.site.org:8080/x"), "sub.site.org")
  assert.equal(L.domain("javascript:alert(1)"), "")
  assert.equal(L.domain(""), "")
})

test("isWebUrl allows http and https only", () => {
  assert.equal(L.isWebUrl("https://a.com"), true)
  assert.equal(L.isWebUrl("HTTP://a.com"), true)
  assert.equal(L.isWebUrl("file:///etc/passwd"), false)
  assert.equal(L.isWebUrl("javascript:alert(1)"), false)
  assert.equal(L.isWebUrl(undefined), false)
})

test("domain ignores userinfo, handles IPv6 and lower-cases", () => {
  assert.equal(L.domain("https://google.com@evil.com/x"), "evil.com")
  assert.equal(L.domain("https://user:pass@www.Example.COM:8080/x"), "example.com")
  assert.equal(L.domain("https://[::1]:8080/"), "[::1]")
  assert.equal(L.domain("http://[2001:db8::1]/a"), "[2001:db8::1]")
  assert.equal(L.domain("HTTPS://WWW.Example.com/"), "example.com")
})

test("answerMarkdown escapes raw HTML", () => {
  assert.equal(L.answerMarkdown("a <img src=x> b", 0), "a &lt;img src=x> b")
  assert.equal(L.answerMarkdown("<b>hi</b> [1]", 1), "&lt;b>hi&lt;/b> [1](lumen-cite:1)")
})

test("apply treats a non-array sources as empty", () => {
  for (const bad of [undefined, null, "abc", { length: 3 }, 5]) {
    const s = L.apply(L.initial(), { type: "sources", sources: bad })
    assert.equal(s.phase, "writing")
    assert.equal(s.sources.length, 0)
    assert.equal(L.statusLine(s), "Writing answer")
  }
})

test("answerMarkdown with an undefined count links nothing and does not throw", () => {
  assert.equal(L.answerMarkdown("Hot [1] [2]", undefined), "Hot [1] [2]")
})

test("answerMarkdown leaves non-integer cites as text", () => {
  assert.equal(L.answerMarkdown("a [1.5] b [x] c", 3), "a [1.5] b [x] c")
})

test("sourceLabel tolerates null entries and missing fields", () => {
  assert.equal(L.sourceLabel(null, 0), "")
  assert.equal(L.sourceLabel(undefined, 0), "")
  assert.equal(L.sourceLabel("x", 0), "")
  assert.equal(L.sourceLabel({ url: "https://www.a.com/p", title: "A page" }, 0), "1 · a.com — A page")
  assert.equal(L.sourceLabel({ url: "https://www.a.com/p" }, 1), "2 · a.com")
  assert.equal(L.sourceLabel({ url: "https://a.com", title: 5 }, 2), "3 · a.com")
  assert.equal(L.sourceLabel({ url: "ftp://x", title: "T" }, 0), "1 · ftp://x — T")
  assert.equal(L.sourceLabel({ title: "Only title" }, 0), "1 · Only title")
  assert.equal(L.sourceLabel({}, 3), "4 · Source")
})
