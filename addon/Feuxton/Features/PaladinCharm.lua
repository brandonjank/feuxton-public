-- Charmed teammates are hostile for the duration of the effect. Do not
-- borrow the selected enemy's binding, range or interrupt observations.
local _,ns=...
local S,R=ns.state,ns.features.RangeTracking
local C={}
ns.features.PaladinCharm=C
local unit,key,buttonName="mouseover","paladin.mouseoverHammerJustice","FeuxtonCharmHammer"
local ranks={853,5588,5589,10308}
local attraction={[1292375]=1,[1292376]=2}
local keys={}
local pool=ns.wire.managedKeys.spellOverflow
for i=#pool,1,-1 do keys[#keys+1]=pool[i] end
local button,binding,rank,session,refresh
local cells,paint,visible,signals,filters
local generation,offered=1,nil
local green,red={0,1,0,1},{1,0,0,1}
local function read(fn,...) return S.readableCall(fn,...) end
local function invalidate(newHover)
    if newHover then
        generation=ns.mouseover.advance(generation)
        offered=nil
    end
    if visible then
        ns.rendering.paintRGB(paint,cells,"")
        visible=false
    end
end

-- This lives outside the spell mapping list. A normal target Hammer can
-- never select this button, even if no target binding is available.
local function prepare(now)
    if not now or refresh and now<refresh or read(InCombatLockdown)~=false then return end
    refresh=now+1
    rank=nil
    if not S.bindingsValid or read(IsInGroup)~=true then return end
    local spell=read(S.spellAPI.GetSpellInfo,"Hammer of Justice")
    local id=S.safeField(spell,"spellID")
    local name=S.safeField(spell,"name")
    if type(id)~="number" or name~="Hammer of Justice" then return end
    local learned=read(S.bookAPI.IsSpellKnown,id)
    if type(learned)~="boolean" then learned=read(IsSpellKnown,id) end
    if learned~=true then return end
    local candidate=S.hostileMouseoverCandidate({id=id,name=name},ranks,key,buttonName)
    if not candidate then return end
    local managed=S.managedSpells
    if not button then
        button=CreateFrame("Button",buttonName,UIParent,"SecureActionButtonTemplate")
        button:SetSize(1,1);button:SetPoint("TOPLEFT",UIParent,"TOPLEFT",-10000,10000);button:SetAlpha(0)
        button:RegisterForClicks("AnyDown","AnyUp")
        button:SetAttribute("useOnKeyDown",true)
        button:SetAttribute("checkselfcast",false)
        button:SetAttribute("checkfocuscast",false)
        button:SetAttribute("checkmouseovercast",false)
    end
    if not binding or not managed.auxiliaryCurrent(key,buttonName,binding) then
        binding=managed.claimAuxiliaryBinding(key,buttonName,{keys})
    end
    if not binding then return end
    -- Both alternatives recheck the hovered unit's membership and hostility
    -- at the click. Never fall through to the boss, focus or another unit.
    local macro="/cast [combat,@mouseover,raid,harm,nodead][combat,@mouseover,party,harm,nodead] "..candidate.combatMouseoverSpell
    if C.macro~=macro then
        button:SetAttribute("type","macro")
        button:SetAttribute("macrotext",macro)
        C.macro=macro
    end
    rank,session=id,S.setupSession
end

-- The dense frame already has a black two-row gap below its palette, plus
-- eight unused pixels on either edge. FCR1 and FLC1 end at columns 30 and 41.
function C.configure(frame)
    if cells then return end
    local function cell(x,size)
        local p=frame:CreateTexture(nil,"OVERLAY")
        p:SetSize(size,size);p:SetPoint("TOPLEFT",x,-2)
        R.initialize(p,0,0,0,1)
        return p
    end
    cells,signals,paint={},{},{colors={},blocks={},extent=0}
    for i=1,26 do cells[i]=cell(43+i,1) end
    for i=1,3 do signals[i]=cell(72+(i-1)*4,2) end
    local watch=CreateFrame("Frame",nil,frame)
    for _,event in ipairs({"UPDATE_MOUSEOVER_UNIT","PLAYER_ENTERING_WORLD","GROUP_ROSTER_UPDATE","UPDATE_BINDINGS","SPELLS_CHANGED","PLAYER_REGEN_ENABLED"}) do
        pcall(watch.RegisterEvent,watch,event)
    end
    watch:SetScript("OnEvent",function(_,event)
        -- Roster and binding refreshes must not re-arm a sent Hammer.
        invalidate(event=="UPDATE_MOUSEOVER_UNIT" or event=="PLAYER_ENTERING_WORLD")
        if event~="UPDATE_MOUSEOVER_UNIT" then refresh=nil end
        if event=="PLAYER_ENTERING_WORLD" or event=="SPELLS_CHANGED" then rank=nil end
    end)
    C.frame=frame
end

local function nativeFilters()
    if filters or read(InCombatLockdown)~=false then return end
    local X=ns.features.ControlEffects
    filters={}
    local aura={unit=unit,r=0,g=1,b=0}
    local guard={unit=unit,r=1,g=0,b=0}
    X.createControlSlot(S,"charmAttraction",aura,C.frame,136,2,{includeSpellIDs={[1292375]=true,[1292376]=true}},filters)
    local marker=X.createControlSlot(S,"charmAttractionGuard",guard,C.frame,140,2,{includeSpellIDs={[2147483647]=true}},filters)
    if aura.ready and guard.ready then marker:SetColorTexture(0,1,1,1);filters.marker=marker end
end

-- Only public positives enter the RGB packet. A restricted boolean goes
-- directly to the native renderer. Absence or an API error is unknown.
local function flag(i,fn,...)
    local ok,raw=pcall(fn,...)
    if not ok then return 0 end
    if S.isSecret(raw) then
        R.paintColor(signals[i],1,.65,0,1)
        if R.paintBoolean(signals[i],raw,green,red) then return 2 end
        return 0
    end
    -- Some clients expose numeric range and charm flags. A readable zero
    -- must veto even an exact aura left behind during the transition.
    if (i==2 or i==3) and (raw==1 or raw==0) then raw=raw==1 end
    if raw==true then return 1 end
    if raw==false then return -1 end
    return 0
end
local function member()
    if read(UnitExists,unit)~=true or read(UnitIsPlayer,unit)~=true or read(UnitIsUnit,unit,"player")~=false
        or read(UnitIsDeadOrGhost,unit)~=false or read(UnitIsVisible,unit)~=true or read(UnitIsConnected,unit)~=true then return end
    local guid=read(UnitGUID,unit)
    if type(guid)~="string" or #guid<10 or #guid>40 or not guid:match("^Player%-%d+%-%x+$") then return end
    local index=read(UnitInRaid,unit)
    if type(index)=="number" and index>=1 and index<=40 and math.floor(index)==index then return guid,index end
    if read(UnitInParty,unit)==true then return guid,41 end
end
local function page(outer)
    if not rank or not binding or not S.bindingsValid or session~=S.setupSession or not outer or #outer<23 or outer:byte(13)~=7 then return end
    local start=generation
    local guid,group=member()
    if not guid then return end
    local attack=flag(1,UnitCanAttack,"player",unit)
    local charm=flag(3,UnitIsCharmed,unit)
    if charm<0 and offered==guid then invalidate(true) end
    if attack<=0 or charm<0 then return end
    local proof=0
    if charm==0 then
        local api=type(C_UnitAuras)=="table" and C_UnitAuras.GetAuraDataBySpellName
        local aura=read(api,unit,"Primal Attraction","HARMFUL")
        proof=attraction[S.safeField(aura,"spellId")] or (filters and filters.marker and 3 or 0)
        if proof==0 then return end
    end
    local range=flag(2,S.spellAPI.IsSpellInRange,rank,unit)
    if range<=0 or not S.managedSpells.auxiliaryCurrent(key,buttonName,binding) then return end
    local source=S.transportPackets[ns.wire.ids.paladinPreview]
    local packet=source and source.packet
    local code=S.compactBindingCode(binding)
    local other,slot=member()
    if not packet or packet:sub(5,8)~=outer:sub(5,8) or not code or code<=0 or code>65535
        or generation~=start or guid~=other or group~=slot then return end
    local body="FHC1"..outer:sub(5,13)..outer:sub(-4)..packet:sub(-4)..S.bytes(start,4)
        ..S.bytes(rank,2)..S.bytes(code,2)..string.char(S.auraGeneration,attack+4*range+16*charm,proof,group,#guid)
        ..guid..string.rep("\0",40-#guid)
    offered=guid
    return body..S.bytes(S.adler32(body),4)
end
function C.publish(outer)
    if not cells then return end
    local combat=read(UnitAffectingCombat,"player")
    if combat==false then
        prepare(read(GetTime))
        if rank then nativeFilters() end
    end
    local data=combat==true and page(outer) or nil
    if data or visible then
        ns.rendering.paintRGB(paint,cells,data or "")
        visible=data~=nil
    end
    return data
end
