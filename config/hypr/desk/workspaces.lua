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
    -- Mission Control reads the flag again (its drags act on one monitor or both)
    hl.exec_cmd(home .. "/.config/hypr/scripts/mission-control ipc call mission-control refresh")
end

-- Mission Control's desktop reordering (config/mission-control): globals, so it can call them through `hyprctl repl`.
-- Linked: both monitors' halves move together; unlinked: only monitor `mon`'s. Whoever was looking at a moved desktop
-- keeps looking at the same windows. Both return true when they did something.
local function scope(mon)
    if linked or mon == nil then return { 0, LINK } end
    return { off_of(mon) }
end
-- `dest(k)`: where desktop k (1..LINK) goes. Moves every window of the scope's desktops there in one pass, then the
-- monitors' views with them.
local function remap(offs, dest)
    local moves = {}
    for _, w in ipairs(hl.get_windows()) do
        local id = w.workspace and w.workspace.id
        for _, off in ipairs(offs) do
            if id and id > off and id <= off + LINK and dest(id - off) ~= id - off then
                moves[#moves + 1] = { w.address, off + dest(id - off) }
            end
        end
    end
    for _, m in ipairs(moves) do
        hl.dispatch(hl.dsp.window.move({ workspace = m[2], window = "address:" .. m[1], follow = false }))
    end
    syncing = true
    for _, off in ipairs(offs) do
        local m = hl.get_monitor(off == 0 and MAIN or SIDE)
        local cur = m and m.active_workspace and m.active_workspace.id
        if cur and cur > off and cur <= off + LINK and dest(cur - off) ~= cur - off then m:set_workspace(off + dest(cur - off)) end
    end
    syncing = false
end
local function valid(k) return type(k) == "number" and k >= 1 and k <= LINK and k == math.floor(k) end

-- swap desktops a and b
function spaces_swap(a, b, mon)
    if a == b or not valid(a) or not valid(b) then return false end
    remap(scope(mon), function(k) return k == a and b or k == b and a or k end)
    return true
end

-- move desktop `from` to position `to`; the ones in between shift over by one (drag-reorder)
function spaces_move(from, to, mon)
    if from == to or not valid(from) or not valid(to) then return false end
    remap(scope(mon), function(k)
        if k == from then return to end
        if from < to and k > from and k <= to then return k - 1 end
        if to < from and k >= to and k < from then return k + 1 end
        return k
    end)
    return true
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
