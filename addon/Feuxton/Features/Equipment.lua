-- Current main-hand evidence and one-shot use of a saved set after a spec switch.
local _,ns=...
local E={revision=1}
local wire=ns.wire.equipment
ns.features.Equipment=E
local function number(value,maximum)
    return not ns.state.isSecret(value) and type(value)=="number" and value>=0 and value==math.floor(value) and value<=(maximum or 2147483647) and value or nil
end
local function instantAPI()
    local S=ns.state
    local api=not S.isSecret(C_Item) and type(C_Item)=="table" and S.safeField(C_Item,"GetItemInfoInstant") or nil
    if not S.isSecret(api) and type(api)=="function"then return api end
    return not S.isSecret(GetItemInfoInstant) and type(GetItemInfoInstant)=="function" and GetItemInfoInstant or nil
end
local function advance()
    E.revision=E.revision%4294967295+1
end
local unresolved,noMatch,equipped,ready=1,2,3,4
local transitionSeconds=60
local maximumSetID=2147483647
local function specGroup(value)
    value=number(value,2)
    return (value==1 or value==2) and value or nil
end
local function apiField(api,name)
    local S=ns.state
    return not S.isSecret(api) and type(api)=="table" and S.safeField(api,name) or nil
end
function E.activeTalentGroup()
    local S=ns.state
    local modern=apiField(C_SpecializationInfo,"GetActiveSpecGroup")
    return specGroup(S.readableCall(modern)) or specGroup(S.readableCall(GetActiveTalentGroup))
end
local function observeActiveGroup(current,now)
    if not current or type(now)~="number" then return end
    local previous=E.group
    E.group=current
    -- A login or reload only establishes a baseline. Subsequent reads can
    -- witness the switch even when the talent event arrives before it commits.
    if not previous or previous==current then return end
    E.serial=(E.serial or 0)%4294967295+1
    E.transition={serial=E.serial,group=current,deadline=now+transitionSeconds,nextScan=now+0.6,bindingsDirty=true}
    if ns.markSetupDirty then ns.markSetupDirty() end
end
function E.talentGroupChanged()
    observeActiveGroup(E.activeTalentGroup(),ns.state.readableCall(GetTime))
end
function E.observeTalentGroup(group,branch)
    observeActiveGroup(group,ns.state.readableCall(GetTime))
    local t=E.transition
    if not t or group~=t.group or not branch then return end
    if t.name and t.name~=branch then t.retired=true end
    t.name=t.name or branch
end
function E.needsTalentScan()
    local t=E.transition
    if not t or t.name or t.retired then return false end
    local now=ns.state.readableCall(GetTime)
    if type(now)~="number" or now<t.nextScan or now>t.deadline then return false end
    t.nextScan=now+0.75
    return true
end
local function equipmentSetInfo(id)
    local S=ns.state
    local read=apiField(C_EquipmentSet,"GetEquipmentSetInfo")
    if type(read)~="function" then return end
    local ok,name,_,actualID,isEquipped=pcall(read,id)
    if ok and not S.isSecret(name) and type(name)=="string" and name~=""
        and number(actualID,maximumSetID)==id and not S.isSecret(isEquipped) and type(isEquipped)=="boolean" then
        return name,isEquipped
    end
end
local function findEquipmentSet(branch)
    local S=ns.state
    local ids=S.readableCall(apiField(C_EquipmentSet,"GetEquipmentSetIDs"))
    if type(ids)~="table" or #ids>64 then return end
    local exact,folded,spelling,ambiguous
    local lower=branch:lower()
    for _,value in ipairs(ids) do
        local id=number(value,maximumSetID)
        local name=id and equipmentSetInfo(id)
        if not name then return end
        if name==branch then
            if exact and exact~=id then return nil,nil,false end
            exact=id
        else
            local comparison=S.readableCall(strcmputf8i,name,branch)
            if comparison==0 or comparison==nil and name:lower()==lower then
                if folded and folded~=id then ambiguous=true end
                folded,spelling=id,name
            end
        end
    end
    if exact then return exact,branch,true end
    if folded and not ambiguous then return folded,spelling,true end
    return nil,nil,false
end
local function gearAvailable(id)
    local S=ns.state
    local canUse=apiField(C_EquipmentSet,"CanUseEquipmentSets")
    local locked=apiField(C_EquipmentSet,"EquipmentSetContainsLockedItems")
    return (not canUse or S.readableCall(canUse)==true) and (not locked or S.readableCall(locked,id)==false)
end
local function currentEquipmentSet(t)
    local S=ns.state
    local lookup=apiField(C_EquipmentSet,"GetEquipmentSetID")
    if type(lookup)~="function" then return end
    local ok,id=pcall(lookup,t.setName)
    if not ok or S.isSecret(id) then return end
    if id~=t.setID then return nil,false end
    local name,isEquipped=equipmentSetInfo(t.setID)
    if not name then return end
    if name~=t.setName then return nil,false end
    return isEquipped,true
end
local function observedNil(api,...)
    if type(api)~="function" then return false end
    local ok,value=pcall(api,...)
    return ok and not ns.state.isSecret(value) and value==nil
end
local function managedBinding(t)
    local S=ns.state;local managed=S.managedSpells
    if not managed or not managed.available() then return end
    E.buttons=E.buttons or {}
    local identity=t.setID..":"..t.setName
    local entry=E.buttons[identity]
    if not entry then
        -- An old capture may still refer to a previous set. Never retarget
        -- that set's auxiliary key or let its button arm for another set.
        if (E.buttonCount or 0)>=#ns.wire.managedKeys.auxiliary then return end
        E.buttonCount=(E.buttonCount or 0)+1
        local buttonName="FeuxtonEquipmentSet"..E.buttonCount
        local button=CreateFrame("Button",buttonName,UIParent,"SecureActionButtonTemplate")
        entry={name=buttonName,family="equipment."..E.buttonCount}
        E.buttons[identity]=entry
        button:SetSize(1,1);button:SetPoint("TOPLEFT",UIParent,"TOPLEFT",-10000,10000);button:SetAlpha(0)
        button:RegisterForClicks("AnyDown","AnyUp");button:SetAttribute("useOnKeyDown",true)
        button:SetAttribute("equipmentset",t.setName)
        button:SetScript("PreClick",function(self,_,down)
            if S.readableCall(InCombatLockdown)~=false then return end
            self:SetAttribute("type",nil)
            local current=E.transition;local now=S.readableCall(GetTime)
            if not down or not current or current.button~=entry or current.retired or current.attempted
                or type(now)~="number" or now>current.deadline or E.activeTalentGroup()~=current.group
                or not managed.auxiliaryCurrent(entry.family,entry.name,current.key)
                or S.readableCall(UnitIsDeadOrGhost,"player")~=false or not observedNil(GetCurrentKeyBoardFocus)
                or not observedNil(UnitCastingInfo,"player") or not observedNil(UnitChannelInfo,"player") then return end
            local isEquipped,matched=currentEquipmentSet(current)
            if matched~=true or isEquipped~=false or not gearAvailable(current.setID) then return end
            current.attempted=true
            self:SetAttribute("type","equipmentset")
        end)
        button:SetScript("PostClick",function(self)
            if S.readableCall(InCombatLockdown)==false then self:SetAttribute("type",nil) end
        end)
    end
    local key=managed.claimAuxiliaryBinding(entry.family,entry.name)
    return key and entry or nil,key
end
local function transitionObservation(t,now)
    local S=ns.state
    if t.retired then return noMatch,0,0 end
    if not t.name or E.activeTalentGroup()~=t.group or S.readableCall(InCombatLockdown)~=false then return unresolved,0,0 end
    if not t.setID then
        local id,name,found=findEquipmentSet(t.name)
        if found==false then t.retired=true;return noMatch,0,0 end
        if not id then return unresolved,0,0 end
        t.setID,t.setName=id,name
    end
    local isEquipped,matched=currentEquipmentSet(t)
    if matched==false or t.confirmed and isEquipped==false then
        t.retired=true
        return noMatch,0,0
    end
    if matched~=true then return unresolved,0,0 end
    if isEquipped then t.confirmed=true;return equipped,t.setID,0 end
    if t.attempted or not gearAvailable(t.setID) then return unresolved,0,0 end
    local managed=S.managedSpells
    if not managed then return unresolved,0,0 end
    local currentPlayer=t.player and managed.equipmentSetBindingCurrent(t.player,t.setID,t.setName)
    local currentManaged=t.button and managed.auxiliaryCurrent(t.button.family,t.button.name,t.key)
    if t.bindingsDirty or not currentPlayer and not currentManaged and now>=(t.nextBindingScan or 0) then
        t.bindingsDirty=false
        t.nextBindingScan=now+0.75
        t.player=managed.findEquipmentSetBinding(t.setID,t.setName)
        t.button,t.key=nil,nil
        if not t.player then t.button,t.key=managedBinding(t) end
        currentPlayer=t.player~=nil
        currentManaged=t.button~=nil
    end
    local key=currentPlayer and t.player.key or currentManaged and t.key
    local code=key and S.compactBindingCode(key) or 0
    if code==0 then return unresolved,0,0 end
    return ready,t.setID,code
end
function E.observe()
    local S=ns.state;local state,id,classID,subclassID=0,0,wire.unknownClass,wire.unknownClass
    if not S.isSecret(GetInventoryItemID) and type(GetInventoryItemID)=="function"then
        local ok,value=pcall(GetInventoryItemID,"player",16)
        if ok and not S.isSecret(value)then
            if value==nil then state=1
            else
                local observed=number(value)
                if observed and observed>0 then
                    state=2;id=observed
                    local api=instantAPI()
                    if api then
                        local values={pcall(api,id)}
                        if values[1]==true and number(values[2])==id then
                            local c,s=number(values[7],wire.unknownClass-1),number(values[8],wire.unknownClass-1)
                            if c~=nil and s~=nil then classID,subclassID=c,s end
                        end
                    end
                end
            end
        end
    end
    -- These previous values only detect changes. They never fill missing reads.
    if state~=0 then
        if E.lastState~=nil and (E.lastState~=state or E.lastItem~=id)then advance()end
        E.lastState,E.lastItem=state,id
    end
    return state,id,classID,subclassID
end
function E.packet(tick,now)
    local S=ns.state;local state,id,classID,subclassID=E.observe()
    if now and now>=(E.nextGroupPoll or 0) then
        E.nextGroupPoll=now+0.25
        observeActiveGroup(E.activeTalentGroup(),now)
    end
    local controls,key=0,""
    local F=ns.features.Fishing
    if state==2 and classID==2 and subclassID==20 and F then controls,key=F.controlsObservation() end
    assert(#key<=wire.keyLimit,"fishing controls key capacity")
    local packet=ns.wire.schemas.equipment..wire.prefix(S.bytes,{
        session=S.setupSession,tick=tick,state=state,itemID=id,classID=classID,subclassID=subclassID,
        revision=E.revision,controls=controls,keyLength=#key
    })..key
    local t=E.transition
    if t then
        if not now or now>t.deadline then E.transition=nil
        else
            local status,setID,binding=transitionObservation(t,now)
            local extended=packet..wire.transition(S.bytes,{
                serial=t.serial,group=t.group,status=status,setID=setID,binding=binding
            })
            return extended..S.bytes(S.adler32(extended),4),packet
        end
    end
    return packet..S.bytes(S.adler32(packet),4)
end
local events=CreateFrame("Frame");E.events=events
for _,event in ipairs({"PLAYER_EQUIPMENT_CHANGED","PLAYER_ENTERING_WORLD","UPDATE_BINDINGS","ACTIONBAR_SLOT_CHANGED","ACTIONBAR_PAGE_CHANGED"})do
    pcall(events.RegisterEvent,events,event)
end
events:SetScript("OnEvent",function(_,event,slot)
    if event=="PLAYER_EQUIPMENT_CHANGED" or event=="PLAYER_ENTERING_WORLD" then
        local knownSlot=number(slot,255)
        if event=="PLAYER_ENTERING_WORLD" or knownSlot==nil or knownSlot==16 then advance();E.lastState,E.lastItem=nil,nil end
    elseif E.transition then E.transition.bindingsDirty=true end
end)
