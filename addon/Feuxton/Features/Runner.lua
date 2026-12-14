-- Read-only observations for the selected NPC. Never identify a spawn by name.
local _,ns=...
local S,G=ns.state,ns.features.GroupContext
local R={}
ns.features.Runner=R

local function positive(n,max)
    return type(n)=="number" and n>0 and n<=max and n==math.floor(n)
end

-- Store only a compact spawn token in the packet. The event still needs an
-- exact public GUID match, including the final spawn-specific component.
local lastGuid,lastID,lastToken
local function spawn(guid)
    if guid==nil then return 0,0 end
    if type(guid)~="string" or #guid>80 then return end
    if guid==lastGuid then return lastID,lastToken end
    local entry=guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-%x+$")
    local id=entry and tonumber(entry)
    if not positive(id,2147483647) then return end
    local token=5381
    for i=1,#guid do token=(token*33+guid:byte(i))%4294967296 end
    if token==0 then return end
    lastGuid,lastID,lastToken=guid,id,token
    return id,token
end

local function creatureFlags()
    local ok,name,id=pcall(UnitCreatureType,"target")
    if not ok then return 0 end
    if S.isSecret(name) then name=nil end
    if S.isSecret(id) then id=nil end
    if id==11 or name=="Totem" then return end
    if positive(id,255) then return id==7 and 8 or 64 end
    if type(name)~="string" or name=="" then return 0 end
    if ns.features.TankAggro.isTotemCreatureType("target") then return end
    local locale=S.readableCall(GetLocale)
    if locale=="enUS" or locale=="enGB" then return name=="Humanoid" and 8 or 64 end
    return 0
end

local function target()
    local read=S.readableCall
    if read(UnitExists,"target")~=true or read(UnitCanAttack,"player","target")~=true
        or read(UnitIsDeadOrGhost,"target")~=false or read(UnitIsPlayer,"target")~=false
        or read(UnitPlayerControlled,"target")~=false then return end
    if type(UnitIsOtherPlayersPet)=="function" and read(UnitIsOtherPlayersPet,"target")~=false then return end
    if type(UnitIsBossMob)=="function" and read(UnitIsBossMob,"target")~=false then return end
    if type(UnitIsPVP)=="function" and read(UnitIsPVP,"target")~=false then return end
    if read(UnitLevel,"target")==-1 then return end
    local rank=read(UnitClassification,"target")
    if rank=="worldboss" then return end
    local inside,instance=G.playerInstance()
    local context=inside.value==false and instance.value=="none" and 1
        or inside.value==true and (instance.value=="party" and 2 or instance.value=="raid" and 3)
    if not context then return end
    local guid=read(UnitGUID,"target")
    local id,token=spawn(guid)
    if not id then return end
    local entry=read(UnitCreatureID,"target")
    if entry~=nil and entry~=0 then
        if not positive(entry,2147483647) or id~=0 and id~=entry then return end
        id=entry
    end
    local kind=creatureFlags()
    if not kind or id==9637 then return end
    local name=read(UnitName,"target")
    if type(name)~="string" or #name>48 or name:find("[%c|]") or name:match("^%s") or name:match("%s$") then name="" end
    local map=read(C_Map and C_Map.GetBestMapForUnit,"player")
    if not positive(map,65535) then map=0 end
    -- Without an ID only a name and zone together are useful for review.
    if id==0 and (map==0 or name=="") then return end
    local normal=rank=="normal" or rank=="trivial" or rank=="minus"
    return context+kind+(normal and 0 or 4),id,map,token,name,guid
end

local serial,seen,nextEventAt=0,{},0
local eventGuid,eventAt,eventGeneration,eventSession
local function clear()
    eventGuid,eventAt,eventGeneration,eventSession=nil,nil,nil,nil
end

-- A GUID is mandatory even when the sender's display name is unique nearby.
-- Only the exact English client line is qualified. Other locales stay silent.
local function observe(text,author,guid)
    if S.isSecret(text) or S.isSecret(author) or S.isSecret(guid)
        or type(text)~="string" or #text>128 or type(guid)~="string" or #guid>80 then return end
    local body="attempts to run away in fear!"
    if text:sub(-#body)~=body then return end
    local locale=S.readableCall(GetLocale)
    if locale~="enUS" and locale~="enGB" then return end
    local now=GetTime()
    if now<nextEventAt then return end
    local _,_,_,token,name,current=target()
    if not token or token==0 or guid~=current or name=="" or author~=name or seen[token] then return end
    if text~=body and text~="%s "..body and text~=name.." "..body then return end
    nextEventAt=now+.5
    seen[token]=true
    serial=serial%65535+1
    eventGuid,eventAt,eventGeneration,eventSession=guid,now,S.auraGeneration,S.setupSession
end

local frame=CreateFrame("Frame")
pcall(frame.RegisterEvent,frame,"CHAT_MSG_MONSTER_EMOTE")
frame:RegisterEvent("PLAYER_TARGET_CHANGED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent",function(_,event,...)
    if event=="CHAT_MSG_MONSTER_EMOTE" then
        observe(select(1,...),select(2,...),select(12,...))
    else
        clear()
        lastGuid,lastID,lastToken=nil,nil,nil
        if event~="PLAYER_TARGET_CHANGED" then seen={} end
    end
end)

-- Generation, context/type/motion, NPC ID, map ID, spawn token, recent
-- matching event serial and optional display name. The envelope owns time.
function R.packet()
    local flags,id,map,token,name,guid=target()
    local generation=S.auraGeneration
    if not flags or S.isSecret(generation) or type(generation)~="number"
        or generation<0 or generation>255 or generation~=math.floor(generation) then clear();return "" end
    local speed=S.readableCall(GetUnitSpeed,"target")
    if type(speed)=="number" and speed>=0 and speed<math.huge then flags=flags+(speed==0 and 16 or 32) end
    if eventGuid then
        local age=GetTime()-eventAt
        if guid~=eventGuid or generation~=eventGeneration or S.setupSession~=eventSession or age<0 or age>1 then clear() end
    end
    return string.char(generation,flags)..S.bytes(id,4)..S.bytes(map,2)..S.bytes(token,4)
        ..S.bytes(eventGuid and serial or 0,2)..name
end
