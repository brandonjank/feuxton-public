-- Read-only tank ownership for the selected enemy. The bar macro queues an
-- intent; the desktop dispatcher owns seal changes and actual spell input.
local _,ns=...
local S=ns.state
local T={packedSize=31}
ns.features.PaladinTankSwap=T

local request,requestSequence
local episodes,episodeCount,episodeSequence={},0,0
local requestLifetime=8
local maxUInt32=4294967295
local raidTankUnits,scannedRaid

local function read(fn,...)
    return S.readableCall(fn,...)
end

local function integer(value,min,max)
    return type(value)=="number" and value>=min and value<=max and value==math.floor(value)
end

local function nextSequence(sequence)
    return (sequence or 0)%maxUInt32+1
end

local function unitGUID(unit)
    local value=read(UnitGUID,unit)
    if type(value)=="string" and value~="" then return value end
end

local function hostileTarget()
    local exists=read(UnitExists,"target")
    local hostile=read(UnitCanAttack,"player","target")
    local dead=read(UnitIsDeadOrGhost,"target")
    if exists==false or hostile==false or dead==true then return false end
    if exists==true and hostile==true and dead==false then return true end
end

local function publicCreatureId(guid)
    if not guid then return end
    local kind,id=guid:match("^([A-Za-z]+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-[0-9A-Fa-f]+$")
    id=tonumber(id)
    if (kind=="Creature" or kind=="Vehicle") and integer(id,1,2147483647) then return id end
end

local function selectedRule(guid)
    local rules=type(FeuxtonDB)=="table" and FeuxtonDB.paladinSwapRules
    local rule=type(rules)=="table" and rules[publicCreatureId(guid)]
    if type(rule)=="table" and integer(rule.spellId,1,2147483647) and integer(rule.stacks,1,255) then return rule end
end

local function currentRequest(now,targetState)
    if not request then return 0 end
    local guid=request.guid and unitGUID("target")
    if type(now)~="number" or now<request.created or now-request.created>=requestLifetime
            or request.session~=S.setupSession or request.generation~=S.auraGeneration
            or targetState==false or read(UnitIsDeadOrGhost,"player")==true
            or guid and guid~=request.guid then
        request=nil
        return 0
    end
    return request.sequence
end

local function queueRequest()
    local now=read(GetTime)
    local targetState=hostileTarget()
    if type(now)~="number" or now<0 or now>=math.huge or now~=now
            or not integer(S.auraGeneration,0,255) or targetState==false
            or read(UnitIsDeadOrGhost,"player")==true then
        print("Feuxton: select a living enemy before requesting a taunt.")
        return
    end
    -- A success only permits another deliberate press. It never issues a
    -- second request, extends the first one or claims the enemy switched.
    if currentRequest(now,targetState)~=0 and not request.judged then return end
    requestSequence=nextSequence(requestSequence)
    request={sequence=requestSequence,created=now,generation=S.auraGeneration,
        session=S.setupSession,guid=unitGUID("target")}
end

function T.command(message)
    local command,argument=message:lower():match("^%s*(%a+)%s*(.-)%s*$")
    if command~="taunt" and command~="swaprule" then return false end
    local class=read(function() local _,classToken=UnitClass("player");return classToken end)
    if class~="PALADIN" then
        print("Feuxton: tank-swap commands are available on Paladins.")
    elseif command=="taunt" and argument=="" then
        queueRequest()
    elseif command=="swaprule" then
        local spellId,stacks=argument:match("^(%d+)%s+(%d+)$")
        spellId,stacks=tonumber(spellId),tonumber(stacks)
        local disable=argument=="off"
        if not disable and (not integer(spellId,1,2147483647) or not integer(stacks,1,255)) then
            print("Feuxton: use /feuxton swaprule <debuff spell ID> <stacks> or /feuxton swaprule off.")
            return true
        end
        local creature=hostileTarget()==true and publicCreatureId(unitGUID("target"))
        if not creature then
            print("Feuxton: select the encounter enemy with a visible creature ID to set its swap rule.")
            return true
        end
        if type(FeuxtonDB)~="table" then FeuxtonDB={} end
        if type(FeuxtonDB.paladinSwapRules)~="table" then FeuxtonDB.paladinSwapRules={} end
        if disable then
            FeuxtonDB.paladinSwapRules[creature]=nil
            print("Feuxton: removed the automatic tank-swap rule for creature "..creature..".")
        else
            FeuxtonDB.paladinSwapRules[creature]={spellId=spellId,stacks=stacks}
            print("Feuxton: creature "..creature.." tank-swap rule set to spell "..spellId.." at "..stacks.." stacks.")
        end
    else
        print("Feuxton: use /feuxton taunt.")
    end
    return true
end

local function assignedTank(unit)
    return read(UnitGroupRolesAssigned,unit)=="TANK" or read(GetPartyAssignment,"MAINTANK",unit)==true
end

local function anotherTankHasSecureThreat(raid)
    if not raidTankUnits or scannedRaid~=raid then
        local count=read(GetNumGroupMembers)
        if not integer(count,1,40) then return false end
        raidTankUnits,scannedRaid={},raid
        if not raid then count=math.min(count-1,4) end
        for index=1,count do
            local unit=(raid and "raid" or "party")..index
            if assignedTank(unit) then raidTankUnits[#raidTankUnits+1]=unit end
        end
    end
    local found=false
    for _,unit in ipairs(raidTankUnits) do
        if read(UnitExists,unit)==true and read(UnitIsUnit,unit,"player")==false and read(UnitIsDeadOrGhost,unit)==false and
                assignedTank(unit) and read(UnitThreatSituation,unit,"target")==3 then
            if found then return false end
            found=true
        end
    end
    return found
end

local events=CreateFrame("Frame")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_LEAVING_WORLD")
events:RegisterEvent("PLAYER_DEAD")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
pcall(events.RegisterEvent,events,"PLAYER_ROLES_ASSIGNED")
pcall(events.RegisterEvent,events,"UNIT_SPELLCAST_SUCCEEDED")
events:SetScript("OnEvent",function(_,event,unit,castGUID,spellID)
    if event=="UNIT_SPELLCAST_SUCCEEDED" then
        if not request or not request.sampled or request.judged or S.isSecret(unit) or unit~="player"
                or S.isSecret(spellID) or (spellID~=20271 and spellID~=1310994) then return end
        if spellID==1310994 and not ns.classes.PALADIN.swiftUnleashesSeal then return end
        local now=read(GetTime)
        if type(now)=="number" and now>request.created and currentRequest(now,hostileTarget())~=0 then
            request.judged=true
        end
        return
    end
    if event=="GROUP_ROSTER_UPDATE" or event=="PLAYER_ROLES_ASSIGNED" then
        raidTankUnits=nil
        return
    end
    request=nil
    if event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_LEAVING_WORLD" then
        episodes,episodeCount={},0
        raidTankUnits=nil
    end
end)

local function victim(raid)
    local present=read(UnitExists,"targettarget")
    if present==false then return 4 end
    if present~=true then return 0 end
    local self=read(UnitIsUnit,"targettarget","player")
    if self==true then return 1 end
    if self~=false then return 0 end
    local player=read(UnitIsPlayer,"targettarget")
    if player==false then return 3 end
    if player~=true then return 0 end
    local unit
    if raid then
        local index=read(UnitInRaid,"targettarget")
        if not integer(index,1,40) then return 0 end
        unit="raid"..index
        if read(UnitIsUnit,"targettarget",unit)~=true then return 0 end
    else
        for i=1,4 do
            if read(UnitIsUnit,"targettarget","party"..i)==true then unit="party"..i;break end
        end
    end
    if not unit or read(UnitIsDeadOrGhost,unit)~=false then return 0 end
    local role=read(UnitGroupRolesAssigned,unit)
    local mainTank=role~="TANK" and read(GetPartyAssignment,"MAINTANK",unit)
    if role=="TANK" or mainTank==true then return 2,unit end
    if mainTank==false and (role=="DAMAGER" or role=="HEALER" or role=="NONE") then return 3 end
    return 0
end

local function scanDebuff(unit,spellId)
    local api=type(C_UnitAuras)=="table" and C_UnitAuras
    if not api or type(api.GetAuraDataByIndex)~="function" or read(UnitIsVisible,unit)~=true then return end
    local unreadableSlot=false
    for index=1,40 do
        local ok,aura=pcall(api.GetAuraDataByIndex,unit,index,"HARMFUL")
        if not ok or S.isSecret(aura) then return end
        if aura==nil then
            if not unreadableSlot then return false end
            return
        end
        local id=S.safeField(aura,"spellId")
        if id==spellId then
            local count=S.safeField(aura,"applications")
            local instance=S.safeField(aura,"auraInstanceID")
            return true,integer(count,0,255) and math.max(1,count) or nil,
                integer(instance,1,maxUInt32) and instance or nil
        end
        if not integer(id,1,2147483647) then unreadableSlot=true end
    end
end

local function encounterEpisode(enemy,holder,spellId,instance)
    local key=enemy.."|"..holder.."|"..spellId
    local last=episodes[key]
    if last and last.instance==instance then return last.sequence end
    -- Remain bounded and retain previously seen assignments when target or
    -- aura visibility changes. A full table fails closed until world entry.
    if not last then
        if episodeCount==64 then return 0 end
        episodeCount=episodeCount+1
    end
    episodeSequence=nextSequence(episodeSequence)
    episodes[key]={sequence=episodeSequence,instance=instance}
    return episodeSequence
end

local function tri(value)
    return value==true and 2 or value==false and 1 or 0
end

function T.packet(now,tick)
    local raid=read(IsInRaid)
    local protection=S.paladinProtectionActive==true
    local party=protection and raid==false and read(IsInGroup)==true
    local refresh=protection and S.righteousFuryDueAt and now>=S.righteousFuryDueAt and
        now-S.righteousFuryDueAt<=.20 and read(UnitAffectingCombat,"player")==false
    if raid~=true and not party and not request and not refresh then return end
    local generation=S.auraGeneration
    local targetState=hostileTarget()
    local manual=currentRequest(now,targetState)
    if raid~=true and manual==0 and not refresh and not (party and targetState==true) then return end

    local owner,threat,episode,spellId,own,other=0,255,0,0,nil,nil
    local context=tri(raid)+(refresh and 4 or 0)
    if (raid==true or party) and targetState==true then
        local holder
        owner,holder=victim(raid)
        if protection then
            for index=1,5 do
                if read(UnitIsUnit,"target","boss"..index)==true then context=context+8;break end
            end
        end
        local status=read(UnitThreatSituation,"player","target")
        if integer(status,0,3) then threat=status end
        if owner==0 and threat<=1 and anotherTankHasSecureThreat(raid) then
            -- Enough for the non-taunting seal. A swap-rule episode still
            -- requires an exact, readable targettarget holder below.
            owner=2
        end
        local enemy=raid and holder and unitGUID("target")
        local rule=selectedRule(enemy)
        local holderGUID=rule and unitGUID(holder)
        if holderGUID then
            spellId=rule.spellId
            local present,stacks,instance=scanDebuff(holder,spellId)
            own=scanDebuff("player",spellId)
            if unitGUID("target")~=enemy or unitGUID(holder)~=holderGUID
                    or read(UnitIsUnit,"targettarget",holder)~=true then
                -- Ownership and both aura reads must still refer to this tank.
                owner,own,spellId=0,nil,0
            elseif present==false or present==true and stacks and stacks<rule.stacks then
                other=false
            elseif present==true and stacks and instance then
                episode=encounterEpisode(enemy,holderGUID,spellId,instance)
                if episode~=0 then other=true end
            end
        end
    end
    if generation~=S.auraGeneration then return end
    if manual~=0 then request.sampled=true end
    local packet=ns.wire.schemas.paladinTankSwap..S.bytes(S.setupSession,4)..S.bytes(tick,4)
        ..string.char(generation,context,owner,threat,tri(own),tri(other))
        ..S.bytes(manual,4)..S.bytes(episode,4)..S.bytes(spellId,4)
    return packet..S.bytes(S.adler32(packet),4)
end
