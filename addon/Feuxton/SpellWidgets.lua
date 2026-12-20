-- Spell widgets, spell resolution and native cooldown rendering.
local _, ns = ...
local S = ns.state

S.tiles, S.requested = {}, {}
S.bindingsValid = false
for index, spec in ipairs(S.hunterSpecs) do
    local tile = CreateFrame("Frame", nil, S.hud)
    tile:SetSize(58, 66)
    tile:SetPoint("TOPLEFT", 12 + (index<=10 and index-1 or index-11) * 65, index<=10 and -49 or -420)
    tile.icon = tile:CreateTexture(nil, "ARTWORK")
    tile.icon:SetSize(32, 32)
    tile.icon:SetPoint("TOPLEFT", 0, 0)
    tile.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    tile.dial = tile:CreateTexture(nil, "BACKGROUND")
    tile.dial:SetSize(22, 22)
    tile.dial:SetPoint("TOPRIGHT", 0, -5)
    tile.dial:SetColorTexture(0.35, 0.35, 0.35, 1)
    tile.cooldown = CreateFrame("Cooldown", nil, tile, "CooldownFrameTemplate")
    tile.cooldown:SetAllPoints(tile.dial)
    tile.cooldown:SetDrawEdge(false)
    tile.cooldown:SetDrawSwipe(true)
    tile.cooldown:SetSwipeColor(0, 0, 0, 1)
    tile.cooldown:SetHideCountdownNumbers(true)
    tile.learnedDot = tile:CreateTexture(nil, "OVERLAY")
    tile.learnedDot:SetSize(5, 5)
    tile.learnedDot:SetPoint("TOPRIGHT", -1, -1)
    tile.label = tile:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tile.label:SetPoint("TOPLEFT", 0, -36)
    tile.label:SetText(spec.short)
    tile.binding = tile:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tile.binding:SetPoint("TOPLEFT", 0, -50)
    tile.binding:SetText("--")
    tile.binding:SetWidth(28)
    tile.binding:SetJustifyH("LEFT")
    -- R/color, R/source, U/color, U/source. Colors are rendered directly;
    -- Lua does not compare or decode protected action-button values.
    tile.visualSignals = {}
    for signal = 1, 4 do
        local dot = tile:CreateTexture(nil, "OVERLAY")
        dot:SetSize(5, 5)
        dot:SetPoint("TOPLEFT", 30 + (signal - 1) * 7, -50)
        ns.features.RangeTracking.initialize(dot,1,.65,0,1)
        tile.visualSignals[signal] = dot
    end
    tile.renderStatus = "not queried"
    tile:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_NONE")
        GameTooltip:SetText(spec.name)
        GameTooltip:AddLine("Learned: " .. S.describe(self.known))
        GameTooltip:AddLine("Cooldown: " .. self.renderStatus)
        GameTooltip:AddLine("Small dots mirror bar range-key and usability-icon colors.", 1, 1, 1)
        for _, mapping in ipairs(self.mappings or {}) do
            GameTooltip:AddLine(mapping.key .. " | " .. mapping.kind .. " | slot " .. mapping.slot, 1, 1, 1)
        end
        GameTooltip:Show()
        -- Keep hover details outside the entire HUD, including the setup strip.
        -- Prefer above; when the HUD is near the top, use the space below it.
        local top = S.hud:GetTop() * S.hud:GetEffectiveScale()
        local screenTop = UIParent:GetHeight() * UIParent:GetEffectiveScale()
        local tooltipHeight = GameTooltip:GetHeight() * GameTooltip:GetEffectiveScale()
        GameTooltip:ClearAllPoints()
        if screenTop - top >= tooltipHeight + 8 then
            GameTooltip:SetPoint("BOTTOMLEFT", S.hud, "TOPLEFT", 0, 8)
        else
            GameTooltip:SetPoint("TOPLEFT", S.hud, "TOPLEFT", 0, -(S.hud:GetHeight()+8))
        end
    end)
    tile:SetScript("OnLeave", function() GameTooltip:Hide() end)
    tile:EnableMouse(true)
    S.attachSpellUse(tile,tile.icon,spec.key)
    if index==21 then
        tile:SetFrameLevel(20)
        tile:ClearAllPoints();tile:SetPoint("TOPLEFT",276,-356)
        tile.label:Hide();tile.binding:Hide()
    end
    S.tiles[index] = tile
end

function S.resolveSpells()
    S.refreshSpellUse()
    for index, spec in ipairs(S.hunterSpecs) do
        local tile = S.tiles[index]
        local info = S.readableCall(S.spellAPI.GetSpellInfo, spec.name)
        if type(info) ~= "table" then info = S.readableCall(S.spellAPI.GetSpellInfo, spec.base) end
        tile.spellID = S.safeField(info, "spellID")
        tile.spellName = S.safeField(info, "name")
        local icon = S.safeField(info, "iconID")
        if icon then tile.icon:SetTexture(icon) end
        tile.known = nil
        if type(tile.spellID) == "number" then
            tile.known = S.readableCall(S.bookAPI.IsSpellKnown, tile.spellID)
            if type(tile.known) ~= "boolean" then tile.known = S.readableCall(IsSpellKnown, tile.spellID) end
        elseif spec.base>0 and not S.requested[spec.base] and type(S.spellAPI.RequestLoadSpellData) == "function" then
            S.requested[spec.base] = true
            pcall(S.spellAPI.RequestLoadSpellData, spec.base)
        end
        S.drawFlag(tile.learnedDot, tile.known)
        tile.icon:SetDesaturated(tile.known == false)
    end
    for _,probe in ipairs(S.meleeProbes) do
        local info=S.readableCall(S.spellAPI.GetSpellInfo,probe.name)
        if type(info)~="table" then info=S.readableCall(S.spellAPI.GetSpellInfo,probe.base) end
        probe.spellID=S.safeField(info,"spellID")
        probe.known=nil
        if type(probe.spellID)=="number" then
            probe.known=S.readableCall(S.bookAPI.IsSpellKnown,probe.spellID)
            if type(probe.known)~="boolean" then probe.known=S.readableCall(IsSpellKnown,probe.spellID) end
        elseif not S.requested[probe.base] and type(S.spellAPI.RequestLoadSpellData)=="function" then
            S.requested[probe.base]=true; pcall(S.spellAPI.RequestLoadSpellData,probe.base)
        end
    end
    S.refreshMeleeRanges()
end

-- Retain only public presentation state.
-- Native cooldown values are still forwarded on every render.
function S.renderSpellIcon(tile,info)
    local icon=S.safeField(info,"iconID") or "Interface\\Icons\\INV_Misc_QuestionMark"
    if tile.feuxtonIcon~=icon then
        tile.feuxtonIcon=nil
        tile.icon:SetTexture(icon)
        tile.feuxtonIcon=icon
    end
end
local function cooldownColor(tile,rendered)
    if tile.feuxtonCooldownColor~=rendered then
        local shade=rendered and 1 or .35
        tile.feuxtonCooldownColor=nil
        tile.dial:SetColorTexture(shade,shade,shade,1)
        tile.feuxtonCooldownColor=rendered
    end
end
local function applyTiming(tile,data)
    tile.cooldown:SetCooldown(data.startTime,data.duration)
end
function S.renderCooldown(tile,skipObservation,cooldownSample)
    -- The shared diagnostic registry observes only public identity; duration
    -- objects continue through this renderer without being retained or decoded.
    if skipObservation~=true and ns.observeNativeCooldown then pcall(ns.observeNativeCooldown,tile) end
    if type(tile.spellID) ~= "number" or tile.known == false then
        if not tile.feuxtonCooldownCleared then
            tile.cooldown:Clear()
            tile.feuxtonCooldownCleared = true
        end
        cooldownColor(tile,false)
        tile.renderStatus = tile.known == false and "not learned" or "spell data unavailable"
        return
    end
    -- A native setter may mutate the widget before failing. Invalidate the
    -- public clear before either duration path attempts a write.
    tile.feuxtonCooldownCleared = nil
    if type(S.spellAPI.GetSpellCooldownDuration) == "function" and type(tile.cooldown.SetCooldownFromDurationObject) == "function" then
        -- Only explicitly off-GCD abilities exclude it. Their actual cooldown
        -- remains native, including when its duration is restricted.
        local ignoreGCD=tile.offGlobalCooldown==true
        local ok, duration = pcall(S.spellAPI.GetSpellCooldownDuration, tile.spellID, ignoreGCD)
        if ok and not S.isSecret(duration) and duration ~= nil then
            local rendered, err = pcall(tile.cooldown.SetCooldownFromDurationObject, tile.cooldown, duration)
            if rendered then
                cooldownColor(tile,true)
                tile.renderStatus = ignoreGCD and "native ability cooldown (off GCD)" or "duration object passed to native widget (includes GCD)"
                return
            end
            tile.renderStatus = "duration render failed: " .. S.describe(err)
        elseif not ok then
            tile.renderStatus = "duration query failed: " .. S.describe(duration)
        else
            tile.renderStatus = "duration unavailable"
        end
    else
        tile.renderStatus = "duration API missing"
    end
    -- Some builds offer only numeric timing. Pass it directly to the widget;
    -- do not inspect, compare, or do arithmetic with secret timing fields.
    if type(S.spellAPI.GetSpellCooldown) == "function" then
        local ok,data=true,cooldownSample
        if data==nil then ok,data=pcall(S.spellAPI.GetSpellCooldown,tile.spellID) end
        if ok and not S.isSecret(data) and type(data) == "table" then
            local rendered, err = pcall(applyTiming,tile,data)
            if rendered then
                cooldownColor(tile,true)
                tile.renderStatus = "numeric timing passed to native widget (includes GCD)"
                return
            end
            tile.renderStatus = tile.renderStatus .. "; numeric render failed: " .. S.describe(err)
        end
    end
    tile.cooldown:Clear()
    cooldownColor(tile,false)
end
function S.refreshCooldowns(skipObservation)
    for _, tile in ipairs(S.tiles) do S.renderCooldown(tile,skipObservation) end
end

