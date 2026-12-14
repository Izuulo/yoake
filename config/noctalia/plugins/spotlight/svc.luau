--!nonstrict
-- Opens Spotlight: `noctalia msg plugin yoake/spotlight:svc all open`. A hidden layer has no runtime to take IPC, so
-- this service shows it, and enters Hyprland's "spotlight" submap (desk/binds.lua), which sends the layer its keys.
function onIpc(event, _payload)
  if event == "open" then
    -- hide first: a layer still running its close animation is shown, and show alone would do nothing (it would then
    -- hide with the keyboard left in the submap). Hidden, show starts a new runtime that opens as usual.
    -- The glass layer (glass.luau) goes under the card: shown after, so it reads the new card's shape.
    noctalia.layer.hide("glass")
    noctalia.layer.hide("search")
    noctalia.layer.show("search")
    noctalia.layer.show("glass")
    noctalia.runAsync({ "hyprctl", "dispatch", 'hl.dsp.submap("spotlight")' })
  end
end
