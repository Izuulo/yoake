--!nonstrict
-- The tile: a click goes to the next of wooting-sync's three modes. Its state file ("on", "fn" or "off"; no file = on) is
-- also written by `tm wooting` and tsukiyo's own toggle, so it's read again each second while the Control Center is
-- open. Greyed out where wooting-sync isn't installed.
local BIN = noctalia.expandPath("~/.local/bin/wooting-sync")
local STATE = noctalia.expandPath("~/.local/state/yomichi/wooting-sync")
local busy = false

-- { label, lit }
local MODES = {
  on = { "Keys: Theme", true },
  fn = { "Keys: Theme + Fn", true },
  off = { "Keys: Own", false },
}

local function mode()
  local text = noctalia.fileExists(STATE) and noctalia.readFile(STATE) or ""
  return MODES[text:match("^%s*(.-)%s*$")] or MODES.on
end

local function render()
  local m = mode()
  shortcut.setLabel(m[1])
  shortcut.setIcon("keyboard", "keyboard-off")
  shortcut.setEnabled(noctalia.fileExists(BIN))
  shortcut.setActive(m[2])
end

function update()
  render()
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
    render()
  end)
  if not started then busy = false end
end

render()
