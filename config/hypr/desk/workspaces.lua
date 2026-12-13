-- Linked workspaces (from tsukiyo's hypr-user.lua): each monitor has its own five, the main screen 1-5, the side
-- screen 6-10, in pairs 1+6 ... 5+10. While linked (default; Super+K toggles, a notification says which) switching
-- either monitor switches the other to the pair, without moving focus. The unlinked flag file is the same one
-- tsukiyo uses, so the choice carries over between the two desktops.
local home = os.getenv("HOME")
local MAIN = os.getenv("TSUKIYO_MAIN") or "DP-3"
local SIDE = os.getenv("TSUKIYO_SIDE") or "DP-1"
local LINK = 5

for i = 1, LINK do
    hl.workspace_rule({ workspace = tostring(i),        monitor = MAIN, persistent = true, default = (i == 1) })
    hl.workspace_rule({ workspace = tostring(i + LINK), monitor = SIDE, persistent = true, default = (i == 1) })
end
local function off_of(mon) return (mon == SIDE) and LINK or 0 end

local UNLINKED_FLAG = home .. "/.cache/tsukiyo-workspaces-unlinked"
local function file_exists(p) local f = io.open(p, "r"); if f then f:close() return true end return false end
local linked, syncing = not file_exists(UNLINKED_FLAG), false

local function sync_linked(from_main)
    if syncing or not linked then return end
    local a, b, f = hl.get_monitor(MAIN), hl.get_monitor(SIDE), hl.get_active_monitor()
    if from_main == true then f = a end
    if not (a and b and a.active_workspace and b.active_workspace) then return end
    local wa, wb = a.active_workspace.id, b.active_workspace.id
    syncing = true
    if f and f.name == SIDE then
        if wb and wb > LINK and wb <= 2 * LINK and wa ~= wb - LINK then a:set_workspace(wb - LINK) end
    else
        if wa and wa >= 1 and wa <= LINK and wb ~= wa + LINK then b:set_workspace(wa + LINK) end
    end
    syncing = false
end
hl.on("workspace.active", function() sync_linked() end)

local M = { side = SIDE }

function M.toggle_link()
    linked = not linked
    if linked then os.remove(UNLINKED_FLAG) else local f = io.open(UNLINKED_FLAG, "w"); if f then f:close() end end
    if linked then sync_linked(true) end
    hl.exec_cmd(linked
        and "notify-send -a workspaces -r 4242 -t 1600 'Workspaces linked' 'Both monitors switch together'"
        or  "notify-send -a workspaces -r 4242 -t 1600 'Workspaces unlinked' 'Each monitor switches on its own'")
end

-- Super+1-5: that pair's workspace on the focused monitor; Super+6-0: the side screen's 6-10
function M.ws(n)
    local m = hl.get_active_monitor()
    return (n <= LINK and m and m.name == SIDE) and n + LINK or n
end

-- Ctrl+Super+Left/Right, Super+scroll: the next / previous of this monitor's five, no wrap
function M.step(dir)
    local m = hl.get_active_monitor()
    local cur = m and m.active_workspace and m.active_workspace.id
    if not cur or cur < 1 then return end
    local off = off_of(m.name)
    local target = cur + dir
    if target > off and target <= off + LINK then hl.dispatch(hl.dsp.focus({ workspace = target })) end
end

return M
