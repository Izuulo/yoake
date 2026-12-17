--!nonstrict
-- @ Windows (also in plain search): open windows, matched on title and app. Enter focuses it, on whatever workspace.
-- "@" alone lists them all. The list comes from Noctalia's own window model in yoake's build (noctalia.ext.windows),
-- from `hyprctl clients` under a stock Noctalia.
local Rank = require("./rank.luau")
local M = { id = "windows", section = "Windows", symbol = "@", hint = "Open windows", global = true, emptyLists = true }

local function hasExt() return noctalia.ext ~= nil and noctalia.ext.windows ~= nil end

-- wins: { { id, title, app, icon, workspace } } in listing order.
local function rows(term, prefixed, wins)
  local out = {}
  for i, w in wins do
    local s = 1 - i * 0.001
    if term ~= "" then
      s = math.max(Rank.norm(noctalia.fuzzyScore(term, w.title), term), Rank.norm(noctalia.fuzzyScore(term, w.app), term))
    end
    if term == "" or s > 0 then
      table.insert(out, {
        id = w.id, title = w.title, subtitle = w.app .. (w.workspace ~= "" and ("  ·  workspace " .. w.workspace) or ""),
        icon = w.icon, glyph = "app-window", score = s,
      })
    end
  end
  if #out == 0 and prefixed then out[1] = { id = "", title = "No windows match", subtitle = term, glyph = "app-window" } end
  return out
end

function M.query(term, done, prefixed, guard)
  if hasExt() then
    noctalia.ext.windows(guard(function(list)
      local wins = {}
      for _, w in list do
        if w.title ~= "" then
          table.insert(wins, { id = w.id, title = w.title, app = w.appId, icon = w.icon, workspace = w.workspace })
        end
      end
      done(rows(term, prefixed, wins))
    end))
    return
  end
  noctalia.runAsync({ "hyprctl", "clients", "-j" }, guard(function(result)
    local ok, clients = pcall(noctalia.json.decode, result.stdout or "")
    if result.exitCode ~= 0 or not ok or type(clients) ~= "table" then
      local why = (result.exitCode ~= 0) and ("hyprctl exited " .. tostring(result.exitCode)) or "hyprctl gave no window list"
      done(prefixed and { { id = "", title = "Windows couldn't be listed", subtitle = why, glyph = "alert-triangle" } } or {})
      return
    end
    local wins = {}
    for _, c in clients do
      if c.mapped ~= false and (c.title or "") ~= "" then
        local app = c.class or ""
        table.insert(wins, {
          id = c.address, title = c.title, app = app, icon = app:lower(),
          workspace = c.workspace and c.workspace.name or "",
        })
      end
    end
    done(rows(term, prefixed, wins))
  end))
end

function M.actions(row)
  return {
    { id = "close", title = "Close Window", glyph = "x" },
    { id = "copy-title", title = "Copy Title", glyph = "copy" },
  }
end

function M.runAction(row, id)
  if id == "close" then
    if hasExt() then
      noctalia.ext.closeWindow(row.id)
    else
      noctalia.runAsync({ "hyprctl", "dispatch", 'hl.dsp.window.close({ window = "address:' .. row.id .. '" })' })
    end
  elseif id == "copy-title" then
    noctalia.copyToClipboard(row.title, "text/plain")
  end
end

function M.activate(row)
  if hasExt() then
    noctalia.ext.focusWindow(row.id)
  else
    noctalia.runAsync({ "hyprctl", "dispatch", 'hl.dsp.focus({ window = "address:' .. row.id .. '" })' })
  end
end

return M
