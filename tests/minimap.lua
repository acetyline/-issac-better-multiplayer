local role, tick, down, pause, custom = 1, 0, false, false, false
local mask, edges
local function noop() end
local function yes() return true end
local callbacks = {}
local steps, cursors, broken, device = 0, 0, false, -2
local function register(_, event, priority, fn)
    local list = callbacks[event] or {}
    callbacks[event] = list
    list[#list + 1] = {priority, fn}
    table.sort(list, function(a, b) return a[1] < b[1] end)
end
local function run(event)
    for _, entry in ipairs(callbacks[event]) do entry[2]() end
end
ModCallbacks = setmetatable({}, {__index = function(_, key) return key end})
CallbackPriority = {EARLY = -100, LATE = 100}
Input, ButtonAction, RoomTransitionAnim = {}, {ACTION_MAP = 13}, {}
Vector = function(x, y) return {X = x, Y = y} end
local room = {Data = {Type = 1}, GridIndex = 84, SafeGridIndex = 84, ListIndex = 0}
local level = {
    GetRooms = function() return {Size = 1, Get = function() return room end} end,
    GetRoomByIdx = function(_, id) if id == 84 then return room end end,
    GetCurrentRoomDesc = function() return room end, GetStage = function() return 1 end,
}
local game = {
    IsPaused = function() return pause end, GetFrameCount = function() return tick end,
    GetLevel = function() return level end, GetRoom = function() return room end,
    GetNumPlayers = function() return 2 end,
}
Game = function() return game end
Isaac = {
    AddPriorityCallback = register,
    AddCallback = function(mod, event, fn) register(mod, event, 0, fn) end,
    GetPlayer = function() return {Exists = yes, ControllerIndex = device} end,
}
gt = {
    Name = "GoodTripPlus", get_map_hold_state = noop,
    get_cursor_arrow_button = function() return 123 end,
    is_map_key_pressed = function() return custom end, get_map_key_binding = yes,
    teleport_to_grid_index = noop, _bmMapPatched = true, _bmLocalInput = {},
    step = function()
        steps = steps + 1
        if broken then error("fixture failure") end
    end,
    render_cursor = function() cursors = cursors + 1 end,
}
local api = {
    DisplayMode = 1, MouseTeleport = true, Config = {}, _gtpMapInputInstalled = true,
    GetLevel = function() return {room} end,
    IsLarge = function() return false end, GetConfig = function(self, key) return self[key] end,
    NextMapDisplayMode = function(self) self.DisplayMode = self.DisplayMode % 4 + 1 end,
}
MinimapAPI = api
assert(loadfile("transport/goodtrip.lua"))(function() return role end, function() return down, mask, edges end,
    function() error("unexpected travel") end, noop, noop, yes)
local function render(held, ticks)
    down = held
    for _ = 1, ticks do
        tick = tick + 1
        run("MC_POST_RENDER")
        run("MC_POST_RENDER")
    end
end
run("MC_POST_GAME_STARTED")
run("MC_POST_UPDATE")
for _, r in ipairs({1, 2}) do
    role = r
    api.DisplayMode = 1
    assert(api.MouseTeleport and not api:GetConfig("MouseTeleport"))
    render(true, 8)
    local held, ready, frames = gt:get_map_hold_state()
    assert(api:IsLarge() and held and ready and frames == 8)
    render(false, 1)
    assert(api.DisplayMode == 2 and not api:IsLarge())
    render(true, 9)
    render(false, 1)
    assert(api.DisplayMode == 2)
    custom = true
    render(false, 1)
    assert(api:IsLarge())
    custom = false
    render(false, 1)
    assert(api.DisplayMode == 3)
    render(true, 9)
    render(false, 1)
    assert(api.DisplayMode == 4)
    render(true, 2)
    pause = true
    render(false, 1)
    pause = false
    render(true, 2)
    run("MC_POST_NEW_ROOM")
    run("MC_POST_UPDATE")
    render(false, 1)
    assert(api.DisplayMode == 4 and not api:IsLarge())
end
assert(gt:teleport_to_grid_index(85) == false)
gt:step()
gt:render_cursor()
assert(steps == 0 and cursors == 0)
role = 1
render(true, 2)
gt:step()
gt:render_cursor()
assert(steps == 1 and cursors == 1)
pause = true
gt:step()
gt:render_cursor()
pause = false
run("MC_POST_NEW_ROOM")
gt:step()
gt:render_cursor()
run("MC_POST_UPDATE")
device = 4294967295
render(true, 2)
gt:step()
gt:render_cursor()
assert(steps == 1 and cursors == 1)
local old_steps, old_cursors = steps, cursors
for _, build in ipairs({511, 514, 522, 527}) do
    local pad = build >= 514 and 4 or 3
    local function read(_, slot)
        assert(slot == -2 and build == 511 or slot >= 0 and slot <= pad)
        return slot == pad
    end
    Input = {IsActionPressed = read, IsActionTriggered = read}
    if build >= 514 then Input.GetKeyboardDeviceId = function() return -2 end end
    role = 1
    device = -2
    mask, edges = 0, 0
    render(true, 1)
    assert(gt:get_cursor_arrow_button(1) == nil)
    mask, edges = nil, nil
    render(false, 1)
    custom = true
    render(false, 1)
    assert(gt:get_cursor_arrow_button(1) == 123)
    custom = false
    render(false, 1)
    for _, id in ipairs({-2, 4294967294, 0, 1, 2, 3}) do
        device = id
        render(true, 2)
        assert(gt._bmLocalInput.IsActionPressed(1, 3) == (id == 3))
        assert(gt._bmLocalInput.IsActionTriggered(1, 3) == (id == 3))
        render(false, 1)
    end
    for _, id in ipairs({4, 65537, 2147483649, -2147483647}) do
        device = id
        role = 1
        mask, edges = 0, 0
        render(true, 10)
        assert(api:IsLarge())
        assert(not gt._bmLocalInput.IsActionPressed(1, pad))
        assert(not gt._bmLocalInput.IsActionTriggered(1, pad))
        mask, edges = 2, 2
        render(true, 1)
        gt:step()
        gt:render_cursor()
        assert(steps == old_steps + 1 and cursors == old_cursors + 1)
        old_steps, old_cursors = steps, cursors
        assert(gt._bmLocalInput.IsActionPressed(1, id))
        assert(gt._bmLocalInput.IsActionTriggered(1, id))
        edges = 0
        render(true, 1)
        assert(gt._bmLocalInput.IsActionPressed(1, id))
        assert(not gt._bmLocalInput.IsActionTriggered(1, id))
        mask, edges = nil, nil
        render(false, 1)
        assert(not api:IsLarge())
        role = 2
        mask, edges = 0, 0
        render(true, 10)
        assert(api:IsLarge())
        assert(not gt._bmLocalInput.IsActionPressed(1, pad))
        assert(not gt._bmLocalInput.IsActionTriggered(1, pad))
        mask, edges = 2, 2
        render(true, 1)
        gt:step()
        gt:render_cursor()
        assert(steps == old_steps and cursors == old_cursors)
        mask, edges = nil, nil
        render(false, 1)
    end
end
role = 1
device = 4294967294
local function try_plus()
    tick = tick + 1
    callbacks.MC_POST_RENDER[1][2]()
    gt:step()
    gt:render_cursor()
end
api.Disable = true
try_plus()
api.Disable = false
local get_level = api.GetLevel
api.GetLevel = function() return {} end
try_plus()
api.GetLevel = function() error("loading") end
try_plus()
api.GetLevel = get_level
MinimapAPI = nil
try_plus()
MinimapAPI = api
gt._bmMapPatched = nil
try_plus()
assert(steps == old_steps and cursors == old_cursors)
gt._bmMapPatched = true
try_plus()
assert(steps == old_steps + 1 and cursors == old_cursors + 1)
broken = true
try_plus()
try_plus()
assert(steps == old_steps + 2 and cursors == old_cursors + 1)
role = 0
assert(gt:get_cursor_arrow_button(1) == 123)
assert(api:GetConfig("MouseTeleport"))
run("MC_PRE_GAME_EXIT")
print("Minimap input tests passed.")
