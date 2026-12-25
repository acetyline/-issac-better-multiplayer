local role, mapPressed, send, take, reset, hasGoodTripPlus = ...
local gt = { Name = "Better Multiplayer GoodTrip" }

local plus, minimap, plus_key_pressed
local run_ready, room_pending, level_pending
local held_frames, hold_id, hold_start, hold_role = 0, 0

local map_ready, plus_ready, cursor_ready, failed_plus
local last_mode, last_role, last_controller, last_map, last_plus
local reset_selection

local function read_map()
    return minimap and minimap == rawget(_G, "MinimapAPI")
        and type(minimap.Config) == "table" and not minimap.Disable and not minimap:GetConfig("Disable")
        and type(minimap.GetLevel) == "function" and minimap:GetLevel()
end

local function map_available()
    local ok, cells = pcall(read_map)
    return ok and type(cells) == "table" and next(cells) ~= nil
end

local controllers = {-2, 0, 1, 2, 3}

local function input_slot(id)
    if id == nil then return end
    if id ~= -2 and (id < 0 or id > 3) then return end
    if type(Input.GetKeyboardDeviceId) == "function" then return id == -2 and 0 or id + 1 end
    return id
end

local map_slot, directions, edges

local function direction_down(mask, action)
    return (mask & (1 << action)) ~= 0
end

-- Online player IDs may refer to virtual controllers. Only local slots reach Input.
local function player_controller()
    local game = Game()
    if game:GetNumPlayers() == 0 then return end
    local p = Isaac.GetPlayer(0)
    if not p or not p:Exists() then return end
    local id = math.tointeger(p.ControllerIndex)
    if not id or id == -1 or id == 4294967295 then return end
    if id == 4294967294 then id = -2 end
    if id == -2 or (id >= 0 and id <= 3) or role() ~= 0 then return id end
end

local function plus_ui_active()
    return plus_ready and run_ready and not room_pending and plus == rawget(_G, "gt")
        and not Game():IsPaused() and map_available() and player_controller() ~= nil
end

local function clear_hold()
    held_frames, hold_start, hold_role = 0, nil, nil
    map_slot, directions, edges = nil, nil, nil
end

local function bind_minimap()
    local api = rawget(_G, "MinimapAPI")
    if type(api) ~= "table" or type(api.GetConfig) ~= "function" or type(api.IsLarge) ~= "function" then
        minimap = nil
        return
    end
    if api == minimap then return end
    minimap = api
    clear_hold()
    if api._bmMapInput == role then return end
    api._bmMapInput = role

    -- Map input belongs to the local display. Travel uses the host command queue.
    local get_config, is_large, transparency = api.GetConfig, api.IsLarge, api.GetTransparency
    function api:GetConfig(key, ...)
        if key == "MouseTeleport" and role() ~= 0 then return false end
        return get_config(self, key, ...)
    end
    function api:IsLarge(...)
        if role() == 0 then return is_large(self, ...) end
        return held_frames > 0 or self:GetConfig("DisplayMode") == 3
    end
    if type(transparency) == "function" and not api._gtpMapInputInstalled then
        function api:GetTransparency(...)
            local value = transparency(self, ...)
            if held_frames > 0 and role() ~= 0 and self:GetConfig("LargeMapFadeInOnHold") then
                return value + (1 - value) * math.min(held_frames / 5, 1)
            end
            return value
        end
    end
    if Isaac.GetCallbacks then
        for _, entry in ipairs(Isaac.GetCallbacks(ModCallbacks.MC_INPUT_ACTION)) do
            if entry.Mod == api and entry.Param == InputHook.IS_ACTION_PRESSED then
                local original = entry.Function
                entry.Function = function(mod, entity, hook, action, ...)
                    if action == ButtonAction.ACTION_MAP and role() ~= 0 then return end
                    return original(mod, entity, hook, action, ...)
                end
            end
        end
    end
end

local bind_plus
local function update_map_input()
    cursor_ready = false
    if not run_ready or room_pending then return end
    bind_minimap()
    bind_plus()
    local r = role()
    local ready = map_available()
    local controller = player_controller()
    local interrupted = Game():IsPaused() or (r ~= 2 and controller == nil) or Game():GetNumPlayers() == 0
    local use_plus = ready and plus and hasGoodTripPlus() and plus ~= failed_plus and type(plus.step) == "function"
        and type(plus.teleport_to_grid_index) == "function" and minimap._gtpMapInputInstalled
        and (r == 0 or plus._bmMapPatched == true) or false
    if use_plus ~= plus_ready or ready ~= map_ready or last_role ~= r or last_controller ~= controller
        or last_map ~= minimap or last_plus ~= plus or interrupted then
        reset_selection = true
        hold_id = hold_id + 1
        clear_hold()
    end
    last_role, last_controller, last_map, last_plus = r, controller, minimap, plus
    map_ready, plus_ready = ready, use_plus
    local mode = use_plus and "GoodTripPlus" or (ready and "MiniMAPI + built-in" or "built-in")
    if mode ~= last_mode then
        last_mode = mode
        if Isaac.DebugString then Isaac.DebugString("[BM map] " .. mode) end
    end
    if r == 0 or interrupted then return end
    local tick = Game():GetFrameCount()
    if hold_role ~= r or (hold_start and tick < hold_start) then clear_hold() end
    local down, pressed, triggered = mapPressed()
    local slot = input_slot(controller)
    if not down and use_plus and plus_key_pressed and plus.get_map_key_binding
        and (plus:get_map_key_binding("MapKeyboardKey") or plus:get_map_key_binding("MapControllerKey")) then
        for _, id in ipairs(controllers) do
            if (not map_slot or input_slot(id) == map_slot) and plus_key_pressed(plus, id) then
                down, slot = true, input_slot(id)
                break
            end
        end
    end
    if down and not hold_start then map_slot = slot end
    directions, edges = pressed, triggered
    if down then
        if not hold_start then
            hold_id, hold_start, hold_role = hold_id + 1, tick, r
        end
        held_frames = tick - hold_start + 1
    elseif hold_start then
        local duration = math.max(held_frames, tick - hold_start)
        clear_hold()
        local limit = ready and minimap:GetConfig("DisplayMode") == 3 and 9 or 8
        if ready and duration <= limit and type(minimap.NextMapDisplayMode) == "function" then
            minimap:NextMapDisplayMode()
        end
    end
end

bind_plus = function()
    local mod = rawget(_G, "gt")
    if type(mod) ~= "table" or mod.Name ~= "GoodTripPlus" then
        plus = nil
        return
    end
    plus = mod
    if mod._bmMapRole == role then return end
    mod._bmMapRole = role

    -- The preloaded Plus script owns this local Input table.
    local input = mod._bmLocalInput
    if input then
        for _, method in ipairs({"IsActionPressed", "IsActionTriggered"}) do
            input[method] = function(action, slot)
                if role() == 0 then return Input[method](action, slot) end
                if action == ButtonAction.ACTION_MAP then return false end
                if role() ~= 1 then return false end
                if directions and action >= 0 and action < 8 then
                    local mask = method == "IsActionPressed" and directions or edges
                    return direction_down(mask or 0, action)
                end
                local owner = map_slot or input_slot(player_controller())
                return owner ~= nil and Input[method](action, owner) or false
            end
        end
    end

    local function guarded(fn, ...)
        local ok, value = pcall(fn, ...)
        if ok then return value end
        failed_plus, plus_ready, cursor_ready = mod, false, false
        clear_hold()
        if Isaac.DebugString then Isaac.DebugString("[BM map] GoodTripPlus fallback " .. tostring(value)) end
    end
    -- Plus checks raw keyboard arrows after the device action query.
    local orig_arrow = mod.get_cursor_arrow_button
    if type(orig_arrow) == "function" then
        mod.get_cursor_arrow_button = function(...)
            local r = role()
            if r == 0 or (r == 1 and directions == nil and map_slot == input_slot(-2)) then
                return orig_arrow(...)
            end
        end
    end

    local orig_step, orig_cursor = mod.step, mod.render_cursor
    if type(orig_step) == "function" then
        mod.step = function(...)
            cursor_ready = false
            if role() == 2 or not plus_ui_active() then return end
            cursor_ready = true
            return guarded(orig_step, ...)
        end
    end
    if type(orig_cursor) == "function" then
        mod.render_cursor = function(...)
            if cursor_ready and role() ~= 2 and plus_ui_active() then return guarded(orig_cursor, ...) end
        end
    end

    local orig_map_override = mod.map_input_override
    if type(orig_map_override) == "function" then
        mod.map_input_override = function(...)
            if role() == 0 and plus_ready then return orig_map_override(...) end
        end
    end

    local orig_map_pressed = mod.is_map_key_pressed
    plus_key_pressed = orig_map_pressed
    if type(orig_map_pressed) == "function" then
        mod.is_map_key_pressed = function(...)
            local r = role()
            if r == 0 then return orig_map_pressed(...) end
            return held_frames > 0
        end
    end

    local orig_triggered = mod.is_map_key_triggered
    if type(orig_triggered) == "function" then
        mod.is_map_key_triggered = function(...)
            if role() == 0 then return orig_triggered(...) end
            return held_frames == 1
        end
    end

    local orig_hold_state = mod.get_map_hold_state
    if type(orig_hold_state) == "function" then
        mod.get_map_hold_state = function(...)
            local r = role()
            if r == 0 then return orig_hold_state(...) end
            if not run_ready or room_pending or not map_ready or Game():IsPaused() or Game():GetNumPlayers() == 0 then return false, false, 0, nil end
            return held_frames > 0, true, held_frames, hold_id
        end
    end

    local orig_teleport = mod.teleport_to_grid_index
    if type(orig_teleport) == "function" then
        mod.teleport_to_grid_index = function(self, gid, view)
            local r = role()
            if r == 0 then return orig_teleport(self, gid, view) end
            if r ~= 1 or not plus_ui_active() then return false end
            local game = Game()
            local lvl = game and game:GetLevel()
            if not run_ready or room_pending or not lvl or game:IsPaused() or game:GetNumPlayers() == 0
                or type(gid) ~= "number" or not math.tointeger(gid) or gid < 0 or gid >= 169 then return false end
            local curDesc = lvl:GetCurrentRoomDesc()
            local dstDesc = lvl:GetRoomByIdx(gid, -1)
            if not curDesc or not curDesc.Data or not dstDesc or not dstDesc.Data then return false end
            local from, to = curDesc.SafeGridIndex, dstDesc.SafeGridIndex
            if from >= 0 and from < 169 and to >= 0 and to < 169 and from ~= to then
                if send(from, to) then
                    return true
                end
            end
            return false
        end
    end
end

local player = nil
local level = nil
local stage = 0
local room = nil
local crd = nil
local previous_secret, local_trip
local crid = -1

local sfx = nil
local mmp = nil
local mic = nil
local gtui = nil
local selectSprite = nil
local cursor = nil
local trash = nil
local sprites_loaded = false

local function ensure_sprites()
    if sprites_loaded ~= false then return sprites_loaded end
    sfx = SFXManager()
    mmp = Sprite()
    mmp:Load("bm_goodtrip/minimap0.anm2", true)
    mic = Sprite()
    mic:Load("gfx/ui/minimap_icons.anm2", true)
    gtui = Sprite()
    gtui:Load("bm_goodtrip/gt_ui.anm2", true)
    selectSprite = Sprite()
    selectSprite:Load("bm_goodtrip/gt_ui.anm2", true)
    cursor = Sprite()
    cursor:Load("gfx/ui/cursor.anm2", true)
    trash = Sprite()
    trash:Load("bm_goodtrip/gt_exit.anm2", true)
    for _, sprite in ipairs({mmp, mic, gtui, selectSprite, cursor, trash}) do
        if sprite.IsLoaded and not sprite:IsLoaded() then
            sprites_loaded = nil
            if Isaac.DebugString then Isaac.DebugString("[BM map] Sprite load failed") end
            return false
        end
    end
    cursor:SetFrame("Idle", 0)
    sprites_loaded = true
    return true
end

local mouse_pressed = {false, false, false, false, false}
local key = {
    ButtonAction.ACTION_SHOOTUP,
    ButtonAction.ACTION_SHOOTLEFT,
    ButtonAction.ACTION_SHOOTRIGHT,
    ButtonAction.ACTION_SHOOTDOWN,
}
local dir = {Vector(0, -1), Vector(-1, 0), Vector(1, 0), Vector(0, 1)}
local icon_room = {"RoomOutline", "RoomVisited", "RoomUnvisited", "RoomCurrent"}
local icon_flag = {
    "1_IconNormal", "IconShop", "3_IconError", "IconTreasureRoom", "IconBoss",
    "IconMiniboss", "IconSecretRoom", "IconSuperSecretRoom", "IconArcade", "IconCurseRoom",
    "IconAmbushRoom", "IconLibrary", "IconSacrificeRoom", "IconDevilRoom", "IconAngelRoom",
    "16_IconDungeon", "17_IconBossRush", "IconIsaacsRoom", "IconBarrenRoom", "IconChestRoom",
    "IconDiceRoom", "22_IconBlackMarket", "23_IconGreedExit", "IconPlanetarium", "TeleporterRoom",
    "TeleporterRoom", "27_SecretExit", "28_Blue", "IconUltraSecretRoom",
}
local icon_flag2 = {"IconLockedRoom", "IconTreasureRoomGreed", "IconBossAmbushRoom", "IconTreasureRoomRed"}

local scpos = Vector(0, 0)
-- Fetch current descriptors when a red room or a reroll changes the floor layout.
local room_indices = {}
local grid_room = setmetatable({}, {
    __index = function(_, index)
        local expected = room_indices[index]
        if expected and level then
            local desc = level:GetRoomByIdx(index, -1)
            if desc and desc.ListIndex == expected and desc.Data then return desc end
        end
    end,
})
local draw_room_id = {}
local draw_room_pos = {}
local draw_room_shape = {}
local draw_icon_pos = {
    Vector(0, 0), Vector(0, 0), Vector(0, 0), Vector(0, 3),
    Vector(0, 3), Vector(4, 0), Vector(4, 0), Vector(4, 3),
    Vector(8, 7), Vector(0, 7), Vector(8, 0), Vector(0, 0),
}
local ltroom = Vector(6, 6)
local rbroom = Vector(6, 6)
local mmp_pos0 = Vector(0, 0)
local mmp_ltpos_ = Vector(0, 0)
local mmp_ltpos = Vector(100, 100)
local mmp_rbpos_ = Vector(0, 0)
local mmp_rbpos = Vector(0, 0)
local d_pos = Vector(0, 0)
local mmp_pin = 0
local mouse_magnet = false
local mpos = Vector(0, 0)
local ui_timer = 0
local mmp_ctrl = false
local mmp_ctrl_pos = Vector(0, 0)
local mouse_in_ui = false
local prev_map_held = false
local prev_mpos = Vector(0, 0)
local ctrl_mode = "keyboard"
local eid_lang_applied = false

local function ensure_eid_chinese()
    if eid_lang_applied or not EID or not EID.Config then return end
    if EID.Config["Language"] ~= "zh_cn" then
        EID.Config["Language"] = "zh_cn"
        if EID.fixDefinedFont then
            pcall(EID.fixDefinedFont, EID, true)
        end
    end
    eid_lang_applied = true
end

local tele_maze = false
local secret_pre_room_id = {}
local prep_alarm = false
local n_room_num, mapped_count = 0, 0

local keyboardmap = true
local tele_anime = RoomTransitionAnim.FADE
local tele_cd0 = 10
local tele_cd = 0

local function refresh_state()
    local game = Game()
    if game:GetNumPlayers() == 0 then
        player, level, room, crd = nil, nil, nil, nil
        return false
    end
    player = Isaac.GetPlayer(0)
    level = game:GetLevel()
    room = game:GetRoom()
    if not player or not player:Exists() or not level or not room then return false end
    crd = level:GetCurrentRoomDesc()
    stage = level:GetStage()
    if not crd or not crd.Data then
        return false
    end
    crid = crd.GridIndex
    return true
end

local function is_map_pressed(current_role, device)
    if current_role == 1 then
        return held_frames > 0
    elseif current_role == 0 and player then
        return Input.IsActionPressed(ButtonAction.ACTION_MAP, device)
    end
    return false
end

local function check_pos_en_box(pos, ltpos, rbpos)
    return pos.X > ltpos.X and pos.X < rbpos.X and pos.Y > ltpos.Y and pos.Y < rbpos.Y
end

local function is_mouse_btn_triggered(m)
    if Input.IsMouseBtnPressed(m) then
        if not mouse_pressed[m + 1] then
            mouse_pressed[m + 1] = true
            return true
        end
    else
        mouse_pressed[m + 1] = false
    end
    return false
end

local function check_room_open()
    for i = 0, 7 do
        local door = room:GetDoor(i)
        if door and door:IsOpen() then
            return true
        end
    end
    return false
end

local function check_teleble(gid)
    if not level or not crd or not crd.Data then
        return false
    end
    if gid == -99 or (level:GetCurses() & LevelCurse.CURSE_OF_THE_LOST) ~= 0 then
        return false
    end
    local cid = crd.SafeGridIndex
    if grid_room[cid] == nil or not crd.Clear then
        return false
    elseif crd.Data.Type == 6 or crd.Data.Type == 11 then
        if not check_room_open() then
            return false
        end
    end
    if gid == false then
        return true
    end
    local trd = grid_room[gid]
    if trd == nil or not trd.Data then
        return false
    end
    if trd.ListIndex == crd.ListIndex or trd.VisitedCount == 0 or not trd.Clear then
        return false
    end
    return true
end

local function hurt(n)
    if player then
        player:TakeDamage(n, DamageFlag.DAMAGE_CURSED_DOOR | DamageFlag.DAMAGE_NO_PENALTIES, EntityRef(player), 0)
    end
end

local function tele_failed()
    if not sfx then sfx = SFXManager() end
    sfx:Play(187, 0.5, 0, false, 1)
end

local function pre_secret_room()
    if not room then return end
    for i = 0, 7 do
        local door = room:GetDoor(i)
        if door and door.Desc and door.Desc.Variant == 8 then
            local id = door.TargetRoomIndex
            if door.TargetRoomType == 10 then
                if not secret_pre_room_id[crid] then
                    secret_pre_room_id[crid] = id
                end
            elseif grid_room[id] and grid_room[id].VisitedCount == 0 then
                secret_pre_room_id[crid] = id
            elseif grid_room[id] then
                secret_pre_room_id[crid] = id
                break
            end
        end
    end
end

local function pre_secret_curse_room()
    if not room then return end
    for i = 0, 7 do
        local door = room:GetDoor(i)
        if door and door.Desc and door.Desc.Variant == 8 then
            local id = door.TargetRoomIndex
            if door.TargetRoomType == 7 then
                if secret_pre_room_id[id] and secret_pre_room_id[id] ~= crid then
                    secret_pre_room_id[crid] = id
                    break
                else
                    secret_pre_room_id[crid] = id
                end
            end
        end
    end
end

local function check_curse_room(gid)
    local trd = grid_room[gid]
    if not trd or not trd.Data then return end
    if crd.Data.Type == 10 then
        if secret_pre_room_id[crid] and (secret_pre_room_id[crid] == gid
            or (secret_pre_room_id[secret_pre_room_id[crid]] and secret_pre_room_id[secret_pre_room_id[crid]] ~= crid)) then
            return
        end
        hurt(1)
    elseif trd.Data.Type == 10 and not player:IsFlying() then
        if secret_pre_room_id[gid] and (secret_pre_room_id[gid] == crid
            or (secret_pre_room_id[secret_pre_room_id[gid]] and secret_pre_room_id[secret_pre_room_id[gid]] ~= gid)) then
            return
        end
        hurt(1)
    end
end

local function can_execute_teleport(gid)
    if not grid_room[gid] or not grid_room[gid].Data then
        return false
    end
    for _, en in pairs(Isaac.GetRoomEntities()) do
        if en.Type == 867 then
            return false
        end
    end
    if crd.Data.Name == "Mom" then
        return false
    elseif grid_room[gid].Data.Type == 11 and not grid_room[gid].ChallengeDone then
        if stage % 2 == 0 and stage ~= 10 then
            if player:GetHearts() + player:GetSoulHearts() > 2 then
                return false
            end
        else
            if player:GetHearts() + player:GetSoulHearts() < player:GetMaxHearts() then
                return false
            end
        end
    end
    return true
end

local function execute_teleport(gid)
    if not refresh_state() or player:IsDead() then return end
    if crd.Data.Type == 7 or (crd.Data.Type == 8 and Game():IsGreedMode()) then
        pre_secret_room()
    elseif crd.Data.Type == 10 then
        pre_secret_curse_room()
    end
    if not can_execute_teleport(gid) then
        tele_failed()
        return
    end

    local flat = player:HasTrinket(151) or player:HasCollectible(276) or player:HasCollectible(663)
    if role() ~= 0 then
        if not flat and (crd.Data.Type == 10 or (grid_room[gid].Data.Type == 10 and not player:IsFlying())) then
            hurt(1)
        end
        if room_pending or not refresh_state() or player:IsDead() or not grid_room[gid] then return end
        level.EnterDoor, level.LeaveDoor = -1, -1
        Game():StartRoomTransition(gid, Direction.NO_DIRECTION, tele_anime, player, -1)
        tele_cd = tele_cd0
        return
    end
    if not flat then
        check_curse_room(gid)
        if room_pending or not refresh_state() or player:IsDead() or not grid_room[gid] then return end
    end

    level.EnterDoor = -1
    level.LeaveDoor = -1

    if (level:GetCurses() & LevelCurse.CURSE_OF_MAZE) ~= 0 then
        level:RemoveCurses(LevelCurse.CURSE_OF_MAZE)
        tele_maze = true
    end

    if crd.Data.Type == 7 and secret_pre_room_id[crid] and grid_room[secret_pre_room_id[crid]] then
        if grid_room[secret_pre_room_id[crid]].ListIndex == grid_room[gid].ListIndex then
            gid = secret_pre_room_id[crid]
        else
            if grid_room[gid].Data.Type == 10 and secret_pre_room_id[gid] and secret_pre_room_id[gid] == crid then
            else
                if grid_room[secret_pre_room_id[crid]].Data.Type == 10 and not flat then
                    hurt(1)
                end
                Game():ChangeRoom(secret_pre_room_id[crid], -1)
                if not refresh_state() then return end
            end
        end
    end
    if grid_room[gid] and grid_room[gid].Data and grid_room[gid].Data.Type == 7 then
        if secret_pre_room_id[gid] and grid_room[secret_pre_room_id[gid]] then
            if grid_room[crid] and grid_room[secret_pre_room_id[gid]].ListIndex == grid_room[crid].ListIndex then
                if grid_room[crid] and grid_room[crid].Data and grid_room[crid].Data.Shape > 3 then
                    Game():ChangeRoom(secret_pre_room_id[gid], -1)
                end
            else
                if crd.Data.Type == 10 and secret_pre_room_id[crid] and secret_pre_room_id[crid] == gid then
                else
                    if grid_room[secret_pre_room_id[gid]].Data.Type == 10 and not player:IsFlying() and not flat then
                        hurt(1)
                    end
                    Game():ChangeRoom(secret_pre_room_id[gid], -1)
                end
            end
        end
    end

    if not refresh_state() or player:IsDead() then return end
    Game():StartRoomTransition(gid, Direction.NO_DIRECTION, tele_anime, player, -1)
    tele_cd = tele_cd0
end

local function request_teleport(gid, current_role)
    if not check_teleble(gid) or tele_cd >= 1 then
        return
    end
    local trd = grid_room[gid]
    if not trd then return end
    local target = trd.SafeGridIndex
    local from = crd.SafeGridIndex
    if target < 0 or target >= 169 or from < 0 or from >= 169 or target == from then
        return
    end
    if not can_execute_teleport(target) then
        tele_failed()
        return
    end
    if current_role == 0 then
        local_trip = {from = from, to = target}
    elseif current_role == 1 then
        if send(from, target) then
            tele_cd = tele_cd0
        end
    end
end

local function get_grid_room()
    room_indices = {}
    if not level then return end
    local all_room = level:GetRooms()
    mapped_count = all_room.Size
    for i = 0, all_room.Size - 1 do
        local des = all_room:Get(i)
        if des then
            local gid = des.GridIndex
            for jx = 0, 1 do
                for jy = 0, 1 do
                    local tgid = gid + jx + jy * 13
                    if tgid >= 0 and tgid < 169 then
                        local tdes = level:GetRoomByIdx(tgid, -1)
                        if tdes and tdes.ListIndex == des.ListIndex then
                            room_indices[tgid] = des.ListIndex
                        end
                    end
                end
            end
        end
    end
end

local function get_corner_room(num)
    local corner_room = Vector(6, 6)
    local fx = {1, -1, 1, -1}
    local fy = {1, 1, -1, -1}
    local ffx = fx[num]
    local ffy = fy[num]
    for i = 6 - 6 * ffx, 6 - ffx, ffx do
        for j = 0, 12 do
            local r = grid_room[i + j * 13]
            if r and r.DisplayFlags > 0 then
                corner_room.X = i
                break
            end
        end
        if corner_room.X ~= 6 then break end
    end
    for j = 6 - 6 * ffy, 6 - ffy, ffy do
        for i = 0, 12 do
            local r = grid_room[i + j * 13]
            if r and r.DisplayFlags > 0 then
                corner_room.Y = j
                break
            end
        end
        if corner_room.Y ~= 6 then break end
    end
    return corner_room
end

local function minimap_target(pos)
    if not minimap:IsLarge() or minimap.Disable or minimap:GetConfig("Disable")
        or not minimap.GetLevel or not minimap.GetRoomShapePositions
        or (minimap.IsHUDVisible and not minimap:IsHUDVisible() and not minimap.ForceMapRender) then
        return -99
    end
    local scale = minimap.GlobalScaleX or 1
    if math.abs(scale) ~= 1 then return -99 end
    local target = -99
    for _, cell in ipairs(minimap:GetLevel() or {}) do
        local origin = cell.RenderOffset
        if origin and cell.Descriptor and cell.IsVisible and cell:IsVisible() then
            local x = math.floor(((pos.X - origin.X) * scale - 4) / 17)
            local y = math.floor((pos.Y - origin.Y - 4) / 15)
            for _, tile in ipairs(minimap:GetRoomShapePositions(cell.Shape) or {}) do
                if tile.X == x and tile.Y == y then
                    local id = cell.Descriptor.SafeGridIndex
                    local desc = grid_room[id]
                    if not desc or desc.ListIndex ~= cell.Descriptor.ListIndex then return -99 end
                    if target ~= -99 and target ~= id then return -99 end
                    target = id
                end
            end
        end
    end
    return target
end

local function get_pos_grid_index(pos)
    if map_ready then
        if role() == 0 and minimap:GetConfig("MouseTeleport") then return -99 end
        return minimap_target(pos)
    end
    local hudoffset = (Options and Options.HUDOffset or 0) * 10
    local rtroom = get_corner_room(2)
    local ltx = scpos.X - (rtroom.X + 1) * 17 - 5 - hudoffset * 2.4
    local lty = -rtroom.Y * 15 + 5 + hudoffset * 1.3
    local x, y = math.floor((pos.X - ltx) / 17), math.floor((pos.Y - lty) / 15)
    if x >= 0 and x < 13 and y >= 0 and y < 13 then
        local id = x + y * 13
        local desc = grid_room[id]
        if desc and desc.DisplayFlags > 0 then return id end
    end
    return -99
end

local function get_pos_grid_index_mmp(pos)
    local x = math.floor((pos.X - mmp_pos0.X - 2) / 8)
    local y = math.floor((pos.Y - mmp_pos0.Y - 2) / 7)
    if x >= ltroom.X and x <= rbroom.X and y >= ltroom.Y and y <= rbroom.Y then
        local id = x + y * 13
        local desc = grid_room[id]
        if desc and desc.DisplayFlags > 0 then return id end
    end
    return -99
end

local function prep_minimap()
    draw_room_id = {}
    draw_room_pos = {}
    draw_room_shape = {}
    ltroom = get_corner_room(1)
    rbroom = get_corner_room(4)
    mmp_ltpos_ = Vector(ltroom.X * 8, ltroom.Y * 7)
    mmp_rbpos_ = Vector(rbroom.X * 8, rbroom.Y * 7)
    mmp_pos0 = mmp_ltpos - mmp_ltpos_
    mmp_rbpos = mmp_pos0 + mmp_rbpos_
    if mmp_ctrl and crid >= 0 then
        local gx = crid % 13
        local gy = (crid - gx) / 13
        mmp_ctrl_pos = mmp_pos0 + Vector(gx * 8 + 6, gy * 7 + 5)
    end
    for i = 0, 12 do
        for j = 0, 12 do
            local drd = grid_room[i * 13 + j]
            if drd and drd.Data and drd.DisplayFlags > 0 and drd.Data.Shape >= 1 and drd.Data.Shape <= 12 then
                if drd.Data.Type == 5 and drd.Data.Shape > 3 and stage == 12 then
                    local near_room = {
                        grid_room[i * 13 + j - 13] ~= nil,
                        grid_room[i * 13 + j - 1] and j > 0,
                        grid_room[i * 13 + j + 1] and j < 12,
                        grid_room[i * 13 + j + 13] ~= nil,
                    }
                    if (near_room[1] and near_room[4])
                        or (near_room[2] and near_room[3])
                        or (drd.Data.Shape == 6 and (near_room[1] or near_room[4]))
                        or (drd.Data.Shape == 4 and (near_room[2] or near_room[3])) then
                        table.insert(draw_room_id, i * 13 + j)
                        table.insert(draw_room_shape, 1)
                        table.insert(draw_room_pos, Vector(mmp_pos0.X + 8 * j, mmp_pos0.Y + 7 * i))
                    end
                elseif drd.Data.Shape == RoomShape.ROOMSHAPE_LTL then
                    table.insert(draw_room_id, i * 13 + j)
                    table.insert(draw_room_shape, drd.Data.Shape)
                    table.insert(draw_room_pos, Vector(mmp_pos0.X + 8 * (j - 1), mmp_pos0.Y + 7 * i))
                else
                    table.insert(draw_room_id, i * 13 + j)
                    table.insert(draw_room_shape, drd.Data.Shape)
                    table.insert(draw_room_pos, Vector(mmp_pos0.X + 8 * j, mmp_pos0.Y + 7 * i))
                end
            end
        end
    end
end

local function draw_minimap_ui()
    if not (keyboardmap and check_teleble(false)) then
        ui_timer = 0
        return
    elseif ui_timer < 10 then
        ui_timer = ui_timer + 1
    end
    gtui:SetFrame("ui1", ui_timer)
    gtui:Render(Vector(mmp_ltpos.X, mmp_ltpos.Y), Vector(0, 0), Vector(0, 0))
    gtui:SetFrame("ui3", ui_timer)
    gtui:Render(Vector(mmp_rbpos.X, mmp_ltpos.Y), Vector(0, 0), Vector(0, 0))
    gtui:SetFrame("ui7", ui_timer)
    gtui:Render(Vector(mmp_ltpos.X, mmp_rbpos.Y), Vector(0, 0), Vector(0, 0))
    gtui:SetFrame("ui9", ui_timer)
    gtui:Render(Vector(mmp_rbpos.X, mmp_rbpos.Y), Vector(0, 0), Vector(0, 0))
    for i = ltroom.X, rbroom.X do
        gtui:SetFrame("ui2", ui_timer)
        gtui:Render(mmp_pos0 + Vector(i * 8, ltroom.Y * 7), Vector(0, 0), Vector(0, 0))
        gtui:SetFrame("ui8", ui_timer)
        gtui:Render(mmp_pos0 + Vector(i * 8, rbroom.Y * 7), Vector(0, 0), Vector(0, 0))
    end
    for j = ltroom.Y, rbroom.Y do
        gtui:SetFrame("ui4", ui_timer)
        gtui:Render(mmp_pos0 + Vector(ltroom.X * 8, j * 7), Vector(0, 0), Vector(0, 0))
        gtui:SetFrame("ui6", ui_timer)
        gtui:Render(mmp_pos0 + Vector(rbroom.X * 8, j * 7), Vector(0, 0), Vector(0, 0))
    end
    gtui:SetFrame("ui5", ui_timer)
    for i = ltroom.X, rbroom.X do
        for j = ltroom.Y, rbroom.Y do
            gtui:Render(mmp_pos0 + Vector(i * 8, j * 7), Vector(0, 0), Vector(0, 0))
        end
    end
    if mmp_pin == 1 then
        gtui:SetFrame("pin1", ui_timer)
    else
        gtui:SetFrame("pin0", ui_timer)
    end
    gtui:Render(mmp_ltpos, Vector(0, 0), Vector(0, 0))
end

local function draw_minimap(view_only)
    mmp:SetFrame(icon_room[1], 0)
    for i = 1, #draw_room_id do
        local rd = grid_room[draw_room_id[i]]
        if rd and rd.Data then
            if rd.Data.Shape == RoomShape.ROOMSHAPE_LTL then
                mmp:Render(draw_room_pos[i] + Vector(8, 0), Vector(0, 0), Vector(0, 0))
            else
                mmp:Render(draw_room_pos[i], Vector(0, 0), Vector(0, 0))
            end
        end
    end
    for i = 1, #draw_room_id do
        local rd = grid_room[draw_room_id[i]]
        if rd and rd.Data then
            if rd.ListIndex < n_room_num then
                mmp.Color = Color(1, 1, 1, 1, 0, 0, 0)
            else
                mmp.Color = Color(1, 0.3, 0.3, 1, 0, 0, 0)
            end
            if rd.SafeGridIndex == draw_room_id[i] or (rd.Data.Type == 5 and stage == 12) then
                if crd.ListIndex == rd.ListIndex then
                    mmp:SetFrame(icon_room[4], draw_room_shape[i] - 1)
                    mmp:Render(draw_room_pos[i], Vector(0, 0), Vector(0, 0))
                elseif rd.VisitedCount > 0 and rd.Clear then
                    mmp:SetFrame(icon_room[2], draw_room_shape[i] - 1)
                    mmp:Render(draw_room_pos[i], Vector(0, 0), Vector(0, 0))
                elseif rd.Data.Type ~= 7 and rd.Data.Type ~= 8 then
                    mmp:SetFrame(icon_room[3], draw_room_shape[i] - 1)
                    mmp:Render(draw_room_pos[i], Vector(0, 0), Vector(0, 0))
                end
                mmp.Color = Color(1, 1, 1, 1, 0, 0, 0)
                if rd.Data.Type > 1 and rd.DisplayFlags > 1 and (rd.DisplayFlags ~= 3 or (rd.Data.Type ~= 6 and rd.Data.Type ~= 13)) then
                    local icon_name = nil
                    if (rd.Data.Type == 2 or rd.Data.Type == 12 or (rd.Data.Type > 17 and rd.Data.Type < 22)) and rd.DisplayFlags == 3 then
                        icon_name = icon_flag2[1]
                    elseif rd.Data.Type == 4 then
                        if Game():IsGreedMode() and rd.GridIndex == 98 then
                            icon_name = icon_flag2[2]
                        elseif player:HasTrinket(146) then
                            icon_name = icon_flag2[4]
                        else
                            icon_name = icon_flag[4]
                        end
                    elseif rd.Data.Type == 11 and stage % 2 == 0 and stage ~= 10 then
                        icon_name = icon_flag2[3]
                    elseif rd.Data.Type ~= 23 then
                        icon_name = icon_flag[rd.Data.Type]
                    end
                    if icon_name then
                        mic:SetFrame(icon_name, 0)
                        local offset = draw_icon_pos[draw_room_shape[i]] or Vector(0, 0)
                        mic:Render(draw_room_pos[i] + offset, Vector(0, 0), Vector(0, 0))
                    end
                end
            end
        end
    end

    if view_only then return end
    local checkid = mmp_ctrl and get_pos_grid_index_mmp(mmp_ctrl_pos) or get_pos_grid_index_mmp(mpos)
    if grid_room[checkid] then
        checkid = grid_room[checkid].SafeGridIndex
        for i = 1, #draw_room_id do
            if checkid == draw_room_id[i] then
                if check_teleble(checkid) then
                    selectSprite:SetFrame("select", draw_room_shape[i])
                else
                    selectSprite:SetFrame("select_false", draw_room_shape[i])
                end
                selectSprite:Render(draw_room_pos[i], Vector(0, 0), Vector(0, 0))
                break
            end
        end
    end

    if mmp_ctrl then
        cursor:Render(mmp_ctrl_pos, Vector(0, 0), Vector(0, 0))
    end
end

local function local_action_value(action)
    if role() == 1 and directions then
        return direction_down(directions, action) and 1 or 0
    end
    local slot = map_slot or input_slot(player_controller())
    if slot == nil then return 0 end
    return Input.GetActionValue and Input.GetActionValue(action, slot) or (Input.IsActionPressed(action, slot) and 1 or 0)
end

local function local_shoot_pressed()
    for i = 1, 4 do
        if local_action_value(key[i]) > 0.45 then
            return true
        end
    end
    return false
end

local function local_move_pressed()
    return local_action_value(ButtonAction.ACTION_UP) > 0.65
        or local_action_value(ButtonAction.ACTION_LEFT) > 0.65
        or local_action_value(ButtonAction.ACTION_RIGHT) > 0.65
        or local_action_value(ButtonAction.ACTION_DOWN) > 0.65
end

local function mmp_ctrl_move()
    local dif = {
        mmp_ctrl_pos.Y - mmp_ltpos.Y + 2,
        mmp_ctrl_pos.X - mmp_ltpos.X + 2,
        mmp_rbpos.X - mmp_ctrl_pos.X + 14,
        mmp_rbpos.Y - mmp_ctrl_pos.Y + 13,
    }
    for i = 1, 4 do
        local strength = local_action_value(key[i])
        if strength > 0.45 and dif[i] > 0 then
            local step = math.min(dif[i], math.max(1.0, strength * 1.5))
            mmp_ctrl_pos = mmp_ctrl_pos + dir[i] * step
        end
    end
end

local function mouse_action(current_role)
    if is_mouse_btn_triggered(0) then
        local over_panel = keyboardmap and check_pos_en_box(mpos, mmp_ltpos + Vector(-6, -15), mmp_rbpos + Vector(18, 16))
        if not over_panel then
            request_teleport(get_pos_grid_index(mpos), current_role)
        else
            local mgid = get_pos_grid_index_mmp(mpos)
            if check_teleble(mgid) and tele_cd < 1 then
                request_teleport(mgid, current_role)
            elseif check_pos_en_box(mpos, mmp_ltpos + Vector(-6, -15), Vector(mmp_rbpos.X + 18, mmp_ltpos.Y - 1)) then
                if check_pos_en_box(mpos, mmp_ltpos + Vector(-3, -13), mmp_ltpos + Vector(5, -4)) then
                    mmp_pin = mmp_pin == 1 and 0 or 1
                elseif mmp_pin == 0 then
                    mouse_magnet = true
                    d_pos = mmp_ltpos - mpos
                end
            end
        end
    end
    if not keyboardmap then return end
    local cp = scpos / 2
    if Input.IsMouseBtnPressed(0) then
        if mouse_magnet then
            mmp_ltpos = mpos + d_pos
            mmp_pos0 = mmp_ltpos - mmp_ltpos_
            mmp_rbpos = mmp_pos0 + mmp_rbpos_
            prep_minimap()
            if current_role == 0 then
                player:SetShootingCooldown(2)
            end
            if check_pos_en_box(mpos, cp + Vector(-16, -16), cp + Vector(16, 116)) then
                trash:SetFrame("trash", 1)
            else
                trash:SetFrame("trash", 0)
            end
            trash:Render(cp, Vector(0, 0), Vector(0, 0))
        end
    else
        if mouse_magnet then
            mouse_magnet = false
        end
        if mmp_ltpos.X < 5 then
            mmp_ltpos.X = 5
            mmp_pos0 = mmp_ltpos - mmp_ltpos_
            mmp_rbpos = mmp_pos0 + mmp_rbpos_
            prep_minimap()
        elseif mmp_rbpos.X > scpos.X - 17 then
            mmp_rbpos.X = scpos.X - 17
            mmp_pos0 = mmp_rbpos - mmp_rbpos_
            mmp_ltpos = mmp_pos0 + mmp_ltpos_
            prep_minimap()
        end
        if mmp_ltpos.Y < 14 then
            mmp_ltpos.Y = 14
            mmp_pos0 = mmp_ltpos - mmp_ltpos_
            mmp_rbpos = mmp_pos0 + mmp_rbpos_
            prep_minimap()
        elseif mmp_rbpos.Y > scpos.Y - 16 then
            mmp_rbpos.Y = scpos.Y - 16
            mmp_pos0 = mmp_rbpos - mmp_rbpos_
            mmp_ltpos = mmp_pos0 + mmp_ltpos_
            prep_minimap()
        end
    end
end

local function tab_action(current_role)
    scpos = Vector(Isaac.GetScreenWidth(), Isaac.GetScreenHeight())
    mpos = Isaac.WorldToScreen(Input.GetMousePosition(true))
    local mouse_moved = (mpos - prev_mpos):LengthSquared() > 9
    prev_mpos = mpos

    if keyboardmap and check_teleble(false) then
        if #draw_room_id == 0 then
            get_grid_room()
            prep_minimap()
        end
        local shoot_active = local_shoot_pressed()
        local move_active = local_move_pressed()
        local mouse_over_map = check_pos_en_box(mpos, mmp_ltpos + Vector(-8, -18), mmp_rbpos + Vector(20, 20))

        if shoot_active then
            ctrl_mode = "keyboard"
        elseif (mouse_moved or Input.IsMouseBtnPressed(0)) and mouse_over_map then
            ctrl_mode = "mouse"
        end

        if shoot_active or not move_active then
            if ctrl_mode == "keyboard" and not Input.IsMouseBtnPressed(0) then
                if not mmp_ctrl then
                    mmp_ctrl = true
                    local gx = crid % 13
                    local gy = (crid - gx) / 13
                    mmp_ctrl_pos = mmp_pos0 + Vector(gx * 8 + 6, gy * 7 + 5)
                else
                    mmp_ctrl_move()
                    if current_role == 0 then
                        player:SetShootingCooldown(2)
                    end
                end
            else
                mmp_ctrl = false
            end
            draw_minimap_ui()
        else
            mmp_ctrl = false
            if mmp_pin == 1 or mouse_over_map then
                draw_minimap_ui()
            else
                ui_timer = 0
            end
        end
        draw_minimap()
    end
    mouse_action(current_role)
end

local function on_render()
    if not run_ready or room_pending then return end
    ensure_eid_chinese()
    local current_role = role()
    local controller = player_controller()
    if reset_selection then
        reset_selection = false
        mmp_ctrl, mouse_magnet, prev_map_held, ui_timer = false, false, false, 0
    end
    if plus_ready or (current_role ~= 2 and controller == nil) or Game():IsPaused() then
        mmp_ctrl = false
        mouse_magnet = false
        ui_timer = 0
        prev_map_held = false
        return
    end
    if current_role == 2 then
        mmp_ctrl, mouse_magnet, ui_timer = false, false, 0
        local held = not map_ready and held_frames > 0
        if held and refresh_state() and (level:GetCurses() & LevelCurse.CURSE_OF_THE_LOST) == 0 then
            if not ensure_sprites() then return end
            if not prev_map_held or prep_alarm or level:GetRooms().Size ~= mapped_count then
                get_grid_room()
                prep_minimap()
                prep_alarm = false
            end
            draw_minimap(true)
        end
        prev_map_held = held
        return
    end
    if not refresh_state() then
        mmp_ctrl = false
        mouse_magnet = false
        ui_timer = 0
        prev_map_held = false
        return
    end
    if not ensure_sprites() then return end
    local device = input_slot(controller)
    local held = is_map_pressed(current_role, device)
    local map_triggered = held and not prev_map_held
    prev_map_held = held

    if map_triggered then
        ctrl_mode = "keyboard"
        prev_mpos = Isaac.WorldToScreen(Input.GetMousePosition(true))
    end

    if map_triggered or ((held or mmp_pin == 1) and level:GetRooms().Size ~= mapped_count)
        or (device and (Input.IsActionTriggered(ButtonAction.ACTION_ITEM, device)
            or Input.IsActionTriggered(ButtonAction.ACTION_PILLCARD, device))) then
        get_grid_room()
        if keyboardmap then
            prep_minimap()
        end
    end

    if not held and not Input.IsMouseBtnPressed(0) then
        mouse_pressed[1], mouse_magnet = false, false
    end
    if held then
        tab_action(current_role)
    elseif keyboardmap then
        if mmp_pin == 1 and crd.Clear and check_teleble(false) then
            scpos = Vector(Isaac.GetScreenWidth(), Isaac.GetScreenHeight())
            mpos = Isaac.WorldToScreen(Input.GetMousePosition(true))
            mouse_in_ui = check_pos_en_box(mpos, mmp_ltpos + Vector(-8, -18), mmp_rbpos + Vector(20, 20))
            if mouse_in_ui then
                if is_mouse_btn_triggered(0) then
                    if check_pos_en_box(mpos, mmp_ltpos + Vector(-3, -13), mmp_ltpos + Vector(5, -4)) then
                        mmp_pin = 0
                    else
                        local mgid = get_pos_grid_index_mmp(mpos)
                        if check_teleble(mgid) and tele_cd < 1 then
                            request_teleport(mgid, current_role)
                        end
                    end
                end
                draw_minimap_ui()
            else
                ui_timer = 0
            end
            draw_minimap()
        else
            ui_timer = 0
        end

        if mmp_ctrl and check_teleble(false) then
            mmp_ctrl = false
            local mgid = get_pos_grid_index_mmp(mmp_ctrl_pos)
            if check_teleble(mgid) and tele_cd < 1 then
                request_teleport(mgid, current_role)
            end
        else
            mmp_ctrl = false
        end
    end

    if prep_alarm then
        if keyboardmap then
            prep_minimap()
        end
        prep_alarm = false
    end
    if tele_cd > 0 then
        tele_cd = tele_cd - 1
    end
end

local function on_new_room()
    plus_ready, cursor_ready, map_ready = false, false, false
    mmp_ctrl, mouse_magnet, prev_map_held = false, false, false
    clear_hold()
    hold_id = hold_id + 1
    ctrl_mode = "keyboard"
    player, room, level, crd, local_trip = nil, nil, nil, nil, nil
    room_indices, draw_room_id, draw_room_pos, draw_room_shape = {}, {}, {}, {}
    room_pending = true
    reset()
end

local function on_new_level()
    level_pending, previous_secret, tele_maze = true, nil, false
    secret_pre_room_id = {}
    on_new_room()
end

local function on_game_started()
    bind_minimap()
    bind_plus()
    run_ready, eid_lang_applied = true, false
    failed_plus, last_mode, sprites_loaded = nil, nil, false
    tele_cd = 0
    on_new_level()
end

local function on_update()
    if not run_ready then return end
    if room_pending then
        if not refresh_state() then return end
        get_grid_room()
        if level_pending then n_room_num = level:GetRooms().Size end
        if tele_maze then level:AddCurse(LevelCurse.CURSE_OF_MAZE, false) end
        if previous_secret and not secret_pre_room_id[previous_secret] then
            for _, offset in ipairs({1, -1, 13, -13}) do
                local id = previous_secret + offset
                if grid_room[id] and grid_room[id].ListIndex == crd.ListIndex then
                    secret_pre_room_id[previous_secret] = id
                    break
                end
            end
        end
        previous_secret = nil
        if crd.Data.Type == 7 or (crd.Data.Type == 8 and Game():IsGreedMode()) then
            previous_secret = crid
            pre_secret_room()
        elseif crd.Data.Type == 10 then
            pre_secret_curse_room()
        end
        room_pending, level_pending, tele_maze, prep_alarm = false, false, false, true
    end
    local pending = local_trip
    local_trip = nil
    if pending and role() == 0 and refresh_state() and crd.SafeGridIndex == pending.from then
        get_grid_room()
        if check_teleble(pending.to) then execute_teleport(pending.to) end
        return
    end
    local from, to = take()
    if from and role() ~= 0 and refresh_state() and crd.SafeGridIndex == from then
        get_grid_room()
        -- The host has selected the destination. Both peers validate the same live room.
        local target = grid_room[to]
        if target and target.SafeGridIndex == to and target.ListIndex ~= crd.ListIndex
            and (hasGoodTripPlus() or check_teleble(to)) then
            execute_teleport(to)
        end
    end
end

Isaac.AddCallback(gt, ModCallbacks.MC_PRE_GAME_EXIT, function()
    run_ready = false
    on_new_level()
end)
Isaac.AddPriorityCallback(gt, ModCallbacks.MC_POST_GAME_STARTED, CallbackPriority.LATE, on_game_started)
Isaac.AddPriorityCallback(gt, ModCallbacks.MC_POST_RENDER, -10000, update_map_input)
Isaac.AddCallback(gt, ModCallbacks.MC_POST_RENDER, on_render)
Isaac.AddPriorityCallback(gt, ModCallbacks.MC_POST_UPDATE, CallbackPriority.EARLY, on_update)
Isaac.AddCallback(gt, ModCallbacks.MC_POST_NEW_ROOM, on_new_room)
Isaac.AddCallback(gt, ModCallbacks.MC_POST_NEW_LEVEL, on_new_level)
