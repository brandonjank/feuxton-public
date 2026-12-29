-- Shared delivery: current player bindings first, owned secure keys otherwise.
local _, ns = ...
local S = ns.state

-- Each spell family keeps one key for this addon session. Removed/conflicting
-- keys are never recycled for another spell: an older app reading cannot cast
-- a different ability. This pool is disjoint from recipient keys and excludes
-- common two-modifier letters even when WoW reports them as unassigned.
local banks=ns.wire.managedKeys
local M={entries={},reserved={},deliveries={},playerMappings={},nextSlot=200,revision=0,
    keys=banks.spell,extendedKeys=banks.spellOverflow,itemKeys=banks.recovery,
    divineShieldCancelFamily="Feuxton Remove Divine Shield"}
S.managedSpells=M
local actionTargetArcaneFamily="Feuxton Action Target Arcane Shot"
local combatBlessingSlots={
    ["paladin.blessingMight"]="Might",
    ["paladin.blessingWisdom"]="Wisdom",
    ["paladin.blessingKings"]="Kings",
}
local combatBlessingEntries={}
local function bindingAction(key,overrides)
    return S.readableCall(GetBindingAction,key,overrides)
end
local scanPlayerBindings,playerMappingCurrent,selectPlayerMapping

-- Use the learned rank for a managed recipient macro. An ordinary
-- action slot would silently redirect it to the selected enemy.
function S.pinnedMacroSpell(candidate,ranks)
    for rank,id in ipairs(ranks) do
        if id==candidate.id then
            local subtext=S.readableCall(S.spellAPI.GetSpellSubtext or GetSpellSubtext,id)
            if type(subtext)~="string" or subtext=="" then
                local locale=S.readableCall(GetLocale)
                if locale~="enUS" and locale~="enGB" then return end
                subtext="Rank "..rank
            end
            if #subtext>48 or subtext:find("[%c%[%]();]") or candidate.name:find("[%c%[%]();]") then return end
            return candidate.name.."("..subtext..")"
        end
    end
end
function S.hostileMouseoverCandidate(candidate,ranks,key,family)
    local spell=S.pinnedMacroSpell(candidate,ranks)
    if spell then
        return {id=candidate.id,name=candidate.name,abilityKey=key,unit="mouseover",managedName=family,
            combatMouseoverSpell=spell}
    end
end
function M.available()
    return type(SetOverrideBindingClick)=="function" and type(ClearOverrideBindings)=="function" and type(GetBindingAction)=="function"
end
function M.current(entry,petAction)
    return entry and entry.managed and entry.active and not entry.invalidated and entry.key
        and not ns.keyPolicy.managedReason(entry.key)
        and bindingAction(entry.key,false)=="" and bindingAction(entry.key,true)==entry.action
        and (not entry.petAbility and not entry.hunterPet or ns.features.PetSupport and ns.features.PetSupport.current(entry,petAction))
end
-- Auxiliary controls share the safe-key reservations without joining
-- class-spell refresh ownership. Each family allocates once per addon session;
-- a conflict pauses that control instead of lending its key to another action.
function M.auxiliaryCurrent(family,buttonName,key)
    local entry=M.auxiliary and M.auxiliary[family]
    return entry and entry.key==key and entry.buttonName==buttonName and M.reserved[key]==family and not ns.keyPolicy.managedReason(key)
        and bindingAction(key,false)=="" and bindingAction(key,true)==entry.action or false
end
local function freeAuxiliaryKey(pools,except)
    for _,keys in ipairs(pools or {banks.auxiliary}) do
        for _,key in ipairs(keys) do
            if key~=except and not M.reserved[key] and not ns.keyPolicy.managedReason(key)
                and bindingAction(key,false)=="" and bindingAction(key,true)=="" then return key end
        end
    end
end
-- Read-only capacity check. A proposed key is never proof of a binding.
-- claimAuxiliaryBinding must still obtain the actual override and verify it.
function M.previewAuxiliaryBinding(family,buttonName,pools,except)
    if not M.available() or S.readableCall(InCombatLockdown)~=false then return end
    local entry=M.auxiliary and M.auxiliary[family]
    if entry and entry.buttonName~=buttonName then return end
    if not entry or not entry.key then return freeAuxiliaryKey(pools,except) end
    local key=entry.key
    if key==except or M.reserved[key]~=family or ns.keyPolicy.managedReason(key)
        or bindingAction(key,false)~="" then return end
    local actual=bindingAction(key,true)
    if actual=="" or actual==entry.action then return key end
end
function M.claimAuxiliaryBinding(family,buttonName,pools)
    if not M.available() or S.readableCall(InCombatLockdown)~=false then return nil end
    M.auxiliary=M.auxiliary or {};local entry=M.auxiliary[family]
    if not entry then
        entry={owner=CreateFrame("Frame",nil,UIParent),buttonName=buttonName,action="CLICK "..buttonName..":LeftButton"};M.auxiliary[family]=entry
    end
    if not entry.key then
        entry.key=freeAuxiliaryKey(pools)
        if entry.key then M.reserved[entry.key]=family end
    end
    if not entry.key or entry.buttonName~=buttonName or ns.keyPolicy.managedReason(entry.key) or bindingAction(entry.key,false)~=""then return nil end
    local observed=bindingAction(entry.key,true)
    if observed==""then pcall(SetOverrideBindingClick,entry.owner,false,entry.key,entry.buttonName,"LeftButton")end
    return M.auxiliaryCurrent(family,buttonName,entry.key)and entry.key or nil
end
function S.mappingCurrent(mapping)
    if not mapping or mapping.invalidated then return false end
    if mapping.playerOwned then return playerMappingCurrent(mapping) end
    if mapping.managed then return M.current(mapping) and true or false end
    if mapping.specialIndex then return S.specialMappingCurrent(mapping) end
    local button=mapping.button
    return button and S.readableCall(button.IsVisible,button)==true and S.safeField(button,"action")==mapping.slot or false
end
function S.preferredMapping(mappings)
    local chosen
    for _,mapping in ipairs(mappings or {}) do
        if S.mappingCurrent(mapping) and (not chosen or mapping.playerOwned and not chosen.playerOwned or
            mapping.playerOwned==chosen.playerOwned and chosen.kind~="spell" and mapping.kind=="spell") then chosen=mapping end
    end
    return chosen
end
function M.deliveryCurrent(entry)
    return entry and (entry.playerOwned and playerMappingCurrent(entry) or not entry.playerOwned and M.current(entry)) and true or false
end
local function playerSelfTargetCurrent()
    local exists=S.readableCall(UnitExists,"target")
    return exists==false or exists==true and (S.readableCall(UnitIsUnit,"target","player")==true or S.readableCall(UnitCanAttack,"player","target")==true)
end
function M.delivery(class,family)
    local key=class..":"..family
    local chosen=M.deliveries[key]
    if M.deliveryCurrent(chosen) and (not chosen.playerContextSelf or playerSelfTargetCurrent()) then return chosen end
    local managed=M.entries[key]
    return M.current(managed) and managed or nil
end
function M.deliveryCode(class,family)
    if not S.bindingsValid then return 0 end
    local entry=M.delivery(class,family)
    return entry and S.compactBindingCode(entry.key) or 0
end
function S.actionTargetArcaneBinding()
    if not S.bindingsValid or M.deliveryClass~="HUNTER" then return nil end
    local entry=M.delivery("HUNTER",actionTargetArcaneFamily)
    if not entry or not entry.actionTargetArcane then return nil end
    return {key=entry.key,spellID=entry.id}
end
function M.combatBlessing(spec)
    if not S.bindingsValid or M.deliveryClass~="PALADIN" or not spec or
        S.readableCall(InCombatLockdown)~=true then return nil end
    local slot=combatBlessingSlots[spec.key]
    local entry=slot and combatBlessingEntries[slot]
    if not entry or not entry.id or entry.name~=spec.name then return nil end
    local player=entry.player
    if player and player.id==entry.id and playerMappingCurrent(player) then return player end
    if entry.key and M.auxiliaryCurrent(entry.family,entry.buttonName,entry.key) then return entry end
end
local function known(id)
    local value=S.readableCall(S.bookAPI.IsSpellKnown,id)
    if type(value)~="boolean" then value=S.readableCall(IsSpellKnown,id) end
    return value==true
end
local function actionTargetArcaneCandidate(candidates)
    local feature=ns.features.ActionTarget
    if not feature or not feature.pilotEnabled() then return nil end
    for _,candidate in ipairs(candidates) do
        if candidate.abilityKey=="hunter.arcaneShot" then
            local rank=S.readableCall(S.spellAPI.GetSpellSubtext or GetSpellSubtext,candidate.id)
            if type(rank)~="string" or rank=="" or #rank>48 or rank:find("[%c%[%]();]") or candidate.name:find("[%c%[%]();]") then return nil end
            return {id=candidate.id,name=candidate.name,abilityKey="hunter.actionTargetArcaneShot",unit="softenemy",
                managedName=actionTargetArcaneFamily,actionTargetSpell=candidate.name.."("..rank..")"}
        end
    end
end
function M.catalog()
    local class=S.readableCall(function() local _,key=UnitClass("player");return key end)
    local candidates,byName,rankedSpecs={},{},{}
    local function add(id,name,unit,explicit,startAttack,petAttack,managedName,spec)
        if S.isSecret(id) or type(id)~="number" or id<=0 or id>=2147483648 or id~=math.floor(id) or not known(id) then return end
        local info=S.readableCall(S.spellAPI.GetSpellInfo,id)
        name=S.safeField(info,"name") or name
        if S.isSecret(name) or type(name)~="string" or name=="" then return end
        if S.readableCall(S.spellAPI.IsSpellPassive or IsPassiveSpell,id)==true then return end
        if not spec and rankedSpecs[name] then
            spec=rankedSpecs[name];unit=spec.unit or unit
            -- Trial seals are explicitly discovered on zoning into
            -- Scholomance, never as a lower-rank generic book fallback.
            if spec.ossuary then return end
        end
        local family=managedName or name
        local existing=byName[family]
        -- Name resolution chooses the client's current learned rank, never a
        -- macro-selected rank or a guessed ordering of spell IDs.
        if not (spec and spec.pinnedSpellID) then
            local resolved=S.readableCall(S.spellAPI.GetSpellInfo,name)
            local current=S.safeField(resolved,"spellID")
            if type(current)=="number" and current>0 and known(current) and S.spellRankMatches(spec,current) then id=current end
        end
        if not S.spellRankMatches(spec,id) then return end
        if existing then
            if explicit then
                existing.unit=existing.friendly and "target" or unit;existing.id=id;existing.startAttack=startAttack;existing.petAttack=petAttack
                existing.explicit=true
                if spec then existing.abilityKey=spec.key end
            end
            return
        end
        local declaredHelpful=spec and (spec.healing==true or spec.support==true or spec.friendly==true) and spec.directSelf~=true and unit~="pet"
        local friendly=declaredHelpful or (class=="PALADIN" and (name=="Holy Light" or name=="Flash of Light" or name=="Blessing of Might" or name=="Blessing of Wisdom" or name=="Blessing of Kings" or name=="Blessing of Freedom")) or (class=="SHAMAN" and (name=="Healing Wave" or name=="Lesser Healing Wave" or name=="Riptide")) or (class=="DRUID" and name=="Healing Touch")
        local buff=spec and spec.buff==true or class=="PALADIN" and (name=="Blessing of Might" or name=="Blessing of Wisdom" or name=="Blessing of Kings")
        local entry={id=id,name=name,abilityKey=spec and spec.key,managedName=managedName,pinnedSpellID=spec and spec.pinnedSpellID,unit=friendly and "target" or unit,friendly=friendly,support=name=="Blessing of Freedom" or spec and spec.support==true,buff=buff,healing=friendly and not buff and name~="Blessing of Freedom",startAttack=startAttack,petAttack=petAttack,noToggle=spec and spec.noToggle,groundAtCursor=spec and spec.groundAtCursor,stopAttack=spec and spec.stopAttack,harmfulOnly=spec and spec.harmfulOnly};byName[family]=entry;candidates[#candidates+1]=entry
        entry.explicit=explicit
    end
    if class=="DRUID" then
        candidates[#candidates+1]={id=0,name="Feuxton Stop Casting",unit="player",stopCasting=true}
        candidates[#candidates+1]={id=0,name="Feuxton Cancel Form",unit="player",cancelForm=true}
        if ns.features.Consumables then candidates[#candidates+1]=ns.features.Consumables.candidate() end
    end
    local catalog=ns.classes[class]
    local specs=class=="HUNTER" and S.hunterSpecs or catalog and catalog.specs or {}
    local ossuary=class=="PALADIN" and catalog and catalog.inScholomance and catalog.inScholomance()
    -- Reserve an emergency pet key before optional spellbook utilities. Pet
    -- ranks belong to the current demon, not IsSpellKnown's player bank.
    if class=="WARLOCK" and ns.features.PetSupport and ns.features.PetSupport.abilityCandidate then
        local candidate=ns.features.PetSupport.abilityCandidate();if candidate then candidate.explicit=true;candidates[#candidates+1]=candidate;byName[candidate.name]=candidate end
    end
    for _,spec in ipairs(specs) do
        if spec.rankIDs then rankedSpecs[spec.name]=spec end
        if not spec.petAbility and not spec.passive and not spec.itemID and (not spec.ossuary or ossuary) then
            local info=S.readableCall(S.spellAPI.GetSpellInfo,spec.pinnedSpellID or spec.ossuary and spec.rankIDs[1] or spec.name)
            local unit=spec.unit or "target"
            add(spec.pinnedSpellID or S.safeField(info,"spellID"),spec.name,unit,true,spec.startAttack,spec.petAttack,spec.managedName,spec)
        end
    end
    if class=="HUNTER" then
        -- Revive is a player spell, bound while the pet is still alive. Pin
        -- the exact spell so a talent or similarly named utility cannot win.
        add(982,"Revive Pet","player",true,nil,nil,nil,{key="hunter.revivePet",pinnedSpellID=982,rankIDs={982}})
    end
    if catalog and catalog.extraCandidates then for _,candidate in ipairs(catalog.extraCandidates(candidates)) do candidate.explicit=true;candidates[#candidates+1]=candidate end end
    if ns.features.PetSupport and ns.features.PetSupport.candidate then
        local candidate=ns.features.PetSupport.candidate(class);if candidate then candidates[#candidates+1]=candidate end
    end
    -- Reserve the Warlock channel safety action before optional spellbook
    -- utilities can exhaust the finite, non-recycled managed-key pool.
    if class=="WARLOCK" then
        candidates[#candidates+1]={id=0,name="Feuxton Stop Casting",unit="player",stopCasting=true}
        if ns.features.Consumables then candidates[#candidates+1]=ns.features.Consumables.candidate() end
    end
    if class=="HUNTER" then for _,spec in ipairs(ns.playerBuffSpecs or {}) do add(spec.spellID,spec.name,"player",true) end end
    if ns.features.Racials then for _,spec in ipairs(ns.features.Racials.learned()) do
        -- Reserve the control break before optional spellbook utilities can
        -- exhaust the key pool. Druid already reserves all learned racials.
        if class=="DRUID" or spec.key=="racial.forsaken" then add(spec.id,spec.name,"player",true,nil,nil,nil,spec) end
    end end
    if class=="PALADIN" and ns.features.ControlEffects then
        local control=ns.features.ControlEffects
        local spec=control.freedom;local info=S.readableCall(S.spellAPI.GetSpellInfo,spec.name)
        add(S.safeField(info,"spellID"),spec.name,"target",true)
        if type(SecureHandlerWrapScript)=="function" then
            for _,hover in ipairs(control.mouseoverDispels or {})do
                add(hover.pinnedSpellID,hover.name,"mouseover",true,nil,nil,hover.managedName,hover)
                local entry=byName[hover.managedName]
                if entry then entry.mouseoverDispel=true end
            end
        end
    end
    local lines=S.readableCall(S.bookAPI.GetNumSpellBookSkillLines)
    local bank=type(Enum)=="table" and S.safeField(S.safeField(Enum,"SpellBookSpellBank"),"Player")
    if type(lines)=="number" and lines>=0 and lines<=64 and type(bank)=="number" then
        for line=1,lines do
            local info=S.readableCall(S.bookAPI.GetSpellBookSkillLineInfo,line)
            local offset,count=S.safeField(info,"itemIndexOffset"),S.safeField(info,"numSpellBookItems")
            -- General includes professions, racial/passive and utility entries.
            -- Explicit class catalog entries above still work in any tab.
            local className=S.readableCall(UnitClass,"player")
            if (line>1 or S.safeField(info,"name")==className) and type(offset)=="number" and offset>=0 and type(count)=="number" and count>=0 and count<=1024 then
                for index=1,count do
                    local item=S.readableCall(S.bookAPI.GetSpellBookItemInfo,offset+index,bank)
                    if S.safeField(item,"isPassive")~=true then add(S.safeField(item,"spellID"),S.safeField(item,"name"),"target",false) end
                end
            end
        end
    end
    if class=="PALADIN" or class=="SHAMAN" then candidates[#candidates+1]={id=0,name="Feuxton Stop Casting",unit="player",stopCasting=true}
        if class=="PALADIN" then
            candidates[#candidates+1]={id=0,name="Feuxton Remove Fury",unit="player",cancelFury=true}
            candidates[#candidates+1]={id=0,name="Feuxton Skull",unit="target",skull=true}
            local shield=byName["Divine Shield"]
            if shield and shield.abilityKey=="paladin.divineShield" then
                candidates[#candidates+1]={id=0,name=M.divineShieldCancelFamily,unit="player",cancelAura=shield.name}
            end
        end end
    if class~="DRUID" and ns.features.Racials then for _,spec in ipairs(ns.features.Racials.learned()) do add(spec.id,spec.name,"player",true,nil,nil,nil,spec) end end
    if class~="WARLOCK" and class~="DRUID" and ns.features.Consumables then candidates[#candidates+1]=ns.features.Consumables.candidate() end
    if ns.features.Bandages then local bandage=ns.features.Bandages.candidate();if bandage then candidates[#candidates+1]=bandage end end
    if ns.features.Potions then for _,potion in ipairs(ns.features.Potions.candidates())do candidates[#candidates+1]=potion end end
    if ns.features.Trinkets then for _,trinket in ipairs(ns.features.Trinkets.candidates())do candidates[#candidates+1]=trinket end end
    if class=="HUNTER" then
        local arcane=actionTargetArcaneCandidate(candidates)
        if arcane then candidates[#candidates+1]=arcane end
    end
    -- The regular Consecration family keeps the player's highest-rank key.
    -- Separate, pinned families can never be repointed at a different rank.
    if class=="PALADIN" and byName.Consecration then
        for _,id in ipairs({26573,20116}) do
            if byName.Consecration.id~=id and S.safeField(S.readableCall(S.spellAPI.GetSpellInfo,id),"name")=="Consecration" then
                add(id,"Consecration","player",true,nil,nil,"Consecration:"..id,
                    {key="paladin.consecration",pinnedSpellID=id})
            end
        end
    end
    return candidates,class
end
local function freeManagedKey(pool)
    for _,key in ipairs(pool)do
        if not M.reserved[key]and not ns.keyPolicy.managedReason(key)and bindingAction(key,false)==""and bindingAction(key,true)==""then return key end
    end
end
local function fallbackKeys(candidate)
    return candidate.itemID~=nil or candidate.stopCasting or candidate.cancelForm or candidate.cancelFury or candidate.cancelAura or candidate.skull or candidate.petCommand or candidate.petFollow
end
local paladinSelfSeals={
    ["paladin.sealCommand"]=true,["paladin.sealRighteousness"]=true,
    ["paladin.sealCrusader"]=true,["paladin.sealFury"]=true,["paladin.sealWisdom"]=true,
    ["paladin.sealJustice"]=true,["paladin.sealLight"]=true,
}
local function isSelfSeal(candidate)
    return candidate.unit=="player" and paladinSelfSeals[candidate.abilityKey]==true
end
local function isSelfBulwark(candidate)
    return candidate.unit=="player" and candidate.abilityKey=="paladin.templarsBulwark"
end
local function damageRacial(candidate)
    return candidate.abilityKey=="racial.bloodFury" or candidate.abilityKey=="racial.berserking"
end
local directPlayerActions={
    ["paladin.holyShield"]=true,["paladin.holyWrath"]=true,
    ["paladin.righteousFury"]=true,["paladin.devotionAura"]=true,["paladin.retributionAura"]=true,
    ["paladin.divineProtection"]=true,["paladin.divineShield"]=true,
    ["warrior.battleShout"]=true,["warrior.bloodrage"]=true,["warrior.shieldBlock"]=true,
    ["warrior.berserkerRage"]=true,
    ["warrior.demoralizingShout"]=true,["warrior.thunderClap"]=true,["warrior.whirlwind"]=true,
    ["warrior.battleStance"]=true,["warrior.defensiveStance"]=true,["warrior.berserkerStance"]=true,
    ["racial.forsaken"]=true,["racial.cannibalize"]=true,
}
local recipientSelfActions={["paladin.blessingProtection"]=true,["paladin.layHands"]=true,["paladin.cleanse"]=true}
local function playerHelpfulButtonEligible(mapping)
    local healing=ns.features.Healing
    return healing and healing.playerHelpfulButtonEligible and healing.playerHelpfulButtonEligible(mapping)==true
end
local function availableManagedKey(candidate,player)
    -- Only HHK2 and DBM1 carry these extra chords. Both use compact codes.
    -- Keep the optional Balance buttons out of the regular rotation, party
    -- and recovery pools, even if the two new keys are both in use.
    local ability=candidate.abilityKey
    if candidate.groundAtPlayerSpell and ability=="druid.playerHurricane" then
        return freeManagedKey(banks.playerGround)
    end
    if candidate.combatMouseoverSpell and (ability=="druid.mouseoverInsectSwarm" or ability=="druid.mouseoverMoonfire") then
        return freeManagedKey(banks.compactSpell)
    end
    -- A high function key can bind successfully without reaching WoW.
    -- In LBRS, both pinned Consecration ranks timed out on Shift+F19/F20.
    -- Exact player rank matches still win when choosing the delivery.
    -- A spec swap can leave only high function keys in the primary bank.
    -- Swift and Hammer of Wrath have both timed out on those shortcuts.
    if candidate.hunterPet or candidate.abilityKey=="paladin.swiftJudgement" or candidate.abilityKey=="paladin.hammerWrath"
        or (candidate.abilityKey=="paladin.consecration" and candidate.pinnedSpellID==candidate.id) then
        return freeManagedKey(M.extendedKeys) or freeManagedKey(M.keys)
    end
    -- Learnable utilities can use spare spell keys, while late-learned class
    -- actions and emergency commands keep a separate source of capacity.
    -- Optional aura cancellation must leave the bounded recovery bank to
    -- existing safety controls and items.
    if candidate.cancelAura or candidate.mouseoverDispel then return freeManagedKey(M.extendedKeys) or freeManagedKey(M.keys) end
    local recovery=fallbackKeys(candidate)
    local key=(recovery and freeManagedKey(M.itemKeys)) or freeManagedKey(M.keys)
    -- A spec change can leave an otherwise valid new override on F13-F24.
    -- WoW never reported the Seal of Command click on Shift+F15 or Shift+F23.
    -- Keep the usual first choices. Only use an already eligible spare for
    -- late class actions or direct Paladin spells with known delivery risks.
    -- A native conditional self route already has a primary key. Keep its
    -- managed standby in the normal pool so it cannot displace a primary.
    local high=key and (tonumber(key:match("%-F(%d+)$")) or 0)>12
    -- A late Ret switch can exhaust every ordinary and overflow key.
    -- Preserve existing assignments and use a spare before F13-F24.
    if not player and (high or not key) and (ability=="paladin.repentance" or ability=="paladin.mouseoverRepentance") then
        return freeManagedKey(M.extendedKeys) or freeManagedKey(banks.compactSpell) or key
    end
    if not player and high then
        local lateClass=candidate.explicit and M.revision>0 and ability and not ability:match("^racial%.")
        if lateClass or isSelfSeal(candidate) or ability=="paladin.cleanse" or ability=="paladin.purify"
            or ability=="paladin.holyStrike" or ability=="paladin.autoAttack"
            or candidate.unit=="player" and (damageRacial(candidate) or S.isPlayerAspectSpell and S.isPlayerAspectSpell(candidate.id)) then
            return freeManagedKey(M.extendedKeys) or key
        end
    end
    return key or ((candidate.explicit or recovery) and freeManagedKey(M.extendedKeys))
        or nil
end
local function allocationOrder(candidates)
    local ordered,ordinary,optionalPet={},{},{}
    for _,candidate in ipairs(candidates) do
        local key=candidate.abilityKey
        local priority=fallbackKeys(candidate) or candidate.petAbility or isSelfSeal(candidate) or isSelfBulwark(candidate) or candidate.support
            or key=="racial.forsaken" or key=="paladin.holyWrath" or key=="paladin.holyShock" or key=="paladin.swiftJudgement" or key=="paladin.hammerWrath"
        local queue=candidate.hunterPet and optionalPet or priority and ordered or ordinary
        queue[#queue+1]=candidate
    end
    for _,candidate in ipairs(ordinary) do ordered[#ordered+1]=candidate end
    for _,candidate in ipairs(optionalPet) do ordered[#ordered+1]=candidate end
    return ordered
end
local function combatBlessingPlayer(entry)
    for _,mapping in ipairs(M.playerMappings) do
        if mapping.id==entry.id and mapping.kind=="macro candidate" then
            -- A stock helpful button follows the live target at the instant
            -- of the click. Only an explicit self-only macro can replace this
            -- dedicated path, even when the sampled target is hostile.
            local player={}
            for key,value in pairs(mapping) do player[key]=value end
            player.unit="player";player.playerDirectSelf=true
            player.selfMacroSpell=entry.name;player.selfMacroTarget="explicit-self"
            if playerMappingCurrent(player) then return player end
        end
    end
end
local function armCombatBlessing(entry,candidate)
    local button=entry.button
    if not button then
        button=CreateFrame("Button",entry.buttonName,UIParent,"SecureActionButtonTemplate,SecureHandlerBaseTemplate")
        entry.button=button
        button:SetSize(1,1);button:SetPoint("TOPLEFT",UIParent,"TOPLEFT",-10000,10000);button:SetAlpha(0)
        button:RegisterForClicks("AnyDown","AnyUp");button:SetAttribute("useOnKeyDown",true)
        button:SetAttribute("checkselfcast",false);button:SetAttribute("checkfocuscast",false);button:SetAttribute("checkmouseovercast",false)
        button:SetAttribute("unit","player")
    end
    if not entry.secure then
        SecureHandlerWrapScript(button,"OnClick",button,[[
            local allowed = self:GetAttribute("hh-combat-blessing") and SecureCmdOptionParse("[combat,@player,help,nodead]1;0") == "1"
            self:SetAttribute("type",allowed and "spell" or nil)
        ]])
        entry.secure=true
        local spec={buff=true,directSelf=true,abilityKey=candidate.abilityKey,name=candidate.name}
        button:SetScript("PreClick",function(self,_,down)
            local healing=ns.features.Healing
            if healing and entry.key and M.auxiliaryCurrent(entry.family,entry.buttonName,entry.key) and
                S.readableCall(InCombatLockdown)==true then healing.track(self,spec,down) end
        end)
    end
    button:SetAttribute("spell",candidate.id)
    button.hhSpellID=candidate.id
    local key=M.claimAuxiliaryBinding(entry.family,entry.buttonName)
    button:SetAttribute("hh-combat-blessing",key~=nil)
    return key
end
local function refreshCombatBlessings(candidates,class)
    -- A retired chord stays reserved to its original alias. Do not leave an
    -- old secure rank armed after it disappears or a player binding takes over.
    for _,entry in pairs(combatBlessingEntries) do
        entry.id=nil;entry.key=nil;entry.player=nil
        if entry.button then
            entry.button:SetAttribute("hh-combat-blessing",false)
            entry.button:SetAttribute("type",nil)
        end
    end
    if class~="PALADIN" then return end
    local catalog=ns.buffCatalog and ns.buffCatalog.byAbility
    if not catalog then return end
    for _,candidate in ipairs(candidates) do
        local slot=combatBlessingSlots[candidate.abilityKey]
        local effect=slot and catalog[candidate.abilityKey]
        local exact=false
        for _,id in ipairs(effect and effect.spellIDs or {}) do
            if id==candidate.id then exact=true;break end
        end
        if exact then
            local entry=combatBlessingEntries[slot]
            if not entry then
                entry={family="paladin.combatSelfBlessing."..slot,buttonName="FeuxtonCombatSelfBlessing"..slot,managed=true,unit="player"}
                combatBlessingEntries[slot]=entry
            end
            entry.id=candidate.id;entry.name=candidate.name
            entry.player=combatBlessingPlayer(entry)
            if not entry.player and type(SecureHandlerWrapScript)=="function" then
                local ok,key=pcall(armCombatBlessing,entry,candidate)
                if ok then entry.key=key end
            end
        end
    end
end
function M.refresh()
    if not M.available() or S.readableCall(InCombatLockdown)~=false or M.refreshing then return false end
    M.refreshing=true
    if not M.owner then M.owner=CreateFrame("Frame",nil,UIParent) end
    local candidates,class=M.catalog()
    local signature={class or ""};local selected={}
    for _,candidate in ipairs(candidates) do
        local family=class..":"..(candidate.managedName or candidate.name)
        local player=selectPlayerMapping(candidate,M.playerMappings,class);selected[family]=player
        if candidate.groundAtPlayerSpell then signature[#signature+1]="ground:"..candidate.groundAtPlayerSpell end
        if candidate.feedItemID then signature[#signature+1]="feed:"..candidate.feedItemID end
        signature[#signature+1]=(candidate.managedName or candidate.name)..":"..candidate.id..":"..candidate.unit..":"..tostring(candidate.startAttack==true)..":"..tostring(candidate.petAttack==true)..":"..tostring(candidate.petCommand==true)..":"..tostring(candidate.petFollow==true)..":"..tostring(candidate.itemID or 0)..":"..tostring(candidate.cancelForm==true)..":"..tostring(candidate.noToggle==true)..":"..tostring(candidate.groundAtCursor==true)..":"..tostring(candidate.stopAttack==true)..":"..tostring(candidate.harmfulOnly==true)..":"..tostring(candidate.petActionSlot or 0)..":"..(candidate.petIdentity or "")..":"..(candidate.cancelAura or "")..":"..(candidate.combatMouseoverSpell or "")..":"..(player and (player.action..":"..player.slot..":"..player.id..":"..player.key..":"..player.kind) or "managed")
    end
    signature=table.concat(signature,"|")
    local changed=signature~=M.signature
    local retry=M.retry
    M.retry=false
    if retry and not changed then
        for _,candidate in ipairs(candidates)do
            local family=class..":"..(candidate.managedName or candidate.name);local entry=M.entries[family]
            if (not selected[family] or selected[family].playerContextSelf) and entry and not entry.active then
                -- Keep watching for a newly free shortcut without clearing
                -- every working binding while the bounded pool is full.
                if entry.key or availableManagedKey(candidate,selected[family])then changed=true;break end
                M.retry=true
            end
        end
    end
    for _,entry in pairs(M.entries) do if entry.active and not M.current(entry) then changed=true end end
    if changed then
        ClearOverrideBindings(M.owner)
        for _,entry in pairs(M.entries) do entry.active=false;entry.button:SetAttribute("type",nil) end
        M.deliveries={}
        for _,candidate in ipairs(allocationOrder(candidates)) do
            local family=class..":"..(candidate.managedName or candidate.name)
            local entry=M.entries[family]
            local player=selected[family]
            if player and not player.playerContextSelf then
                -- Keep any old secure key quarantined for this same family.
                -- Never reserve a second key, or lend its retired key elsewhere.
                M.deliveries[family]=player
            else
            if not entry and M.nextSlot<400 then
                local name="FeuxtonClassSpell"..M.nextSlot
                local button=CreateFrame("Button",name,UIParent,"SecureActionButtonTemplate,SecureHandlerBaseTemplate")
                button:SetSize(1,1);button:SetPoint("TOPLEFT",UIParent,"TOPLEFT",-10000,10000);button:SetAlpha(0)
                button:RegisterForClicks("AnyDown","AnyUp");button:SetAttribute("useOnKeyDown",true)
                button:SetAttribute("checkselfcast",false);button:SetAttribute("checkfocuscast",false);button:SetAttribute("checkmouseovercast",false)
                entry={managed=true,kind="spell",slot=M.nextSlot,button=button,action="CLICK "..name..":LeftButton",buttonName=name}
                M.nextSlot=M.nextSlot+1;M.entries[family]=entry
            end
            if entry then
                if entry.key and (ns.keyPolicy.managedReason(entry.key) or bindingAction(entry.key,false)~="" or bindingAction(entry.key,true)~="") then entry.key=nil end
                if not entry.key then
                    entry.key=availableManagedKey(candidate,player)
                    if entry.key then M.reserved[entry.key]=family end
                end
                entry.id=candidate.id;entry.spellID=candidate.id;entry.name=candidate.name;entry.unit=candidate.unit;entry.invalidated=nil;entry.stopAttack=candidate.stopAttack;entry.startAttack=candidate.startAttack;entry.stopCasting=candidate.stopCasting;entry.cancelForm=candidate.cancelForm;entry.cancelFury=candidate.cancelFury;entry.petAttack=candidate.petAttack;entry.friendly=candidate.friendly;entry.itemID=candidate.itemID;entry.skull=candidate.skull;entry.petCommand=candidate.petCommand
                entry.petAbility=candidate.petAbility;entry.petActionSlot=candidate.petActionSlot;entry.petIdentity=candidate.petIdentity
                entry.hunterPet=candidate.hunterPet
                entry.feedItemID=candidate.feedItemID
                entry.petFollow=candidate.petFollow
                entry.harmfulOnly=candidate.harmfulOnly
                entry.groundAtPlayerSpell=candidate.groundAtPlayerSpell
                entry.combatMouseoverKey=candidate.combatMouseoverSpell and candidate.abilityKey or nil
                entry.actionTargetArcane=candidate.actionTargetSpell~=nil
                entry.mouseoverDispel=candidate.mouseoverDispel==true
                entry.button:SetAttribute("item",candidate.itemID and candidate.itemID>0 and "item:"..candidate.itemID or nil)
                local cancelAura=candidate.cancelAura
                entry.cancelAura=candidate.cancelAura
                entry.button:SetAttribute("spell",cancelAura or candidate.id>0 and candidate.id or nil);entry.button:SetAttribute("unit",candidate.unit)
                -- One secure click commands the pet before the attack. This
                -- also covers target changes while Mark is rate-limited; the
                -- app never waits for pet arrival or a separate pet receipt.
                -- The player may enter combat after the desktop's last observation.
                local macro=candidate.cancelFury and "/stopmacro [combat]\n/cancelaura [nocombat] Righteous Fury"
                    or candidate.petCommand and "/petattack [@target,harm,nodead]"
                    or candidate.petFollow and "/petfollow"
                    or candidate.hunterPet and ns.features.PetSupport.hunterMacro(candidate)
                    or candidate.actionTargetSpell and ("/stopmacro [@target,exists][nocombat]\n/cast [@softenemy,harm,nodead] "..candidate.actionTargetSpell)
                    or candidate.combatMouseoverSpell and ("/cast [combat,@mouseover,harm,nodead] "..candidate.combatMouseoverSpell)
                    or candidate.unit=="mouseover" and not candidate.mouseoverDispel and
                    (class=="WARLOCK" and ("/petattack [combat,@target,harm,nodead]\n/cast [combat,@mouseover,harm,nodead] "..candidate.name) or ("/cast [@mouseover,harm,nodead] "..candidate.name))
                    or candidate.stopAttack and ("/stopattack\n/cast [@target,harm,nodead] "..candidate.name)
                    or candidate.harmfulOnly and ("/cast [@target,harm,nodead] "..(candidate.noToggle and "!" or "")..candidate.name)
                    or candidate.stopCasting and "/stopcasting" or candidate.cancelForm and "/cancelform"
                    or candidate.noToggle and not candidate.startAttack and not candidate.petAttack and ("/cast !"..candidate.name)
                    or candidate.groundAtPlayerSpell and ("/cast [combat,@player] "..candidate.groundAtPlayerSpell)
                    or candidate.groundAtCursor and ("/cast [@cursor] "..candidate.name)
                    or candidate.startAttack and ((candidate.petAttack and "/petattack [@target,harm,nodead]\n" or "").."/startattack [harm,nodead]"..
                    (candidate.id~=6603 and "\n/cast [@target,harm,nodead] "..(candidate.noToggle and "!" or "")..candidate.name or ""))
                    or candidate.petAttack and ("/petattack [@target,harm,nodead]\n/cast [@target,harm,nodead] "..(candidate.noToggle and "!" or "")..candidate.name) or nil
                if class=="ROGUE" and candidate.abilityKey and candidate.abilityKey:sub(1,6)=="rogue." then
                    macro=ns.classes.ROGUE.guardedMacro(candidate.name,candidate.unit,candidate.startAttack)
                end
                entry.button:SetAttribute("macrotext",macro)
                if entry.key then
                    local ok=pcall(SetOverrideBindingClick,M.owner,false,entry.key,entry.buttonName,"LeftButton")
                    entry.active=ok and bindingAction(entry.key,false)=="" and bindingAction(entry.key,true)==entry.action
                end
                entry.button:SetAttribute("marker",candidate.skull and 8 or nil)
                entry.button:SetAttribute("action",candidate.skull and "set" or candidate.petAbility and candidate.petActionSlot or nil)
                entry.button:SetAttribute("type",entry.active and (candidate.petAbility and "pet" or candidate.skull and "raidtarget" or candidate.itemID and "item" or cancelAura and "cancelaura" or macro and "macro" or "spell") or nil)
                entry.button.hhSpellID=candidate.id
                entry.button.hhSelfFallback=candidate.friendly==true
                if entry.mouseoverDispel and not entry.mouseoverDispelHook then
                    SecureHandlerWrapScript(entry.button,"OnClick",entry.button,[[
                        local allowed = SecureCmdOptionParse("[@mouseover,help,nodead]mouseover") == "mouseover"
                        self:SetAttribute("type",allowed and "spell" or nil)
                    ]])
                    entry.mouseoverDispelHook=true
                end
                if candidate.skull and not entry.tankMarkHook then
                    entry.button:HookScript("PreClick",function(button,mouse,down)
                        local threat=ns.features.Threat
                        if threat then threat.clicked(down) end
                    end)
                    entry.tankMarkHook=true
                end
                if (candidate.friendly or candidate.name=="Lay on Hands") and not entry.recipientHook then
                    local spec={healing=candidate.healing or candidate.name=="Lay on Hands",support=candidate.support,buff=candidate.buff,abilityKey=candidate.abilityKey,name=candidate.name,directSelf=candidate.name=="Lay on Hands"}
                    entry.button:SetScript("PreClick",function(button,mouse,down) ns.features.Healing.track(button,spec,down) end)
                    if candidate.friendly then
                        entry.button:SetAttribute("hh-heal",candidate.healing==true or candidate.support==true)
                        SecureHandlerWrapScript(entry.button,"OnClick",entry.button,[[
                            local recipient = SecureCmdOptionParse("[@target,help,nodead]target;[@target,harm][noexists]player")
                            local allowed = recipient == "target" or recipient == "player"
                            if not self:GetAttribute("hh-heal") then allowed = allowed and SecureCmdOptionParse("[nocombat]1;0") == "1" end
                            self:SetAttribute("unit",allowed and recipient or "target")
                            self:SetAttribute("type",allowed and "spell" or nil)
                        ]])
                    end
                    entry.recipientHook=true
                end
                if not entry.active then M.retry=true end
            end
            M.deliveries[family]=player or entry
            end
        end
        M.signature=signature;M.revision=M.revision+1
    else
        -- Discovery creates new identity objects even when keys are unchanged.
        -- Never retain one invalidated by a preceding binding/macro event.
        for _,candidate in ipairs(candidates) do local family=class..":"..(candidate.managedName or candidate.name);M.deliveries[family]=selected[family] or M.entries[family] end
    end
    refreshCombatBlessings(candidates,class)
    M.deliveryCandidates=candidates;M.deliveryClass=class
    M.refreshing=false
    return true
end
function M.export(bindingTiles)
    local result={}
    for family,entry in pairs(M.deliveries) do
        if entry.playerContextSelf and not playerSelfTargetCurrent() then entry=M.entries[family] end
        local economy=family=="PALADIN:Consecration:26573" or family=="PALADIN:Consecration:20116"
        if entry and not economy and not entry.hunterPet and not entry.mouseoverDispel and not entry.actionTargetArcane and not entry.groundAtPlayerSpell and entry.id>0 and M.deliveryCurrent(entry) then result[#result+1]=entry end
    end
    table.sort(result,function(a,b) return a.slot<b.slot end)
    S.setupMappings=result
    for _,tile in ipairs(bindingTiles) do
        tile.mappings={}
        for _,entry in ipairs(result) do
            if not entry.combatMouseoverKey and (entry.id==tile.spellID or entry.name==(tile.spellName or tile.name)) then tile.mappings[#tile.mappings+1]=entry end
        end
        local chosen=S.preferredMapping(tile.mappings)
        tile.binding:SetText(chosen and chosen.key or "--")
    end
    local playerCount=0;for _,entry in ipairs(result)do if entry.playerOwned then playerCount=playerCount+1 end end
    S.bindingDiagnostics={"Class spell delivery: "..#result.." / revision "..M.revision.."; "..playerCount.." current player bindings"}
end

-- Compatibility discovery for clients without the managed binding API.
-- It reads existing bars/macros without editing them; the supported client
-- takes the managed path above and never enters this scanner.
S.buttonGroups = {
    { "ActionButton", "ACTIONBUTTON" },
    { "MultiBarBottomLeftButton", "MULTIACTIONBAR1BUTTON" },
    { "MultiBarBottomRightButton", "MULTIACTIONBAR2BUTTON" },
    { "MultiBarRightButton", "MULTIACTIONBAR3BUTTON" },
    { "MultiBarLeftButton", "MULTIACTIONBAR4BUTTON" },
    { "MultiBar5Button", "MULTIACTIONBAR5BUTTON" },
    { "MultiBar6Button", "MULTIACTIONBAR6BUTTON" },
    { "MultiBar7Button", "MULTIACTIONBAR7BUTTON" },
}
S.bindingDiagnostics = {}
S.setupMappings = {}
-- Retail special actions (auras/stances/forms) have their own indices, not
-- GetActionInfo slots. Only use a public spell identity from that index.
function S.specialActionSpell(index)
    if type(index)~="number" or index<1 or index>10 or index~=math.floor(index) or type(GetShapeshiftFormInfo)~="function" then return nil end
    local ok,texture,active,castable,id=pcall(GetShapeshiftFormInfo,index)
    if not ok or S.isSecret(id) or type(id)~="number" or id<=0 or id>=2147483648 or id~=math.floor(id) then return nil end
    return id
end
function S.specialMappingCurrent(mapping)
    return not mapping.specialIndex or S.specialActionSpell(mapping.specialIndex)==mapping.id
end
local function playerKey(key,action)
    key=ns.keyPolicy.canonical(key)
    if not key or ns.keyPolicy.reason(key) or S.compactBindingCode(key)==0 then return nil end
    -- A visible action and a saved base binding do not prove who receives the
    -- key: another addon may currently own its override.
    if bindingAction(key,false)~=action or bindingAction(key,true)~=action then return nil end
    return key
end
local function playerKeys(action)
    local ok,first,second=pcall(GetBindingKey or function() end,action)
    if not ok then return nil end
    first=not S.isSecret(first) and playerKey(first,action) or nil
    second=not S.isSecret(second) and playerKey(second,action) or nil
    return first or second,first and second or nil
end
function M.petActionKey(slot)
    return playerKeys("BONUSACTIONBUTTON"..slot)
end
local function exactActionSlot(slot,expected,id,name)
    if not slot or slot<=0 then return false end
    local ok,kind,value=pcall(GetActionInfo or function() end,slot)
    return ok and not S.isSecret(kind) and kind==expected and not S.isSecret(value)
        and (value==id or name~=nil and value==name)
end
local function exactActionBindingCurrent(route,kind,id,name)
    if not route or playerKey(route.key,route.action)~=route.key then return false end
    local button=route.button
    return button and S.readableCall(button.IsVisible,button)==true and S.safeField(button,"action")==route.slot
        and exactActionSlot(route.slot,kind,id,name) or false
end
local function findExactActionBinding(kind,id,name)
    for _,group in ipairs(S.buttonGroups) do
        for index=1,12 do
            local buttonName=group[1]..index;local button=_G[buttonName]
            if button and S.readableCall(button.IsVisible,button)==true then
                local slot=S.setupNumber(S.safeField(button,"action"))
                if exactActionSlot(slot,kind,id,name) then
                    local action=S.safeField(button,"bindingAction")
                    if type(action)~="string" or action=="" then action=group[2]..index end
                    local key=playerKeys(action)
                    if not key then action="CLICK "..buttonName..":LeftButton";key=playerKeys(action) end
                    if key then return {key=key,action=action,slot=slot,button=button} end
                end
            end
        end
    end
end
function M.equipmentSetBindingCurrent(route,id,name)return exactActionBindingCurrent(route,"equipmentset",id,name)end
function M.findEquipmentSetBinding(id,name)return findExactActionBinding("equipmentset",id,name)end
function M.trinketBindingCurrent(route,id)return exactActionBindingCurrent(route,"item",id)end
function M.findTrinketBinding(id)return findExactActionBinding("item",id)end
local function actionSpell(slot,kind,actionID)
    local api=type(C_ActionBar)=="table" and C_ActionBar.GetSpell
    local resolved=type(api)=="function" and S.readableCall(api,slot) or nil
    if kind=="spell" then
        local id=type(resolved)=="number" and resolved>0 and resolved or actionID
        return S.setupNumber(id),"spell"
    end
    if kind=="macro" and type(GetMacroSpell)=="function" then
        local ok,first,_,third=pcall(GetMacroSpell,actionID)
        if not ok then return nil end
        local id=not S.isSecret(first) and type(first)=="number" and first or not S.isSecret(third) and type(third)=="number" and third or nil
        if type(resolved)=="number" and resolved>0 and resolved~=id then return nil end
        return S.setupNumber(id),"macro candidate"
    end
end
local function macroTargetsSelected(id)
    local body=S.readableCall(GetMacroBody,id)
    if type(body)~="string" or body=="" then return false end
    body=body:lower()
    -- Authorization is unchanged. These are delivery/identity constraints, not
    -- a macro approval gate or an attempt to interpret a rotation language.
    for unit in body:gmatch("@([%w_]+)")do if unit~="target" then return false end end
    for unit in body:gmatch("target%s*=%s*([%w_]+)")do if unit~="target" then return false end end
    -- Sending the selected chord changes its modifiers/button conditions.
    -- The spell reported before that input cannot certify the resulting branch.
    for conditions in body:gmatch("%[([^%]]*)%]")do for condition in conditions:gmatch("[^,]+")do
        local token=condition:match("^%s*([%a]+)")
        if token=="mod" or token=="modifier" or token=="nomod" or token=="nomodifier" or token=="button" or token=="btn" or token=="nobutton" or token=="nobtn" then return false end
    end end
    for line in (body.."\n"):gmatch("([^\n]*)\n")do
        local command=line:match("^%s*/([%a]+)")
        if command and (command:match("^target") or command=="assist" or command=="focus" or command=="click" or command=="castsequence" or command=="castrandom") then return false end
    end
    return true
end
local function exactCastMacro(id,name,target)
    local body=S.readableCall(GetMacroBody,id)
    if type(body)~="string" or #body>255 then return false end
    local matched=false
    for line in (body:lower().."\n"):gmatch("([^\n]*)\n")do
        line=line:match("^%s*(.-)%s*$")
        if line~="" and line:sub(1,1)~="#" then
            local cast=line:match("^/cast%s+(.+)$")
            if not cast or matched then return false end
            if target=="hostile" then
                local conditions,spell=cast:match("^%[([^%]]+)%]%s*(.+)$")
                if not conditions or not spell then return false end
                local target,harm,nodead
                for part in (conditions..","):gmatch("([^,]*),") do
                    part=part:match("^%s*(.-)%s*$")
                    if not target and (part=="@target" or part:match("^target%s*=%s*target$")) then target=true
                    elseif not harm and part=="harm" then harm=true
                    elseif not nodead and part=="nodead" then nodead=true
                    else return false end
                end
                if not (target and harm and nodead) then return false end
                cast=spell
            elseif target~="plain" then
                local selfCast=cast:match("^%[%s*@player%s*%]%s*(.+)$") or cast:match("^%[%s*target%s*=%s*player%s*%]%s*(.+)$")
                if target=="explicit-self" and not selfCast then return false end
                cast=selfCast or cast
            end
            cast=cast:match("^(.-)%s*%(%s*rank%s+[1-9]%d*%s*%)$") or cast
            if cast~=name:lower() then return false end
            matched=true
        end
    end
    return matched
end
local function playerFriendlyEligible(candidate,mapping)
    local healing=ns.features.Healing
    return healing and healing.playerBindingEligible and healing.playerBindingEligible(candidate,mapping)
end
playerMappingCurrent=function(mapping)
    if not mapping or not mapping.playerOwned or mapping.invalidated or playerKey(mapping.key,mapping.action)~=mapping.key then return false end
    if mapping.specialIndex then return S.specialMappingCurrent(mapping) end
    local button=mapping.button
    if not button or S.readableCall(button.IsVisible,button)~=true or S.safeField(button,"action")~=mapping.slot then return false end
    local ok,kind,id=pcall(GetActionInfo or function() end,mapping.slot)
    if not ok or S.isSecret(kind) or S.isSecret(id) or kind~=mapping.actionType or id~=mapping.actionID then return false end
    local spell=actionSpell(mapping.slot,kind,id)
    return spell~=nil and spell==mapping.id and (not mapping.selfMacroSpell or exactCastMacro(id,mapping.selfMacroSpell,mapping.selfMacroTarget))
        and (not mapping.hostileMacroSpell or exactCastMacro(id,mapping.hostileMacroSpell,"hostile"))
        and (not mapping.playerFriendly or playerFriendlyEligible(mapping.playerFriendlyCandidate,mapping))
        and (not mapping.playerContextSelf or playerHelpfulButtonEligible(mapping)) and true or false
end
-- A stance/form is a hint, not a page number. Manual paging can expose
-- several different pages in the same form. Remember only what the main
-- buttons actually showed and never reuse an invalidated delivery object.
local mainNames,formPages,activePage={},{},nil
for i=1,12 do mainNames[i]="ActionButton"..i end
local function currentForm()
    local index=S.readableCall(GetShapeshiftForm)
    if type(index)=="number" and index>=0 and index<=10 and index==math.floor(index) then return index end
end
local function buttonSlot(button) return button.action end
local function visibleSlot(button)
    if button and not S.isSecret(button) and S.readableCall(button.IsVisible,button)==true then
        local slot=S.readableCall(buttonSlot,button)
        if type(slot)=="number" and slot>0 and slot<math.huge and slot==math.floor(slot) then return slot end
    end
end
local function readMapping(button,name,group,index,slot,prior)
    if not slot then return end
    local ok,actionType,actionID=pcall(GetActionInfo,slot)
    if not ok or S.isSecret(actionType) or S.isSecret(actionID) or type(actionID)~="number" or actionID<=0 then return end
    local id,kind=actionSpell(slot,actionType,actionID)
    if not id or id<=0 then return end
    local action=S.safeField(button,"bindingAction")
    if type(action)~="string" or action=="" then action=group[2]..index end
    local key,key2=playerKeys(action)
    if not key then action="CLICK "..name..":LeftButton";key,key2=playerKeys(action) end
    if not key or action:match("^CLICK Feuxton") then return end
    -- Only reuse a plain spell after matching the current button, exact
    -- rank and both effective keys. A macro can change body under the same ID.
    if prior and actionType=="spell" and prior.actionType==actionType and prior.actionID==actionID and
        prior.button==button and prior.slot==slot and prior.id==id and prior.name and
        prior.action==action and prior.key==key and prior.key2==key2 then return prior end
    local info=S.readableCall(S.spellAPI.GetSpellInfo,id)
    return {playerOwned=true,id=id,spellID=id,name=S.safeField(info,"name"),slot=slot,key=key,key2=key2,kind=kind,
        action=action,button=button,actionType=actionType,actionID=actionID,
        selectedMacro=actionType~="macro" or macroTargetsSelected(actionID)}
end
scanPlayerBindings=function()
    local result={}
    local form=currentForm()
    local prior=form and formPages[form]
    local page={form=form,buttons={},slots={},spells={}}
    for _,group in ipairs(S.buttonGroups)do for index=1,12 do
        local main=group[1]=="ActionButton"
        local name=main and mainNames[index] or group[1]..index
        local button=_G[name]
        local slot=visibleSlot(button)
        local entry=readMapping(button,name,group,index,slot,main and prior and prior.spells[index])
        if main then
            page.buttons[index]=button
            page.slots[index]=slot
            if entry and entry.actionType=="spell" and form then
                -- Selection adds routing fields and invalidation flags. Keep
                -- the per-form template independent of that mutable lifetime.
                page.spells[index]=entry
                entry={}
                for key,value in pairs(page.spells[index]) do entry[key]=value end
            end
        end
        if entry then result[#result+1]=entry end
    end end
    local forms=S.readableCall(GetNumShapeshiftForms)
    if type(forms)=="number" and forms>0 and forms<=10 and forms==math.floor(forms) then
        local byID={}
        result.specialActionsByID=byID
        for index=1,forms do
            local id=S.specialActionSpell(index)
            if id then
                local action="SHAPESHIFTBUTTON"..index
                local key,key2=playerKeys(action)
                if key then
                    local info=S.readableCall(S.spellAPI.GetSpellInfo,id)
                    local mapping={playerOwned=true,id=id,spellID=id,name=S.safeField(info,"name"),slot=900+index,key=key,key2=key2,kind="spell",action=action,specialIndex=index}
                    result[#result+1]=mapping
                    byID[id]=byID[id] or mapping
                end
            end
        end
    end
    activePage=page
    return result
end

-- The page event can arrive before the new slots. Check once per HUD update
-- on both sides of combat, without scanning actions on an unchanged bar.
function S.refreshActionPage()
    if not activePage or M.refreshing then return end
    if activePage.form~=currentForm() then return S.discoverBindings() end
    for i=1,12 do
        local button=_G[mainNames[i]]
        if activePage.buttons[i]~=button or activePage.slots[i]~=visibleSlot(button) then
            return S.discoverBindings()
        end
    end
    -- A scan during the stance event may still show the previous page.
    -- Remember the latest page per form only after its slots have settled.
    if activePage.form then formPages[activePage.form]=activePage end
end
selectPlayerMapping=function(candidate,mappings,class)
    if not candidate or candidate.id<=0 or candidate.combatMouseoverSpell or candidate.groundAtPlayerSpell then return nil end
    -- A native action slot can page to Stealth before the desktop sees it.
    -- The guarded secure macro is the only supported Rogue rotation route.
    if class=="ROGUE" and candidate.abilityKey and candidate.abilityKey:sub(1,6)=="rogue." then return nil end
    if class=="HUNTER" and candidate.abilityKey=="hunter.revivePet" and candidate.id==982 or
        class=="WARRIOR" and candidate.abilityKey=="warrior.recklessSwings" and candidate.pinnedSpellID==candidate.id or
        class=="PALADIN" and candidate.abilityKey=="paladin.consecration" and candidate.pinnedSpellID==candidate.id then
        for _,mapping in ipairs(mappings or {}) do
            if mapping.id==candidate.id and mapping.actionType=="spell" and playerMappingCurrent(mapping) then
                mapping.unit=candidate.unit;mapping.abilityKey=candidate.abilityKey
                return mapping
            end
        end
        return nil
    end
    -- Paladin auras and Warrior stances use the special-action bar. Match
    -- the current spell identity and actual key even if the player remapped it.
    local special=(class=="PALADIN" or class=="WARRIOR") and mappings and mappings.specialActionsByID
    local aura=special and special[candidate.id]
    if aura and playerMappingCurrent(aura) then
        aura.unit="player";aura.abilityKey=candidate.abilityKey
        return aura
    end
    if candidate.friendly then
        -- Only the exact native routes that publish a recipient receipt can
        -- replace a secure helpful button.
        for _,mapping in ipairs(mappings or {}) do
            if mapping.id==candidate.id and mapping.actionType=="spell" then
                local preferred=mapping
                if not playerFriendlyEligible(candidate,mapping) and mapping.key2 then
                    preferred={playerOwned=true,id=mapping.id,spellID=mapping.spellID,name=mapping.name,slot=mapping.slot,key=mapping.key2,kind=mapping.kind,
                        action=mapping.action,button=mapping.button,actionType=mapping.actionType,actionID=mapping.actionID,invalidated=mapping.invalidated}
                end
                if playerFriendlyEligible(candidate,preferred) and playerMappingCurrent(preferred) then
                    preferred.playerFriendly=true;preferred.playerFriendlyCandidate=candidate
                    preferred.unit=candidate.unit;preferred.abilityKey=candidate.abilityKey
                    return preferred
                end
            end
        end
        return nil
    end
    -- An ordinary binding cannot replace extra secure macro actions.
    local selfAction=isSelfSeal(candidate) or isSelfBulwark(candidate) or candidate.unit=="player" and (directPlayerActions[candidate.abilityKey]==true or damageRacial(candidate))
    local recipientSelf=candidate.unit=="player" and recipientSelfActions[candidate.abilityKey]==true
    local explicitSelf=recipientSelf or candidate.unit=="player" and candidate.abilityKey=="paladin.purify"
    local wrath=candidate.abilityKey=="paladin.hammerWrath"
    local selfMacroTarget=explicitSelf and "explicit-self" or (isSelfSeal(candidate) or isSelfBulwark(candidate)) and "self"
    if (candidate.unit~="target" and not selfAction and not explicitSelf) or candidate.healing or candidate.support or candidate.buff or candidate.pinnedSpellID or candidate.managedName or
        candidate.itemID or candidate.startAttack and not wrath or candidate.petAttack or candidate.noToggle or candidate.groundAtCursor or candidate.groundAtPlayerSpell or candidate.stopAttack or candidate.petCommand or candidate.petAbility or candidate.petFollow then return nil end
    local chosen
    for _,mapping in ipairs(mappings or {})do
        if mapping.id==candidate.id and not mapping.specialIndex and playerMappingCurrent(mapping) and
            (not chosen or not recipientSelf and chosen.kind~="spell" and mapping.kind=="spell" or recipientSelf and chosen.playerContextSelf)then
            local targetMatches=not explicitSelf and not candidate.harmfulOnly and (not selfAction and not wrath and mapping.selectedMacro~=false or mapping.kind=="spell")
            local selfMatches=selfMacroTarget and mapping.kind=="macro candidate" and exactCastMacro(mapping.actionID,candidate.name,selfMacroTarget)
            local hostileMatches=candidate.harmfulOnly and mapping.kind=="macro candidate" and exactCastMacro(mapping.actionID,candidate.name,"hostile")
            local contextSelf=recipientSelf and mapping.kind=="spell" and playerHelpfulButtonEligible(mapping)
            local hunterMacro=class=="HUNTER" and mapping.kind=="macro candidate"
            local safeHunterMacro=hunterMacro and (exactCastMacro(mapping.actionID,candidate.name,"hostile") and "hostile"
                or exactCastMacro(mapping.actionID,candidate.name,"plain") and "plain")
            if (not hunterMacro or safeHunterMacro or selfMatches) and (targetMatches or selfMatches or hostileMatches or contextSelf and not chosen) then
                chosen=mapping
                chosen.selfMacroSpell=(selfMatches or safeHunterMacro) and candidate.name or nil
                chosen.selfMacroTarget=safeHunterMacro or selfMatches and selfMacroTarget or nil
                chosen.hostileMacroSpell=hostileMatches and candidate.name or nil
                chosen.playerContextSelf=contextSelf and true or nil
                chosen.playerDirectSelf=recipientSelf and (selfMatches or contextSelf) and true or nil
            end
        end
    end
    if chosen then chosen.unit=candidate.unit;chosen.abilityKey=candidate.abilityKey end
    return chosen
end
function M.invalidatePlayerMappings(kind,slot)
    -- Only an authoritative binding/macro/slot event revokes these identities
    -- in combat. Routine discovery requests cannot mutate or revoke them.
    for _,mapping in ipairs(M.playerMappings)do
        if (not kind or mapping.kind==kind) and (not slot or slot==0 or mapping.slot==slot)then mapping.invalidated=true end
    end
end
function S.discoverBindings()
    if M.refreshing then return end
    if ns.markSetupDirty then ns.markSetupDirty() end
    if S.readableCall(InCombatLockdown) ~= false then
        -- Public bars can page/rebind during combat. Refresh only their
        -- identity metadata against the last complete OOC candidate catalog;
        -- no spellbook scan, secure mutation or new key allocation occurs.
        local class=S.readableCall(function()local _,key=UnitClass("player");return key end)
        if not M.available()then return end
        if not M.deliveryCandidates or class~=M.deliveryClass then S.bindingsValid=false;return end
        M.invalidatePlayerMappings();M.playerMappings=scanPlayerBindings();M.deliveries={}
        for _,candidate in ipairs(M.deliveryCandidates)do
            local family=class..":"..(candidate.managedName or candidate.name)
            M.deliveries[family]=selectPlayerMapping(candidate,M.playerMappings,class)or M.entries[family]
        end
        for _,entry in pairs(combatBlessingEntries) do
            entry.player=class=="PALADIN" and entry.id and combatBlessingPlayer(entry) or nil
        end
        local tiles={};for _,tile in ipairs(S.tiles)do tiles[#tiles+1]=tile end;for _,tile in ipairs(ns.playerBuffSpecs or {})do tiles[#tiles+1]=tile end
        M.export(tiles);S.bindingsValid=true
        return
    end
    M.invalidatePlayerMappings()
    if ns.features.Consumables and ns.features.Consumables.refreshRestBindings then pcall(ns.features.Consumables.refreshRestBindings)end
    S.bindingsValid = false
    S.bindingDiagnostics = {}
    S.setupMappings = {}
    local bindingTiles={}
    for _,tile in ipairs(S.tiles) do bindingTiles[#bindingTiles+1]=tile end
    for _,tile in ipairs(ns.playerBuffSpecs or {}) do bindingTiles[#bindingTiles+1]=tile end
    for _, tile in ipairs(bindingTiles) do tile.mappings = {} end
    M.playerMappings=scanPlayerBindings()
    if M.available() then
        local ok,result=pcall(M.refresh)
        M.refreshing=false
        if not ok or not result then
            if M.owner then pcall(ClearOverrideBindings,M.owner) end
            for _,entry in pairs(M.entries) do entry.active=false end
            M.signature=nil;S.bindingDiagnostics={"Managed spell setup failed: "..S.describe(result)};return
        end
        M.export(bindingTiles);S.bindingsValid=true;return
    end
    local hunter=S.readableCall(function()local _,class=UnitClass("player");return class end)=="HUNTER"
    for _, group in ipairs(S.buttonGroups) do
        for index = 1, 12 do
            local button = _G[group[1] .. index]
            if button and S.readableCall(button.IsVisible, button) == true then
                local slot = button.action
                if not S.isSecret(slot) and type(slot) == "number" and type(GetActionInfo) == "function" then
                    local ok, actionType, actionID = pcall(GetActionInfo, slot)
                    if ok and not S.isSecret(actionType) and not S.isSecret(actionID) then
                        local mappedID, kind = nil, nil
                        local actionSpell = type(C_ActionBar) == "table" and S.readableCall(C_ActionBar.GetSpell, slot) or nil
                        if actionType == "spell" then
                            mappedID = type(actionSpell) == "number" and actionSpell > 0 and actionSpell or actionID
                            kind = "spell"
                        elseif not hunter and actionType == "macro" and type(GetMacroSpell) == "function" then
                            if type(actionSpell) == "number" and actionSpell > 0 then mappedID = actionSpell end
                            if not mappedID then
                                local macroOK, first, second, third = pcall(GetMacroSpell, actionID)
                                if macroOK then
                                    if not S.isSecret(first) and type(first) == "number" then mappedID = first end
                                    if not mappedID and not S.isSecret(third) and type(third) == "number" then mappedID = third end
                                end
                            end
                            kind = "macro candidate"
                        end
                        if type(mappedID) == "number" then
                            local mappedInfo = S.readableCall(S.spellAPI.GetSpellInfo, mappedID)
                            local mappedName = S.safeField(mappedInfo, "name")
                            local bindingAction = button.bindingAction
                            if S.isSecret(bindingAction) or type(bindingAction) ~= "string" then bindingAction = group[2] .. index end
                            local key = S.readableCall(GetBindingKey, bindingAction)
                            if not key then bindingAction = "CLICK " .. group[1] .. index .. ":LeftButton"; key = S.readableCall(GetBindingKey, bindingAction) end
                            local key2
                            if type(GetBindingKey) == "function" then
                                local keyOK, firstKey, secondKey = pcall(GetBindingKey, bindingAction)
                                if keyOK and not S.isSecret(secondKey) and type(secondKey)=="string" then key2=secondKey end
                            end
                            -- Internal native source only; setup/report serializers
                            -- explicitly select scalar fields and never send the frame.
                            S.setupMappings[#S.setupMappings+1] = {id=mappedID,name=mappedName,slot=slot,key=key,key2=key2,kind=kind,action=bindingAction,button=button}
                            S.bindingDiagnostics[#S.bindingDiagnostics + 1] = group[1] .. index .. " / slot " .. slot
                                .. " / " .. S.describe(actionType) .. " " .. S.describe(actionID)
                                .. " / " .. S.describe(mappedName) .. " / key " .. S.describe(key)
                            if type(key) == "string" then
                                for _, tile in ipairs(bindingTiles) do
                                    if tile.spellID == mappedID or (mappedName and tile.spellName == mappedName) then
                                        tile.mappings[#tile.mappings + 1] = { slot = slot, key = key, kind = kind, button = button, spellID = mappedID }
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    local forms=S.readableCall(GetNumShapeshiftForms)
    if type(forms)=="number" and forms>=0 and forms<=10 and forms==math.floor(forms) then
        for index=1,forms do
            local id=S.specialActionSpell(index)
            if id then
                local action="SHAPESHIFTBUTTON"..index
                local key=S.readableCall(GetBindingKey,action)
                local key2
                if type(GetBindingKey)=="function" then
                    local ok,first,second=pcall(GetBindingKey,action)
                    if ok and not S.isSecret(second) and type(second)=="string" then key2=second end
                end
                if type(key)~="string" or key=="" then key=key2;key2=nil end
                if type(key)=="string" and key~="" then
                    local info=S.readableCall(S.spellAPI.GetSpellInfo,id)
                    local name=S.safeField(info,"name")
                    -- 901..910 are transport identifiers for special indices.
                    -- They must never be passed to GetActionInfo/GetActionSpell.
                    S.setupMappings[#S.setupMappings+1]={id=id,name=name,slot=900+index,key=key,key2=key2,kind="spell",action=action,specialIndex=index}
                    S.bindingDiagnostics[#S.bindingDiagnostics+1]=action.." / spell "..id.." / key "..key
                end
            end
        end
    end
    for _, tile in ipairs(bindingTiles) do
        local mapping = tile.mappings[1]
        tile.binding:SetText(mapping and mapping.key or "--")
    end
    S.bindingsValid = true
end


-- Public spell identity of the same preferred visible mapping used by the fast link.
-- Macro-selected ranks can differ from the name-resolved spellbook rank.
function S.boundSpellIDForMapping(tile,chosen)
    if chosen and (chosen.managed or chosen.specialIndex) then return S.setupNumber(chosen.id) end
    local button=chosen and chosen.button
    local slot=button and S.setupNumber(button.action)
    if chosen and slot==chosen.slot and S.readableCall(button.IsVisible,button)==true then
        if S.isSecret(chosen.spellID) then return nil end
        if chosen.spellID==nil then return tile.spellID end
        return S.setupNumber(chosen.spellID)
    end
    return tile.spellID
end
function S.boundSpellID(tile)
    if not tile then return nil end
    local chosen=S.bindingsValid and S.preferredMapping(tile.mappings)
    return S.boundSpellIDForMapping(tile,chosen)
end

-- Persist only user exclusions; built-in shortcut families cannot be unblocked.
SLASH_FEUXTONKEYS1="/feuxtonkeys"
S.shortcutCommand=function(text)
    -- Chat pastes can retain code quotes, nonbreaking spaces or a full command.
    -- Normalize only presentation characters, never execute pasted Lua/text.
    text=type(text)=="string" and text or ""
    text=text:gsub("\194\160"," "):gsub("\226\128\175"," "):gsub("`","")
    text=text:match("^%s*(.-)%s*$")
    text=text:gsub("^/[Ff][Ee][Uu][Xx][Tt][Oo][Nn][Kk][Ee][Yy][Ss]%s+","")
    local action,key=text:match("^(%S+)%s*(.-)%s*$")
    action=action and action:lower() or "list"
    if action=="block" or action=="unblock" then
        if S.readableCall(InCombatLockdown)~=false then print("Feuxton: change shortcut exclusions outside combat.");return end
        key=ns.keyPolicy.canonical(key)
        if not key then print("Feuxton: use /feuxtonkeys block CTRL+ALT+SHIFT+G");return end
        if type(FeuxtonDB)~="table" then FeuxtonDB={} end
        if type(FeuxtonDB.keyBlacklist)~="table" then FeuxtonDB.keyBlacklist={} end
        FeuxtonDB.keyBlacklist[key]=action=="block" and true or nil
        M.retry=true
        S.discoverBindings()
        print("Feuxton: "..key.." / "..(ns.keyPolicy.reason(key) or "not excluded"));return
    end
    if action~="list" then print("Feuxton: unknown shortcut action '"..action.."'. Use /feuxtonkeys block KEY, unblock KEY, or list. Turn casting OFF before changing exclusions.");return end
    print("Feuxton: blocks two-modifier letter shortcuts, Windows keys and common system/app shortcuts. Turn casting OFF before edits.")
    local keys={}
    for key in pairs(ns.keyPolicy.defaults) do keys[#keys+1]=key end
    local custom=type(FeuxtonDB)=="table" and FeuxtonDB.keyBlacklist or {}
    for key in pairs(type(custom)=="table" and custom or {}) do if not ns.keyPolicy.defaults[key] then keys[#keys+1]=key end end
    table.sort(keys);for _,key in ipairs(keys) do print(key.." / "..ns.keyPolicy.reason(key)) end
end
SlashCmdList.FEUXTONKEYS=S.shortcutCommand
