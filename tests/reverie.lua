local callbacks, online, slot, frame = {}, true, 0, 0
ModCallbacks = {MC_POST_PLAYER_INIT = 9, MC_POST_GAME_STARTED = 15, MC_PRE_GAME_EXIT = 20, MC_POST_NEW_ROOM = 18}
Isaac = {AddPriorityCallback = function(_, event, priority, fn)
    assert(priority < -100)
    callbacks[event] = fn
end}
local rendering, seed = false, 114
BetterMultiplayerRng = {InSession = function() return online end, IsInRender = function() return rendering end}
local players = {}
local function player(index, controller, twin)
    return {Index = index, ControllerIndex = controller, Variant = 0,
        GetMainTwin = function(self) return twin or self end,
        IsLocalPlayer = function(self) return self.ControllerIndex == slot end}
end
players[1] = player(14, 0)
players[2] = player(18, 32)
players[3] = player(19, 32, players[2])
players[4] = player(31, -2)
local game = {
    GetPlayer = function(_, i) return players[i + 1] end,
    GetNumPlayers = function() return #players end,
    GetSeeds = function() return {GetStartSeed = function() return seed end} end,
    GetFrameCount = function() return frame end
}
Game = function() return game end
local function noop() end
local net = {
    IsNetCoop = function() return false end,
    ArePlayersChecked = function() return false end,
    GetLocalPlayerIndex = function() return -1 end,
    GetPlayerOrder = function() return 99 end,
    PostUpdate = noop
}
local hourai = {CorruptedPlayer = 4, CorruptedPlayerB = 12,
    LoadHouraiData = noop, IsPlayerCorrupted = noop, CorruptPlayerLoaded = true}
CuerLib = {Name = "CuerLib", NetCoop = net}
assert(loadfile("transport/reverie_guard.lua"))(nil, nil, function()
    if not REPENTOGON and slot then return slot & 0xffffffff end
end)
callbacks[9]()
assert(not net.IsNetCoop())
local playerData, runData, rolls = nil, nil, 0
local a = {DataName = "HOURAI", GetPlayerField = function() return playerData end,
    GetPlayerData = function() playerData = playerData or {} return playerData end}
local b = {DataName = "HOURAI_B", GetGlobalField = function() return runData end,
    GetHouraiData = function(_, create)
        if create then runData = runData or {} end
        return runData
    end}
function b:GetThisRunDeathReasons()
    local data = self:GetHouraiData(true)
    if not data.DeathReasonsThisRun then
        rolls = rolls + 1
        data.DeathReasonsThisRun = seed
    end
    return data.DeathReasonsThisRun
end
Reverie = {Name = "Reverie", Hourai = hourai, Players = {Hourai = a, HouraiB = b}}
callbacks[9]()
local bound = net.IsNetCoop
callbacks[15](nil, true)
assert(net.IsNetCoop == bound and net.IsNetCoop() and net.ArePlayersChecked())
assert(hourai.CorruptedPlayer == -2 and hourai.CorruptedPlayerB == -2 and not hourai.CorruptPlayerLoaded)
RoomType = {ROOM_BOSS = 5}
local trace, roomType = nil, 1
Isaac.DebugString = function(line) trace = line end
game.GetRoom = function()
    return {GetType = function() return roomType end, GetSpawnSeed = function() return 791 end}
end
Reverie.BossBlacklist = {BossList = {"A", "B"}}
Reverie.IsBossEnabled = function(name) return name == "A" end
Reverie.IsLunatic = function() return false end
CuerLib.Bosses = {ForceCustomBoss = true}
callbacks[18]()
assert(trace == nil)
roomType = 5
callbacks[18]()
assert(trace:find("room=791 frame=0 lunatic=false bosses=10 forced=true", 1, true))
rendering = true
for _ = 1, 100 do
    assert(a:GetPlayerData(players[1], false).Revived == nil)
    assert(b:GetThisRunDeathReasons() == 114 and not b:GetHouraiData(false))
end
assert(not playerData and not runData and rolls == 1)
seed = 115
assert(b:GetThisRunDeathReasons() == 115 and rolls == 2)
runData, playerData = {DeathReasonMask = 7}, {Revived = 1}
assert(b:GetThisRunDeathReasons() == 115 and not runData.DeathReasonsThisRun)
assert(b:GetHouraiData(false).DeathReasonMask == 7 and a:GetPlayerData(players[1], false).Revived == 1)
rendering = false
assert(b:GetThisRunDeathReasons() == 115 and runData.DeathReasonsThisRun == 115)
assert(a:GetPlayerData(players[1], true) == playerData)
frame, hourai.CorruptedPlayer = 100, 5
callbacks[9]()
assert(hourai.CorruptedPlayer == 5)
callbacks[20]()
frame, hourai.CorruptedPlayerB = 5300, 9
callbacks[18]()
assert(hourai.CorruptedPlayer == -2 and hourai.CorruptedPlayerB == -2)
hourai.CorruptedPlayer = 5
callbacks[9]()
callbacks[15](nil, true)
assert(hourai.CorruptedPlayer == 5)
for _, rgon in ipairs({false, true}) do
    REPENTOGON = rgon
    for _, t in ipairs({{0,0,0,1,1,2}, {32,1,1,0,0,2}, {-2,3,1,2,2,0}}) do
        slot = t[1]
        assert(net.GetLocalPlayerIndex() == t[2])
        for i, p in ipairs(players) do assert(net.GetPlayerOrder(p) == t[i + 2]) end
    end
    slot = nil
    assert(net.GetLocalPlayerIndex() == -1 and net.ArePlayersChecked())
end
callbacks[20]()
online, frame = false, 0
callbacks[9]()
assert(not net.IsNetCoop() and not net.ArePlayersChecked() and net.GetPlayerOrder(players[1]) == 99)
rendering, playerData, runData = true, nil, nil
assert(a:GetPlayerData(players[1], false) == playerData and playerData)
assert(b:GetThisRunDeathReasons() == 115 and runData.DeathReasonsThisRun == 115)
assert(hourai.CorruptedPlayer == 5)
print("Reverie host, guest, signed slots, twins, reconnect, Hourai and solo passed.")
