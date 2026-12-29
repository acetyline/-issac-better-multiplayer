local role, frame, key = 0, nil, nil
local events = {}
local function noop() end
local function register(_, event, priority, fn)
    local list = events[event] or {}
    events[event] = list
    list[#list+1] = {priority, fn}
    table.sort(list, function(a,b) return a[1] < b[1] end)
end
local function run(event, ...)
    for _, entry in ipairs(events[event]) do
        local value = entry[2](nil, ...)
        if value ~= nil then return value end
    end
end
local function names()
    return setmetatable({}, {__index=function(_, name) return name end})
end
ModCallbacks, ButtonAction, InputHook = names(), names(), names()
CallbackPriority = {IMPORTANT=-200, EARLY=-100, LATE=100}
FamiliarVariant, CollectibleType, TrinketType = {}, {}, {}
CacheFlag = {CACHE_DAMAGE=1,CACHE_FIREDELAY=2,CACHE_SHOTSPEED=4,CACHE_RANGE=8,CACHE_SPEED=16,CACHE_LUCK=32}
Keyboard = {KEY_A=65, KEY_L=76, KEY_Z=90, KEY_F10=299}
Input = {IsButtonPressed=function(k) return key == k end}
Isaac = {AddPriorityCallback=register, AddCallback=function(mod,event,fn) register(mod,event,0,fn) end}
assert(loadfile("transport/desync_guard.lua"))(function() return role end, function() return frame end, noop, noop)

local opens, closes, velocities = 0, 0, {3.78, -0.82, 1e-11}
local function make_menu()
    local menu = {IsVisible=false}
    function menu.OpenConfigMenu(arg)
        opens = opens + 1
        menu.IsVisible = true
        return arg, "opened"
    end
    function menu.CloseConfigMenu()
        closes = closes + 1
        menu.IsVisible = false
    end
    return menu
end
local cb = ModCallbacks
Isaac.AddCallback({}, cb.MC_POST_RENDER, function()
    local menu = ModConfigMenu
    if not menu then return end
    if key then menu.OpenConfigMenu() end
    if menu.IsVisible then
        for i=1,#velocities do velocities[i] = 0 end
    end
end)

run(cb.MC_POST_GAME_STARTED)
run(cb.MC_POST_RENDER)
ModConfigMenu = make_menu()
for _,client in ipairs({1,2}) do
    role, frame = client, 0
    for _,button in ipairs({Keyboard.KEY_L,13,Keyboard.KEY_F10}) do
        key = button
        run(cb.MC_POST_RENDER)
        assert(opens == 0 and closes == 0 and not ModConfigMenu.IsVisible)
        assert(velocities[1] == 3.78 and velocities[2] == -0.82 and velocities[3] == 1e-11)
        assert(run(cb.MC_INPUT_ACTION,nil,InputHook.IS_ACTION_PRESSED,ButtonAction.ACTION_LEFT) == nil)
    end
    local map = run(cb.MC_INPUT_ACTION,nil,InputHook.IS_ACTION_PRESSED,ButtonAction.ACTION_MAP)
    if client == 1 then assert(map == false) else assert(map == nil) end
    key = nil
    local hook = ModConfigMenu.OpenConfigMenu
    run(cb.MC_PRE_GAME_EXIT)
    run(cb.MC_POST_GAME_STARTED)
    assert(ModConfigMenu.OpenConfigMenu == hook)
    frame = nil
    ModConfigMenu.OpenConfigMenu()
    assert(opens == 0)
    ModConfigMenu = make_menu()
end

role, frame = 0, 198
ModConfigMenu.IsVisible = true
run(cb.MC_POST_RENDER)
assert(closes == 1 and velocities[1] == 3.78)
ModConfigMenu.OpenConfigMenu()
assert(opens == 0)
frame = nil
local value, status = ModConfigMenu.OpenConfigMenu(42)
assert(value == 42 and status == "opened" and opens == 1)
run(cb.MC_POST_RENDER)
assert(ModConfigMenu.IsVisible and velocities[1] == 0)
print("Config menu, online movement, host F10, late load, rejoin and offline controls passed.")
