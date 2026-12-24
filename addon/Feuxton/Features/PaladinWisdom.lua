-- Optional, presentation-only fallback for out-of-combat party Wisdom.
-- No new bindings, target changes, packet fields or reads of private auras.
local _,ns=...
local S,X=ns.state,ns.features.ControlEffects
local W={}
ns.features.PaladinWisdom=W

-- Positive allowlist. An unlisted effect (including any new food, drink,
-- protective blessing, camp effect or Wisdom rank) blocks this path. Verify
-- the spell names in this client before admitting even these exact IDs.
local benign={
    [10156]="Arcane Intellect",[10293]="Devotion Aura",[10301]="Retribution Aura",
    [16598]="Will of Shahram",[16601]="Fist of Shahram",[16609]="Warchief's Blessing",
    [19746]="Concentration Aura",[20050]="Vengeance",[20293]="Seal of Righteousness",
    [20357]="Seal of Wisdom",[20920]="Seal of Command",[20924]="Consecration",
    [9839]="Rejuvenation",[9841]="Rejuvenation",[9858]="Regrowth",[9885]="Mark of the Wild",
    [9910]="Thorns",[10901]="Power Word: Shield",[10927]="Renew",[11405]="Greater Strength",
    [11551]="Battle Shout",[11743]="Detect Invisibility",[16177]="Ancestral Fortitude",
    [16599]="Blessing of Shahram",[17538]="Elixir of the Mongoose",[17539]="Greater Arcane Elixir",
    [17628]="Supreme Power",[19900]="Fire Resistance Aura",[20128]="Redoubt",[20423]="Seal of Fury",
    [20906]="Trueshot Aura",[21564]="Prayer of Fortitude",[21850]="Gift of the Wild",
    [22888]="Rallying Cry of the Dragonslayer",[23028]="Arcane Brilliance",[24907]="Moonkin Aura",
    [24932]="Leader of the Pack",[25780]="Righteous Fury",[27681]="Prayer of Spirit",
    [27683]="Prayer of Shadow Protection",[1311704]="Echo of Righteousness",
    [437063]="Infusion of Light",[1250926]="Greater Cleric's Elixir",
    [1250948]="Greater Mageblood Elixir",[1311703]="Echo of Command",[1323419]="Revelation",
}
local kings=25898
local function spell(id,name)
    return S.readableCall(C_Spell and C_Spell.GetSpellName,id)==name
end
local function allowed()
    if not spell(kings,"Greater Blessing of Kings") then return end
    local actor,recipient,wisdom={[kings]=true},{[kings]=true},{}
    for id,name in pairs(benign)do
        if spell(id,name) then actor[id]=true;recipient[id]=true end
    end
    -- Own regular buffs do not consume a party member's blessing slot.
    -- Only an exact catalogued foreign Greater Kings is allowed on the healer.
    for id,effect in pairs(ns.buffCatalog.auraIndex)do
        local name=effect.displayName
        if name=="Blessing of Wisdom" or name=="Greater Blessing of Wisdom" then
            wisdom[id]=true
            if spell(id,name) then actor[id]=true end
        elseif name=="Blessing of Might" or name=="Greater Blessing of Might" or name=="Blessing of Kings" then
            if spell(id,name) then actor[id]=true end
        end
    end
    if not next(wisdom) then return end
    return {actor=actor,recipient=recipient,wisdom=wisdom}
end

-- x400..499 on the first Paladin native row, beyond the cost strip and
-- above the intervention dial. All buttons are owned by the native engine.
local banks,active={},nil
local function retire()
    if active then
        active.marker:SetColorTexture(0,0,0,1)
        active.panel:Hide()
        active=nil
    end
end
local function build(index,ids)
    local panel=CreateFrame("Frame",nil,S.paladinNativePanel)
    panel:SetSize(100,4);panel:SetPoint("TOPLEFT",400,0);panel:EnableMouse(false);panel:Hide()
    local b={panel=panel,slots={}}
    local function cell(i)
        local t=panel:CreateTexture(nil,"OVERLAY")
        t:SetSize(4,4);t:SetPoint("TOPLEFT",i*6,0)
        t:SetColorTexture(0,0,0,1)
        return t
    end
    b.marker=cell(0);b.stamp={cell(1),cell(2),cell(3),cell(4)}
    local function slot(i,unit,filter,positive)
        local v={unit=unit,filterString="HELPFUL",r=positive and 0 or 1,g=positive and 1 or 0,b=0}
        X.createControlSlot(S,"wisdom"..index.."_"..i,v,panel,i*6,0,filter,b)
        b.slots[#b.slots+1]=v
    end
    local function inventory(unit,i,safe)
        -- Require a positive recognized aura and a clean complement. New,
        -- unsupported or unfilterable effects land in the blocking slot.
        slot(i,unit,{includeSpellIDs=safe},true)
        slot(i+1,unit,{excludeSpellIDs=safe},false)
    end
    local unit="party"..index
    local impossible={[2147483647]=true}
    inventory("player",5,ids.actor)
    slot(7,"player",{includeSpellIDs=impossible},false)
    inventory(unit,8,ids.recipient)
    local onlyKings={[kings]=true}
    slot(10,unit,{includeSpellIDs=onlyKings},true)
    slot(11,unit,{includeSpellIDs=onlyKings,isFromPlayerOrPlayerPet=false},true)
    slot(12,unit,{includeSpellIDs=onlyKings,isFromPlayerOrPlayerPet=true},false)
    slot(13,unit,{includeSpellIDs=impossible},false)
    b.clock=cell(14);b.clock:SetColorTexture(1,1,1,1)
    b.clock:SetVertexColor(1,.65,0,1)
    b.edge=cell(15)
    slot(16,unit,{includeSpellIDs=ids.wisdom},true)
    return b
end

local curve
local function renderReady(b,rank)
    if not curve then
        local c=C_CurveUtil.CreateColorCurve()
        c:SetType(Enum.LuaCurveType.Step)
        c:AddPoint(0,CreateColor(0,1,0,1))
        c:AddPoint(.000001,CreateColor(.2,.2,.2,1))
        curve=c
    end
    -- false includes the global cooldown. Never inspect the color in Lua.
    local duration=C_Spell.GetSpellCooldownDuration(rank,false)
    local color=duration:EvaluateRemainingDuration(curve)
    b.clock:SetVertexColor(color:GetRGBA())
end
local function current(row,unit)
    local p=row and row.packet
    if not p or p:sub(1,4)~="HHR8" or p:sub(5,8)~=S.bytes(S.setupSession,4) then return end
    local size=p:byte(21)
    if not size or size<1 or size>40 then return end
    local guid=p:sub(22,21+size)
    if S.readableCall(UnitGUID,unit)~=guid or S.readableCall(UnitAffectingCombat,unit)~=false then return end
    return p,guid
end
local function healer(first,owner)
    for i=1,4 do
        local row=S.transportPackets[first+i]
        if row and row.packet and row.packet:byte(19)==2 then
            local unit="party"..i
            local p,guid=current(row,unit)
            if p and p:sub(9,12)==owner:sub(9,12) and S.readableCall(UnitGroupRolesAssigned,unit)=="HEALER"
                and S.readableCall(UnitIsVisible,unit)==true and S.readableCall(UnitIsConnected,unit)==true
                and S.readableCall(UnitCanAssist,"player",unit)==true and S.readableCall(UnitIsDeadOrGhost,unit)==false
                and S.readableCall(UnitIsPlayer,unit)==true and S.readableCall(UnitIsUnit,unit,"player")==false then
                return i,p,guid
            end
        end
    end
end
local function render(now,tick,F)
    local layout=S.currentBridgeProfile
    if not layout or not layout.narrowPaladin or layout.width~=500 or not S.paladinNativePanel
        or F.classKey~="PALADIN" or not S.bindingsValid or S.readableCall(IsInRaid)~=false then return end
    local ids=ns.wire.ids
    local meal=S.transportPackets[ids.consumables]
    local h=meal and meal.packet
    if not h or h:sub(1,4)~="HHI7" or h:sub(5,12)~=S.bytes(S.setupSession,4)..S.bytes(tick,4)
        then return end
    -- Also observe readable party pulls for independent local comparison.
    -- Only the desktop can join the held reading to an explicit assignment.
    local owner,me=current(S.transportPackets[ids.rosterFirst],"player")
    if not owner then return end
    local index,member,guid=healer(ids.rosterFirst,owner)
    if not index then return end
    local spec=F.actions[2]
    local entry=spec and spec.key=="paladin.blessingWisdom" and F.delivery(spec)
    if not entry or not spell(entry.id,"Blessing of Wisdom") then return end
    local b=banks[index]
    if not b then
        local safe=allowed();if not safe or not safe.wisdom[entry.id] then return end
        b=build(index,safe);banks[index]=b
    end
    if b~=active or b.session~=S.setupSession or b.guid~=guid or b.me~=me or b.rank~=entry.id or now<b.start then
        retire()
        b.session,b.guid,b.me,b.rank,b.start,b.firstTick=S.setupSession,guid,me,entry.id,now,tick
        active=b;b.panel:Show()
    end
    if tick==b.firstTick or now-b.start<.25 then return true end
    for _,v in ipairs(b.slots) do if not v.ready then return end end
    b.clock:SetVertexColor(1,.65,0,1)
    pcall(renderReady,b,entry.id)
    -- Bind the exact rank and both verified roster rows to this dense update.
    local payload="WIS1"..S.bytes(S.setupSession,4)..S.bytes(tick,4)..owner:sub(-4)..member:sub(-4)
        ..S.bytes(index,1)..S.bytes(F.revision,4)..S.bytes(entry.id,4)
    local stamp=S.bytes(S.adler32(payload),4)
    for i=1,4 do
        local v=stamp:byte(i)
        b.stamp[i]:SetColorTexture(math.floor(v/16)/15,v%16/15,1,1)
    end
    b.edge:SetColorTexture(0,1,index/5,1)
    b.marker:SetColorTexture(1,0,1,1)
    return true
end
function W.update(now,tick,F,lockdown)
    if active then active.marker:SetColorTexture(0,0,0,1) end
    if lockdown==false and F and F.classKey=="PALADIN" then
        local ok,keep=pcall(render,now,tick,F)
        if ok and keep then return end
    end
    retire()
end
