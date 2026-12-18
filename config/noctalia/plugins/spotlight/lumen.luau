--!nonstrict
-- ? Lumen: answers in Spotlight itself. "? question" keeps the card to its search bar (the question wraps and the
-- bar grows with it); Enter asks `lumen ask`, whose answer streams into the card under the bar (layer.luau's
-- renderLumen), and the bar takes follow-ups in the same chat (`lumen ask --in <id>`). Ctrl+Enter opens the chat in
-- Lumen's own window instead. The event handling here is pure (tests/spotlight_test.luau).
local M = { id = "lumen", section = "Lumen", symbol = "?", hint = "Ask Lumen" }

M.BIN = "~/.local/bin/lumen"

local function bin()
  return noctalia.expandPath(M.BIN)
end

function M.installed()
  return noctalia.fileExists(bin())
end

-- A single-quoted shell word.
function M.quote(s)
  return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

-- The shell line runStream runs: stderr joins stdout (lumen's errors are plain text, its events JSON) and the exit
-- status comes last as an event of its own, since runStream says nothing when the process ends.
function M.command(binPath, question, conversation)
  local parts = { M.quote(binPath), "ask" }
  if conversation then
    table.insert(parts, "--in")
    table.insert(parts, M.quote(conversation))
  end
  table.insert(parts, M.quote(question))
  return table.concat(parts, " ") .. ' 2>&1; printf \'{"type":"exit","code":%d}\\n\' "$?"'
end

-- A new exchange: { question, answer, status, sources, done, failed, finished }
function M.turn(question)
  return { question = question, answer = "", status = "Thinking…", sources = {}, done = false, finished = false }
end

-- One line of `lumen ask` (JSON lines: searching, sources, chunk, done, saved; then our exit). decode: a JSON decoder
-- returning a table or nil. Changes turn; returns the chat's id when the line names it.
function M.apply(turn, line, decode)
  local ok, ev = pcall(decode, line)
  if not ok or type(ev) ~= "table" or type(ev.type) ~= "string" then
    local l = tostring(line):gsub("%s+$", "")
    if l ~= "" then turn.errText = (turn.errText and (turn.errText .. "\n") or "") .. l end
    return nil
  end
  local t = ev.type
  if t == "searching" then
    turn.status = "Searching the web…"
  elseif t == "sources" and type(ev.sources) == "table" then
    turn.sources = {}
    for _, s in ev.sources do
      if type(s) == "table" and type(s.url) == "string" then
        table.insert(turn.sources, { url = s.url, title = type(s.title) == "string" and s.title or s.url })
      end
    end
    turn.status = "Reading " .. #turn.sources .. " source" .. (#turn.sources == 1 and "" or "s") .. "…"
  elseif t == "chunk" and type(ev.text) == "string" then
    turn.answer ..= ev.text
    turn.status = nil
  elseif t == "done" then
    if type(ev.answer) == "string" and ev.answer ~= "" then turn.answer = ev.answer end
    turn.done = true
    turn.status = nil
  elseif t == "error" then
    turn.errText = type(ev.message) == "string" and ev.message or (type(ev.error) == "string" and ev.error or "Lumen failed")
  elseif t == "saved" then
    local c = ev.conversation
    if type(c) == "number" then return string.format("%.0f", c :: number) end
    if type(c) == "string" and c ~= "" then return c end
  elseif t == "exit" then
    turn.finished = true
    turn.status = nil
    if not turn.done then
      turn.failed = turn.errText or ("Lumen stopped (exit " .. tostring(ev.code) .. ")")
    end
  end
  return nil
end

-- "question.com" from a source's url
function M.host(url)
  local h = url:match("^%a[%w+.-]*://([^/?#]+)") or url
  return (h:gsub("^www%.", ""))
end

-- Lines `text` takes when wrapped at `perLine` characters (each paragraph at least one line). Rough: for sizing the
-- card; a scroll takes up any difference.
function M.lines(text, perLine)
  if text == nil or text == "" then return 1 end
  local n = 0
  for para in (text .. "\n"):gmatch("([^\n]*)\n") do
    local len = utf8.len(para) or #para
    n += math.max(1, math.ceil(len / math.max(perLine, 1)))
  end
  return n
end

-- Plain search: no rows of its own (the fallback row "Ask Lumen: …" comes from layer.luau); "? …" is the composer.
function M.query(_term, done)
  done({})
end

-- The fallback row: ask here; Ctrl+Enter asks in Lumen's window. Everything after --ask is the question (lumen joins
-- it), so a term starting with "-" is just text.
function M.activate(row, alt)
  if alt then
    noctalia.runAsync({ bin(), "open", "--ask", row.id })
    return nil
  end
  return { lumen = row.id }
end

return M
