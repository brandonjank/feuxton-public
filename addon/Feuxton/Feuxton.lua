-- Shared addon namespace. Keep this file first in the TOC.
local addonName, ns = ...
ns.addonName = addonName
ns.version = "1.221.24"
ns.state = {bridgeLabels={}}

-- The active class owns its counter and any state it must clear when the
-- pointer moves. Keep the existing wire conventions for counters that
-- reserve zero (no observation) and counters that use the full uint range.
ns.mouseover = {}
function ns.mouseover.watch(parent,listener)
    local frame=CreateFrame("Frame",nil,parent)
    frame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
    frame:SetScript("OnEvent",listener)
    return frame
end
function ns.mouseover.advance(previous,allowZero)
    if allowZero then return (previous+1)%4294967296 end
    return previous%4294967295+1
end

-- Rend and Balance use the same off-target NPC proof. A restricted GUID
-- permits only a generation-scoped reading. Missing or malformed values
-- never identify an enemy. The caller rechecks the token after sampling.
function ns.mouseover.creature()
    local ok,guid=pcall(UnitGUID,"mouseover")
    if not ok then return end
    if ns.state.isSecret(guid) then return "" end
    if type(guid)=="string" and #guid<=64 and guid:match("^Creature%-%w[%w%-]*$") then return guid end
end
function ns.mouseover.engagedCreature()
    local read=ns.state.readableCall
    local guid=ns.mouseover.creature()
    if not guid or read(UnitIsUnit,"mouseover","target")~=false or read(UnitAffectingCombat,"mouseover")~=true
        or read(UnitCanAttack,"player","mouseover")~=true or read(UnitIsDeadOrGhost,"mouseover")~=false
        or read(UnitIsVisible,"mouseover")~=true or read(UnitPlayerControlled,"mouseover")~=false
        or ns.features.TankAggro.isSelectedTotem("mouseover") then return end
    return guid
end
function ns.mouseover.stillPresent(guid)
    return guid~=nil and ns.mouseover.creature()==guid and ns.state.readableCall(UnitExists,"mouseover")==true
end

-- The shared spell atlas has room for three 24px rows before the gauges.
-- Each class owns its marker and the unused space after its last spell.
function ns.spellPanelLayout(key,marker,requiredSignals)
    return {key=key,marker=marker,requiredSignals=requiredSignals,narrowSpellPanel=true,
        width=500,gridPitch=1,gauges=98,units=98,unitHeight=20,activity=14,
        headerActivity=true,resources=98,setup=112,grid=112,roster=112,
        rosterX=280,rosterPitch=108,nativeVitalsTop=150,nativeVitalsHeight=110,
        nativeSignalsTop=260,coreStamp=108,targetStamp=122}
end
function ns.state.bridgeLabel(label) ns.state.bridgeLabels[#ns.state.bridgeLabels+1]=label end
function ns.state.spellRankMatches(spec,id)
    if not spec or not spec.rankIDs then return true end
    for _,rank in ipairs(spec.rankIDs) do if rank==id then return true end end
    return false
end
ns.classes = {}
ns.features = {}

-- Shared delivery policy. WoW cannot enumerate other applications' global
-- hotkeys, so an empty GetBindingAction is not enough to call a key unused.
local K={defaults={
    ["ALT-CTRL-SHIFT-C"]="Reported desktop notification shortcut conflict",
    ["ALT-F1"]="Graphics screenshot shortcut",["ALT-F2"]="Graphics photo shortcut",
    ["ALT-F8"]="Password display shortcut",["ALT-F9"]="Graphics recording shortcut",["ALT-F10"]="Graphics replay shortcut",
    ["ALT-F12"]="Graphics overlay shortcut",["CTRL-F12"]="Graphics / print shortcut",
    ["ALT-R"]="Graphics overlay shortcut",["ALT-Z"]="Graphics overlay shortcut",
    ["CTRL-SHIFT-C"]="Camera / reported notification shortcut",
    ["CTRL-SHIFT-D"]="Discord deafen shortcut",["CTRL-SHIFT-M"]="Microphone / Discord mute shortcut",
    ["CTRL-SHIFT-E"]="Graphics screenshot shortcut",["CTRL-SHIFT-G"]="Graphics streaming shortcut",
    ["CTRL-SHIFT-O"]="Graphics metrics shortcut",["CTRL-SHIFT-R"]="Graphics recording shortcut",["CTRL-SHIFT-S"]="Graphics replay shortcut",
    ["ALT-CTRL-G"]="Google Drive search",
    ["ALT-F4"]="Close application",["CTRL-SHIFT-F4"]="Close document variant",
    ["ALT-SHIFT-F4"]="Close application variant",
    ["ALT-CTRL-F12"]="Graphics control shortcut",
    ["CTRL-SHIFT-F12"]="Common print shortcut",
    ["ALT-SPACE"]="Window menu / application launcher",
    ["CTRL-SPACE"]="Input language / application shortcut",
    ["ALT-TAB"]="Switch application",["ALT-SHIFT-TAB"]="Switch application",
    ["ALT-CTRL-DELETE"]="Windows security",
    ["CTRL-SHIFT-ESCAPE"]="Task Manager",
}}
-- Reserve the whole Alt/function family: closing, window, graphics and OEM
-- handlers may ignore additional modifiers. Do not enumerate just one variant.
for i=1,24 do local key="ALT-F"..i;K.defaults[key]=K.defaults[key] or "Alt function shortcuts reserved for Windows / overlays" end
ns.keyPolicy=K
function K.canonical(key)
    if type(key)~="string" or #key>80 then return nil end
    key=key:upper():gsub("%s",""):gsub("%+","-")
    local mods={}
    while true do
        local mod=key:match("^(ALT)%-") or key:match("^(CTRL)%-") or key:match("^(SHIFT)%-") or key:match("^(WIN)%-")
        if not mod then break end
        if mods[mod] then return nil end
        mods[mod]=true;key=key:sub(#mod+2)
    end
    if key=="" or #key>16 then return nil end
    if key=="ESC" then key="ESCAPE" end
    return (mods.WIN and "WIN-" or "")..(mods.ALT and "ALT-" or "")..(mods.CTRL and "CTRL-" or "")..(mods.SHIFT and "SHIFT-" or "")..key
end
local shortcutModifiers={{"WIN-",8},{"ALT-",1},{"CTRL-",2},{"SHIFT-",4}}
function K.parts(key)
    key=K.canonical(key);if not key then return nil end
    local mask=0
    for _,mod in ipairs(shortcutModifiers) do
        if key:sub(1,#mod[1])==mod[1] then mask=mask+mod[2];key=key:sub(#mod[1]+1) end
    end
    return key,mask
end
local shortcutBits={1,2,4,8}
local function contains(mask,required)
    for _,bit in ipairs(shortcutBits) do if math.floor(required/bit)%2==1 and math.floor(mask/bit)%2~=1 then return false end end
    return true
end
local shortcutRules={}
for shortcut,reason in pairs(K.defaults) do
    local base,mask=K.parts(shortcut)
    local rules=shortcutRules[base]
    if not rules then rules={};shortcutRules[base]=rules end
    rules[#rules+1]={mask,reason}
end
local function builtinReason(base,mask)
    if not base then return "Invalid shortcut" end
    if mask>=8 then return "Windows shortcut" end
    -- Additional modifiers never make a known OS/global shortcut safe.
    local rules=shortcutRules[base]
    if rules then
        for _,rule in ipairs(rules) do
            if contains(mask,rule[1]) then return rule[2] end
        end
    end
    if base:match("^[A-Z]$") and (mask==3 or mask==5 or mask==6) then return "Two-modifier letter shortcuts reserved for other apps" end
end
function K.builtinReason(key) return builtinReason(K.parts(key)) end
local function bindingReason(base,mask)
    local reason=builtinReason(base,mask);if reason then return reason end
    if type(FeuxtonDB)=="table" and type(FeuxtonDB.keyBlacklist)=="table" then
        for shortcut,blocked in pairs(FeuxtonDB.keyBlacklist) do
            if blocked then
                local rule,required=K.parts(shortcut)
                if rule and base==rule and contains(mask,required) then return "User blacklist" end
            end
        end
    end
end
function K.reason(key) return bindingReason(K.parts(key)) end
function K.managedReason(key)
    local base,mask=K.parts(key)
    if mask and mask%2==1 then return "Feuxton-assigned shortcuts do not use Alt" end
    if base=="0" and mask==6 then return "Windows input language shortcut" end
    return bindingReason(base,mask)
end

local compactSpecialKeys={
    SPACE=32,NUMPADMULTIPLY=106,NUMPADPLUS=107,NUMPADMINUS=109,NUMPADDECIMAL=110,NUMPADDIVIDE=111,
    ["-"]=189,["="]=187,["["]=219,["]"]=221,[";"]=186,["'"]=222,[","]=188,["."]=190,["/"]=191,
}
function ns.state.compactBindingCode(key)
    if type(key)~="string" then return 0 end
    key=string.upper(key);local flags=0
    while true do
        local bit,prefix
        if key:sub(1,4)=="ALT-" then bit,prefix=1,4 elseif key:sub(1,5)=="CTRL-" then bit,prefix=2,5 elseif key:sub(1,6)=="SHIFT-" then bit,prefix=4,6 else break end
        if math.floor(flags/bit)%2==1 then return 0 end
        flags=flags+bit;key=key:sub(prefix+1)
    end
    local code=#key==1 and key:byte() or 0
    if not (code>=65 and code<=90 or code>=48 and code<=57) then
        local fn=tonumber(key:match("^F(%d+)$"))
        local pad=tonumber(key:match("^NUMPAD(%d)$"))
        code=pad and 96+pad or fn and fn>=1 and fn<=24 and 111+fn or compactSpecialKeys[key] or 0
    end
    return code>0 and flags*256+code or 0
end
