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
        assert(lines[3]:find("0.6.2",1,true) and lines[5]:find("installer.zip",1,true) and lines[7]:find("F8",1,true))
    else
        assert(#lines==0)
    end
end
for _,language in ipairs({"zh","en"}) do
    Options.Language=language
    for _,build in ipairs({-1,0,500,501,502,503,504,505,506,507,599,600,601,602,603})do
        BetterMultiplayerRng=nil
        if build==0 then BetterMultiplayerRng={} end
        if build>0 then BetterMultiplayerRng={ClientBuild=build,ClientVersion=string.format("0.%d.%d",build//100,build%100)} end
        key=false
        now=0
        events[1]()
        render(build<602)
        key=true
        render(false)
        render(false)
        key=false
        render(false)
        key=true
        render(build<602)
        key=false
        now=20000
        render(false)
        events[2]()
        render(false)
    end
end
REPENTOGON = true
BetterMultiplayerRng = nil
events[1]()
render(false)
events[2]()
print("Workshop client checks and REPENTOGON startup passed")
