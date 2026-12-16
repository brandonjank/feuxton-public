-- Optional local stock aura geometry and native debuff name display. Blizzard owns
-- name text and visibility; addon Lua never reads either from the aura buttons.
local _, ns = ...
local S = ns.state
local diagnostics = {packedSize = 21, namePackedSize = 29, stockPackedSize = 34, namedStockPackedSize = 42}
ns.features.AuraDiagnostics = diagnostics
local lastSampleAt, namePanel, nameContainer, nameReferences, namesActive, namesFailed
local nameWidth, nameHeight, rowWidth, rowHeight, rowCount = 360, 96, 166, 14, 6
local nameLeft, referenceLeft, nameTop = 6, 186, 8

local function finite(value, isSecret)
    return not isSecret(value) and type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function rectangle(frame, isSecret, allowHidden)
    if isSecret(frame) or frame == nil then return nil, "frame missing or restricted" end
    local forbidden = frame:IsForbidden()
    if isSecret(forbidden) or forbidden ~= false then return nil, "frame restricted" end
    if not allowHidden then
        local visible = frame:IsVisible()
        if isSecret(visible) or visible ~= true then return nil, "frame hidden or restricted" end
    end

    local x, y, width, height = frame:GetRect()
    local scale = frame:GetEffectiveScale()
    if not finite(x, isSecret) or not finite(y, isSecret) or
        not finite(width, isSecret) or width <= 0 or not finite(height, isSecret) or height <= 0 or
        not finite(scale, isSecret) or scale <= 0 then
        return nil, "invalid or restricted rectangle"
    end

    local left, bottom, right, top = x * scale, y * scale, (x + width) * scale, (y + height) * scale
    if not finite(left, isSecret) or not finite(bottom, isSecret) or
        not finite(right, isSecret) or not finite(top, isSecret) or left >= right or bottom >= top then
        return nil, "invalid scaled rectangle"
    end
    return {left = left, bottom = bottom, right = right, top = top, scale = scale}
end

local function normalized(client, box, padding, isSecret, edgeTolerance)
    edgeTolerance = edgeTolerance or 0
    if box.right <= client.left or box.top <= client.bottom or box.left >= client.right or box.bottom >= client.top or
        box.left < client.left - edgeTolerance or box.bottom < client.bottom - edgeTolerance or
        box.right > client.right + edgeTolerance or box.top > client.top + edgeTolerance then
        return nil, "aura layout is offscreen"
    end
    local width, height = client.right - client.left, client.top - client.bottom
    if not finite(padding, isSecret) or not finite(width, isSecret) or not finite(height, isSecret) then
        return nil, "invalid layout scale"
    end
    return {
        left = (math.max(client.left, box.left - padding) - client.left) / width,
        top = (client.top - math.min(client.top, box.top + padding)) / height,
        right = (math.min(client.right, box.right + padding) - client.left) / width,
        bottom = (client.top - math.max(client.bottom, box.bottom - padding)) / height,
    }
end

local function readFrame(auraFrame, client, isSecret, name, edgeTolerance)
    local box, frameIssue = rectangle(auraFrame, isSecret)
    if not box then return nil, name .. ": " .. frameIssue end

    -- Blizzard sizes the outer frame for the icon grid and duration labels.
    -- The inner AuraContainer can be just a 1x1 anchor. Use the union so layout
    -- coverage never depends on the anchor's dimensions or an individual aura.
    local container = auraFrame.AuraContainer
    if isSecret(container) then return nil, "AuraContainer restricted" end
    local artScale = box.scale
    if container ~= nil then
        local inner, innerIssue = rectangle(container, isSecret)
        if not inner then return nil, "AuraContainer: " .. innerIssue end
        local iconScale = container.iconScale
        if isSecret(iconScale) then return nil, "icon scale restricted" end
        if iconScale ~= nil and (not finite(iconScale, isSecret) or iconScale <= 0) then
            return nil, "invalid icon scale"
        end
        artScale = inner.scale * (iconScale or 1)
        box.left, box.bottom = math.min(box.left, inner.left), math.min(box.bottom, inner.bottom)
        box.right, box.top = math.max(box.right, inner.right), math.max(box.top, inner.top)
    end
    -- Stock border art is 40x40 over a 30x30 icon. Pad five scaled units on
    -- every side for any growth direction, clipping only this extra margin.
    local bounds, issue = normalized(client, box, 5 * artScale, isSecret, edgeTolerance)
    if not bounds then return nil, issue end
    local iconWidth = math.floor(65535 * 30 * artScale / (client.right - client.left) + .5)
    return bounds, nil, iconWidth >= 1 and iconWidth <= 65535 and iconWidth or nil
end

local function readGeometrySafely(method, ...)
    local ok, result, issue, iconWidth = pcall(method, ...)
    if not ok then return nil, "frame geometry API failed" end
    return result, issue, iconWidth
end

-- Returns fractions in a full-client top-left capture, or nil with a reason.
-- A visible layout may be empty, covered or modified by another addon.
function diagnostics.readGeometry(debuffFrame, uiParent, isSecret)
    if type(isSecret) ~= "function" then return nil, "secrecy API unavailable" end
    local client, issue = readGeometrySafely(rectangle, uiParent, isSecret)
    if not client then return nil, "UIParent: " .. issue end
    local edges, frameIssue, iconWidth = readGeometrySafely(readFrame, debuffFrame, client, isSecret, "DebuffFrame")
    return edges, frameIssue, client, iconWidth
end

function diagnostics.enabled()
    if S.isSecret(FeuxtonDB) or type(FeuxtonDB) ~= "table" then return false end
    local value = FeuxtonDB.stockAuraDiagnostics
    return not S.isSecret(value) and value == true
end

local function nameFont(label)
    assert(label:SetFont("Fonts\\ARIALN.TTF", 12, "MONOCHROME") ~= false, "Debuff name font unavailable")
    label:SetJustifyH("LEFT");label:SetJustifyV("MIDDLE");label:SetTextColor(1,1,1,1)
    label:SetShadowOffset(0,0);label:SetShadowColor(0,0,0,0)
    label:SetWordWrap(false);label:SetNonSpaceWrap(false)
end

local function hideNames()
    if namesActive then
        namesActive=false
        pcall(nameContainer.SetEnabled,nameContainer,false)
    end
    if namePanel then pcall(namePanel.Hide, namePanel) end
    if nameReferences then pcall(nameReferences.Hide, nameReferences) end
end

local function createNamePanel()
    if namePanel or namesFailed or not S.hud or S.readableCall(InCombatLockdown) ~= false then return end
    local ok = pcall(function()
        local profile=S.currentBridgeProfile
        local compact=profile and profile.narrowPaladin
        local function compactPoint(widget,x,y)
            if ns.paladinTopGeometry then ns.paladinTopGeometry.point(widget,S.hud,x,y)
            else widget:SetPoint("TOPLEFT",S.hud,"TOPLEFT",x,-y) end
        end
        local width,height=compact and 500 or nameWidth,compact and rowHeight or nameHeight
        local cellWidth=compact and 82 or rowWidth
        local cellsAcross=compact and rowCount or 1
        namePanel = CreateFrame("Frame",nil,S.hud)
        if compact then compactPoint(namePanel,0,profile.nativeNameTop or profile.height-rowHeight)
        else namePanel:SetPoint("TOPLEFT",S.hud,"BOTTOMLEFT",0,-4) end
        namePanel:SetSize(width,height)
        namePanel:EnableMouse(false)
        -- On the packed HUD the next pixel row starts the vitals packet.
        -- Descenders in the native debuff names must stay inside this panel.
        local packed=compact and profile.packedVitals
        if packed and namePanel.SetClipsChildren then namePanel:SetClipsChildren(true) end
        local textOffset=packed and 1 or 0
        local black = namePanel:CreateTexture(nil,"BACKGROUND")
        black:SetAllPoints(namePanel);black:SetColorTexture(0,0,0,1)
        local countMarker = namePanel:CreateTexture(nil,"ARTWORK")
        countMarker:SetPoint("TOPLEFT",namePanel,"TOPLEFT",compact and 496 or 175,compact and 0 or -46)
        countMarker:SetSize(4,4);countMarker:SetColorTexture(0,1,0,1)

        local native = CreateFrame("AuraContainer",nil,namePanel,"CustomAuraContainerTemplate")
        nameContainer=native
        native:SetEnabled(false)
        native:SetPoint("TOPLEFT",namePanel,"TOPLEFT",compact and 0 or nameLeft,compact and 0 or -nameTop)
        local layout={elementWidth=cellWidth,elementHeight=rowHeight,elementSpacing=0,lineSpacing=0}
        native:SetSize(cellWidth*cellsAcross,rowHeight*rowCount/cellsAcross)
        native:AddAuraGroup("playerDebuffNames","HARMFUL",{
            maxFrameCount=rowCount,candidateFilters={},layout=layout,
            initializeFrame=function(button)
                local initialized=pcall(function()
                    button:SetSize(cellWidth,rowHeight);button:EnableMouse(false)
                    local label=button:CreateFontString(nil,"OVERLAY")
                    label:SetPoint("TOPLEFT",button,"TOPLEFT",compact and 2 or 0,textOffset)
                    label:SetSize(compact and 70 or 140,rowHeight);nameFont(label)
                    button:SetSpellName(label)
                    local count=button:CreateFontString(nil,"OVERLAY")
                    count:SetPoint("TOPLEFT",button,"TOPLEFT",compact and 73 or 150-nameLeft,textOffset)
                    count:SetSize(compact and 9 or 20,rowHeight);nameFont(count)
                    pcall(function()button:SetApplicationCount(count,{formatter=ns.rendering.numberFormatter("%.0f")})end)
                end)
                if not initialized then namesFailed=true;pcall(namePanel.Hide,namePanel) end
            end,
        })
        native:SetAuraGroupLayout("playerDebuffNames",layout)
        native:SetFlowLayoutAnchorPoint("TOPLEFT")
        native:SetFlowLayoutGrowthDirection(AnchorUtil.FlowDirection.Right,AnchorUtil.FlowDirection.Down)
        native:SetFlowLayoutMaximumLineSize(cellWidth*cellsAcross)
        native:SetUnit("player")

        local referenceParent=namePanel
        local referenceTop=compact and (profile.nativeReferenceTop or profile.nativeVitalsTop+95)
        if compact then
            -- The last health row uses only the first three of six columns.
            -- Split references between that free space and the header.
            nameReferences=CreateFrame("Frame",nil,S.hud)
            nameReferences:SetAllPoints(S.hud);nameReferences:SetFrameLevel(S.hud:GetFrameLevel()+3)
            nameReferences:EnableMouse(false);referenceParent=nameReferences
            local backdrop=nameReferences:CreateTexture(nil,"BACKGROUND")
            compactPoint(backdrop,230,referenceTop);backdrop:SetSize(250,rowHeight)
            backdrop:SetColorTexture(0,0,0,1)
        end
        local referenceX,referenceWidths={230,262,330,396},{30,66,64,84}
        for row, name in ipairs({"Net","Hooked Net","Hamstring","Sunder Armor"}) do
            local label=referenceParent:CreateFontString(nil,"OVERLAY")
            if compact then compactPoint(label,referenceX[row],referenceTop)
            else label:SetPoint("TOPLEFT",referenceParent,"TOPLEFT",referenceLeft,-nameTop-(row-1)*rowHeight) end
            label:SetSize(compact and referenceWidths[row] or 80,rowHeight);nameFont(label);label:SetText(name)
        end
        for digit=1,9 do
            local label=referenceParent:CreateFontString(nil,"OVERLAY")
            if compact then compactPoint(label,386+(digit-1)*10,0)
            else label:SetPoint("TOPLEFT",referenceParent,"TOPLEFT",270+(digit-1)%3*24,-nameTop-(3+math.floor((digit-1)/3))*rowHeight) end
            label:SetSize(compact and 9 or 20,rowHeight);nameFont(label);label:SetText(tostring(digit))
        end
    end)
    namesFailed=namesFailed or not ok
    hideNames()
end

local function overlaps(a, b)
    return b and a.left<b.right and a.right>b.left and a.top<b.bottom and a.bottom>b.top
end

local function renderNameBounds(client, debuffs, buffs)
    local locale=S.readableCall(GetLocale)
    if locale~="enUS" and locale~="enGB" then return nil end
    createNamePanel()
    if namesFailed or not namePanel then hideNames();return nil end
    -- Only query the ordinary outer frame, never native aura button visibility.
    if S.readableCall(S.hud.IsVisible,S.hud)~=true then hideNames();return nil end
    local box = rectangle(namePanel, S.isSecret, true)
    local bounds = box and normalized(client, box, 0, S.isSecret)
    if not bounds or overlaps(bounds, debuffs) or overlaps(bounds, buffs) then hideNames();return nil end
    if not namesActive then
        namesActive=true
        nameContainer:SetEnabled(true)
        if namesFailed then hideNames();return nil end
    end
    namePanel:Show()
    if nameReferences then nameReferences:Show() end
    return bounds
end

local function boundsBytes(edges)
    if not edges then return string.rep("\0", 8) end
    local scale = 65535
    return S.bytes(math.floor(edges.left * scale), 2) .. S.bytes(math.floor(edges.top * scale), 2)
        .. S.bytes(math.ceil(edges.right * scale), 2) .. S.bytes(math.ceil(edges.bottom * scale), 2)
end

function diagnostics.packet(now, tick, includeNameBounds, available)
    if not diagnostics.enabled() or not finite(now, S.isSecret) then return nil end
    if lastSampleAt and now >= lastSampleAt and now < lastSampleAt + .2 then return nil end
    lastSampleAt = now
    local client = readGeometrySafely(rectangle, UIParent, S.isSecret)
    if not client then hideNames();return nil end
    local debuffs, _, debuffIcon = readGeometrySafely(readFrame, DebuffFrame, client, S.isSecret, "DebuffFrame")
    local extendStock = available and available>=diagnostics.stockPackedSize and (not debuffs or debuffIcon)
    local buffs, buffIcon
    if extendStock then
        -- The 1x1 stock anchor can end a few floating-point units beyond the
        -- screen edge. Accept rounding only; normalize still clips the crop.
        local edges, _, icon = readGeometrySafely(readFrame, BuffFrame, client, S.isSecret, "BuffFrame", .01)
        if edges and icon then buffs, buffIcon = edges, icon end
    end
    if not debuffs and not buffs then hideNames();return nil end

    local packet = ns.wire.schemas.auraDiagnostics .. S.bytes(S.setupSession, 4) .. S.bytes(tick, 4) .. boundsBytes(debuffs)
    local names
    if includeNameBounds and (debuffs or available>=diagnostics.namedStockPackedSize) then
        local ok, bounds = pcall(renderNameBounds, client, debuffs, buffs)
        if ok and bounds then names=bounds;packet=packet..boundsBytes(names)
        elseif not ok then hideNames() end
    elseif not debuffs then hideNames() end
    if extendStock and (not names or available>=diagnostics.namedStockPackedSize) then
        packet = packet .. string.char(0x42) .. boundsBytes(buffs) .. S.bytes(debuffIcon or 0, 2) .. S.bytes(buffIcon or 0, 2)
    end
    return packet .. S.bytes(S.adler32(packet), 4)
end

if type(SlashCmdList) == "table" then
    SLASH_FEUXTONAURADIAG1 = "/feuxtonauradiag"
    SlashCmdList.FEUXTONAURADIAG = function(message)
        local choice = type(message) == "string" and message:match("^%s*(%a+)%s*$")
        choice = choice and choice:lower()
        if choice ~= "on" and choice ~= "off" then
            print("Feuxton: use /feuxtonauradiag on or off.")
            return
        end
        if S.isSecret(FeuxtonDB) then return end
        if type(FeuxtonDB) ~= "table" then FeuxtonDB = {} end
        local enabled = choice == "on"
        if enabled ~= diagnostics.enabled() then lastSampleAt = nil end
        FeuxtonDB.stockAuraDiagnostics = enabled or nil
        if enabled then
            print("Feuxton: stock debuff geometry diagnostics on until /feuxtonauradiag off.")
        else
            hideNames()
            print("Feuxton: stock debuff geometry diagnostics off.")
        end
    end
end
