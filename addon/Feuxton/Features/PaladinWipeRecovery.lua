-- HHPD offers only. The desktop owns the opt-in, emergency decision and input.
-- Neither the current target nor the Paladin's self-only BoP binding is used.
local _,ns=...
local S,G=ns.state,ns.features.GroupContext
local W={}
ns.features.PaladinWipeRecovery=W
local ARM,DISARM,INTERVENE,PROTECT=1,2,3,4
local buttons,keys={},{}
local names={"Arm","Disarm","Intervene","Protect"}
local classes={PRIEST=true,SHAMAN=true,PALADIN=true,DRUID=true}
local protectionRanks={10278,5599,1022}
local pending,armed,nextScan=nil,nil,0
local pool=ns.wire.managedKeys.spellOverflow
for i=#pool,1,-1 do keys[#keys+1]=pool[i] end

local function read(fn,...) return S.readableCall(fn,...) end
local function observedNil(fn,...)
    local ok,value=pcall(fn,...)
    return ok and not S.isSecret(value) and value==nil
end
local function inInstance()
    local inside,kind=G.readPair(IsInInstance)
    if inside.value~=true or kind.value~="party" and kind.value~="raid" then return end
    local map=G.read(GetInstanceInfo,8).value
    if type(map)=="number" and map>0 then return map end
end
local function assignedTank()
    return read(UnitGroupRolesAssigned,"player")=="TANK" or read(GetPartyAssignment,"MAINTANK","player")==true
end
local function identity(unit)
    if read(UnitExists,unit)~=true or read(UnitIsPlayer,unit)~=true or read(UnitIsConnected,unit)~=true then return end
    local guid=read(UnitGUID,unit)
    if type(guid)=="string" and guid:match("^Player%-%d+%-%x+$") then return guid end
end
local function recipientRole(unit,class)
    local role=read(UnitGroupRolesAssigned,unit)
    if classes[class] and read(GetPartyAssignment,"MAINTANK",unit)==false
        and (role=="HEALER" or role=="DAMAGER" or role=="NONE") then return role end
end
local function learned(id)
    return read(S.bookAPI.IsSpellKnown or IsSpellKnown,id)
end
local function protectionRank()
    for _,id in ipairs(protectionRanks) do
        local known=learned(id)
        if known==true then return id end
        if known~=false then return end
    end
end
local function matches(group)
    return group and group.session==S.setupSession and group.map==inInstance()
        and read(IsInRaid)==group.raid and read(GetNumGroupMembers)==group.count
        and identity("player")==group.self and assignedTank()
end
-- Freeze a complete roster outside combat. Raid tokens include the player.
-- A missing, secret, duplicated or disconnected slot never counts as a death.
local function roster()
    local raid,count,map,self=read(IsInRaid),read(GetNumGroupMembers),inInstance(),identity("player")
    if type(raid)~="boolean" or type(count)~="number" or count<3 or count>(raid and 40 or 5)
        or count~=math.floor(count) or not map or not self or not assignedTank() then return end
    local group={raid=raid,count=count,map=map,self=self,session=S.setupSession,members={}}
    local seen,eligible={},false
    if not raid then seen[self]=true end
    for i=1,raid and count or count-1 do
        local unit=(raid and "raid" or "party")..i
        local guid=identity(unit)
        if not guid or seen[guid] or read(UnitIsUnit,unit,"player")~=(guid==self)
            or read(UnitIsDeadOrGhost,unit)~=false then return end
        seen[guid]=true
        if guid~=self then
            local class=G.read(UnitClass,2,unit).value
            if G.classID(class)==0 then return end
            local role=recipientRole(unit,class)
            if role then eligible=true end
            table.insert(group.members,{unit=unit,code=raid and 10+i or i,guid=guid,class=class,role=role})
        else group.playerUnit=unit end
    end
    if not seen[self] or not eligible then return end
    group[INTERVENE]=learned(19752)==true and 19752 or nil
    group[PROTECT]=protectionRank()
    if group[INTERVENE] or group[PROTECT] then return group end
end
local function sameSetup(previous,fresh)
    if not previous or not fresh or previous.session~=fresh.session or previous.map~=fresh.map
        or previous.raid~=fresh.raid or previous.count~=fresh.count or previous.self~=fresh.self
        or previous.playerUnit~=fresh.playerUnit or #previous.members~=#fresh.members
        or previous[INTERVENE]~=fresh[INTERVENE] or previous[PROTECT]~=fresh[PROTECT] then return false end
    for i,m in ipairs(fresh.members) do
        local old=previous.members[i]
        if not old or m.unit~=old.unit or m.guid~=old.guid or m.class~=old.class or m.role~=old.role then return false end
    end
    return true
end
local pools={keys}
local function available(kind,except)
    return S.managedSpells.previewAuxiliaryBinding("paladin.recovery."..kind,"FeuxtonRescue"..names[kind],pools,except)
end
-- Never consume the only free key just to request setup. At least one
-- learned rescue must be able to obtain its own distinct binding as well.
local function capacity(group)
    local arm=available(ARM)
    if not arm then return false end
    return group[INTERVENE] and available(INTERVENE,arm) or group[PROTECT] and available(PROTECT,arm)
end
local function current(b)
    return b and b.key and S.managedSpells.auxiliaryCurrent(b.family,b.name,b.key)
end
local function claim(kind,click)
    local entry=buttons[kind]
    if not entry then
        local name="FeuxtonRescue"..names[kind]
        local frame=CreateFrame("Button",name,UIParent,not click and "SecureActionButtonTemplate,SecureHandlerBaseTemplate" or nil)
        entry={family="paladin.recovery."..kind,name=name,frame=frame}
        buttons[kind]=entry
        frame:SetSize(1,1);frame:SetPoint("TOPLEFT",UIParent,"TOPLEFT",-10000,10000);frame:SetAlpha(0)
        if click then
            frame:RegisterForClicks("AnyDown")
            frame:SetScript("OnClick",function() click(kind) end)
        else
            frame:RegisterForClicks("AnyDown","AnyUp");frame:SetAttribute("useOnKeyDown",true)
            -- Recheck the collapse on the secure click as well. No fallback
            -- to the current target if a player revived or the ally died.
            SecureHandlerWrapScript(frame,"OnClick",frame,[[
                self:SetAttribute("type",nil)
                self:SetAttribute("macrotext",nil)
                local n=self:GetAttribute("rescue-count")
                if not n or SecureCmdOptionParse("[combat,@player,help,nodead]1;0")~="1" then return end
                local macro
                for i=1,n do
                    if SecureCmdOptionParse(self:GetAttribute("dead-"..i))~="1" then
                        if macro then return end
                        macro=self:GetAttribute("save-"..i)
                        if not macro then return end
                    end
                end
                if macro then
                    self:SetAttribute("macrotext",macro)
                    self:SetAttribute("type","macro")
                end
            ]])
        end
    end
    if not current(entry) then entry.key=S.managedSpells.claimAuxiliaryBinding(entry.family,entry.name,pools) end
    if current(entry) then return entry end
end
local function reset()
    pending=nil
    if not armed then return end
    armed.invalid=true
    if read(InCombatLockdown)~=false then return end
    for kind=INTERVENE,PROTECT do
        local b=buttons[kind]
        if b then
            b.frame:SetAttribute("rescue-count",nil)
            b.frame:SetAttribute("type",nil)
            b.frame:SetAttribute("macrotext",nil)
        end
    end
    armed=nil
end
local function prepare(group,kind)
    local id=group[kind]
    if not id then return end
    local name=S.safeField(read(S.spellAPI.GetSpellInfo,id),"name")
    if type(name)~="string" or name=="" or name:find("[%c%[%]();]") then return end
    local b=claim(kind)
    if not b then return end
    local clause=group.raid and "group:raid" or "group:party"
    for i,m in ipairs(group.members) do
        b.frame:SetAttribute("dead-"..i,"[@"..m.unit..",exists,dead]1;0")
        local allowed=m.role and (kind==PROTECT or m.role=="HEALER")
        b.frame:SetAttribute("save-"..i,allowed and ("/cast [combat,"..clause..",@"..m.unit..",exists,help,nodead] "..name) or nil)
    end
    b.frame:SetAttribute("rescue-count",#group.members)
    group[kind]=id
    return true
end
local function safeControl()
    return read(InCombatLockdown)==false and read(UnitAffectingCombat,"player")==false
        and read(UnitIsDeadOrGhost,"player")==false and G.read(UnitClass,2,"player").value=="PALADIN"
        and observedNil(GetCurrentKeyBoardFocus) and observedNil(UnitCastingInfo,"player") and observedNil(UnitChannelInfo,"player")
end
local function control(kind)
    local p,now=pending,read(GetTime)
    pending=nil
    if not p or p.kind~=kind or not current(buttons[kind]) or not S.bindingsValid or not safeControl()
        or type(now)~="number" or now<p.at or now-p.at>.75 or not matches(p.group) then return end
    if kind==DISARM then reset();return end
    if armed then return end
    local fresh=roster()
    if not sameSetup(p.group,fresh) then return end
    armed=fresh
    for action=INTERVENE,PROTECT do if not prepare(fresh,action) then fresh[action]=nil end end
    if not fresh[INTERVENE] and not fresh[PROTECT] then reset() end
end
-- An offer is not permission to cast. A readable cooldown can rule it
-- out here, but the desktop always requires the matching native dial.
local function candidate(id,unit,now)
    if not id or learned(id)~=true then return false end
    local api=S.spellAPI
    local cd=read(api.GetSpellCooldown,id)
    local start,duration=S.safeField(cd,"startTime"),S.safeField(cd,"duration")
    local enabled=S.safeField(cd,"isEnabled")
    if enabled==false or enabled==0 then return false end
    if type(start)=="number" and type(duration)=="number" and
        not (start>=0 and duration>=0 and start+duration<=now) then return false end
    local usable,short=G.readPair(api.IsSpellUsable or IsUsableSpell,id)
    local range=read(api.IsSpellInRange,id,unit)
    return usable.value==true and short.value==false and (range==true or range==1)
end
local function clearForbearance(unit)
    local query=C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    for i=1,40 do
        local ok,aura=pcall(query,unit,i,"HARMFUL")
        if not ok or S.isSecret(aura) then return false end
        if aura==nil then return true end
        local id=S.safeField(aura,"spellId")
        if type(id)~="number" or id==25771 then return false end
    end
    return false
end
-- Shared spell and identity checks. Healer protection has a separate
-- slot-specific binding and cannot arm or issue a wipe command.
W.playerIdentity=identity
W.protectionRank=protectionRank
function W.canProtectHealer(id,unit,now)
    if protectionRank()~=id or not candidate(id,unit,now) or not clearForbearance(unit) then return false end
    local query=C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    for i=1,40 do
        local ok,aura=pcall(query,unit,i,"HELPFUL")
        if not ok or S.isSecret(aura) then return false end
        if aura==nil then return true end
        local existing=S.safeField(aura,"spellId")
        if type(existing)~="number" or existing==10278 or existing==5599 or existing==1022 then return false end
    end
    return false
end
local function survivor(group)
    if not matches(group) or group.playerUnit and identity(group.playerUnit)~=group.self then return end
    local ally
    for _,m in ipairs(group.members) do
        if identity(m.unit)~=m.guid or read(UnitIsUnit,m.unit,"player")~=false then return end
        local dead=read(UnitIsDeadOrGhost,m.unit)
        if dead==false then
            if ally or not m.role then return end
            ally=m
        elseif dead~=true or m.class=="HUNTER" and read(UnitIsFeignDeath,m.unit)~=false then return end
    end
    if ally and G.read(UnitClass,2,ally.unit).value==ally.class and recipientRole(ally.unit,ally.class)==ally.role
        and read(UnitCanAssist,"player",ally.unit)==true and read(UnitIsVisible,ally.unit)==true
        and read(UnitAffectingCombat,ally.unit)==true then return ally end
end
local function bindingCode(kind)
    local b=buttons[kind]
    if not current(b) then return end
    local code=S.compactBindingCode(b.key)
    if code>0 and code<=65535 then return code end
end
local function offer(kind,group,ally,alternate)
    local code=bindingCode(kind)
    if not code then return end
    return string.char(kind,group.count,ally and group.count-2 or 0,ally and ally.code or 0)
        ..S.bytes(code,2)..S.bytes(ally and S.adler32(ally.guid) or 0,4)..S.bytes(alternate or 0,2)
end
function W.offer(instance)
    if instance~=2 and instance~=4 then reset();return end
    if not S.bindingsValid or type(SecureHandlerWrapScript)~="function" then pending=nil;return end
    local combat=G.player("combat").value
    if combat~=false then
        pending=nil
        if not armed or armed.invalid or combat~=true or read(InCombatLockdown)~=true
            or read(UnitIsDeadOrGhost,"player")~=false then return end
        local ally=survivor(armed)
        if not ally then return end
        local now=read(GetTime)
        if type(now)~="number" then return end
        -- The two commands are bound to the very same survivor. Preserve
        -- the fallback when only the desktop can see a running DI cooldown.
        local protection
        if armed[PROTECT] and S.spellUseCode("paladin.blessingProtection")~=1
            and candidate(armed[PROTECT],ally.unit,now) and clearForbearance(ally.unit) then
            protection=bindingCode(PROTECT)
        end
        if ally.role=="HEALER" and current(buttons[INTERVENE]) and candidate(armed[INTERVENE],ally.unit,now) then
            local count=read(C_Item and C_Item.GetItemCount or GetItemCount,17033,false,false,false,false)
            if type(count)=="number" and count>=1 then return offer(INTERVENE,armed,ally,protection) end
        end
        if protection then return offer(PROTECT,armed,ally) end
        return
    end
    local now=read(GetTime)
    if type(now)~="number" then pending=nil;return end
    if now>=nextScan then
        nextScan=now+.4
        pending=nil
        if read(InCombatLockdown)~=false then return end
        if armed and (armed.invalid or not matches(armed)) then reset() end
        if not safeControl() then return end
        local group=armed or roster()
        local kind=armed and DISARM or ARM
        if group and (armed or capacity(group)) and claim(kind,control) then pending={group=group,at=now,kind=kind} end
    end
    if pending and now>=pending.at and now-pending.at<=.75 then return offer(pending.kind,pending.group) end
end
local events=CreateFrame("Frame")
events:RegisterEvent("PLAYER_LEAVING_WORLD")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:SetScript("OnEvent",function(_,event)
    -- Status notifications can arrive between the out-of-combat offer
    -- and its click. Keep the original (never extended) deadline only if
    -- a complete new scan agrees. The click still scans independently.
    if event=="GROUP_ROSTER_UPDATE" and not armed and pending and pending.kind==ARM then
        local now=read(GetTime)
        if type(now)=="number" and now>=pending.at and now-pending.at<=.75
            and S.bindingsValid and safeControl() and current(buttons[ARM])
            and sameSetup(pending.group,roster()) then return end
    end
    pending=nil
    if event=="GROUP_ROSTER_UPDATE" and armed and matches(armed)
        and (not armed.playerUnit or identity(armed.playerUnit)==armed.self) then
        -- A roster notification by itself need not change any unit. Keep
        -- the prepared slots through ordinary party status updates, but
        -- invalidate them for the rest of the pull if a slot changes.
        for _,m in ipairs(armed.members) do
            if identity(m.unit)~=m.guid or recipientRole(m.unit,m.class)~=m.role then reset();return end
        end
        return
    end
    reset()
end)
