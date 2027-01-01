--!nonstrict
-- Tankobon's preview pane in Spotlight (tsukiyo's plugins/tankobon/Preview.qml), moved out of layer.luau as it was.
-- A library show: cover, names, progress, what's next, the MyAnimeList score and status, the airing countdown, genres
-- and the synopsis (from `tankobon-query detail`, fetched once per show). A MyAnimeList result: its picture (downloaded
-- once to the plugin's data folder), type, year and score.
-- make(env) -> preview(r). env: { after(secs, fn), render(), current() -> the selected row, font, width }.
local TkP = require("./tkpanel.luau")

local M = {}

function M.make(env)
local after, render, FONT, PREVIEW_W = env.after, env.render, env.font, env.width
local TK_BIN = noctalia.getenv("TANKOBON_QUERY") or noctalia.expandPath("~/.local/bin/tankobon-query")
local tkDetails = {}                         -- "kind:id" -> the detail item, { error }, or false while it's asked for
local malPics = {}                           -- malId -> local path, or false while it downloads

-- The fetch waits 90 ms (as tsukiyo's Preview does) so moving through the rows doesn't ask for every show passed.
local detailWait = nil                       -- the show whose fetch is waiting
local function tkDetail(r)
  local dk = r.kind == "anime" and "anime" or "series"
  local k = dk .. ":" .. TkP.num(r.itemId)
  if tkDetails[k] == nil and detailWait ~= k then
    detailWait = k
    after(0.09, function()
      if detailWait ~= k or tkDetails[k] ~= nil then return end
      detailWait = nil
      local cur = env.current()
      if not cur or cur.itemId == nil or (cur.kind == "anime" and "anime" or "series") .. ":" .. TkP.num(cur.itemId) ~= k then
        render()   -- moved on: the row now shown asks for its own
        return
      end
      tkDetails[k] = false
      noctalia.runAsync({ TK_BIN, "detail", dk, TkP.num(r.itemId) }, function(result)
        local ok, v = pcall(noctalia.json.decode, result and result.stdout or "")
        local res = TkP.parse(ok and v or nil)
        tkDetails[k] = res.error and { error = res.error } or (res.item or {})
        render()
      end)
    end)
  end
  return tkDetails[k] or nil
end

local function malPicture(r)
  local pic = r.picture or ""
  if pic:sub(1, 1) == "/" then return pic end
  if not pic:match("^https?://") or r.malId == nil then return nil end
  local id = TkP.num(r.malId)
  if malPics[id] == nil then
    local dir = (noctalia.pluginDataDir() or "/tmp") .. "/mal"
    local dest = dir .. "/" .. id .. (pic:match("%.%a+$") or ".jpg")
    if noctalia.fileExists(dest) then
      malPics[id] = dest
    else
      -- into a .part first, renamed when whole; a failed download is forgotten so the next query tries again
      malPics[id] = false
      noctalia.mkdirAll(dir)
      local part = dest .. ".part"
      noctalia.download(pic, part, function(ok)
        if not ok then
          malPics[id] = nil
          return
        end
        noctalia.runAsync({ "mv", "-f", part, dest }, function(result)
          if result and result.exitCode ~= nil and result.exitCode ~= 0 then
            malPics[id] = nil
            return
          end
          malPics[id] = dest
          render()
        end)
      end)
    end
  end
  return malPics[id] or nil
end

local function tankobonPreview(r)
  local info
  if r.itemId ~= nil then
    local d = tkDetail(r)
    if d and not d.error then info = d end
  end
  local art = (info and type(info.coverLarge) == "string" and info.coverLarge ~= "" and info.coverLarge)
    or (r.icon and r.icon:sub(1, 1) == "/" and noctalia.fileExists(r.icon) and r.icon)
    or (r.malId ~= nil and malPicture(r)) or nil
  local w = PREVIEW_W - 40
  local function line(t, size, color, extra)
    local p = { text = t, fontSize = size, fontFamily = FONT, color = color, maxWidth = w, textAlign = "center", maxLines = 4 }
    for k, v in (extra or {}) do p[k] = v end
    return ui.label(p)
  end
  local kids = {
    ui.box({ height = 19 - 10 }),
    art and ui.image({ path = art, width = math.min(w, 180), height = 260, fit = "contain" })
      or ui.glyph({ name = r.glyph or "device-tv", size = 64, color = "on_surface_variant" }),
    line(info and info.title or r.title or "", 18, "on_surface", { fontWeight = "semibold" }),
  }
  local alt = info and info.subtitle or r.alt
  if alt and alt ~= "" then table.insert(kids, line(alt, 13, "on_surface_variant")) end
  local lines = {}
  if info then
    local p = info.progress
    if type(p) == "table" and p.total and p.total ~= 0 then
      table.insert(lines, (r.kind == "anime" and "Watched " or "Read ") .. TkP.num(p.done or 0) .. " / " .. TkP.num(p.total))
    end
    if type(info.next) == "table" and info.next.label then table.insert(lines, "Next: " .. info.next.label) end
    local mal = {}
    if type(info.score) == "number" then table.insert(mal, string.format("MAL ★ %.2f", info.score)) end
    if info.myStatus and info.myStatus ~= "" then table.insert(mal, (tostring(info.myStatus):gsub("_", " "))) end
    if type(info.myScore) == "number" and info.myScore > 0 then table.insert(mal, "your score " .. TkP.num(info.myScore)) end
    if #mal > 0 then table.insert(lines, table.concat(mal, " · ")) end
    if type(info.airing) == "table" and info.airing.at then
      table.insert(lines, (info.airing.episode and ("E" .. TkP.num(info.airing.episode)) or "Next episode") .. " airs "
                          .. TkP.untilText(info.airing.at, os.time()))
    end
    if info.onServer then table.insert(lines, "On server") end
    if type(info.genres) == "table" and #info.genres > 0 then
      local g = {}
      for k = 1, math.min(5, #info.genres) do g[k] = info.genres[k] end
      table.insert(lines, table.concat(g, ", "))
    end
  elseif r.subtitle and r.subtitle ~= "" then
    table.insert(lines, r.subtitle)
  end
  for _, l in lines do table.insert(kids, line(l, 13, "on_surface")) end
  if info and type(info.synopsis) == "string" and info.synopsis ~= "" then
    table.insert(kids, ui.label({ text = info.synopsis, fontSize = 12, fontFamily = FONT, color = "on_surface_variant",
                                  maxWidth = w, maxLines = 6 }))
  end
  return ui.row({ width = PREVIEW_W, align = "stretch" }, {
    ui.box({ width = 1, fill = "outline/0.25" }),
    -- Preview.qml's Flickable, as a clipped column (a ui.scroll would show its bar, the original none): the cover 19 px
    -- down, as on the old one
    ui.column({ key = "tk-preview", flexGrow = 1, paddingH = 20, gap = 10, align = "center", clip = true }, kids),
  })
end

return tankobonPreview
end

return M
