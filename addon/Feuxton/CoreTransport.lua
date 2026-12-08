-- Single-frame core pixel transport.
local _, ns = ...
local S = ns.state
local group = ns.features.GroupContext
local aspects = ns.spellCatalog.HUNTER.aspects
local emptyBinding = string.rep("\0",8)

-- Match the exact full-immunity aura, including rank, after the localized
-- name lookup. A school immunity or failed spell is not target immunity.
local immunityAuras={
    {spell=642,filter="HELPFUL",ids={[642]=true,[1020]=true}},
    {spell=11958,filter="HELPFUL",ids={[11958]=true}},
    {spell=710,filter="HARMFUL",ids={[710]=true,[18647]=true,[457569]=true}},
}
local function targetImmune()
    local api=C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName
    if type(api)~="function" or S.readableCall(UnitAffectingCombat,"player")~=true
        or S.readableCall(UnitExists,"target")~=true or S.readableCall(UnitIsDeadOrGhost,"target")~=false then return false end
    for _,effect in ipairs(immunityAuras) do
        local name=effect.name or S.readableCall(S.spellAPI.GetSpellName,effect.spell)
        if type(name)=="string" and name~="" then
            effect.name=name
            local id=S.safeField(S.readableCall(api,"target",name,effect.filter),"spellId")
            if id and effect.ids[id] then return true end
        end
    end
    return false
end

local function targetTotem()
    return S.readableCall(UnitExists,"target")==true and S.readableCall(UnitIsDeadOrGhost,"target")==false
        and S.readableCall(UnitCanAttack,"player","target")==true
        and ns.features.TankAggro.isSelectedTotem("target")
end

local function bindingBytes(id,slot,kind,key)
    return S.bytes(id,4)..S.bytes(slot,2)..S.bytes(kind,1)..S.bytes(#key,1)..key
end

local function aspectBindingBytes(spec)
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
    local coreFlags=(S.bindingsValid and 1 or 0)+(ns.classes[class] and targetTotem() and 2 or 0)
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
        packet=packet..bindingBytes(id,slot,chosen and (chosen.kind=="spell" and 1 or 2) or 0,key)..S.bytes(S.directSpellFlags(S.hunterSpecs[tileIndex].name,id,tile.known),1)..S.bytes(S.spellUseCode(S.hunterSpecs[tileIndex].key),1)
    end
    end
    local aspectFlags=classID==1 and (S.spellUseCode("hunter.aspectHawk")+S.spellUseCode("hunter.aspectCheetah")*4+S.spellUseCode("hunter.aspectMonkey")*16) or 0
    if ns.classes[class] and S.readableCall(GetBindingAction,"TAB",true)=="TARGETNEARESTENEMY" then
        aspectFlags=aspectFlags+64+(targetImmune() and 128 or 0)
    end
    packet=packet..S.bytes(aspectFlags,1)
    if classID==1 then
        for _,spec in ipairs(aspects) do packet=packet..aspectBindingBytes(spec) end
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

