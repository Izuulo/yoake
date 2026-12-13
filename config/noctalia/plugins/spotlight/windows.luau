--!nonstrict
-- @ Windows (also in plain search): open windows (hyprctl clients), matched on title and app. Enter focuses it, on
-- whatever workspace. "@" alone lists them all.
local M = { id = "windows", section = "Windows", symbol = "@", hint = "Open windows", global = true, emptyLists = true }

function M.query(term, done, prefixed)
  noctalia.runAsync({ "hyprctl", "clients", "-j" }, function(result)
    local ok, clients = pcall(noctalia.json.decode, result.stdout or "")
    local out = {}
    if result.exitCode ~= 0 or not ok or type(clients) ~= "table" then
      local why = (result.exitCode ~= 0) and ("hyprctl exited " .. tostring(result.exitCode)) or "hyprctl gave no window list"
      if prefixed then out[1] = { id = "", title = "Windows couldn't be listed", subtitle = why, glyph = "alert-triangle" } end
      done(out)
      return
    end
    if ok and type(clients) == "table" then
      for i, c in clients do
        if c.mapped ~= false and (c.title or "") ~= "" then
          local app = c.class or ""
          local s = 1 - i * 0.001
          if term ~= "" then
            s = math.max(noctalia.fuzzyScore(term, c.title) or 0, noctalia.fuzzyScore(term, app) or 0)
          end
          if term == "" or s > 0 then
            local ws = c.workspace and c.workspace.name or ""
            table.insert(out, {
              id = c.address, title = c.title, subtitle = app .. (ws ~= "" and ("  ·  workspace " .. ws) or ""),
              icon = app:lower(), glyph = "app-window", score = s,
            })
          end
        end
      end
    end
    if #out == 0 and prefixed then out[1] = { id = "", title = "No windows match", subtitle = term, glyph = "app-window" } end
    done(out)
  end)
end

function M.activate(row)
  noctalia.runAsync({ "hyprctl", "dispatch", 'hl.dsp.focus({ window = "address:' .. row.id .. '" })' })
end

return M
