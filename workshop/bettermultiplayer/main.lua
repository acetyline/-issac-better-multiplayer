local mod = RegisterMod("Better Multiplayer", 1)

local REQUIRED_VERSION = "0.6.1"
local REQUIRED_BUILD = 601
local DISPLAY_DURATION_MS = 20000

local font = nil
local useChinese = true
local inRun = false
local shownAt = nil
local f8Held = false
local activeLines = nil

local function ensureFont()
    if font then return end
    useChinese = Options and Options.Language == "zh"
    if useChinese then
        local cjk = Font()
        cjk:Load("font/cjk/lanapixel.fnt")
        if cjk:IsLoaded() then
            font = cjk
            return
        end
    end
    useChinese = false
    local fallback = Font()
    fallback:Load("font/pftempestasevencondensed.fnt")
    if fallback:IsLoaded() then font = fallback end
end

local function getStatusLines()
    if REPENTOGON then return end
    local bm = BetterMultiplayerRng
    if bm and (tonumber(bm.ClientBuild) or 0) >= REQUIRED_BUILD then return end
    local version = bm and bm.ClientVersion
    if useChinese then
        return {
            bm and "Better Multiplayer 有新版本" or "请安装 Better Multiplayer 联机客户端",
            (version and ("当前版本 " .. version .. "    ") or "") .. "工坊版本 " .. REQUIRED_VERSION,
            "退出游戏，解压本工坊 Mod 中的 installer.zip 并运行安装程序。",
            "按 F8 隐藏或重新显示提示",
        }
    end
    return {
        bm and "Better Multiplayer update available" or "Install the Better Multiplayer client",
        (version and ("Installed " .. version .. "    ") or "") .. "Workshop version " .. REQUIRED_VERSION,
        "Close the game. Extract installer.zip from this Workshop mod and run Setup.",
        "Press F8 to hide or reopen this message.",
    }
end


local function onGameStarted()
    font = nil
    inRun = true
    ensureFont()
    f8Held = Input.IsButtonPressed(Keyboard.KEY_F8, 0)
    activeLines = getStatusLines()
    if activeLines then
        shownAt = Isaac.GetTime()
    else
        shownAt = nil
    end
end

local function onGameExit()
    inRun = false
    shownAt = nil
    activeLines = nil
end

local function onRender()
    if not inRun then return end

    local pressed = Input.IsButtonPressed(Keyboard.KEY_F8, 0)
    if pressed and not f8Held then
        if shownAt then
            shownAt = nil
        else
            ensureFont()
            activeLines = getStatusLines()
            if activeLines then
                shownAt = Isaac.GetTime()
            end
        end
    end
    f8Held = pressed

    if not shownAt or not activeLines then return end
    if ((Isaac.GetTime() - shownAt) & 0xffffffff) >= DISPLAY_DURATION_MS then
        shownAt = nil
        return
    end

    ensureFont()
    if not font then return end
    local sw = Isaac.GetScreenWidth()
    local lineHeight = useChinese and 15 or 11
    local top = 46
    local titleColor = KColor(1, 0.85, 0.25, 1)
    local textColor = KColor(1, 0.96, 0.9, 1)
    local shadowColor = KColor(0, 0, 0, 0.9)

    for i = 1, #activeLines do
        local line = activeLines[i]
        local y = top + (i - 1) * lineHeight
        local color = (i == 1) and titleColor or textColor
        if useChinese then
            font:DrawStringUTF8(line, 1, y + 1, shadowColor, sw, true)
            font:DrawStringUTF8(line, 0, y, color, sw, true)
        else
            font:DrawString(line, 1, y + 1, shadowColor, sw, true)
            font:DrawString(line, 0, y, color, sw, true)
        end
    end
end

mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, onGameStarted)
mod:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, onGameExit)
mod:AddCallback(ModCallbacks.MC_POST_RENDER, onRender)
