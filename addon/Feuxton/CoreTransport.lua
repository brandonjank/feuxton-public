-- Single-frame core pixel transport.
local _, ns = ...
local S = ns.state
local group = ns.features.GroupContext
local aspects = ns.spellCatalog.HUNTER.aspects
local emptyBinding = string.rep("\0",8)

-- Optional encounter strips for Balance and Warrior Rend. The GUID
-- and creature number are independent public sources. A disagreement
-- or a non-creature identity invalidates the reading.
function S.publicCreature(unit)
 local read=S.readableCall
 if read(UnitExists,unit)~=true or read(UnitIsPlayer,unit)~=false
  or read(UnitPlayerControlled,unit)~=false then return end
 local guid=read(UnitGUID,unit)
 local entry=type(guid)=="string" and #guid<=64 and tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-%x+$")) or nil
 if guid~=nil and not entry then return end
 local id=read(UnitCreatureID,unit)
 if id~=nil and id~=0 then
  if type(id)~="number" or entry and entry~=id then return end
  entry=id
 end
 if entry and entry>=1 and entry<16777216 and math.floor(entry)==entry then return entry,guid end
end

function S.paintEnemyStrip(cells,tag,sum,gen,mouse,selected,hover,count)
    local body=tag..S.bytes(selected,3)..S.bytes(hover,3)..S.bytes(gen,1)..S.bytes(count,1)
        ..S.bytes(mouse,4)..S.bytes(1,1)
    S.paintCheckedStrip(cells,body,sum)
end

function S.paintCheckedStrip(cells,body,sum)
    local packet=body..S.bytes(S.adler32(body..S.bytes(sum,4)),4)
    -- The caller invalidates the header first. Commit it last so that
    -- a failed pixel write cannot leave a mixed or old packet readable.
    for i=#cells,1,-1 do
        local c=cells[i]
        local r,g,b=packet:byte(i*3-2,i*3)
        c:SetColorTexture(r/255,g/255,b/255,1)
    end
end

-- Match the exact full-immunity aura, including rank, after the localized
-- name lookup. A school immunity or failed spell is not target immunity.
local immunityAuras={
    {spell=1247237,filter="HELPFUL",ids={[1247237]=true}}, -- Profane Protection, not Purify
    {spell=642,filter="HELPFUL",ids={[642]=true,[1020]=true}},
    {spell=11958,filter="HELPFUL",ids={[11958]=true}},
    {spell=710,filter="HARMFUL",ids={[710]=true,[18647]=true,[457569]=true}},
}
-- Strict callers need a current negative reading for every check.
-- The ordinary target path still consumes only positive aura evidence.
function S.fullImmunity(unit,strict)
    local api=C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName
    if type(api)~="function" then return nil end
    local complete=true
    for _,effect in ipairs(immunityAuras) do
        local name=effect.name or S.readableCall(S.spellAPI.GetSpellName,effect.spell)
        if type(name)=="string" and name~="" then
            effect.name=name
            local ok,aura=pcall(api,unit,name,effect.filter)
            if not ok or S.isSecret(aura) then complete=false
            elseif aura~=nil then
                local id=S.safeField(aura,"spellId") or S.safeField(aura,"spellID")
                if id and effect.ids[id] then return true end
                if type(id)~="number" then complete=false end
            end
        else complete=false end
        if strict and not complete then return nil end
    end
    return false
end
local function targetImmune()
    return S.readableCall(UnitAffectingCombat,"player")==true
        and S.readableCall(UnitExists,"target")==true and S.readableCall(UnitIsDeadOrGhost,"target")==false
        and S.fullImmunity("target",false)==true
end

local function targetFlags(classID)
    local read=S.readableCall
    if read(UnitExists,"target")~=true or read(UnitIsDeadOrGhost,"target")~=false
        or read(UnitCanAttack,"player","target")~=true then return 0 end
    local totem,elder=ns.features.TankAggro.isSelectedTotem("target")
    -- Bit 7 qualifies a totem for Elder-only direct damage. On non-totems it still means Molten.
    if totem then return elder and 130 or 2 end
    if classID==1 and ns.classes.HUNTER.isMoltenElemental("target") then return 128 end
    return 0
end

-- Keep the outgoing hostile's identity across PLAYER_TARGET_CHANGED. Some
-- clients clear a killed target before the next render of the target rows.
local selectedEnemy,clearedDeathAt
local plateTokens={}
for index=1,40 do plateTokens[index]="nameplate"..index end
local clearWindow=1.5

local function observeSelectedEnemy(exists,dead,attackable)
    local read=S.readableCall
    if exists~=true then return end
    if dead==false and attackable==true then
        selectedEnemy=selectedEnemy or {}
        selectedEnemy.deathAt=nil
        if not selectedEnemy.guid then
            local guid=read(UnitGUID,"target")
            if type(guid)=="string" and guid~="" then selectedEnemy.guid=guid end
        end
    elseif dead==true and selectedEnemy then
        local guid=selectedEnemy.guid and read(UnitGUID,"target")
        if not guid or guid==selectedEnemy.guid then selectedEnemy.deathAt=selectedEnemy.deathAt or read(GetTime) end
    end
end
S.observeSelectedEnemy=observeSelectedEnemy

local function sampleSelectedEnemy()
    local read=S.readableCall
    if read(UnitExists,"target")==true then
        observeSelectedEnemy(true,read(UnitIsDeadOrGhost,"target"),read(UnitCanAttack,"player","target"))
    end
end

local function observeClearedEnemy()
    if not clearedDeathAt then return false end
    local read=S.readableCall
    local now=read(GetTime)
    if not now then return false end
    if now<clearedDeathAt or now-clearedDeathAt>clearWindow then clearedDeathAt=nil;return false end
    return read(UnitExists,"target")==false
end

local targetEvents=CreateFrame("Frame")
targetEvents:RegisterEvent("PLAYER_TARGET_CHANGED")
targetEvents:RegisterEvent("PLAYER_ENTERING_WORLD")
targetEvents:RegisterEvent("PLAYER_REGEN_ENABLED")
pcall(targetEvents.RegisterUnitEvent,targetEvents,"UNIT_HEALTH","target")
pcall(targetEvents.RegisterUnitEvent,targetEvents,"UNIT_FLAGS","target")
targetEvents:SetScript("OnEvent",function(_,event)
    if event=="UNIT_HEALTH" or event=="UNIT_FLAGS" then sampleSelectedEnemy();return end
    local previous=selectedEnemy
    selectedEnemy=nil;clearedDeathAt=nil
    if event=="PLAYER_TARGET_CHANGED" and previous and S.readableCall(UnitExists,"target")==false then
        local now=S.readableCall(GetTime)
        if now then
            local death=previous.deathAt
            local confirmed=death~=nil and now>=death and now-death<=clearWindow
            -- Require the exact outgoing unit to be dead when the clear
            -- happens. A kill after manual deselection owns no Tab.
            if not confirmed and previous.guid then
                for _,token in ipairs(plateTokens) do
                    if S.readableCall(UnitGUID,token)==previous.guid then
                        confirmed=S.readableCall(UnitIsDeadOrGhost,token)==true
                        break
                    end
                end
            end
            if confirmed then clearedDeathAt=now end
        end
    end
    if event~="PLAYER_REGEN_ENABLED" then sampleSelectedEnemy() end
end)

local function bindingBytes(id,slot,kind,key)
    return S.bytes(id,4)..S.bytes(slot,2)..S.bytes(kind,1)..S.bytes(#key,1)..key
end

function S.aspectBindingBytes(spec)
    local chosen=S.bindingsValid and S.preferredMapping(spec.mappings)
    if not chosen then return emptyBinding end
    local id=S.setupNumber(S.boundSpellIDForMapping(spec,chosen))
    local slot=S.setupNumber(chosen.slot)
    local key=S.setupString(chosen.key)
    local kind=chosen.kind=="spell" and 1 or chosen.kind=="macro candidate" and 2
    if not id or not slot or slot<1 or slot>1000 or slot~=math.floor(slot) or not kind or
       not key or #key==0 or #key>20 or key:find("[^!-~]") then return emptyBinding end
    for _,rank in ipairs(spec.ids) do
        if id==rank then return bindingBytes(id,slot,kind,key) end
    end
    return emptyBinding
end

-- One-frame core link: never waits for the spellbook/talent page cycle.
S.fastFrame=CreateFrame("Frame",nil,S.hud)
S.fastFrame:SetPoint("TOPLEFT",S.metadataFrame,"BOTTOMLEFT",0,-4); S.fastFrame:SetSize(668,12)
function S.renderFastSetup()
    local class=S.setupString(group.player("class").value)
    local classes={"HUNTER","SHAMAN","WARRIOR","WARLOCK","DRUID","ROGUE","PALADIN","PRIEST","MAGE"}
    local classID=0
    for i,name in ipairs(classes) do if class==name then classID=i; break end end
    local level=S.setupNumber(group.player("level").value) or 0
    if level<0 or level>100 then level=0 end
    local count=ns.classes[class] and ns.classes[class].coreSlotCount or 10
    local coreFlags=(S.bindingsValid and 1 or 0)+(ns.classes[class] and targetFlags(classID) or 0)+(observeClearedEnemy() and 4 or 0)
    local actionTarget=ns.features.ActionTarget
    if actionTarget then
        local mode,_,gamepad=actionTarget.mode()
        local input=gamepad==true and 2 or gamepad==false and 1 or 0
        coreFlags=coreFlags+mode*8+input*32
    end
    local packet=ns.wire.schemas.core..S.bytes(S.setupSession,4)..S.bytes(S.setupRevision,2)..S.bytes(classID,1)..S.bytes(level,1)..S.bytes(coreFlags,1)..S.bytes(count,1)..S.bytes(S.updateRateMs,2)..S.bytes(S.auraGeneration,1)
    if classID~=1 then
        -- Positional placeholders match the registered class contract; current
        -- non-Hunter spell observations come from the class-owned packet.
        packet=packet..string.rep("\0",count*10)
    else
    for tileIndex,tile in ipairs(S.tiles) do
        if tileIndex>10 then break end
        local chosen=S.bindingsValid and S.preferredMapping(tile.mappings)
        local slot=chosen and chosen.slot or 0
        local key=chosen and S.setupString(chosen.key) or ""
        if not key or #key>20 then key="" end
        local id=S.setupNumber(S.boundSpellIDForMapping(tile,chosen)) or 0
        local flags=S.directSpellFlags(S.hunterSpecs[tileIndex].name,id,tile.known)
        -- Only the guide uses the high bits for current-spell state. The
        -- first Hunter core slot carries a positive committed tree witness.
        if tileIndex==1 and S.hunterMarksmanship then flags=flags+64 end
        packet=packet..bindingBytes(id,slot,chosen and (chosen.kind=="spell" and 1 or 2) or 0,key)..S.bytes(flags,1)..S.bytes(S.spellUseCode(S.hunterSpecs[tileIndex].key),1)
    end
    end
    local aspectFlags=classID==1 and (S.spellUseCode("hunter.aspectHawk")+S.spellUseCode("hunter.aspectCheetah")*4+S.spellUseCode("hunter.aspectMonkey")*16) or 0
    if ns.classes[class] then
        if S.readableCall(GetBindingAction,"TAB",true)=="TARGETNEARESTENEMY" then aspectFlags=aspectFlags+64 end
        if targetImmune() then aspectFlags=aspectFlags+128 end
    end
    packet=packet..S.bytes(aspectFlags,1)
    if classID==1 then
        for _,spec in ipairs(aspects) do packet=packet..S.aspectBindingBytes(spec) end
    end
    packet=packet..S.bytes(S.adler32(packet),4)
    S.publishTransportPacket(ns.wire.ids.core,packet)
end
S.fastElapsed=0
S.fastFrame:SetScript("OnUpdate",function(self,elapsed)
    S.fastElapsed=S.fastElapsed+elapsed
    if S.fastElapsed>=S.updateInterval() then
        S.fastElapsed=0
        local ok=pcall(S.renderFastSetup)
        if not ok then S.publishTransportPacket(ns.wire.ids.core,nil) end
    end
end)
S.fastInitialOK=pcall(S.renderFastSetup)
S.previousSetupReport=ns.hudReport
ns.hudReport=function(add)
    S.previousSetupReport(add)
    add("Setup metadata revision",S.setupRevision)
    add("Setup metadata pending",S.setupDirty)
    add("Setup metadata bytes",#S.setupPayload)
    add("Setup metadata pages",#S.setupPages)
    if S.setupError then add("Setup metadata error",S.setupError) end
end

