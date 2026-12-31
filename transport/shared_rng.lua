local simulationFrame, roomRole = ...
local localRandom = math.random
local localRandomSeed = math.randomseed
local localIsaacRandom = Random
local localRandomVector = RandomVector
local mask = 0xffffffff

local rng_mod = { Name = "Better Multiplayer SharedRNG" }
local in_render = false
local anchor_frame = nil
local anchor_room_seed = nil
local room_seed, start_seed, stage = 0, 0, 0
local anchor_state = 0
local anchor_step = 0

local function mix(state, value)
    local word = (state ~ value) & mask
    word = ((word ~ (word >> 16)) * 0x7feb352d) & mask
    word = ((word ~ (word >> 15)) * 0x846ca68b) & mask
    return word ~ (word >> 16)
end

local function float(stream, entitySeed, actorSeed, sample)
    local frame = simulationFrame()
    if frame == nil then return nil end

    local game = Game()
    local seed = mix(game:GetSeeds():GetStartSeed(), #stream)
    for i = 1, #stream do
        seed = mix(seed, stream:byte(i))
    end
    seed = mix(seed, game:GetRoom():GetSpawnSeed())
    seed = mix(seed, frame)
    seed = mix(seed, entitySeed)
    seed = mix(seed, actorSeed)
    return mix(seed, sample or 0) / 4294967296.0
end

local function next_online_word()
    if in_render then return nil end
    local frame = simulationFrame()
    if frame == nil then return nil end

    if frame ~= anchor_frame or room_seed ~= anchor_room_seed then
        local roomSeed, startSeed = room_seed, start_seed
        local state = mix(startSeed, stage)
        state = mix(state, roomSeed)
        state = mix(state, frame)
        anchor_state = mix(state, 0x9e3779b9)
        anchor_step = 0
        anchor_frame = frame
        anchor_room_seed = roomSeed
    end

    anchor_step = anchor_step + 1
    return mix(anchor_state, anchor_step)
end

-- Globally determinize math.random, Random(), and RandomVector() during online
-- lockstep simulation ticks while leaving render callbacks and singleplayer untouched.
math.random = function(...)
    local word = next_online_word()
    if word == nil then return localRandom(...) end
    local argc = select("#", ...)
    if argc == 0 then return word / 4294967296.0 end
    local m, n = ...
    local low = argc == 1 and 1 or math.tointeger(m)
    local high = math.tointeger(argc == 1 and m or n)
    if argc > 2 or not low or not high or high < low or high - low < 0 or high - low == math.maxinteger then
        return localRandom(...)
    end
    local span = high - low + 1
    if span > 0x100000000 then
        word = ((word & 0x7fffffff) << 32) | next_online_word()
    end
    return low + word % span
end

math.randomseed = function(seed)
    if not in_render and simulationFrame() ~= nil then
        return
    end
    return localRandomSeed(seed)
end

if localIsaacRandom then
    Random = function()
        local word = next_online_word()
        if word == nil then
            return localIsaacRandom()
        end
        local value = word & 0x7fffffff
        if value == 0 then value = 1 end
        return value
    end
end

if localRandomVector then
    RandomVector = function()
        local word = next_online_word()
        if word == nil then
            return localRandomVector()
        end
        return Vector.FromAngle((word / 4294967296.0) * 360.0)
    end
end

-- The stock dispatcher stops at the first callback result, including shader tables.
local renders = {}
for name, id in pairs(ModCallbacks) do
    if type(name) == "string" and (name:find("RENDER", 1, true) or name == "MC_GET_SHADER_PARAMS") then
        renders[id] = true
    end
end
local dispatch = _RunCallback
local function scoped_dispatch(id, ...)
    if in_render or not renders[id] then return dispatch(id, ...) end
    in_render = true
    local ok, result = pcall(dispatch, id, ...)
    in_render = false
    if not ok then error(result, 0) end
    return result
end
_RunCallback = scoped_dispatch
rawset(Isaac, "RunCallbackWithParam", scoped_dispatch)
rawset(Isaac, "RunCallback", function(id, ...) return scoped_dispatch(id, nil, ...) end)

local function reset_anchor()
    anchor_frame, anchor_room_seed, anchor_step = nil, nil, 0
    room_seed, start_seed, stage = 0, 0, 0
end

local function enter_room()
    reset_anchor()
    local game = Game()
    local room = game:GetRoom()
    if room then
        room_seed = room:GetSpawnSeed()
        start_seed = game:GetSeeds():GetStartSeed()
        stage = game:GetLevel():GetStage()
    end
end

Isaac.AddPriorityCallback(rng_mod, ModCallbacks.MC_POST_NEW_ROOM, -1000000, enter_room)
Isaac.AddPriorityCallback(rng_mod, ModCallbacks.MC_PRE_GAME_EXIT, -1000000, reset_anchor)

local function trace_item(event, item, seed, pool)
    local frame = simulationFrame()
    if frame == nil or Isaac.GetChallenge() ~= Challenge.CHALLENGE_DELETE_THIS then return end
    local game = Game()
    local room = game:GetRoom()
    Isaac.DebugString("[BM challenge45] " .. event
        .. " frame=" .. frame .. " room=" .. tostring(room and room:GetSpawnSeed())
        .. " item=" .. tostring(item) .. " seed=" .. tostring(seed)
        .. (pool and " pool=" .. pool or ""))
end

Isaac.AddPriorityCallback(rng_mod, ModCallbacks.MC_POST_GET_COLLECTIBLE, -1000000,
    function(_, item, pool, _, seed)
        trace_item("roll", item, seed, pool)
    end)
Isaac.AddPriorityCallback(rng_mod, ModCallbacks.MC_POST_PICKUP_INIT, -1000000,
    function(_, pickup)
        trace_item("pedestal", pickup.SubType, pickup.InitSeed)
    end, PickupVariant.PICKUP_COLLECTIBLE)

BetterMultiplayerRng = {
    ClientVersion = "0.6.2",
    ClientBuild = 602,
    Float = float,
    Online = function() return simulationFrame() ~= nil end,
    InSession = function() return simulationFrame() ~= nil or (roomRole ~= nil and roomRole() ~= 0) end,
    IsInRender = function()
        return in_render
    end,
    TimeMachine = function(machineSeed, playerSeed)
        return float("TimeMachine:updates", machineSeed, playerSeed) or localRandom()
    end,
}
