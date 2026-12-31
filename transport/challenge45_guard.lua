-- DELETE THIS allocates a procedural item even for a preview roll.
do
    local started = ModCallbacks.MC_POST_GAME_STARTED
    local guard = { Name = "Better Multiplayer Challenge 45" }
    local function active()
        return BetterMultiplayerRng.InSession() and Isaac.GetChallenge() == 45
    end

    local function duringStart(callback, target, key, substitute)
        local start = callback.Function
        callback.Function = function(...)
            callback.Function = start
            if not active() then return start(...) end
            local original = target[key]
            target[key] = substitute
            local ok, result = pcall(start, ...)
            target[key] = original
            if not ok then error(result, 0) end
            return result
        end
    end

    -- TMTRAINER generates a new ID for every pool check. The crown keeps its quest items.
    local function proceduralPool() return false end
    local function initPrizeList(mod, key, _, append)
        if not append then mod.COLLECTIBLE_LIST[key] = {} end
    end

    Isaac.AddPriorityCallback(guard, started, -1000000, function()
        if not active() then return end
        for _, cb in ipairs(Isaac.GetCallbacks(started)) do
            local mod = cb.Mod
            if type(mod) == "table" and mod.Name == "Slower Glitched Crown" and
                cb.Function == mod.OnGameStart and type(mod.OnGlowingHourglassUse) == "function" and
                type(mod.OnCollectibleInit) == "function" and type(IsCollectibleInItemPool) == "function" then
                duringStart(cb, _G, "IsCollectibleInItemPool", proceduralPool)
            elseif not REPENTOGON and mod == JustGambling and type(mod) == "table" and
                mod.Name == "Just Gambling" and cb.Function == mod.PostGameStart and
                type(mod.AddPoolItemToList) == "function" and type(mod.InitCollectibleList) == "function" and
                type(mod.COLLECTIBLE_LIST) == "table" and type(mod.COLLECTIBLE_LIST.FALLBACK) == "table" then
                duringStart(cb, mod, "AddPoolItemToList", initPrizeList)
            end
        end
    end)
end
