-- Shared pet commands and explicit learned pet abilities. Observation never
-- changes an autocast flag. The Hunter has separate secure on/off commands.
local _,ns=...
local P={key="warlock.petAttack",name="Feuxton Pet Attack"}
ns.features.PetSupport=P
P.sacrificeIDs={[7812]=true,[19438]=true,[19440]=true,[19441]=true,[19442]=true,[19443]=true}
local function integer(value,low,high)
    local S=ns.state
    return not S.isSecret(value) and type(value)=="number" and value==math.floor(value) and value>=low and value<=high
end
function P.identity(maxBytes)
    local S=ns.state;local value=S.readableCall(UnitGUID,"pet")
    return type(value)=="string" and #value>0 and #value<=(maxBytes or 40) and not value:find("[^!-~]") and value or nil
end
-- GetPetActionInfo supplies the actual learned pet action, including its rank.
-- A missing/secret identity or incomplete scan cannot certify an absent skill.
function P.sacrificeAction()
    local S=ns.state;local identity=P.identity()
    if S.readableCall(UnitExists,"pet")==false then return nil,true,nil end
    if not identity or type(GetPetActionInfo)~="function" then return nil,false,identity end
    for slot=1,10 do
        local ok,name,texture,isToken,active,autoAllowed,autoEnabled,id=pcall(GetPetActionInfo,slot)
        if not ok or S.isSecret(name) or S.isSecret(id) or S.isSecret(isToken) then return nil,false,identity end
        if integer(id,1,2147483647) and P.sacrificeIDs[id] then
            local info=S.readableCall(S.spellAPI.GetSpellInfo,id)
            if isToken~=true and name=="Sacrifice" and S.safeField(info,"name")=="Sacrifice" then
                return {id=id,name=name,slot=slot,identity=identity},true,identity
            end
        end
    end
    return nil,true,identity
end
function P.abilityCandidate()
    local action=P.sacrificeAction()
    return action and {id=action.id,name="Sacrifice",unit="player",petAbility=true,petActionSlot=action.slot,petIdentity=action.identity} or nil
end
-- Only a real non-token pet bar spell can enter this allowlist. Do not
-- derive a macro from an arbitrary spell, player action, or localized token.
local hunterKinds={
    Dash=1,Dive=1,Growl=2,
    Bite=3,Claw=3,Rake=3,Gore=3,Smack=3,["Scorpid Poison"]=3,
    ["Lightning Breath"]=3,["Poison Spit"]=3,
}
local ranged={["Lightning Breath"]=true,["Poison Spit"]=true}
local function flag(value)
    if ns.state.isSecret(value) then return nil end
    if value==true or value==1 then return true end
    if value==false or value==0 then return false end
    return nil
end
local function hunterAction(slot,identity)
    local S=ns.state
    if not identity or type(GetPetActionInfo)~="function" or not integer(slot,1,10) then return nil end
    local ok,name,_,token,_,allowed,enabled,id,checksRange,inRange=pcall(GetPetActionInfo,slot)
    -- Forever returns nil for isToken on real spells (including Growl 14917).
    -- Require the actual bar name AND rank ID, never a token or a hidden flag.
    -- A partial scan could lose Growl and falsely release its Focus reserve.
    if not ok or S.isSecret(name) then return nil,true end
    if type(name)~="string" or not hunterKinds[name] then return nil end
    if S.isSecret(token) or token~=nil and flag(token)~=false
        or not integer(id,1,2147483647) then return nil,true end
    local info=S.readableCall(S.spellAPI.GetSpellInfo,id)
    if S.safeField(info,"name")~=name or S.safeField(info,"spellID")~=id then return nil,true end
    local capable=flag(allowed)
    -- Unknown autocast capability must not look like a manual-only skill.
    local auto
    if capable==true then auto=flag(enabled) end
    -- Prefer the pet bar's own range result, including an explicit negative.
    local range
    if hunterKinds[name]~=1 and flag(checksRange)==true then range=flag(inRange) end
    return {identity=identity,slot=slot,name=name,id=id,kind=hunterKinds[name],inRange=range,
        melee=hunterKinds[name]~=1 and not ranged[name],allowed=capable~=false,auto=auto}
end
function P.current(entry,petAction)
    if entry and entry.hunterPet=="feed" then return ns.features.HunterFeeding.current(entry) end
    if entry and entry.hunterPet then
        local row=petAction or hunterAction(entry.petActionSlot,P.identity(64))
        return row~=nil and row.slot==entry.petActionSlot and row.id==entry.id
            and row.name==entry.name and row.identity==entry.petIdentity
    end
    local action=P.sacrificeAction()
    return entry and action and entry.petAbility==true and entry.id==action.id
        and entry.petActionSlot==action.slot and entry.petIdentity==action.identity or false
end

local function petFamily(name,operation)
    return "Feuxton Pet "..operation.." "..name
end
function P.hunterMacro(candidate)
    if candidate.hunterPet=="feed" then return ns.features.HunterFeeding.macro(candidate) end
    if not hunterKinds[candidate.name] then return nil end
    if candidate.hunterPet=="target" and hunterKinds[candidate.name]~=1 then
        return "/cast [combat,@target,harm,nodead] "..candidate.name
    end
    if candidate.hunterPet=="off" then return "/petautocastoff "..candidate.name end
    if candidate.hunterPet=="on" then return "/petautocaston "..candidate.name end
    return nil
end
local function hunterBar()
    local S=ns.state
    local rows,seen={},{}
    if S.readableCall(UnitExists,"pet")~=true or S.readableCall(UnitIsDeadOrGhost,"pet")~=false then return rows end
    local identity=P.identity(64)
    if not identity then return rows end
    for slot=1,10 do
        local row,incomplete=hunterAction(slot,identity)
        if incomplete then return {} end
        if row then
            -- Never conflate a duplicate bar entry with another rank or key.
            if seen[row.name] or #rows>=4 then return {} end
            seen[row.name]=true;rows[#rows+1]=row
        end
    end
    return rows
end
function P.hunterCandidates(candidates)
    local M=ns.state.managedSpells
    local function append(row,operation)
        candidates[#candidates+1]={id=row.id,name=row.name,unit=row.kind==1 and "pet" or "target",
            managedName=petFamily(row.name,operation),hunterPet=operation,petAbility=operation=="cast",
            petActionSlot=row.slot,petIdentity=row.identity,explicit=true}
    end
    local rows=hunterBar()
    -- A player could already own a pending restore from a previous session.
    -- If keys are scarce, give every restoration route first claim.
    for _,row in ipairs(rows) do
        if row.allowed then append(row,"on") end
    end
    for _,row in ipairs(rows) do
        if not M.petActionKey(row.slot) then append(row,"cast") end
        if row.allowed then append(row,"off") end
    end
    -- These optional routes follow every ordinary cast and restoration
    -- binding. Prefer a directed Growl if only one spare shortcut remains.
    for kind=2,3 do
        for _,row in ipairs(rows) do
            if row.kind==kind then append(row,"target") end
        end
    end
    return candidates
end
local function petCode(row,operation)
    local S=ns.state;local M=S.managedSpells
    if not S.bindingsValid or M.deliveryClass~="HUNTER" then return 0 end
    if operation=="cast" then
        local key=M.petActionKey(row.slot)
        if key then return S.compactBindingCode(key) end
    end
    local entry=M.entries["HUNTER:"..petFamily(row.name,operation)]
    if entry and entry.hunterPet==operation and M.current(entry,row) then
        if operation=="target" then
            local button=entry.button
            if entry.petAbility or not button or S.readableCall(button.GetAttribute,button,"type")~="macro"
                or S.readableCall(button.GetAttribute,button,"macrotext")~=P.hunterMacro(entry) then return 0 end
        end
        return S.compactBindingCode(entry.key)
    end
    return 0
end
local function petRange(id)
    local S=ns.state;local book=S.bookAPI
    local pet=S.safeField(S.safeField(Enum,"SpellBookSpellBank"),"Pet")
    if type(pet)=="number" and type(book.FindSpellBookSlotForSpell)=="function" and type(book.IsSpellBookItemInRange)=="function" then
        local ok,slot,bank=pcall(book.FindSpellBookSlotForSpell,id,false,true,false,false)
        if ok and integer(slot,1,2048) and not S.isSecret(bank) and bank==pet and
                S.safeField(S.readableCall(book.GetSpellBookItemInfo,slot,bank),"spellID")==id then
            local value=flag(S.readableCall(book.IsSpellBookItemInRange,slot,bank,"target"))
            if value~=nil then return value end
        end
    end
    -- Numeric ID comes only from the verified pet bar, never a player spell
    -- with the same name or the distance from the Hunter to the target.
    return flag(S.readableCall(S.spellAPI.IsSpellInRange,id,"target"))
end
-- Only a single fixed, readable Focus cost is a live quote. Nil, secret
-- or ambiguous values stay unknown. The native vitals footer owns pet power.
local function focusCost(id)
    local S=ns.state
    local costs=S.readableCall(S.spellAPI.GetSpellPowerCost or GetSpellPowerCost,id)
    if type(costs)~="table" or #costs~=1 then return end
    local entry=costs[1]
    if S.safeField(entry,"type")~=2 then return end
    local cost=entry.cost
    if not integer(cost,0,254) then return end
    local minimum,rate,alternate=entry.minCost,entry.costPerSec,entry.costPerSecond
    if S.isSecret(minimum) or S.isSecret(rate) or S.isSecret(alternate)
        or minimum~=nil and not integer(minimum,0,cost)
        or rate~=nil and rate~=0 or alternate~=nil and alternate~=0 then return end
    return cost
end
local function cooldownReady(start,duration,enabled)
    local S=ns.state
    if S.isSecret(start) or S.isSecret(duration) or flag(enabled)~=true then return false end
    return type(start)=="number" and start>=0 and start<math.huge and type(duration)=="number"
        and duration>=0 and duration<math.huge and (duration==0 or start+duration<=GetTime())
end
local function reviveRow()
    local S=ns.state;local api=S.spellAPI;local id=982
    local known=S.readableCall(S.bookAPI.IsSpellKnown,id)
    if type(known)~="boolean" then known=S.readableCall(IsSpellKnown,id) end
    if known~=true then return nil end
    local M=S.managedSpells
    local entry=S.bindingsValid and M.deliveryClass=="HUNTER" and M.delivery("HUNTER","Revive Pet")
    local key=entry and entry.id==id and S.compactBindingCode(entry.key) or 0
    local cd=S.readableCall(api.GetSpellCooldown,id)
    local usable,mana=ns.features.RangeTracking.readUsability(api.IsSpellUsable or IsUsableSpell,id)
    local ready=key>0 and usable.value==true and mana.value==false and
        cooldownReady(S.safeField(cd,"startTime"),S.safeField(cd,"duration"),S.safeField(cd,"isEnabled"))
    return {slot=0,kind=4,id=id,ready=ready,allowed=false,melee=false,key=key,off=0,on=0}
end
function P.hunterRows(dead,directed)
    local S=ns.state
    if S.isSecret(dead) or type(dead)~="boolean" or S.isSecret(directed)
        or directed~=nil and type(directed)~="boolean" or dead and directed then return {} end
    if dead then
        if S.readableCall(UnitExists,"pet")~=true or S.readableCall(UnitIsDeadOrGhost,"pet")~=true then return {} end
        local row=reviveRow()
        return row and {row} or {}
    end
    local rows=hunterBar()
    if #rows==0 then return rows end
    local enabled=type(GetPetActionsUsable)~="function" or flag(S.readableCall(GetPetActionsUsable))==true
    local target=S.readableCall(UnitExists,"target")==true and S.readableCall(UnitCanAttack,"player","target")==true
        and S.readableCall(UnitIsDeadOrGhost,"target")==false
    if directed and not target then return {} end
    for _,row in ipairs(rows) do
        -- A pet-bar key can act on the pet's previous target. With no
        -- comparable pet target, keep all rows (including the Growl reserve)
        -- but expose only commands explicitly pinned to the selected enemy.
        if directed then row.key=row.kind~=1 and petCode(row,"target") or 0
        else row.key=petCode(row,"cast") end
        if target then row.focusCost=S.readableCall(focusCost,row.id) end
        local configuration=row.allowed and (not directed or row.kind~=1)
        row.off=configuration and petCode(row,"off") or 0
        row.on=configuration and petCode(row,"on") or 0
        -- Both manual casting and restoration must remain available before
        -- disabling native autocast. Restoration alone needs no cast key.
        if row.key==0 or row.on==0 then row.off=0 end
        if not target then row.inRange=nil
        elseif row.kind~=1 and (row.inRange==nil or directed and row.inRange==true) then row.inRange=petRange(row.id) end
        row.ready=false
        if row.key>0 and enabled and flag(S.readableCall(GetPetActionSlotUsable,row.slot))==true and type(GetPetActionCooldown)=="function" then
            local ok,start,duration,active=pcall(GetPetActionCooldown,row.slot)
            row.ready=ok and cooldownReady(start,duration,active) or false
        end
    end
    return rows
end
function P.readSacrifice()
    local S=ns.state;local G=ns.features.GroupContext;local action,complete,identity=P.sacrificeAction()
    local r={id=action and action.id or 0,learned=complete and {status="observed",value=action~=nil} or {},usable={},mana={},range={},ready={},petIdentity=identity,petActionSlot=action and action.slot or 0,castMs=0}
    if not action then return r end
    local global=G.read(GetPetActionsUsable,1)
    local slot=G.read(GetPetActionSlotUsable,1,action.slot)
    if global.value==false or slot.value==false then r.usable={status="observed",value=false}
    elseif slot.value==true and (global.value==true or type(GetPetActionsUsable)~="function") then r.usable={status="observed",value=true} end
    -- Sacrifice costs no player mana and shields its owner at unlimited range.
    r.mana={status="observed",value=false};r.range={status="observed",value=true}
    local ok,start,duration,enabled=pcall(GetPetActionCooldown or function()end,action.slot)
    r.cooldownOK=ok;r.cooldownStart=start;r.cooldownDuration=duration
    if ok and not S.isSecret(start) and not S.isSecret(duration) and not S.isSecret(enabled)
        and type(start)=="number" and start>=0 and start==start and start~=math.huge
        and type(duration)=="number" and duration>=0 and duration==duration and duration~=math.huge then
        if enabled==0 or enabled==false then r.ready={status="observed",value=false}
        elseif enabled==1 or enabled==true then r.ready={status="observed",value=duration==0 or start+duration<=GetTime()} end
    end
    return r
end
function P.renderSacrifice(tile,r)
    local S=ns.state;tile.spellID=r.id>0 and r.id or nil;tile.known=r.learned.value
    S.renderSpellIcon(tile,S.readableCall(S.spellAPI.GetSpellInfo,r.id))
    local rendered=false
    if r.id>0 and r.cooldownOK then
        local function amount(v)return S.isSecret(v) or type(v)=="number" and v>=0 and v==v and v~=math.huge end
        if amount(r.cooldownStart) and amount(r.cooldownDuration) then rendered=pcall(tile.cooldown.SetCooldown,tile.cooldown,r.cooldownStart,r.cooldownDuration) end
    end
    if not rendered then tile.cooldown:Clear() end
    local shade=rendered and 1 or .35;tile.dial:SetColorTexture(shade,shade,shade,1)
    -- No player spell API, mana bar, GCD or cast receipt is borrowed for a pet action.
    for _,dot in ipairs(tile.visualSignals)do ns.features.RangeTracking.paintColor(dot,1,.65,0,1)end
    tile.manaCost.valid:SetColorTexture(1,.65,0,1)
end

function P.candidate(class)
    if class~="WARLOCK" then return nil end
    -- A command has no player spell ID and never pretends to be Attack (6603).
    return {id=0,name=P.name,unit="target",petCommand=true}
end

function P.bytes()
    local S=ns.state
    local class=ns.features.GroupContext.player("class").value
    local M=S.managedSpells
    local entry=M and M.entries["WARLOCK:"..P.name]
    local valid=class=="WARLOCK" and S.bindingsValid and M and M.current(entry)
        and entry.petCommand==true and entry.id==0 and entry.unit=="target"
    return S.bytes(valid and S.compactBindingCode(entry.key) or 0,2)..S.bytes(S.spellUseCode(P.key),1)
end
