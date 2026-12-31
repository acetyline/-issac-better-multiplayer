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
ModCallbacks = { MC_POST_GAME_STARTED = 15, MC_POST_NEW_ROOM = 19, MC_PRE_GAME_EXIT = 17, MC_POST_PICKUP_INIT = 34,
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
local role = 0
assert(loadfile("transport/shared_rng.lua"))(function() return frame end, function() return role end)
assert(BetterMultiplayerRng.InSession() and BetterMultiplayerRng.Online())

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
assert(not BetterMultiplayerRng.InSession())
for _, id in ipairs({1, 2}) do
    role = id
    assert(BetterMultiplayerRng.InSession() and not BetterMultiplayerRng.Online())
end
role = 0
assert(not BetterMultiplayerRng.InSession())
callbacks[63](nil, 1, 0, true, 22)
callbacks[34](nil, {SubType = 1, InitSeed = 33})
assert(Random() == 777 and #log == 20)
local starts, rolls, previews, fail = {}, 0, 0, false
Isaac.GetCallbacks = function(id) assert(id == 15); return starts end
local function probe() rolls = rolls + 1; return true end
IsCollectibleInItemPool = probe
local crown = {Name = "Slower Glitched Crown", OnGlowingHourglassUse = probe, OnCollectibleInit = probe}
function crown:OnGameStart(continued)
    assert(self == crown and continued == false)
    for id = 1, 721 do IsCollectibleInItemPool(id) end
    if fail then error("test error") end
end
local function sample(mod, key)
    previews = previews + 1
    mod.COLLECTIBLE_LIST[key] = {}
end
JustGambling = {Name = "Just Gambling", COLLECTIBLE_LIST = {FALLBACK = {}},
    InitCollectibleList = sample, AddPoolItemToList = sample}
function JustGambling:PostGameStart()
    self:AddPoolItemToList("A", 1)
    self.COLLECTIBLE_LIST.A[1] = 42
    self:AddPoolItemToList("A", 2, true)
end
starts[1] = {Mod = crown, Function = crown.OnGameStart}
starts[2] = {Mod = JustGambling, Function = JustGambling.PostGameStart}
dofile("transport/challenge45_guard.lua")
local function start(expectedRolls, expectedPreviews)
    rolls, previews = 0, 0
    callbacks[15]()
    for _, cb in ipairs(starts) do
        local ok = pcall(cb.Function, cb.Mod, false)
        assert(ok == (cb.Mod ~= crown or not fail))
    end
    assert(rolls == expectedRolls and previews == expectedPreviews)
    assert(starts[1].Function == crown.OnGameStart and starts[2].Function == JustGambling.PostGameStart)
    assert(IsCollectibleInItemPool == probe and JustGambling.AddPoolItemToList == sample)
    if previews == 0 then assert(JustGambling.COLLECTIBLE_LIST.A[1] == 42) end
end
start(721, 2)
role = 1
start(0, 0)
role, fail = 2, true
start(0, 0)
REPENTOGON, fail = true, false
start(0, 2)
challenge = 21
start(721, 2)
challenge, frame, role, REPENTOGON = 45, 0, 0, nil
start(0, 0)
frame = nil
start(721, 2)
print("Challenge 45 diagnostics, item preservation and shared random streams passed.")
