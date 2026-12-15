-- Optional diagnostics only. Never scan bags, request item data or change a binding here.
local _,ns=...
local S,G=ns.state,ns.features.GroupContext
local A={}
ns.features.OutOfCombat=A

local function uint(value,maximum)
    if not S.isSecret(value) and type(value)=="number" and value>=0 and value<=maximum and value==math.floor(value) then return value end
end
local function freeSpace()
    local containers=type(C_Container)=="table" and C_Container or {}
    local free=containers.GetContainerNumFreeSlots or GetContainerNumFreeSlots
    local bags=uint(NUM_BAG_SLOTS,8) or uint(NUM_TOTAL_EQUIPPED_BAG_SLOTS,8)
    if not bags or type(free)~="function" then return end
    local total=0
    for bag=0,bags do
        local size=uint(S.readableCall(containers.GetContainerNumSlots or GetContainerNumSlots,bag),128)
        if not size or bag==0 and size==0 then return end
        if size>0 then
            local ok,count,family=pcall(free,bag)
            if not ok or not uint(count,size) or not uint(family,4294967295) then return end
            if family==0 then total=total+count end -- exclude specialty bags
        end
    end
    return total
end
local function lowestDurability()
    if type(GetInventoryItemDurability)~="function" then return end
    local lowest
    for slot=1,19 do
        local ok,current,maximum=pcall(GetInventoryItemDurability,slot)
        if not ok or S.isSecret(current) or S.isSecret(maximum) then return end
        if current~=nil or maximum~=nil then
            if not uint(maximum,65535) or maximum==0 or not uint(current,maximum) then return end
            lowest=math.min(lowest or 100,math.floor(current*100/maximum))
        end
    end
    return lowest
end
local function count(id)
    local fn=type(C_Item)=="table" and C_Item.GetItemCount or GetItemCount
    return uint(S.readableCall(fn,id,false,false,false,false),65534)
end
local function supplies(class)
    -- Reuse the same bounded recovery inventory and selected supplies as the
    -- existing offers. Missing IDs are never evidence of an empty inventory.
    local rows,seen={},{}
    local function add(id)
        if not uint(id,2147483647) or id==0 or seen[id] or #rows>=13 then return end
        seen[id]=true
        rows[#rows+1]=S.bytes(id,4)..S.bytes(count(id) or 65535,2)
    end
    local C,B,P=ns.features.Consumables,ns.features.Bandages,ns.features.Potions
    if class=="WARLOCK" then add(6265) end
    if C then add(C.itemID) end
    if B and B.selected then add(B.selected.itemID) end
    if P then for i=1,2 do if P.selected[i] then add(P.selected[i].itemID) end end end
    if C and C.rest and not C.rest.dirty then
        for _,item in ipairs(C.rest.items) do add(item.itemID) end
    end
    return table.concat(rows)
end
local function inventory(class)
    local slot=uint(S.readableCall(GetInventorySlotInfo,"AmmoSlot"),19)
    local ammo=slot and uint(S.readableCall(GetInventoryItemID,"player",slot),2147483647)
    local free,lowest,rows=freeSpace(),lowestDurability(),supplies(class)
    local payload=S.bytes(free or 65535,2)..S.bytes(lowest or 255,1)..S.bytes(ammo or 0,4)
        ..S.bytes(ammo and ammo>0 and count(ammo) or 65535,2)
    return {payload=payload,rows=rows,known=free or lowest or ammo and ammo>0 or #rows>0}
end

-- Never export arbitrary strings or assume that a partial/unknown diet is complete.
local diet={Meat=1,Fish=2,Cheese=4,Bread=8,Fungus=16,Fruit=32,["Raw Meat"]=64,["Raw Fish"]=128}
local function legacyFoods(...)
    return {...},select("#",...)
end
local function foodMask(getFoods)
    local foods,size
    if type(getFoods)=="function" then
        foods=getFoods()
        if S.isSecret(foods) or type(foods)~="table" then return end
        size=#foods
    elseif type(GetPetFoodTypes)=="function" then
        foods,size=legacyFoods(GetPetFoodTypes())
    else return end
    if not uint(size,8) or size==0 then return end
    local mask,seen=0,0
    for index,food in pairs(foods) do
        if not uint(index,size) or index==0 or S.isSecret(food) or type(food)~="string" then return end
        local bit=diet[food]
        if not bit or math.floor(mask/bit)%2~=0 then return end
        mask=mask+bit
        seen=seen+1
    end
    if seen==size then return mask end
end

local hands={}
local events=CreateFrame("Frame")
A.events=events
for _,event in ipairs({"PLAYER_ENTERING_WORLD","PLAYER_REGEN_ENABLED","PLAYER_REGEN_DISABLED",
    "BAG_UPDATE","BAG_UPDATE_DELAYED","PLAYER_EQUIPMENT_CHANGED","UPDATE_INVENTORY_DURABILITY","UNIT_INVENTORY_CHANGED"}) do
    pcall(events.RegisterEvent,events,event)
end
events:SetScript("OnEvent",function(_,event,unit)
    if event=="UNIT_INVENTORY_CHANGED" and not S.isSecret(unit) and unit~="player" then return end
    A.cache,A.last=nil,nil -- coalesce bursts and invalidate same-tick repeats
    if event=="PLAYER_ENTERING_WORLD" or event=="UPDATE_INVENTORY_DURABILITY"
        or event=="PLAYER_EQUIPMENT_CHANGED" and (S.isSecret(unit) or unit==nil or unit==16 or unit==17) then
        hands.last,hands.nextAt=nil,nil -- re-read at the next spare tick, never inside an event
    end
end)
local function shown(frame)
    if type(frame)=="table" then return S.readableCall(frame.IsShown,frame) end
end
local function flag(v) return v==true and 2 or v==false and 1 or 0 end
local function crafting()
    local a,b,c=shown(ProfessionsFrame),shown(TradeSkillFrame),shown(CraftFrame)
    if a==true or b==true or c==true then return true end
    if (a==false or b==false or c==false) and (not ProfessionsFrame or a==false)
        and (not TradeSkillFrame or b==false) and (not CraftFrame or c==false) then return false end
end

local function sparePage(tick,kind,body)
    local packet=ns.wire.schemas.bindingInspection..S.bytes(S.setupSession,4)..S.bytes(tick,4)
        ..S.bytes(0,4)..S.bytes(65535,2)..S.bytes(kind,2)..S.bytes(S.adler32(body),4)..body
    return packet..S.bytes(S.adler32(packet),4)
end

-- Use only leftover HBI1 frames. The reserved impossible inventory size keeps
-- legacy readers from accepting this as a binding fragment. No fragmentation,
-- queue or catch-up. Even a full binding inventory always has first priority.
-- At very slow update rates a run with no spare frames has no observation.
function A.packet(now,tick,budget)
    if budget<40 or type(now)~="number" then return end
    if A.session~=S.setupSession then
        A.session,A.cache,A.nextAt,A.tick=S.setupSession,nil,nil,nil
    end
    if A.tick==tick then
        if A.last and now==A.publishedAt and #A.last-3<=budget then return A.last end
        return
    end
    if A.nextAt and now<A.nextAt then return end
    A.tick,A.last,A.nextAt=tick,nil,now+.5
    if G.player("combat").value~=false or S.readableCall(InCombatLockdown)~=false then A.cache=nil;return end
    local class=G.player("class").value
    if not A.cache or A.cache.class~=class or now-A.cache.at>=2 or now<A.cache.at then
        A.cache=inventory(class)
        A.cache.at,A.cache.class=now,class
    end
    local cache=A.cache
    local flags=flag(shown(MerchantFrame))+flag(shown(BankFrame))*4+flag(shown(TradeFrame))*16+flag(crafting())*64
    local happiness,food
    if class=="HUNTER" and S.readableCall(UnitExists,"pet")==true then
        -- Fall back per API only when absent. An unreadable answer stays unknown.
        local api=type(C_PetInfo)=="table" and C_PetInfo
        local getHappiness=api and api.GetPetHappiness
        happiness=uint(S.readableCall(type(getHappiness)=="function" and getHappiness or GetPetHappiness),3)
        food=S.readableCall(foodMask,api and api.GetPetFoodTypes)
    end
    if flags==0 and not cache.known and not happiness and not food then return end
    local rows=cache.rows
    if 40+#rows>budget then rows="" end
    local body=S.bytes(flags,1)..cache.payload..S.bytes(happiness or 0,1)..S.bytes(food or 0,1)
        ..S.bytes(math.floor((now-cache.at)*1000),2)..S.bytes(#rows/6,1)..rows
    A.publishedAt=now
    A.last=sparePage(tick,1,body)
    return A.last
end

-- Independent of the out-of-combat inventory. These two equipped slots can
-- warn about breakage during a fight when both ID and durability are public.
local emptyHand=string.rep("\0",9)
local function handRow(slot)
    local id=uint(S.readableCall(GetInventoryItemID,"player",slot),2147483647)
    if not id or id==0 then return end
    local ok,current,maximum=pcall(GetInventoryItemDurability,slot)
    if not ok or not uint(maximum,65535) or maximum==0 or not uint(current,maximum) then return end
    local flags=0
    if slot==17 then
        local instant=S.safeField(C_Item,"GetItemInfoInstant") or GetItemInfoInstant
        if type(instant)=="function" then
            local found,item,_,_,location=pcall(instant,id)
            if found and uint(item,2147483647)==id and not S.isSecret(location) and location=="INVTYPE_SHIELD" then flags=1 end
        end
    end
    return S.bytes(id,4)..S.bytes(current,2)..S.bytes(maximum,2)..S.bytes(flags,1)
end
function A.durabilityPacket(now,tick,budget)
    if budget<43 or type(now)~="number" then return end
    if hands.session~=S.setupSession then hands={session=S.setupSession} end
    if hands.tick==tick then
        if now==hands.at then return hands.last end
        return
    end
    if hands.nextAt and now<hands.nextAt then return end
    hands.tick,hands.at,hands.last,hands.nextAt=tick,now,nil,now+1
    if type(GetInventoryItemDurability)~="function" then return end
    local main,off=handRow(16),handRow(17)
    if not main and not off then return end
    hands.last=sparePage(tick,2,(main or emptyHand)..(off or emptyHand))
    return hands.last
end
