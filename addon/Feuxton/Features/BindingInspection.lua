-- Read-only binding inventory. Its pages never authorize input.
local _,ns=...
local S=ns.state
local I={}
ns.features.BindingInspection=I

local selectorNames={"Select self","Select party member 1","Select party member 2","Select party member 3",
    "Select party member 4","Select focus","Select mouseover","Restore previous target","Clear target"}
local auxiliaryNames={
    ["guild.action"]="Guild action",["guild.configuration"]="Guild setup",
    ["addonperf.start"]="Start addon profiler",["addonperf.stop"]="Stop addon profiler",
    ["fishing.controls"]="Fishing controls",
    ["tracking.minerals"]="Find Minerals",
}
local selected,standby,reserved,unavailable=1,2,3,4

local function inventory(M)
    local rows,size={},0
    local function add(id,slot,key,origin,state,label)
        id=id or 0;slot=slot or 0
        if type(label)~="string" or label=="" or #label>80 or label:find("%c") then
            if id==0 then return end
            label="Spell #"..id
        end
        local code=key and S.compactBindingCode(key) or 0
        if code==0 then state=unavailable end
        local row=S.bytes(id,4)..S.bytes(slot,2)..S.bytes(code,2)..S.bytes(origin,1)..S.bytes(state,1)..S.bytes(#label,1)..label
        if size+#row>12288 then return end
        size=size+#row;rows[#rows+1]=row
    end
    local class=M.deliveryClass
    for _,candidate in ipairs(M.deliveryCandidates or {}) do
        local name=candidate.managedName or candidate.name
        local family=class..":"..name
        local active=M.delivery(class,name)
        local fallback=M.entries[family]
        local player=M.deliveries[family]
        if active then
            local state=active.itemID==0 and reserved or selected
            add(active.id,active.slot,active.key,active.playerOwned and 1 or 2,state,name)
        elseif not (fallback and fallback.key) then
            add(candidate.id,0,nil,2,unavailable,name)
        end
        if fallback and fallback~=active and fallback.key then
            add(fallback.id,fallback.slot,fallback.key,2,M.current(fallback) and standby or reserved,name)
        end
        if player and player.playerOwned and player~=active and M.deliveryCurrent(player) then
            add(player.id,player.slot,player.key,1,standby,name)
        end
    end

    local recipients=ns.features.RecipientTargeting
    if recipients then
        for index,name in ipairs(selectorNames) do
            local entry=recipients.entries[index]
            if entry then
                local key=recipients.current(entry) and entry.key or nil
                add(0,0,key,entry.existing and 1 or 2,selected,name)
            end
        end
    end

    local rest=ns.features.Consumables and ns.features.Consumables.rest
    if rest then
        local function addRest(entry,name)
            if not entry or not entry.key then return end
            local key=entry.key
            local current=not ns.keyPolicy.managedReason(key) and S.readableCall(GetBindingAction,key,false)==""
                and S.readableCall(GetBindingAction,key,true)==entry.action
            local empty=entry.locations and #entry.locations==0
            add(0,0,key,2,current and not empty and selected or reserved,name)
        end
        addRest(rest.stand,"Stand")
        for _,item in ipairs(rest.items or {}) do addRest(item,item.name or "Recovery item #"..item.itemID) end
    end

    local families={}
    for family in pairs(M.auxiliary or {}) do families[#families+1]=family end
    table.sort(families)
    for _,family in ipairs(families) do
        local entry=M.auxiliary[family]
        local item=family:match("^fishing%.lure%.(%d+)$")
        local name=auxiliaryNames[family] or item and "Fishing lure #"..item
        if name then
            local current=M.auxiliaryCurrent(family,entry.buttonName,entry.key)
            add(0,0,entry.key,2,current and selected or reserved,name)
        end
    end
    return table.concat(rows)
end

function I.packet(now,tick,budget)
    local M=S.managedSpells
    if I.session~=S.setupSession or I.class~=M.deliveryClass then
        I.session,I.class=S.setupSession,M.deliveryClass
        I.lastTick,I.nextAt,I.blob=nil,nil,nil
    end
    if I.lastTick==tick then return I.lastPacket end
    I.lastTick=tick;I.lastPacket=nil
    if not S.bindingsValid or type(M.deliveryClass)~="string" or type(now)~="number" or budget<26 then return end
    if I.nextAt and now<I.nextAt then return end

    -- Complete one immutable revision before observing changes again. This
    -- keeps temporary target and inventory churn from starving the display.
    if not I.blob or not I.offset or I.offset>=#I.blob then
        local blob=inventory(M)
        if blob~=I.blob then
            I.blob=blob;I.checksum=S.adler32(blob);I.revision=(I.revision or 0)%4294967295+1
        end
        I.offset=0
    end
    local offset=I.offset
    -- HBI1 has 28 framing bytes. The dense source drops the 8-byte
    -- schema/session prefix and adds its own 5-byte source header.
    local length=math.min(256,budget-25,#I.blob-offset)
    if length<=0 then I.nextAt=now+1;return end
    local packet=ns.wire.schemas.bindingInspection..S.bytes(S.setupSession,4)..S.bytes(tick,4)..S.bytes(I.revision,4)
        ..S.bytes(#I.blob,2)..S.bytes(offset,2)..S.bytes(I.checksum,4)..I.blob:sub(offset+1,offset+length)
    I.lastPacket=packet..S.bytes(S.adler32(packet),4)
    I.offset=offset+length
    I.nextAt=now+(I.offset==#I.blob and 1 or .18)
    return I.lastPacket
end
