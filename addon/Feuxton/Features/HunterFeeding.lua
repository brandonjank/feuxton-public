-- Feed Pet is a player spell plus one verified food item. Only public,
-- out-of-combat observations may produce a current command.
local _,ns=...
local S,F=ns.state,{}
ns.features.HunterFeeding=F
local spell,effect,family=6991,1539,"Feuxton Feed Pet"

local function positive(v)
    return not S.isSecret(v) and type(v)=="number" and v>0 and v<2147483648 and v==math.floor(v)
end

local function hungryPet()
    local read=S.readableCall
    if read(InCombatLockdown)~=false or read(UnitAffectingCombat,"player")~=false
        or read(UnitExists,"pet")~=true or read(UnitAffectingCombat,"pet")~=false
        or read(UnitIsDeadOrGhost,"pet")~=false or read(UnitIsDeadOrGhost,"player")~=false then return end
    local api=type(C_PetInfo)=="table" and C_PetInfo
    if not api or type(api.CanPetEatItem)~="function" then return end
    local happiness=read(api.GetPetHappiness or GetPetHappiness)
    if happiness~=1 and happiness~=2 then return end
    local known=read(S.bookAPI.IsSpellKnown or IsSpellKnown,spell)
    if known~=true then return end
    return ns.features.PetSupport.identity(64)
end

local function feedingAbsent()
    local aura=type(C_UnitAuras)=="table" and C_UnitAuras.GetAuraDataByIndex
    if type(aura)~="function" then return false end
    for i=1,80 do
        local ok,value=pcall(aura,"pet",i,"HELPFUL")
        if not ok or S.isSecret(value) then return false end
        if value==nil then return true end
        local id=S.safeField(value,"spellId")
        if not positive(id) or id==effect or id==spell then return false end
    end
    return false -- an unterminated scan cannot prove the effect is absent
end

local function plain(item)
    -- Restrict this to unmodified ordinary food. Cooking buffs, bonus XP,
    -- dual food/drink effects and item text we cannot classify are excluded.
    local description=item.useDescription
    return type(description)=="string"
        and description:match("^Restores [%d,]+ health over %d+ sec%.%s+Must remain seated while eating%.$")
        and type(item.tooltipText)=="string" and not item.tooltipText:lower():find("well fed",1,true)
end

local function available(item)
    local field=S.safeField
    local get=type(C_Container)=="table" and C_Container.GetContainerItemInfo
    if type(get)~="function" then return false end
    for _,loc in ipairs(item.locations) do
        local info=S.readableCall(get,loc.bag,loc.slot)
        if field(info,"itemID")==item.itemID and field(info,"isLocked")==false
            and field(info,"quality")==1 and positive(field(info,"stackCount")) then return true end
    end
    return false
end

local function food()
    -- Consume the existing bounded rest catalog. Never enumerate bags, request
    -- tooltips or infer a diet from an English item name here.
    local C=ns.features.Consumables
    local R=C.rest
    local level=S.readableCall(UnitLevel,"pet")
    if not positive(level) or R.dirty or C.bagIndex.dirty or (R.locale~="enUS" and R.locale~="enGB") then return end
    local chosen,best
    for _,item in ipairs(R.items) do
        local id=item.itemID
        if positive(id) and R.present[id] and item.locations and #item.locations>0 and plain(item)
            and S.readableCall(C_PetInfo.CanPetEatItem,id)==true then
            local facts=C.publicItemFacts(id)
            local ilvl=facts and facts.itemLevel
            if positive(ilvl) and level-ilvl<30 and facts.classID==0 and facts.subclassID==5
                and (not best or ilvl>best) and available(item) then
                chosen,best=id,ilvl
            end
        end
    end
    return chosen
end

local requestedPet,requestedFood
function F.candidates(candidates)
    local identity=hungryPet()
    local id=identity and food()
    requestedPet,requestedFood=identity,id
    if id then
        candidates[#candidates+1]={id=spell,name="Feed Pet",managedName=family,unit="pet",hunterPet="feed",
            petIdentity=identity,feedItemID=id,explicit=true}
    end
    return candidates
end

function F.current(entry)
    return entry and entry.hunterPet=="feed" and entry.id==spell and entry.name=="Feed Pet"
        and positive(entry.feedItemID) and entry.petIdentity~=nil
        and ns.features.PetSupport.identity(64)==entry.petIdentity
end

function F.macro(candidate)
    if not F.current(candidate) then return nil end
    return "/cast [nocombat,@pet,exists,nodead] Feed Pet\n/use [nocombat,@pet,exists,nodead] item:"..candidate.feedItemID
end

local function ready()
    local api,read,field=S.spellAPI,S.readableCall,S.safeField
    local cd=read(api.GetSpellCooldown,spell)
    if field(cd,"isEnabled")~=true or field(cd,"duration")~=0
        or read(api.IsSpellUsable or IsUsableSpell,spell)~=true then return false end
    -- Feed Pet targets an item on some clients. A negative unit range blocks
    -- the offer. Without a unit range, the client validates the item cast.
    return read(api.IsSpellInRange,spell,"pet")~=false
end

function F.row()
    local M=S.managedSpells
    if not S.bindingsValid or M.deliveryClass~="HUNTER" then return end
    local identity=hungryPet()
    if not identity or not feedingAbsent() then return end
    local id=food()
    if not id then return end
    local entry=M.entries["HUNTER:"..family]
    if not entry or entry.petIdentity~=identity or entry.feedItemID~=id then
        -- Hunger and food changes need not fire a spellbook event. Ask the
        -- normal setup scheduler once per change. Never mutate bindings here.
        if requestedPet~=identity or requestedFood~=id then
            requestedPet,requestedFood=identity,id
            ns.markSetupDirty()
        end
        return
    end
    if not F.current(entry) or not M.current(entry) or not ready() then return end
    local key=S.compactBindingCode(entry.key)
    if not positive(key) then return end
    return {id=spell,slot=0,kind=5,key=key,ready=true,allowed=false,melee=false,identity=identity,off=0,on=0}
end
