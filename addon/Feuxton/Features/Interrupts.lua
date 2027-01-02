-- Target cast activity plus a native interruptibility flag. Restricted values
-- only reach supported native color rendering; Lua never branches on them.
local _,ns=...
local I={};ns.features.Interrupts=I
local active,channel,sequence=nil,nil,0
local eventID,eventName
local castActivity
-- Public lifecycle ownership only; no restricted cast fields are exposed.
function I.activitySequence() return sequence end
function I.initialize()
    local S=ns.state
    castActivity=ns.features.CastTracking.newActivityState()
    local dot=S.resourcePanel:CreateTexture(nil,"OVERLAY")
    dot:SetSize(8,8);dot:SetPoint("TOPLEFT",616,-4);I.dot=dot
    ns.features.RangeTracking.initialize(dot,1,.65,0,1)
    I.window=S.hud:CreateTexture(nil,"OVERLAY");I.window:SetSize(4,4);I.window:SetPoint("TOPLEFT",540,-2)
    ns.features.RangeTracking.initialize(I.window,1,.65,0,1)
    I.stamp={}
    for i=1,4 do local p=S.resourcePanel:CreateTexture(nil,"OVERLAY");p:SetSize(4,4);p:SetPoint("TOPLEFT",628+(i-1)*6,-4);I.stamp[i]=p end
    local eventFrame=CreateFrame("Frame",nil,S.hud)
    for _,event in ipairs({"PLAYER_TARGET_CHANGED","UNIT_SPELLCAST_START","UNIT_SPELLCAST_STOP","UNIT_SPELLCAST_FAILED","UNIT_SPELLCAST_INTERRUPTED","UNIT_SPELLCAST_CHANNEL_START","UNIT_SPELLCAST_CHANNEL_STOP"}) do pcall(eventFrame.RegisterEvent,eventFrame,event) end
    eventFrame:SetScript("OnEvent",function(_,event,unit,castGUID,spellID)
        if event=="PLAYER_TARGET_CHANGED" then active=nil;channel=nil;eventID=nil;eventName=nil;castActivity=ns.features.CastTracking.newActivityState();sequence=(sequence+1)%65536;return end
        if S.isSecret(unit) or unit~="target" then return end
        local accepted=ns.features.CastTracking.activityEvent(castActivity,event,castGUID,spellID)
        if event=="UNIT_SPELLCAST_START" or event=="UNIT_SPELLCAST_CHANNEL_START" then
            eventID=not S.isSecret(spellID) and type(spellID)=="number" and spellID or nil
            eventName=eventID and S.readableCall(S.spellAPI.GetSpellName,eventID) or nil
        end
        if event=="UNIT_SPELLCAST_START" then active=true;channel=false;sequence=(sequence+1)%65536
        elseif event=="UNIT_SPELLCAST_CHANNEL_START" then active=true;channel=true;sequence=(sequence+1)%65536
        elseif accepted then
            if castActivity.cast==false and castActivity.channel==false then active=false else active=nil end
        end
    end)
end

-- Optional alternate-hostile interrupt observations. This source is bounded and
-- independently stamped; it cannot invalidate the selected-target HHE2 lane.
-- Restricted range, cooldown and cast flags only reach native color APIs.
local extra
local extraAnchorY=24 -- local to the lower native band (original panel y52)
-- UnitCreatureType can restrict both results even outside combat. A native
-- gauge receives the typed ID directly, just like the Druid combo display.
-- A full seven steps is Humanoid. All higher IDs saturate at eight.
local function humanoid(state,unit,index,generation,tick)
    local ok,name,id=pcall(UnitCreatureType,unit)
    local S=ns.state
    local gauge=state.types[index]
    gauge.valid:SetColorTexture(0,0,0,1)
    if not ok then return 0 end
    local publicName=not S.isSecret(name) and type(name)=="string" and name~=""
    if not S.isSecret(id) then
        if type(id)=="number" and id>0 and id<=255 and id==math.floor(id) then
            if publicName and (name=="Humanoid")~=(id==7) then return 0,true end
            return id==7 and 2 or 1
        end
    elseif not publicName and pcall(gauge.bar.SetValue,gauge.bar,id) then
        gauge.valid:SetColorTexture((40+60*index)/255,(generation*37%256)/255,(tick*17%256)/255,1)
    end
    if not publicName then return 0 end
    return name=="Humanoid" and 2 or 1
end
-- This small optional lane lives entirely inside the old interrupt margin.
-- Public IDs are checksummed against this HHK2. A restricted ID goes straight
-- to the numeric widget, never to a Lua comparison, cache or RGB encoding.
local function instanceMap()return select(8,GetInstanceInfo()) end
local function creatureLane(state,checksum,conflict)
    local S=ns.state
    local raw=S.readableCall(UnitGUID,"target")
    local entry=type(raw)=="string" and tonumber(raw:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-%x+$")) or nil
    local id,kind=0,0
    if raw~=nil and not entry then conflict=true end
    local ok,value=pcall(UnitCreatureID,"target")
    ns.rendering.clearText(state.creatureText)
    if not conflict then
        if ok and S.isSecret(value) then
            if not entry and pcall(state.creatureText.SetFormattedText,state.creatureText,"%d",value) then kind=2 end
        elseif ok and value~=nil and value~=0 then
            if type(value)~="number" or entry and value~=entry then conflict=true else entry=value end
        end
        if entry and entry>0 and entry<16777216 and entry==math.floor(entry) then id,kind=entry,1 end
    end
    if conflict then id,kind=0,3 end
    local instance=S.readableCall(instanceMap)
    local zone=(instance==229 or instance==nil and S.readableCall(GetRealZoneText)=="Blackrock Spire") and 1 or 0
    local body=S.bytes(id,3)..S.bytes(kind,1)..S.bytes(zone,1)..S.bytes(197,1)
    local bytes=body..S.bytes(S.adler32(S.bytes(checksum,4)..body),4).."\000\000"
    for i,p in ipairs(state.creatureCells) do
        local r,g,b=bytes:byte(i*3-2,i*3)
        p:SetColorTexture(r/255,g/255,b/255,1)
    end
end
local function extraState()
    if extra then return extra end
    local S=ns.state;local panel=S.paladinNativeTail
    if not panel then return nil end
    local R=ns.features.RangeTracking
    extra={identity=nil,generation=0,sequence=0,active=nil,channel=nil,cells={},stamp={}}
    extra.types={}
    for index=1,2 do
        local gauge=ns.features.SpellBridge.createManaCost(panel,20+(index-1)*48,extraAnchorY+6,32)
        gauge.bar:SetMinMaxValues(0,8);gauge.bar:SetValue(0)
        gauge.valid:SetColorTexture(0,0,0,1);extra.types[index]=gauge
    end
    extra.creatureText=ns.rendering.numberFont(panel,122,22,58,18)
    extra.creatureCells={}
    for i=1,4 do
        local p=panel:CreateTexture(nil,"OVERLAY");p:SetSize(4,4)
        p:SetPoint("TOPLEFT",94+(i-1)*6,-(extraAnchorY+12));extra.creatureCells[i]=p
    end
    for i=1,11 do
        local p=panel:CreateTexture(nil,"OVERLAY");p:SetSize(4,4);p:SetPoint("TOPLEFT",20+(i-1)*6,-extraAnchorY);R.initialize(p,1,.65,0,1);extra.cells[i]=p
    end
    for i=1,4 do local p=panel:CreateTexture(nil,"OVERLAY");p:SetSize(4,4);p:SetPoint("TOPLEFT",92+(i-1)*6,-extraAnchorY);R.initialize(p,1,.65,0,1);extra.stamp[i]=p end
    extra.auraSignals={}
    for i,x in ipairs({86,116}) do
        local p=panel:CreateTexture(nil,"OVERLAY");p:SetSize(4,4);p:SetPoint("TOPLEFT",x,-extraAnchorY);R.initialize(p,0,.25,1,1);extra.auraSignals[i]=p
    end
    local frame=CreateFrame("Frame",nil,panel)
    for _,event in ipairs({"UPDATE_MOUSEOVER_UNIT","UNIT_SPELLCAST_START","UNIT_SPELLCAST_STOP","UNIT_SPELLCAST_FAILED","UNIT_SPELLCAST_INTERRUPTED","UNIT_SPELLCAST_CHANNEL_START","UNIT_SPELLCAST_CHANNEL_STOP"}) do pcall(frame.RegisterEvent,frame,event) end
    frame:SetScript("OnEvent",function(_,event,unit,castGUID,spellID)
        if event=="UPDATE_MOUSEOVER_UNIT" then extra.identity=nil;extra.generation=ns.mouseover.advance(extra.generation,true);extra.active=nil;extra.channel=nil;extra.activity=nil;extra.eventID=nil;return end
        if S.isSecret(unit) or unit~="mouseover" then return end
        extra.activity=extra.activity or ns.features.CastTracking.newActivityState()
        local accepted=ns.features.CastTracking.activityEvent(extra.activity,event,castGUID,spellID)
        if event=="UNIT_SPELLCAST_START" or event=="UNIT_SPELLCAST_CHANNEL_START" then
            extra.sequence=(extra.sequence+1)%65536;extra.active=true;extra.channel=event=="UNIT_SPELLCAST_CHANNEL_START"
            extra.eventID=not S.isSecret(spellID) and type(spellID)=="number" and spellID or nil
        elseif accepted then if extra.activity.cast==false and extra.activity.channel==false then extra.active=false else extra.active=nil end end
    end)
    return extra
end
local function extraNativeAuras(state)
    local S=ns.state;local now=S.readableCall(GetTime)
    if type(now)~="number" then return 0 end
    if state.targetGeneration~=S.auraGeneration then state.targetGeneration=S.auraGeneration;state.targetSettledAt=now+.2 end
    if not state.auraContainers and S.readableCall(InCombatLockdown)==false and now>=(state.auraRetryAt or 0) then
        state.auraRetryAt=now+1
        local containers={}
        local ok=pcall(function()
            for i,spec in ipairs({{unit="target",filter="HARMFUL",id=20066,x=86},{unit="player",filter="HARMFUL",id=11196,x=116}}) do
                local panel=S.paladinNativeTail
                local container=CreateFrame("AuraContainer",nil,panel,"CustomAuraContainerTemplate");containers[i]=container;container:SetAllPoints(panel)
                local ids={[spec.id]=true};if spec.id==11196 then ids[1305047]=true end
                container:AddAuraSlot("feuxton.interrupt."..spec.id,spec.filter,{candidateFilters={includeSpellIDs=ids},initializeFrame=function(button)
                    button:SetSize(4,4);button:SetPoint("TOPLEFT",container,"TOPLEFT",spec.x,-extraAnchorY);button:EnableMouse(false)
                    local icon=button:CreateTexture(nil,"ARTWORK");icon:SetAllPoints(button);button:SetIcon(icon)
                    local signal=button:CreateTexture(nil,"OVERLAY");signal:SetAllPoints(button);signal:SetColorTexture(0,1,0,1)
                end})
                container:SetUnit(spec.unit);container:SetEnabled(true)
            end
        end)
        if ok then state.auraContainers=containers;state.auraSettledAt=now+.2
        else for _,container in ipairs(containers) do pcall(container.SetEnabled,container,false);pcall(container.Hide,container) end end
    end
    if not state.auraContainers or now<(state.auraSettledAt or math.huge) then return 0 end
    return (now>=(state.targetSettledAt or math.huge) and 16 or 0)+32
end
local function extraPublicAura(unit,id,name,filter)
    local S=ns.state;local api=type(C_UnitAuras)=="table" and C_UnitAuras or {};local fn,args
    if unit=="player" and type(api.GetPlayerAuraBySpellID)=="function" then fn=api.GetPlayerAuraBySpellID;args={id}
    elseif type(api.GetAuraDataBySpellName)=="function" then fn=api.GetAuraDataBySpellName;args={unit,name,filter}
    else return {} end
    local ok,aura=pcall(fn,unpack(args))
    if not ok or S.isSecret(aura) then return {} end
    if aura==nil then return {status="observed",value=false} end
    if type(aura)~="table" then return {} end
    local observed=ns.features.GroupContext.field(aura,"spellId")
    if observed.status~="observed" or observed.value~=id then return {} end
    return {status="observed",value=true}
end
local function extraHoverClock(state,current,channel)
    -- The compact aura row has no spare lane. Keep the FHS3 calibration and
    -- frame ownership while rendering this independently stamped HHK2 clock
    -- alongside the native Paladin observations.
    local footer=ns.nativeSignals
    if not state.hoverTimer and footer and footer.frame then
        local profile=ns.state.currentBridgeProfile
        state.hoverTimer=ns.rendering.numberFont(ns.state.paladinNativeTail,profile and profile.hoverClockX or 272,22,70,18)
    end
    if not state.hoverTimer then return {status=0,value=0},false end
    local getter=channel==true and UnitChannelDuration or UnitCastingDuration
    return ns.rendering.nativeTimer(state.hoverTimer,getter,"mouseover",current==true and type(channel)=="boolean")
end
local function publicCast(unit,isChannel)
    local fn=UnitCastingInfo
    if isChannel then fn=UnitChannelInfo end
    if type(fn)~="function" then return nil end
    local ok,name,_,_,startMs,endMs,_,a,b,c=pcall(fn,unit)
    if not ok then return nil end
    local present
    if not ns.state.isSecret(name) then present=name~=nil end
    if isChannel then return present,a,name,b,startMs,endMs end
    return present,b,name,c,startMs,endMs
end

-- Both clocks stay in their own checksum domain. In v111 the high bit of
-- the channel byte carries a whole, completed percent when timestamps are
-- public. No packet grows, and neither the name nor a guessed start is used.
local function timing(current,isChannel,startMs,endMs)
    local S=ns.state
    local lead=math.max(350,200+2*math.max(50,math.min(1000,S.updateRateMs or 100)))
    local kind=current==true and (isChannel==true and 2 or isChannel==false and 1 or 0) or 0
    local remaining=4294967295
    if current==true and not S.isSecret(startMs) and not S.isSecret(endMs)
        and type(startMs)=="number" and type(endMs)=="number" and startMs>=0 and endMs>startMs then
        local now=S.readableCall(GetTime)
        if type(now)=="number" and startMs<=now*1000 and endMs-now*1000<=86400000 then
            remaining=math.max(0,math.floor(endMs-now*1000))
            if kind==2 and remaining>0 then
                kind=128+math.min(99,math.floor((now*1000-startMs)*100/(endMs-startMs)))
            end
        end
    end
    return lead,remaining,kind
end

-- Restricted times go straight from the duration object to the stamped
-- native marker. Digits are spaced apart and the blue channel cross-checks
-- them. Never read the evaluated color in Lua.
local function timingColor(step,channel)
    local hi,lo=math.floor(step/10),step%10
    return CreateColor((15+24*hi)/255,(15+24*lo)/255,((channel and 192 or 104)+8*((hi+3*lo)%8))/255,1)
end
local elapsedCurve
local function paintRestricted(owner,unit,dot,channel,lead)
    local color
    if channel then
        if not elapsedCurve then
            local c=C_CurveUtil.CreateColorCurve();c:SetType(Enum.LuaCurveType.Step)
            for i=0,99 do c:AddPoint(i/100,timingColor(i,true)) end
            c:AddPoint(1,CreateColor(1,0,0,1))
            elapsedCurve=c
        end
        color=UnitChannelDuration(unit):EvaluateElapsedPercent(elapsedCurve)
    else
        if owner.windowLead~=lead then
            local c=C_CurveUtil.CreateColorCurve();c:SetType(Enum.LuaCurveType.Step)
            c:AddPoint(0,CreateColor(1,0,0,1));c:AddPoint(.000001,CreateColor(0,1,0,1))
            for i=math.floor(lead/100)+1,50 do
                c:AddPoint(math.max(lead,(i-1)*100)/1000+.000001,timingColor(i,false))
            end
            c:AddPoint(5.000001,CreateColor(.2,.2,.2,1))
            owner.windowCurve=c;owner.windowLead=lead
        end
        color=UnitCastingDuration(unit):EvaluateRemainingDuration(owner.windowCurve)
    end
    dot:SetVertexColor(color:GetRGBA())
end
local function paintTiming(owner,unit,dot,kind,remaining,lead)
    local R=ns.features.RangeTracking
    R.paintColor(dot,1,.65,0,1)
    if kind==0 then return end
    if remaining==4294967295 then
        pcall(paintRestricted,owner,unit,dot,kind==2,lead)
    elseif remaining==0 then R.paintColor(dot,1,0,0,1)
    elseif kind==1 then R.paintFlag(dot,remaining<=lead) end
end
function I.extraPacket(tick)
    local S=ns.state;local G=ns.features.GroupContext;local R=ns.features.RangeTracking
    if G.text(G.player("class"),16)~="PALADIN" then return nil end
    local specs=ns.classes.PALADIN and ns.classes.PALADIN.specs;local targetSpec,hoverSpec
    for _,spec in ipairs(specs or {}) do if spec.key=="paladin.repentance" then targetSpec=spec elseif spec.key=="paladin.mouseoverRepentance" then hoverSpec=spec end end
    if not targetSpec or not hoverSpec then return nil end
    local target,trOK,tr,tuOK,tu,tm,trSource,tuSource=ns.features.Healing.spell(targetSpec,"target")
    if target.learned.value~=true or (target.id or 0)<=0 then return nil end
    local hover,hrOK,hr,huOK,hu,hm,hrSource,huSource=ns.features.Healing.spell(hoverSpec,"mouseover")
    if hover.id~=target.id or hover.learned.value~=true then return nil end
    local state=extraState();if not state then return nil end
    local identity=G.text(G.read(UnitGUID,1,"mouseover"),40) or ""
    if identity~=state.identity then state.identity=identity;state.generation=ns.mouseover.advance(state.generation,true);state.sequence=(state.sequence+1)%65536;state.active=nil;state.channel=nil;state.activity=nil;state.eventID=nil end
    local function flag(fn,...)return G.code(G.read(fn,1,...))end
    local selectedType,typeConflict=humanoid(state,"target",1,S.auraGeneration,tick)
    local flags=flag(UnitExists,"mouseover")+flag(UnitIsDeadOrGhost,"mouseover")*4+flag(UnitCanAttack,"player","mouseover")*16+flag(UnitIsUnit,"mouseover","player")*64+flag(UnitIsVisible,"mouseover")*256+flag(UnitIsUnit,"mouseover","target")*1024+humanoid(state,"mouseover",2,state.generation,tick)*4096
    local casting,blocked,name,id,startMs,endMs=publicCast("mouseover",false)
    local channeling,channelBlocked,channelName,channelID,channelStart,channelEnd=publicCast("mouseover",true)
    local current,channel
    if casting==true then current=true;channel=false
    elseif channeling==true then current=true;channel=true;blocked=channelBlocked;name=channelName;id=channelID;startMs=channelStart;endMs=channelEnd
    elseif casting==false and channeling==false then current=false
    else
        current=state.active;channel=state.channel
        if channel==true then blocked=channelBlocked;startMs=channelStart;endMs=channelEnd end
    end
    if current==true and state.active~=true then state.sequence=(state.sequence+1)%65536 end
    state.active=current;state.channel=channel
    local lead,remaining,kind=timing(current,channel,startMs,endMs)
    if current==true then
        if S.isSecret(id) or type(id)~="number" then id=state.eventID end
        if S.isSecret(name) or type(name)~="string" then name=id and S.readableCall(S.spellAPI.GetSpellName,id) or nil end
    else id=nil;name=nil end
    if S.isSecret(id) or type(id)~="number" or id<=0 or id~=math.floor(id) then id=0 end
    if S.isSecret(name) or type(name)~="string" then name="" end
    name=name:sub(1,32)
    local function binding(spec)
        local M=S.managedSpells;local e=M and M.entries["PALADIN:"..(spec.managedName or spec.name)]
        return S.bindingsValid and e and M.current(e) and e.id==target.id and e.unit==(spec.unit or "target") and S.compactBindingCode(e.key) or 0
    end
    local spellFlags=G.code(target.learned)+G.code(target.usable)*4+G.code(target.mana)*16+G.code(target.ready)*64
    local use=S.spellUseCode(targetSpec.key)+S.spellUseCode(hoverSpec.key)*4
    local hoverClock,assigned=extraHoverClock(state,current,channel)
    local bandageA=extraPublicAura("player",11196,"Recently Bandaged","HARMFUL")
    local bandageB=extraPublicAura("player",1305047,"Recently Bandaged","HARMFUL")
    local bandage
    if bandageA.value==true or bandageB.value==true then bandage={status="observed",value=true}
    elseif bandageA.status=="observed" and bandageB.status=="observed" then bandage={status="observed",value=false}
    else bandage={} end
    local auraProof=extraNativeAuras(state)+G.code(extraPublicAura("target",20066,"Repentance","HARMFUL"))+4*G.code(bandage)
    local packet=ns.wire.schemas.interruptTargets..S.bytes(S.setupSession,4)..S.bytes(tick,4)..S.bytes(S.auraGeneration,1)..S.bytes(S.setupRevision or 0,4)..S.bytes(target.id,4)..S.bytes(binding(targetSpec),2)..S.bytes(binding(hoverSpec),2)..S.bytes(use,1)..S.bytes(spellFlags,1)..S.bytes(G.code(target.range)+G.code(hover.range)*4,1)..S.bytes(selectedType,1)..S.bytes(state.generation,4)..S.bytes(flags,2)..S.bytes(current==true and 2 or current==false and 1 or 0,1)..S.bytes(kind,1)..S.bytes(state.sequence,2)..S.bytes(id,4)..S.bytes(lead,2)..S.bytes(remaining,4)..S.bytes(hoverClock.status,1)..S.bytes(assigned and 1 or 0,1)..S.bytes(hoverClock.value,4)..S.bytes(auraProof,1)..S.bytes(#identity,1)..identity..S.bytes(#name,1)..name
    packet=packet..S.bytes(S.adler32(packet),4);assert(#packet<=134,"alternate interrupt source capacity exceeded")
    for _,p in ipairs(state.auraSignals) do R.paintColor(p,0,.25,1,1) end
    for _,p in ipairs(state.cells) do R.paintColor(p,1,.65,0,1) end
    local function nativeRange(offset,spec,unit,rangeOK,rangeRaw,usableOK,usableRaw,manaRaw,rangeSource,usableSource)
        local cells={state.cells[offset],state.cells[offset+1],state.cells[offset+2],state.cells[offset+3]}
        local a,b=R.render(cells,target.id,unit,rangeOK,rangeRaw,usableOK,usableRaw,manaRaw,rangeSource,usableSource)
        R.paintColor(cells[2],a and 0 or 1,a and 1 or .65,a and 1 or 0,1);R.paintFlag(cells[4],b)
    end
    nativeRange(2,targetSpec,"target",trOK,tr,tuOK,tu,tm,trSource,tuSource)
    nativeRange(6,hoverSpec,"mouseover",hrOK,hr,huOK,hu,hm,hrSource,huSource)
    pcall(function()
        if not state.readyCurve then local c=C_CurveUtil.CreateColorCurve();c:SetType(Enum.LuaCurveType.Step);c:AddPoint(0,CreateColor(0,1,0,1));c:AddPoint(.000001,CreateColor(.2,.2,.2,1));state.readyCurve=c end
        local duration=C_Spell.GetSpellCooldownDuration(target.id,false);local color=duration:EvaluateRemainingDuration(state.readyCurve);state.cells[1]:SetVertexColor(color:GetRGBA())
    end)
    if current==true then
        pcall(R.paintBoolean,state.cells[10],blocked,{.2,.2,.2,1},{0,1,0,1})
        paintTiming(state,"mouseover",state.cells[11],kind,remaining,lead)
    end
    local checksum=S.adler32(packet:sub(1,-5))
    creatureLane(state,checksum,typeConflict)
    for i,p in ipairs(state.stamp) do local c=math.floor(checksum/256^(i-1))%256/255;R.paintColor(p,c,c,c,1) end
    return packet
end
-- Public cast identity is shared by every class. The restricted interruptibility
-- flag stays native; its checksum stamp joins it to this exact packet.
function I.packet(tick,body)
    local S=ns.state
    -- Keep the HHG7 body unchanged. HHE2 alone adds cast type, timing lead,
    -- and optional public remaining milliseconds; restricted timing stays native.
    local packet=ns.wire.schemas.enemyCast..S.bytes(S.setupSession,4)..S.bytes(tick,4)..S.bytes(S.auraGeneration,1)..body..I.timingBytes
    local checksum=S.adler32(packet)
    for i,p in ipairs(I.stamp or {}) do local c=math.floor(checksum/256^(i-1))%256/255;p:SetColorTexture(c,c,c,1) end
    return packet..S.bytes(checksum,4)
end
function I.bytes()
    local S=ns.state
    local casting,blocked,name,id,startMs,endMs=publicCast("target",false)
    local channelling,channelBlocked,channelName,channelID,channelStart,channelEnd=publicCast("target",true)
    local current
    if casting==true then current=true;channel=false
    elseif channelling==true then current=true;channel=true;blocked=channelBlocked;name=channelName;id=channelID;startMs=channelStart;endMs=channelEnd
    elseif casting==false and channelling==false then current=false;channel=nil
    else
        current=active
        if channel then blocked=channelBlocked;startMs=channelStart;endMs=channelEnd end
    end
    if current==true and active~=true then sequence=(sequence+1)%65536 end
    active=current
    local lead,remaining,kind=timing(current,channel,startMs,endMs)
    if I.window then paintTiming(I,"target",I.window,kind,remaining,lead) end
    I.timingBytes=S.bytes(kind,1)..S.bytes(lead,2)..S.bytes(remaining,4)
    if I.dot then
        local ok,painted=pcall(function()
            if current~=true then return false end
            return ns.features.RangeTracking.paintBoolean(I.dot,blocked,{.2,.2,.2,1},{0,1,0,1})
        end)
        if not ok or painted~=true then ns.features.RangeTracking.paintColor(I.dot,1,.65,0,1) end
    end
    if current==true then
        if S.isSecret(id) or type(id)~="number" then id=eventID end
        if S.isSecret(name) or type(name)~="string" then name=eventName end
    else name=nil;id=nil end
    if S.isSecret(id) or type(id)~="number" or id<=0 or id~=math.floor(id) then id=0 end
    if S.isSecret(name) or type(name)~="string" then name="" end
    name=string.sub(name,1,32)
    return S.bytes(id,4)..S.bytes(#name,1)..name..S.bytes(current==true and 2 or current==false and 1 or 0,1)..S.bytes(sequence,2)
end
