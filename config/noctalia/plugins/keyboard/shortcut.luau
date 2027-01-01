--!nonstrict
-- The tile: a click goes to the next of wooting-sync's three modes. `tm wooting` and tsukiyo's own toggle change the mode
-- too, so `wooting-sync status` ("on", "fn" or "off") is asked again each second while the Control Center is open.
-- Greyed out where wooting-sync isn't installed.
local BIN = noctalia.expandPath("~/.local/bin/wooting-sync")
local mode = "on"      -- what status last said
local asking = false
local busy = false

-- { label, lit }
local MODES = {
  on = { "Keys: Theme", true },
  fn = { "Keys: Theme + Fn", true },
  off = { "Keys: Own", false },
}

local function render()
  local m = MODES[mode]
  shortcut.setLabel(m[1])
  shortcut.setIcon("keyboard", "keyboard-off")
  shortcut.setEnabled(noctalia.fileExists(BIN))
  shortcut.setActive(m[2])
end

local function ask()
  if asking or not noctalia.fileExists(BIN) then return end
  asking = true
  local started = noctalia.runAsync({ BIN, "status" }, function(result)
    asking = false
    local said = (result.stdout or ""):match("^%s*(.-)%s*$")
    if result.exitCode == 0 and MODES[said] then mode = said end
    render()
  end)
  if not started then asking = false end
end

function update()
  ask()
end

function onClick()
  if busy then return end
  busy = true
  local started = noctalia.runAsync({ BIN, "cycle" }, function(result)
    busy = false
    if result.exitCode ~= 0 then
      local err = (result.stderr or ""):match("^%s*(.-)%s*$")
      noctalia.notifyError("Keyboard RGB", err ~= "" and err or "wooting-sync failed")
    end
    ask()
  end)
  if not started then busy = false end
end

render()
ask()
