-- Hyprland (0.57, Lua) for the Noctalia desktop: the noctalia-desk kigae profile links this folder to ~/.config/hypr.
-- Self-contained: everything is in this folder (desk/*.lua), nothing is read from tsukiyo or Caelestia, so the config
-- loads the same in kigae's throwaway check home as on the live desktop. Finn's look, monitors and keys are copied
-- from tsukiyo (hypr/hypr-vars.lua, hypr/hypr-user.lua, hypr/local.lua, hypr/shared/binds-shared.lua) with every
-- Caelestia piece replaced by its Noctalia counterpart.
local home = os.getenv("HOME")
local here = home .. "/.config/hypr"
package.path = here .. "/?.lua;" .. package.path

-- every module is re-read on `hyprctl reload`
for name in pairs(package.loaded) do
    if name:match("^desk%.") then package.loaded[name] = nil end
end

require("desk.env")
require("desk.monitors")
require("desk.look")
require("desk.input")
require("desk.execs")
require("desk.rules")
require("desk.workspaces")
require("desk.binds")
