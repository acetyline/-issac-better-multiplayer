-- Keep the local HUD order separate from CuerLib's shared list of players.
do
    local _, _, localController = ...
    local guard = { Name = "Better Multiplayer Reverie" }
    local session = BetterMultiplayerRng.InSession
    local inRender = BetterMultiplayerRng.IsInRender
    local installed, previewSeed, source, preview

    local function localIndex()
        local game = Game()
        local slot = localController and localController()
        for i = 0, game:GetNumPlayers() - 1 do
            local p = game:GetPlayer(i)
            if p and p.Variant == 0 and not p.Parent then
                if slot and (p.ControllerIndex & 0xffffffff) == slot then return i end
                if REPENTOGON and p:IsLocalPlayer() then return i end
            end
        end
        return -1
    end

    local function playerOrder(player)
        local game, index = Game(), localIndex()
        local main = player:GetMainTwin().Index
        local first = index >= 0 and game:GetPlayer(index):GetMainTwin().Index
        if first == main then return 0 end
        local order = first and 1 or 0
        for i = 0, game:GetNumPlayers() - 1 do
            local p = game:GetPlayer(i)
            if p and p.Variant == 0 and not p.Parent and p:GetMainTwin().Index == p.Index and p.Index ~= first then
                if p.Index == main then return order end
                order = order + 1
            end
        end
        return -1
    end

    -- The original HUD calls the save-data constructors while drawing death marks.
    local function bindHourai(players)
        if type(players) ~= "table" or type(inRender) ~= "function" then return end
        local a, b = players.Hourai, players.HouraiB
        if type(a) == "table" and a.DataName == "HOURAI" and type(a.GetPlayerField) == "function"
            and type(a.GetPlayerData) == "function" then
            local get = a.GetPlayerData
            a.GetPlayerData = function(self, player, create)
                if not create and inRender() and session() then return self:GetPlayerField(player) or {} end
                return get(self, player, create)
            end
        end
        if type(b) == "table" and b.DataName == "HOURAI_B" and type(b.GetGlobalField) == "function"
            and type(b.GetHouraiData) == "function" and type(b.GetThisRunDeathReasons) == "function" then
            local get = b.GetHouraiData
            b.GetHouraiData = function(self, create)
                if not inRender() or not session() then return get(self, create) end
                local data = self:GetGlobalField()
                if not create then return data end
                local current = Game():GetSeeds():GetStartSeed()
                if previewSeed ~= current or source ~= data then
                    previewSeed, source, preview = current, data, setmetatable({}, {__index = data})
                end
                return preview
            end
        end
    end

    local function bind()
        local lib, mod = rawget(_G, "CuerLib"), rawget(_G, "Reverie")
        if type(lib) ~= "table" or lib.Name ~= "CuerLib" or type(mod) ~= "table" or mod.Name ~= "Reverie" then return end
        local net = lib.NetCoop
        if type(net) ~= "table" or net.IsNetCoop == installed or type(net.IsNetCoop) ~= "function"
            or type(net.GetLocalPlayerIndex) ~= "function" or type(net.GetPlayerOrder) ~= "function"
            or type(net.ArePlayersChecked) ~= "function" or type(net.PostUpdate) ~= "function" then return end
        local online, checked = net.IsNetCoop, net.ArePlayersChecked
        local index, order = net.GetLocalPlayerIndex, net.GetPlayerOrder
        installed = function() return session() or online() end
        net.IsNetCoop = installed
        -- CuerLib's input matching rewrites PlayerInfos using a zero-based slot.
        net.ArePlayersChecked = function() return session() or checked() end
        net.GetLocalPlayerIndex = function()
            if session() then return localIndex() end
            return index()
        end
        net.GetPlayerOrder = function(player)
            if session() then return playerOrder(player) end
            return order(player)
        end
        bindHourai(mod.Players)
        if Isaac.DebugString then Isaac.DebugString("[BM Reverie] Native player slots and co-op resume ready") end
    end

    -- The first room can load before MC_POST_GAME_STARTED clears single-player data.
    local pending = true
    local function init()
        bind()
        if not pending or not installed or not session() then return end
        local mod = rawget(_G, "Reverie")
        local hourai = mod and mod.Hourai
        if type(hourai) == "table" and type(hourai.IsPlayerCorrupted) == "function" and type(hourai.LoadHouraiData) == "function" then
            hourai.CorruptedPlayer, hourai.CorruptedPlayerB = -2, -2
            hourai.CorruptPlayerLoaded = false
            pending = false
        end
    end
    if ModCallbacks.MC_POST_PLAYER_INIT then
        Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_PLAYER_INIT, -1000000, init)
    end
    if ModCallbacks.MC_POST_NEW_ROOM then
        Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_NEW_ROOM, -1000000, function()
            if pending then init() end
            if not installed or not session() or not Isaac.DebugString then return end
            local game = Game()
            local room = game:GetRoom()
            if not room or room:GetType() ~= RoomType.ROOM_BOSS then return end
            local mod, lib = rawget(_G, "Reverie"), rawget(_G, "CuerLib")
            if not mod or not lib or not mod.IsLunatic or not mod.IsBossEnabled then return end
            local enabled = {}
            for i, name in ipairs(mod.BossBlacklist and mod.BossBlacklist.BossList or {}) do
                enabled[i] = mod.IsBossEnabled(name) and "1" or "0"
            end
            Isaac.DebugString("[BM Reverie] boss room=" .. room:GetSpawnSeed() .. " frame=" .. game:GetFrameCount()
                .. " lunatic=" .. tostring(mod.IsLunatic()) .. " bosses=" .. table.concat(enabled)
                .. " forced=" .. tostring(lib.Bosses and lib.Bosses.ForceCustomBoss))
        end)
    end
    Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_GAME_STARTED, -1000000, function()
        init()
        pending = false
    end)
    if ModCallbacks.MC_PRE_GAME_EXIT then
        Isaac.AddPriorityCallback(guard, ModCallbacks.MC_PRE_GAME_EXIT, -1000000, function()
            pending = true
            previewSeed, source, preview = nil, nil, nil
        end)
    end
end
