-- One verified recipient per current threat sample. This never changes target,
-- reuses the self binding, or edits a secure attribute in combat.
local _,ns=...
local S,G=ns.state,ns.features.GroupContext
local W=ns.features.PaladinWipeRecovery
local H={}
ns.features.PaladinHealerProtection=H
local function read(fn,...) return S.readableCall(fn,...) end
local classes={DRUID=true,PRIEST=true,PALADIN=true,SHAMAN=true}
local recent,bindings,keys={},{},{}
local pool=ns.wire.managedKeys.spellOverflow
for i=#pool,1,-1 do keys[#keys+1]=pool[i] end
local packet,prior,preparedAt,preparedSession
local function ret()
    return S.paladinRetributionActive==true and not S.paladinProtectionActive
        and not S.paladinProtectionPending and G.read(UnitClass,2,"player").value=="PALADIN"
end
-- Only successful player casts of healing spells count. A proc, HoT tick,
-- damaging variant, pet spell or event with an unreadable ID cannot qualify.
local heals={}
local function spells(class,ids)
    for _,id in ipairs(ids) do heals[id]=class end
end
spells("DRUID",{774,1058,1430,2090,2091,3627,8910,9839,9840,9841,25299,
    8936,8938,8939,8940,8941,9750,9856,9857,9858,18562,1238214,1238215,
    5185,5186,5187,5188,5189,6778,8903,9758,9888,9889,25297,740,8918,9862,9863})
spells("PRIEST",{2050,2052,2053,2054,2055,6063,6064,139,6074,6075,6076,6077,6078,
    10927,10928,10929,25315,2061,9472,9473,9474,10915,10916,10917,
    2060,10963,10964,10965,25314,596,996,10960,10961,25316})
spells("PALADIN",{635,639,647,1026,1042,3472,10328,10329,25292,19750,19939,19940,19941,19942,19943})
spells("SHAMAN",{1064,10622,10623,331,332,547,913,939,959,8005,10395,10396,25357,8004,8008,8010,10466,10467,10468})

local function clear()
    recent,prior,packet,preparedAt,preparedSession={},nil,nil,nil,nil
    for _,b in pairs(bindings) do b.guid=nil end
end
local events=CreateFrame("Frame")
events:RegisterEvent("PLAYER_LEAVING_WORLD")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
pcall(events.RegisterEvent,events,"UNIT_SPELLCAST_SUCCEEDED")
events:SetScript("OnEvent",function(_,event,unit,cast,id)
    if event=="PLAYER_LEAVING_WORLD" or event=="PLAYER_ENTERING_WORLD" then clear();return end
    if event~="UNIT_SPELLCAST_SUCCEEDED" then
        packet,prior,preparedAt=nil,nil,nil
        if event=="GROUP_ROSTER_UPDATE" then
            for slot,b in pairs(bindings) do
                if b.guid and W.playerIdentity(b.unit)~=b.guid then b.guid=nil;recent[slot]=nil end
            end
        end
        return
    end
    if S.isSecret(unit) or S.isSecret(cast) or S.isSecret(id) or not heals[id] or not ret()
        or type(unit)~="string" or type(cast)~="string" or cast=="" then return end
    -- Inference is for unassigned parties. Raid teams require an assigned healer.
    local slot=tonumber(unit:match("^party([1-4])$"))
    local b=slot and bindings[slot]
    if not b or not b.guid or b.session~=S.setupSession or b.class~=heals[id] or W.playerIdentity(unit)~=b.guid
        or read(UnitIsUnit,unit,"player")~=false or read(GetPartyAssignment,"MAINTANK",unit)~=false then return end
    local role=read(UnitGroupRolesAssigned,unit)
    if role~="NONE" and role~="DAMAGER" then return end
    local now=read(GetTime)
    if type(now)~="number" or not (now>=0 and now<math.huge) then return end
    local log=recent[slot]
    if not log or log.guid~=b.guid or log.session~=S.setupSession or now<log.last then
        log={guid=b.guid,session=S.setupSession,last=-1};recent[slot]=log
    end
    for _,e in ipairs(log) do if e.cast==cast then return end end
    if now-log.last<.5 then return end
    if #log==3 then table.remove(log,1) end
    log[#log+1]={cast=cast,at=now};log.last=now
end)

local function eligible(slot,guid,now)
    local log=recent[slot]
    return log and log.guid==guid and log.session==S.setupSession and #log==3
        and now>=log.last and now-log.last<=12 and now-log[1].at<=30
end
local function key(b)
    if b and b.key and S.managedSpells.auxiliaryCurrent(b.family,b.name,b.key) then
        local code=S.compactBindingCode(b.key)
        if code>0 and code<=65535 then return code end
    end
end
local function prepare(slot,unit,guid,class,id,name,raid)
    local b=bindings[slot]
    if not b then
        local label="FeuxtonHealerProtection"..slot
        local frame=CreateFrame("Button",label,UIParent,"SecureActionButtonTemplate")
        b={frame=frame,name=label,family="paladin.healerProtection."..slot,unit=unit}
        bindings[slot]=b
        frame:SetSize(1,1);frame:SetPoint("TOPLEFT",UIParent,"TOPLEFT",-10000,10000);frame:SetAlpha(0)
        frame:RegisterForClicks("AnyDown","AnyUp");frame:SetAttribute("useOnKeyDown",true)
    end
    if b.guid~=guid or b.session~=S.setupSession then recent[slot]=nil end
    b.guid=nil
    if not key(b) then b.key=S.managedSpells.claimAuxiliaryBinding(b.family,b.name,{keys}) end
    if not key(b) then return end
    local macro="/cast [combat,"..(raid and "group:raid" or "group:party")..",@"..unit..",exists,help,nodead] "..name
    if b.macro~=macro then
        b.frame:SetAttribute("type","macro")
        b.frame:SetAttribute("macrotext",macro)
        b.macro=macro
    end
    b.guid,b.class,b.spell,b.session=guid,class,id,S.setupSession
end
local function member(unit)
    local guid=W.playerIdentity(unit)
    if not guid or read(UnitIsUnit,unit,"player")~=false or read(GetPartyAssignment,"MAINTANK",unit)~=false then return end
    local class=G.read(UnitClass,2,unit).value
    if not classes[class] then return end
    return guid,class
end
local function prepareRoster(now,count,raid)
    if preparedSession==S.setupSession and preparedAt and now>=preparedAt and now-preparedAt<2 then return end
    preparedSession,preparedAt=S.setupSession,now
    local id=W.protectionRank()
    local name=id and S.safeField(read(S.spellAPI.GetSpellInfo,id),"name")
    if type(name)~="string" or name=="" or name:find("[%c%[%]();]") then return end
    for i=1,raid and count or count-1 do
        local unit,slot=(raid and "raid" or "party")..i,raid and 10+i or i
        local role=read(UnitGroupRolesAssigned,unit)
        if role=="HEALER" or not raid and (role=="DAMAGER" or role=="NONE") then
            local guid,class=member(unit)
            if guid then prepare(slot,unit,guid,class,id,name,raid) end
        end
    end
end
local function publicHealth(unit)
    local hp,max=read(UnitHealth,unit),read(UnitHealthMax,unit)
    if type(hp)=="number" and type(max)=="number" then
        if hp>0 and hp<=max and max<=2147483647 and hp==math.floor(hp) and max==math.floor(max) then return hp,max end
        return
    end
    -- No public numbers. The desktop can use a current native roster reading.
    return 0,0
end
local function group()
    if not ret() or not S.bindingsValid or read(UnitIsDeadOrGhost,"player")~=false then return end
    local role=read(UnitGroupRolesAssigned,"player")
    if role~="DAMAGER" and role~="NONE" or read(GetPartyAssignment,"MAINTANK","player")~=false then return end
    local raid,count=read(IsInRaid),read(GetNumGroupMembers)
    if type(raid)~="boolean" or type(count)~="number" or not (count>=2 and count<=(raid and 40 or 5))
        or count~=math.floor(count) then return end
    return count,raid
end
function H.begin(now,tick)
    packet=nil
    local count,raid=group()
    if not count then prior=nil;return end
    local combat=G.player("combat").value
    if combat==false and read(InCombatLockdown)==false then
        prior=nil;prepareRoster(now,count,raid);return
    end
    if combat~=true or read(InCombatLockdown)~=true or preparedSession~=S.setupSession
        or S.spellUseCode("paladin.blessingProtection")==1 then prior=nil;return end
    local bench,assigned,complete={},false,true
    for i=1,raid and count or count-1 do
        local unit,slot=(raid and "raid" or "party")..i,raid and 10+i or i
        local role=read(UnitGroupRolesAssigned,unit)
        if role=="HEALER" then assigned=true
        elseif role~="DAMAGER" and role~="NONE" and role~="TANK" then complete=false end
        local b=bindings[slot]
        if not raid and not W.playerIdentity(unit) then complete=false end
        if b and b.guid and b.session==S.setupSession and (role=="HEALER" or not raid and
            (role=="DAMAGER" or role=="NONE") and eligible(slot,b.guid,now)) then
            local guid,class=member(unit)
            if guid==b.guid and class==b.class and read(UnitIsDeadOrGhost,unit)==false
                and read(UnitIsVisible,unit)==true and read(UnitCanAssist,"player",unit)==true
                and read(UnitAffectingCombat,unit)==true then
                local hp,max=publicHealth(unit)
                if hp and hp*4<=max then
                    bench[#bench+1]={slot=slot,unit=unit,b=b,guid=guid,assigned=role=="HEALER",hp=hp,max=max}
                end
            end
        end
    end
    local list={}
    for _,m in ipairs(bench) do
        if m.assigned or not assigned and complete then list[#list+1]=m end
    end
    if #list==0 then prior=nil;return end
    local last=prior
    if last and (last.session~=S.setupSession or last.generation~=S.auraGeneration or
        last.tick==tick or now<last.now or now-last.now>.75) then last=nil end
    return {healerProtection=true,now=now,tick=tick,session=S.setupSession,generation=S.auraGeneration,
        members=list,count=count,raid=raid,candidates={},last=last and last.candidates}
end
local function clearCast(query,unit)
    local ok,name=pcall(query,unit)
    return ok and not S.isSecret(name) and name==nil
end
function H.enemy(sample,enemy,exists,dead,hostile,combat,isTotem,tanking)
    if exists~=true or dead~=false or hostile~=true or combat~=true or read(UnitIsPlayer,enemy)~=false
        or isTotem(enemy) then return end
    local guid=read(UnitGUID,enemy)
    if type(guid)~="string" or not (guid:match("^Creature%-") or guid:match("^Vehicle%-")) then return end
    for _,m in ipairs(sample.members) do
        local threat=tanking(m.unit,enemy)
        if threat==true then m.evidence=2
        elseif threat==nil and not m.evidence and read(UnitIsUnit,enemy.."target",m.unit)==true
            and clearCast(UnitCastingInfo,enemy) and clearCast(UnitChannelInfo,enemy) then
            -- One cast target is insufficient. Require two distinct scans of
            -- the same noncasting enemy still targeting this exact healer.
            sample.candidates[guid]=m.guid
            if sample.last and sample.last[guid]==m.guid then m.evidence=1 end
        end
    end
end
function H.finish(sample)
    prior=sample;packet=nil
    if sample.session~=S.setupSession or sample.generation~=S.auraGeneration then prior=nil;return end
    local count,raid=group()
    if not count or count~=sample.count or raid~=sample.raid then return end
    local chosen
    for _,m in ipairs(sample.members) do
        local b=m.b
        if m.evidence and key(b) and b.guid==m.guid and W.playerIdentity(m.unit)==m.guid
            and W.canProtectHealer(b.spell,m.unit,sample.now) then
            if not chosen or m.max>0 and (chosen.max==0 or m.hp*chosen.max<chosen.hp*m.max) then chosen=m end
        end
    end
    if not chosen then return end
    local m=chosen
    local chord=key(m.b)
    if not chord then return end
    -- A distinct body length on the optional threat source. Older desktops
    -- discard it and cannot interpret a healer binding as a tank alert.
    local data=ns.wire.schemas.tankAggro..S.bytes(S.setupSession,4)..S.bytes(sample.tick,4)
        ..string.char(sample.generation,0xB1,m.slot,count,m.assigned and 1 or 2,m.evidence)
        ..S.bytes(S.adler32(m.guid),4)..S.bytes(chord,2)..S.bytes(m.b.spell,2)
        ..S.bytes(m.hp,4)..S.bytes(m.max,4)
    packet={tick=sample.tick,session=S.setupSession,generation=S.auraGeneration,bytes=data..S.bytes(S.adler32(data),4)}
end
function H.packet(tick)
    if packet and packet.tick==tick and packet.session==S.setupSession and packet.generation==S.auraGeneration
        and ret() then return packet.bytes end
end
