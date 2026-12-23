-- Native player-aspect widgets and flags.
local _, ns = ...
local S = ns.state

-- Optional player-buff extension. Native widgets render the player's auras;
-- no aura contents or protected visibility are inspected by addon Lua.
do
    local hunter=ns.classes.HUNTER
    local L=hunter.nativeLayout
    local group,range=ns.features.GroupContext,ns.features.RangeTracking
    local panel=CreateFrame("Frame",nil,S.hud)
    S.playerPanel=panel
    panel:SetPoint("TOPLEFT",S.hud,"TOPLEFT",0,-L.player); panel:SetSize(L.width,L.target-L.player)
    S.hud:SetClampRectInsets(0,0,0,-202)
    S.playerAuraBackground=hunter.auraHeader(panel)
    for i,color in ipairs({{0,1,1},{1,1,0},{1,0,1}}) do
        local dot=panel:CreateTexture(nil,"OVERLAY"); dot:SetSize(4,4)
        dot:SetPoint("TOPLEFT",4+(i-1)*6,0); dot:SetColorTexture(color[1],color[2],color[3],1)
    end
    local combat=panel:CreateTexture(nil,"OVERLAY"); combat:SetSize(4,4); combat:SetPoint("TOPLEFT",S.hud,"TOPLEFT",4,-L.playerFlagsY)
    range.initialize(combat,1,.65,0,1)
    local combatActive,combatClear={0,1,0,1},{.2,.2,.2,1}
    local function paintCombat()
        return range.paintBoolean(combat,group.nativePlayerCombat(group.player("combat")),combatActive,combatClear)
    end
    local moving=panel:CreateTexture(nil,"OVERLAY"); moving:SetSize(4,4); moving:SetPoint("TOPLEFT",S.hud,"TOPLEFT",10,-L.playerFlagsY)
    for i,name in ipairs({"COMBAT","MOVING"}) do
        local label=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    S.bridgeLabel(label)
        label:SetPoint("TOPLEFT",24+(i-1)*82,-14); label:SetText(name)
    end
    local readyDot=panel:CreateTexture(nil,"OVERLAY"); readyDot:SetSize(4,4); readyDot:SetPoint("TOPLEFT",S.hud,"TOPLEFT",16,-L.playerFlagsY)
    local nonce=math.random(1,16777215)
    local sessionDot=panel:CreateTexture(nil,"OVERLAY"); sessionDot:SetSize(4,4); sessionDot:SetPoint("TOPLEFT",S.hud,"TOPLEFT",22,-L.playerFlagsY)
    sessionDot:SetColorTexture(math.floor(nonce/65536)/255,math.floor(nonce/256)%256/255,nonce%256/255,1)
    local original=ns.spellCatalog.HUNTER.aspects
    local specs={}
    for i,spec in ipairs(original) do
        spec.x,spec.y=hunter.nativeTile(#S.tiles+i);specs[i]=spec
    end
    local extras={}
    if S.readableCall(function() local _,class=UnitClass("player");return class end)=="HUNTER" then
        extras=ns.spellCatalog.HUNTER.extraAspects
        for i,spec in ipairs(extras) do
            spec.extraAspect=true
            spec.x,spec.y=L.extraAspectX,L.extraAspectY+(i-1)*L.rowPitch
            specs[#specs+1]=spec
        end
    end
    ns.playerBuffSpecs=specs
    local function aspectPoint(widget,spec,x,y)
        widget:SetPoint("TOPLEFT",S.hud,"TOPLEFT",spec.x+x,-(spec.y+y))
    end
    for _,spec in ipairs(specs) do
        spec.icon=panel:CreateTexture(nil,"ARTWORK"); spec.icon:SetSize(L.iconSize,L.iconSize); aspectPoint(spec.icon,spec,0,0)
        spec.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        local backing=panel:CreateTexture(nil,"ARTWORK"); backing:SetSize(L.aspectFilterSize,L.aspectFilterSize); aspectPoint(backing,spec,0,L.iconSize)
        backing:SetColorTexture(0,0.25,1,1)
        spec.learnedDot=panel:CreateTexture(nil,"OVERLAY"); spec.learnedDot:SetSize(4,4); aspectPoint(spec.learnedDot,spec,L.aspectLearnedX,L.learnedY)
        local label=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall"); label:SetPoint("TOPLEFT",spec.x+44,-12); label:SetText(spec.short)
    S.bridgeLabel(label)
        spec.binding=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall"); spec.binding:SetPoint("TOPLEFT",spec.x+44,-26); spec.binding:SetText("--")
        -- Keep the readiness dial above the panel backdrop; the native cooldown draws its swipe above it.
        spec.dial=panel:CreateTexture(nil,"ARTWORK"); spec.dial:SetSize(22,22); aspectPoint(spec.dial,spec,L.secondDialX,0)
        spec.cooldown=CreateFrame("Cooldown",nil,panel,"CooldownFrameTemplate"); spec.cooldown:SetAllPoints(spec.dial)
        spec.cooldown:SetDrawEdge(false); spec.cooldown:SetDrawSwipe(true); spec.cooldown:SetSwipeColor(0,0,0,1); spec.cooldown:SetHideCountdownNumbers(true)
        spec.warning=panel:CreateTexture(nil,"OVERLAY"); spec.warning:SetSize(4,4); aspectPoint(spec.warning,spec,L.signalX+2*L.signalSpacing,L.signalY)
        spec.warningSource=panel:CreateTexture(nil,"OVERLAY"); spec.warningSource:SetSize(4,4); aspectPoint(spec.warningSource,spec,L.signalX+3*L.signalSpacing,L.signalY)
        ns.features.RangeTracking.initialize(spec.warning,1,.65,0,1)
        ns.features.RangeTracking.initialize(spec.warningSource,1,.65,0,1)
    end
    for _,spec in ipairs(specs) do
        local button=S.attachSpellUse(panel,spec.icon,spec.key)
        if spec.extraAspect then
            button.useDot:ClearAllPoints();aspectPoint(button.useDot,spec,22,L.signalY)
        end
    end
    S.refreshSpellUse()
    local native,filtered,ready,errorText
    local aspectIDs={}
    for _,spec in ipairs(specs) do
        for _,id in ipairs(spec.ids) do aspectIDs[id]=true end
    end
    function S.isPlayerAspectSpell(id)
        return aspectIDs[id]==true and S.readableCall(function()
            local _,class=UnitClass("player");return class
        end)=="HUNTER"
    end
    local settledAt=GetTime()+0.6
    local ok,err=pcall(function()
        native=CreateFrame("AuraContainer",nil,panel,"CustomAuraContainerTemplate")
        -- Reserve the complete four-pixel header for the desktop reader.
        local width=L.auraPitch*24
        native:SetPoint("TOPLEFT",L.auraX,-L.auraIconY); native:SetSize(width,L.auraSize)
        local layout={elementWidth=L.auraSize,elementHeight=L.auraSize,elementSpacing=L.auraPitch-L.auraSize,lineSpacing=2}
        native:AddAuraGroup("playerBuffs","HELPFUL",{maxFrameCount=24,candidateFilters={},layout=layout,
            initializeFrame=function(button)
                button:SetSize(L.auraSize,L.auraSize); button:EnableMouse(false)
                hunter.auraBacking(button,0,0,true)
                local icon=button:CreateTexture(nil,"ARTWORK"); icon:SetAllPoints(button); button:SetIcon(icon)
                -- Keep the presence marker at its existing sampling position.
                local dot=button:CreateTexture(nil,"OVERLAY"); dot:SetSize(4,4); dot:SetPoint("TOPRIGHT",button,"TOPRIGHT",0,L.auraIconY-L.auraMarkerY); dot:SetColorTexture(0,1,0,1)
            end})
        native:SetAuraGroupLayout("playerBuffs",layout); native:SetFlowLayoutAnchorPoint("TOPLEFT")
        native:SetFlowLayoutGrowthDirection(AnchorUtil.FlowDirection.Right,AnchorUtil.FlowDirection.Down)
        native:SetFlowLayoutMaximumLineSize(width); native:SetUnit("player"); native:SetEnabled(true)
        filtered=CreateFrame("AuraContainer",nil,panel,"CustomAuraContainerTemplate")
        filtered:SetAllPoints(panel)
        for _,spec in ipairs(original) do
            local ids={}; for _,id in ipairs(spec.ids) do ids[id]=true end
            local slotX,slotY=spec.x,L.player-spec.y-L.iconSize
            local signalIndex
            if ns.declareNativeSignalAura then local declared,index=pcall(ns.declareNativeSignalAura,original,spec.key,"player",nonce,"HELPFUL",1);if declared then signalIndex=index end end
            filtered:AddAuraSlot(spec.key,"HELPFUL",{candidateFilters={includeSpellIDs=ids},initializeFrame=function(button)
                button:SetSize(L.aspectFilterSize,L.aspectFilterSize); button:SetPoint("TOPLEFT",filtered,"TOPLEFT",slotX,slotY); button:EnableMouse(false)
                local icon=button:CreateTexture(nil,"ARTWORK"); icon:SetAllPoints(button); button:SetIcon(icon)
                local signal=button:CreateTexture(nil,"OVERLAY"); signal:SetAllPoints(button); signal:SetColorTexture(0,1,0,1)
                if signalIndex and ns.attachNativeSignalAura then pcall(ns.attachNativeSignalAura,signalIndex,button) end
            end})
        end
        filtered:SetUnit("player"); filtered:SetEnabled(true); ready=true
    end)
    if not ok then errorText=S.describe(err); if native then pcall(native.Hide,native) end; if filtered then pcall(filtered.Hide,filtered) end end
    -- Keep the optional controls separate. A failed extra filter must never
    -- invalidate the original player row or claim another Hunter's group aura.
    local function extraFilters()
        local filter=CreateFrame("AuraContainer",nil,panel,"CustomAuraContainerTemplate")
        filter:SetAllPoints(panel)
        for _,spec in ipairs(extras) do
            local ids={};for _,id in ipairs(spec.ids) do ids[id]=true end
            local x,y=spec.x,L.player-spec.y
            local function slot(key,include,dx,dy,size,r,g,b)
                filter:AddAuraSlot(key,"HELPFUL|PLAYER",{candidateFilters={includeSpellIDs=include},initializeFrame=function(button)
                    button:SetSize(size,size);button:SetPoint("TOPLEFT",filter,"TOPLEFT",x+dx,y-dy);button:EnableMouse(false)
                    local dot=button:CreateTexture(nil,"OVERLAY");dot:SetAllPoints(button);dot:SetColorTexture(r,g,b,1)
                end})
            end
            local guard=panel:CreateTexture(nil,"ARTWORK");guard:SetSize(4,4)
            aspectPoint(guard,spec,16,L.signalY);guard:SetColorTexture(1,0,1,1)
            slot(spec.key,ids,0,L.iconSize,L.aspectFilterSize,0,1,0)
            slot(spec.key.."Guard",{[2147483647]=true},16,L.signalY,4,1,0,0)
        end
        filter:SetUnit("player");filter:SetEnabled(true)
    end
    if #extras>0 then
        local prepared,problem=pcall(extraFilters)
        if not prepared then errorText=S.describe(problem) end
        -- HAX1 has a private 40 by 4 pixel strip. It consumes no dense
        -- capacity or source slot and references the exact completed frame.
        local cells,state={},{colors={},blocks={},extent=0}
        for i=0,39 do
            local cell=panel:CreateTexture(nil,"OVERLAY");cell:SetSize(2,2)
            cell:SetPoint("TOPLEFT",S.hud,"TOPLEFT",L.extraAspectX+(i%20)*2,-L.extraPacketY-math.floor(i/20)*2)
            cell:SetColorTexture(1,1,1,1);cell:SetVertexColor(0,0,0,1)
            cells[i+1]=cell;state.colors[i+1]=0
        end
        function hunter.publishAspects(tick,envelope)
            if not prepared or not ready or GetTime()<settledAt then return end
            local body=S.bytes(S.setupSession,4)..S.bytes(tick,4)..envelope:sub(-4)..S.bytes(S.bindingsValid and 1 or 0,1)
            for _,spec in ipairs(extras) do
                local cost=ns.features.CastTracking.manaFraction(S.boundSpellID(spec),spec.known)
                body=body..S.aspectBindingBytes(spec)..S.bytes(S.spellUseCode(spec.key),1)..S.bytes(cost,1)
            end
            local packet="HAX1"..S.bytes(#body+10,2)..body
            ns.rendering.paintRGB(state,cells,packet..S.bytes(S.adler32(packet),4))
        end
    end
    local function resolve()
        if S.readableCall(InCombatLockdown)~=false then return end
        for _,spec in ipairs(specs) do
            local info=S.readableCall(S.spellAPI.GetSpellInfo,spec.name)
            if spec.extraAspect then
                -- Name lookup can return the base rank. Prefer the highest
                -- explicitly learned player rank, never a similarly named spell.
                info=nil
                for i=#spec.ids,1,-1 do
                    local id=spec.ids[i]
                    local learned=S.readableCall(S.bookAPI.IsSpellKnown,id)
                    if type(learned)~="boolean" then learned=S.readableCall(IsSpellKnown,id) end
                    if learned==true then info=S.readableCall(S.spellAPI.GetSpellInfo,id);break end
                end
            end
            if type(info)~="table" then info=S.readableCall(S.spellAPI.GetSpellInfo,spec.base) end
            spec.spellID=S.safeField(info,"spellID"); spec.spellName=S.safeField(info,"name")
            local icon=S.safeField(info,"iconID"); if icon then spec.icon:SetTexture(icon) end
            spec.known=type(spec.spellID)=="number" and S.readableCall(S.bookAPI.IsSpellKnown,spec.spellID) or nil
            if type(spec.known)~="boolean" and type(spec.spellID)=="number" then spec.known=S.readableCall(IsSpellKnown,spec.spellID) end
            S.drawFlag(spec.learnedDot,spec.known)
        end
        return true
    end
    function S.resolvePlayerAspects()
        local eventOK,eventError=pcall(resolve)
        if not eventOK then errorText=S.describe(eventError) end
    end
    local elapsedTotal=0
    panel:SetScript("OnUpdate",function(self,elapsed)
        elapsedTotal=elapsedTotal+elapsed; if elapsedTotal<S.updateInterval() then return end; elapsedTotal=0
        local ok,painted=pcall(paintCombat)
        if not ok or not painted then
            -- The same public combat signal used by the Paladin can establish
            -- combat when the unit value cannot reach the native renderer.
            if S.readableCall(InCombatLockdown)==true then range.paintColor(combat,0,1,0,1)
            else range.paintColor(combat,1,.65,0,1) end
        end
        range.movement(moving)
        S.drawFlag(readyDot,ready==true and GetTime()>=settledAt)
        for _,spec in ipairs(specs) do
            pcall(S.renderCooldown,spec,spec.extraAspect)
            local selected=S.bindingsValid and S.preferredMapping(spec.mappings)
            local button=selected and selected.button
            local slot=button and S.readableCall(function() return button.action end)
            local valid=button and slot==selected.slot and S.readableCall(button.IsVisible,button)==true
            local source=valid and S.mirrorColor(spec.warning,button.icon or button.Icon,"GetVertexColor",true) or false
            if selected and selected.managed then
                spec.nativeSignals=spec.nativeSignals or {spec.warning,spec.warningSource,spec.warning,spec.warningSource}
                local _,usable=ns.features.RangeTracking.render(spec.nativeSignals,selected.id,"player");source=usable
            end
            ns.features.RangeTracking.paintFlag(spec.warningSource,source)
            if not source then ns.features.RangeTracking.paintColor(spec.warning,1,.65,0,1) end
        end
    end)
    local report=ns.hudReport
    ns.hudReport=function(add) report(add); add("Player aura widget ready",S.describe(ready)); if errorText then add("Player aura widget error",errorText) end end
    if resolve() then S.discoverBindings() end
end

