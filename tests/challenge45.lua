local frame, challenge, room_seed = 10, 45, 12345
local log, callbacks = {}, {}
local room = { GetSpawnSeed = function() return room_seed end }
local seeds = { GetStartSeed = function() return 54321 end }
local level = { GetStage = function() return 2 end }
Game = function() return {
    GetRoom = function() return room end,
    GetSeeds = function() return seeds end,
    GetLevel = function() return level end,
} end
Challenge = { CHALLENGE_DELETE_THIS = 45 }
PickupVariant = { PICKUP_COLLECTIBLE = 100 }
ModCallbacks = { MC_POST_NEW_ROOM = 19, MC_PRE_GAME_EXIT = 17, MC_POST_PICKUP_INIT = 34,
                 MC_POST_GET_COLLECTIBLE = 63, MC_POST_RENDER = 2 }
Isaac = {
    GetChallenge = function() return challenge end,
    DebugString = function(message) log[#log+1] = message end,
    AddPriorityCallback = function(_, event, _, fn, filter)
        if event == 34 then assert(filter == 100) end
        callbacks[event] = fn
    end,
}
Random = function() return 777 end
_RunCallback = function() return Random() end
assert(loadfile("transport/shared_rng.lua"))(function() return frame end)

local function run(trace)
    callbacks[19]()
    local result, seen = {}, {}
    for i = 1, 10 do
        local seed = Random()
        assert(seed > 0 and not seen[seed])
        seen[seed], result[i] = true, seed
        if trace then
            local item = 0x100000000 - i
            local pickup = {SubType = item, InitSeed = 8080 + i}
            assert(callbacks[63](nil, item, 0, true, seed) == nil)
            assert(callbacks[34](nil, pickup) == nil)
            assert(pickup.SubType == item and pickup.InitSeed == 8080 + i)
        end
        assert(Isaac.RunCallback(2) == 777)
    end
    return table.concat(result, ",")
end

local expected = run(false)
assert(run(true) == expected and #log == 20)
assert(log[1]:find("[BM challenge45] roll frame=10 room=12345 item=4294967295 seed=", 1, true))
assert(log[2]:find("pedestal frame=10 room=12345 item=4294967295 seed=8081", 1, true))
challenge = 0
assert(run(true) == expected and #log == 20)
room_seed = 12346
assert(run(false) ~= expected)
frame, challenge = nil, 45
callbacks[63](nil, 1, 0, true, 22)
callbacks[34](nil, {SubType = 1, InitSeed = 33})
assert(Random() == 777 and #log == 20)
print("Challenge 45 diagnostics, item preservation and shared random streams passed.")
