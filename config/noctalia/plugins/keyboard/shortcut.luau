--!nonstrict
-- The tile: lit while the keys follow the wallpaper; a click flips it. wooting-sync keeps the state in a file ("off",
-- anything else or no file = on), which `tm wooting` and tsukiyo's own toggle write too, so it's read again each second
-- while the Control Center is open. Greyed out where wooting-sync isn't installed.
local BIN = noctalia.expandPath("~/.local/bin/wooting-sync")
local STATE = noctalia.expandPath("~/.local/state/yomichi/wooting-sync")
local busy = false

local function isOn()
  local text = noctalia.fileExists(STATE) and noctalia.readFile(STATE) or ""
  return text:match("^%s*(.-)%s*$") ~= "off"
end

local function render()
  shortcut.setLabel("Keyboard RGB")
  shortcut.setIcon("keyboard", "keyboard-off")
  shortcut.setEnabled(noctalia.fileExists(BIN))
  shortcut.setActive(isOn())
end

function update()
  render()
end

function onClick()
  if busy then return end
  busy = true
  local started = noctalia.runAsync({ BIN, isOn() and "off" or "on" }, function(result)
    busy = false
    if result.exitCode ~= 0 then
      local err = (result.stderr or ""):match("^%s*(.-)%s*$")
      noctalia.notifyError("Keyboard RGB", err ~= "" and err or "wooting-sync failed")
    end
    render()
  end)
  if not started then busy = false end
end

render()
