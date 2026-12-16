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
    local specs=ns.spellCatalog.HUNTER.aspects
    for i,spec in ipairs(specs) do spec.x,spec.y=hunter.nativeTile(#S.tiles+i) end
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
    for _,spec in ipairs(specs) do S.attachSpellUse(panel,spec.icon,spec.key) end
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
        for _,spec in ipairs(specs) do
            local ids={}; for _,id in ipairs(spec.ids) do ids[id]=true end
            local slotX,slotY=spec.x,L.player-spec.y-L.iconSize
            local signalIndex
            if ns.declareNativeSignalAura then local declared,index=pcall(ns.declareNativeSignalAura,specs,spec.key,"player",nonce,"HELPFUL",1);if declared then signalIndex=index end end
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
    local function resolve()
        if S.readableCall(InCombatLockdown)~=false then return end
        for _,spec in ipairs(specs) do
            local info=S.readableCall(S.spellAPI.GetSpellInfo,spec.name)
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
            pcall(S.renderCooldown,spec)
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

