-- Warrior leveling observations. The app selects abilities and stances.
local _,ns=...
local H={
    coreSlotCount=2,
    specs=ns.spellCatalog.WARRIOR.specs,
    denseBridgeLayout={
        key="warrior-500-v1",width=500,narrowWarrior=true,gridPitch=1,
        gauges=98,units=98,unitHeight=20,activity=14,headerActivity=true,resources=98,
        setup=112,grid=112,roster=112,rosterX=280,rosterPitch=108,
        nativeVitalsTop=150,nativeVitalsHeight=110,nativeSignalsTop=260,
        coreStamp=108,targetStamp=122,marker={1,100/255,76/255}
    }
}
ns.classes.WARRIOR=H

-- On build 71346 a successful rank 3 Rend matched this owned filter
-- across advancing frames. Only current native pixels can report its state.
for _,spec in ipairs(H.specs) do
    if spec.key=="warrior.rend" then
        spec.nativeAuraIDs={["71346"]={[6547]=6547}}
    end
end

local function uint(value,maximum)
    if not ns.state.isSecret(value) and type(value)=="number" and value>=0 and value<=maximum and value==math.floor(value) then return value end
end

local function currentStance(S)
    -- Positions depend on what the player learned. Send the active form's
    -- spell identity, with separate sentinels for no stance and unreadable.
    local index=uint(S.readableCall(GetShapeshiftForm),10)
    if index==0 then return 0 end
    return index and S.specialActionSpell(index) or 4294967295
end

local function equippedShield(S)
    local id=uint(S.readableCall(GetInventoryItemID,"player",17),2147483647)
    if not id or id==0 then return 0 end
    local instant=S.safeField(C_Item,"GetItemInfoInstant") or GetItemInfoInstant
    local ok,item,_,_,location,_,kind,subclass=pcall(instant,id)
    if not ok or uint(item,2147483647)~=id or S.isSecret(location) or type(location)~="string" or location==""
        or not uint(kind,255) or not uint(subclass,255) then return 0 end
    local shield=kind==4 and subclass==6
    if shield~=(location=="INVTYPE_SHIELD") then return 0 end
    return shield and 2 or 1
end

-- WRS1 shield byte, bits 2-3. Zero carries no exclusion, never proof
-- that the creature can bleed. Sample the selected target on this tick.
local function rendExclusion(S)
    local ok,name,id=pcall(UnitCreatureType,"target")
    if not ok then return 0 end
    local kind=uint(id,255)
    if kind and kind>0 then return kind==4 and 4 or kind==9 and 8 or 0 end
    if S.isSecret(name) or type(name)~="string" or name=="" then return 0 end
    local locale=S.readableCall(GetLocale)
    if locale~="enUS" and locale~="enGB" then return 0 end
    return name=="Elemental" and 4 or name=="Mechanical" and 8 or 0
end

local yes,no={0,1,0,1},{1,0,0,1}
-- These learned spells can have an empty power-cost result. Bloodrage
-- costs health, so zero here refers only to the rage pool.
local noRage={["warrior.attack"]=true,["warrior.charge"]=true,["warrior.bloodrage"]=true,["warrior.victoryRush"]=true,
    ["warrior.battleStance"]=true,["warrior.defensiveStance"]=true,["warrior.berserkerStance"]=true}
local function paint(dot,raw)
    local R=ns.features.RangeTracking
    local ok,painted=pcall(R.paintBoolean,dot,raw,yes,no)
    if not ok or painted~=true then R.paintColor(dot,1,.65,0,1) end
    local G=ns.features.GroupContext
    return G.code(G.scalar(raw))
end

local function currentSpell(S,dot,reading)
    local raw
    if reading and reading.learned.value==true and reading.id>0 then
        local ok,value=pcall(S.spellAPI.IsCurrentSpell or IsCurrentSpell,reading.id)
        if ok then raw=value end
        if reading.id==6603 and not S.isSecret(raw) and type(raw)~="boolean" then raw=S.meleeActive end
    end
    return paint(dot,raw)
end

local function binding(S,spec,reading)
    if not S.bindingsValid or not S.managedSpells or reading.learned.value~=true then return 0 end
    local entry=S.managedSpells.delivery("WARRIOR",spec.managedName or spec.name)
    if not entry or entry.id~=reading.id then return 0 end
    return S.compactBindingCode(entry.key)
end

-- A pre-Cleave Warrior can still queue Heroic Strike. A nil lookup by
-- spell name is insufficient evidence that the competing swing is absent.
local function missingSwing(S,spec)
    if spec.noToggle and spec.rankIDs and #spec.rankIDs>0 then
        local known=S.bookAPI.IsSpellKnown or IsSpellKnown
        for _,rank in ipairs(spec.rankIDs) do
            if S.readableCall(known,rank)~=false then return {} end
        end
        return {status="observed",value=false}
    end
    return {}
end

function H.initializePreview()
    local S=ns.state
    local G,B,X=ns.features.GroupContext,ns.features.SpellBridge,ns.features.ControlEffects
    if G.text(G.read(UnitClass,2,"player"),16)~="WARRIOR" then return end
    local bridge=B.create(S.hud,H.specs,true,{width=500,columns=13,stampX=440})
    H.bridge=bridge;S.warriorNativePanel=bridge.panel
    bridge.panel:SetHeight(64)
    local function dot(x)
        local d=bridge.panel:CreateTexture(nil,"OVERLAY")
        d:SetSize(4,4);d:SetPoint("TOPLEFT",x,-58)
        ns.features.RangeTracking.initialize(d,1,.65,0,1)
        return d
    end
    local combat,heroic,cleave,attack,melee=dot(460),dot(466),dot(472),dot(478),dot(484)
    local function render()
        local level=uint(G.player("level").value,100)
        if not level or level==0 then error("Level unavailable") end
        local readings,byKey={},{}
        for i,spec in ipairs(H.specs) do
            local r,rangeOK,rangeRaw,usableOK,usableRaw,manaRaw,rangeSource,usableSource=ns.features.Healing.spell(spec,spec.unit or "target")
            if not S.spellRankMatches(spec,r.id) then
                -- A newly learned or ambiguous rank cannot borrow a different
                -- spell's key, readiness or range while setup is refreshing.
                local learned=r.id==0 and missingSwing(S,spec) or {}
                r={id=0,learned=learned,usable={},mana={},range={},ready={}}
                rangeOK,rangeRaw,usableOK,usableRaw,manaRaw=false,nil,false,nil,nil
            end
            local _,info=B.render(bridge,i,r.id,r.learned.value,spec,rangeOK,rangeRaw,usableOK,usableRaw,manaRaw,rangeSource,usableSource)
            B.renderPowerCost(bridge.tiles[i].manaCost,r.id,r.learned.value==true,1,noRage[spec.key])
            r.castTime=uint(S.safeField(info,"castTime"),10000) or 65535
            readings[i]=r;byKey[spec.key]=r
        end
        B.auras(bridge,H.specs,readings)
        -- The coordinated scheduler advances the dense tick once after every
        -- producer has run. Repeated paints of stale tiles cannot match it.
        local tick=(S.denseBridge.tick+1)%4294967296
        local bytes=S.bytes
        local parts={ns.wire.schemas.warriorPreview,bytes(S.setupSession,4),bytes(tick,4),bytes(level,1),
            bytes(S.updateRateMs,2),bytes(S.auraGeneration,1),bytes(#H.specs,1),bytes(S.bindingsValid and 2 or 0,1)}
        local settled=GetTime()>=(bridge.settledAt or math.huge)
        for i,spec in ipairs(H.specs) do
            local r=readings[i]
            local flags=G.code(r.learned)+4*G.code(r.usable)+16*G.code(r.mana)+64*G.code(r.range)+256*G.code(r.ready)+1024*G.code(r.aura)
            local usage=S.spellUseCode(spec.key)+(settled and bridge.absence and bridge.absence[i] and 4 or 0)
                +(settled and bridge.configured and bridge.configured[i] and 8 or 0)
            parts[#parts+1]=bytes(r.id,4)..bytes(binding(S,spec,r),2)..bytes(flags,2)..bytes(usage,1)..bytes(r.castTime,2)
        end
        local id,reach=X.nearbyProbe()
        local range
        if reach==5 then range=X.targetMeleeRange(id,reach,"WARRIOR") end
        parts[#parts+1]=S.executionBytes(2)..bytes(paint(combat,G.nativePlayerCombat(G.player("combat"))),1)
            ..bytes(currentStance(S),4)..bytes(currentSpell(S,attack,byKey["warrior.attack"]),1)
            ..bytes(currentSpell(S,heroic,byKey["warrior.heroicStrike"]),1)
            ..bytes(currentSpell(S,cleave,byKey["warrior.cleave"]),1)..bytes(bridge.auraRevision or 0,4)
        for i=1,3 do parts[#parts+1]=bytes(uint(S.setupTalentPoints and S.setupTalentPoints[i],100) or 255,1) end
        parts[#parts+1]=bytes(paint(melee,range),1)..bytes(equippedShield(S)+rendExclusion(S),1)
        local packet=table.concat(parts)
        local sum=S.adler32(packet)
        for i,d in ipairs(bridge.stamp) do
            local value=math.floor(sum/256^(i-1))%256/255
            d:SetColorTexture(value,value,value,1)
        end
        S.publishTransportPacket(ns.wire.ids.warriorPreview,packet..bytes(sum,4))
    end
    bridge.panel:SetScript("OnUpdate",function()
        local ok,err=pcall(render)
        H.lastError=not ok and S.describe(err) or nil
        if not ok then S.publishTransportPacket(ns.wire.ids.warriorPreview,nil) end
    end)
    S.profileScript(bridge.panel,"OnUpdate","Warrior bridge")
end
