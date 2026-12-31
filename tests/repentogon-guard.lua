if not Fixture then
    dofile("tests/repentogon-fixture.lua")
    function SetRoom(id) Fixture.id = id end
    function SetFrame(frame, render, seed)
        Fixture.frame, Fixture.render, Fixture.seed = frame, render, seed
    end
    local function context()
        if Fixture.id then return Fixture.id, Fixture.render, Fixture.seed, Fixture.frame end
    end
    assert(loadfile("transport/repentogon_guard.lua"))(context, debug.getinfo)
end

local f, cb = Fixture, ModCallbacks
assert(REPENTOGON.BetterMultiplayerGuard and BetterMultiplayerRng.ClientBuild == 602 and BetterMultiplayerRng.ClientVersion == "0.6.2")
assert(not BetterMultiplayerRng.Online() and not BetterMultiplayerRng.IsInRender())
assert(Random() == 77 and RandomVector() == 78 and RandomFloat() == 79)
local pressed = 0
local function click() pressed = pressed + 1 end
ImGui.AddButton("debug", "teleport", "test", click)
ImGui.AddCallback("spawn", ImGuiCallback.Clicked, click)
ImGui.AddRadioButtons("debug", "select", click, {})
ImGui.AddCallback("render", ImGuiCallback.Render, function()
    assert(BetterMultiplayerRng.IsInRender())
    f.rng:Next()
end)
local layouts = 0
PlanetariumChance = {
    Name = "Planetarium Chance",
    updatePlanetariumChance = function() end,
    updatePosition = function() layouts = layouts + 1 end,
}
_RunCallback(cb.MC_POST_MODS_LOADED)
local guardedLayout = PlanetariumChance.updatePosition
_RunCallback(cb.MC_POST_MODS_LOADED)
assert(PlanetariumChance.updatePosition == guardedLayout)
f.callbacks[cb.MC_EXECUTE_CMD] = function() return "command" end
local cached = math.random
local function otherCalls()
    for _ = 1, 8 do math.random(1, 12) end
end
local function roll()
    return table.concat({cached(), Random(), RandomFloat(), RandomVector(), math.random(-10, 10),
        math.random(0), math.random(1, 2^40), math.random(math.mininteger, math.maxinteger),
        StageAPI.Random and StageAPI.Random(0, 1000) or 0,
        StageAPI.RandomFloat and StageAPI.RandomFloat() or 0,
        Epiphany.Random and Epiphany:Random() or 0,
        Epiphany.RandomFloatRange and Epiphany:RandomFloatRange(100) or 0,
        StageAPI.RandomRNG:RandomInt(100000), f.rng:RandomFloat()}, "/")
end
local function display()
    assert(BetterMultiplayerRng.IsInRender())
    local a = f.rng:PhantomNext()
    assert(f.rng:Next() == a)
    f.rng:SetSeed(999, 14)
    assert(f.rng:GetSeed() == 999 and f.rng:GetShiftIdx() == 14)
    f.rng:Previous()
    f.rng:RandomInt(-7, 7)
    f.rng:RandomVector()
    StageAPI.RandomRNG:Next()
    otherCalls()
    roll()
    return "a", nil, "c"
end
for _, id in ipairs({cb.MC_POST_RENDER, cb.MC_PRE_MINIMAP_RENDER, cb.MC_GET_SHADER_PARAMS,
    cb.MC_HUD_UPDATE, cb.MC_PRE_SFX_PLAY}) do f.callbacks[id] = display end
local function peer(id, noise, seed)
    SetRoom(nil)
    math.randomseed(822 + noise)
    StageAPI.RandomRNG = RNG(17 + noise, 0)
    Epiphany.GENERIC_RNG = RNG(seed, 35)
    f.rng = RNG(203, 17)
    SetRoom(id)
    SetFrame(0, 0, seed)
    assert(BetterMultiplayerRng.Online() and BetterMultiplayerRng.InSession())
    local beforeLayout = layouts
    PlanetariumChance:updatePosition()
    assert(layouts == beforeLayout)
    _RunCallback(cb.MC_POST_NEW_ROOM)
    local first = PST:onDamage()
    assert(first > 0 and PST:onDeath() == first)
    SetFrame(75, 0, seed)
    assert(math.abs(PST:frameUpdate() - first - 2.5) < 1e-10)
    Isaac.OpenConsole()
    Game():AddDebugFlags(0x38d)
    assert(Game().enabled == 1)
    ImGui.Show()
    PST:openTreeMenu()
    JustGambling:OpenPoolUI()
    assert(not JustGambling.open)
    local prizes = JustGambling.prizes
    local coins = JustGambling.coins
    SetFrame(75, 1, seed)
    assert(JustGambling:TryDraw("local") == -1 and JustGambling.coins == coins)
    SetFrame(75, 0, seed)
    assert(JustGambling:TryDraw("empty") == -1 and JustGambling.prizes == prizes)
    assert(JustGambling:TryDraw("FLIP")[1].ID == 1 and JustGambling.coins == coins - 1)
    assert(not JustGambling.animation and JustGambling.prizes == prizes + 1)
    assert(not _RunCallback(cb.MC_EXECUTE_CMD))
    assert(not PST.preUpdate or not PST:preUpdate())
    for _, k in ipairs({"teleport", "spawn", "select"}) do f.widgets[k]() end
    assert(pressed == 0 and not f.visible and not PST.treeScreen.open)
    local total = f.commands
    for _, cmd in ipairs({"luareset", "macro abc", "g c1", "help\nrestart", "reloadshaders ", "seed 123", "rewind"}) do
        assert(Isaac.ExecuteCommand(cmd) == "")
    end
    assert(f.commands == total and Isaac.ExecuteCommand("help") == "help")
    assert(Isaac.ExecuteCommand("reloadshaders") == "reloadshaders")
    local rows = {}
    if tmmc then
        f.slot.updates, f.player.updates = 0, 0
        f.slot.Position.X, f.slot.Position.Y = 0, -4
        f.input = noise > 0
        assert(Input.IsActionPressed(ButtonAction.ACTION_UP, 0) == f.input)
        tmmc:new_room()
    end
    for i = 1, 120 do
        SetFrame(i, 0, seed)
        local original = f.rng:GetSeed()
        rows[#rows+1] = roll()
        assert(f.rng:GetSeed() ~= original)
        local before = f.rng:GetSeed()
        for _ = 1, noise do
            local a, b, c = _RunCallback(cb.MC_POST_RENDER)
            assert(a == "a" and b == nil and c == "c")
            _RunCallbackWithTwoParams(cb.MC_PRE_MINIMAP_RENDER)
            Isaac.RunCallbackOverIterator(cb.MC_HUD_UPDATE)
            Isaac.RunPreRenderCallback(cb.MC_GET_SHADER_PARAMS)
            Isaac.RunCallbackWithParam(cb.MC_PRE_SFX_PLAY)
            f.widgets.render()
            SetFrame(i, i, seed)
            display()
            SetFrame(i, 0, seed)
            otherCalls()
            math.randomseed(id * 1000 + i)
        end
        assert(f.rng:GetSeed() == before and f.rng:GetShiftIdx() == 17)
        rows[#rows+1] = roll()
        assert(rows[#rows] ~= rows[#rows-1])
        if tmmc then
            tmmc:step()
            assert(f.player.Position.Y == 0)
            rows[#rows+1] = tostring(f.slot.updates)
            assert(f.player.updates == f.slot.updates)
        end
    end
    f.callbacks[cb.MC_PRE_RENDER] = function() error("fixture") end
    assert(not pcall(_RunCallback, cb.MC_PRE_RENDER))
    assert(not BetterMultiplayerRng.IsInRender())
    assert(not pcall(math.random, 2, 1))
    _RunCallback(cb.MC_PRE_GAME_EXIT)
    SetRoom(nil)
    PlanetariumChance:updatePosition()
    assert(layouts == beforeLayout + 1 and not BetterMultiplayerRng.InSession())
    assert(StageAPI.RandomRNG:GetSeed() == 17 + noise)
    if tmmc then assert(f.slot.updates > 0) end
    return table.concat(rows, ",")
end
local host = peer(1, 0, 12345)
assert(host == peer(2, 2, 12345))
assert(host == peer(3, 1, 12345))
assert(host ~= peer(4, 0, 12346))
f.room = f.room + 1
assert(host ~= peer(5, 0, 12345))
assert(not BetterMultiplayerRng.Online() and Random() == 77)
Game():AddDebugFlags(0x38d)
assert(Game().enabled == 0x38d)
PST:openTreeMenu()
JustGambling:OpenPoolUI()
JustGambling:OpenAnimation()
assert(JustGambling.open and JustGambling.animation)
assert(not PST.preUpdate or PST:preUpdate())
ImGui.Show()
f.widgets.teleport()
assert(pressed == 1 and f.visible and PST.treeScreen.open)
assert(Isaac.ExecuteCommand("luareset") == "luareset")
assert(_RunCallback(cb.MC_EXECUTE_CMD) == "command")
print("REPENTOGON RNG, render scopes, ImGui, console, skill tree, rejoin and solo passed.")
