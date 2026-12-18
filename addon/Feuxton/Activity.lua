-- Public player / pet activity strip.
local _, ns = ...
local S = ns.state

-- Optional live activity strip. Readable booleans only; secrets remain unknown.
do
    local panel=CreateFrame("Frame",nil,S.hud)
    S.activityPanel=panel
    panel:SetPoint("TOPLEFT",S.hud,"TOPLEFT",0,-316); panel:SetSize(668,40)
    S.hud:SetClampRectInsets(0,0,0,-242)
    local bg=panel:CreateTexture(nil,"BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0,0,0,1)
    local hunterStance
    ns.configureHeaderActivity=function(profile)
        hunterStance=profile and profile.narrowHunter
        local packed=profile and profile.headerActivity
        if packed then bg:Hide();panel:SetHeight(12) else bg:Show();panel:SetHeight(40) end
        local function point(widget,x,y) widget:ClearAllPoints();widget:SetPoint("TOPLEFT",panel,"TOPLEFT",x,-y) end
        local narrow=profile and profile.width==500
        for i,dot in ipairs(S.activityDots or {}) do if packed then point(dot,narrow and 316+(i-1)*10 or 340+(i-1)*12,4) end end
        if packed then
            for i,dot in ipairs(S.activityMovementMarkers) do point(dot,(narrow and 468 or 540)+(i-1)*6,4) end
            point(S.activityMovement,narrow and 480 or 552,4)
        end
    end
    for i,color in ipairs({{1,1,0},{0,1,1},{1,0,1}}) do
        local marker=panel:CreateTexture(nil,"OVERLAY"); marker:SetSize(4,4)
        marker:SetPoint("TOPLEFT",4+(i-1)*6,0); marker:SetColorTexture(color[1],color[2],color[3],1)
    end
    local labels={"CAST","CHAN","ALIVE","PCMB","PTGT","SAME","ATK","FOLL","ASST","DEF","PASS","AC4","AC5","AC6","AC7"}
    local dots={}; S.activityDots=dots
    for i,name in ipairs(labels) do
        local label=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    S.bridgeLabel(label)
        label:SetPoint("TOPLEFT",12+(i-1)*44,-8); label:SetText(name)
        local dot=panel:CreateTexture(nil,"OVERLAY"); dot:SetSize(8,8)
        dot:SetPoint("TOPLEFT",12+(i-1)*44,-26); dots[i]=dot; S.drawFlag(dot,nil)
    end
    local stanceModes={1,2,4}
    local nativeStanceLastFrame=false
    local checkedColor,uncheckedColor={0,1,0,1},{.2,.2,.2,1}
    S.paintHunterPetStance=function(mode,native)
        local range=ns.features.RangeTracking
        local useNative=not mode and native and range and type(range.paintBoolean)=="function"
        for index,stance in ipairs(stanceModes) do
            local dot=dots[8+index]
            local painted=false
            if useNative and (native.canRelease or stance==4) then
                -- The handler renders the exact named slot's checked boolean
                -- directly. Never compare a restricted value or keep it.
                dot:SetColorTexture(1,1,1,1)
                local ok,result=pcall(range.paintBoolean,dot,native[stance],checkedColor,uncheckedColor)
                painted=ok and result==true
            end
            if not painted then
                if useNative or nativeStanceLastFrame then dot:SetVertexColor(1,1,1,1) end
                local active
                if mode then active=mode==stance end
                S.drawFlag(dot,active)
            end
        end
        nativeStanceLastFrame=useNative and true or false
    end
    -- Shared movement survives class layouts that hide the Hunter aura strip.
    S.activityMovement=panel:CreateTexture(nil,"OVERLAY")
    S.activityMovement:SetSize(8,8);S.activityMovement:SetPoint("TOPLEFT",652,-26)
    S.activityMovementMarkers={}
    for i,c in ipairs({{0,1,1},{1,0,1}}) do
        local marker=panel:CreateTexture(nil,"OVERLAY");marker:SetSize(4,4)
        marker:SetPoint("TOPLEFT",640+(i-1)*6,-26);marker:SetColorTexture(unpack(c))
        S.activityMovementMarkers[i]=marker
    end
    local tracking=ns.features.CastTracking
    local castActivity=tracking.newActivityState()
    tracking.currentActivity=castActivity
    tracking.currentFeedback=tracking.newFeedbackState()
    panel:SetScript("OnEvent",function(self,event,unit,guid,id,extra)
        tracking.feedbackEvent(tracking.currentFeedback,event,unit,guid,id,extra)
        if event=="UI_ERROR_MESSAGE" or event=="PLAYER_TARGET_CHANGED" then return end
        if event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_DEAD" then tracking.activityEvent(castActivity,event);return end
        if S.isSecret(unit) or unit~="player" then return end
        if event=="UNIT_SPELLCAST_SENT" then
            -- SENT carries target name before the GUID and spell ID.
            if tracking.protectedSent(castActivity,id,extra) then S.drawFlag(dots[2],nil) end
            return
        end
        if tracking.activityEvent(castActivity,event,guid,id) then
            -- Publish START before the next periodic update/receipt packet.
            S.drawFlag(dots[1],castActivity.cast);S.drawFlag(dots[2],tracking.channelFlag(castActivity,castActivity.channel))
        end
    end)
    for _,event in ipairs({"UNIT_SPELLCAST_START","UNIT_SPELLCAST_STOP","UNIT_SPELLCAST_FAILED","UNIT_SPELLCAST_INTERRUPTED","UNIT_SPELLCAST_SUCCEEDED","UNIT_SPELLCAST_SENT","UNIT_SPELLCAST_CHANNEL_START","UNIT_SPELLCAST_CHANNEL_STOP","PLAYER_ENTERING_WORLD","PLAYER_DEAD","PLAYER_TARGET_CHANGED"}) do pcall(panel.RegisterEvent,panel,event) end
    local feedbackOK,feedbackRegistered=pcall(panel.RegisterEvent,panel,"UI_ERROR_MESSAGE")
    tracking.feedbackRegistered=feedbackOK and not S.isSecret(feedbackRegistered) and feedbackRegistered~=false
    tracking.currentFeedback.registered=tracking.feedbackRegistered
    local elapsedTotal=0
    panel:SetScript("OnUpdate",function(self,elapsed)
        elapsedTotal=elapsedTotal+elapsed; if elapsedTotal<S.updateInterval() then return end; elapsedTotal=0
        S.drawFlag(dots[1],tracking.activityFlag(castActivity,UnitCastingInfo,"cast")); S.drawFlag(dots[2],tracking.activityFlag(castActivity,UnitChannelInfo,"channel"))
        ns.features.RangeTracking.movement(S.activityMovement)
        local exists=S.readableCall(UnitExists,"pet")
        local dead
        if exists==true then dead=S.readableCall(UnitIsDeadOrGhost,"pet") end
        local alive
        if exists==false then alive=false elseif type(dead)=="boolean" then alive=not dead end
        S.drawFlag(dots[3],alive)
        local petCombat,target
        if exists==true then petCombat=S.readableCall(UnitAffectingCombat,"pet"); target=S.readableCall(UnitExists,"pettarget") end
        S.drawFlag(dots[4],petCombat)
        S.drawFlag(dots[5],target)
        local same
        if target==true and S.readableCall(UnitExists,"target")==true then
            local threat=ns.features.HunterPetThreat
            if threat and threat.matchesTarget then same=threat.matchesTarget()
            else same=S.readableCall(UnitIsUnit,"pettarget","target") end
        elseif target==false then same=false end
        S.drawFlag(dots[6],same)
        for i,slot in ipairs({1,2,8,9,10}) do
            if i<=2 or not hunterStance then
                local active
                if exists==true then active=S.setupValue(GetPetActionInfo,4,slot) end
                if type(active)=="number" then active=active==1 end
                S.drawFlag(dots[6+i],active)
            end
        end
        for slot=4,7 do
            local enabled
            if exists==true then enabled=S.setupValue(GetPetActionInfo,6,slot) end
            if type(enabled)=="number" then enabled=enabled==1 end
            S.drawFlag(dots[8+slot],enabled)
        end
    end)
end

