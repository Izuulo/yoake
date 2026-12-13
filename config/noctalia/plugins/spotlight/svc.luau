--!nonstrict
-- Opens Spotlight: `noctalia msg plugin yoake/spotlight:svc all open`. A hidden layer has no runtime to take IPC, so
-- this service shows it, and enters Hyprland's "spotlight" submap (desk/binds.lua), which sends the layer its keys.
function onIpc(event, _payload)
  if event == "open" then
    noctalia.layer.show("search")
    noctalia.runAsync({ "hyprctl", "dispatch", 'hl.dsp.submap("spotlight")' })
  end
end
