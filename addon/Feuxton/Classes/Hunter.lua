-- Hunter owns its native atlas; shared code owns framing and public transport.
local _, ns = ...
local S = ns.state
local H = {
    denseBridgeLayout={key="hunter-slim-v1",gauges=172,units=172,unitHeight=20,activity=14,headerActivity=true,headerTargetAuras=true,resources=172,setup=192,grid=192,roster=192,coreStamp=136,targetStamp=150,guideStamp=156,marker={0.5,1,0.25}},
    nativeLayout={columns=12,x=4,pitch=55,firstRow=32,rowPitch=38,player=112,target=140,filteredTop=18},
}
ns.classes.HUNTER=H

local stingKey="hunter.serpentSting"
local mouseoverKey="hunter.mouseoverSting"
local mouseoverFamily="Feuxton Mouseover Serpent Sting"

function H.stingSpec()
    for index,spec in ipairs(S.hunterSpecs or {}) do
        if spec.key==stingKey then return index,spec end
    end
end

function H.extraCandidates(candidates)
    local _,spec=H.stingSpec()
    if not spec or not spec.ids then return {} end
    for _,candidate in ipairs(candidates) do
        if candidate.abilityKey==stingKey then
            for rank,id in ipairs(spec.ids) do
                if id==candidate.id then
                    local subtext=S.readableCall(S.spellAPI.GetSpellSubtext or GetSpellSubtext,id)
                    if type(subtext)~="string" or subtext=="" then
                        local locale=S.readableCall(GetLocale)
                        if locale~="enUS" and locale~="enGB" then return {} end
                        subtext="Rank "..rank
                    end
                    -- A fixed rank and a single secure recipient clause give
                    -- no path to the selected target or the Hunter's pet.
                    if #subtext>48 or subtext:find("[%c%[%]();]") or candidate.name:find("[%c%[%]();]") then return {} end
                    return {{id=id,name=candidate.name,abilityKey=mouseoverKey,unit="mouseover",managedName=mouseoverFamily,
                        combatMouseoverSpell=candidate.name.."("..subtext..")"}}
                end
            end
        end
    end
    return {}
end

local function mouseoverGUID()
    local guid=S.readableCall(UnitGUID,"mouseover")
    if type(guid)=="string" and #guid>0 and #guid<=40 and not guid:find("[^%w%-]") then return guid end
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

local function stingAura(spec,rank)
    local api=type(C_UnitAuras)=="table" and C_UnitAuras
    if not api or type(api.GetAuraDataByIndex)~="function" then return end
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

local function tri(value)
    return value==true and 2 or value==false and 1 or 0
end

function H.mouseoverStingPacket(tick,budget)
    if budget<33 or not S.bindingsValid or ns.features.GroupContext.player("combat").value==false then return end
    local read=S.readableCall
    local exists=read(UnitExists,"mouseover")
    local identity=exists==true and mouseoverGUID() or nil
    if not identity then
        if hover and hover.identity then changeHover(nil) end
        return
    end
    -- Five dense header bytes and the packet body after schema/session.
    if 32+#identity>budget then return end
    local generation=currentHover(identity)
    local index,spec=H.stingSpec()
    local tile=index and S.tiles[index]
    local primary=tile and S.preferredMapping(tile.mappings)
    local M=S.managedSpells
    local binding=M and M.delivery("HUNTER",mouseoverFamily)
    if not primary or not binding or binding.combatMouseoverKey~=mouseoverKey or binding.key==primary.key then return end
    local rank=S.boundSpellIDForMapping(tile,primary)
    if binding.id~=rank then return end
    local key=S.compactBindingCode(binding.key)
    if key==0 then return end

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
            if aura==false then
                damage=S.parseStingDamage(read(S.spellAPI.GetSpellDescription or GetSpellDescription,rank))
                local health=damage and read(UnitHealth,"mouseover") or nil
                if type(health)=="number" and health>=0 and health<math.huge then healthEnough=health>=damage end
            end
        end
    end
    if mouseoverGUID()~=identity or generation~=hover.generation or targetGeneration~=S.auraGeneration then return end
    local flags=tri(exists)+tri(dead)*4+tri(attackable)*16+tri(visible)*64+tri(sameAsTarget)*256+tri(enemyCombat)*1024+tri(aura)*4096+tri(inRange)*16384
    local packet=ns.wire.schemas.hunterMouseoverSting..S.bytes(S.setupSession,4)..S.bytes(tick,4)..S.bytes(targetGeneration,1)
        ..S.bytes(generation,4)..S.bytes(rank,4)..S.bytes(key,2)..S.bytes(use,1)..S.bytes(flags,2)
        ..S.bytes(tri(healthEnough)+tri(self)*4,1)..S.bytes(damage or 0,3)..S.bytes(#identity,1)..identity
    return packet..S.bytes(S.adler32(packet),4)
end

function H.nativeTile(index)
    local L=H.nativeLayout
    return L.x+(index-1)%L.columns*L.pitch,L.firstRow+math.floor((index-1)/L.columns)*L.rowPitch
end

function ns.configureHunterCompact()
    local S,L=ns.state,H.nativeLayout
    local function point(widget,parent,x,y)
        widget:ClearAllPoints();widget:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
    end
    for i,tile in ipairs(S.tiles) do
        local x,y=H.nativeTile(i)
        point(tile,S.hud,x,y);tile:SetSize(L.pitch,L.rowPitch)
        tile.label:Hide();tile.binding:Hide();tile:EnableMouse(false);tile:Show()
        for j,dot in ipairs(tile.visualSignals) do point(dot,tile,29+(j-1)*7,33) end
    end
    point(S.playerPanel,S.hud,0,L.player)
    point(S.auraMirror,S.hud,0,L.target)
end
