local context, getinfo = ...
assert(REPENTOGON and REPENTOGON.Version == "1.1.3a" and type(getinfo) == "function",
    "REPENTOGON Lua initialization order")
assert(type(_RunCallback) == "function" and type(_RunCallbackWithTwoParams) == "function")
if REPENTOGON.BetterMultiplayerGuard then return end

local random, randomseed = math.random, math.randomseed
local isaacRandom, isaacVector, isaacFloat = Random, RandomVector, RandomFloat
local newRng = RNG
local rngMeta = assert(getmetatable(newRng).__class)
local lookup = assert(rngMeta.__index)
local probe = newRng()
local getSeed, getShift = probe.GetSeed, probe.GetShiftIdx
assert(type(lookup) == "function" and getSeed and getShift)

-- The native render scope also covers engine callbacks nested inside drawing.
local ui, uiSerial = 0, 0
local localEvents = {}
for name, id in pairs(ModCallbacks) do
    if type(name) == "string" and (name:find("RENDER", 1, true) or name:find("HUD", 1, true)
        or name:find("MUSIC", 1, true) or name:find("SFX", 1, true) or name == "MC_GET_SHADER_PARAMS"
        or name == "MC_CONSOLE_AUTOCOMPLETE" or name == "MC_MENU_INPUT_ACTION") then
        localEvents[id] = true
    end
end

local function localCall(fn, ...)
    if ui ~= 0 then return fn(...) end
    uiSerial = uiSerial - 1
    ui = uiSerial
    local result = table.pack(pcall(fn, ...))
    ui = 0
    if not result[1] then error(result[2], 0) end
    return table.unpack(result, 2, result.n)
end

local function dispatch(fn)
    return function(id, ...)
        if id == ModCallbacks.MC_EXECUTE_CMD and context() then return end
        if localEvents[id] and ui == 0 then
            local session, render = context()
            if session and render == 0 then return localCall(fn, id, ...) end
        end
        return fn(id, ...)
    end
end

local mask = 0xffffffff
local function mix(a, b)
    local x = (a ~ b) & mask
    x = ((x ~ (x >> 16)) * 0x7feb352d) & mask
    x = ((x ~ (x >> 15)) * 0x846ca68b) & mask
    return x ~ (x >> 16)
end

local session, start, tick, room, base, counts
local copySession, copyFrame, copies
local stageSession, stageSeed, stageStream
local function reset()
    session, room, counts = nil, 0, nil
    stageSession, stageStream = nil, nil
    copySession, copyFrame, copies = nil, nil, nil
end
reset()

-- Only the draw count at this call site advances. File paths stay local.
local function draw()
    local id, render, seed, frame = context()
    if not id then return end
    if render ~= 0 or ui ~= 0 then return random(0, mask) end
    if session ~= id or start ~= seed or tick ~= frame or not counts then
        if session ~= id or start ~= seed then room = 0 end
        session, start, tick, counts = id, seed, frame, {}
        base = mix(mix(mix(seed, 0x9e3779b9), room), frame)
    end
    local info = getinfo(3, "Sl")
    local src, line = info and info.source or "", info and info.currentline or 0
    local lines = counts[src]
    if not lines then lines = {}; counts[src] = lines end
    local step = (lines[line] or 0) + 1
    lines[line] = step
    return mix(mix(mix(base, line), info and info.linedefined or 0), step)
end

local function wide(word)
    return (word << 32) | mix(word, 0x5a3779b9)
end

math.random = function(...)
    local word = draw()
    if not word then return random(...) end
    local argc, a, b = select("#", ...), ...
    if argc == 0 then return word / 4294967296 end
    local low = argc == 1 and 1 or math.tointeger(a)
    local high = math.tointeger(argc == 1 and a or b)
    if argc == 1 and high == 0 then return wide(word) end
    if argc > 2 or not low or not high or high < low then return random(...) end
    local span = high - low + 1
    if span > 0 and span <= 0x100000000 then return low + word % span end
    local value = wide(word)
    if span > 0 then return low + (value & math.maxinteger) % span end
    while value < low or value > high do
        word = (word + 0x9e3779b9) & mask
        value = wide(word)
    end
    return value
end

math.randomseed = function(...)
    local id, render, seed, frame = context()
    if not id or render ~= 0 or ui ~= 0 then return randomseed(...) end
    return seed, frame
end

Random = function()
    local word = draw()
    if not word then return isaacRandom() end
    return math.max(1, word & 0x7fffffff)
end
RandomFloat = function()
    local word = draw()
    if not word then return isaacFloat() end
    return word / 2147483648 - 1
end
RandomVector = function()
    local word = draw()
    if not word then return isaacVector() end
    return Vector.FromAngle(word * (360 / 4294967296))
end

-- StageAPI seeds its shared generator when the mod loads, before joining a room.
-- A display copy keeps multiple draws and SetSeed coherent for one render pass.
local function target(rng, readOnly)
    local id, render, seed = context()
    if not id then return rng end
    local stage = rawget(_G, "StageAPI")
    if type(stage) == "table" and rawequal(rng, rawget(stage, "RandomRNG")) then
        if stageSession ~= id or stageSeed ~= seed then
            stageSession, stageSeed = id, seed
            stageStream = newRng(math.max(1, mix(seed, 0x53544147)), getShift(rng) or 0)
        end
        rng = stageStream
    end
    if render == 0 then render = ui end
    if render == 0 then return rng end
    if copySession ~= id or copyFrame ~= render then
        copySession, copyFrame, copies = id, render, {}
    end
    local copy = copies[rng]
    if not copy and readOnly then return rng end
    if not copy then
        copy = newRng(math.max(1, getSeed(rng) & mask), getShift(rng) or 35)
        copies[rng] = copy
    end
    return copy
end

local methods = {}
for _, name in ipairs({"Next", "Previous", "RandomInt", "RandomFloat", "RandomVector",
    "SetSeed", "GetSeed", "GetShiftIdx", "PhantomNext", "PhantomPrevious", "PhantomInt",
    "PhantomFloat", "PhantomVector"}) do
    local method = probe[name]
    if method then
        local readOnly = name:sub(1, 3) == "Get" or name:sub(1, 7) == "Phantom"
        methods[name] = function(self, ...) return method(target(self, readOnly), ...) end
    end
end
rawset(rngMeta, "__index", function(self, key)
    return methods[key] or lookup(self, key)
end)

_RunCallback = dispatch(_RunCallback)
_RunCallbackWithTwoParams = dispatch(_RunCallbackWithTwoParams)
rawset(Isaac, "RunCallbackWithParam", _RunCallback)
rawset(Isaac, "RunCallbackWithTwoParams", _RunCallbackWithTwoParams)
rawset(Isaac, "RunCallbackOverIterator", dispatch(Isaac.RunCallbackOverIterator))
_RunPreRenderCallback = dispatch(_RunPreRenderCallback)
rawset(Isaac, "RunPreRenderCallback", _RunPreRenderCallback)

local function offline(fn)
    return function(...)
        if not context() then return fn(...) end
    end
end
local execute = Isaac.ExecuteCommand
rawset(Isaac, "ExecuteCommand", function(cmd, ...)
    if context() and cmd ~= "help" and cmd ~= "reloadshaders" then return "" end
    return execute(cmd, ...)
end)
rawset(Isaac, "OpenConsole", offline(Isaac.OpenConsole))
ImGui.Show = offline(ImGui.Show)

-- Pinned ImGui windows can invoke Lua directly even with the console hidden.
local function registerWidget(fn, slot, events)
    return function(...)
        local cb = select(slot, ...)
        if type(cb) ~= "function" then return fn(...) end
        local args = table.pack(...)
        if events and args[2] == ImGuiCallback.Render then
            args[slot] = function(...)
                if context() then return localCall(cb, ...) end
                return cb(...)
            end
        else
            args[slot] = offline(cb)
        end
        return fn(table.unpack(args, 1, args.n))
    end
end
for _, name in ipairs({"AddCallback", "AddRadioButtons", "AddButton", "AddInputInteger",
    "AddInputFloat", "AddDragInteger", "AddDragFloat", "AddSliderInteger", "AddSliderFloat",
    "AddInputColor", "AddCheckbox", "AddCombobox", "AddInputText", "AddInputTextMultiline",
    "AddInputController", "AddInputKeyboard"}) do
    if ImGui[name] then
        local third = name == "AddCallback" or name == "AddRadioButtons"
        ImGui[name] = registerWidget(ImGui[name], third and 3 or 4, name == "AddCallback")
    end
end

local guard = {Name = "Better Multiplayer"}
local treeGuard, poolGuard, debugGuard, planetariumGuard
local function guardMenus()
    -- REPENTOGON draws the stat itself. The legacy layout still probes a slot during init.
    local hud = rawget(_G, "PlanetariumChance")
    if type(hud) == "table" and hud.Name == "Planetarium Chance" and
        type(hud.updatePlanetariumChance) == "function" and type(hud.updatePosition) == "function"
        and hud.updatePosition ~= planetariumGuard then
        planetariumGuard = offline(hud.updatePosition)
        hud.updatePosition = planetariumGuard
    end
    local mt = getmetatable(Game())
    local addFlags = type(mt) == "table" and rawget(mt, "AddDebugFlags")
    if type(addFlags) == "function" and addFlags ~= debugGuard then
        local flags = DebugFlag.INFINITE_HP | DebugFlag.HIGH_DAMAGE | DebugFlag.INFINITE_ITEM_CHARGES |
            DebugFlag.HIGH_LUCK | DebugFlag.QUICK_KILL
        debugGuard = function(self, value)
            if context() then value = value & ~flags end
            return addFlags(self, value)
        end
        rawset(mt, "AddDebugFlags", debugGuard)
    end
    local pst = rawget(_G, "PST")
    if type(pst) == "table" and pst.Name == "PST" and pst.treeScreen and
        type(pst.openTreeMenu) == "function" and pst.openTreeMenu ~= treeGuard then
        treeGuard = offline(pst.openTreeMenu)
        pst.openTreeMenu = treeGuard
    end
    -- Just Gambling opens the pool and pays for draws in MC_POST_RENDER.
    -- Flip triggers its draw from MC_USE_ITEM and can settle on that same tick.
    local gambling = rawget(_G, "JustGambling")
    if type(gambling) == "table" and gambling.Name == "Just Gambling" and
        type(gambling.OpenPoolUI) == "function" and gambling.OpenPoolUI ~= poolGuard and
        type(gambling.TryDraw) == "function" and type(gambling.OpenAnimation) == "function" and
        type(gambling.TrySpawnPrizes) == "function" and
        type(gambling.OpenEntryIcon) == "function" then
        poolGuard = offline(gambling.OpenPoolUI)
        gambling.OpenPoolUI = poolGuard
        gambling.OpenAnimation = offline(gambling.OpenAnimation)
        local tryDraw = gambling.TryDraw
        gambling.TryDraw = function(self, ...)
            local id, render = context()
            if not id then return tryDraw(self, ...) end
            if render ~= 0 or ui ~= 0 then return self.DRAW_ERROR.LIMITED_DRAW end
            local result = tryDraw(self, ...)
            if type(result) == "table" then
                self:TrySpawnPrizes(result)
                self:OpenEntryIcon()
            end
            return result
        end
    end
end
-- Passive Skill Trees measures Samson's damage and speed duration in seconds.
local clock = os.clock
os.clock = function()
    local id, _, _, frame = context()
    local pst = rawget(_G, "PST")
    if id and type(pst) == "table" and pst.Name == "PST" then
        local caller = getinfo(2, "f")
        if caller and (caller.func == pst.onDamage or caller.func == pst.onDeath or caller.func == pst.frameUpdate) then
            return (frame + 1) / 30
        end
    end
    return clock()
end

-- Time Machine uses directional input to change a player's position near a slot.
local pressed = Input.IsActionPressed
rawset(Input, "IsActionPressed", function(action, controller)
    local mod = rawget(_G, "tmmc")
    if type(mod) == "table" and mod.Name == "timemachine" and context() then
        local caller = getinfo(2, "f")
        if caller and caller.func == mod.step then
            for i = 0, Game():GetNumPlayers() - 1 do
                local player = Isaac.GetPlayer(i)
                if player and player.ControllerIndex == controller then
                    local move = player:GetMovementInput()
                    if action == ButtonAction.ACTION_UP then return move.Y < -0.5 end
                    if action == ButtonAction.ACTION_DOWN then return move.Y > 0.5 end
                    if action == ButtonAction.ACTION_LEFT then return move.X < -0.5 end
                    if action == ButtonAction.ACTION_RIGHT then return move.X > 0.5 end
                    break
                end
            end
        end
    end
    return pressed(action, controller)
end)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_MODS_LOADED, -1000000, guardMenus)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_NEW_ROOM, -1000000, function()
    local id, _, seed = context()
    if id then
        local current = Game():GetRoom()
        session, start, room, counts = id, seed, current and current:GetSpawnSeed() or 0, nil
    end
end)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_PRE_GAME_EXIT, -1000000, reset)
BetterMultiplayerRng = {
    ClientBuild = 602, ClientVersion = "0.6.2",
    Online = function() return context() ~= nil end,
    InSession = function() return context() ~= nil end,
    IsInRender = function() return ui ~= 0 or (select(2, context()) or 0) ~= 0 end,
}
REPENTOGON.BetterMultiplayerGuard = true
