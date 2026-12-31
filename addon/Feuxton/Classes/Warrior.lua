-- Warrior leveling observations. The app selects abilities and stances.
local _,ns=...
local H={
    coreSlotCount=2,
    specs=ns.spellCatalog.WARRIOR.specs,
    denseBridgeLayout=ns.spellPanelLayout("warrior-500-v1",{1,100/255,76/255})
}
ns.classes.WARRIOR=H
-- WRS1 is shared by already installed desktops. Keep its original table
-- order, length and checksum. The final four icons have a separate strip.
local mainCount=27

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
-- that the creature can bleed. Sample the requested unit on this tick.
-- Never infer a type from a creature name (e.g. Saltstone).
function H.rendExclusion(S,unit)
    local ok,name,id=pcall(UnitCreatureType,unit)
    if not ok then return 0 end
    local kind=uint(id,255)
    if kind and kind>0 then return kind==4 and 4 or kind==9 and 8 or 0 end
    if S.isSecret(name) or type(name)~="string" or name=="" then return 0 end
    local locale=S.readableCall(GetLocale)
    if locale~="enUS" and locale~="enGB" then return 0 end
    return name=="Elemental" and 4 or name=="Mechanical" and 8 or 0
end

local hoverKey,hoverFamily="warrior.mouseoverRend","Feuxton Mouseover Rend"
local rendSpec
for _,spec in ipairs(H.specs) do if spec.key=="warrior.rend" then rendSpec=spec end end

-- A separate combat-only macro must never fall through to selected Rend.
function H.extraCandidates(candidates)
    for _,c in ipairs(candidates) do
        if c.abilityKey==rendSpec.key then
            return {ns.state.hostileMouseoverCandidate(c,rendSpec.rankIDs,hoverKey,hoverFamily)}
        end
    end
    return {}
end

local yes,no={0,1,0,1},{1,0,0,1}
-- These learned spells can have an empty power-cost result. Bloodrage
-- and Reckless Swings cost health, so zero refers only to the rage pool.
local noRage={["warrior.attack"]=true,["warrior.charge"]=true,["warrior.bloodrage"]=true,["warrior.victoryRush"]=true,
    ["warrior.recklessness"]=true,["warrior.berserkerRage"]=true,["warrior.recklessSwings"]=true,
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

local function targetKind(S)
    local read=S.readableCall
    if read(UnitExists,"target")~=true then return 0 end
    local player=read(UnitIsPlayer,"target")
    if player==true then return 4 end
    if player~=false or read(UnitPlayerControlled,"target")~=false then return 0 end
    local rank=read(UnitClassification,"target")
    if rank=="worldboss" or read(UnitIsBossMob,"target")==true then return 3 end
    if rank=="elite" or rank=="rareelite" then return 2 end
    if rank=="normal" or rank=="rare" or rank=="trivial" or rank=="minus" then return 1 end
    return 0
end

-- A target's UNIT_COMBAT dodge can belong to somebody else's swing. Watch
-- only the player's explicit reactive spell notifications. The wrong stance
-- can hide usability, so this is a reason to check again in Battle, never
-- permission to attack. Overpower has no aura filter. Its WRS1 aura bits
-- carry true for this opportunity and otherwise stay unknown.
local function watchOverpower(S)
    local frame=CreateFrame("Frame")
    local read=S.readableCall
    local rank,shown,opportunity,base
    for _,spec in ipairs(H.specs) do
        if spec.key=="warrior.overpower" then base=spec.rankIDs[1];break end
    end
    local function matches(id)
        -- An activation can name the base ability. Keep spell delivery
        -- tied to the currently learned rank and reject unrelated ranks.
        return rank~=nil and not S.isSecret(id) and (id==rank or id==base)
    end
    local previous,previousTick,previousGeneration,previousSession
    local function listen(event)
        return pcall(frame.RegisterEvent,frame,event) and read(frame.IsEventRegistered,frame,event)==true
    end
    local function engaged()
        return read(UnitAffectingCombat,"player")==true and read(UnitExists,"target")==true
            and read(UnitCanAttack,"player","target")==true and read(UnitIsDeadOrGhost,"target")==false
            and read(UnitAffectingCombat,"target")==true
    end
    local function fresh(now)
        local p=opportunity
        return p and p.rank==rank and p.session==S.setupSession and p.generation==S.auraGeneration
            and type(now)=="number" and now>=p.at and now-p.at<4.5
    end
    local function activate(polled)
        local now=read(GetTime)
        if type(now)=="number" and not fresh(now) and engaged() then
            opportunity={rank=rank,session=S.setupSession,generation=S.auraGeneration,at=now,polled=polled}
        end
    end
    local function overlay()
        local api=S.safeField(C_SpellActivationOverlay,"IsSpellOverlayed") or IsSpellOverlayed
        if type(api)~="function" then return end
        local current=read(api,rank)
        if current==true or rank==base then return current end
        local first=read(api,base)
        if first==true then return true end
        if first==false and current==false then return false end
    end
    for _,event in ipairs({"PLAYER_TARGET_CHANGED","PLAYER_REGEN_ENABLED","PLAYER_DEAD",
            "PLAYER_LEAVING_WORLD","PLAYER_ENTERING_WORLD","UNIT_SPELLCAST_SUCCEEDED"}) do
        if not listen(event) then return function() end end
    end
    listen("COMBAT_TEXT_UPDATE")
    if listen("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE") then listen("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW") end
    frame:SetScript("OnEvent",function(_,event,arg,_,spellID)
        if event=="UNIT_SPELLCAST_SUCCEEDED" then
            if S.isSecret(arg) or arg=="player" and (S.isSecret(spellID) or matches(spellID)) then
                opportunity,previous=nil,nil
            end
            return
        elseif event=="SPELL_ACTIVATION_OVERLAY_GLOW_HIDE" then
            if S.isSecret(arg) or matches(arg) then opportunity,previous=nil,nil end
            if matches(arg) then shown=nil end
            return
        elseif event=="SPELL_ACTIVATION_OVERLAY_GLOW_SHOW" then
            if not matches(arg) or shown==rank then return end
            shown=rank -- Ignore repeated shows, including after expiry, until a matching hide.
        elseif event=="COMBAT_TEXT_UPDATE" then
            if not rank or S.isSecret(arg) or arg~="SPELL_ACTIVE" then return end
            local api=S.safeField(C_CombatText,"GetCurrentEventInfo") or GetCurrentCombatTextEventInfo
            local value=read(api)
            if not matches(value) then
                if type(value)~="string" or value=="" then return end
                local info=read(S.spellAPI.GetSpellInfo,rank)
                if S.safeField(info,"spellID")~=rank or S.safeField(info,"name")~=value then return end
            end
        else
            opportunity,previous=nil,nil
            if event~="PLAYER_TARGET_CHANGED" then shown=nil end
            return
        end
        activate(false)
    end)
    return function(spell)
        local learned=spell.learned.value==true and spell.id>0 and spell.id or nil
        if rank~=learned then opportunity,previous,shown=nil,nil,nil;rank=learned end
        if not rank then return end
        -- A glow already present on target selection is ambiguous. Only a
        -- public false-to-true edge on consecutive engaged ticks may start
        -- an opportunity. A continuously lit icon cannot extend its life.
        if read(UnitAffectingCombat,"player")==true then
            local tick=S.denseBridge.tick
            local state=overlay()
            if state==false and not engaged() then state=nil end
            if state==true and previous==false and previousSession==S.setupSession and
                previousGeneration==S.auraGeneration and (tick-previousTick)%4294967296==1 then
                activate(true)
            end
            previous,previousTick,previousSession,previousGeneration=state,tick,S.setupSession,S.auraGeneration
            if opportunity and opportunity.polled and state~=true then opportunity=nil end
        else
            previous,opportunity=nil,nil
        end
        if not opportunity then return end
        if not fresh(read(GetTime)) or not engaged() then opportunity=nil;return end
        spell.aura={status="observed",value=true}
    end
end

function H.initializePreview()
    local S=ns.state
    local G,B,X=ns.features.GroupContext,ns.features.SpellBridge,ns.features.ControlEffects
    if G.text(G.read(UnitClass,2,"player"),16)~="WARRIOR" then return end
    local observeOverpower=watchOverpower(S)
    local overpowerBase
    for _,spec in ipairs(H.specs) do
        if spec.key=="warrior.overpower" then overpowerBase=spec.rankIDs[1];break end
    end
    local bridge=B.create(S.hud,H.specs,true,B.compactGeometry)
    H.bridge=bridge;S.warriorNativePanel=bridge.panel
    bridge.panel:SetHeight(76)
    -- Third-row icons end at x108. This strip occupies x120..225,
    -- y80..83, above the resource bars that begin at y102.
    local supplement={}
    for i=1,18 do
        local c=bridge.panel:CreateTexture(nil,"OVERLAY")
        c:SetPoint("TOPLEFT",120+(i-1)*6,-54)
        c:SetSize(4,4)
        c:SetColorTexture(0,0,0,1)
        supplement[i]=c
    end
    bridge.supplement=supplement
    local function dot(x)
        local d=bridge.panel:CreateTexture(nil,"OVERLAY")
        d:SetSize(4,4);d:SetPoint("TOPLEFT",x,-58)
        ns.features.RangeTracking.initialize(d,1,.65,0,1)
        return d
    end
    local rankGlow,baseGlow=dot(236),dot(242)
    local function paintGlow(signal,id)
        local api=S.safeField(C_SpellActivationOverlay,"IsSpellOverlayed") or IsSpellOverlayed
        local ok,value
        if id and type(api)=="function" then ok,value=pcall(api,id) end
        if ok then paint(signal,value) else paint(signal,nil) end
    end
    local combat,heroic,cleave,attack,melee=dot(460),dot(466),dot(472),dot(478),dot(484)
    local hoverAura,hoverRange=dot(490),dot(496)
    ns.features.RangeTracking.paintColor(hoverAura,0,.25,1,1)
    local goreAura=dot(454)
    ns.features.RangeTracking.paintColor(goreAura,0,.25,1,1)
    local auraSpecs={}
    for i,spec in ipairs(H.specs) do auraSpecs[i]=spec end
    local hoverIndex=#auraSpecs+1
    auraSpecs[hoverIndex]={name=rendSpec.name,key=hoverKey,aura="mouseover",nativeAuraIDs=rendSpec.nativeAuraIDs,
        auraX=490,auraY=58,auraSize=4}
    -- Both talent ranks share 1323967. The proc is a separate helpful
    -- effect, not the passive or the same-name triggered heal (1323968).
    local goreIndex=hoverIndex+1
    auraSpecs[goreIndex]={name="Gore Drinker",key="warrior.goreDrinker",aura="player",exactAuraID=1323969,
        auraX=454,auraY=58,auraSize=4}
    -- The last spell row ends by y=52. These optional two-pixel
    -- cells sit above the eight independent native dots at y=58.
    local evidence={}
    for i=1,7 do
        local c=bridge.panel:CreateTexture(nil,"OVERLAY")
        c:SetPoint("TOPLEFT",460+(i-1)*6,-54)
        c:SetSize(2,2)
        c:SetColorTexture(0,0,0,1)
        evidence[i]=c
    end
    bridge.rendCells=evidence
    local generation=1
    local function renderEnemies(sum,gen,mouse)
        local selected=S.publicCreature("target") or 0
        local hover=S.publicCreature("mouseover") or 0
        if gen~=S.auraGeneration or mouse~=generation then return end
        S.paintEnemyStrip(evidence,"WRE1",sum,gen,mouse,selected,hover,0)
    end
    local events=CreateFrame("Frame")
    events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
    events:SetScript("OnEvent",function()generation=generation%4294967295+1 end)
    local function identity()
        local ok,guid=pcall(UnitGUID,"mouseover")
        if not ok then return end
        if S.isSecret(guid) then return "" end -- Only the current hover generation is available.
        if type(guid)=="string" and #guid<=64 and guid:match("^Creature%-%w[%w%-]*$") then return guid end
    end
    -- Only emit an extension for a separate, visible, living and engaged NPC.
    -- Its binding and range belong to this hover, never the selected enemy.
    local function hoverPacket(r,observation,settled)
        local read=S.readableCall
        if not S.bindingsValid or r.learned.value~=true or G.player("combat").value==false
            or read(UnitExists,"mouseover")~=true then return end
        local start,guid=generation,identity()
        if not guid or read(UnitIsUnit,"mouseover","target")~=false or read(UnitAffectingCombat,"mouseover")~=true
            or read(UnitCanAttack,"player","mouseover")~=true or read(UnitIsDeadOrGhost,"mouseover")~=false
            or read(UnitIsVisible,"mouseover")~=true or read(UnitPlayerControlled,"mouseover")~=false
            or ns.features.TankAggro.isSelectedTotem("mouseover") or H.rendExclusion(S,"mouseover")~=0 then return end
        local entry=S.managedSpells.delivery("WARRIOR",hoverFamily)
        if not entry or entry.id~=r.id or entry.combatMouseoverKey~=hoverKey then return end
        local code=S.compactBindingCode(entry.key)
        if code==0 or code==binding(S,rendSpec,r) then return end
        local ok,raw=pcall(S.spellAPI.IsSpellInRange,r.id,"mouseover")
        if not ok then return end
        if not S.isSecret(raw) and type(raw)=="number" then raw=raw==1 end
        local flags=paint(hoverRange,raw)+4*G.code(observation.aura)
        if settled and bridge.configured and bridge.configured[hoverIndex] then flags=flags+16 end
        if generation~=start or identity()~=guid or read(UnitExists,"mouseover")~=true then return end
        return S.bytes(start,4)..S.bytes(code,2)..S.bytes(flags,1)..S.bytes(#guid,1)..guid
    end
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
        local rend=byKey[rendSpec.key]
        readings[hoverIndex]={id=rend.id,learned=rend.learned}
        -- This observation-only slot always watches the exact effect. Whether
        -- the passive is learned is a separate public reading below.
        readings[goreIndex]={id=auraSpecs[goreIndex].exactAuraID,learned=G.scalar(true)}
        B.auras(bridge,auraSpecs,readings)
        observeOverpower(byKey["warrior.overpower"])
        -- The coordinated scheduler advances the dense tick once after every
        -- producer has run. Repeated paints of stale tiles cannot match it.
        local tick=(S.denseBridge.tick+1)%4294967296
        local bytes=S.bytes
        local parts={ns.wire.schemas.warriorPreview,bytes(S.setupSession,4),bytes(tick,4),bytes(level,1),
            bytes(S.updateRateMs,2),bytes(S.auraGeneration,1),bytes(mainCount,1),bytes(S.bindingsValid and 2 or 0,1)}
        local addition={"WAX1",bytes(S.auraGeneration,1),bytes(0,1)}
        local settled=GetTime()>=(bridge.settledAt or math.huge)
        for i,spec in ipairs(H.specs) do
            local r=readings[i]
            local flags=G.code(r.learned)+4*G.code(r.usable)+16*G.code(r.mana)+64*G.code(r.range)+256*G.code(r.ready)+1024*G.code(r.aura)
            local usage=S.spellUseCode(spec.key)+(settled and bridge.absence and bridge.absence[i] and 4 or 0)
                +(settled and bridge.configured and bridge.configured[i] and 8 or 0)
            local slots=i<=mainCount and parts or addition
            slots[#slots+1]=bytes(r.id,4)..bytes(binding(S,spec,r),2)..bytes(flags,2)..bytes(usage,1)..bytes(r.castTime,2)
        end
        local id,reach=X.nearbyProbe()
        local range
        if reach==5 then range=X.targetMeleeRange(id,reach,"WARRIOR") end
        parts[#parts+1]=S.executionBytes(2)..bytes(paint(combat,G.nativePlayerCombat(G.player("combat"))),1)
            ..bytes(currentStance(S),4)..bytes(currentSpell(S,attack,byKey["warrior.attack"]),1)
            ..bytes(currentSpell(S,heroic,byKey["warrior.heroicStrike"]),1)
            ..bytes(currentSpell(S,cleave,byKey["warrior.cleave"]),1)..bytes(bridge.auraRevision or 0,4)
        for i=1,3 do parts[#parts+1]=bytes(uint(S.setupTalentPoints and S.setupTalentPoints[i],100) or 255,1) end
        parts[#parts+1]=bytes(paint(melee,range),1)..bytes(equippedShield(S)+H.rendExclusion(S,"target"),1)
        local known=S.bookAPI.IsSpellKnown or IsSpellKnown
        local goreFlags=G.code(G.read(known,1,1323967))+4*G.code(readings[goreIndex].aura)
            +64*G.code(G.read(known,1,1310185))
        if settled and bridge.configured and bridge.configured[goreIndex] then
            goreFlags=goreFlags+16+(bridge.absence[goreIndex] and 32 or 0)
        end
        parts[#parts+1]=bytes(goreFlags,1)
        parts[#parts+1]=hoverPacket(rend,readings[hoverIndex],settled)
        local packet=table.concat(parts)
        local sum=S.adler32(packet)
        for i,d in ipairs(bridge.stamp) do
            local value=math.floor(sum/256^(i-1))%256/255
            d:SetColorTexture(value,value,value,1)
        end
        evidence[1]:SetColorTexture(0,0,0,1)
        supplement[1]:SetColorTexture(0,0,0,1)
        if #H.specs==mainCount+4 and S.auraGeneration==packet:byte(16) then
            local good,err=pcall(function()
                local op=byKey["warrior.overpower"]
                local id=op.learned.value==true and op.id>0 and op.id or nil
                local base=overpowerBase
                paintGlow(rankGlow,id)
                paintGlow(baseGlow,id and id~=base and base or nil)
                addition[3]=bytes(targetKind(S),1)
                if S.auraGeneration==packet:byte(16) then
                    S.paintCheckedStrip(supplement,table.concat(addition),sum)
                end
            end)
            H.supplementError=not good and S.describe(err) or nil
        end
        local good,err=pcall(renderEnemies,sum,packet:byte(16),generation)
        H.enemyError=not good and S.describe(err) or nil
        S.publishTransportPacket(ns.wire.ids.warriorPreview,packet..bytes(sum,4))
    end
    bridge.panel:SetScript("OnUpdate",function()
        local ok,err=pcall(render)
        H.lastError=not ok and S.describe(err) or nil
        if not ok then S.publishTransportPacket(ns.wire.ids.warriorPreview,nil) end
    end)
    S.profileScript(bridge.panel,"OnUpdate","Warrior bridge")
end
