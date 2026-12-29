local role, simulationFrame, sendItem, takeItem = ...
local guard = { Name = "Better Multiplayer DesyncGuard" }

local function is_online()
    return role() ~= 0
end

local function is_in_render()
    return BetterMultiplayerRng and BetterMultiplayerRng.IsInRender and BetterMultiplayerRng.IsInRender() or false
end

local function simulating()
    return not is_in_render() and simulationFrame() ~= nil
end

local NON_LOCKSTEP_ACTIONS = {
    [ButtonAction.ACTION_MAP] = true,
    [ButtonAction.ACTION_PAUSE] = true,
    [ButtonAction.ACTION_RESTART] = true,
    [ButtonAction.ACTION_FULLSCREEN] = true,
    [ButtonAction.ACTION_MUTE] = true,
    [ButtonAction.ACTION_CONSOLE] = true,
}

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

local function controller_key(id)
    local n = math.tointeger(id)
    return n and (n & 0xffffffff)
end

local function update_player_directional_input(_, player)
    if not simulating() or not player then return end
    if player.Parent ~= nil then return end
    local cid = controller_key(player.ControllerIndex)
    local frame = simulationFrame()
    if not cid or not frame then return end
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

rawset(Input, "IsActionPressed", function(action, controller)
    if simulating() then
        if NON_LOCKSTEP_ACTIONS[action] then
            return false
        end
        if DIRECTIONAL_ACTIONS[action] then
            local st = dir_input_state[controller_key(controller)]
            return st and st.pressed[action] or false
        end
    end
    return orig_is_action_pressed(action, controller)
end)

rawset(Input, "IsActionTriggered", function(action, controller)
    if simulating() then
        if NON_LOCKSTEP_ACTIONS[action] then
            return false
        end
        if DIRECTIONAL_ACTIONS[action] then
            local st = dir_input_state[controller_key(controller)]
            return st and st.triggered[action] and st.lastFrame == simulationFrame() or false
        end
    end
    return orig_is_action_triggered(action, controller)
end)

if orig_get_action_value then
    rawset(Input, "GetActionValue", function(action, controller)
        if simulating() then
            if NON_LOCKSTEP_ACTIONS[action] then
                return 0.0
            end
            if DIRECTIONAL_ACTIONS[action] then
                local st = dir_input_state[controller_key(controller)]
                return st and st.values[action] or 0.0
            end
        end
        return orig_get_action_value(action, controller)
    end)
end

if orig_is_mouse_btn_pressed then
    rawset(Input, "IsMouseBtnPressed", function(button)
        if simulating() then
            return false
        end
        return orig_is_mouse_btn_pressed(button)
    end)
end

if orig_is_button_pressed then
    rawset(Input, "IsButtonPressed", function(button, controller)
        if simulating() then
            return false
        end
        return orig_is_button_pressed(button, controller)
    end)
end

if orig_is_button_triggered then
    rawset(Input, "IsButtonTriggered", function(button, controller)
        if simulating() then
            return false
        end
        return orig_is_button_triggered(button, controller)
    end)
end

-- Guard Isaac.ExecuteCommand against local EnableDebugConsole asymmetry.
-- Allow purely visual commands (like reloadshaders) while blocking commands
-- that mutate simulation state on only one client if console settings differ.
local orig_execute_command = Isaac.ExecuteCommand
if orig_execute_command then
    rawset(Isaac, "ExecuteCommand", function(cmd)
        if is_online() then
            if type(cmd) ~= "string" or cmd:lower() ~= "reloadshaders" then
                return ""
            end
        end
        return orig_execute_command(cmd)
    end)
end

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

-- Match the base game's bulb stat refresh. Weapon and familiar changes belong to the pickup.
local STAT_FLAGS = CacheFlag.CACHE_DAMAGE | CacheFlag.CACHE_FIREDELAY | CacheFlag.CACHE_SHOTSPEED
    | CacheFlag.CACHE_RANGE | CacheFlag.CACHE_SPEED | CacheFlag.CACHE_LUCK
local player_snapshots = {}
local pending_cache_flush = {}
local pending_familiar_stabilize = 0
local function schedule_player_flush(player, flags)
    if not player then return end
    local key = player.InitSeed
    local cur = pending_cache_flush[key] or 0
    pending_cache_flush[key] = cur | (flags or CacheFlag.CACHE_ALL)
end

local function schedule_all_players_flush(flags)
    local game = Game()
    for i = 0, game:GetNumPlayers() - 1 do
        local p = Isaac.GetPlayer(i)
        if p then
            schedule_player_flush(p, flags or CacheFlag.CACHE_ALL)
        end
    end
end

local function on_familiar_init(_, fam)
    if simulating() and fam and HIGH_RISK_FAMILIARS[fam.Variant] then
        pending_familiar_stabilize = 1
    end
end

local function stabilize_all_high_risk_familiars()
    for _, entity in ipairs(Isaac.FindByType(EntityType.ENTITY_FAMILIAR, -1, -1, false, false)) do
        local fam = entity:ToFamiliar()
        if fam and HIGH_RISK_FAMILIARS[fam.Variant] and fam.FrameCount <= 1 then
            local owner = fam.Player
            if owner and owner:Exists() then
                fam.Velocity = Vector.Zero
                fam.Position = owner.Position
            end
        end
    end
end

local function on_use_item(_, item, rng, player, flags, slot, varData)
    if not simulating() or not player then return end
    if HIGH_RISK_COLLECTIBLES[item] then
        if item == CollectibleType.COLLECTIBLE_R_KEY or item == CollectibleType.COLLECTIBLE_GENESIS then
            player_snapshots = {}
            pending_familiar_stabilize = 2
            schedule_all_players_flush(STAT_FLAGS)
        else
            schedule_player_flush(player, STAT_FLAGS)
            pending_familiar_stabilize = 1
        end
    end
end

local function inspect_player_state(player)
    local key = player.InitSeed
    local snap = player_snapshots[key]
    local t0 = player:GetTrinket(0)
    local t1 = player:GetTrinket(1)
    local a0 = player:GetActiveItem(ActiveSlot.SLOT_PRIMARY)
    local a1 = player:GetActiveItem(ActiveSlot.SLOT_SECONDARY)
    local c0 = player:GetActiveCharge(ActiveSlot.SLOT_PRIMARY) + player:GetBatteryCharge(ActiveSlot.SLOT_PRIMARY)
    local pType = player:GetPlayerType()
    local isTIsaac = (pType == PlayerType.PLAYER_ISAAC_B)
    local queued = isTIsaac and not player:IsItemQueueEmpty()

    if not snap then
        player_snapshots[key] = {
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

    if pType ~= snap.pType then
        pending_cache_flush[key] = nil
    elseif isTIsaac and ((snap.queued and not queued) or a0 ~= snap.a0 or a1 ~= snap.a1) then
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

    snap.t0 = t0
    snap.t1 = t1
    snap.a0 = a0
    snap.a1 = a1
    snap.c0 = c0
    snap.pType = pType
    snap.queued = queued

    if needsFlush then
        schedule_player_flush(player, STAT_FLAGS)
    end
end

-- MCM freezes every player in the same render callback that opens its menu.
local guarded_open
local function guard_config_menu()
    local menu = ModConfigMenu
    if type(menu) ~= "table" then return end
    local open = menu.OpenConfigMenu
    if type(open) == "function" and open ~= guarded_open then
        guarded_open = function(...)
            if simulationFrame() == nil and not is_online() then
                return open(...)
            end
        end
        menu.OpenConfigMenu = guarded_open
    end
    if menu.IsVisible == true and type(menu.CloseConfigMenu) == "function"
        and (simulationFrame() ~= nil or is_online()) then
        menu.CloseConfigMenu()
    end
end

local function on_post_update()
    if not simulating() then return end
    local game = Game()
    local num = game:GetNumPlayers()
    for i = 0, num - 1 do
        if i >= game:GetNumPlayers() then break end
        local p = Isaac.GetPlayer(i)
        if p and p:Exists() and not p:IsDead() then
            inspect_player_state(p)
            local key = p.InitSeed
            local flags = pending_cache_flush[key]
            if flags and flags ~= 0 and p:IsItemQueueEmpty() and p:IsExtraAnimationFinished() then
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

local function reset_room()
    dir_input_state = {}
    player_snapshots = {}
    pending_cache_flush = {}
    pending_familiar_stabilize = 0
end

Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_PLAYER_UPDATE, -1000000, update_player_directional_input)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_GAME_STARTED, CallbackPriority.IMPORTANT, guard_config_menu)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_RENDER, CallbackPriority.IMPORTANT, guard_config_menu)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_GAME_STARTED, CallbackPriority.EARLY, reset_room)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_NEW_ROOM, CallbackPriority.EARLY, reset_room)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_FAMILIAR_INIT, CallbackPriority.LATE, on_familiar_init)
Isaac.AddCallback(guard, ModCallbacks.MC_PRE_GAME_EXIT, reset_room)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_USE_ITEM, CallbackPriority.LATE, on_use_item)
Isaac.AddPriorityCallback(guard, ModCallbacks.MC_POST_UPDATE, CallbackPriority.LATE, on_post_update)

-- Item commands use the same three lockstep input frames as map travel.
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
    if not k then return false end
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

    local verb, id = cmd:lower():match("^(%a+)%s+c(%d+)$")
    id = tonumber(id)
    if not id or id < 1 or id > 732 or
        (verb ~= "giveitem" and verb ~= "g" and verb ~= "remove" and verb ~= "removeitem" and verb ~= "r") then
        push_console_log("用法  giveitem c1 / removeitem c1")
        return
    end
    if verb ~= "g" and verb ~= "giveitem" then id = -id end
    if simulationFrame() and sendItem(id) then
        push_console_log("> " .. cmd)
    else
        push_console_log("请等待当前同步结束")
    end
end

local function on_console_update()
    if not simulating() then return end
    local id = takeItem()
    if not id or Game():GetNumPlayers() == 0 then return end
    local item = Isaac.GetItemConfig():GetCollectible(math.abs(id))
    local player = Isaac.GetPlayer(0)
    if not item or not player or not player:Exists() or player:IsDead() then return end
    if id > 0 then
        player:AddCollectible(id, item.MaxCharges, true)
    elseif player:HasCollectible(-id, true) then
        player:RemoveCollectible(-id)
    else
        return
    end
    guest_banner_text = (id > 0 and "giveitem c" or "removeitem c") .. math.abs(id)
    guest_banner_until = Isaac.GetTime() + 3000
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
        console_open, guest_banner_text = false, nil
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
            push_console_log("房主道具控制台  giveitem c1 / removeitem c1")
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

local function close_console()
    console_open, console_input, console_key_prev, guest_banner_text = false, "", {}, nil
end
Isaac.AddCallback(guard, ModCallbacks.MC_PRE_GAME_EXIT, close_console)
Isaac.AddCallback(guard, ModCallbacks.MC_POST_GAME_STARTED, close_console)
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
