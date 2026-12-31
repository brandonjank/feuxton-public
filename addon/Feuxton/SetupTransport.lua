-- HHM1 setup collection, serialization and paged pixel transport.
local _, ns = ...
local S = ns.state

-- HHM1: paged setup metadata only. All exported values are whitelisted,
-- checked for secrets, and collected outside combat. No live combat timings,
-- unit aura contents or macro bodies are serialized.
S.metadataFrame=CreateFrame("Frame",nil,S.hud)
S.metadataFrame:SetPoint("TOPLEFT",S.unitHud,"BOTTOMLEFT",0,-4)
S.metadataFrame:SetSize(668,12)
function S.setupValue(fn,index,...)
    if type(fn)~="function" then return nil end
    local values={pcall(fn,...)}
    if values[1]~=true then return nil end
    local value=values[index+1]
    if S.isSecret(value) then return nil end
    return value
end
function S.setupNumber(value)
    if S.isSecret(value) or type(value)~="number" or value~=value then return nil end
    return value
end
function S.setupString(value)
    if S.isSecret(value) or type(value)~="string" then return nil end
    return value
end
function S.jsonValue(value)
    if S.isSecret(value) then return "null" end
    if value==nil then return "null" end
    if type(value)=="boolean" then return value and "true" or "false" end
    if type(value)=="number" then
        if value~=value or value==math.huge or value==-math.huge then return "null" end
        return tostring(value)
    end
    if type(value)~="string" then return "null" end
    return '"'..value:gsub('[%z\1-\31\\"]',function(c)
        if c=='"' then return '\\"' end
        if c=='\\' then return '\\\\' end
        return string.format("\\u%04x",string.byte(c))
    end)..'"'
end
function S.jsonObject(fields)
    local keys={}
    for key in pairs(fields) do keys[#keys+1]=key end
    table.sort(keys)
    local values={}
    for _,key in ipairs(keys) do values[#values+1]=S.jsonValue(key)..":"..S.jsonValue(fields[key]) end
    return "{"..table.concat(values,",").."}"
end
function S.adler32(data)
    local a,b=1,0
    local byte=string.byte
    -- A group of eight adds each byte to a once and to b for every remaining position.
    -- Keep the same modulus boundary and use the scalar loop for the tail.
    for first=1,#data,5552 do
        local last=math.min(first+5551,#data)
        local grouped=last-(last-first+1)%8
        for i=first,grouped,8 do
            local x1,x2,x3,x4,x5,x6,x7,x8=byte(data,i,i+7)
            b=b+8*a+8*x1+7*x2+6*x3+5*x4+4*x5+3*x6+2*x7+x8
            a=a+x1+x2+x3+x4+x5+x6+x7+x8
        end
        for i=grouped+1,last do a=a+byte(data,i);b=b+a end
        a=a%65521;b=b%65521
    end
    return b*65536+a
end
local char,floor=string.char,math.floor
function S.bytes(value,count)
    -- Packet fields use one to four bytes. Pack them without a temporary table.
    if count==1 then return char(value%256) end
    if count==2 then return char(value%256,floor(value/256)%256) end
    if count==3 then return char(value%256,floor(value/256)%256,floor(value/65536)%256) end
    if count==4 then return char(value%256,floor(value/256)%256,floor(value/65536)%256,floor(value/16777216)%256) end
    local result={}
    for i=1,count do result[i]=char(value%256); value=floor(value/256) end
    return table.concat(result)
end
S.setupSession=math.random(0,65535)*65536+math.random(0,65535)
-- Runtime identity belongs to this Lua load, not the files currently on disk.
-- Parse static metadata once. Publication uses only the existing batch counter;
-- inventory, targets, combat and the slower paged setup cannot hold it up.
local loadedAddonBytes
do
    local major,minor,patch
    if type(ns.version)=="string" and #ns.version<=17 then major,minor,patch=ns.version:match("^(%d+)%.(%d+)%.(%d+)$") end
    major,minor,patch=tonumber(major),tonumber(minor),tonumber(patch)
    local contract=ns.contractRevision
    local function uint16(v)return type(v)=="number" and v>=0 and v<=65535 and v==math.floor(v) end
    if uint16(major) and uint16(minor) and uint16(patch) and uint16(contract) and contract>0 then
        loadedAddonBytes=S.bytes(major,2)..S.bytes(minor,2)..S.bytes(patch,2)..S.bytes(contract,2)
    end
end
function S.loadedAddonPacket(tick)
    if not loadedAddonBytes or type(tick)~="number" or tick<0 or tick>4294967295 or tick~=math.floor(tick) then return nil end
    local packet=ns.wire.schemas.loadedAddon..S.bytes(S.setupSession,4)..S.bytes(tick,4)..loadedAddonBytes
    return packet..S.bytes(S.adler32(packet),4)
end
-- Completed guarded producer packets feed one current HHD3 envelope.
S.transportPackets={}
local wire,source=ns.wire,ns.wire.ids
local sourceSession=S.setupSession
local sourceSessionBytes=S.bytes(sourceSession,4)
-- Public completed-source framing only; body/schema/session validation stays below.
local function sourceChunk(id,age,body)
    local size=#body
    return char(id%256,age%256,floor(age/256)%256,size%256,floor(size/256)%256)..body
end
local function packedSource(id,packet,classID)
    local schema=wire.sourceSchema(classID,id)
    assert(schema and type(packet)=="string" and #packet>=12 and packet:sub(1,4)==schema and packet:sub(5,8)==sourceSessionBytes,"Invalid current source context")
    -- Schema and session are determined by this checksummed envelope. Keep
    -- the original source checksum so the decoder still validates producer
    -- integrity and native stamp witnesses; never manufacture one on receipt.
    return packet:sub(9)
end
local function trinketChunk(classID,tick,budget)
    local trinkets=ns.features.Trinkets
    if not trinkets or budget<25 or not wire.sourceSchema(classID,source.trinkets) then return end
    local ok,page=pcall(trinkets.packet,tick,budget)
    if not ok or not page then return end
    local packed,body=pcall(packedSource,source.trinkets,page,classID)
    if packed and #body+5<=budget then return sourceChunk(source.trinkets,0,body) end
end
local setupLead,setupChecksumPayload,setupChecksum
local setupFragmentPayload,setupFragmentTick,setupFragmentOffset,setupFragmentLength=nil,nil,0,0
local setupFragmentLeadOffset,setupFragmentLeadEnd,setupFragmentTurns=0,nil,0
-- One completed optional source belongs to one publication. Rebuilding that
-- exact publication cannot advance its recipient page or retry a nil result.
-- This never caches native/raw API values or changes their original clocks.
local buffPublication
local function unsignedAt(packet,offset,size)
    local value=0;for i=size-1,0,-1 do value=value*256+packet:byte(offset+i) end;return value
end
local function setupFragmentChunk(entry,tick,budget)
    -- A fragment is still one checksummed HHM1 source. It uses the reserved
    -- flag2/count0 encoding and a byte offset instead of a fixed page index.
    -- Core/party/native observations never yield their budget to this stream.
    local original=entry and entry.packet
    local payload=S.setupPayload
    if budget<27 or type(payload)~="string" or #payload==0 or #payload>65536 or not original or #original<29
        or original:sub(1,4)~=ns.wire.schemas.setup or original:byte(11)~=0 or unsignedAt(original,18,4)~=#payload then return nil end
    if payload~=setupFragmentPayload then
        setupFragmentPayload=payload;setupFragmentTick=nil;setupFragmentOffset=0;setupFragmentLength=0
        setupFragmentLeadOffset=0;setupFragmentLeadEnd=nil;setupFragmentTurns=0
    end
    if setupFragmentTick~=tick then
        if setupFragmentLeadEnd then setupFragmentLeadOffset=setupFragmentLeadOffset+setupFragmentLength
        elseif setupFragmentTick~=nil then setupFragmentOffset=(setupFragmentOffset+setupFragmentLength)%#payload end
        setupFragmentTick=tick
        setupFragmentTurns=setupFragmentTurns+1;setupFragmentLeadEnd=nil
        local lead=setupLead
        -- One repeat may use the normal setup lane. Keep all other fragments
        -- advancing the bulk cursor, including under continuous HUD pressure.
        if lead and lead.payload==payload and setupFragmentTurns%5==0 then
            if setupFragmentLeadOffset>=lead.last then setupFragmentLeadOffset=0 end
            if lead.anchor and setupFragmentLeadOffset>=lead.anchor and setupFragmentLeadOffset<lead.first then setupFragmentLeadOffset=lead.first end
            setupFragmentLeadEnd=lead.anchor and setupFragmentLeadOffset<lead.anchor and lead.anchor or lead.last
        end
    end
    local offset=setupFragmentLeadEnd and setupFragmentLeadOffset or setupFragmentOffset
    local length=math.min(328,budget-26,(setupFragmentLeadEnd or #payload)-offset)
    if length<1 then return nil end
    setupFragmentLength=length
    local packet=ns.wire.schemas.setup..original:sub(5,10)..S.bytes(2,1)..S.bytes(offset,2)..S.bytes(0,2)
        ..S.bytes(length,2)..original:sub(18,25)..payload:sub(offset+1,offset+length)
    packet=packet..S.bytes(S.adler32(packet),4)
    local body=packedSource(source.setup,packet,0)
    return sourceChunk(source.setup,0,body)
end
function S.denseStatePacket(now,tick)
    if sourceSession~=S.setupSession then sourceSession=S.setupSession;sourceSessionBytes=S.bytes(sourceSession,4) end
    local core=S.transportPackets[source.core];local classID=core and string.byte(core.packet,11) or 0
    local ids={source.core}
    local preview=wire.previewByClass[classID]
    if preview then ids[#ids+1]=preview end
    for id=source.rosterFirst,source.rosterLast do ids[#ids+1]=id end
    if wire.sourceSchema(classID,source.courtesyBlessings) then ids[#ids+1]=source.courtesyBlessings end
    ids[#ids+1]=source.setup
    if wire.sourceSchema(classID,source.recipientTargeting) then ids[#ids+1]=source.recipientTargeting end
    if wire.sourceSchema(classID,source.enemyCast) then ids[#ids+1]=source.enemyCast end
    if ns.features.Consumables then
        local ok,packet=pcall(ns.features.Consumables.packet,tick)
        S.transportPackets[source.consumables]=ok and {packet=packet,at=now} or nil
        ids[#ids+1]=source.consumables
    end
    local equipmentBase
    if ns.features.Equipment then
        local ok,packet,base=pcall(ns.features.Equipment.packet,tick,now)
        S.transportPackets[source.equipment]=ok and packet and {packet=packet,at=now} or nil
        equipmentBase=ok and base or nil
        ids[#ids+1]=source.equipment
    else S.transportPackets[source.equipment]=nil end
    local controlEffects=ns.features.ControlEffects
    local supportPacketReady,groupedHover
    if controlEffects then
        local ok,packet,hover=pcall(controlEffects.packet,tick)
        supportPacketReady=ok and packet~=nil
        S.transportPackets[source.sharedSupport]=supportPacketReady and {packet=packet,at=now} or nil
        groupedHover=supportPacketReady and hover or nil
        ids[#ids+1]=source.sharedSupport
    end
    if ns.features.CastTracking and type(ns.features.CastTracking.activityPacket)=="function" then
        local ok,packet=pcall(ns.features.CastTracking.activityPacket)
        S.transportPackets[source.playerLifecycle]=ok and {packet=packet,at=now} or nil
        ids[#ids+1]=source.playerLifecycle
    end
    do
        local packet=S.loadedAddonPacket(tick)
        S.transportPackets[source.loadedAddon]=packet and {packet=packet,at=now} or nil
        ids[#ids+1]=source.loadedAddon
    end
    do
        local ok,packet=pcall(ns.features.CastTracking.feedbackPacket,tick,now)
        S.transportPackets[source.gameCastFeedback]=ok and {packet=packet,at=now} or nil
        ids[#ids+1]=source.gameCastFeedback
    end
    if ns.features.BuffCoverage and wire.sourceSchema(classID,source.buffCoverage) then
        if not buffPublication or buffPublication.session~=S.setupSession or buffPublication.classID~=classID or buffPublication.tick~=tick or buffPublication.now~=now then
            local ok,packet=pcall(ns.features.BuffCoverage.packet,now,tick)
            buffPublication={session=S.setupSession,classID=classID,tick=tick,now=now,entry=ok and packet and {packet=packet,at=now} or nil}
        end
        S.transportPackets[source.buffCoverage]=buffPublication.entry
        ids[#ids+1]=source.buffCoverage
    else buffPublication=nil;S.transportPackets[source.buffCoverage]=nil end
    if wire.sourceSchema(classID,source.interruptTargets) and ns.features.Interrupts and type(ns.features.Interrupts.extraPacket)=="function" then
        local ok,packet=pcall(ns.features.Interrupts.extraPacket,tick)
        S.transportPackets[source.interruptTargets]=ok and packet and {packet=packet,at=now} or nil
        ids[#ids+1]=source.interruptTargets
    else S.transportPackets[source.interruptTargets]=nil end
    local bandages=ns.features.Bandages
    if bandages and type(bandages.packet)=="function" then
        local ok,packet=pcall(bandages.packet,tick)
        S.transportPackets[source.bandages]=ok and packet and {packet=packet,at=now} or nil
        ids[#ids+1]=source.bandages
    else S.transportPackets[source.bandages]=nil end
    local potions=ns.features.Potions
    if potions and type(potions.packet)=="function" then
        local ok,packet=pcall(potions.packet,now,tick)
        S.transportPackets[source.potions]=ok and packet and {packet=packet,at=now} or nil
        ids[#ids+1]=source.potions
    else S.transportPackets[source.potions]=nil end
    local recruitment=ns.features.GuildRecruitment
    if recruitment and type(recruitment.packet)=="function" then
        local ok,packet=pcall(recruitment.packet,tick)
        S.transportPackets[source.guildRecruitment]=ok and packet and {packet=packet,at=now} or nil
        ids[#ids+1]=source.guildRecruitment
    else S.transportPackets[source.guildRecruitment]=nil end
    local chunks,count={},0;local setupChunk,courtesyChunk,buffChunk,interruptChunk,bandageChunk,potionChunk,guildChunk,equipmentChunk;local liveBytes=23;local selectedInterruptActive=false
    local coreIndex,coreAge,restIndex,restBaseChunk,restFullChunk,restOffers
    for _,id in ipairs(ids) do
        local entry=S.transportPackets[id];local age=entry and now and math.floor((now-entry.at)*1000)
        local maxAge=2*S.updateRateMs+100+(id==source.setup and math.max(250,2*S.updateRateMs) or 0)
        -- A session transition cannot relabel a cached old producer packet.
        -- Wait for that producer's new packet; missing remains unavailable.
        if age and age>=0 and age<=maxAge and entry.packet:sub(5,8)==sourceSessionBytes then
            local body=packedSource(id,entry.packet,classID)
            local chunk=sourceChunk(id,age,body)
            if id==source.setup then setupChunk=chunk
            elseif id==source.courtesyBlessings then courtesyChunk=chunk
            elseif id==source.buffCoverage then buffChunk=chunk
            elseif id==source.interruptTargets then interruptChunk=chunk
            elseif id==source.bandages then bandageChunk=chunk
            elseif id==source.potions then potionChunk=chunk
            elseif id==source.guildRecruitment then guildChunk=chunk
            elseif id==source.equipment then equipmentChunk=chunk
            else
                chunks[#chunks+1]=chunk;count=count+1;liveBytes=liveBytes+#chunk
                if id==source.core then coreIndex,coreAge=#chunks,age end
                if id==source.enemyCast and age<=S.updateRateMs+50 and entry.packet:byte(13)==S.auraGeneration then
                    local nameSize=entry.packet:byte(18)
                    selectedInterruptActive=nameSize~=nil and entry.packet:byte(19+nameSize)==2
                end
                if id==source.consumables and #entry.packet>35 then
                    -- Rest offers are optional. The same HHI7 producer can
                    -- retain its complete original recovery prefix alone.
                    local base=entry.packet:sub(1,31)
                    base=base..S.bytes(S.adler32(base),4)
                    local body=packedSource(source.consumables,base,classID)
                    restIndex=#chunks;restFullChunk=chunk
                    restBaseChunk=sourceChunk(source.consumables,age,body)
                    restOffers=entry.packet:byte(40)>0
                end
            end
        end
    end
    local extra=S.transportPackets[source.interruptTargets]
    local hoverCombat=ns.features.GroupContext.player("combat").value==true
    S.interruptPageUrgent=interruptChunk~=nil and (selectedInterruptActive or hoverCombat and extra and extra.packet:byte(36)==2) or false
    S.restPageDeferred=false
    if restIndex then
        local saved=#restFullChunk-#restBaseChunk
        local courtesyNeedsBase=courtesyChunk and liveBytes+#courtesyChunk>2304 and liveBytes-saved+#courtesyChunk<=2304
        -- Never displace mandatory recovery or core data for item offers.
        -- Empty catalogs cannot evict a courtesy packet that used to fit.
        -- Actual rest pages share pressure with courtesy on a three-batch
        -- cadence, coprime with the four-page rest/setup schedules.
        if liveBytes>2304 or courtesyNeedsBase and (not restOffers or tick%3==0) then
            chunks[restIndex]=restBaseChunk;liveBytes=liveBytes-saved;S.restPageDeferred=true
        end
    end
    -- Core, party and shared runtime data always retain their budget. Optional
    -- courtesy recipients take priority over paged setup, but also yield when
    -- maximum party identities would otherwise invalidate the whole frame.
    -- Buffs are optional and bounded. Courtesy keeps precedence, and one
    -- setup-fragment opportunity per four batches cannot be consumed by them.
    -- Idle observations retain courtesy precedence. An actually observed enemy
    -- cast may temporarily yield courtesy/buff pages to interrupt evidence.
    -- Both paths preserve core rows and the once-per-four setup opportunity.
    -- Optional equipment never invalidates existing core/recovery sources.
    -- Prefer its small current observation over paged optional offers while
    -- retaining the existing once-per-four minimal setup opportunity.
    local equipmentSetupBudget=setupChunk and tick%4==0 and 27 or 0
    if equipmentBase and equipmentChunk and liveBytes+#equipmentChunk+equipmentSetupBudget>2304 then
        local base=equipmentBase..S.bytes(S.adler32(equipmentBase),4)
        equipmentChunk=sourceChunk(source.equipment,0,packedSource(source.equipment,base,classID))
    end
    S.equipmentPageDeferred=equipmentChunk~=nil and liveBytes+#equipmentChunk+equipmentSetupBudget>2304
    if equipmentChunk and not S.equipmentPageDeferred then chunks[#chunks+1]=equipmentChunk;count=count+1;liveBytes=liveBytes+#equipmentChunk end
    local courtesyBudget=courtesyChunk and liveBytes+#courtesyChunk<=2304 and #courtesyChunk or 0
    local setupBudget=setupChunk and tick%4==0 and 27 or 0
    local equipped=S.transportPackets[source.equipment] and S.transportPackets[source.equipment].packet
    if ns.features.Fishing and equipped and equipped:byte(18)==2 and equipped:byte(19)==20
            and count<22 and liveBytes+courtesyBudget+setupBudget+45<=2304 then
        local ok,page=pcall(ns.features.Fishing.packet,tick)
        if ok and page then
            local body=packedSource(source.fishing,page,classID);local piece=sourceChunk(source.fishing,0,body)
            if liveBytes+courtesyBudget+setupBudget+#piece<=2304 then
                chunks[#chunks+1]=piece;count=count+1;liveBytes=liveBytes+#piece
            end
        end
    end
    local reserveCourtesy=S.interruptPageUrgent and 0 or courtesyBudget
    S.interruptPageDeferred=interruptChunk~=nil and liveBytes+reserveCourtesy+setupBudget+#interruptChunk>2304
    S.interruptPageDeferredReason=S.interruptPageDeferred and (S.interruptPageUrgent and "mandatory-and-setup-budget" or "courtesy-and-setup-budget") or nil
    if interruptChunk and not S.interruptPageDeferred then chunks[#chunks+1]=interruptChunk;count=count+1;liveBytes=liveBytes+#interruptChunk end
    courtesyBudget=courtesyChunk and liveBytes+#courtesyChunk<=2304 and #courtesyChunk or 0
    S.potionPageDeferred=potionChunk~=nil and liveBytes+courtesyBudget+setupBudget+#potionChunk>2304
    if potionChunk and not S.potionPageDeferred then chunks[#chunks+1]=potionChunk;count=count+1;liveBytes=liveBytes+#potionChunk end
    S.bandagePageDeferred=bandageChunk~=nil and liveBytes+courtesyBudget+setupBudget+#bandageChunk>2304
    if bandageChunk and not S.bandagePageDeferred then chunks[#chunks+1]=bandageChunk;count=count+1;liveBytes=liveBytes+#bandageChunk end
    -- This fresh target-scoped page can replace optional buff or social pages.
    -- Leave space for courtesy and the regular minimum setup opportunity.
    local tankSwap=ns.features.PaladinTankSwap
    local limit=24-(courtesyChunk and 1 or 0)-(setupChunk and 1 or 0)
    local optionalSlotLimit
    if tankSwap and wire.sourceSchema(classID,source.paladinTankSwap) then
        if count<limit and liveBytes+courtesyBudget+setupBudget+tankSwap.packedSize<=2304 then
            local ok,packet=pcall(tankSwap.packet,now,tick)
            if ok and packet then
                local chunk=sourceChunk(source.paladinTankSwap,0,packedSource(source.paladinTankSwap,packet,classID))
                chunks[#chunks+1]=chunk;count=count+1;liveBytes=liveBytes+#chunk
                optionalSlotLimit=limit
            end
        end
    end
    local aggro=ns.features.TankAggro
    local aggroChunk
    -- A confirmed pickup takes priority over optional social/buff pages. The
    -- source keeps its original sample and age across desktop capture ticks.
    if aggro and count<limit and liveBytes+courtesyBudget+setupBudget+aggro.packedSize<=2304 then
        local packet,age,positive=aggro.packet(now,tick)
        if packet then
            aggroChunk=sourceChunk(source.tankAggro,age,packedSource(source.tankAggro,packet,classID))
            if liveBytes+courtesyBudget+setupBudget+#aggroChunk>2304 then
                aggroChunk=nil
            elseif positive then
                chunks[#chunks+1]=aggroChunk;count=count+1;liveBytes=liveBytes+#aggroChunk
                optionalSlotLimit=limit;aggroChunk=nil
            end
        end
    end
    -- An exact current hover dispel may take the space of an optional buff or
    -- social page. Keep the existing courtesy and minimum setup opportunities.
    if supportPacketReady and type(controlEffects.mouseoverDispelPacket)=="function" and count<limit
        and liveBytes+courtesyBudget+setupBudget<2304 and wire.sourceSchema(classID,source.paladinMouseoverDispel) then
        local ok,page=pcall(controlEffects.mouseoverDispelPacket,tick,groupedHover)
        if ok and page then
            local packed,body=pcall(packedSource,source.paladinMouseoverDispel,page,classID)
            if packed and liveBytes+courtesyBudget+setupBudget+#body+5<=2304 then
                local chunk=sourceChunk(source.paladinMouseoverDispel,0,body)
                chunks[#chunks+1]=chunk;count=count+1;liveBytes=liveBytes+#chunk
                optionalSlotLimit=limit
            end
        end
    end
    if supportPacketReady and count<limit and controlEffects.raidPoisonPacket and wire.sourceSchema(classID,source.raidPoison) then
        local budget=2304-liveBytes-courtesyBudget-setupBudget
        local ok,page=pcall(controlEffects.raidPoisonPacket,tick,budget)
        if ok and page then
            local chunk=sourceChunk(source.raidPoison,0,packedSource(source.raidPoison,page,classID))
            if #chunk<=budget then
                chunks[#chunks+1]=chunk;count=count+1;liveBytes=liveBytes+#chunk
                optionalSlotLimit=limit
            end
        end
    end
    local hunter=ns.classes.HUNTER
    local stanceRead,petStance,observedMode,passiveHold,nativeStance
    if hunter and wire.sourceSchema(classID,source.hunterPetAttack) then
        stanceRead,petStance,observedMode,passiveHold,nativeStance=pcall(hunter.observePetStance)
        if S.paintHunterPetStance then S.paintHunterPetStance(stanceRead and observedMode or nil,stanceRead and nativeStance or nil) end
    end
    local petBudget=2304-liveBytes-courtesyBudget-setupBudget
    if stanceRead~=nil and count<limit and petBudget>=hunter.petAttackPackedSize then
        local ok,page=pcall(hunter.petAttackPacket,tick,stanceRead and petStance or nil,stanceRead and observedMode or nil,stanceRead and passiveHold or nil,
            petBudget>=hunter.petFollowPackedSize,petBudget)
        if ok and page then
            local chunk=sourceChunk(source.hunterPetAttack,0,packedSource(source.hunterPetAttack,page,classID))
            if #chunk<=petBudget and #chunk>=hunter.petAttackPackedSize and #chunk<=hunter.petFollowPackedSize+hunter.maxPetDetail then
                chunks[#chunks+1]=chunk;count=count+1;liveBytes=liveBytes+#chunk;optionalSlotLimit=limit
            end
        end
    end
    S.buffPageDeferred=buffChunk~=nil and (liveBytes+courtesyBudget+#buffChunk+setupBudget>2304
        or optionalSlotLimit~=nil and count>=optionalSlotLimit)
    if buffChunk and not S.buffPageDeferred then chunks[#chunks+1]=buffChunk;count=count+1;liveBytes=liveBytes+#buffChunk end
    -- Social observations never evict core, recovery, courtesy or setup data.
    S.guildRecruitmentPageDeferred=guildChunk~=nil and (liveBytes+courtesyBudget+setupBudget+#guildChunk>2304
        or optionalSlotLimit~=nil and count>=optionalSlotLimit)
    if guildChunk and not S.guildRecruitmentPageDeferred then chunks[#chunks+1]=guildChunk;count=count+1;liveBytes=liveBytes+#guildChunk end
    if aggroChunk and count<limit and liveBytes+courtesyBudget+setupBudget+#aggroChunk<=2304 then
        chunks[#chunks+1]=aggroChunk;count=count+1;liveBytes=liveBytes+#aggroChunk
    end
    -- A runner sample is useful only on the current selected enemy. Retain
    -- higher-priority combat sources and the regular setup opportunity.
    local runner=ns.features.Runner
    local runnerBudget=2304-liveBytes-courtesyBudget-setupBudget
    if runner and count<limit and runnerBudget>=27 then
        local ok,body=pcall(runner.packet)
        if ok and type(body)=="string" and #body>=14 and #body<=62 then
            if #body+13>runnerBudget then body=body:sub(1,14) end
            local page=wire.schemas.runner..sourceSessionBytes..S.bytes(tick,4)..body
            page=page..S.bytes(S.adler32(page),4)
            local chunk=sourceChunk(source.runner,0,packedSource(source.runner,page,classID))
            chunks[#chunks+1]=chunk;count=count+1;liveBytes=liveBytes+#chunk
        end
    end
    S.courtesyDeferred=courtesyChunk~=nil and liveBytes+#courtesyChunk>2304
    if courtesyChunk and not S.courtesyDeferred then chunks[#chunks+1]=courtesyChunk;count=count+1;liveBytes=liveBytes+#courtesyChunk end
    -- Full pages retain normal throughput. When optional courtesy recipients
    -- leave too little room, send only the setup bytes that fit. Once every
    -- four completed batches courtesy may yield for one fragment; its absent
    -- observation stays unavailable, never inherited as fresh.
    local selectedSetup=setupChunk
    local fragmentSetup=setupChunk and liveBytes+#setupChunk>2304
    if fragmentSetup then
        if 2304-liveBytes<27 and courtesyChunk and not S.courtesyDeferred and tick%4==0 then
            chunks[#chunks]=nil;count=count-1;liveBytes=liveBytes-#courtesyChunk;S.courtesyDeferred=true
        end
    end
    -- A setup fragment normally consumes every spare byte. Fit a verified
    -- focus or main-tank handoff first, leaving a slot and at least one setup byte.
    -- All combat and courtesy sources above keep their original budgets.
    local actionTarget=ns.features.ActionTarget
    local mode=actionTarget and coreIndex and floor(core.packet:byte(13)/8)%4
    local targetReady=mode and coreAge<=150 and core.packet:byte(17)==S.auraGeneration
        and source.actionTarget and wire.sourceSchema(classID,source.actionTarget)
    local packedAssist=false
    if targetReady and mode==actionTarget.inactive and setupChunk and count<23
        and liveBytes+#setupChunk+actionTarget.tankAssistPackedSize>2304
        and liveBytes+27+actionTarget.tankAssistPackedSize<=2304 then
        local ok,page=pcall(actionTarget.sentryPacket,tick,mode,actionTarget.tankAssistPackedSize,true)
        if ok and page then
            local chunk=sourceChunk(source.actionTarget,0,packedSource(source.actionTarget,page,classID))
            chunks[#chunks+1]=chunk;count=count+1;liveBytes=liveBytes+#chunk
            packedAssist=true;fragmentSetup=true
        end
    end
    -- Reserve any fitting full setup page. When setup already needs a
    -- fragment, its minimum budget still includes at least one payload byte.
    local auraDiagnostics=ns.features.AuraDiagnostics
    local auraChunk
    if auraDiagnostics and auraDiagnostics.enabled() then
        local setupBytes=fragmentSetup and 27 or selectedSetup and #selectedSetup or 0
        local setupSlots=selectedSetup and 1 or 0
        if count+setupSlots<24 and liveBytes+setupBytes+auraDiagnostics.packedSize<=2304
            and wire.sourceSchema(classID,source.auraDiagnostics) then
            local available=2304-liveBytes-setupBytes
            local includeNames=preview==source.paladinPreview and available>=auraDiagnostics.namePackedSize
            local ok,page=pcall(auraDiagnostics.packet,now,tick,includeNames,available)
            if ok and page then
                local chunk=sourceChunk(source.auraDiagnostics,0,packedSource(source.auraDiagnostics,page,classID))
                if #chunk<=available and (#chunk==auraDiagnostics.packedSize or #chunk==auraDiagnostics.stockPackedSize or
                    includeNames and (#chunk==auraDiagnostics.namePackedSize or #chunk==auraDiagnostics.namedStockPackedSize)) then auraChunk=chunk end
            end
        end
    end
    -- The setup stream can fill every spare byte for an entire fight.
    -- Reserve a real current offer only. Never displace an existing combat
    -- page, a verified assist or the last byte of setup progress.
    -- Keep the Hunter path in its original order. Its hover reads the
    -- actual remaining space, including the variable-size unit identity.
    local hunterHover=coreIndex and hunter and hunter.mouseoverStingPacket and source.hunterMouseoverSting
        and wire.sourceSchema(classID,source.hunterMouseoverSting)
    local setupSpace=2304-liveBytes-(auraChunk and #auraChunk or 0)
    local targetSpace=0
    if targetReady and not packedAssist then
        if mode==actionTarget.inactive then targetSpace=actionTarget.tankAssistPackedSize
        elseif mode==actionTarget.active then targetSpace=actionTarget.packedSize end
    end
    local later=(auraChunk and 1 or 0)+(setupChunk and 1 or 0)+(targetSpace>0 and 1 or 0)
    local itemBudget=setupSpace-(setupChunk and 27 or 0)-targetSpace
    local item=not hunterHover and count+later<24 and trinketChunk(classID,tick,itemBudget)
    if item then
        chunks[#chunks+1]=item;count=count+1;liveBytes=liveBytes+#item
        setupSpace=setupSpace-#item-targetSpace
        if setupChunk and #setupChunk>setupSpace then fragmentSetup=true end
    end
    if fragmentSetup then
        selectedSetup=setupFragmentChunk(S.transportPackets[source.setup],tick,setupSpace)
    end
    if selectedSetup then chunks[#chunks+1]=selectedSetup;count=count+1;liveBytes=liveBytes+#selectedSetup end
    if auraChunk then chunks[#chunks+1]=auraChunk;count=count+1;liveBytes=liveBytes+#auraChunk end
    -- Read-only guild monitoring uses leftovers only: never evict gameplay,
    -- social authorization, courtesy recipients or setup progress for a table.
    if guildChunk and not S.guildRecruitmentPageDeferred and recruitment and type(recruitment.monitorPacket)=="function"then
        local remaining=2304-liveBytes
        local ok,page=pcall(recruitment.monitorPacket,tick,math.min(499,remaining+3))
        if ok and page then
            local body=packedSource(source.guildQueue,page,classID)
            if #body+5<=remaining and count<24 then
                local chunk=sourceChunk(source.guildQueue,0,body)
                chunks[#chunks+1]=chunk;count=count+1;liveBytes=liveBytes+#chunk
            end
        end
    end
    -- Confirm Feign Death and sample the hover after gameplay, social and
    -- setup capacity has been reserved. Both use the Hunter core wrapper.
    local nativeFeign=false
    if hunterHover then
        local remaining=2304-liveBytes
        local codes=hunter.mouseoverStingStatus
        local feigning,restrictedFeign=hunter.feignDeath()
        local status
        if feigning==true then status=wire.hunterFeignDeath.active
        else
            local ok,page
            ok,page,status=pcall(hunter.mouseoverStingPacket,tick,remaining,count>=24)
            if ok and page then
                local packed,body=pcall(packedSource,source.hunterMouseoverSting,page,classID)
                if not packed then status=codes.producerError
                elseif count>=24 then status=codes.slotLimit
                elseif #body+5>remaining then status=codes.byteLimit
                else
                    local chunk=sourceChunk(source.hunterMouseoverSting,0,body)
                    chunks[#chunks+1]=chunk;count=count+1;liveBytes=liveBytes+#chunk
                    status=codes.packed
                end
            end
            if feigning==nil then
                -- The wrapper only advertises a successful render. The native
                -- witness is authenticated separately against this envelope.
                nativeFeign=hunter.paintRestrictedFeignDeath(restrictedFeign)
                status=nativeFeign and wire.hunterFeignDeath.native or wire.hunterFeignDeath.unknown
            elseif not ok or not status or status==codes.packed and not page then status=codes.producerError end
        end
        -- Only the high age nibble changes. The checksum and native stamp of
        -- the complete core source still describe exactly the same HHF5 bytes.
        local chunk=chunks[coreIndex]
        chunks[coreIndex]=chunk:sub(1,2)..char(chunk:byte(3)%16+status*16)..chunk:sub(4)
    end
    if hunterHover and count<24 then
        local late=trinketChunk(classID,tick,2304-liveBytes)
        if late then chunks[#chunks+1]=late;count=count+1;liveBytes=liveBytes+#late end
    end
    if actionTarget then
        local sentry=mode==actionTarget.inactive
        if sentry then
            actionTarget.invalidate()
            if targetReady and not packedAssist and S.bindingsValid==true and
                (count>=24 or 2304-liveBytes<actionTarget.tankAssistPackedSize) then
                local selectors=ns.features.RecipientTargeting
                if selectors and selectors.prepareCoTank then pcall(selectors.prepareCoTank,now) end
            end
        end
        if not packedAssist and targetReady and (sentry or mode==actionTarget.active) and core.packet:byte(17)==S.auraGeneration
            and 2304-liveBytes>=(sentry and actionTarget.legacySentryPackedSize or actionTarget.packedSize) and count<24 then
            local ok,page=pcall(sentry and actionTarget.sentryPacket or actionTarget.packet,tick,mode,2304-liveBytes)
            if ok and page then
                local chunk=sourceChunk(source.actionTarget,0,packedSource(source.actionTarget,page,classID))
                chunks[#chunks+1]=chunk;count=count+1;liveBytes=liveBytes+#chunk
            else actionTarget.invalidate() end
        else actionTarget.invalidate() end
    end
    -- The read-only inventory uses spare capacity after existing sources have
    -- chosen full pages or fragments. It never slows setup or guild progress.
    local inspection=ns.features.BindingInspection
    if inspection and 2304-liveBytes>=26 and count<24 then
        local budget,diagnostics=2304-liveBytes,ns.features.OutOfCombat
        local ok,page
        -- At slow rates the binding pager can claim every tick. Offer one in
        -- three to the hands first, before advancing the binding fragment.
        local handTurn=diagnostics and budget>=43 and S.updateRateMs>=180 and tick%3==0
        if handTurn then ok,page=pcall(diagnostics.durabilityPacket,now,tick,budget) end
        if not ok or not page then ok,page=pcall(inspection.packet,now,tick,budget) end
        if ok and not page and diagnostics then
            ok,page=pcall(diagnostics.packet,now,tick,budget)
            if ok and not page and not handTurn and budget>=43 then
                ok,page=pcall(diagnostics.durabilityPacket,now,tick,budget)
            end
        end
        if ok and page then
            local chunk=sourceChunk(source.bindingInspection,0,packedSource(source.bindingInspection,page,classID))
            chunks[#chunks+1]=chunk;count=count+1;liveBytes=liveBytes+#chunk
        end
    end
    S.setupPageDeferred=setupChunk~=nil and selectedSetup==nil
    S.setupPageFragmented=selectedSetup~=nil and selectedSetup~=setupChunk
    local payload=table.concat(chunks)
    local packet=ns.wire.schemas.dense..S.bytes(S.setupSession,4)..S.bytes(tick,4)..S.bytes(classID,1)..S.bytes(S.updateRateMs,2)..S.bytes(S.auraGeneration,1)..S.bytes(count,1)..S.bytes(#payload,2)..payload
    packet=packet..S.bytes(S.adler32(packet),4);assert(#packet<=2304,"dense packet capacity exceeded: "..#packet)
    return packet,nativeFeign
end
function S.refreshTransportPacketState(now)
    if S.packetUpdateActive then return end
    now=now or S.setupNumber(S.readableCall(GetTime))
    local bridge=S.denseBridge
    if bridge and bridge.enabled and bridge.publishState then
        local ok,err=pcall(bridge.publishState,now)
        if not ok then bridge.errors.state=S.describe(err);bridge.lastStatePacket=nil;bridge.paint(bridge.stateCells,"") end
    end
end
function S.publishTransportPacket(id,packet,defer)
    local bridge=S.denseBridge
    local enabled=bridge and bridge.enabled
    if not packet then S.transportPackets[id]=nil
    elseif not enabled then return
    else
        local now=S.setupNumber(S.readableCall(GetTime))
        if now and type(packet)=="string" then S.transportPackets[id]={packet=packet,at=now} end
    end
    if S.packetUpdateActive then
        S.packetUpdateStamps[id]=packet or false
        return
    end
    if bridge and bridge.enabled and bridge.stamp then bridge.stamp(id,packet) end
    if not defer then S.refreshTransportPacketState() end
end
-- The scheduler owns periodic publication. Explicit refreshes outside a batch
-- (login, layout changes and diagnostics) retain their immediate behavior.
function S.beginPacketUpdate()
    assert(not S.packetUpdateActive,"Nested packet update")
    S.packetUpdateActive=true;S.packetUpdateStamps={}
    local bridge=S.denseBridge
    if bridge and bridge.enabled and bridge.stamp then
        bridge.stamp(source.core,nil);bridge.stamp(source.guide,nil)
        for id=source.rosterFirst,source.rosterLast do bridge.stamp(id,nil) end
    end
end
function S.endPacketUpdate(ok,reason)
    local stamps=S.packetUpdateStamps or {}
    S.packetUpdateActive=false;S.packetUpdateStamps=nil
    local bridge=S.denseBridge
    if not ok then
        S.transportPackets={}
        if bridge and bridge.enabled then
            bridge.errors.state=reason or "Coordinated update failed";bridge.lastStatePacket=nil
            bridge.paint(bridge.stateCells,"")
        end
        return
    end
    if bridge and bridge.enabled and bridge.stamp then
        for id,packet in pairs(stamps) do bridge.stamp(id,packet or nil) end
    end
    S.refreshTransportPacketState()
end
S.setupRevision,S.setupPage,S.setupDirty=0,0,true
S.setupPayload,S.setupPages,S.setupError="",{},nil
S.setupPublishedRevision,S.setupFingerprint=0,nil
S.setupElapsed,S.setupDelay=0,0
local clientPerformanceInterval=60
local clientPerformanceAge=clientPerformanceInterval
local clientPerformance
local discoveryRequired,discoveryIdentity=true,nil
local function requestSetup(metadataOnly)
    -- A binding, spell or explicit refresh wins over transient events in
    -- either order, even when a catalog changes during metadata collection.
    if not metadataOnly then discoveryRequired=true end
    if ns.metadataBuilding then return end
    if not S.setupDirty then S.setupRevision=(S.setupRevision+1)%65536; S.setupDelay=0 end
    -- Keep the published page cycle intact while checking for real changes.
    -- The separate core link invalidates and updates live bindings promptly.
    S.setupDirty=true
end
ns.markSetupDirty=function() requestSetup(false) end
-- Realm-list records are optional in the in-game environment. Only inspect
-- the existing list; do not request a refresh, select a realm or infer type
-- from a player's PvP flag or current zone.
function S.collectRealmInfo()
    local realm=S.setupString(S.readableCall(GetRealmName))
    if not realm or realm=="" or #realm>80 then return nil,nil end
    local api=type(C_RealmList)=="table" and C_RealmList or nil
    if not api or type(api.GetAvailableCategories)~="function" or type(api.GetRealmsInCategory)~="function" or type(api.GetRealmInfo)~="function" then return realm,nil end
    local categories=S.readableCall(api.GetAvailableCategories)
    if S.isSecret(categories) or type(categories)~="table" or #categories>32 then return realm,nil end
    local found,count,seen=nil,0,{}
    for _,category in ipairs(categories) do
        if S.isSecret(category) then return realm,nil end
        local realms=S.readableCall(api.GetRealmsInCategory,category)
        if S.isSecret(realms) or type(realms)~="table" or #realms>128 then return realm,nil end
        for _,address in ipairs(realms) do
            if S.isSecret(address) or (type(address)~="string" and type(address)~="number") then return realm,nil end
            if not seen[address] then
                seen[address]=true;count=count+1
                if count>512 then return realm,nil end
                local info=S.readableCall(api.GetRealmInfo,address)
                if not S.isSecret(info) and type(info)=="table" then
                    local name=S.setupString(S.setupValue(function() return info.name end,1))
                    if name==realm then
                        if found then return realm,nil end
                        local pvp=S.setupValue(function() return info.isPvP end,1)
                        local rp=S.setupValue(function() return info.isRP end,1)
                        if type(pvp)~="boolean" or type(rp)~="boolean" then return realm,nil end
                        found=pvp and (rp and "RP PvP" or "PvP") or (rp and "RP" or "Normal")
                    end
                end
            end
        end
    end
    return realm,found
end
local function setupFieldHeader(value)
    local checksum=S.adler32(value)
    return string.format("%04x%04x%04x",#value,math.floor(checksum/65536),checksum%65536)
end
local paladinTalentIdentity
local rogueTree
-- Setup revisions also change on pet and aura events. They can be pending
-- for an entire pull, even though the committed Hunter talents did not change.
local hunterTalentEpoch=0
local function invalidateHunterTree()
    hunterTalentEpoch=hunterTalentEpoch+1
    S.hunterMarksmanship=nil
end
local function talentGroupConfig(group)
    if group and type(C_SpecializationInfo)=="table" then
        return S.setupNumber(S.readableCall(C_SpecializationInfo.GetCombatConfigIDForSpecGroup,group))
    end
end
-- A setup scan can be delayed through an entire pull. Never reuse the
-- previous Rogue totals after a swap, including a switch without an event.
local function rogueTreeMatches(tree)
    if not tree then return false end
    local equipment=ns.features.Equipment
    local current=equipment and equipment.activeTalentGroup()
    if current~=tree.group or talentGroupConfig(current)~=tree.config then return false end
    local active=S.setupNumber(S.readableCall(S.safeField(C_ClassTalents,"GetActiveConfigID")))
    return (not active or active==tree.config)
        and S.readableCall(S.safeField(C_Traits,"ConfigHasStagedChanges"),tree.config)==false
end
function S.currentRogueTalentPoints()
    if rogueTreeMatches(rogueTree) then return rogueTree.points end
    if rogueTree then
        rogueTree=nil
        if not S.setupDirty then ns.markSetupDirty() end
    end
end
local function talentPlayerGuid()
    local guid=S.setupString(S.readableCall(UnitGUID,"player"))
    return guid and guid~="" and guid or nil
end
local function paladinTalentIdentityMatches()
    local previous=paladinTalentIdentity
    local equipment=ns.features.Equipment
    if not previous or not equipment or talentPlayerGuid()~=previous.guid then return false end
    local group=equipment.activeTalentGroup()
    return group==previous.group and talentGroupConfig(group)==previous.config
end
local function invalidatePaladinTalentMode()
    if S.paladinTalentModeKnown then S.paladinProtectionPending=true end
    S.paladinProtectionActive=false
    S.paladinRetributionActive=false
    paladinTalentIdentity=nil
end
function S.collectSetup(performance,lead)
    local group=ns.features.GroupContext
    local class=S.setupString(group.player("class").value)
    if lead then lead.hunter=class=="HUNTER";lead.rogue=class=="ROGUE" end
    local equipment=class and ns.spellCatalog and ns.spellCatalog[class] and ns.features.Equipment
    local equipmentGroup=equipment and equipment.activeTalentGroup()
    local equipmentConfigMatches=false
    local confirmedTalentConfig
    local hunterConfigConflict,hunterCommittedTotals=false,false
    local className=S.setupString(group.player("className").value)
    local level=S.setupNumber(group.player("level").value)
    local specIndex=S.setupNumber(S.readableCall(GetSpecialization))
    if not specIndex and type(C_SpecializationInfo)=="table" then
        specIndex=S.setupNumber(S.readableCall(C_SpecializationInfo.GetSpecialization))
    end
    local specName=specIndex and S.setupString(S.setupValue(GetSpecializationInfo,2,specIndex)) or nil
    if not specName and specIndex and type(C_SpecializationInfo)=="table" then
        specName=S.setupString(S.setupValue(C_SpecializationInfo.GetSpecializationInfo,2,specIndex))
    end
    local realm,serverType=S.collectRealmInfo()
    local clientVersion=S.setupString(S.setupValue(GetBuildInfo,1))
    local clientNumber=S.setupString(S.setupValue(GetBuildInfo,2))
    local clientBuild=clientVersion and clientNumber and clientVersion:match("^%d+%.%d+%.%d+$") and clientNumber:match("^%d+$") and (clientVersion.."."..clientNumber) or nil
    local character={name=S.setupString(S.readableCall(UnitName,"player")),class=class,level=level,spec=specName,realm=realm,serverType=serverType,
        clientBuild=clientBuild,clientLocale=S.setupString(S.readableCall(GetLocale)),
        race=S.setupString(S.readableCall(UnitRace,"player")),zone=S.setupString(S.readableCall(GetRealZoneText)) or S.setupString(S.readableCall(GetZoneText)),
        subzone=S.setupString(S.readableCall(GetSubZoneText)),scannedAt=S.setupNumber(S.readableCall(GetServerTime))}
    local bindings={}
    for _,mapping in ipairs(S.setupMappings) do
        local id=S.setupNumber(mapping.id)
        if id then
            local key=mapping.combatMouseoverKey or "spell."..id
            if class=="HUNTER" and not mapping.combatMouseoverKey then
                for i,tile in ipairs(S.tiles) do
                    if tile.spellID==id or (mapping.name and tile.spellName==mapping.name) then key=S.hunterSpecs[i].key; break end
                end
                for _,aspect in ipairs(ns.playerBuffSpecs or {}) do
                    if aspect.spellID==id or (mapping.name and aspect.name==mapping.name) then key=aspect.key; break end
                end
            end
            bindings[#bindings+1]=S.jsonObject({abilityKey=key,id=id,name=S.setupString(mapping.name),
                slot=S.setupNumber(mapping.slot),key=S.setupString(mapping.key),key2=S.setupString(mapping.key2),
                kind=S.setupString(mapping.kind),action=S.setupString(mapping.action)})
        end
    end
    local knownSpells,seen,nativeSpells={},{},{}
    local directHeals={['paladin.holyLight']=true,['paladin.flashLight']=true,['shaman.healingWave']=true,['shaman.lesserHealingWave']=true,['druid.healingTouch']=true,['druid.healingTouchEfficient']=true}
    local function addSpell(id,name,key)
        id=S.setupNumber(id)
        if not id or id<=0 or seen[id] then return end
        local known=S.readableCall(S.bookAPI.IsSpellKnown,id)
        if type(known)~="boolean" then known=S.readableCall(IsSpellKnown,id) end
        if known~=true then return end
        seen[id]=true
        local info=S.readableCall(S.spellAPI.GetSpellInfo,id)
        if not key then
            local spellName=name or S.safeField(info,"name")
            for _,spec in ipairs(ns.classes[class] and ns.classes[class].specs or {}) do
                if spec.name==spellName then key=spec.key;break end
            end
        end
        if not key and class=="HUNTER" then
            local spellName=name or S.safeField(info,"name")
            for _,aspect in ipairs(ns.playerBuffSpecs or {}) do
                if spellName==aspect.name then key=aspect.key; break end
            end
        end
        -- Optional routine-heal estimates. Descriptions are public setup data;
        -- they never delay the fast/native unit observations or emergency heals.
        local description,locale,cost
        if directHeals[key] then
            description=S.setupString(S.readableCall(S.spellAPI.GetSpellDescription or GetSpellDescription,id))
            if description and #description>512 then description=nil end
            if description then
                locale=S.setupString(S.readableCall(GetLocale))
                local tracker=ns.features.CastTracking
                local fraction=tracker and tracker.manaFraction and S.setupNumber(S.readableCall(tracker.manaFraction,id,true))
                if fraction and fraction>=0 and fraction<=200 then cost=fraction/200 end
            end
        end
        knownSpells[#knownSpells+1]=S.jsonObject({id=id,name=S.setupString(name) or S.setupString(S.safeField(info,"name")),abilityKey=key or ("spell."..id),castTimeMs=S.setupNumber(S.safeField(info,"castTime")),description=description,descriptionLocale=locale,manaCostFraction=cost})
        nativeSpells[#nativeSpells+1]={id=id,name=S.setupString(name) or S.setupString(S.safeField(info,"name"))}
    end
    if class=="HUNTER" then
        for i,tile in ipairs(S.tiles) do addSpell(tile.spellID,tile.spellName,S.hunterSpecs[i].key) end
    end
    local bookLines=S.setupNumber(S.readableCall(S.bookAPI.GetNumSpellBookSkillLines))
    local bank=type(Enum)=="table" and S.safeField(S.safeField(Enum,"SpellBookSpellBank"),"Player") or nil
    local bookAvailable=false
    if bookLines and bookLines>=0 and bookLines<=64 and S.setupNumber(bank) then
        bookAvailable=true
        for line=1,bookLines do
            local info=S.readableCall(S.bookAPI.GetSpellBookSkillLineInfo,line)
            local offset=S.setupNumber(S.safeField(info,"itemIndexOffset"))
            local count=S.setupNumber(S.safeField(info,"numSpellBookItems"))
            if offset and count and count>=0 and count<=1024 then
                for index=1,count do
                    local item=S.readableCall(S.bookAPI.GetSpellBookItemInfo,offset+index,bank)
                    addSpell(S.safeField(item,"spellID"),S.safeField(item,"name"))
                end
            else bookAvailable=false end
        end
    end
    -- Reuse this out-of-combat scan for native aura rank filters, never rescan
    -- the spellbook in the fast observation callback.
    local fingerprint={bookAvailable and "complete" or "partial"}
    for _,spell in ipairs(nativeSpells) do fingerprint[#fingerprint+1]=spell.id..":"..(spell.name or "") end
    fingerprint=table.concat(fingerprint,"|")
    if fingerprint~=S.setupKnownSpellFingerprint then
        S.setupKnownSpellFingerprint=fingerprint;S.setupKnownSpellRevision=(S.setupKnownSpellRevision or 0)+1
    end
    S.setupKnownSpells=nativeSpells;S.setupBookAvailable=bookAvailable
    local talents,trees,treeNames={},{},{};S.setupTalentPoints={};S.setupTalentNames={}
    local talentAvailable=false
    local tabs=S.setupNumber(S.readableCall(GetNumTalentTabs))
    if tabs and tabs>=0 and tabs<=8 and type(GetTalentInfo)=="function"
        and not (class=="ROGUE" and type(C_ClassTalents)=="table" and type(C_Traits)=="table") then
        equipmentConfigMatches=equipmentGroup~=nil
        talentAvailable=true
        for tab=1,tabs do
            S.setupTalentPoints[tab]=S.setupNumber(S.setupValue(GetTalentTabInfo,3,tab));
            treeNames[tab]=S.setupString(S.setupValue(GetTalentTabInfo,1,tab))
            trees[#trees+1]=S.jsonObject({name=treeNames[tab],points=S.setupTalentPoints[tab]})
            local count=S.setupNumber(S.readableCall(GetNumTalents,tab))
            if count and count<=200 then
                for index=1,count do
                    local rank=S.setupNumber(S.setupValue(GetTalentInfo,5,tab,index))
                    if rank and rank>0 then local name=S.setupString(S.setupValue(GetTalentInfo,1,tab,index));if name then S.setupTalentNames[name]=true end;talents[#talents+1]=S.jsonObject({name=S.setupString(S.setupValue(GetTalentInfo,1,tab,index)),rank=rank,tree=tab}) end
                end
            else talentAvailable=false end
        end
    elseif type(C_ClassTalents)=="table" and type(C_Traits)=="table" then
        local configID=S.setupNumber(S.readableCall(C_ClassTalents.GetActiveConfigID))
        local groupConfig=talentGroupConfig(equipmentGroup)
        -- The generic active config can briefly lag the selected talent
        -- group. For this transition, read the confirmed group's config.
        local transition=equipment and equipment.transition
        if transition and transition.group==equipmentGroup and groupConfig and groupConfig>0 then configID=groupConfig end
        if not configID and type(C_SpecializationInfo)=="table" then
            local group=equipmentGroup or S.setupNumber(S.readableCall(C_SpecializationInfo.GetActiveSpecGroup))
            configID=groupConfig or talentGroupConfig(group)
        end
        equipmentConfigMatches=groupConfig and groupConfig>0 and groupConfig==configID or false
        hunterConfigConflict=class=="HUNTER" and groupConfig and groupConfig>0 and groupConfig~=configID
        if equipmentConfigMatches then confirmedTalentConfig=configID end
        local config=configID and S.readableCall(C_Traits.GetConfigInfo,configID) or nil
        local treeIDs=S.safeField(config,"treeIDs")
        if type(treeIDs)=="table" and not S.isSecret(treeIDs) then
            talentAvailable=true
            local committedRanks,committedRanksKnown=0,true
            for _,treeID in ipairs(treeIDs) do
                treeID=S.setupNumber(treeID)
                local nodes=treeID and S.readableCall(C_Traits.GetTreeNodes,treeID) or nil
                if type(nodes)=="table" and not S.isSecret(nodes) and #nodes<=2000 then
                    for _,nodeID in ipairs(nodes) do
                        nodeID=S.setupNumber(nodeID)
                        local node=nodeID and S.readableCall(C_Traits.GetNodeInfo,configID,nodeID) or nil
                        local rank=S.setupNumber(S.safeField(node,"activeRank"))
                        if not rank then talentAvailable=false end
                        if not rank or rank<0 or rank>100 or rank%1~=0 then committedRanksKnown=false
                        else committedRanks=committedRanks+rank end
                        if rank and rank>0 then
                            local entry=S.safeField(node,"activeEntry")
                            local entryID=S.setupNumber(S.safeField(entry,"entryID"))
                            local entryInfo=entryID and S.readableCall(C_Traits.GetEntryInfo,configID,entryID) or nil
                            local definitionID=S.setupNumber(S.safeField(entryInfo,"definitionID"))
                            local definition=definitionID and S.readableCall(C_Traits.GetDefinitionInfo,definitionID) or nil
                            local spellID=S.setupNumber(S.safeField(definition,"spellID"))
                            local spell=spellID and S.readableCall(S.spellAPI.GetSpellInfo,spellID) or nil
                            local name=S.setupString(S.safeField(spell,"name"))
                            if name then S.setupTalentNames[name]=true else talentAvailable=false end
                            talents[#talents+1]=S.jsonObject({id=nodeID,spellID=spellID,name=name,rank=rank,tree=treeID})
                        end
                    end
                else talentAvailable=false end
            end
            -- Forever displays three branches in one class trait tree, not
            -- three treeIDs. Read the same ordered group totals as Blizzard's
            -- Camelot talent headers. Staged edits must not select a rotation.
            if #treeIDs==1 and S.readableCall(C_Traits.ConfigHasStagedChanges,configID)==false then
                local displays=S.readableCall(C_Traits.GetGroupDisplayInfoByTreeID,treeIDs[1])
                if type(displays)=="table" and not S.isSecret(displays) and #displays==3 then
                    local ordered,ids,seen={},{},{};local complete=true
                    for _,display in ipairs(displays) do
                        local id=S.setupNumber(S.safeField(display,"groupID"))
                        local order=S.setupNumber(S.safeField(display,"orderIndex"))
                        local name=S.setupString(S.safeField(display,"displayName"))
                        if not id or not order or not name or seen[id] then complete=false;break end
                        seen[id]=true;ordered[#ordered+1]={id=id,order=order,name=name};ids[#ids+1]=id
                    end
                    if complete then
                        table.sort(ordered,function(a,b)return a.order<b.order end)
                        local groups=S.readableCall(C_Traits.GetGroupCurrencyInfo,configID,ids)
                        local points={};local spentTotal=0
                        if type(groups)=="table" and not S.isSecret(groups) and #groups<=3 then
                            for _,group in ipairs(groups) do
                                local id=S.setupNumber(S.safeField(group,"traitNodeGroupID"))
                                local currencies=S.safeField(group,"currencyInfos")
                                local currency=S.safeField(currencies,1)
                                local spent=S.setupNumber(S.safeField(currency,"spent"))
                                if not id or not seen[id] or points[id] or not spent or spent<0 or spent>100 or spent%1~=0 then complete=false;break end
                                points[id]=spent;spentTotal=spentTotal+spent
                            end
                        else complete=false end
                        -- Forever omits zero-spend groups (the native header
                        -- also displays them as zero). Accept that omission
                        -- only when the complete public committed ranks account
                        -- for every returned point; a partial/failed read stays
                        -- unknown rather than inventing an unspent branch.
                        if complete and #groups<3 then
                            if not talentAvailable or not committedRanksKnown or spentTotal~=committedRanks then complete=false
                            else for _,display in ipairs(ordered) do if points[display.id]==nil then points[display.id]=0 end end end
                        end
                        for i,display in ipairs(ordered) do
                            if not points[display.id] or i>1 and display.order==ordered[i-1].order then complete=false end
                        end
                        if complete then
                            -- A mounted/pet refresh can lack a talent spell's
                            -- display name. Verify the current branch separately
                            -- from the detailed spell list, never from old totals.
                            hunterCommittedTotals=class=="HUNTER" and equipmentConfigMatches
                                and #groups==3 and committedRanksKnown and spentTotal==committedRanks
                            for i,display in ipairs(ordered) do
                                S.setupTalentPoints[i]=points[display.id]
                                treeNames[i]=display.name
                                trees[#trees+1]=S.jsonObject({name=display.name,points=points[display.id]})
                            end
                            if lead and lead.rogue and confirmedTalentConfig and committedRanksKnown
                                and spentTotal==committedRanks then
                                lead.rogueTree={group=equipmentGroup,config=confirmedTalentConfig,points=S.setupTalentPoints}
                            end
                        end
                    end
                end
            end
        end
    end
    -- Do not let a lagging config authorize a different tree through the
    -- slower complete setup after rejecting it on the fast link.
    if class=="HUNTER" and (hunterConfigConflict or equipment and equipment.activeTalentGroup()~=equipmentGroup) then
        talentAvailable=false
        hunterCommittedTotals=false
    end
    S.setupTalentsAvailable=talentAvailable
    -- Publish only committed, complete totals. The fast Paladin frame can
    -- follow a spec swap before the multi-page spellbook transfer finishes.
    local holy,protection,ret=unpack(S.setupTalentPoints,1,3)
    if class=="PALADIN" and talentAvailable and #trees==3 and holy and protection and ret then
        S.paladinTalentModeKnown=true
        S.paladinProtectionPending=false
        S.paladinProtectionActive=protection>holy and protection>ret
        S.paladinRetributionActive=ret>holy and ret>protection
        local guid=confirmedTalentConfig and equipment.activeTalentGroup()==equipmentGroup and talentPlayerGuid()
        paladinTalentIdentity=guid and {guid=guid,group=equipmentGroup,config=confirmedTalentConfig} or nil
    else
        invalidatePaladinTalentMode()
    end
    -- Forever's specialization API may return the localized class name. The
    -- committed branch totals identify the build without any class-name map.
    local specIsMissing=not specName or specName==className or class and specName:upper()==class:upper()
    if specIsMissing or equipmentConfigMatches or class=="HUNTER" then
        local best,points,tied=nil,0,false
        if (talentAvailable or hunterCommittedTotals) and #trees==3 then
            for i=1,3 do
                local spent=S.setupTalentPoints[i]
                if not spent or spent<0 or spent>100 or spent%1~=0 or not treeNames[i] then best=nil;break end
                if spent>points then best=treeNames[i];points=spent;tied=false
                elseif spent==points then tied=true end
            end
        end
        local branch=best and not tied and best or nil
        if class=="HUNTER" then
            local seen={}
            for _,name in ipairs(treeNames) do
                local key=name:lower()
                if not key:find("%S") or seen[key] then branch=nil;break end
                seen[key]=true
            end
            if lead then lead.hunterMarksmanship=branch and branch:lower()=="marksmanship" end
        end
        -- Hunters select their rotation from the committed leader before the
        -- spellbook finishes paging. Never publish a guessed build on a tie.
        if specIsMissing or class=="HUNTER" then character.spec=branch end
        if equipmentConfigMatches and equipment.activeTalentGroup()==equipmentGroup then
            equipment.observeTalentGroup(equipmentGroup,talentAvailable and branch or nil)
        end
    end
    if equipment and not equipmentConfigMatches then equipment.observeTalentGroup(equipmentGroup) end
    character=S.jsonObject(character)
    local petActions={}
    for slot=1,10 do
        local name=S.setupString(S.setupValue(GetPetActionInfo,1,slot))
        local token=S.setupValue(GetPetActionInfo,3,slot)
        if name and token==true then name=S.setupString(_G[name]) or name end
        local bindingOK=type(GetBindingKey)=="function" and pcall(GetBindingKey,"BONUSACTIONBUTTON"..slot)
        petActions[#petActions+1]=S.jsonObject({slot=slot,name=name,
            spellID=S.setupNumber(S.setupValue(GetPetActionInfo,7,slot)),
            key=S.setupString(S.setupValue(GetBindingKey,1,"BONUSACTIONBUTTON"..slot)),
            key2=S.setupString(S.setupValue(GetBindingKey,2,"BONUSACTIONBUTTON"..slot)),bindingAvailable=bindingOK==true})
    end
    local restInventory=ns.features.Consumables and ns.features.Consumables.restMetadata and ns.features.Consumables.restMetadata()or "null"
    local identity='"character":'..character..','
    local abilities='"talents":['..table.concat(talents,",")..'],"trees":['..table.concat(trees,",")..'],"petActions":['..table.concat(petActions,",")..'],"bookAvailable":'..S.jsonValue(bookAvailable)..',"talentAvailable":'..S.jsonValue(talentAvailable)
    local payload='{'..identity..'"v":1,"restInventory":'..restInventory..',"bindings":['..table.concat(bindings,",")..'],"spells":['..table.concat(knownSpells,",")..'],'..abilities..'}'
    if lead and bookAvailable and class and level then
        -- Local comparison only. Reuse the exact talent and pet action rows
        -- and the learned ID/name revision, leaving dynamic spell fields live.
        local pet=ns.features.PetSupport
        lead.discoveryIdentity=S.jsonObject({class=class,level=level,group=equipmentGroup,config=confirmedTalentConfig,
            spells=S.setupKnownSpellRevision,pet=pet and pet.identity and pet.identity()})..abilities
    end
    local leadFirst,leadLast,leadAnchor
    -- The desktop can verify identity and spec before the larger spellbook
    -- finishes. Old readers still see the same whole JSON object.
    if #character<=4096 then
        local header='{"characterHeader":"'..setupFieldHeader(character)..'",'
        if #payload+#header-1<=65536 then
            payload=header..payload:sub(2)
            leadFirst,leadLast=0,#header+#identity
        end
    end
    local profiler=S.collectAddonProfiler and S.collectAddonProfiler()
    if profiler and #profiler<=8192 then
        -- Put the independently checked profiler object first so it becomes
        -- available before the rest of the paged character setup.
        local header='{"addonProfilerHeader":"'..setupFieldHeader(profiler)..'","addonProfiler":'
        local prefix=header..profiler..','
        if #payload+#prefix-1<=65536 then
            payload=prefix..payload:sub(2)
            if leadLast then leadFirst,leadLast,leadAnchor=#prefix-1,leadLast+#prefix-1,#header end
        end
    end
    local recruitment=ns.features.GuildRecruitment
    local realmProbe=recruitment and recruitment.realmProbe and recruitment.realmProbe()
    if realmProbe then
        local field=',"guildRealmProbe":'..S.jsonObject(realmProbe)
        if #field<=256 and #payload+#field<=65536 then payload=payload:sub(1,-2)..field..'}'end
    end
    local configurationProbe=recruitment and recruitment.configurationProbe and recruitment.configurationProbe()
    if configurationProbe then
        local field=',"guildConfigurationProbe":'..S.jsonObject(configurationProbe)
        if #field<=256 and #payload+#field<=65536 then payload=payload:sub(1,-2)..field..'}'end
    end
    if performance and #payload+#performance+21<=65536 then payload=payload:sub(1,-2)..',"clientPerformance":'..performance..'}'end
    if lead then lead.first,lead.last,lead.anchor=leadFirst,leadLast,leadAnchor end
    return payload
end
function S.refreshSetup()
    if S.readableCall(InCombatLockdown)~=false then return end
    if not S.setupDirty then ns.markSetupDirty() end
    -- Fresh diagnostic clocks and FPS should not restart setup on every event.
    -- Keep the sampled report stable while normal binding and spell scans run.
    if clientPerformanceAge>=clientPerformanceInterval then
        discoveryRequired=true
        local sampled,value=pcall(S.collectClientPerformance)
        clientPerformance=sampled and value or nil
        clientPerformanceAge=0
    end
    ns.metadataBuilding=true
    local lead={}
    local talentEpoch=hunterTalentEpoch
    local ok,result=pcall(function()
        if not S.flushSpellData() then
            if not discoveryRequired and discoveryIdentity and S.bindingsValid==true and S.setupBookAvailable==true
                and not (S.managedSpells and S.managedSpells.retry) then
                local payload=S.collectSetup(clientPerformance,lead)
                if not discoveryRequired and lead.discoveryIdentity==discoveryIdentity then return payload end
                -- A changed or incomplete scan needs fresh mappings in this
                -- very publication, even if a corresponding event was missed.
                lead={}
            end
            S.resolveSpells(); S.discoverBindings()
        end
        return S.collectSetup(clientPerformance,lead)
    end)
    ns.metadataBuilding=false
    S.hunterMarksmanship=nil
    if lead.rogue then rogueTree=nil end
    if (lead.hunter or lead.rogue) and hunterTalentEpoch~=talentEpoch then
        discoveryRequired=true
        S.setupDelay=0
        return
    end
    if not ok or type(result)~="string" or #result>65536 then
        discoveryRequired=true
        S.setupError=ok and "setup payload too large" or S.describe(result)
        S.setupDelay=-1; return
    end
    S.hunterMarksmanship=lead.hunterMarksmanship
    if lead.rogue and rogueTreeMatches(lead.rogueTree) then rogueTree=lead.rogueTree end
    discoveryRequired,discoveryIdentity=false,lead.discoveryIdentity
    -- The scan timestamp alone must not restart a multi-page transfer.
    local fingerprint=result:gsub('"scannedAt":%d+','"scannedAt":0'):gsub('"characterHeader":"[0-9a-f]+"','"characterHeader":""',1)
    if S.setupFingerprint==fingerprint then
        S.setupRevision=S.setupPublishedRevision
        S.setupDirty=false; S.setupError=nil
        return
    end
    S.setupFingerprint=fingerprint; S.setupPublishedRevision=S.setupRevision
    S.setupPayload=result; S.setupPages={}
    for start=1,#result,328 do S.setupPages[#S.setupPages+1]=result:sub(start,start+327) end
    setupLead=nil
    if lead.last then
        local pages={0}
        for page=math.max(1,math.floor(lead.first/328)),math.floor((lead.last-1)/328) do pages[#pages+1]=page end
        if #pages<#S.setupPages then
            lead.payload=result;lead.pages=pages;lead.nextPage=1;lead.bulkPages=0;setupLead=lead
        end
    end
    if #S.setupPages==0 then S.setupPages[1]="" end
    S.setupDirty=false; S.setupError=nil; S.setupPage=0
end
function S.renderSetupPage()
    local published=#S.setupPayload>0
    local page,advancePage=S.setupPage,true
    local lead=setupLead
    if lead and lead.payload==S.setupPayload then
        if lead.bulkPages>=4 then
            page=lead.pages[lead.nextPage];advancePage=page==S.setupPage
            lead.nextPage=lead.nextPage%#lead.pages+1;lead.bulkPages=0
        else lead.bulkPages=lead.bulkPages+1 end
    end
    local payload=published and (S.setupPages[page+1] or "") or ""
    local count=published and #S.setupPages or 1
    if S.setupPayload~=setupChecksumPayload then
        setupChecksumPayload=S.setupPayload;setupChecksum=S.adler32(S.setupPayload)
    end
    local header=ns.wire.schemas.setup..S.bytes(S.setupSession,4)..S.bytes(S.setupPublishedRevision,2)..S.bytes(published and 0 or 1,1)
        ..S.bytes(page,2)..S.bytes(count,2)..S.bytes(#payload,2)..S.bytes(#S.setupPayload,4)..S.bytes(setupChecksum,4)
    local packet=header..payload
    packet=packet..S.bytes(S.adler32(packet),4)
    S.publishTransportPacket(ns.wire.ids.setup,packet)
    if published and advancePage then S.setupPage=(S.setupPage+1)%count end
end
S.setupEvents=CreateFrame("Frame")
for _,event in ipairs({"PLAYER_LOGIN","PLAYER_ENTERING_WORLD","PLAYER_LEVEL_UP","ZONE_CHANGED","ZONE_CHANGED_INDOORS","ZONE_CHANGED_NEW_AREA","REALM_LIST_UPDATED","SPELLS_CHANGED","UPDATE_BINDINGS","UPDATE_MACROS","ACTIONBAR_SLOT_CHANGED","ACTIONBAR_PAGE_CHANGED","PLAYER_TALENT_UPDATE","TRAIT_CONFIG_UPDATED","ACTIVE_TALENT_GROUP_CHANGED","PLAYER_REGEN_ENABLED","PET_BAR_UPDATE","PET_BAR_UPDATE_USABLE","UNIT_PET","PLAYER_EQUIPMENT_CHANGED","SPELL_POWER_CHANGED","UNIT_STATS","UNIT_AURA","UNIT_SPELL_HASTE"}) do
    pcall(S.setupEvents.RegisterEvent,S.setupEvents,event)
end
S.setupEvents:SetScript("OnEvent",function(_,event,unit,reloadingUi)
    local equipment=ns.features.Equipment
    if event=="PLAYER_LOGIN" or event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_LEVEL_UP" or
        event=="ACTIVE_TALENT_GROUP_CHANGED" or event=="PLAYER_TALENT_UPDATE" or event=="TRAIT_CONFIG_UPDATED" then
        invalidateHunterTree()
        rogueTree=nil
    end
    if event=="ACTIVE_TALENT_GROUP_CHANGED" and equipment then equipment.talentGroupChanged() end
    if event=="ACTIVE_TALENT_GROUP_CHANGED" or event=="PLAYER_TALENT_UPDATE" or event=="TRAIT_CONFIG_UPDATED" then
        invalidatePaladinTalentMode()
    elseif event=="PLAYER_ENTERING_WORLD" then
        -- Combat can start before setup can scan again. Keep the proven mode
        -- across ordinary zoning only for the same player and talent config.
        if S.isSecret(unit) or S.isSecret(reloadingUi) or unit~=false or reloadingUi~=false or not paladinTalentIdentityMatches() then
            invalidatePaladinTalentMode()
        end
    end
    if event=="UNIT_STATS" or event=="UNIT_AURA" or event=="UNIT_SPELL_HASTE" then
        if S.isSecret(unit) or unit~="player" then return end
        requestSetup(true)
    elseif event=="SPELL_POWER_CHANGED" or event=="PET_BAR_UPDATE_USABLE" then
        requestSetup(true)
    else
        ns.markSetupDirty()
    end
end)
S.metadataFrame:SetScript("OnUpdate",function(self,elapsed)
    S.setupElapsed=S.setupElapsed+elapsed
    S.setupDelay=S.setupDelay+elapsed
    clientPerformanceAge=clientPerformanceAge+elapsed
    local pageDue=S.setupElapsed>=math.max(0.25,S.updateInterval()*2)
    local equipment=ns.features.Equipment
    if not S.setupDirty and equipment and equipment.needsTalentScan() then ns.markSetupDirty() end
    if S.setupDirty and S.setupDelay>=0.3 or (not S.setupDirty and pageDue and clientPerformanceAge>=clientPerformanceInterval) then S.refreshSetup() end
    if pageDue then S.setupElapsed=0; S.renderSetupPage() end
end)
S.renderSetupPage()
