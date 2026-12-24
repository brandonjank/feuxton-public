-- RGS1. Observe the selected target and the player's current Rogue spellbook.
-- All rotation and resource decisions belong to the desktop.
local _,ns=...
local H={
    coreSlotCount=2,
    specs=ns.spellCatalog.ROGUE.specs,
    denseBridgeLayout=ns.spellPanelLayout("rogue-500-v1",{1,245/255,128/255})
}
ns.classes.ROGUE=H

local function uint(value,maximum)
    if not ns.state.isSecret(value) and type(value)=="number" and value>=0 and value<=maximum
        and value==math.floor(value) then return value end
end

-- These actions may be queued just before a manual Vanish or a combat exit.
-- Recheck at secure delivery. Never use /cast Attack, which can turn it off.
local function guardedMacro(name,unit,startAttack)
    if startAttack then return "/startattack [combat,nostealth,@target,harm,nodead]" end
    if unit=="player" then return "/cast [combat,nostealth,@player,nodead] "..name end
    return "/cast [combat,nostealth,@target,harm,nodead] "..name
end
H.guardedMacro=guardedMacro

local function binding(S,spec,r)
    if not S.bindingsValid or not S.managedSpells or r.learned.value~=true then return 0 end
    local entry=S.managedSpells.delivery("ROGUE",spec.name)
    if not entry or not entry.managed or entry.id~=r.id or entry.name~=spec.name
        or entry.unit~=(spec.unit or "target") or not entry.button then return 0 end
    local button=entry.button
    if S.readableCall(button.GetAttribute,button,"type")~="macro" or
        S.readableCall(button.GetAttribute,button,"macrotext")~=guardedMacro(spec.name,spec.unit,spec.startAttack) then return 0 end
    local code=S.compactBindingCode(entry.key)
    local slot=uint(entry.slot,399)
    if code==0 or not slot or slot<200 then return 0 end
    return code,slot-199
end

-- Require the actual equipped item and a one-handed weapon in that slot.
-- Cache misses and unreadable item fields do not imply a dagger or a weapon.
local function weapon(S,slot)
    local id=uint(S.readableCall(GetInventoryItemID,"player",slot),2147483647)
    if not id or id==0 then return 0,0 end
    local instant=S.safeField(C_Item,"GetItemInfoInstant") or GetItemInfoInstant
    local ok,item,_,_,location,_,kind,subclass=pcall(instant,id)
    if not ok or uint(item,2147483647)~=id or S.isSecret(location) or type(location)~="string" or location==""
        or not uint(kind,255) or not uint(subclass,255) then return 0,0 end
    local equipped=kind==2 and (location=="INVTYPE_WEAPON" or slot==16 and location=="INVTYPE_WEAPONMAINHAND"
        or slot==17 and location=="INVTYPE_WEAPONOFFHAND")
    return equipped and subclass==15 and 2 or 1,equipped and 2 or 1
end

-- Exclusion by creature type is not a positive claim of bleed susceptibility.
local function bleedExcluded(S)
    local ok,name,id=pcall(UnitCreatureType,"target")
    if not ok then return 0 end
    local kind=uint(id,255)
    if kind and kind>0 then return (kind==4 or kind==9) and 2 or 1 end
    if S.isSecret(name) or type(name)~="string" or name=="" then return 0 end
    local locale=S.readableCall(GetLocale)
    if locale~="enUS" and locale~="enGB" then return 0 end
    return (name=="Elemental" or name=="Mechanical") and 2 or 1
end

local yes,no={0,1,0,1},{1,0,0,1}
local function paint(dot,raw)
    local R,G=ns.features.RangeTracking,ns.features.GroupContext
    local ok,painted=pcall(R.paintBoolean,dot,raw,yes,no)
    if not ok or painted~=true then R.paintColor(dot,1,.65,0,1) end
    return G.code(G.scalar(raw)),ok and painted==true
end

-- A missing target-of-target is unknown. Code 4 permits a native reading
-- only if a restricted boolean was actually rendered for this selection.
local function enemyTarget(S,dot)
    local raw
    if S.readableCall(UnitExists,"target")==true and S.readableCall(UnitExists,"targettarget")==true then
        local ok,value=pcall(UnitIsUnit,"targettarget","player")
        if ok and (S.isSecret(value) or type(value)=="boolean") then raw=value end
    end
    local code,painted=paint(dot,raw)
    if S.isSecret(raw) and painted then return 4 end
    return code
end

local function currentAttack(S,r)
    if r.learned.value==true and r.id==6603 then
        local ok,raw=pcall(S.spellAPI.IsCurrentSpell or IsCurrentSpell,r.id)
        if ok and (S.isSecret(raw) or type(raw)=="boolean") then return raw end
        return S.meleeActive
    end
end

local function stealth()
    local ok,raw=pcall(IsStealthed)
    if ok then return raw end
end

-- FHV3 supplies native power digits for restricted values. Keep a public pair
-- in RGS1 as well so a valid observation doesn't require a readable footer.
local function energy(S)
    if S.readableCall(UnitPowerType,"player")==3 then
        local current=uint(S.readableCall(UnitPower,"player",3),65534)
        local maximum=uint(S.readableCall(UnitPowerMax,"player",3),65534)
        if current and maximum and maximum>0 and current<=maximum then return current,maximum end
    end
    return 65535,65535
end

-- 128 native pixels over a 32-point scale leaves four pixels per point.
-- Only an actual combo pool on this hostile selection can supply the count.
local function comboPoints(S,widget)
    local read=S.readableCall
    paint(widget.valid,nil)
    if read(UnitExists,"target")~=true or read(UnitIsDeadOrGhost,"target")~=false
        or read(UnitCanAttack,"player","target")~=true then return 255 end
    local ok,raw=pcall(GetComboPoints,"player","target")
    if not ok or not S.isSecret(raw) and not uint(raw,5) then
        local power=S.safeField(S.safeField(Enum,"PowerType"),"ComboPoints")
        if power~=4 or read(UnitPowerMax,"player",power)~=5 then return 255 end
        ok,raw=pcall(UnitPower,"player",power)
        if not ok or not S.isSecret(raw) and not uint(raw,5) then return 255 end
    end
    if pcall(widget.bar.SetValue,widget.bar,raw) then paint(widget.valid,true) end
    return uint(raw,5) or 255
end

local free={["rogue.attack"]=true,["rogue.evasion"]=true,["rogue.adrenalineRush"]=true,["rogue.coldBlood"]=true}
function H.initializePreview()
    local S=ns.state
    local G,B,X=ns.features.GroupContext,ns.features.SpellBridge,ns.features.ControlEffects
    if G.text(G.read(UnitClass,2,"player"),16)~="ROGUE" then return end
    local bridge=B.create(S.hud,H.specs,true,B.compactGeometry)
    H.bridge=bridge;S.rogueNativePanel=bridge.panel
    bridge.panel:SetHeight(64)
    local function dot(x)
        local d=bridge.panel:CreateTexture(nil,"OVERLAY")
        d:SetSize(4,4);d:SetPoint("TOPLEFT",x,-58)
        ns.features.RangeTracking.initialize(d,1,.65,0,1)
        return d
    end
    local combat,attack,hidden,melee,onPlayer=dot(460),dot(466),dot(472),dot(478),dot(484)
    local combo=B.createManaCost(bridge.panel,96,32,128)
    ns.features.RangeTracking.initialize(combo.valid,1,.65,0,1)
    combo.bar:SetMinMaxValues(0,32)
    local configuredRanks={}
    local function render()
        local level=uint(G.player("level").value,60)
        if not level or level==0 then error("Level unavailable") end
        local generation=S.auraGeneration
        local readings={}
        for i,spec in ipairs(H.specs) do
            local r,rangeOK,rangeRaw,usableOK,usableRaw,manaRaw,rangeSource,usableSource=ns.features.Healing.spell(spec,spec.unit or "target")
            if not S.spellRankMatches(spec,r.id) then
                r={id=0,learned={},usable={},mana={},range={},ready={}}
                rangeOK,rangeRaw,usableOK,usableRaw,manaRaw=false,nil,false,nil,nil
            end
            B.render(bridge,i,r.id,r.learned.value,spec,rangeOK,rangeRaw,usableOK,usableRaw,manaRaw,rangeSource,usableSource)
            local cost=B.renderPowerCost(bridge.tiles[i].manaCost,r.id,r.learned.value==true,3,free[spec.key]==true)
            r.energyCost=uint(cost,254) or 255
            readings[i]=r
        end
        local revision=bridge.auraRevision
        B.auras(bridge,H.specs,readings)
        -- Secure filters cannot be rebuilt in combat. Do not attach the
        -- previous filter's certificate to a changed spellbook rank.
        if revision~=bridge.auraRevision then
            for i,r in ipairs(readings) do configuredRanks[i]=r.id end
        end
        local bytes=S.bytes
        local tick=(S.denseBridge.tick+1)%4294967296
        local parts={ns.wire.schemas.roguePreview,bytes(S.setupSession,4),bytes(tick,4),bytes(level,1),
            bytes(S.updateRateMs,2),bytes(generation,1),bytes(#H.specs,1),bytes((S.bindingsValid and 2 or 0)+4*enemyTarget(S,onPlayer),1)}
        local settled=GetTime()>=(bridge.settledAt or math.huge)
        for i,spec in ipairs(H.specs) do
            local r=readings[i]
            local flags=G.code(r.learned)+4*G.code(r.usable)+16*G.code(r.mana)+64*G.code(r.range)+256*G.code(r.ready)+1024*G.code(r.aura)
            local configured=settled and bridge.configured and bridge.configured[i] and configuredRanks[i]==r.id and r.learned.value==true
            local usage=S.spellUseCode(spec.key)+(configured and 8 or 0)+(configured and bridge.absence[i] and 4 or 0)
            local code,slot=binding(S,spec,r)
            parts[#parts+1]=bytes(r.id,4)..bytes(code,2)..bytes(flags,2)..bytes(usage,1)..bytes(r.energyCost,1)..bytes(slot or 0,1)
        end
        local id,reach=X.nearbyProbe()
        local range
        if reach==5 then range=X.targetMeleeRange(id,reach,"ROGUE") end
        local main=weapon(S,16)
        local off,weaponOff=weapon(S,17)
        local current,maximum=energy(S)
        local flags=paint(combat,G.nativePlayerCombat(G.player("combat")))+4*paint(attack,currentAttack(S,readings[1]))
            +16*paint(hidden,stealth())+64*paint(melee,range)
        parts[#parts+1]=S.executionBytes(2)..bytes(flags,1)..bytes(main+4*off+16*weaponOff+64*bleedExcluded(S),1)
            ..bytes(current,2)..bytes(maximum,2)..bytes(comboPoints(S,combo),1)..bytes(bridge.auraRevision or 0,4)
        local points=S.currentRogueTalentPoints()
        for i=1,3 do parts[#parts+1]=bytes(uint(points and points[i],100) or 255,1) end
        if generation~=S.auraGeneration then error("Target changed") end
        local packet=table.concat(parts)
        local sum=S.adler32(packet)
        for i,d in ipairs(bridge.stamp) do
            local value=math.floor(sum/256^(i-1))%256/255
            d:SetColorTexture(value,value,value,1)
        end
        S.publishTransportPacket(ns.wire.ids.roguePreview,packet..bytes(sum,4))
    end
    bridge.panel:SetScript("OnUpdate",function()
        local ok,err=pcall(render)
        H.lastError=not ok and S.describe(err) or nil
        if not ok then S.publishTransportPacket(ns.wire.ids.roguePreview,nil) end
    end)
    S.profileScript(bridge.panel,"OnUpdate","Rogue bridge")
end
