-- Movable HUD, schema markers, target flags and melee probes.
local _, ns = ...
local S = ns.state

-- Shared packet/gauge sections plus one active-class widget section.
-- Geometry changes here are mirrored by the desktop reader. A class contributes
-- native widgets; framing, setup, RGB transport and roster rows stay shared.
ns.bridgeLayouts={}
for class,module in pairs(ns.classes) do
    if module.denseBridgeLayout then ns.bridgeLayouts[class]=module.denseBridgeLayout end
end

local topBands={0,28,98,135,191,245,299}
local topStrip={
    -- Keep timing, its footer markers and the optional native debuff names
    -- together. Only the shorter 37px data band sits under the stock buffs.
    thin={key="paladin-top-center-v1",width=3000,height=56,marker={32/255,32/255,1},
        bands={0,28,56,98,135,191,245,299},
        placements={{0,28},{0,0},{500,0},{2500,0},{1500,0},{2000,0},{1000,0}}},
    wide={key="paladin-top-wide-v1",width=2500,height=70,marker={32/255,160/255,1},
        placements={{1000,0},{0,0},{1000,28},{500,0},{1500,0},{2000,0}}},
    narrow={key="paladin-top-narrow-v1",width=1500,height=110,marker={32/255,96/255,1},
        placements={{0,70},{0,0},{1000,54},{500,0},{500,56},{1000,0}}},
}
local topGeometry={}
ns.paladinTopGeometry=topGeometry
function topGeometry.active()
    local profile=S.currentBridgeProfile
    return profile and profile.topStrip
end
function topGeometry.select(width)
    if type(width)~="number" or width~=width or width==math.huge then return nil end
    if width>=topStrip.thin.width then return topStrip.thin end
    if width>=topStrip.wide.width then return topStrip.wide end
    if width>=topStrip.narrow.width then return topStrip.narrow end
end
function topGeometry.translate(x,y)
    local active=topGeometry.active()
    if active then
        local bands=active.bands or topBands
        for i,placement in ipairs(active.placements) do
            if y>=bands[i] and y<bands[i+1] then
                return x+placement[1],y-bands[i]+placement[2]
            end
        end
    end
    return x,y
end
function topGeometry.point(widget,parent,x,y)
    if parent==S.hud then x,y=topGeometry.translate(x,y) end
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
end

S.hud = CreateFrame("Frame", "FeuxtonHud", UIParent)
ns.hud = S.hud
-- Keep the wire above fullscreen low-health flashes. Their tint corrupts RGB
-- cells and native gauges precisely when survival observations matter most.
S.hud:SetFrameStrata("TOOLTIP")
S.hud:SetSize(668, 114)
S.hud:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 32, -280)
S.hud:SetMovable(true)
S.hud:SetClampedToScreen(true)
S.hud:EnableMouse(false)
-- Include the compact aura and unit rows in the screen clamp.
S.hud:SetClampRectInsets(0,0,0,-114)
S.hudDragHandle=CreateFrame("Frame",nil,S.hud)
S.hudDragHandle:SetPoint("TOPLEFT",24,0)
S.hudDragHandle:SetSize(610,25)
S.hudDragHandle:EnableMouse(false)
S.hudDragHandle:RegisterForDrag("LeftButton")
S.hudDragHandle:SetScript("OnMouseDown",function() S.hudDragMoved=false end)
S.hudDragHandle:SetScript("OnMouseUp",function(self,button)
    if S.hudUnlocked and button=="LeftButton" and not S.hudDragMoved and ns.rateSettings then ns.rateSettings:Show() end
end)
S.hudDragHandle:SetScript("OnDragStart",function()
    if not S.hudUnlocked then return end
    S.hudDragMoved=true
    S.hudDragging=true
    S.hud:StartMoving()
end)
local function finishHudDrag()
    S.hudDragging=false
    S.hud:StopMovingOrSizing()
    if type(S.snapHudToPixels)=="function" then S.snapHudToPixels() end
    S.hud:SetUserPlaced(true)
end
S.hudDragHandle:SetScript("OnDragStop",finishHudDrag)
function S.setHudUnlocked(unlocked)
    unlocked=unlocked and not topGeometry.active()
    S.hudUnlocked=unlocked
    if not unlocked and S.hudDragging then finishHudDrag() end
    S.hudDragHandle:EnableMouse(unlocked)
    for _,button in ipairs(S.useButtons) do button:EnableMouse(unlocked) end
    if S.hudSettingsButton then
        S.hudSettingsButton:EnableMouse(unlocked)
        if unlocked and S.compactBridge then S.hudSettingsButton:Show() else S.hudSettingsButton:Hide() end
    end
    if ns.rateSettings and ns.rateSettings.hudUnlocked then ns.rateSettings.hudUnlocked:SetChecked(unlocked) end
end
-- The calibration digits and clock dot live in the header. Their readers need
-- opaque black around the glyphs. Packet, gauge and native panels back their
-- own samples; the remaining HUD can show the game through its gaps.
local headerBackground=S.hud:CreateTexture(nil,"BACKGROUND")
headerBackground:SetPoint("TOPLEFT",S.hud,"TOPLEFT",0,0)
headerBackground:SetPoint("TOPRIGHT",S.hud,"TOPRIGHT",0,0)
headerBackground:SetHeight(20)
headerBackground:SetColorTexture(0,0,0,1)
-- The fixed header identifies the HUD. The active bridge owns the lower
-- witness so only its current layout can mark the bottom edge.
local originMarkers={}
for index, color in ipairs({ {1,0,1}, {0,1,1}, {1,1,0} }) do
    local marker = S.hud:CreateTexture(nil, "OVERLAY")
    marker:SetSize(4, 4); marker:SetPoint("TOPLEFT", 4 + (index - 1) * 6, -3)
    marker:SetColorTexture(color[1], color[2], color[3], 1)
    originMarkers[index]=marker
end
S.heartbeat = S.hud:CreateTexture(nil, "OVERLAY")
S.heartbeat:SetSize(8, 8)
S.heartbeat:SetPoint("TOPRIGHT", -10, -8)
function S.configureHudHeader(profile)
    local point=topGeometry.point
    point(headerBackground,S.hud,0,0)
    headerBackground:SetSize(profile.width,20)
    for i,dot in ipairs(originMarkers) do point(dot,S.hud,4+(i-1)*6,3) end
    point(S.heartbeat,S.hud,profile.width-18,8)
end
S.phase, S.elapsedTotal = 0, 0
S.hud:SetScript("OnUpdate", function(self, elapsed)
    S.elapsedTotal = S.elapsedTotal + elapsed
    if S.elapsedTotal < 0.25 then return end
    S.elapsedTotal = 0
    S.phase = 1 - S.phase
    S.heartbeat:SetColorTexture(S.phase, 1 - S.phase, 1, 1)
end)

S.targetFlags = {}
for index, name in ipairs({ "TARGET", "DEAD", "SELF", "ENEMY", "PET", "AUTO" }) do
    local dot = S.hud:CreateTexture(nil, "OVERLAY")
    dot:SetSize(8, 8)
    dot:SetPoint("TOPLEFT", 12 + (index - 1) * 82, -30)
    local label = S.hud:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    S.bridgeLabel(label)
    label:SetPoint("LEFT", dot, "RIGHT", 4, 0)
    label:SetText(name)
    S.targetFlags[index] = dot
end
S.autoActive = nil
S.autoStateSource = "not refreshed"
function S.drawFlag(dot, value)
    if S.isSecret(value) or type(value) ~= "boolean" then
        dot:SetColorTexture(1, 0.65, 0, 1)
    elseif value then
        dot:SetColorTexture(0, 1, 0, 1)
    else
        dot:SetColorTexture(0.2, 0.2, 0.2, 1)
    end
end
-- Range probes do not cast spells or depend on cooldown/resource usability.
-- Their own markers let older readers safely ignore this optional extension.
S.meleeProbes = {
    {name="Wing Clip",short="WING",base=2974},
    {name="Disengage",short="DIS",base=781},
}
for index,probe in ipairs(S.meleeProbes) do
    probe.dot=S.hud:CreateTexture(nil,"OVERLAY")
    probe.dot:SetSize(8,8); probe.dot:SetPoint("TOPLEFT",504+(index-1)*82,-30)
    S.drawFlag(probe.dot,nil)
    local label=S.hud:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    S.bridgeLabel(label)
    label:SetPoint("LEFT",probe.dot,"RIGHT",4,0); label:SetText(probe.short)
end
S.meleeMarkers={}
for index,color in ipairs({{0,1,1},{1,0,1}}) do
    local marker=S.hud:CreateTexture(nil,"OVERLAY")
    marker:SetSize(4,4); marker:SetPoint("TOPLEFT",640+(index-1)*10,-30)
    marker:SetColorTexture(color[1],color[2],color[3],1)
    S.meleeMarkers[index]=marker
end
function S.refreshMeleeRanges()
    local hostile=S.readableCall(UnitExists,"target")==true
        and S.readableCall(UnitIsDeadOrGhost,"target")==false
        and S.readableCall(UnitIsUnit,"target","player")==false
        and S.readableCall(UnitCanAttack,"player","target")==true
    for _,probe in ipairs(S.meleeProbes) do
        local value
        if hostile and probe.known==true and type(probe.spellID)=="number" then
            local native=type(S.spellAPI.IsSpellInRange)=="function"
            local observed=ns.features.RangeTracking.readRange(native and S.spellAPI.IsSpellInRange or IsSpellInRange,native and probe.spellID or probe.name,"target")
            if observed.status=="observed" then value=observed.value end
            if type(value)=="number" then
                if value==1 then value=true elseif value==0 then value=false else value=nil end
            end
        end
        probe.range=value
        S.drawFlag(probe.dot,value)
    end
end
function S.refreshFlags()
    -- IsAutoRepeatSpell describes the spell's type, not whether it is enabled.
    -- Read the current/queued Auto Shot state; fall back to explicit events.
    local current = S.readableCall(S.spellAPI.IsCurrentSpell, 75)
    if S.autoStateSource=="autorepeat event" then
        -- Explicit start/stop events remain authoritative once received.
    elseif type(current)=="boolean" then S.autoActive=current; S.autoStateSource="C_Spell.IsCurrentSpell(75)"
    elseif S.autoStateSource=="C_Spell.IsCurrentSpell(75)" then S.autoActive=nil; S.autoStateSource="current state unavailable" end
    local exists=S.readableCall(UnitExists,"target")
    local dead=S.readableCall(UnitIsDeadOrGhost,"target")
    local attackable=S.readableCall(UnitCanAttack,"player","target")
    S.drawFlag(S.targetFlags[1], exists)
    S.drawFlag(S.targetFlags[2], dead)
    S.drawFlag(S.targetFlags[3], S.readableCall(UnitIsUnit, "target", "player"))
    S.drawFlag(S.targetFlags[4], attackable)
    if S.observeSelectedEnemy then S.observeSelectedEnemy(exists,dead,attackable) end
    S.drawFlag(S.targetFlags[5], S.readableCall(UnitExists, "pet"))
    S.targetFlags[6]:SetVertexColor(1,1,1,1)
    S.drawFlag(S.targetFlags[6], S.autoActive)
    local meleeClass=ns.features.GroupContext.player("class").value
    if meleeClass=="PALADIN" or meleeClass=="SHAMAN" or meleeClass=="WARRIOR" or meleeClass=="ROGUE" then
        local ok,value=pcall(S.spellAPI.IsCurrentSpell or IsCurrentSpell,6603)
        if ok and not S.isSecret(value) and type(value)=="boolean" then S.drawFlag(S.targetFlags[6],value)
        elseif ok and S.isSecret(value) then
            S.targetFlags[6]:SetColorTexture(1,1,1,1)
            local rendered=pcall(function() local c=C_CurveUtil.EvaluateColorFromBoolean(value,CreateColor(0,1,0,1),CreateColor(.2,.2,.2,1));S.targetFlags[6]:SetVertexColor(c:GetRGBA()) end)
            if not rendered then S.targetFlags[6]:SetVertexColor(1,1,1,1);S.drawFlag(S.targetFlags[6],S.meleeActive) end
        else S.drawFlag(S.targetFlags[6],S.meleeActive) end
    end
    if S.denseTargetStamp then local c=S.auraGeneration/255;S.denseTargetStamp:SetColorTexture(c,c,c,1) end
    S.refreshMeleeRanges()
end

