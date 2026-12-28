-- HPM1 is an optional companion to a completed Paladin HUD frame. It never
-- competes with setup, target assist, party poison or the main spell page.
local _,ns=...
local S,X,T,R=ns.state,ns.features.ControlEffects,ns.features.RecipientTargeting,ns.features.RangeTracking
local P={};ns.features.PaladinPolymorph=P
local spell=4987
-- Forever 70888. Magic Polymorph with a transform and a control effect.
-- Hex, cosmetics, immunity, healing effects and unclassified rows are excluded.
local ids={[118]=true,[12824]=true,[12825]=true,[12826]=true,[13323]=true,[14621]=true,[15534]=true,[22274]=true,[23603]=true,[27760]=true,[28270]=true,[28271]=true,[28272]=true,[29848]=true,[434754]=true,[1236174]=true,[1236290]=true,[1303598]=true}
local function read(fn,...) return S.readableCall(fn,...) end
local groups,active,info={},nil,nil
local positive,negative={0,1,0,1},{1,0,0,1}
local cells,paint={},{colors={},blocks={}}
local bottom,commit,visible,committed
local function compatible()
    local p=S.currentBridgeProfile
    return p and p.narrowPaladin and p.width==500 and (p.packedVitals and p.nativeVitalsTop==189
        or p.topStrip and not p.packedVitals and p.nativeVitalsTop==135)
end
local function layer(w,h)
    local f=CreateFrame("Frame",nil,S.hud)
    f:SetSize(w,h);f:EnableMouse(false);f:Hide()
    return f
end
function P.position()
    if not bottom or not compatible() then return end
    -- On the top dock the vitals come first. Finish the packet before
    -- row 191 and the native cells before the name references at row 230.
    local point=ns.paladinTopGeometry.point
    local dock=S.currentBridgeProfile.topStrip
    local head,tail=dock and 191 or 207,dock and 139 or 245
    point(bottom,S.hud,446,tail)
    for _,bank in pairs(groups) do
        point(bank.head,S.hud,446,head)
        point(bank.tail,S.hud,446,tail)
    end
end
function P.invalidate()
    info=nil
    if committed then
        commit:SetColorTexture(0,0,0,1)
        committed=false
    end
end
function P.hide()
    P.invalidate()
    if visible then
        bottom:Hide();visible.head:Hide();visible.tail:Hide()
        visible=nil
    end
end
local function slot(bank,i,party)
    local unit=T.poisonUnit(i,party)
    local group={unit=unit}
    local x=((i-1)%4)*12
    local parent,y=bank.head,math.floor((i-1)/4)*4
    if i>36 then parent,y=bank.tail,0 end
    local name="groupPoly"..(party and "Party" or "Raid")..i
    local aura={unit=unit,r=0,g=1,b=0}
    local guard={unit=unit,r=1,g=0,b=0}
    X.createControlSlot(S,name,aura,parent,x,y,{includeSpellIDs=ids},group)
    local marker=X.createControlSlot(S,name.."Guard",guard,parent,x+4,y,{includeSpellIDs={[2147483647]=true}},group)
    if aura.ready and guard.ready then marker:SetColorTexture(1,0,1,1);group.marker=marker end
    local dot=parent:CreateTexture(nil,"OVERLAY")
    dot:SetSize(4,4);dot:SetPoint("TOPLEFT",x+8,-y);R.initialize(dot,1,.65,0,1)
    group.range=dot
    return group
end
-- Two vertical triples use the spare right-hand column of the native band.
-- Their range and aura signals are independent of all 40 fixed slots.
local function directSlot(bank,i,party)
    local unit=i==46 and "target" or "mouseover"
    local row={unit=unit}
    local name="directPoly"..(party and "Party" or "Raid")..i
    local y=(i-46)*12
    local aura={unit=unit,r=0,g=1,b=0}
    local guard={unit=unit,r=1,g=0,b=0}
    X.createControlSlot(S,name,aura,bank.head,48,y,{includeSpellIDs=ids},row)
    local marker=X.createControlSlot(S,name.."Guard",guard,bank.head,48,y+4,{includeSpellIDs={[2147483647]=true}},row)
    if aura.ready and guard.ready then marker:SetColorTexture(1,0,1,1);row.marker=marker end
    local dot=bank.head:CreateTexture(nil,"OVERLAY")
    dot:SetSize(4,4);dot:SetPoint("TOPLEFT",48,-y-8);R.initialize(dot,1,.65,0,1)
    row.range=dot
    return row
end
local function role(unit)
    local v=read(UnitGroupRolesAssigned,unit)
    if read(GetPartyAssignment,"MAINTANK",unit)==true or v=="TANK" then return 2 end
    if v=="HEALER" then return 1 end
    return 0
end
local refresh,events
local function watchRoster()
    if events then return end
    events=CreateFrame("Frame")
    for _,e in ipairs({"PLAYER_ENTERING_WORLD","GROUP_ROSTER_UPDATE","PLAYER_ROLES_ASSIGNED","UPDATE_BINDINGS","SPELLS_CHANGED","PLAYER_REGEN_ENABLED"}) do
        pcall(events.RegisterEvent,events,e)
    end
    events:SetScript("OnEvent",function() refresh=nil;P.invalidate() end)
end
local function prepare(count,party,now)
    if read(InCombatLockdown)~=false or not now or refresh and now<refresh then return end
    refresh=now+1
    P.hide()
    active=nil
    if not count then T.preparePolymorph({},false);return end
    party=party==true
    watchRoster()
    local bank=groups[party]
    if not bank then
        bank={head=layer(52,36),tail=layer(48,4),party=party,slots={}}
        groups[party]=bank
    end
    if not bottom then
        bottom=layer(52,52)
        commit=bottom:CreateTexture(nil,"OVERLAY")
        commit:SetSize(4,4);commit:SetPoint("TOPLEFT",48,0);commit:SetColorTexture(0,0,0,1)
    end
    P.position()
    -- Only the populated slots need buttons. Allocate healers and tanks
    -- first when a user's bindings leave too few spare keys for everyone.
    local order,byRole={},{[0]={},{},{}}
    for i=party and 2 or 1,count do
        if not bank.slots[i] then bank.slots[i]=slot(bank,i,party) end
        local unit=bank.slots[i].unit
        if read(UnitIsUnit,unit,"player")==false then
            local bucket=byRole[role(unit)]
            bucket[#bucket+1]=i
        end
    end
    for _,r in ipairs({1,2,0}) do
        for _,i in ipairs(byRole[r]) do order[#order+1]=i end
    end
    T.preparePolymorph(order,party)
    T.prepareDirectPolymorph()
    for i=46,47 do
        if not bank.slots[i] then bank.slots[i]=directSlot(bank,i,party) end
    end
    local limit=math.min(624,math.ceil((66+(math.max(0,count-1)+2)*126)/3))
    for i=#cells,limit-1 do
        local c=bottom:CreateTexture(nil,"OVERLAY")
        c:SetSize(2,2);c:SetPoint("TOPLEFT",i%26*2,-4-math.floor(i/26)*2)
        R.initialize(c,0,0,0,1);cells[i+1]=c
    end
    bank.order=order;active=bank
end
-- Called only with public Cleanse knowledge and the matching support stamp.
function P.observe(tick,combat,usage,checksum,now)
    local count,party=X.groupSize()
    local available=compatible() and S.bindingsValid and (usage==0 or usage==2)
    if combat==false then
        if active or available then prepare(available and count or nil,party,now) end
        return
    end
    if combat~=true or not available or not active or active.party~=(party==true) then return end
    info={session=S.setupSession,tick=tick,generation=S.auraGeneration,usage=usage,checksum=checksum,count=count,party=party}
end
local function entry(i,party)
    local row=active.slots[i]
    local unit=row.unit
    local guid=read(UnitGUID,unit)
    if type(guid)~="string" or #guid<10 or #guid>40 or not guid:match("^Player%-%d+%-%x+$") then return end
    -- A complete scan with no matching Magic ends here. Avoid querying
    -- dozens of buttons, roles and ranges on an unaffected raid.
    local effects=X.effects(unit,true)
    local confirmed
    for _,a in ipairs(effects.debuffs) do
        if ids[a.id] then
            if math.floor(a.types/8)%2~=1 then return end
            confirmed=a
        end
    end
    if not confirmed and (effects.debuffsComplete or effects.magic==false or not row.marker) then return end
    -- Polymorph and Fire can overlap. Cleanse cannot select which Magic
    -- effect to remove, even when this recipient has a dedicated shortcut.
    if X.holdAnaraFire(unit,effects) then return end
    local function binding()
        if i>45 then return T.directPolymorphCode(unit) end
        return T.polymorphCode(i,party)
    end
    local key=binding()
    if not key or key==0 or read(UnitExists,unit)~=true or read(UnitIsPlayer,unit)~=true
        or read(UnitIsUnit,unit,"player")~=false or read(UnitCanAssist,"player",unit)~=true
        or read(UnitIsDeadOrGhost,unit)~=false or read(UnitIsConnected,unit)~=true or read(UnitIsVisible,unit)~=true then return end
    local api=S.spellAPI.IsSpellInRange
    local range,ok,raw=R.observeRange(api or IsSpellInRange,api and spell or "Cleanse",unit)
    if not ok or range.value==false or range.value==0 or not R.paintBoolean(row.range,raw,positive,negative) then return end
    local flags=i>45 and 0 or role(unit)
    local data=""
    if confirmed then
        flags=flags+4
        if effects.debuffsComplete then
            flags=flags+8
            for _,a in ipairs(effects.debuffs) do data=data..S.bytes(a.id,4)..string.char(a.types) end
        else data=S.bytes(confirmed.id,4)..string.char(confirmed.types) end
    end
    if read(UnitGUID,unit)~=guid or binding()~=key then return end
    return string.char(party and i+40 or i,flags)..S.bytes(key,2)..string.char(#guid)..guid..string.char(#data/5)..data,guid
end
-- Keep the original HPM1 byte stream independently usable by older readers.
-- A separately stamped HPD1 can follow on an RGB boundary or stand alone.
local function encode(tag,m,tick,outer,group,parts)
    local body=S.bytes(m.session,4)..S.bytes(tick,4)..outer:sub(-4)..S.bytes(m.checksum,4)
        ..S.bytes(m.generation,1)..S.bytes(spell,2)..string.char(m.usage,group,#parts)..table.concat(parts)
    local packet=tag..S.bytes(#body+10,2)..body
    return packet..S.bytes(S.adler32(packet),4)
end
local function directEntry(i,byGuid)
    local unit=active.slots[i].unit
    local guid=read(UnitGUID,unit)
    if type(guid)~="string" then return end
    local fixed=byGuid[guid]
    if fixed then
        -- A hint can reorder an independently confirmed group member only.
        if read(UnitGUID,unit)~=guid then return end
        return string.char(i,16)..fixed:sub(3,5+#guid)..string.char(0),guid
    end
    return entry(i,false)
end
function P.publish(tick,outer)
    local m=info
    if not m or m.tick~=tick or not compatible() or ns.classes.PALADIN.trialStripVisible()
        or ns.features.Tangleclaw and ns.features.Tangleclaw.active then P.hide();return end
    local parts,budget,byGuid={},#cells*3-32,{}
    for _,i in ipairs(active.order) do
        if i<=m.count then
            local data,guid=entry(i,m.party)
            if data and #data<=budget then
                parts[#parts+1]=data;budget=budget-#data;byGuid[guid]=data
            end
        end
    end
    local packet=#parts>0 and encode("HPM1",m,tick,outer,m.count+(m.party and 64 or 0),parts) or ""
    local direct={}
    local first,guid=directEntry(46,byGuid)
    if first then direct[1]=first end
    local second,other=directEntry(47,byGuid)
    if second and other~=guid then direct[#direct+1]=second end
    if #direct>0 then
        local extra=encode("HPD1",m,tick,outer,0,direct)
        local padded=packet..string.rep("\0",(-#packet)%3)
        if #padded+#extra<=#cells*3 then packet=padded..extra end
    end
    local count,party=X.groupSize()
    if #packet==0 or info~=m or count~=m.count or party~=m.party or S.setupSession~=m.session
        or S.auraGeneration~=m.generation or not S.bindingsValid then P.hide();return end
    ns.rendering.paintRGB(paint,cells,packet)
    if visible~=active then
        visible=active
        active.head:Show();active.tail:Show();bottom:Show()
    end
    committed=true
    commit:SetColorTexture(0,1,1,1)
    return packet
end
