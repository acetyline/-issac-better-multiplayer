local role, simulationFrame, sendConsole, takeConsole = ...
local guard = { Name = "Better Multiplayer DesyncGuard" }

local function is_online()
    return role() ~= 0
end

local function is_in_render()
    return BetterMultiplayerRng and BetterMultiplayerRng.IsInRender and BetterMultiplayerRng.IsInRender() or false
end

-- ---------------------------------------------------------------------------
-- 1. Local-only input & console command suppression in online simulation
-- ---------------------------------------------------------------------------
-- In Repentance+ online co-op, ACTION_MAP (Tab), pause/console/restart/mute/
-- fullscreen, raw keyboard buttons (Shift, etc.), and mouse buttons are NOT
-- transmitted over lockstep. Mods (Reverie, Reverie+, CuerLib, ZhenZhenRiShang,
-- etc.) querying them in simulation callbacks cause immediate desync.
-- Suppress them whenever online and outside render callbacks.
local NON_LOCKSTEP_ACTIONS = {
    [ButtonAction.ACTION_MAP] = true,
    [ButtonAction.ACTION_PAUSE] = true,
    [ButtonAction.ACTION_RESTART] = true,
    [ButtonAction.ACTION_FULLSCREEN] = true,
    [ButtonAction.ACTION_MUTE] = true,
    [ButtonAction.ACTION_CONSOLE] = true,
}

-- Lockstep-synced directional input cache (driven by EntityPlayer:GetMovementInput
-- and EntityPlayer:GetShootingInput on MC_POST_PLAYER_UPDATE).
-- Fixes Reverie UI-selection actives (Censer of Illness / ChooseOneActive, Gambling D6,
-- Empty Book, Tengu Cellphone, D2147483647, Yamawaro's Crate, Rubblemaker), ZhenZhenRiShang
-- UI actives (Gbag, PinJian), and TimeMachine [Fixed] in online co-op where
-- Input.IsActionTriggered / IsActionPressed can miss or desync across clients.
local DIRECTIONAL_ACTIONS = {
    [ButtonAction.ACTION_LEFT] = true,
    [ButtonAction.ACTION_RIGHT] = true,
    [ButtonAction.ACTION_UP] = true,
    [ButtonAction.ACTION_DOWN] = true,
    [ButtonAction.ACTION_SHOOTLEFT] = true,
    [ButtonAction.ACTION_SHOOTRIGHT] = true,
    [ButtonAction.ACTION_SHOOTUP] = true,
    [ButtonAction.ACTION_SHOOTDOWN] = true,
}
local dir_input_state = {}

local function update_player_directional_input(_, player)
    if not is_online() or not player then return end
    if player.Parent ~= nil then return end
    local cid = player.ControllerIndex
    local frame = simulationFrame() or Game():GetFrameCount()
    local st = dir_input_state[cid]
    if not st then
        st = { lastFrame = -1, pressed = {}, triggered = {}, values = {} }
        dir_input_state[cid] = st
    elseif st.lastFrame == frame then
        -- Avoid double-updating rising edge when Jacob & Esau share ControllerIndex on the same tick.
        return
    end
    st.lastFrame = frame

    local mv = player:GetMovementInput()
    local sh = player:GetShootingInput()
    local vals = {
        [ButtonAction.ACTION_LEFT] = mv.X < 0 and -mv.X or 0,
        [ButtonAction.ACTION_RIGHT] = mv.X > 0 and mv.X or 0,
        [ButtonAction.ACTION_UP] = mv.Y < 0 and -mv.Y or 0,
        [ButtonAction.ACTION_DOWN] = mv.Y > 0 and mv.Y or 0,
        [ButtonAction.ACTION_SHOOTLEFT] = sh.X < 0 and -sh.X or 0,
        [ButtonAction.ACTION_SHOOTRIGHT] = sh.X > 0 and sh.X or 0,
        [ButtonAction.ACTION_SHOOTUP] = sh.Y < 0 and -sh.Y or 0,
        [ButtonAction.ACTION_SHOOTDOWN] = sh.Y > 0 and sh.Y or 0,
    }
    for act, val in pairs(vals) do
        local isDown = val > 0.5
        st.triggered[act] = isDown and not (st.pressed[act] or false)
        st.pressed[act] = isDown
        st.values[act] = val
    end
end

local orig_is_action_pressed = Input.IsActionPressed
local orig_is_action_triggered = Input.IsActionTriggered
local orig_get_action_value = Input.GetActionValue
local orig_is_mouse_btn_pressed = Input.IsMouseBtnPressed
local orig_is_button_pressed = Input.IsButtonPressed
local orig_is_button_triggered = Input.IsButtonTriggered

Input.IsActionPressed = function(action, controller)
    if is_online() and not is_in_render() then
        if NON_LOCKSTEP_ACTIONS[action] then
            return false
        end
        if DIRECTIONAL_ACTIONS[action] then
            local st = dir_input_state[controller]
            if st then
                return st.pressed[action] or false
            end
        end
    end
    return orig_is_action_pressed(action, controller)
end

Input.IsActionTriggered = function(action, controller)
    if is_online() and not is_in_render() then
        if NON_LOCKSTEP_ACTIONS[action] then
            return false
        end
        if DIRECTIONAL_ACTIONS[action] then
            local st = dir_input_state[controller]
            if st then
                return st.triggered[action] or false
            end
        end
    end
    return orig_is_action_triggered(action, controller)
end

if orig_get_action_value then
    Input.GetActionValue = function(action, controller)
        if is_online() and not is_in_render() then
            if NON_LOCKSTEP_ACTIONS[action] then
                return 0.0
            end
            if DIRECTIONAL_ACTIONS[action] then
                local st = dir_input_state[controller]
                if st then
                    return st.values[action] or 0.0
                end
            end
        end
        return orig_get_action_value(action, controller)
    end
end

if orig_is_mouse_btn_pressed then
    Input.IsMouseBtnPressed = function(button)
        if is_online() and not is_in_render() then
            return false
        end
        return orig_is_mouse_btn_pressed(button)
    end
end

if orig_is_button_pressed then
    Input.IsButtonPressed = function(button, controller)
        if is_online() and not is_in_render() then
            return false
        end
        return orig_is_button_pressed(button, controller)
    end
end

if orig_is_button_triggered then
    Input.IsButtonTriggered = function(button, controller)
        if is_online() and not is_in_render() then
            return false
        end
        return orig_is_button_triggered(button, controller)
    end
end

-- Guard Isaac.ExecuteCommand against local EnableDebugConsole asymmetry.
-- Allow purely visual commands (like reloadshaders) while blocking commands
-- that mutate simulation state on only one client if console settings differ.
local orig_execute_command = Isaac.ExecuteCommand
if orig_execute_command then
    Isaac.ExecuteCommand = function(cmd)
        if is_online() and type(cmd) == "string" then
            local lower = cmd:lower():match("^%s*(%S+)") or ""
            if lower ~= "reloadshaders" then
                return ""
            end
        end
        return orig_execute_command(cmd)
    end
end

-- Guard GetPtrHash against nil entity/spawner references (e.g. Range fix for
-- Bones & Sword calling GetPtrHash(ent.SpawnerEntity) when SpawnerEntity is nil).
local orig_get_ptr_hash = GetPtrHash
if orig_get_ptr_hash then
    GetPtrHash = function(obj)
        if obj == nil then
            return 0
        end
        return orig_get_ptr_hash(obj)
    end
end

-- ---------------------------------------------------------------------------
-- 2. Built-in IsaacOnlineDesyncGuard (high-risk familiars, items, trinkets,
--    and Tainted Isaac passive inventory swap cache synchronization)
-- ---------------------------------------------------------------------------
local function make_set(...)
    local t = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if v ~= nil then
            t[v] = true
        end
    end
    return t
end

local HIGH_RISK_FAMILIARS = make_set(
    FamiliarVariant.LEECH,
    FamiliarVariant.DADDY_LONGLEGS,
    FamiliarVariant.PUNCHING_BAG,
    FamiliarVariant.SPIDER_MOD,
    FamiliarVariant.CUBE_OF_MEAT_3,
    FamiliarVariant.CUBE_OF_MEAT_4,
    FamiliarVariant.BALL_OF_BANDAGES_3,
    FamiliarVariant.BALL_OF_BANDAGES_4,
    FamiliarVariant.BLOOD_PUPPY,
    FamiliarVariant.GEMINI,
    FamiliarVariant.SMART_FLY,
    FamiliarVariant.LIL_HAUNT,
    FamiliarVariant.BBF
)

local HIGH_RISK_COLLECTIBLES = make_set(
    CollectibleType.COLLECTIBLE_R_KEY,
    CollectibleType.COLLECTIBLE_D4,
    CollectibleType.COLLECTIBLE_D100,
    CollectibleType.COLLECTIBLE_MISSING_NO,
    CollectibleType.COLLECTIBLE_GENESIS,
    CollectibleType.COLLECTIBLE_ROCK_BOTTOM,
    CollectibleType.COLLECTIBLE_LIBRA,
    CollectibleType.COLLECTIBLE_SOY_MILK,
    CollectibleType.COLLECTIBLE_ALMOND_MILK,
    CollectibleType.COLLECTIBLE_PLUTO,
    CollectibleType.COLLECTIBLE_SPIRIT_SWORD,
    CollectibleType.COLLECTIBLE_BERSERK,
    CollectibleType.COLLECTIBLE_BIRTHRIGHT,
    CollectibleType.COLLECTIBLE_STAR_OF_BETHLEHEM,
    CollectibleType.COLLECTIBLE_DAMOCLES,
    CollectibleType.COLLECTIBLE_DAMOCLES_PASSIVE,
    CollectibleType.COLLECTIBLE_BINGE_EATER,
    CollectibleType.COLLECTIBLE_ECHO_CHAMBER,
    CollectibleType.COLLECTIBLE_LIL_DELIRIUM,
    CollectibleType.COLLECTIBLE_TMTRAINER
)

local HIGH_RISK_TRINKETS = make_set(
    TrinketType.TRINKET_GOAT_HOOF,
    TrinketType.TRINKET_VIBRANT_BULB,
    TrinketType.TRINKET_DIM_BULB,
    TrinketType.TRINKET_CRACKED_CROWN,
    TrinketType.TRINKET_ERROR,
    TrinketType.TRINKET_CANCER,
    TrinketType.TRINKET_CURVED_HORN,
    TrinketType.TRINKET_LIBERTY_CAP,
    TrinketType.TRINKET_SIGIL_OF_BAPHOMET,
    TrinketType.TRINKET_MODELING_CLAY
)

local player_snapshots = {}
local pending_cache_flush = {}
local pending_familiar_stabilize = 0
local reverie_orb_variant = nil
local orb_drop_ticks = {}

local function register_mod_high_risk_familiars()
    local ok1, chickenVar = pcall(Isaac.GetEntityVariantByName, "Chicken Egg")
    if ok1 and type(chickenVar) == "number" and chickenVar > 0 then
        HIGH_RISK_FAMILIARS[chickenVar] = true
    end
    local ok2, orbVar = pcall(Isaac.GetEntityVariantByName, "Bloodthirsty Orb")
    if ok2 and type(orbVar) == "number" and orbVar > 0 then
        HIGH_RISK_FAMILIARS[orbVar] = true
        reverie_orb_variant = orbVar
    end
end

local function on_familiar_update(_, fam)
    if not is_online() or not fam then return end
    if reverie_orb_variant and fam.Variant == reverie_orb_variant then
        local player = fam.Player
        local key = fam.InitSeed
        if player and (not player:HasFullHearts()) and fam.Hearts > 0 then
            local spr = fam:GetSprite()
            local ticks = (orb_drop_ticks[key] or -1) + 1
            if ticks >= 16 then
                spr:SetOverlayFrame("Drop", 16)
                spr:Update()
                orb_drop_ticks[key] = -1
            else
                spr:SetOverlayFrame("Drop", ticks)
                orb_drop_ticks[key] = ticks
            end
        else
            orb_drop_ticks[key] = nil
        end
    end
end

local function schedule_player_flush(player, flags)
    if not player then return end
    local key = player.InitSeed
    local cur = pending_cache_flush[key] or 0
    pending_cache_flush[key] = cur | (flags or CacheFlag.CACHE_ALL)
end

local function schedule_all_players_flush(flags)
    local game = Game()
    for i = 0, game:GetNumPlayers() - 1 do
        local p = game:GetPlayer(i)
        if p then
            schedule_player_flush(p, flags or CacheFlag.CACHE_ALL)
        end
    end
end

local function stabilize_familiar(fam)
    if not fam or not HIGH_RISK_FAMILIARS[fam.Variant] then return end
    fam.Velocity = Vector.Zero
    if fam.Player then
        fam.Position = fam.Player.Position
        fam:FollowParent()
    end
end

local function stabilize_all_high_risk_familiars()
    local familiars = Isaac.FindByType(EntityType.ENTITY_FAMILIAR, -1, -1, false, false)
    for i = 1, #familiars do
        local fam = familiars[i]:ToFamiliar()
        if fam and HIGH_RISK_FAMILIARS[fam.Variant] then
            stabilize_familiar(fam)
        end
    end
end

local function on_familiar_init(_, fam)
    if not is_online() then return end
    if fam and HIGH_RISK_FAMILIARS[fam.Variant] then
        stabilize_familiar(fam)
        if fam.Player then
            schedule_player_flush(fam.Player, CacheFlag.CACHE_FAMILIARS)
        end
    end
end

local function on_use_item(_, item, rng, player, flags, slot, varData)
    if not is_online() or not player then return end
    if HIGH_RISK_COLLECTIBLES[item] then
        if item == CollectibleType.COLLECTIBLE_R_KEY or item == CollectibleType.COLLECTIBLE_GENESIS then
            player_snapshots = {}
            pending_familiar_stabilize = 2
            schedule_all_players_flush(CacheFlag.CACHE_ALL)
        else
            schedule_player_flush(player, CacheFlag.CACHE_ALL)
            pending_familiar_stabilize = 1
        end
    end
end

local function inspect_player_state(player)
    local key = player.InitSeed
    local snap = player_snapshots[key]
    local colCount = player:GetCollectibleCount()
    local t0 = player:GetTrinket(0)
    local t1 = player:GetTrinket(1)
    local a0 = player:GetActiveItem(ActiveSlot.SLOT_PRIMARY)
    local a1 = player:GetActiveItem(ActiveSlot.SLOT_SECONDARY)
    local c0 = player:GetActiveCharge(ActiveSlot.SLOT_PRIMARY) + player:GetBatteryCharge(ActiveSlot.SLOT_PRIMARY)
    local pType = player:GetPlayerType()
    local queued = player.QueuedItem and player.QueuedItem.Item and player.QueuedItem.Item.ID or 0

    if not snap then
        player_snapshots[key] = {
            colCount = colCount,
            t0 = t0,
            t1 = t1,
            a0 = a0,
            a1 = a1,
            c0 = c0,
            pType = pType,
            queued = queued,
        }
        return
    end

    local needsFlush = false
    local isTIsaac = (pType == PlayerType.PLAYER_ISAAC_B)

    -- Tainted Isaac swaps/drops passive items frequently when slots are full (8 or 12).
    -- Flush CACHE_ALL deterministically on any inventory/queued/trinket/active transition.
    if colCount ~= snap.colCount or pType ~= snap.pType then
        needsFlush = true
    elseif isTIsaac and (queued ~= snap.queued or a0 ~= snap.a0 or a1 ~= snap.a1) then
        needsFlush = true
    elseif t0 ~= snap.t0 or t1 ~= snap.t1 then
        if HIGH_RISK_TRINKETS[t0] or HIGH_RISK_TRINKETS[t1]
            or HIGH_RISK_TRINKETS[snap.t0] or HIGH_RISK_TRINKETS[snap.t1]
            or isTIsaac then
            needsFlush = true
        end
    elseif c0 ~= snap.c0 then
        if player:HasTrinket(TrinketType.TRINKET_VIBRANT_BULB)
            or player:HasTrinket(TrinketType.TRINKET_DIM_BULB) then
            needsFlush = true
        end
    end

    snap.colCount = colCount
    snap.t0 = t0
    snap.t1 = t1
    snap.a0 = a0
    snap.a1 = a1
    snap.c0 = c0
    snap.pType = pType
    snap.queued = queued

    if needsFlush then
        schedule_player_flush(player, CacheFlag.CACHE_ALL)
    end
end

local function on_post_update()
    if not is_online() then return end

    -- Prevent local Mod Config Menu from opening mid-run in online mode (causes instant desync).
    if ModConfigMenu and ModConfigMenu.IsVisible then
        ModConfigMenu.IsVisible = false
    end

    local game = Game()
    local num = game:GetNumPlayers()
    for i = 0, num - 1 do
        local p = game:GetPlayer(i)
        if p then
            inspect_player_state(p)
        end
    end

    for i = 0, num - 1 do
        local p = game:GetPlayer(i)
        if p then
            local key = p.InitSeed
            local flags = pending_cache_flush[key]
            if flags and flags ~= 0 then
                pending_cache_flush[key] = nil
                p:AddCacheFlags(flags)
                p:EvaluateItems()
            end
        end
    end

    if pending_familiar_stabilize > 0 then
        pending_familiar_stabilize = pending_familiar_stabilize - 1
        stabilize_all_high_risk_familiars()
    end
end

local function on_new_room()
    if not is_online() then return end
    register_mod_high_risk_familiars()
    dir_input_state = {}
    orb_drop_ticks = {}
    pending_familiar_stabilize = 1
    stabilize_all_high_risk_familiars()
    -- Ensure Tainted Isaac & high-risk trinket holders start each room with identical caches.
    local game = Game()
    for i = 0, game:GetNumPlayers() - 1 do
        local p = game:GetPlayer(i)
        if p and (p:GetPlayerType() == PlayerType.PLAYER_ISAAC_B
            or p:HasTrinket(TrinketType.TRINKET_GOAT_HOOF)
            or p:HasTrinket(TrinketType.TRINKET_VIBRANT_BULB)
            or p:HasTrinket(TrinketType.TRINKET_DIM_BULB)
            or p:HasTrinket(TrinketType.TRINKET_CRACKED_CROWN)
            or p:HasTrinket(TrinketType.TRINKET_ERROR)) then
            schedule_player_flush(p, CacheFlag.CACHE_ALL)
        end
    end
end

local orig_bomb_explosion_effects = nil
local bomb_guard_installed = false

local function install_bomb_explosion_guard()
    if bomb_guard_installed then return end
    local ok, mt = pcall(getmetatable, Game())
    if not ok or type(mt) ~= "table" then return end
    local target = type(mt.__index) == "table" and mt.__index or mt
    if type(target.BombExplosionEffects) ~= "function" then return end

    orig_bomb_explosion_effects = target.BombExplosionEffects
    target.BombExplosionEffects = function(self, pos, damage, tearFlags, color, source, radiusMult, lineCheck, damageSource, damageFlags)
        -- Guard against crashes like Reverie's PsycheEye:MindBlast (Satori Ctrl explosion),
        -- which calls ent:Kill() + ent:BloodExplode() and then passes the dead entity as source.
        if source ~= nil then
            local okDead, dead = pcall(function() return (not source:Exists()) or source:IsDead() end)
            if not okDead or dead then
                local spawner = nil
                pcall(function()
                    if source.SpawnerEntity and source.SpawnerEntity:Exists() and not source.SpawnerEntity:IsDead() then
                        spawner = source.SpawnerEntity
                    end
                end)
                source = spawner
            end
        end
        if type(damage) ~= "number" or damage ~= damage or damage == math.huge or damage == -math.huge then
            damage = 100.0
        elseif damage < 0 then
            damage = 0.0
        end
        return orig_bomb_explosion_effects(self, pos, damage, tearFlags, color, source, radiusMult, lineCheck, damageSource, damageFlags)
    end
    bomb_guard_installed = true
end

local function on_game_started()
    install_bomb_explosion_guard()
    register_mod_high_risk_familiars()
    dir_input_state = {}
    player_snapshots = {}
    pending_cache_flush = {}
    pending_familiar_stabilize = 0
    orb_drop_ticks = {}
    if is_online() then
        schedule_all_players_flush(CacheFlag.CACHE_ALL)
    end
end

local function clamp_finite(val, lo, hi, fallback)
    if type(val) ~= "number" or val ~= val or val == math.huge or val == -math.huge then
        return fallback
    end
    if val < lo then return lo end
    if val > hi then return hi end
    return val
end

local function on_post_knife_swing_update(_, knife)
    -- Guard melee swing hitboxes (SubType == 4) against negative, zero, NaN, or
    -- extreme scales from Range fix for Bones & Sword / modded range synergies,
    -- which can crash Isaac's C++ collision or rendering.
    if not knife then return end
    local s = knife.Scale
    local cs = clamp_finite(s, 0.25, 8.0, 1.0)
    if cs ~= s then
        knife.Scale = cs
    end
    local ss = knife.SpriteScale
    if ss then
        local sx = clamp_finite(ss.X, 0.25, 8.0, 1.0)
        local sy = clamp_finite(ss.Y, 0.25, 8.0, 1.0)
        if sx ~= ss.X or sy ~= ss.Y then
            knife.SpriteScale = Vector(sx, sy)
        end
    end
    local pos = knife.Position
    if pos and (pos.X ~= pos.X or pos.Y ~= pos.Y or pos.X == math.huge or pos.X == -math.huge or pos.Y == math.huge or pos.Y == -math.huge) then
        local sp = knife.SpawnerEntity
        knife.Position = (sp and sp:Exists()) and sp.Position or Vector(320, 280)
        knife.Velocity = Vector.Zero
    end
end

Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_PLAYER_UPDATE, -1000000, update_player_directional_input)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_GAME_STARTED, CallbackPriority.EARLY, on_game_started)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_NEW_ROOM, CallbackPriority.EARLY, on_new_room)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_FAMILIAR_INIT, CallbackPriority.LATE, on_familiar_init)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_FAMILIAR_UPDATE, CallbackPriority.EARLY, on_familiar_update)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_KNIFE_UPDATE, CallbackPriority.LATE, on_post_knife_swing_update, 4)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_USE_ITEM, CallbackPriority.LATE, on_use_item)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_UPDATE, CallbackPriority.LATE, on_post_update)

-- ---------------------------------------------------------------------------
-- 3. Host-Only Lockstep-Synced Native Console (~ / F10)
-- ---------------------------------------------------------------------------
-- Only the room Host (role() == 1) can open this console in online co-op.
-- Guests (role() == 2) cannot open it; they automatically execute the Host's
-- native commands on the exact same lockstep simulation frame to prevent desync.
-- High-risk commands (rewind, stage, restart, seed, reseed, etc.) are blocked.
local BLOCKED_CONSOLE_CMDS = {
    rewind = true,
    stage = true,
    restart = true,
    seed = true,
    reseed = true,
    netstart = true,
    luamod = true,
    luarun = true,
    lua = true,
}

local console_open = false
local console_input = ""
local console_logs = {}
local console_history = {}
local console_hist_idx = 0
local console_key_prev = {}
local console_font = nil
local console_cjk = false
local guest_banner_text = nil
local guest_banner_until = 0

local function ensure_console_font()
    if console_font then return end
    local cjk = Font()
    cjk:Load("font/cjk/lanapixel.fnt")
    if cjk:IsLoaded() then
        console_font = cjk
        console_cjk = true
    else
        local fb = Font()
        fb:Load("font/pftempestasevencondensed.fnt")
        console_font = fb
        console_cjk = false
    end
end

local function push_console_log(line)
    if not line or line == "" then return end
    for part in tostring(line):gmatch("[^\r\n]+") do
        table.insert(console_logs, part)
        if #console_logs > 7 then
            table.remove(console_logs, 1)
        end
    end
end

local function key_triggered(k)
    local down = orig_is_button_pressed and orig_is_button_pressed(k, 0) or false
    local trig = down and not (console_key_prev[k] or false)
    console_key_prev[k] = down
    return trig
end

local KEY_CHAR_MAP = {
    { Keyboard.KEY_SPACE, " ", " " },
    { Keyboard.KEY_0, "0", ")" }, { Keyboard.KEY_1, "1", "!" }, { Keyboard.KEY_2, "2", "@" },
    { Keyboard.KEY_3, "3", "#" }, { Keyboard.KEY_4, "4", "$" }, { Keyboard.KEY_5, "5", "%" },
    { Keyboard.KEY_6, "6", "^" }, { Keyboard.KEY_7, "7", "&" }, { Keyboard.KEY_8, "8", "*" },
    { Keyboard.KEY_9, "9", "(" },
    { Keyboard.KEY_MINUS, "-", "_" }, { Keyboard.KEY_EQUAL, "=", "+" },
    { Keyboard.KEY_PERIOD, ".", ">" }, { Keyboard.KEY_COMMA, ",", "<" },
    { Keyboard.KEY_SLASH, "/", "?" }, { Keyboard.KEY_SEMICOLON, ";", ":" },
    { Keyboard.KEY_APOSTROPHE, "'", '"' },
    { Keyboard.KEY_LEFT_BRACKET, "[", "{" }, { Keyboard.KEY_RIGHT_BRACKET, "]", "}" },
}
for code = Keyboard.KEY_A, Keyboard.KEY_Z do
    local ch = string.char(97 + (code - Keyboard.KEY_A))
    table.insert(KEY_CHAR_MAP, { code, ch, ch:upper() })
end

local function submit_host_console_command(raw)
    local cmd = (raw or ""):match("^%s*(.-)%s*$")
    if cmd == "" then return end
    table.insert(console_history, cmd)
    if #console_history > 30 then table.remove(console_history, 1) end
    console_hist_idx = #console_history + 1

    local head = (cmd:match("^(%S+)") or ""):lower()
    if BLOCKED_CONSOLE_CMDS[head] then
        push_console_log("[屏蔽] 联机模式已禁用高危指令: " .. head)
        return
    end
    if not sendConsole then
        push_console_log("[错误] 联机控制台通道未就绪")
        return
    end
    local execFrame = sendConsole(cmd, 30)
    if type(execFrame) == "number" then
        push_console_log("> " .. cmd .. "  (帧 #" .. tostring(execFrame) .. ")")
    else
        push_console_log("[提示] 当前无法发送指令（请确认已进入联机对局）")
    end
end

local function on_console_update()
    if not is_online() or not takeConsole or not simulationFrame then return end
    local frame = simulationFrame()
    if not frame then return end
    while true do
        local cmd = takeConsole(frame)
        if not cmd then break end
        local head = (cmd:match("^(%S+)") or ""):lower()
        if not BLOCKED_CONSOLE_CMDS[head] and orig_execute_command then
            local ok, out = pcall(orig_execute_command, cmd)
            if role() == 1 then
                if ok and type(out) == "string" and out ~= "" then
                    push_console_log(out)
                elseif not ok then
                    push_console_log("[执行失败] " .. tostring(out))
                end
            else
                guest_banner_text = "[房主控制台] " .. cmd
                guest_banner_until = Isaac.GetTime() + 3000
            end
        end
    end
end

local function on_console_input_action(_, entity, hook, action)
    -- Only suppress local-only non-lockstep actions (Esc/pause, ~, map, etc.)
    -- while typing in the Host console; never filter lockstep gameplay actions
    -- on Host alone, or Host and Guest will diverge.
    if console_open and role() == 1 and NON_LOCKSTEP_ACTIONS[action] then
        if hook == InputHook.GET_ACTION_VALUE then
            return 0.0
        end
        return false
    end
end

local function on_console_render()
    local curRole = role()
    if curRole == 0 then
        console_open = false
        return
    end

    if curRole == 2 then
        console_open = false
        if guest_banner_text and Isaac.GetTime() < guest_banner_until then
            ensure_console_font()
            local sw = Isaac.GetScreenWidth()
            local c = KColor(1, 0.92, 0.55, 1)
            local s = KColor(0, 0, 0, 0.85)
            if console_cjk then
                console_font:DrawStringUTF8(guest_banner_text, 1, 25, s, sw, true)
                console_font:DrawStringUTF8(guest_banner_text, 0, 24, c, sw, true)
            else
                console_font:DrawString(guest_banner_text, 1, 25, s, sw, true)
                console_font:DrawString(guest_banner_text, 0, 24, c, sw, true)
            end
        end
        return
    end

    -- Host only (curRole == 1): toggle with ~ (Grave Accent) or F10
    local toggle = key_triggered(Keyboard.KEY_GRAVE_ACCENT) or key_triggered(Keyboard.KEY_F10)
    if toggle then
        console_open = not console_open
        if console_open and #console_logs == 0 then
            push_console_log("Better Multiplayer 房主联机控制台 (Enter执行 / Esc或~关闭 / 已屏蔽rewind,stage,restart)")
        end
        return
    end

    if not console_open then return end

    if key_triggered(Keyboard.KEY_ESCAPE) then
        console_open = false
        return
    end

    if key_triggered(Keyboard.KEY_ENTER) or key_triggered(Keyboard.KEY_KP_ENTER) then
        local toRun = console_input
        console_input = ""
        submit_host_console_command(toRun)
    elseif key_triggered(Keyboard.KEY_BACKSPACE) then
        if #console_input > 0 then
            console_input = console_input:sub(1, #console_input - 1)
        end
    elseif key_triggered(Keyboard.KEY_UP) then
        if #console_history > 0 then
            console_hist_idx = math.max(1, console_hist_idx - 1)
            console_input = console_history[console_hist_idx] or ""
        end
    elseif key_triggered(Keyboard.KEY_DOWN) then
        if #console_history > 0 then
            console_hist_idx = math.min(#console_history + 1, console_hist_idx + 1)
            console_input = console_history[console_hist_idx] or ""
        end
    else
        local shift = (orig_is_button_pressed and (orig_is_button_pressed(Keyboard.KEY_LEFT_SHIFT, 0)
            or orig_is_button_pressed(Keyboard.KEY_RIGHT_SHIFT, 0))) or false
        for i = 1, #KEY_CHAR_MAP do
            local entry = KEY_CHAR_MAP[i]
            if key_triggered(entry[1]) and #console_input < 200 then
                console_input = console_input .. (shift and entry[3] or entry[2])
            end
        end
    end

    ensure_console_font()
    local sw = Isaac.GetScreenWidth()
    local sh = Isaac.GetScreenHeight()
    local lh = console_cjk and 13 or 10
    local baseY = sh - 22
    local shadow = KColor(0, 0, 0, 0.92)
    local logColor = KColor(0.86, 0.92, 1.0, 1)
    local inputColor = KColor(1.0, 0.95, 0.45, 1)

    for i = 1, #console_logs do
        local y = baseY - (#console_logs - i + 1) * lh - 4
        local text = console_logs[i]
        if console_cjk then
            console_font:DrawStringUTF8(text, 11, y + 1, shadow, sw - 20, false)
            console_font:DrawStringUTF8(text, 10, y, logColor, sw - 20, false)
        else
            console_font:DrawString(text, 11, y + 1, shadow, sw - 20, false)
            console_font:DrawString(text, 10, y, logColor, sw - 20, false)
        end
    end

    local cursor = (math.floor(Isaac.GetTime() / 400) % 2 == 0) and "_" or ""
    local prompt = "> " .. console_input .. cursor
    if console_cjk then
        console_font:DrawStringUTF8(prompt, 11, baseY + 1, shadow, sw - 20, false)
        console_font:DrawStringUTF8(prompt, 10, baseY, inputColor, sw - 20, false)
    else
        console_font:DrawString(prompt, 11, baseY + 1, shadow, sw - 20, false)
        console_font:DrawString(prompt, 10, baseY, inputColor, sw - 20, false)
    end
end

Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_UPDATE, CallbackPriority.EARLY, on_console_update)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_INPUT_ACTION, CallbackPriority.IMPORTANT, on_console_input_action)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_RENDER, CallbackPriority.LATE, on_console_render)

-- Expose optional IsaacOnlineDesyncGuard-compatible API for third-party mods.
if not IsaacOnlineDesyncGuard then
    IsaacOnlineDesyncGuard = {
        BuiltIn = true,
        API = {
            Version = 1,
            RequestCacheRefresh = function(player, flags)
                if player then
                    schedule_player_flush(player, flags or CacheFlag.CACHE_ALL)
                else
                    schedule_all_players_flush(flags or CacheFlag.CACHE_ALL)
                end
            end,
            RegisterHighRiskCollectible = function(id)
                if type(id) == "number" then HIGH_RISK_COLLECTIBLES[id] = true end
            end,
            RegisterHighRiskTrinket = function(id)
                if type(id) == "number" then HIGH_RISK_TRINKETS[id] = true end
            end,
            RegisterHighRiskFamiliar = function(variant)
                if type(variant) == "number" then HIGH_RISK_FAMILIARS[variant] = true end
            end,
        }
    }
end
