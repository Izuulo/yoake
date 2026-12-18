-- desk/workspaces.lua's Mission Control functions (spaces_swap, spaces_move) under a stub `hl`: fake monitors and
-- windows, moves applied at once. Run by tests/run.sh as `HOME=<empty dir> lua tests/workspaces_test.lua <repo>`.
local repo = arg[1] or "."
local fails = 0
local function check(cond, what) if not cond then fails = fails + 1; print("FAIL: " .. what) end end

local function setup(linked)
    local home = os.getenv("HOME")
    local flag = home .. "/.cache/tsukiyo-workspaces-unlinked"
    os.execute("mkdir -p '" .. home .. "/.cache'")
    if linked then os.remove(flag) else local f = io.open(flag, "w"); f:close() end

    local W = {}   -- address -> { workspace = { id } }
    local function monitor(name, ws)
        local m = { name = name, active_workspace = { id = ws } }
        function m:set_workspace(id) self.active_workspace = { id = id } end
        return m
    end
    local mons = { ["DP-3"] = monitor("DP-3", 1), ["DP-1"] = monitor("DP-1", 6) }
    _G.hl = {
        workspace_rule = function() end,
        on = function() end,
        exec_cmd = function() end,
        get_monitor = function(n) return mons[n] end,
        get_active_monitor = function() return mons["DP-3"] end,
        get_windows = function()
            local out = {}
            for a, w in pairs(W) do out[#out + 1] = { address = a, workspace = { id = w.ws } } end
            table.sort(out, function(x, y) return x.address < y.address end)
            return out
        end,
        dsp = { window = { move = function(t) return t end } },
        dispatch = function(t) W[t.window:gsub("^address:", "")].ws = t.workspace end,
    }
    package.loaded["desk.workspaces"] = nil
    dofile(repo .. "/config/hypr/desk/workspaces.lua")
    return W, mons
end
local function where(W)
    local t = {}
    for a, w in pairs(W) do t[a] = w.ws end
    return t
end
local function same(a, b)
    for k, v in pairs(a) do if b[k] ~= v then return false end end
    for k, v in pairs(b) do if a[k] ~= v then return false end end
    return true
end
local function populate(W)
    -- one window per desktop on both monitors, plus two on desktop 3 and one off the numbered desktops
    for id = 1, 10 do W["w" .. id] = { ws = id } end
    W.x3 = { ws = 3 }
    W.special = { ws = -98 }
end

-- linked: a swap moves both monitors' halves, and swapping back restores everything
do
    local W, mons = setup(true); populate(W)
    local before = where(W)
    check(spaces_swap(1, 3, "DP-3") == true, "swap returns true")
    check(W.w1.ws == 3 and W.w3.ws == 1 and W.x3.ws == 1, "linked swap moves DP-3's desktops")
    check(W.w6.ws == 8 and W.w8.ws == 6, "linked swap moves DP-1's desktops too")
    check(W.special.ws == -98 and W.w2.ws == 2 and W.w7.ws == 7, "linked swap leaves the rest alone")
    check(mons["DP-3"].active_workspace.id == 3 and mons["DP-1"].active_workspace.id == 8, "views follow their windows")
    spaces_swap(1, 3, "DP-3")
    check(same(before, where(W)), "swap round-trips")
end

-- unlinked: only the named monitor's desktops move
do
    local W = setup(false); populate(W)
    spaces_swap(2, 5, "DP-1")
    check(W.w7.ws == 10 and W.w10.ws == 7, "unlinked swap moves DP-1's desktops")
    check(W.w2.ws == 2 and W.w5.ws == 5, "unlinked swap leaves DP-3 alone")
end

-- move: from -> to with the ones between shifting, and the reverse move restores everything
for _, linked in ipairs({ true, false }) do
    local W = setup(linked); populate(W)
    local before = where(W)
    check(spaces_move(1, 4, "DP-3") == true, "move returns true")
    check(W.w1.ws == 4 and W.w2.ws == 1 and W.w3.ws == 2 and W.x3.ws == 2 and W.w4.ws == 3 and W.w5.ws == 5,
          "move 1 -> 4 shifts 2-4 down")
    if linked then check(W.w6.ws == 9 and W.w7.ws == 6, "linked move moves DP-1 too")
    else check(W.w6.ws == 6 and W.w9.ws == 9, "unlinked move leaves DP-1 alone") end
    spaces_move(4, 1, "DP-3")
    check(same(before, where(W)), "move round-trips (" .. (linked and "linked" or "unlinked") .. ")")
end

-- nonsense is refused and changes nothing
do
    local W = setup(true); populate(W)
    local before = where(W)
    check(spaces_swap(2, 2, "DP-3") == false, "swap with itself refused")
    check(spaces_swap(0, 6, "DP-3") == false and spaces_move(1, 6, "DP-3") == false and spaces_move(1.5, 2) == false,
          "out-of-range refused")
    check(same(before, where(W)), "refused calls change nothing")
end

if fails > 0 then os.exit(1) end
print("OK")
