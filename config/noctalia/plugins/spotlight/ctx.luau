--!nonstrict
-- What every source of one runtime shares: the settings (prefs.luau) and the run counts (usage.json). Whoever
-- starts the runtime (layer.luau on each open, svc.luau for hotkeys) fills it with Ctx.refresh(); the sources read it.
local Prefs = require("./prefs.luau")

local M = {}

M.prefs = Prefs.defaults()
M.usage = {}

function M.refresh()
  local ok, p = pcall(Prefs.load)
  M.prefs = ok and p or Prefs.defaults()
  local ok2, u = pcall(Prefs.loadUsage)
  M.usage = ok2 and u or {}
end

return M
