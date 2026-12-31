local data = { visible = false, commands = 0, callbacks = {}, widgets = {}, seed = 123, room = 222 }
Fixture = data
REPENTOGON = { Version = "1.1.3a" }
ModCallbacks = {
    MC_POST_MODS_LOADED = 1210, MC_POST_NEW_ROOM = 18, MC_PRE_GAME_EXIT = 20,
    MC_POST_RENDER = 2, MC_PRE_RENDER = 1135, MC_GET_SHADER_PARAMS = 99,
    MC_HUD_UPDATE = 1020, MC_PRE_SFX_PLAY = 1030, MC_PRE_MINIMAP_RENDER = 1479,
    MC_POST_UPDATE = 1, MC_POST_GAME_STARTED = 15, MC_USE_CARD = 5, MC_EXECUTE_CMD = 22,
}
local function dispatch(id, param, ...)
    local callback = data.callbacks[id]
    if callback then return callback(nil, ...) end
end
_RunCallback = dispatch
_RunCallbackWithTwoParams = dispatch
_RunPreRenderCallback = dispatch
Isaac = {
    AddPriorityCallback = function(_, id, _, fn)
        local prior = data.callbacks[id]
        data.callbacks[id] = prior and function(...)
            prior(...)
            return fn(...)
        end or fn
    end,
    RunCallbackOverIterator = dispatch,
    IsInGame = function() return true end,
    ExecuteCommand = function(cmd) data.commands = data.commands + 1; return cmd end,
    OpenConsole = function() data.visible = true end,
    GetPlayer = function() return data.player end,
    FindByType = function() return {data.slot} end
}
ImGuiCallback = { Clicked = 0, Render = 10 }
ImGui = {
    Show = Isaac.OpenConsole,
    AddButton = function(_, name, _, fn) data.widgets[name] = fn end,
    AddRadioButtons = function(_, name, fn) data.widgets[name] = fn end,
    AddCallback = function(name, _, fn) data.widgets[name] = fn end
}
PST = { Name = "PST", treeScreen = {}, openTreeMenu = function(self) self.treeScreen.open = true end }
function PST:onDamage() local t = os.clock(); return t end
function PST:onDeath() local t = os.clock(); return t end
function PST:frameUpdate() local t = os.clock(); return t end
StageAPI, Epiphany = {}, {}
JustGambling = {
    Name = "Just Gambling", coins = 100, prizes = 0,
    DRAW_ERROR = {LIMITED_DRAW = -1},
    TryDraw = function(self, pool)
        if pool == "empty" then return -1 end
        self.coins = self.coins - 1
        self:OpenAnimation()
        return {{ID = 1}}
    end,
    OpenPoolUI = function(self) self.open = true end,
    OpenAnimation = function(self) self.animation = true end,
    TrySpawnPrizes = function(self) self.prizes = self.prizes + 1 end,
    OpenEntryIcon = function(self) self.open = false end,
}
Input = { IsActionPressed = function() return data.input end }
ButtonAction = { ACTION_UP = 1, ACTION_DOWN = 2, ACTION_LEFT = 3, ACTION_RIGHT = 4 }
local room = {GetSpawnSeed = function() return data.room end, IsClear = function() return true end}
local game = { GetRoom = function() return room end, GetNumPlayers = function() return 1 end,
    TimeCounter = 0, BlueWombParTime = 54000, BossRushParTime = 36000 }
DebugFlag = { INFINITE_HP = 4, HIGH_DAMAGE = 8, INFINITE_ITEM_CHARGES = 128, HIGH_LUCK = 256, QUICK_KILL = 512 }
local gameMeta = {AddDebugFlags = function(self, value) self.enabled = value end}
gameMeta.__index = gameMeta
setmetatable(game, gameMeta)
function Game() return game end
function Random() return 77 end
function RandomVector() return 78 end
function RandomFloat() return 79 end
Vector = setmetatable({ FromAngle = function(v) return v end },
    {__call = function(_, x, y) return {X = x, Y = y} end})
local meta = {}
meta.__index = function(_, name) return meta[name] end
function meta:GetSeed() return self.seed end
function meta:GetShiftIdx() return self.shift end
function meta:SetSeed(seed, shift) self.seed, self.shift = seed, shift or 35 end
function meta:Next()
    self.seed = ((self.seed * 48271 + self.shift) % 2147483646) + 1
    return self.seed
end
function meta:Previous() self.seed = self.seed - 1; return self.seed end
function meta:RandomFloat() return self:Next() / 2147483648 end
function meta:RandomInt(n, m) return m and n + self:Next() % (m-n+1) or self:Next() % n end
function meta:RandomVector() return self:RandomFloat() * 360 end
function meta:PhantomNext() return ((self.seed * 48271 + self.shift) % 2147483646) + 1 end
RNG = setmetatable({}, {__class = meta, __call = function(_, seed, shift)
    return setmetatable({seed = seed or 1, shift = shift or 35}, meta)
end})
function RegisterMod(name)
    return {Name = name, AddCallback = function(self, id, fn)
        local before = data.callbacks[id]
        data.callbacks[id] = function(_, ...)
            if before then before(nil, ...) end
            return fn(self, ...)
        end
    end}
end
function include() end
local function update(self) self.updates = self.updates + 1 end
data.slot = { Variant = 1, Size = 10, InitSeed = 4567, Position = {X = 10, Y = 0}, Update = update }
data.player = { Size = 10, InitSeed = 1234, MoveSpeed = 1, Update = update, ControllerIndex = 0,
    GetMovementInput = function() return {X = 0, Y = 0} end,
    Position = {X = 0, Y = 0, Distance = function() return 10 end} }
