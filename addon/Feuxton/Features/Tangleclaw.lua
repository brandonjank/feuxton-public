-- A single out-of-combat binding for the ranged assignment in Barrow Deeps.
-- Only WoW resolves the names. No casts, pet commands, Tab or Lua targeting.
local _,ns=...
local S,T,R=ns.state,ns.features.TankAggro,ns.features.RecipientTargeting
local B={prepare=true}
ns.features.Tangleclaw=B
local names={"/cleartarget"}
for i,row in ipairs(T.elderTargets) do
    names[#names+1]="/targetexact "..(i>1 and "[noexists][dead] " or "")..row[2]
end
names[#names+1]="/targetexact [noexists][dead] Elder Tangleclaw"
B.macro=table.concat(names,"\n")

local function read(fn,...) return S.readableCall(fn,...) end
local function map() return select(8,GetInstanceInfo()) end
local function class() return select(2,UnitClass("player")) end
local ranged={HUNTER=true,MAGE=true,WARLOCK=true,DRUID=true,SHAMAN=true}
local function here()
    return read(map)==3052 and read(IsInRaid)==true and ranged[read(class)]==true
end
local frame=CreateFrame("Frame")
local combatEvents={"UNIT_SPELLCAST_SUCCEEDED","NAME_PLATE_UNIT_ADDED","NAME_PLATE_UNIT_REMOVED","UNIT_AURA"}
local plates={}
local serial=0
local waveAt,prisonAt,followAt,lastPriority,lastGeneration,lastSeen,deadGeneration,offered
local function activate(on)
    B.active=on
    plates={}
    waveAt,prisonAt,followAt,lastPriority,lastGeneration,lastSeen,deadGeneration,offered=nil,nil,nil,nil,nil,nil,nil,nil
    for _,e in ipairs(combatEvents) do
        if on then pcall(frame.RegisterEvent,frame,e) else frame:UnregisterEvent(e) end
    end
end
local function recent(now,at)
    return at and now>=at and now-at<5
end
local function signal(now,previous)
    if previous and now>=previous and now-previous<.5 then return previous end
    offered=nil
    return now
end
local function creature(unit)
    local id,valid=T.elderEntry(unit,true)
    if valid then return id end
    -- An encounter unit token can confirm the selected boss even when its
    -- name and GUID are restricted. Never override a conflicting identity.
    if not id and unit=="target" and read(UnitIsUnit,unit,"boss1")==true then return 259904 end
end
local function watersAdded(added)
    for _,aura in ipairs(added) do
        if S.safeField(aura,"spellId")==1301177 then return true end
    end
end
local function event(_,e,u,cast,id)
    if e=="ENCOUNTER_START" then
        activate(not S.isSecret(u) and u==3486 and here())
    elseif e=="ENCOUNTER_END" or e=="PLAYER_LEAVING_WORLD" or e=="PLAYER_ENTERING_WORLD" or e=="ZONE_CHANGED_NEW_AREA" then
        activate(false);B.prepare=true;B.retryAt=nil
    elseif e=="GROUP_ROSTER_UPDATE" or e=="UPDATE_BINDINGS" or e=="PLAYER_REGEN_ENABLED" then
        B.prepare=true
    elseif B.active and not S.isSecret(u) and type(u)=="string" then
        if e=="NAME_PLATE_UNIT_ADDED" and u:match("^nameplate%d%d?%d?$") then
            -- The unit may only become readable after the add event.
            if read(UnitIsPlayer,u)~=true and read(UnitPlayerControlled,u)~=true then plates[u]=true end
        elseif e=="NAME_PLATE_UNIT_REMOVED" then
            plates[u]=nil
        elseif e=="UNIT_SPELLCAST_SUCCEEDED" and not S.isSecret(id) and (id==1298801 or id==1302496)
            and (u=="boss1" or creature(u)==259904) then
            waveAt=signal(GetTime(),waveAt)
        elseif e=="UNIT_AURA" and (u=="player" or u:match("^raid%d%d?$")) then
            local added=S.safeField(cast,"addedAuras")
            if type(added)=="table" and read(watersAdded,added)==true then prisonAt=signal(GetTime(),prisonAt) end
        end
    end
end
for _,e in ipairs({"PLAYER_ENTERING_WORLD","PLAYER_LEAVING_WORLD","ZONE_CHANGED_NEW_AREA",
    "GROUP_ROSTER_UPDATE","UPDATE_BINDINGS","PLAYER_REGEN_ENABLED","ENCOUNTER_START","ENCOUNTER_END"}) do
    pcall(frame.RegisterEvent,frame,e)
end
frame:SetScript("OnEvent",event)

local function bestPlate()
    local best
    for u in pairs(plates) do
        local id=creature(u)
        local p=T.elderPriority(id)
        if id and not p then plates[u]=nil
        elseif p and (not best or p<best) and read(UnitExists,u)==true and
            read(UnitCanAttack,"player",u)==true and read(UnitIsDeadOrGhost,u)==false then
            best=p
        end
    end
    return best
end

-- Offer a single checksummed selection request, even when there is a living
-- boss selected. The desktop still owns Auto target, class/role and input gates.
function B.offer(exists,dead,generation)
    if B.prepare and not B.active and read(InCombatLockdown)==false and (not B.retryAt or GetTime()>=B.retryAt) then
        B.retryAt=GetTime()+2
        B.prepare=not R.prepareElder(here())
        if not B.prepare then B.retryAt=nil end
    end
    if not B.active or not T.playerInCombat() or read(IsInRaid)~=true then return end
    local role=read(UnitGroupRolesAssigned,"player")
    if role=="HEALER" or role=="TANK" then return end
    local key=R.elderKey()
    if not key then return end
    local now=GetTime()
    local entry=exists and creature("target")
    local current=T.elderPriority(entry)
    if exists and not current and entry~=259904 and entry~=267629 then return end
    if exists and dead==false then
        if read(UnitCanAttack,"player","target")~=true then return end
        lastPriority,lastGeneration,lastSeen=current,generation,now
        deadGeneration=nil
        followAt=nil
        if current==1 then prisonAt=nil;waveAt=nil;offered=nil;return end
    elseif exists and dead~=true then return
    elseif deadGeneration~=generation and not recent(now,followAt) and (current or not exists and lastPriority and
        (lastGeneration+1)%256==generation and now>=lastSeen and now-lastSeen<1.5) then
        deadGeneration,followAt,offered=generation,now,nil
    end
    local best=bestPlate()
    if recent(now,prisonAt) then best=1 end
    if dead==false and current and best and current<=best then best=nil end
    -- If plates are unavailable the boss's own successful summon gives the
    -- macro a short opportunity to resolve the wave, never a predicted timer.
    local reason=best or (recent(now,followAt) and 6) or
        (recent(now,waveAt) and now-waveAt>=.10 and (dead~=false or not current or current>2 and not next(plates)) and 7)
    if not reason then offered=nil;return end
    if not offered or reason<offered and offered<=5 then serial=serial%255+1;offered=reason end
    return serial,key
end
