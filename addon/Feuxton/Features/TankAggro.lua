local _, ns = ...
local S = ns.state
local G = ns.features.GroupContext
local T = {packedSize=15}
ns.features.TankAggro=T

local previous, previousTime, previousSession, previousGeneration, previousFocus
local polledAt,polledSession,polledGeneration
local latest
local combatEvent
local function reset()
    previous,previousTime,previousSession,previousGeneration,previousFocus=nil,nil,nil,nil,nil
    latest=nil
end

local events=CreateFrame("Frame")
events:RegisterEvent("PLAYER_FOCUS_CHANGED")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
pcall(events.RegisterEvent,events,"PLAYER_ROLES_ASSIGNED")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent",function(_,event)
    if event=="PLAYER_REGEN_DISABLED" then combatEvent=true
    elseif event=="PLAYER_REGEN_ENABLED" then combatEvent=false
    elseif event=="PLAYER_ENTERING_WORLD" then combatEvent=nil end
    reset();polledAt,polledSession,polledGeneration=nil,nil,nil
end)

local function read(fn,...)
    return S.readableCall(fn,...)
end

local function identity(unit)
    local guid=read(UnitGUID,unit)
    if type(guid)=="string" and #guid>0 and #guid<=80 then return guid end
end

local totemTypeID,scorchingTotemID=11,9637
local totemTypeName,englishLocale
function T.isTotemCreatureType(unit,legacyEnglishType)
    local ok,name,id=pcall(UnitCreatureType,unit)
    if not ok then return false end
    if not S.isSecret(id) and type(id)=="number" and id>0 then
        if id==totemTypeID then return true end
        if not legacyEnglishType then return false end
    end
    if S.isSecret(name) or type(name)~="string" or name=="" then return false end
    if not totemTypeName then
        local info=C_CreatureInfo and read(C_CreatureInfo.GetCreatureTypeInfo,totemTypeID)
        totemTypeName=S.safeField(info,"name")
    end
    if totemTypeName then return name==totemTypeName end
    if legacyEnglishType then return name=="Totem" end
    if englishLocale==nil then
        local locale=read(GetLocale)
        englishLocale=locale=="enUS" or locale=="enGB"
    end
    return englishLocale and name=="Totem"
end

local function scorchingTotemIdentity(unit)
    local entry=read(UnitCreatureID,unit)
    if type(entry)=="number" and entry>0 then return entry==scorchingTotemID end
    local guid=identity(unit)
    if guid and guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-9637%-") then return true end
end

function T.isSelectedTotem(unit)
    return T.isTotemCreatureType(unit) or scorchingTotemIdentity(unit)==true
end

local function isTotem(enemy)
    if T.isTotemCreatureType(enemy,true) then return true end
    local exact=scorchingTotemIdentity(enemy)
    return exact==true or exact==nil and read(UnitName,enemy)=="Scorching Totem"
end

local function mark(sample,key,value)
    if value==true or value==nil and sample[key]~=true then sample[key]=value end
end

local function unknown(sample)
    mark(sample,"healer",nil)
    if sample.focusAvailable~=false then mark(sample,"focus",nil) end
end

local function friendlyVictim(unit,exists)
    if exists==nil then exists=read(UnitExists,unit) end
    if exists~=true then return exists end
    local friendly=read(UnitCanAssist,"player",unit)
    local self=read(UnitIsUnit,unit,"player")
    local dead=read(UnitIsDeadOrGhost,unit)
    if friendly==false or self==true or dead==true then return false end
    if friendly==true and self==false and dead==false then return true end
end

local partyUnits={"party1","party2","party3","party4"}
local function sameUnit(left,right,leftId)
    local equal=read(UnitIsUnit,left,right)
    if type(equal)=="boolean" then return equal end
    local rightId=leftId and identity(right)
    if rightId then return leftId==rightId end
end

local function selectedForThreatCheck()
    return read(UnitExists,"target")==true and read(UnitIsDeadOrGhost,"target")==false
        and read(UnitCanAttack,"player","target")==true and read(UnitAffectingCombat,"target")~=false
end

function T.begin(now,tick)
    if type(now)~="number" or now<0 or now~=now or now==math.huge then reset();polledAt=nil;return end
    if polledSession==S.setupSession and polledGeneration==S.auraGeneration and polledAt and now>=polledAt and now-polledAt<.25 then return end
    polledAt,polledSession,polledGeneration=now,S.setupSession,S.auraGeneration
    local grouped=read(IsInGroup)
    if grouped~=true and read(IsInRaid)~=true then reset();return end
    if read(UnitGroupRolesAssigned,"player")~="TANK" and read(GetPartyAssignment,"MAINTANK","player")~=true then reset();return end

    local combat=G.player("combat").value
    local playerCombat=combat==true or combat==nil and combatEvent==true
    local focus=friendlyVictim("focus")
    local focusId=focus==true and identity("focus") or nil
    local direct={}
    local allyCombat=focus==true and read(UnitAffectingCombat,"focus")==true
    local focusTracked=false
    -- Direct threat checks only need the local party healers and the focus.
    -- Other raid subgroups are resolved on demand from each enemy's victim.
    for _,unit in ipairs(partyUnits) do
        if read(UnitGroupRolesAssigned,unit)=="HEALER" and friendlyVictim(unit)==true then
            local isFocus=focus==true and sameUnit("focus",unit,focusId)==true
            direct[#direct+1]={unit=unit,healer=true,focus=isFocus}
            focusTracked=focusTracked or isFocus
            if not playerCombat and not allyCombat then allyCombat=read(UnitAffectingCombat,unit)==true end
        end
    end
    if focus==true and not focusTracked then direct[#direct+1]={unit="focus",focus=true} end
    if not playerCombat and not allyCombat and not selectedForThreatCheck() then
        reset();return
    end
    local last
    if previousSession==S.setupSession and previousGeneration==S.auraGeneration and
        focusId==previousFocus and previousTime and now>=previousTime and now-previousTime<=.75 then last=previous end
    local sample={session=S.setupSession,generation=S.auraGeneration,tick=tick,now=now,last=last,
        candidates={},direct=direct,playerCombat=playerCombat,focusAvailable=focus,focusId=focusId,healer=false}
    if focus~=nil then sample.focus=false end
    return sample
end

local function healerVictim(sample,victim)
    local victimId=identity(victim)
    for _,member in ipairs(sample.direct) do
        if member.healer and sameUnit(victim,member.unit,victimId)==true then return true,member.unit end
    end
    local raidIndex=read(UnitInRaid,victim)
    if type(raidIndex)=="number" and raidIndex>=1 and raidIndex<=40 and raidIndex==math.floor(raidIndex) then
        local canonical="raid"..raidIndex
        if sameUnit(victim,canonical,victimId)==true then
            local role=read(UnitGroupRolesAssigned,canonical)
            if role=="HEALER" then return true,canonical end
            if role=="NONE" or role=="TANK" or role=="DAMAGER" then return false end
        end
    end
    local role=read(UnitGroupRolesAssigned,victim)
    if role=="NONE" or role=="TANK" or role=="DAMAGER" then return false end
    if read(UnitIsPlayer,victim)==false then return false end
    if role~="HEALER" then return end
    if read(UnitInParty,victim)==true then return true end
    if type(raidIndex)=="number" and raidIndex>=1 and raidIndex<=40 and raidIndex==math.floor(raidIndex) then return true end
end

local function tanking(unit,enemy)
    local threat=read(UnitThreatSituation,unit,enemy)
    if threat==2 or threat==3 then return true end
    if threat==0 or threat==1 then return false end
    local detailed=read(UnitDetailedThreatSituation,unit,enemy)
    if type(detailed)=="boolean" then return detailed end
end

local function directThreat(sample,enemy,focusOnly)
    for _,member in ipairs(sample.direct) do
        if (member.focus or not focusOnly) and tanking(member.unit,enemy)==true then
            if member.healer and not focusOnly then mark(sample,"healer",true) end
            if member.focus then
                mark(sample,"focus",true)
                if member.healer then sample.focusIsHealer=true end
                if focusOnly and sample.focusIsHealer~=true then sample.focusIsHealer=false end
            end
        end
    end
end

local function holdsAggro(sample,enemy,victim,recipient,enemyCombat)
    local threat=tanking(recipient or victim,enemy)
    if threat~=nil then return threat end
    if not sample.playerCombat or enemyCombat~=true then return end
    -- Some clients restrict threat. Require the very same readable enemy and
    -- victim on consecutive sweeps before using sustained victim evidence.
    -- A visible cast target does not establish its threat owner.
    if type(read(UnitCastingInfo,enemy))=="string" or type(read(UnitChannelInfo,enemy))=="string" then return end
    local enemyId,victimId=identity(enemy),identity(victim)
    if enemyId and victimId then
        sample.candidates[enemyId]=victimId
        if sample.last and sample.last[enemyId]==victimId then return true end
    end
end

function T.enemy(sample,enemy,exists,dead,hostile,combat)
    if exists==false or dead==true or hostile==false or combat==false then return end
    if exists~=true or dead~=false or hostile~=true then unknown(sample);return end
    sample.sawEnemy=true
    local victim=enemy.."target"
    local victimExists=read(UnitExists,victim)
    local friendly
    if victimExists==true then friendly=friendlyVictim(victim,true) end
    if friendly==false and combat==true then return end
    local focusOnly=isTotem(enemy)
    if focusOnly and (sample.focusAvailable~=true or healerVictim(sample,"focus")~=false) then return end
    if friendly~=true then
        if focusOnly then mark(sample,"focus",nil) else unknown(sample) end
        directThreat(sample,enemy,focusOnly)
        return
    end

    local healer,healerUnit=false,nil
    if not focusOnly then healer,healerUnit=healerVictim(sample,victim) end
    local focus=sample.focusAvailable
    if focus==true then focus=sameUnit("focus",victim,sample.focusId) end
    local aggro
    if healer==true or focus==true then aggro=holdsAggro(sample,enemy,victim,focus==true and "focus" or healerUnit,combat) end
    if healer==true then mark(sample,"healer",aggro)
    elseif healer==nil then mark(sample,"healer",nil) end
    if focus==true then mark(sample,"focus",aggro)
    elseif focus==nil then mark(sample,"focus",nil) end
    if focus==true and aggro==true and healer~=nil and sample.focusIsHealer~=true then sample.focusIsHealer=healer end
    if healer==nil or focus==nil or combat~=true then directThreat(sample,enemy,focusOnly) end
end

function T.selected(sample)
    local exists=read(UnitExists,"target")
    if exists~=true then T.enemy(sample,"target",exists);return end
    T.enemy(sample,"target",exists,read(UnitIsDeadOrGhost,"target"),read(UnitCanAttack,"player","target"),read(UnitAffectingCombat,"target"))
end

local function tri(value)
    if value==true then return 2 elseif value==false then return 1 else return 0 end
end

function T.finish(sample)
    if sample.session~=S.setupSession or sample.generation~=S.auraGeneration then return end
    previous,previousTime,previousSession,previousGeneration,previousFocus=sample.candidates,sample.now,sample.session,sample.generation,sample.focusId
    local flags=sample.sawEnemy and tri(sample.healer)+4*tri(sample.focus)+16*tri(sample.focusIsHealer) or 0
    local packet=ns.wire.schemas.tankAggro..S.bytes(sample.session,4)..S.bytes(sample.tick,4)..string.char(sample.generation,flags)
    latest={tick=sample.tick,at=sample.now,positive=sample.healer==true or sample.focus==true,
        packet=packet..S.bytes(S.adler32(packet),4)}
end

function T.packet(now,tick)
    if not latest or previousSession~=S.setupSession or previousGeneration~=S.auraGeneration or type(now)~="number" or now~=now then return end
    local elapsed=now-latest.at
    if elapsed<0 or elapsed>.45 then return end
    -- Keep the sample's tick and checksum intact even if capture skipped the
    -- first envelope. The outer source age records the time spent carrying it.
    local age=latest.tick==tick and 0 or math.max(1,math.floor(elapsed*1000+.5))
    return latest.packet,age,latest.positive
end
