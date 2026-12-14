-- Offer a key only. The foreground app decides whether to request tracking.
local _,ns=...
local S=ns.state
local M={}
ns.features.MineralTracking=M
local family,buttonName="tracking.minerals","FeuxtonFindMinerals"
local button,key,pending
local nextScan,retryAfter=0,0
local keys={}
local banks=ns.wire.managedKeys
-- High function keys can register in WoW without delivering a click. Use
-- the far end of the punctuation bank so class actions get first choice.
for i=#banks.spellOverflow,1,-1 do keys[#keys+1]=banks.spellOverflow[i] end
for _,k in ipairs(banks.auxiliary) do
    if not k:find("NUMPAD",1,true) then keys[#keys+1]=k end
end
-- Guild controls can occupy both non-keypad auxiliary keys. Share unused
-- function keys from the far end, leaving the profiler's first two alone.
for i=#banks.profiler,3,-1 do keys[#keys+1]=banks.profiler[i] end
local pools={keys}

local function fields(info)
    return info.name,info.type,info.active,info.spellID
end
local function findMinerals()
    local api=C_Minimap
    if type(api)~="table" or type(api.GetTrackingInfo)~="function" or type(api.SetTracking)~="function" then return end
    local count=S.readableCall(api.GetNumTrackingTypes)
    if type(count)~="number" or count<1 or count>64 or count~=math.floor(count) then return end
    local found
    for i=1,count do
        local info=S.readableCall(api.GetTrackingInfo,i)
        if type(info)~="table" then return end
        -- The spell ID is optional. A failed read or secret ID must never
        -- fall through to the legacy name-only comparison.
        local ok,name,kind,active,id=pcall(fields,info)
        if not ok or S.isSecret(name) or S.isSecret(kind) or S.isSecret(active) or S.isSecret(id)
            or type(name)~="string" or name=="" or type(kind)~="string" or kind=="" or type(active)~="boolean"
            or id~=nil and (type(id)~="number" or id<0 or id>2147483647 or id~=math.floor(id)) then return end
        if kind=="spell" and (id==2580 or id==8388 or not id and name=="Find Minerals") then
            if found or active then return end
            found={index=i,id=id,name=name}
        elseif active and (kind=="spell" or name=="Find Herbs" or id==2383)
            and not (id==2481 or not id and name=="Find Treasure") then
            return -- Never replace herbs, Hunter tracking or another active tracking spell.
        end
    end
    return found
end
local function observedNil(fn,...)
    local ok,value=pcall(fn,...)
    return ok and not S.isSecret(value) and value==nil
end
local function available()
    -- Reuse public readings during packet assembly. A later button event
    -- runs outside that synchronous update and reads the player again.
    local c,group=ns.features.Consumables,ns.features.GroupContext
    return S.readableCall(InCombatLockdown)==false and group.player("combat").value==false
        and S.readableCall(UnitIsDeadOrGhost,"player")==false and group.player("taxi").value==false
        and group.player("mounted").value==false
        and observedNil(GetCurrentKeyBoardFocus) and observedNil(UnitCastingInfo,"player") and observedNil(UnitChannelInfo,"player")
        and c and not c.restPauseRequested and c.lootState()==false
end
local function click()
    local request=pending
    pending=nil
    local now=S.readableCall(GetTime)
    if not request or type(now)~="number" or now<request.at or now-request.at>1 or now<retryAfter
        or not S.managedSpells.auxiliaryCurrent(family,buttonName,key) or not available() then return end
    local fresh=findMinerals()
    if not fresh or fresh.index~=request.index or fresh.name~=request.name or fresh.id~=request.id then return end
    local eating,drinking=ns.features.Consumables.recovery()
    if eating~=false or drinking~=false then return end
    -- Set explicitly (never toggle). A failed or unacknowledged call must
    -- not result in repeated inputs while the tracking menu catches up.
    retryAfter=now+30
    pcall(C_Minimap.SetTracking,fresh.index,true)
end
function M.offer()
    if type(C_Minimap)~="table" then pending=nil;return end
    local now=S.readableCall(GetTime)
    if type(now)~="number" or now<retryAfter then pending=nil;return end
    if now>=nextScan then
        nextScan=now+1
        pending=nil
        if not available() then return end
        local candidate=findMinerals()
        if not candidate then return end
        if not button then
            button=CreateFrame("Button",buttonName,UIParent)
            button:SetSize(1,1);button:SetPoint("TOPLEFT",UIParent,"TOPLEFT",-10000,10000);button:SetAlpha(0)
            button:RegisterForClicks("AnyDown")
            button:SetScript("OnClick",click)
        end
        key=S.managedSpells.claimAuxiliaryBinding(family,buttonName,pools)
        if not key then return end
        pending=candidate
    elseif pending and (not S.managedSpells.auxiliaryCurrent(family,buttonName,key) or not available()) then
        pending=nil
    end
    if not pending then return end
    local code=S.compactBindingCode(key)
    if code>0 and code<=65535 then pending.at=now;return code end
    pending=nil
end
