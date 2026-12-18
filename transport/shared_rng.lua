local simulationFrame = ...
local localRandom = math.random
local localRandomSeed = math.randomseed
local localIsaacRandom = Random
local localRandomVector = RandomVector
local mask = 0xffffffff

local rng_mod = { Name = "Better Multiplayer SharedRNG" }
local in_render = false
local anchor_frame = nil
local anchor_room_seed = nil
local anchor_stage = nil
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

    local game = Game()
    local room = game:GetRoom()
    local level = game:GetLevel()
    local roomSeed = room and room:GetSpawnSeed() or 0
    local stage = level and level:GetStage() or 0

    if frame ~= anchor_frame or roomSeed ~= anchor_room_seed or stage ~= anchor_stage then
        local startSeed = game:GetSeeds():GetStartSeed()
        local state = mix(startSeed, stage)
        state = mix(state, roomSeed)
        state = mix(state, frame)
        anchor_state = mix(state, 0x9e3779b9)
        anchor_step = 0
        anchor_frame = frame
        anchor_room_seed = roomSeed
        anchor_stage = stage
    end

    anchor_step = anchor_step + 1
    return mix(anchor_state, anchor_step)
end

-- Globally determinize math.random, Random(), and RandomVector() during online
-- lockstep simulation ticks while leaving render callbacks and singleplayer untouched.
math.random = function(m, n)
    local word = next_online_word()
    if word == nil then
        if n ~= nil then
            return localRandom(m, n)
        elseif m ~= nil then
            return localRandom(m)
        end
        return localRandom()
    end

    if m == nil then
        return word / 4294967296.0
    end
    local low = math.floor(m)
    if n == nil then
        if low < 1 then
            return localRandom(m)
        end
        return 1 + (word % low)
    end
    local high = math.floor(n)
    if high < low then
        return localRandom(m, n)
    end
    local span = high - low + 1
    return low + (word % span)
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

local function enter_render()
    in_render = true
end

local function leave_render()
    in_render = false
end

local room_rng_hooked = false
local orig_room_get_random_pos = nil

local function install_room_rng_hook()
    if room_rng_hooked then return end
    local okRoom, room = pcall(function() return Game():GetRoom() end)
    if not okRoom or not room then return end
    local okMt, mt = pcall(getmetatable, room)
    if not okMt or type(mt) ~= "table" then return end
    local target = type(mt.__index) == "table" and mt.__index or mt
    if type(target.GetRandomPosition) ~= "function" then return end

    orig_room_get_random_pos = target.GetRandomPosition
    target.GetRandomPosition = function(self, margin)
        local wx = next_online_word()
        if wx == nil then
            return orig_room_get_random_pos(self, margin)
        end
        local wy = next_online_word() or mix(wx, 0x85ebca6b)
        local tl = self:GetTopLeftPos()
        local br = self:GetBottomRightPos()
        local x = tl.X + (br.X - tl.X) * (wx / 4294967296.0)
        local y = tl.Y + (br.Y - tl.Y) * (wy / 4294967296.0)
        return self:GetClampedPosition(Vector(x, y), margin or 0)
    end
    room_rng_hooked = true
end

local function reset_anchor()
    install_room_rng_hook()
    in_render = false
    anchor_frame = nil
    anchor_room_seed = nil
    anchor_stage = nil
    anchor_step = 0
end

Isaac.AddPriorityCallback(rng_mod, ModCallbacks.MC_POST_RENDER, -1000000, enter_render)
Isaac.AddPriorityCallback(rng_mod, ModCallbacks.MC_POST_RENDER, 1000000, leave_render)
Isaac.AddPriorityCallback(rng_mod, ModCallbacks.MC_POST_PLAYER_RENDER, -1000000, enter_render)
Isaac.AddPriorityCallback(rng_mod, ModCallbacks.MC_POST_PLAYER_RENDER, 1000000, leave_render)
Isaac.AddPriorityCallback(rng_mod, ModCallbacks.MC_POST_EFFECT_RENDER, -1000000, enter_render)
Isaac.AddPriorityCallback(rng_mod, ModCallbacks.MC_POST_EFFECT_RENDER, 1000000, leave_render)
Isaac.AddPriorityCallback(rng_mod, ModCallbacks.MC_GET_SHADER_PARAMS, -1000000, enter_render)
Isaac.AddPriorityCallback(rng_mod, ModCallbacks.MC_GET_SHADER_PARAMS, 1000000, leave_render)
Isaac.AddPriorityCallback(rng_mod, ModCallbacks.MC_POST_UPDATE, -1000000, leave_render)
Isaac.AddPriorityCallback(rng_mod, ModCallbacks.MC_POST_PLAYER_UPDATE, -1000000, leave_render)
Isaac.AddPriorityCallback(rng_mod, ModCallbacks.MC_POST_GAME_STARTED, -1000000, reset_anchor)
Isaac.AddPriorityCallback(rng_mod, ModCallbacks.MC_POST_NEW_ROOM, -1000000, reset_anchor)

BetterMultiplayerRng = {
    ClientVersion = "0.5.0",
    ClientBuild = 500,
    Float = float,
    IsInRender = function()
        return in_render
    end,
    TimeMachine = function(machineSeed, playerSeed)
        return float("TimeMachine:updates", machineSeed, playerSeed) or localRandom()
    end,
}
