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
local combatEvents={"UNIT_SPELLCAST_SUCCEEDED","NAME_PLATE_UNIT_ADDED","NAME_PLATE_UNIT_REMOVED","UNIT_AURA",
    "UNIT_COMBAT","UNIT_SPELLCAST_CHANNEL_START"}
local plates={}
local serial=0
local waveAt,prisonAt,followAt,lastPriority,lastGeneration,lastSeen,deadGeneration,offered
local pairAt,firstPlate,fireAt,windAt,frost,hiddenLoss
-- Damage ticks every 1.5 s. Allow one missed tick plus 0.75 s of jitter.
-- A new prison on the same player was observed 4.6 s after the last hit.
local frostGap=3.75
local labelStrip
local function activate(on)
    B.active=on
    plates={}
    pairAt,firstPlate,fireAt,windAt,frost,hiddenLoss=nil,nil,nil,nil,{},nil
    if labelStrip then labelStrip:Hide() end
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
    if id then return -1 end
    -- An encounter unit token can confirm the selected boss even when its
    -- name and GUID are restricted. Never override a conflicting identity.
    if unit=="target" and (read(UnitIsUnit,unit,"boss1")==true or
        (read(UnitLevel,unit)==-1 and read(UnitCanAttack,"player",unit)==true and
        read(UnitIsPlayer,unit)==false and read(UnitPlayerControlled,unit)==false)) then return 259904 end
end
local function watersAdded(added)
    for _,aura in ipairs(added) do
        if S.safeField(aura,"spellId")==1301177 then return true end
    end
end
-- A hint asks WoW to resolve the exact names. It never identifies a creature
-- or authorizes a spell. The raid can hide spell IDs, names and GUIDs at once.
local function plateHint(u)
    local now=GetTime()
    if waveAt and now-waveAt<4.6 then return end -- Rumbler pack follows a summon.
    local level=read(UnitLevel,u)
    if not level or level<=0 or read(UnitCanAttack,"player",u)~=true or read(UnitAffectingCombat,u)~=false then return end
    if not pairAt or now-pairAt>.30 then pairAt,firstPlate=now,u
    elseif firstPlate~=u then waveAt=signal(now,waveAt);pairAt,firstPlate=nil,nil end
end
local function event(_,e,u,cast,id,amount,school)
    if e=="ENCOUNTER_START" then
        activate(not S.isSecret(u) and u==3486 and here())
    elseif e=="ENCOUNTER_END" or e=="PLAYER_LEAVING_WORLD" or e=="PLAYER_ENTERING_WORLD" or e=="ZONE_CHANGED_NEW_AREA" then
        activate(false);B.prepare=true;B.retryAt=nil
    elseif e=="GROUP_ROSTER_UPDATE" or e=="UPDATE_BINDINGS" or e=="PLAYER_REGEN_ENABLED" then
        B.prepare=true
    elseif B.active and not S.isSecret(u) and type(u)=="string" then
        if e=="NAME_PLATE_UNIT_ADDED" and u:match("^nameplate%d%d?%d?$") then
            -- The unit may only become readable after the add event.
            if not plates[u] and read(UnitIsPlayer,u)~=true and read(UnitPlayerControlled,u)~=true then
                plates[u]=true
                plateHint(u)
            end
        elseif e=="NAME_PLATE_UNIT_REMOVED" then
            plates[u]=nil
            if u==firstPlate then pairAt,firstPlate=nil,nil end
        elseif e=="UNIT_COMBAT" and not S.isSecret(cast) and cast=="WOUND" and
            not S.isSecret(school) and (u=="player" or u:match("^raid%d%d?$")) then
            -- Damage amount is intentionally unused. In this encounter a new
            -- frost victim can signal a prison before any readable aura exists.
            local now=GetTime()
            if school==16 then
                if not frost[u] or now-frost[u]>frostGap then prisonAt=signal(now,prisonAt) end
                frost[u]=now
            elseif school==4 then
                if (not fireAt or now-fireAt>4) and (not waveAt or now-waveAt>9) then waveAt=signal(now,waveAt) end
                fireAt=now
            end
        elseif e=="UNIT_SPELLCAST_CHANNEL_START" and read(UnitCanAttack,"player",u)==true then
            local level,now=read(UnitLevel,u),GetTime()
            if level and level>0 and read(UnitIsPlayer,u)~=true and read(UnitPlayerControlled,u)~=true
                and (not windAt or now-windAt>5) then
                if not waveAt or now-waveAt>4.6 then waveAt=signal(now,waveAt) end
                windAt=now
            end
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

-- Compare a restricted selection only in the desktop reader. These labels
-- occupy unused pixels beside the six vitals columns or under the RGB grid
-- and the two empty roster slots. Only the native FontString sees UnitName.
local function makeLabels()
    local p=S.currentBridgeProfile
    if not p or not S.hud or p.gridPitch~=1 or p.topStrip then return end
    if p.width~=500 and (p.width~=668 or p.rosterColumns~=4) then return end
    local strip=CreateFrame("Frame",nil,S.hud)
    strip:Hide();strip:SetAllPoints(S.hud);strip:EnableMouse(false)
    strip.marks={}
    local fields={}
    for i=0,6 do
        local x,y
        if p.width==500 then x,y=446,p.nativeVitalsTop+8+10*i
        else x,y=(i<2 and 8+i*52 or 408+(i-2)*52),p.grid+10 end
        local slot=CreateFrame("Frame",nil,strip)
        slot:SetSize(52,10);slot:SetPoint("TOPLEFT",strip,"TOPLEFT",x,-y)
        slot:SetClipsChildren(true);slot:EnableMouse(false)
        local bg=slot:CreateTexture(nil,"BACKGROUND")
        bg:SetAllPoints(slot);bg:SetColorTexture(0,0,0,1)
        local mark=slot:CreateTexture(nil,"ARTWORK")
        mark:SetPoint("TOPLEFT");mark:SetSize(2,2);mark:SetColorTexture(1,1,1,1);strip.marks[i]=mark
        local f=slot:CreateFontString(nil,"OVERLAY")
        f:SetPoint("TOPLEFT",slot,"TOPLEFT",3,0);f:SetSize(180,10)
        f:SetJustifyH("LEFT");f:SetJustifyV("MIDDLE");f:SetShadowOffset(0,0)
        f:SetShadowColor(0,0,0,0);f:SetTextColor(1,1,1,1);f:SetWordWrap(false);f:SetNonSpaceWrap(false)
        fields[i]=f
    end
    for size=7,6,-1 do
        local fits=true
        for i=0,6 do
            local f=fields[i]
            if f:SetFont("Fonts\\ARIALN.TTF",size,"MONOCHROME")==false then fits=false end
            if i>0 then
                f:SetText(i==6 and "Elder Tangleclaw" or T.elderTargets[i][2])
                local width=f:GetStringWidth()
                if type(width)=="number" and width>47 then fits=false end
            end
        end
        if fits then strip.live=fields[0];return strip end
    end
end
local function stampLabels(tick,generation)
    if not labelStrip then return false end
    labelStrip.live:SetText("")
    local name=UnitName("target")
    labelStrip.live:SetText(name)
    for i=0,6 do
        local salt=math.floor(S.setupSession/256^(i%4))%256
        local clock=math.floor(tick/256^(i%4))%256
        labelStrip.marks[i]:SetVertexColor((19+32*i)/255,((generation*37+salt*13)%256)/255,
            ((clock*17+salt*29)%256)/255,1)
    end
    labelStrip:Show()
    return true
end

-- Offer a single checksummed selection request, even when there is a living
-- boss selected. The desktop still owns Auto target, class/role and input gates.
function B.offer(exists,dead,generation,tick)
    if B.prepare and not B.active and read(InCombatLockdown)==false and (not B.retryAt or GetTime()>=B.retryAt) then
        B.retryAt=GetTime()+2
        local enabled=here()
        B.prepare=not R.prepareElder(enabled)
        if enabled and labelStrip==nil and S.currentBridgeProfile then
            local ok,strip=pcall(makeLabels)
            labelStrip=ok and strip or false
        end
        if not B.prepare then B.retryAt=nil end
    end
    if not B.active or not T.playerInCombat() or read(IsInRaid)~=true then return end
    local role=read(UnitGroupRolesAssigned,"player")
    if role=="HEALER" or role=="TANK" then return end
    local key=R.elderKey()
    local now=GetTime()
    local entry=exists and creature("target")
    local current=T.elderPriority(entry)
    if entry and not current and entry~=259904 and entry~=267629 then return end
    local masked=exists and not entry
    if masked and (read(UnitIsPlayer,"target")==true or read(UnitPlayerControlled,"target")==true) then return end
    local stamped=false
    if masked and tick then
        local ok,value=pcall(stampLabels,tick,generation)
        stamped=ok and value
    elseif labelStrip then labelStrip:Hide() end
    if masked and not stamped then
        -- Surface a missing label panel in the recording without an action.
        if dead==false then return 0,0,0 end
        return
    end
    if exists and dead==false then
        if read(UnitCanAttack,"player","target")~=true then return end
        lastPriority,lastGeneration,lastSeen=current or (masked and 0 or nil),generation,now
        deadGeneration=nil
        followAt,hiddenLoss=nil,nil
        if current==1 then prisonAt=nil;waveAt=nil;offered=nil;return end
    elseif exists and dead~=true then return
    elseif deadGeneration~=generation and not recent(now,followAt) and (current or masked or not exists and lastPriority and
        (lastGeneration+1)%256==generation and now>=lastSeen and now-lastSeen<1.5) then
        deadGeneration,followAt,offered=generation,now,nil
        hiddenLoss=masked or (not exists and lastPriority==0)
    end
    local best=bestPlate()
    if recent(now,prisonAt) then best=1 end
    if dead==false and current and best and current<=best then best=nil end
    -- If plates are unavailable the boss's own successful summon gives the
    -- macro a short opportunity to resolve the wave, never a predicted timer.
    local reason=best or (recent(now,followAt) and 6) or
        (recent(now,waveAt) and now-waveAt>=.10 and (dead~=false or not current or current>2 and not next(plates)) and 7)
    local native=masked or hiddenLoss
    if not reason then
        offered=nil
        if masked then return 0,key or 0,0 end
        return
    end
    if not offered or reason<offered and offered<=5 then serial=serial%255+1;offered=reason end
    if native then return serial,key or 0,reason end
    if not key then return end
    return serial,key
end
