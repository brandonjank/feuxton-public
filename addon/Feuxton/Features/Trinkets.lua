-- Classify only an equipped item's documented on-use spell. Item replacement
-- is checked again on every published offer, independent of the cached text.
local _, ns = ...
local T = {slots={},pending={}}
ns.features.Trinkets = T

local effects = {
    {1, {"stamina", "maximum health", "armor", "armour", "chance to block", "chance to dodge", "chance to parry"}},
    {2, {"attack power", "attack speed", "ranged haste", "melee haste", "haste rating", "critical strike", "damage done", "damage dealt", "spell damage", "spell power", "strength", "agility"}},
    {4, {"spell power", "healing done", "healing spells", "healing by", "healing and damage", "damage and healing"}},
    {8, {"mana per 5", "mana every 5", "mana regeneration", "mana restored", "restores mana", "mana over"}},
}

function T.classify(description)
    if ns.state.isSecret(description) or type(description)~="string" or #description>1024 then return 0 end
    local text=description:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):lower()
    if text:find("chance on",1,true) or text:find("summon",1,true) or text:find("transform",1,true) or
        text:find("increas%a*[^.]*damage taken") then return 0 end
    -- Defensive, offensive and healing stat increases can share one spell.
    local boost=text:find("increas",1,true) or text:find("gain",1,true) or text:find("grant",1,true)
    local mask=0
    for _, row in ipairs(effects) do
        if boost or row[1]==8 then
            for _, word in ipairs(row[2]) do
                if text:find(word,1,true) then mask=mask+row[1];break end
            end
        end
    end
    if mask%2==0 and text:find("reduc%a*[^.]*damage taken") then mask=mask+1 end
    if mask<8 and text:find("%f[%a]restores?%s+[%d,]+%s+mana%f[%A]") then mask=mask+8 end
    return mask
end

local function name(slot) return "Feuxton Trinket "..slot end
local function integer(value)
    return type(value)=="number" and value>0 and value<=2147483647 and value==math.floor(value) and value or nil
end

function T.candidates()
    local S=ns.state
    local locale=S.readableCall(GetLocale)
    if locale~="enUS" and locale~="enGB" then return {} end
    local candidates={};local M=S.managedSpells
    T.pending={}
    for slot=13,14 do
        local itemID=integer(S.readableCall(GetInventoryItemID,"player",slot))
        local row=T.slots[slot]
        if not row or row.itemID~=itemID then
            local spellID
            if itemID then local _,_,value=ns.features.Consumables.itemState(itemID);spellID=integer(value) end
            local description=spellID and S.readableCall(S.spellAPI.GetSpellDescription or GetSpellDescription,spellID)
            local mask=T.classify(description)
            row=itemID and spellID and description and description~="" and {itemID=itemID,spellID=spellID,mask=mask} or nil
            T.slots[slot]=row
            if itemID and not row then
                T.pending[itemID]=true
                if spellID then
                    T.pending[spellID]=true
                    local request=S.spellAPI.RequestLoadSpellData
                    if type(request)=="function" then pcall(request,spellID) end
                end
            end
        end
        if row and row.mask>0 then
            row.playerRoute=M and M.findTrinketBinding and M.findTrinketBinding(row.itemID)
            if not row.playerRoute then candidates[#candidates+1]={id=row.spellID,itemID=row.itemID,name=name(slot),abilityKey="shared.trinket"..slot,unit="player"} end
        end
    end
    return candidates
end

local function flag(value) return value==true and 2 or value==false and 1 or 0 end

-- The on-use spell can succeed before GetItemCooldown catches up.
-- Leave only a contradictory ready reading unknown. The next ordinary
-- class spell can still proceed. Never infer a cooldown duration.
local function rememberSuccess(unit,spellID)
    local S=ns.state
    if S.isSecret(unit) or unit~="player" or S.isSecret(spellID) or not integer(spellID) then return end
    for slot=13,14 do
        local row=T.slots[slot]
        if row and row.spellID==spellID and S.readableCall(GetInventoryItemID,"player",slot)==row.itemID then
            local now=S.readableCall(GetTime)
            if type(now)=="number" and now>=0 and now<math.huge then
                row.usedAt=now
                row.usedSession=S.setupSession
            end
        end
    end
end

local function settling(row,S)
    if not row.usedAt or row.usedSession~=S.setupSession then return false end
    local now=S.readableCall(GetTime)
    if type(now)~="number" or not (now>=0 and now<math.huge) then return true end
    if now>=row.usedAt and now-row.usedAt<1.5 then return true end
    row.usedAt=nil
    row.usedSession=nil
    return false
end

function T.packet(tick, available)
    local S=ns.state
    if not T.slots[13] and not T.slots[14] or ns.features.GroupContext.player("combat").value==false then return end
    local class=ns.features.GroupContext.player("class").value
    local M=S.managedSpells
    if not S.bindingsValid or type(class)~="string" or not M then return end
    local rows,mask,firstItem={},0
    for slot=13,14 do
        local row=T.slots[slot]
        if row and row.mask>0 and row.itemID~=firstItem and S.readableCall(GetInventoryItemID,"player",slot)==row.itemID and available>=14+11*(#rows+1) then
            local entry=M.entries[class..":"..name(slot)]
            local key
            if row.playerRoute and M.trinketBindingCurrent(row.playerRoute,row.itemID) then key=row.playerRoute.key
            elseif entry and entry.itemID==row.itemID and entry.id==row.spellID and M.current(entry) then key=entry.key end
            if key then
                local binding=S.compactBindingCode(key)
                local ready,usable,spellID=ns.features.Consumables.itemState(row.itemID)
                if binding>0 and spellID==row.spellID then
                    if ready==true and settling(row,S) then ready=nil end
                    firstItem=row.itemID
                    mask=mask+2^(slot-13)
                    rows[#rows+1]=S.bytes(row.itemID,4)..S.bytes(row.spellID,4)..S.bytes(row.mask+16*flag(ready),1)..S.bytes(binding+4096*flag(usable),2)
                end
            end
        end
    end
    if mask==0 then return end
    local body=ns.wire.schemas.trinkets..S.bytes(S.setupSession,4)..S.bytes(tick,4)..S.bytes(mask,1)..table.concat(rows)
    return body..S.bytes(S.adler32(body),4)
end

local events=CreateFrame("Frame")
for _, event in ipairs({"PLAYER_EQUIPMENT_CHANGED","ITEM_DATA_LOAD_RESULT","GET_ITEM_INFO_RECEIVED","SPELL_DATA_LOAD_RESULT"}) do
    pcall(events.RegisterEvent,events,event)
end
pcall(events.RegisterEvent,events,"UNIT_SPELLCAST_SUCCEEDED")
events:SetScript("OnEvent",function(_,event,id,castGUID,spellID)
    if event=="UNIT_SPELLCAST_SUCCEEDED" then rememberSuccess(id,spellID);return end
    if ns.state.isSecret(id) or type(id)~="number" then return end
    if event=="PLAYER_EQUIPMENT_CHANGED" then
        if id~=13 and id~=14 then return end
        T.slots[id]=nil
    elseif not T.pending[id] then return end
    if ns.markSetupDirty then ns.markSetupDirty() end
end)
