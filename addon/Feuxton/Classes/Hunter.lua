-- Hunter owns its native atlas; shared code owns framing and public transport.
local _, ns = ...
local S = ns.state
local H = {
    denseBridgeLayout={key="hunter-500-v1",width=500,narrowHunter=true,gridPitch=1,
        gauges=133,units=133,unitHeight=14,activity=14,headerActivity=true,headerTargetAuras=true,resources=133,
        setup=147,grid=147,roster=147,rosterX=174,rosterPitch=108,rosterColumns=3,
        nativeVitalsTop=170,nativeVitalsHeight=110,nativeSignalsTop=280,
        coreStamp=136,targetStamp=150,guideStamp=156,marker={32/255,224/255,116/255}},
    nativeLayout={width=500,columns=12,x=4,pitch=41,secondPitch=38,firstRow=32,rowPitch=26,iconSize=16,dialX=18,secondDialX=16,learnedY=18,
        signalX=16,signalY=22,signalSpacing=6,aspectLearnedX=12,aspectFilterSize=10,
        player=84,target=109,auraX=8,auraSize=18,auraPitch=20,auraIconY=6,auraMarkerY=2,
        filteredTop=18,playerFlagsY=26,feignX=28},
}
ns.classes.HUNTER=H

-- Empty slots show the game. The header and presence dots must always have
-- a black background, even when the world behind the HUD is bright green.
function H.auraHeader(parent)
    local bg=parent:CreateTexture(nil,"BACKGROUND")
    bg:SetPoint("TOPLEFT",0,0)
    bg:SetSize(H.nativeLayout.width,H.nativeLayout.auraIconY)
    bg:SetColorTexture(0,0,0,1)
    return bg
end

-- Anchor to the native button so the game owns visibility, including pooled
-- buttons with restricted aura state. Back the reader's search margin too.
function H.auraBacking(parent,x,y,isPlayer)
    local bg=parent:CreateTexture(nil,"BACKGROUND")
    bg:SetPoint("TOPLEFT",x-2,-y)
    bg:SetSize(H.nativeLayout.auraSize+4,H.nativeLayout.auraSize+(isPlayer and 1 or 0))
    bg:SetColorTexture(0,0,0,1)
    return bg
end

local stingKey="hunter.serpentSting"
local mouseoverKey="hunter.mouseoverSting"
local mouseoverFamily="Feuxton Mouseover Serpent Sting"
local mouseoverStatus={outOfCombat=1,bindingUnavailable=2,noMouseover=3,existenceUnavailable=4,
    restricted=5,guidUnavailable=6,guidInvalid=7,byteLimit=8,slotLimit=9,hoverChanged=10,producerError=11,packed=12}
H.mouseoverStingStatus=mouseoverStatus

-- This is a single NPC exception for Sting, not general Elemental immunity.
-- A restricted GUID can leave the public name readable in Ragefire Chasm.
-- A missing bit never proves that the spell will land.
function H.isMoltenElemental(unit,identity)
    local read=S.readableCall
    local entry=read(UnitCreatureID,unit)
    if type(entry)=="number" and entry>0 then return entry==11321 end
    local guid=identity or read(UnitGUID,unit)
    if guid and guid~=ns.wire.hunterMouseoverToken then
        if type(guid)~="string" then return nil end
        local id=guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-%x+$")
        if id then return id=="11321" end
        return nil
    end
    if read(UnitName,unit)=="Molten Elemental" and read(GetRealZoneText)=="Ragefire Chasm"
        and read(UnitIsPlayer,unit)==false and read(UnitPlayerControlled,unit)==false then
        return true
    end
end

local petCommandName="Feuxton Hunter Pet Attack"
local petFollowCommandName="Feuxton Pet Follow"
local petModes={PET_MODE_ASSIST=1,PET_MODE_DEFENSIVE=2,PET_MODE_DEFENSIVEASSIST=2,PET_MODE_AGGRESSIVE=3,PET_MODE_PASSIVE=4}
H.petAttackPackedSize=17
H.petFollowPackedSize=19
local petIdentity,passiveHeld

local function activeFlag(value)
    if S.isSecret(value) then return end
    if value==true or value==1 then return true end
    if value==false or value==0 then return false end
end

local function activeMode(states,uncertain)
    if states[4]==true then return 4 end
    if uncertain or states[4]~=false then return end
    local active
    for mode=1,3 do
        if states[mode]==true then
            if active then return end
            active=mode
        end
    end
    return active
end

local function modeForToken(name,token)
    if type(name)~="string" or activeFlag(token)~=true then return end
    local direct=petModes[name]
    if direct then return direct end
    if name:sub(1,4)=="PET_" then return end
    local matched
    for key,mode in pairs(petModes) do
        local localized=S.safeField(_G,key)
        if localized==name then
            if matched and matched~=mode then return end
            matched=mode
        end
    end
    return matched
end

local function field(object,key) return object[key] end
local function widgetField(widget,key)
    if S.isSecret(widget) or type(widget)~="table" and type(widget)~="userdata" then return end
    return S.readableCall(field,widget,key)
end

local function stockCheck(button,slot)
    if S.readableCall(widgetField(button,"GetID"),button)~=slot
        or S.readableCall(widgetField(button,"IsVisible"),button)~=true then return end
    local read=widgetField(button,"GetChecked")
    if type(read)~="function" then return end
    local ok,checked=pcall(read,button)
    if ok then return checked end
end

local function recordStance(states,raw,mode,value)
    local active=activeFlag(value)
    states[mode]=active
    if S.isSecret(value) then raw[mode]=value;return true end
    raw[mode]=active
end

local function nativeStances(slots,states,raw)
    local function available(mode)
        local value=raw[mode]
        return S.isSecret(value) or type(value)=="boolean"
    end
    -- The desktop cannot interpret an aggressive mode hidden outside these
    -- three fixed stance dots. Do not qualify an uncertain fourth slot.
    raw.canRelease=available(1) and available(2) and available(4) and (not slots[3] or states[3]==false)
    return raw
end

local function checkedStockMode(slots)
    -- Both the bar's indexed children and the named stock buttons use the
    -- actual action slot. Visibility is checked on the button itself.
    local buttons=widgetField(PetActionBar,"actionButtons")
    local states,raw={},{}
    local uncertain,restricted
    for mode,slot in pairs(slots) do
        local indexed=widgetField(buttons,slot)
        local checked=stockCheck(indexed,slot)
        if not S.isSecret(checked) and activeFlag(checked)==nil then
            local named=S.safeField(_G,"PetActionButton"..slot)
            if named~=indexed then checked=stockCheck(named,slot) end
        end
        if recordStance(states,raw,mode,checked) then restricted=true end
        if states[mode]==nil then uncertain=true end
    end
    return activeMode(states,uncertain),restricted and nativeStances(slots,states,raw) or nil
end

function H.observePetStance()
    local exists=S.readableCall(UnitExists,"pet")
    if exists~=true then
        if passiveHeld then return nil,nil,true end
        return
    end
    local identity=S.readableCall(UnitGUID,"pet")
    if type(identity)=="string" and identity~="" then
        if petIdentity and identity~=petIdentity then passiveHeld=false end
        petIdentity=identity
    end
    local slots,states,raw={},{},{}
    local uncertain,ambiguous,restricted
    if type(GetPetActionInfo)=="function" then
        for slot=1,10 do
            local ok,name,_,token,active=pcall(GetPetActionInfo,slot)
            if not ok or S.isSecret(name) or S.isSecret(token) then uncertain=true
            else
                local mode=modeForToken(name,token)
                if mode then
                    if recordStance(states,raw,mode,active) then restricted=true end
                    if mode==4 and states[mode]==true then passiveHeld=true;return nil,4,true end
                    if slots[mode] then ambiguous=true end
                    slots[mode]=slot
                    if states[mode]==nil then uncertain=true end
                end
            end
        end
    end
    local mode=activeMode(states,uncertain or ambiguous)
    local native
    if not mode and not ambiguous and slots[4] then
        if restricted then native=nativeStances(slots,states,raw) end
        local stockNative
        mode,stockNative=checkedStockMode(slots)
        if stockNative and (not native or not native.canRelease and stockNative.canRelease) then native=stockNative end
    end
    if mode==4 then passiveHeld=true;return nil,4,true end
    if mode then passiveHeld=false;return mode,mode end
    if passiveHeld then return nil,nil,true,native end
    return 0,nil,nil,native
end

local function petFollowBinding()
    if not S.bindingsValid then return 0 end
    local entry=S.managedSpells.delivery("HUNTER",petFollowCommandName)
    if not entry or entry.petFollow~=true or entry.id~=0 or entry.unit~="pet"
        or S.readableCall(UnitExists,"pet")~=true or S.readableCall(UnitIsDeadOrGhost,"pet")~=false then return 0 end
    return S.compactBindingCode(entry.key)
end

-- The optional tail shares the command's session, tick, target and checksum.
-- Live pet slots are never joined to cached spellbook or setup rows.
local function tri(value)
    if value==true then return 2 end
    return value==false and 1 or 0
end
local function petDetail(room)
    local P=ns.features.PetSupport
    if room<18 or not S.bindingsValid or not P or not P.hunterRows or S.readableCall(UnitExists,"pet")~=true then return end
    local dead=S.readableCall(UnitIsDeadOrGhost,"pet")
    if type(dead)~="boolean" then return end
    -- Only offer food away from a hostile selection. Never displace a
    -- combat skill page or a command to revive a dead pet.
    local feed=not dead and ns.features.HunterFeeding and
        (S.readableCall(UnitExists,"target")==false or S.readableCall(UnitCanAttack,"player","target")==false)
        and S.readableCall(ns.features.HunterFeeding.row)
    local victim,match,token=0,0,0
    local threat=ns.features.HunterPetThreat
    if not dead and not feed and threat and threat.read then victim,match=threat.read() end
    local rows=feed and {feed} or P.hunterRows(dead,match==3)
    if #rows==0 or #rows>4 or 6+(dead and 12 or 13)*#rows>room then return end
    if not dead then
        local identity=rows[1].identity
        if not identity then return end
        -- Exact GUID is checked on every binding. A compact stable tag
        -- scopes the app's autocast restoration to the same pet.
        token=5381
        for i=1,#identity do token=(token*33+identity:byte(i))%4294967296 end
        if token==0 then return end
    end
    local parts={S.bytes(token,4),string.char((dead and 1 or 0)+victim*2+match*16,#rows)}
    for _,row in ipairs(rows) do
        local flags=(row.ready and 1 or 0)+tri(row.inRange)*2+(row.allowed and 8 or 0)+tri(row.auto)*16+(row.melee and 64 or 0)
        parts[#parts+1]=string.char(row.slot+row.kind*16,flags)..S.bytes(row.id,4)
            ..S.bytes(row.key,2)..S.bytes(row.off,2)..S.bytes(row.on,2)
    end
    -- Keep the 12-byte rows contiguous. Only live skills spend pet focus.
    if not dead then
        for _,row in ipairs(rows) do
            local cost=row.focusCost
            if S.isSecret(cost) or type(cost)~="number" or cost<0 or cost>254 or cost%1~=0 then cost=255 end
            parts[#parts+1]=string.char(cost)
        end
    end
    return table.concat(parts)
end
H.maxPetDetail=6+13*4
-- Class declarations load before optional pet telemetry. Look up the reader
-- at sampling time and retain the stock comparison in a reduced module set.
local function petTargetMatches()
    local threat=ns.features.HunterPetThreat
    if threat and threat.matchesTarget then return threat.matchesTarget() end
    return S.readableCall(UnitIsUnit,"pettarget","target")
end
function H.petAttackPacket(tick,mode,observedMode,passive,includeFollow,budget)
    local target=S.readableCall(UnitExists,"target")==true and S.readableCall(UnitCanAttack,"player","target")==true
        and S.readableCall(UnitIsDeadOrGhost,"target")==false
    local aggressive=observedMode==3
    local follow=includeFollow and petFollowBinding() or 0
    local detail
    if budget then
        local ok,value=pcall(petDetail,budget-(follow~=0 and H.petFollowPackedSize or H.petAttackPackedSize))
        if ok then detail=value end
    end
    if not target and not passive and not aggressive and follow==0 and not detail then return end
    local speed=target and S.readableCall(GetUnitSpeed,"target")
    local moving=0
    if type(speed)=="number" and speed>=0 and speed<math.huge then moving=speed>0 and 2 or 1 end
    local binding=0
    local nativeRequired=passive and observedMode~=4
    if target and (nativeRequired and S.readableCall(UnitExists,"pet")==true or not passive and mode~=nil)
        and S.bindingsValid and S.readableCall(UnitIsDeadOrGhost,"pet")==false
        and petTargetMatches()~=true then
        local entry=S.managedSpells.delivery("HUNTER",petCommandName)
        binding=entry and entry.petCommand and entry.id==0 and S.compactBindingCode(entry.key) or 0
    end
    if binding==0 and moving==0 and not passive and not aggressive and follow==0 and not detail then return end
    -- A historical hold advertises an exact key lease only for the desktop's
    -- independent native stance check. Confirmed current Passive has no key.
    local flags=(binding~=0 and mode or aggressive and 3 or 0)+moving*4+(passive and 16 or 0)+(nativeRequired and 32 or 0)+(follow~=0 and 64 or 0)
    local body=ns.wire.schemas.hunterPetAttack..S.bytes(S.setupSession,4)..S.bytes(tick,4)..S.bytes(S.auraGeneration,1)
        ..S.bytes(flags+(detail and 128 or 0),1)..S.bytes(binding,2)
    if follow~=0 then body=body..S.bytes(follow,2) end
    if detail then body=body..detail end
    return body..S.bytes(S.adler32(body),4)
end

function H.feignDeath()
    local ok,feigning=pcall(UnitIsFeignDeath,"player")
    local restricted=ok and S.isSecret(feigning)
    if ok and not restricted and feigning==true then return true end
    -- A readable exact aura can confirm Feign Death when the unit query
    -- does not. Missing or restricted aura data cannot prove it cleared.
    local auras=C_UnitAuras
    if type(auras)=="table" and S.safeField(S.readableCall(auras.GetPlayerAuraBySpellID,5384),"spellId")==5384 then return true end
    if restricted then return nil,feigning end
    if ok and feigning==false then return false end
end

local feignDot
local feignActive,feignClear={0,1,0,1},{.2,.2,.2,1}
function H.paintRestrictedFeignDeath(value)
    if not S.isSecret(value) or not S.playerPanel then return false end
    local range=ns.features.RangeTracking
    if not feignDot then
        feignDot=S.playerPanel:CreateTexture(nil,"OVERLAY")
        feignDot:SetSize(4,4)
        feignDot:SetPoint("TOPLEFT",S.hud,"TOPLEFT",H.nativeLayout.feignX,-H.nativeLayout.playerFlagsY)
        range.initialize(feignDot,1,.65,0,1)
    end
    local ok,painted=pcall(range.paintBoolean,feignDot,value,feignActive,feignClear)
    if ok and painted==true then return true end
    range.paintColor(feignDot,1,.65,0,1)
    return false
end

function H.stingSpec()
    for index,spec in ipairs(S.hunterSpecs or {}) do
        if spec.key==stingKey then return index,spec end
    end
end

function H.extraCandidates(candidates)
    local extra={{id=0,name=petCommandName,unit="target",petCommand=true,abilityKey="hunter.petAttack"}}
    local pets=ns.features.PetSupport
    if pets and pets.hunterCandidates then pets.hunterCandidates(extra) end
    if ns.features.HunterFeeding then ns.features.HunterFeeding.candidates(extra) end
    for _,candidate in ipairs(candidates) do
        if candidate.abilityKey=="hunter.feignDeath" then
            extra[#extra+1]={id=0,name=petFollowCommandName,unit="pet",petFollow=true,abilityKey="hunter.petFollow"}
            break
        end
    end
    local _,spec=H.stingSpec()
    if not spec or not spec.ids then return extra end
    for _,candidate in ipairs(candidates) do
        if candidate.abilityKey==stingKey then
            for rank,id in ipairs(spec.ids) do
                if id==candidate.id then
                    local subtext=S.readableCall(S.spellAPI.GetSpellSubtext or GetSpellSubtext,id)
                    if type(subtext)~="string" or subtext=="" then
                        local locale=S.readableCall(GetLocale)
                        if locale~="enUS" and locale~="enGB" then return extra end
                        subtext="Rank "..rank
                    end
                    -- A fixed rank and a single secure recipient clause give
                    -- no path to the selected target or the Hunter's pet.
                    if #subtext>48 or subtext:find("[%c%[%]();]") or candidate.name:find("[%c%[%]();]") then return extra end
                    extra[#extra+1]={id=id,name=candidate.name,abilityKey=mouseoverKey,unit="mouseover",managedName=mouseoverFamily,
                        combatMouseoverSpell=candidate.name.."("..subtext..")"}
                    return extra
                end
            end
        end
    end
    return extra
end

local function publicMouseover(fn)
    if type(fn)~="function" then return end
    local ok,value=pcall(fn,"mouseover")
    if not ok then return end
    if S.isSecret(value) then return nil,true end
    return value
end

function H.mouseoverIdentity()
    local guid,restricted=publicMouseover(UnitGUID)
    -- A local token owns this hover generation without identifying the NPC.
    if restricted then return ns.wire.hunterMouseoverToken end
    if type(guid)~="string" then return nil,mouseoverStatus.guidUnavailable end
    if #guid==0 or #guid>64 or guid:find("[^%w%-]") then return nil,mouseoverStatus.guidInvalid end
    return guid
end

local hover
local function changeHover(identity)
    hover.identity=identity
    hover.generation=hover.generation%4294967295+1
    H.mouseoverStingGeneration=hover.generation
end

local function currentHover(identity)
    if not hover then
        hover={generation=0}
        local events=CreateFrame("Frame")
        events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
        events:SetScript("OnEvent",function() changeHover(nil) end)
    end
    if hover.identity~=identity then changeHover(identity) end
    return hover.generation
end

local function indexedStingAura(api,spec,rank)
    if type(api.GetAuraDataByIndex)~="function" then return end
    local complete=true
    for index=1,40 do
        local ok,aura=pcall(api.GetAuraDataByIndex,"mouseover",index,"HARMFUL")
        if not ok or S.isSecret(aura) then return end
        if aura==nil then
            if complete then return false end
            return
        end
        local id=S.safeField(aura,"spellId")
        if type(id)~="number" or id~=id or id<1 or id>=2147483648 or id~=math.floor(id) then complete=false
        else
            if id==rank then return true end
            for _,stingID in ipairs(spec.ids) do if id==stingID then return true end end
        end
        if S.safeField(aura,"name")==spec.name then return true end
    end
end

local function exactStingAuraResult(id,ok,...)
    -- A restricted exact lookup can return no values. Only an explicit nil
    -- result for an independently confirmed public rank proves its absence.
    if not ok or select("#",...)==0 then return end
    local aura=...
    if S.isSecret(aura) then return end
    if aura==nil then return false end
    if S.safeField(aura,"spellId")==id and S.safeField(aura,"isHarmful")~=false then return true end
end

local function exactStingRank(api,secrets,id)
    if S.readableCall(secrets.ShouldSpellAuraBeSecret,id)==false then
        return exactStingAuraResult(id,pcall(api.GetUnitAuraBySpellID,"mouseover",id))
    end
end

local function stingAura(spec,rank)
    local api=type(C_UnitAuras)=="table" and C_UnitAuras
    if not api then return end
    local indexed=indexedStingAura(api,spec,rank)
    if indexed~=nil then return indexed end
    local secrets=type(C_Secrets)=="table" and C_Secrets
    if not secrets or type(api.GetUnitAuraBySpellID)~="function" then return end
    local observed=exactStingRank(api,secrets,rank)
    if observed==true then return true end
    local allAbsent=observed==false
    for _,id in ipairs(spec.ids) do
        if id~=rank then
            observed=exactStingRank(api,secrets,id)
            if observed==true then return true end
            if observed~=false then allAbsent=false end
        end
    end
    if allAbsent then return false end
end

function H.mouseoverStingPacket(tick,budget,noFreeSlot)
    if ns.features.GroupContext.player("combat").value==false then return nil,mouseoverStatus.outOfCombat end
    local read=S.readableCall
    local exists,restricted=publicMouseover(UnitExists)
    local identity,status
    if exists==true then identity,status=H.mouseoverIdentity()
    else status=restricted and mouseoverStatus.restricted or exists==false and mouseoverStatus.noMouseover or mouseoverStatus.existenceUnavailable end
    if not identity then
        if hover and hover.identity then changeHover(nil) end
        return nil,status
    end
    -- Five dense header bytes and the packet body after schema/session.
    if noFreeSlot then return nil,mouseoverStatus.slotLimit end
    if 32+#identity>budget then return nil,mouseoverStatus.byteLimit end
    if not S.bindingsValid then return nil,mouseoverStatus.bindingUnavailable end
    local generation=currentHover(identity)
    local index,spec=H.stingSpec()
    local tile=index and S.tiles[index]
    local primary=tile and S.preferredMapping(tile.mappings)
    local M=S.managedSpells
    local binding=M and M.delivery("HUNTER",mouseoverFamily)
    if not primary or not binding or binding.combatMouseoverKey~=mouseoverKey or binding.key==primary.key then return nil,mouseoverStatus.bindingUnavailable end
    local rank=S.boundSpellIDForMapping(tile,primary)
    if binding.id~=rank then return nil,mouseoverStatus.bindingUnavailable end
    local key=S.compactBindingCode(binding.key)
    if key==0 then return nil,mouseoverStatus.bindingUnavailable end

    local targetGeneration=S.auraGeneration
    local dead,attackable=read(UnitIsDeadOrGhost,"mouseover"),read(UnitCanAttack,"player","mouseover")
    local visible=read(UnitIsVisible,"mouseover")
    local sameAsTarget=read(UnitIsUnit,"mouseover","target")
    if sameAsTarget==nil and read(UnitExists,"target")==false then sameAsTarget=false end
    local enemyCombat=read(UnitAffectingCombat,"mouseover")
    local self=read(UnitIsUnit,"mouseover","player")
    local aura,inRange,healthEnough,damage
    local use=S.spellUseCode(stingKey)
    if use~=1 and dead==false and attackable==true and visible==true and sameAsTarget==false and enemyCombat==true and self==false then
        if type(S.spellAPI.IsSpellInRange)=="function" then inRange=read(S.spellAPI.IsSpellInRange,rank,"mouseover")
        else inRange=read(IsSpellInRange,spec.name,"mouseover") end
        if inRange==1 then inRange=true elseif inRange==0 then inRange=false end
        if inRange==true then
            aura=stingAura(spec,rank)
            if aura~=true then
                damage=S.parseStingDamage(read(S.spellAPI.GetSpellDescription or GetSpellDescription,rank))
                local health=damage and read(UnitHealth,"mouseover") or nil
                if type(health)=="number" and health>=0 and health<math.huge then healthEnough=health>=damage end
            end
        end
    end
    local totem=dead==false and attackable==true and ns.features.TankAggro.isSelectedTotem("mouseover")
    local molten=not totem and dead==false and attackable==true and H.isMoltenElemental("mouseover",identity)
    if publicMouseover(UnitExists)~=true or H.mouseoverIdentity()~=identity or generation~=hover.generation or targetGeneration~=S.auraGeneration then
        return nil,mouseoverStatus.hoverChanged
    end
    local flags=tri(exists)+tri(dead)*4+tri(attackable)*16+tri(visible)*64+tri(sameAsTarget)*256+tri(enemyCombat)*1024+tri(aura)*4096+tri(inRange)*16384
    local packet=ns.wire.schemas.hunterMouseoverSting..S.bytes(S.setupSession,4)..S.bytes(tick,4)..S.bytes(targetGeneration,1)
        ..S.bytes(generation,4)..S.bytes(rank,4)..S.bytes(key,2)..S.bytes(use,1)..S.bytes(flags,2)
        ..S.bytes(tri(healthEnough)+tri(self)*4+(totem and 32 or molten and 16 or 0),1)..S.bytes(damage or 0,3)..S.bytes(#identity,1)..identity
    return packet..S.bytes(S.adler32(packet),4),mouseoverStatus.packed
end

function H.nativeTile(index)
    local L=H.nativeLayout
    -- Keep the first twelve slots fixed. The lower row now holds thirteen
    -- slots side by side, each with a 16px icon and a full 22px cooldown.
    if index>L.columns then return 3+(index-L.columns-1)*L.secondPitch,L.firstRow+L.rowPitch end
    return L.x+(index-1)*L.pitch,L.firstRow
end

function ns.configureHunterCompact()
    local S,L=ns.state,H.nativeLayout
    local function point(widget,parent,x,y)
        widget:ClearAllPoints();widget:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
    end
    for i,tile in ipairs(S.tiles) do
        local x,y=H.nativeTile(i)
        point(tile,S.hud,x,y);tile:SetSize(i>L.columns and L.secondPitch or L.pitch,L.rowPitch)
        tile.icon:SetSize(L.iconSize,L.iconSize)
        point(tile.dial,tile,i>L.columns and L.secondDialX or L.dialX,0)
        tile.learnedDot:SetSize(4,4);point(tile.learnedDot,tile,0,L.learnedY)
        tile.label:Hide();tile.binding:Hide();tile:EnableMouse(false);tile:Show()
        for j,dot in ipairs(tile.visualSignals) do
            dot:SetSize(4,4);point(dot,tile,L.signalX+(j-1)*L.signalSpacing,L.signalY)
        end
    end
    point(S.playerPanel,S.hud,0,L.player)
    point(S.auraMirror,S.hud,0,L.target)
end
