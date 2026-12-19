--!nonstrict
-- Spotlight's service: always running, unlike the layer (a hidden layer has no runtime to take IPC).
--   open [fullscreen]   `noctalia msg plugin yoake/spotlight:svc all open` (desk/spotlight.lua, Super and Super+Space):
--                       shows the layer and enters Hyprland's "spotlight" submap, which sends the layer its keys.
--                       "fullscreen" (the focused window is fullscreen): the layer goes on the overlay layer, which
--                       Hyprland draws and focuses over a fullscreen window (top, where it normally lives so its
--                       blur sees the bar untinted, sits under one); Auto placement then floats the card.
--   closed              Escape or Super from Hyprland's submap: if the layer is still up 0.7 s later (its runtime
--                       stuck or broken) it's hidden from here, so the keyboard always comes back.
--   run <command key>   a hotkey from Spotlight Settings (desk/spotlight.lua binds them): runs the command without
--                       showing Spotlight; one that needs an argument opens Spotlight in its argument field.
-- It also runs silent and compact script commands (scripts.luau) and notifies their last line, since the layer's
-- runtime ends when it closes.
local Ctx = require("./ctx.luau")
local Commands = require("./commands.luau")
local Prefs = require("./prefs.luau")

local SOURCES = {
  quicklinks = require("./quicklinks.luau"),
  apps = require("./apps.luau"),
  actions = require("./actions.luau"),
  scripts = require("./scripts.luau"),
  snippets = require("./snippets.luau"),
}

local opens = 0      -- bumped on every open: a backstop hide for an older one is dropped
local shownAt = 0

local function after(ms, fn)
  if noctalia.ext then
    noctalia.ext.after(ms, fn)
  else
    noctalia.runAsync({ "sleep", string.format("%.2f", ms / 1000) }, fn)
  end
end

-- The blur behind Spotlight (Settings → Appearance → Blur): blur.sh sets Hyprland's blur to it while Spotlight is open
-- and puts Hyprland's back once the layer has hidden (not at once: the card is still folding away over the blur).
local BLUR = noctalia.pluginDir() .. "/blur.sh"
local function blur(...)
  noctalia.runAsync({ BLUR, ... })
end

local function open(opts)
  opts = opts or {}
  local ok, prefs = pcall(Prefs.load)
  -- Match kitty: Hyprland's own blur, as on a kitty window (put back if a last open had changed it)
  if ok and prefs.kittyLook then blur("restore") else blur("size", tostring(ok and prefs.blurSize or 6)) end
  opens += 1
  shownAt = noctalia.nowMs()
  noctalia.state.set("openRequest", { fullscreen = opts.fullscreen == true, arg = opts.arg, run = opts.run,
                                      text = opts.text, at = shownAt })
  -- hide first: a layer still running its close animation is shown, and show alone would do nothing (it would then
  -- hide with the keyboard left in the submap). Hidden, show starts a new runtime that opens as usual.
  noctalia.layer.hide("search")
  noctalia.layer.configure("search", { layer = opts.fullscreen and "overlay" or "top", keyboard = "exclusive" })
  noctalia.layer.show("search")
  noctalia.runAsync({ "hyprctl", "dispatch", 'hl.dsp.submap("spotlight")' })
end

local function backstop()
  local mine = opens
  after(450, function()
    if mine == opens then blur("restore") end
  end)
  after(700, function()
    if mine == opens then
      noctalia.layer.hide("search")
      blur("restore")
    end
  end)
end

-- the layer's own close says so too (layer.luau close)
noctalia.state.watch("closing", function(_v) backstop() end)

-- silent / compact script commands handed over by the layer
local lastJob = 0
noctalia.state.watch("job", function(job)
  if type(job) ~= "table" or type(job.argv) ~= "table" or (job.at or 0) <= lastJob then return end
  lastJob = job.at or 0
  noctalia.runAsync(job.argv, function(result)
    local out = (result.stdout or ""):gsub("\27%[[%d;]*[A-Za-z]", ""):gsub("%s+$", "")
    local last = out:match("([^\n]*)$") or ""
    if result.exitCode ~= nil and result.exitCode ~= 0 then
      local err = (result.stderr or ""):gsub("%s+$", "")
      noctalia.notifyError(job.title, last ~= "" and last or (err ~= "" and err or ("exited " .. tostring(result.exitCode))))
    elseif last ~= "" and job.mode == "compact" then
      noctalia.notify(job.title, last)
    elseif last ~= "" then
      noctalia.osd.show("script", last)
    end
  end, 60000)
end)

-- A hotkey's command. Apps and scripts are read first (their lists aren't kept between runs); retried for 2 s.
local function runCommand(key)
  Ctx.refresh()
  local src, id = key:match("^([^:]+):(.*)$")
  local s = src and SOURCES[src]
  if not s then
    noctalia.notifyError("Spotlight hotkey", "No command " .. tostring(key))
    return
  end
  if s.open then pcall(s.open) end
  local tries = 0
  local function try()
    tries += 1
    local r = s.lookup(id)
    if not r then
      if tries < 10 then
        after(200, try)
      else
        noctalia.notifyError("Spotlight hotkey", "Couldn't find " .. key)
      end
      return
    end
    r.source, r.cmd = src, key
    local needsArg = (src == "quicklinks" and r.takesArgs) or (src == "scripts" and SOURCES.scripts.missing(r.script, nil))
    if needsArg then
      open({ arg = key })
      return
    end
    if (src == "scripts" and r.script.mode == "fullOutput") or key == "actions:timer" then
      open({ run = key })   -- its output shows in Spotlight
      return
    end
    local ok, res = pcall(s.activate, r, false, nil)
    if not ok then
      noctalia.notifyError("Spotlight hotkey", tostring(res))
      return
    end
    Commands.record(Ctx.usage, key, "", os.time())
    pcall(Prefs.saveUsage, Ctx.usage)
  end
  try()
end

function onIpc(event, payload)
  local arg = payload ~= nil and tostring(payload) or ""
  if event == "open" then
    open({ fullscreen = arg == "fullscreen" })
  elseif event == "closed" then
    backstop()
  elseif event == "run" then
    runCommand(arg)
  elseif event == "settings" then
    noctalia.runAsync({ "noctalia", "msg", "panel-open", "yoake/spotlight:settings" })
  end
end
