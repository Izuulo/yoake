-- Monitors: anything not named in local.lua runs at its preferred mode, placed automatically. local.lua (this
-- machine's monitors, not committed; see local.example.lua) is read when it exists.
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })
package.loaded["local"] = nil
local ok, err = pcall(require, "local")
if not ok and not tostring(err):match("module 'local' not found") then error(err) end
