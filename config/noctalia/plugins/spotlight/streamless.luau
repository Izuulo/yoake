--!nonstrict
-- # Streamless, through `streamless-query` (read-only JSON; the running app keeps live.json fresh, so live answers
--   with no network) and streamless:// links (streamless/src/links.h). Rows: slpanel.luau.
--   #               your follows live now (avatar, game · viewers · uptime), recently watched channels and
--                   unfinished videos (`streamless-query recent`), then the offline follows
--   #name           your follows that match, then "Search Twitch for …" (Streamless's search)
--   #> following    Streamless's commands
--   name            (no prefix) up to 3 live follows that match, never the Top Hit
--   Enter opens the channel in Streamless (the window already open takes it); Ctrl+Enter opens twitch.tv.
-- streamless-open.sh hands the link over and focuses the window.
local S = require("./slpanel.luau")

local M = { id = "streamless", section = "Streamless", symbol = "#", hint = "Streamless", emptyLists = true,
            global = true }

local BIN = noctalia.getenv("STREAMLESS_QUERY") or noctalia.expandPath("~/.local/bin/streamless-query")
local OPEN = noctalia.pluginDir() .. "/streamless-open.sh"

local function decode(result)
  local ok, v = pcall(noctalia.json.decode, result and result.stdout or "")
  return S.parse(ok and v or nil)
end

function M.query(term, done, prefixed, guard)
  if not noctalia.fileExists(BIN) then
    done(prefixed and { S.errorRow({ kind = "missing" }) } or {})
    return
  end
  if not prefixed then
    if string.len(term) < 2 or string.sub(term, 1, 1) == ">" then
      done({})
      return
    end
    noctalia.runAsync({ BIN, "live" }, guard(function(result)
      local res = decode(result)
      done(res.error and {} or S.plainRows(res.channels, term))
    end))
    return
  end
  local q = S.mode(term)
  if q.mode == "commands" then
    done(S.commandRows(q.text))
    return
  end
  noctalia.runAsync({ BIN, "follows" }, guard(function(result)
    local res = decode(result)
    if res.error then
      done({ S.errorRow(res.error) })
    elseif q.mode == "follows" then
      noctalia.runAsync({ BIN, "recent", "--limit", "12" }, guard(function(r2)
        local ok, v = pcall(noctalia.json.decode, r2 and r2.stdout or "")
        local recent = ok and type(v) == "table" and v.recent or {}
        local rows = S.homeRows(res.channels, recent, 30, 6)
        if #rows == 0 then
          rows = { { id = "", title = "No follows yet", subtitle = "Follow channels in Streamless (the heart)",
                     glyph = "heart" } }
        end
        done(rows)
      end))
    else
      done(S.filterRows(res.channels, q.text, 8))
    end
  end))
end

-- Enter: the row's link in Streamless. Ctrl+Enter: the channel on twitch.tv.
function M.activate(row, alt)
  if alt and row.web then
    noctalia.runAsync({ "xdg-open", row.web })
    return nil
  end
  if not noctalia.fileExists(OPEN) then error("streamless-open.sh isn't at " .. OPEN, 0) end
  if row.id == "streamless:" then
    noctalia.runAsync({ OPEN })
  else
    noctalia.runAsync({ OPEN, row.id })
  end
  return nil
end

-- The preview pane for a live channel: its thumbnail, name, game · viewers · uptime and the stream title.
function M.preview(r, width, font)
  local w = width - 40
  local function line(t, size, color, extra)
    local p = { text = t, fontSize = size, fontFamily = font, color = color, maxWidth = w, textAlign = "center", maxLines = 3 }
    for k, v in (extra or {}) do p[k] = v end
    return ui.label(p)
  end
  local thumb = r.thumbnail ~= nil and r.thumbnail ~= "" and noctalia.fileExists(r.thumbnail) and r.thumbnail or nil
  local kids = {}
  if thumb then
    table.insert(kids, ui.image({ path = thumb, width = w, height = math.floor(w * 9 / 16), fit = "cover", radius = 8 }))
  elseif r.icon then
    table.insert(kids, ui.image({ path = r.icon, width = 96, height = 96, fit = "contain" }))
  else
    table.insert(kids, ui.glyph({ name = r.glyph or "broadcast", size = 64, color = "on_surface_variant" }))
  end
  table.insert(kids, line(r.title or "", 18, "on_surface", { fontWeight = "semibold", maxLines = 1 }))
  table.insert(kids, line(r.subtitle or "", 13, "on_surface_variant", { maxLines = 1 }))
  if r.streamTitle and r.streamTitle ~= "" then table.insert(kids, line(r.streamTitle, 13, "on_surface", { maxLines = 4 })) end
  return ui.row({ width = width, align = "stretch" }, {
    ui.box({ width = 1, fill = "outline/0.25" }),
    ui.column({ key = "sl-preview", flexGrow = 1, paddingH = 20, paddingV = 16, gap = 8, align = "center", clip = true }, kids),
  })
end

return M
