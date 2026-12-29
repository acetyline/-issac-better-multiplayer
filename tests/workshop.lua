local events, now, key, lines, face = {}, 0, false, {}
function RegisterMod() return { AddCallback=function(_,event,f) events[event]=f end } end
ModCallbacks={MC_POST_GAME_STARTED=1,MC_PRE_GAME_EXIT=2,MC_POST_RENDER=3}
Isaac={GetTime=function()return now end,GetScreenWidth=function()return 800 end}
Keyboard={KEY_F8=8}
Input={IsButtonPressed=function(_,slot)assert(slot==0);return key end}
KColor=function() end
Options={}
local function draw(lang,line)
    face=lang
    table.insert(lines,line)
end
function Font()
    return {Load=function()end,IsLoaded=function()return true end,
        DrawStringUTF8=function(_,line)draw("zh",line)end,
        DrawString=function(_,line)draw("en",line)end}
end
dofile("workshop/bettermultiplayer/main.lua")
local function render(visible)
    lines={}
    events[3]()
    if visible then
        assert(#lines==8 and face==Options.Language)
        assert(lines[3]:find("0.5.7",1,true) and lines[5]:find("installer.zip",1,true) and lines[7]:find("F8",1,true))
    else
        assert(#lines==0)
    end
end
for _,language in ipairs({"zh","en"}) do
    Options.Language=language
    for _,build in ipairs({-1,0,500,501,502,503,504,505,506,507,508})do
        BetterMultiplayerRng=nil
        if build==0 then BetterMultiplayerRng={} end
        if build>0 then BetterMultiplayerRng={ClientBuild=build,ClientVersion="0.5."..(build-500)} end
        key=false
        now=0
        events[1]()
        render(build<507)
        key=true
        render(false)
        render(false)
        key=false
        render(false)
        key=true
        render(build<507)
        key=false
        now=20000
        render(false)
        events[2]()
        render(false)
    end
end
print("22 cases passed for zh/en, missing client, legacy, 500-508, F8 and timer")
