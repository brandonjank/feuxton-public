-- Shared friendly-action delivery. Secure buttons are clicked by hardware keys;
-- ordinary Lua only configures them outside combat and reports public evidence.
local _, ns = ...
local F={cache={},revision=0}
ns.features.Healing=F
F.actions={{key="paladin.blessingMight",name="Blessing of Might",buff=true},{key="paladin.blessingWisdom",name="Blessing of Wisdom",buff=true},{key="paladin.blessingKings",name="Blessing of Kings",buff=true}}
if ns.classes.PALADIN then ns.classes.PALADIN.buffAbilityKeys={};for i,spec in ipairs(F.actions)do ns.classes.PALADIN.buffAbilityKeys[i]=spec.key end end
F.heal={key="paladin.holyLight",name="Holy Light",healing=true}
F.flashHeal={key="paladin.flashLight",name="Flash of Light",healing=true}
F.layHands={key="paladin.layHands",name="Lay on Hands",healing=true,directSelf=true}
-- Binding publication can include optional routine benefits without changing
-- the fixed native/healing roster slots.
function F.targetingSpecs()
    if F.druid then return ns.classes.DRUID.targetingSpecs end
    return F.deliverySpecs()
end
function F.buffSpecs()
    if F.druid then return ns.classes.DRUID.buffSpecs end
    return F.classKey=="PALADIN" and F.actions or {}
end
function F.deliverySpecs()
    if F.druid then return ns.classes.DRUID.healingSpecs end
    local specs={F.actions[1],F.actions[2],F.heal}
    if not F.shaman then specs[4]=F.actions[3];specs[5]=F.flashHeal end
    return specs
end
local paladinPlayerBindings={F.actions[1],F.actions[2],F.actions[3],F.heal,F.flashHeal}
local playerBindingByName={}
for _,spec in ipairs(paladinPlayerBindings) do playerBindingByName[spec.name]=spec end
local function playerBindingSpec(name)
    local control=ns.features.ControlEffects
    local freedom=control and control.freedom
    return playerBindingByName[name] or (freedom and freedom.name==name and freedom)
end
local function cvarBool(name)
    local S=ns.state;local api=type(C_CVar)=="table" and C_CVar or {}
    local setting=S.readableCall(api.GetCVarBool or GetCVarBool,name)
    if type(setting)=="boolean" then return setting end
    local raw=S.readableCall(api.GetCVar or GetCVar,name)
    if raw=="1" then return true end
    if raw=="0" then return false end
end
function F.playerHelpfulButtonEligible(mapping)
    if not mapping or not mapping.playerOwned or mapping.actionType~="spell" or mapping.kind~="spell" then return false end
    local key=mapping.key
    if type(key)~="string" or key:find("ALT-",1,true) or key:find("CTRL-",1,true) or key:find("SHIFT-",1,true) then return false end
    -- Native action-bar bindings may redirect before the client resolves the
    -- selected unit. Use only the same target/default-self behavior as our
    -- secure button; a plain key cannot trigger a configured modifier.
    local button=mapping.button
    if not button or type(button.GetAttribute)~="function" then return false end
    local ok,unit=pcall(button.GetAttribute,button,"unit")
    if not ok or ns.state.isSecret(unit) or (unit~=nil and unit~="target") or cvarBool("autoSelfCast")~=true then return false end
    local mouseover=cvarBool("enableMouseoverCast")
    if mouseover==false then return true end
    if mouseover~=true then return false end
    local modifier=ns.state.readableCall(GetModifiedClick,"MOUSEOVERCAST")
    return modifier=="ALT" or modifier=="CTRL" or modifier=="SHIFT"
end
function F.playerBindingEligible(candidate,mapping)
    return candidate and playerBindingSpec(candidate.name) and candidate.friendly and candidate.unit=="target" and mapping and mapping.id==candidate.id and F.playerHelpfulButtonEligible(mapping)
end
F.cancelFury={key="paladin.cancelRighteousFury",name="Righteous Fury",cancel=true}
-- Historical roster codes. Live recipient delivery comes from HHT5 bindings.
function F.key(code)
 local bank=code>=33 and 2 or 1;local i=code-(bank==2 and 32 or 0)
 if i<1 or i>31 then return nil end
 local punctuation={"-","=","[","]",";","'",",",".","/"}
 return (bank==1 and "ALT-CTRL-" or "CTRL-SHIFT-")..(i<=12 and "F"..i or i<=22 and tostring(i-13) or punctuation[i-22])
end
local meleeSpecs={[71]=true,[72]=true,[73]=true,[259]=true,[260]=true,[261]=true,[66]=true,[70]=true,[263]=true,[103]=true,[104]=true,[250]=true,[251]=true,[252]=true,[268]=true,[269]=true}
local function numeric(value) return value and value.status=="observed" and type(value.value)=="number" and value.value>0 and value.value<2147483648 and value.value==math.floor(value.value) and value.value or nil end
local function timeNow() local v=ns.features.GroupContext.read(GetTime,1);return v.status=="observed" and type(v.value)=="number" and v.value>=0 and v.value or nil end
local function publicTrace(value)
    if ns.state.isSecret(value) then return {status="restricted"} end
    local kind=type(value)
    if kind=="string" then return {status="observed",value=string.sub(value,1,80)} end
    if kind=="number" or kind=="boolean" then return {status="observed",value=value} end
    return {status=kind=="nil" and "absent" or "unavailable"}
end
local function trace(event,unit,a,b,c)
    if type(FeuxtonDB)~="table" then return end
    local list=FeuxtonDB.managedHealTrace or {};FeuxtonDB.managedHealTrace=list
    list[#list+1]={event=event,unit=publicTrace(unit),a=publicTrace(a),b=publicTrace(b),c=publicTrace(c),at=timeNow()}
    if #list>12 then table.remove(list,1) end
end
function F.melee(unit,class,role)
    local G=ns.features.GroupContext
    if role=="HEALER" then return {status="observed",value=false} end
    if class=="WARRIOR" or class=="ROGUE" then return {status="observed",value=true} end
    if role=="TANK" and (class=="PALADIN" or class=="DRUID" or class=="WARRIOR" or class=="DEATHKNIGHT" or class=="MONK") then return {status="observed",value=true} end
    local spec
    if unit=="player" then local index=numeric(G.read(GetSpecialization,1));if index then spec=numeric(G.read(GetSpecializationInfo,1,index)) end
    else spec=numeric(G.read(GetInspectSpecialization,1,unit)) end -- only already available inspection data
    if spec then return {status="observed",value=meleeSpecs[spec]==true} end
    if class=="HUNTER" or class=="MAGE" or class=="WARLOCK" or class=="PRIEST" then return {status="observed",value=false} end
    return {} -- ambiguous hybrid: desktop chooses Wisdom, without inventing a spec
end
local function blessing(name)
    if name=="Blessing of Might" or name=="Greater Blessing of Might" then return 1 end
    if name=="Blessing of Wisdom" or name=="Greater Blessing of Wisdom" then return 2 end
    if name=="Blessing of Kings" or name=="Greater Blessing of Kings" then return 3 end
end
function F.scan(unit,identity,now)
    local G=ns.features.GroupContext;local S=ns.state
    if ns.features.BuffCoverage then return ns.features.BuffCoverage.scan(unit,identity,now) end
    if S.readableCall(InCombatLockdown)~=false then return {{},{},{}} end
    local cached=F.cache[unit]
    if cached and cached.identity==identity and now-cached.at>=0 and now-cached.at<.25 then return cached.values,cached.at end
    local values={{},{},{}};local complete=false
    local api=type(C_UnitAuras)=="table" and C_UnitAuras or {}
    if type(api.GetAuraDataByIndex)=="function" then
        for i=1,80 do
            local ok,aura=pcall(api.GetAuraDataByIndex,unit,i,"HELPFUL")
            if not ok or S.isSecret(aura) then break end
            if aura==nil then complete=true;break end
            local name=G.text(G.field(aura,"name"),80);if name=="" then break end
            local index=blessing(name)
            if index then
                values[index].present={status="observed",value=true}
                local source=G.text(G.field(aura,"sourceUnit"),16)
                local owns=source~="" and G.read(UnitIsUnit,1,source,"player") or {}
                if owns.status=="observed" then
                    if owns.value==true then values[index].own={status="observed",value=true}
                    elseif owns.value==false then values[index].other={status="observed",value=true} end
                else values[index].unknownOwner=true end
            end
        end
    end
    for _,aura in ipairs(values) do
        if complete and not aura.present then aura.present={status="observed",value=false} end
        if complete and aura.present and aura.present.value==false then aura.own={status="observed",value=false};aura.other={status="observed",value=false}
        elseif complete and not aura.unknownOwner and (aura.own or aura.other) then
            aura.own=aura.own or {status="observed",value=false};aura.other=aura.other or {status="observed",value=false}
        end
    end
    F.cache[unit]={identity=identity,at=now,values=values};return values,now
end
function F.recipientUnit(button,spec)
    if spec.directSelf then return "player" end
    if button.hhSelfFallback then
        local G=ns.features.GroupContext
        local exists=G.read(UnitExists,1,"target").value
        if exists==true and G.read(UnitCanAssist,1,"player","target").value==true and G.read(UnitIsDeadOrGhost,1,"target").value==false then return "target" end
        if exists==false or exists==true and G.read(UnitCanAttack,1,"player","target").value==true then return "player" end
    end
    return "target"
end
local function canAnnounceBuff(entry,key,unit)
    local G=ns.features.GroupContext;local S=ns.state
    if type(S.buffCoordinationEnabled)~="function" or not S.buffCoordinationEnabled() or S.readableCall(InCombatLockdown)~=false then return false end
    if not entry then return false end
    local book=type(C_SpellBook)=="table" and C_SpellBook or {}
    if G.read(book.IsSpellKnown or IsSpellKnown,1,entry.id).value~=true then return false end
    if G.read(UnitIsUnit,1,unit,"player").value==true then return true end
    if G.read(UnitIsPlayer,1,unit).value~=true or G.read(UnitIsConnected,1,unit).value~=true or G.read(UnitIsVisible,1,unit).value~=true or G.read(UnitAffectingCombat,1,unit).value~=false then return false end
    local effect=ns.buffCatalog and ns.buffCatalog.byAbility[key]
    local level=numeric(G.read(UnitLevel,1,unit))
    for _,rank in ipairs(effect and effect.ranks or {})do
        if rank.spellID==entry.id then
            if rank.managedDeliveryQualified==true then return rank.recipientUnrestricted==true or level~=nil and rank.recipientMinLevel~=nil and level>=rank.recipientMinLevel end
            local preparedBlessing=effect.providerClass=="PALADIN" and effect.slot=="paladin.blessing" and effect.variant=="single" and effect.targetKind=="living-player"
            if preparedBlessing or key=="druid.markOfTheWild" then
                -- Use the exact rank's training level as a conservative safe
                -- floor. This does not establish the client's minimum target level.
                local floor=rank.casterLearnLevel
                local caster=numeric(G.read(UnitLevel,1,"player"))
                return floor~=nil and caster~=nil and level~=nil and caster>=floor and level>=floor
            end
            break
        end
    end
    return false
end
function F.track(button,spec,down)
    if not (spec.healing or spec.support or spec.buff) or down~=true or not F.receiptsAvailable then return end
    local G=ns.features.GroupContext
    -- Match the secure button's recipient before the click. The later SENT
    -- name/cast GUID still has to confirm this exact player or friendly unit.
    local selected=F.recipientUnit(button,spec)
    local guid=G.text(G.read(UnitGUID,1,selected),40)
    local tokens=G.tokens
    if spec.support then tokens={};for _,unit in ipairs(G.tokens) do tokens[#tokens+1]=unit end;tokens[#tokens+1]="target";tokens[#tokens+1]="mouseover" end
    for member,unit in ipairs(tokens) do
        if G.read(UnitIsUnit,1,selected,unit).value==true and G.text(G.read(UnitGUID,1,unit),40)~="" and G.read(UnitCanAssist,1,"player",unit).value==true and G.read(UnitIsDeadOrGhost,1,unit).value==false then
            guid=G.text(G.read(UnitGUID,1,unit),40)
            local name,now=G.fullName(unit,64),timeNow()
            if name~="" and now and button.hhSpellID then
                F.sequence=((F.sequence or 0)+1)%4294967296
                local abilityKey=spec.abilityKey
                if spec.buff and not abilityKey then for _,benefit in ipairs(F.buffSpecs())do if benefit.name==spec.name then abilityKey=benefit.key;break end end end
                local attempt={sequence=F.sequence,revision=F.revision,index=member,unit=unit,identity=guid,name=name,id=button.hhSpellID,at=now,kind=0,buff=spec.buff==true,abilityKey=abilityKey}
                if spec.support then F.supportAttempt=attempt else F.attempt=attempt end
                if spec.buff and abilityKey and type(ns.state.buffPeerIntent)=="function" then
                    local entry=F.delivery(spec)
                    if entry and entry.button==button and entry.id==button.hhSpellID and canAnnounceBuff(entry,abilityKey,unit) then ns.state.buffPeerIntent(abilityKey,guid) end
                end
                trace("MANAGED_CLICK",unit,guid,name,button.hhSpellID)
            end
            return
        end
    end
end
function F.delivery(spec)
    local S=ns.state;local class=ns.features.GroupContext.player("class").value
    if not S.bindingsValid or type(class)~="string" or not S.managedSpells or (spec.healing or spec.support or spec.buff) and not F.receiptsAvailable then return nil end
    local e=S.managedSpells.delivery(class,spec.managedName or spec.name)
    if e and e.unit=="target" and (e.playerOwned and e.playerFriendly and class=="PALADIN" and playerBindingSpec(spec.name) or not e.playerOwned and e.friendly) then return e end
end
local function playerLayHands(id)
    local S=ns.state
    if not S.bindingsValid or not F.receiptsAvailable then return nil end
    local M=S.managedSpells
    local e=M.deliveries["PALADIN:"..F.layHands.name]
    if e and e.playerOwned and e.playerDirectSelf and e.unit=="player" and e.id==id then
        local current=M.delivery("PALADIN",F.layHands.name)
        if current==e then return current end
    end
end
local function playerDelivery(spec,id)
    local mapped=ns.state.managedSpells.deliveries["PALADIN:"..spec.name]
    if mapped and mapped.playerFriendly and mapped.id==id and F.delivery(spec)==mapped then return mapped end
end
local supportReceiptUnits={"player","target"}
local function trackPlayerHelpful(unit,name,cast,id)
    local S=ns.state;local G=ns.features.GroupContext
    if F.classKey~="PALADIN" or S.isSecret(unit) or unit~="player" or S.isSecret(name) or S.isSecret(cast) or S.isSecret(id) or type(name)~="string" or name=="" or type(cast)~="string" or cast=="" or type(id)~="number" then return end
    local spec,entry
    for _,candidate in ipairs(paladinPlayerBindings) do
        entry=playerDelivery(candidate,id)
        if entry then spec=candidate;break end
    end
    if not spec then
        local control=ns.features.ControlEffects
        local freedom=control and control.freedom
        entry=freedom and playerDelivery(freedom,id)
        if entry then spec=freedom end
    end
    if not spec then
        entry=playerLayHands(id)
        if entry then spec=F.layHands end
    end
    if not spec then return end
    local selected=F.recipientUnit({hhSelfFallback=true},spec)
    local identity=G.text(G.read(UnitGUID,1,selected),40)
    if identity=="" or G.fullName(selected,64)~=name or G.read(UnitIsDeadOrGhost,1,selected).value~=false or G.read(UnitCanAssist,1,"player",selected).value~=true then return end
    -- Support receipts carry an identity without a roster slot. A selected
    -- grouped mouseover may be outside the five regular party tokens.
    local tokens=spec.support and supportReceiptUnits or G.tokens
    for index,token in ipairs(tokens) do
        if G.read(UnitIsUnit,1,selected,token).value==true and G.text(G.read(UnitGUID,1,token),40)==identity then
            local now=timeNow();if not now then return end
            F.sequence=((F.sequence or 0)+1)%4294967296
            local attempt={sequence=F.sequence,revision=F.revision,index=index,unit=token,identity=identity,name=name,id=id,at=now,kind=1,cast=cast,buff=spec.buff==true,abilityKey=spec.key}
            if spec.support then F.supportAttempt=attempt else F.attempt=attempt end
            if spec.buff and type(S.buffPeerIntent)=="function" and canAnnounceBuff(entry,spec.key,token) then S.buffPeerIntent(spec.key,identity) end
            return
        end
    end
end
function F.initialize()
    if F.events then return end
    -- SENT supplies the recipient name and cast GUID. Later terminal events
    -- must match that GUID, not merely Holy Light's spell ID or enemy target.
    F.events=CreateFrame("Frame",nil,UIParent)
    F.receiptsAvailable=true
    for _,event in ipairs({"UNIT_SPELLCAST_SENT","UNIT_SPELLCAST_START","UNIT_SPELLCAST_SUCCEEDED","UNIT_SPELLCAST_FAILED","UNIT_SPELLCAST_INTERRUPTED"}) do
        if not pcall(F.events.RegisterEvent,F.events,event) then F.receiptsAvailable=false end
    end
    local function observe(r,event,unit,a,b,c)
        local G=ns.features.GroupContext;local now=timeNow()
        if r then trace(event,unit,a,b,c) end
        if not r or not now or now-r.at<0 or now-r.at>10 or ns.state.isSecret(unit) or unit~="player" then return end
        if event=="UNIT_SPELLCAST_SENT" then
            if r.kind~=0 then return end
            if ns.state.isSecret(a) or ns.state.isSecret(b) or ns.state.isSecret(c) then return end
            if now-r.at<=.75 and a==r.name and type(b)=="string" and b~="" and c==r.id and G.text(G.read(UnitGUID,1,r.unit),40)==r.identity then r.cast=b;r.kind=1 end
        elseif (event=="UNIT_SPELLCAST_FAILED" or event=="UNIT_SPELLCAST_INTERRUPTED") and not ns.state.isSecret(b) and b==r.id and r.kind==0 and now-r.at<=.75 then
            -- Rejected keypresses may fail before SENT supplies a cast GUID.
            -- This is only a negative result for the immediate managed attempt.
            r.kind=event=="UNIT_SPELLCAST_FAILED" and 3 or 4;r.eventAt=now
        elseif (event=="UNIT_SPELLCAST_SUCCEEDED" or event=="UNIT_SPELLCAST_FAILED" or event=="UNIT_SPELLCAST_INTERRUPTED") and not ns.state.isSecret(a) and not ns.state.isSecret(b) and r.cast and a==r.cast and b==r.id then
            r.kind=event=="UNIT_SPELLCAST_SUCCEEDED" and 2 or event=="UNIT_SPELLCAST_FAILED" and 3 or 4;r.eventAt=now
            if r.kind==2 and r.buff and r.abilityKey and type(ns.state.buffPeerSuccess)=="function"then ns.state.buffPeerSuccess(r.abilityKey)end
        end
    end
    F.events:SetScript("OnEvent",function(self,event,unit,a,b,c)
        if event=="UNIT_SPELLCAST_SENT" then trackPlayerHelpful(unit,a,b,c) end
        observe(F.attempt,event,unit,a,b,c)
        observe(F.supportAttempt,event,unit,a,b,c)
    end)
end
function F.refresh(now)
    local G=ns.features.GroupContext;local S=ns.state
    if type(now)~="number" then return end
    local class=G.text(G.player("class"),16)
    if class~="PALADIN" and class~="SHAMAN" and class~="DRUID" then return end
    if F.classKey~=class then
        F.classKey=class;F.shaman=class=="SHAMAN";F.druid=class=="DRUID"
        F.signature=nil;F.attempt=nil;F.supportAttempt=nil;F.cache={}
        -- Initial class setup can occur after its first class producer. Rank
        -- selection depends on this class shape, so discard only that context.
        if F.spellUpdateActive then F.spellStatus={} end
        if F.druid then
            F.actions={};F.heal=ns.classes.DRUID.healingSpecs[1]
        elseif F.shaman then
            F.actions={{key="shaman.healingWave",name="Healing Wave",healing=true},{key="shaman.lesserHealingWave",name="Lesser Healing Wave",healing=true}}
            F.heal={key="shaman.riptide",name="Riptide",healing=true}
        else
            F.actions={{key="paladin.blessingMight",name="Blessing of Might",buff=true},{key="paladin.blessingWisdom",name="Blessing of Wisdom",buff=true},{key="paladin.blessingKings",name="Blessing of Kings",buff=true}}
            F.heal={key="paladin.holyLight",name="Holy Light",healing=true}
        end
    end
    -- Public class shape must be correct even after a reload during combat.
    -- Secure button/binding preparation remains entirely outside combat.
    if S.readableCall(InCombatLockdown)~=false then return end
    F.initialize();ns.features.RecipientTargeting.refresh()
    local signature={tostring(ns.features.RecipientTargeting.revision)}
    for _,spec in ipairs(F.targetingSpecs()) do local e=F.delivery(spec);signature[#signature+1]=e and e.id..":"..e.key..(e.playerFriendly and ":player" or "") or "" end
    if class=="PALADIN" then
        local control=ns.features.ControlEffects
        local freedom=control and F.delivery(control.freedom)
        signature[#signature+1]=freedom and freedom.id..":"..freedom.key..(freedom.playerFriendly and ":player" or "") or ""
    end
    local value=table.concat(signature,"|")
    if value~=F.signature then F.signature=value;F.revision=(F.revision+1)%4294967296 end
end
-- The coordinated publication owns public spell metadata only. Standalone
-- calls stay fresh; native raw values are handed straight to one renderer.
function F.beginSpellUpdate()
    F.spellStatus={};F.spellUpdateActive=true
end
function F.endSpellUpdate()
    F.spellUpdateActive=false;F.spellStatus=nil
end
-- First three results retain public/per-recipient semantics. Optional native
-- scalars and source functions belong only to this call and its next renderer.
-- No public reading was attempted for an off-GCD spell. This read-only
-- placeholder intentionally has no status, unlike a failed or unknown read.
local unqueried={}
function F.spell(spec,unit)
    local G=ns.features.GroupContext;local S=ns.state;local R=ns.features.RangeTracking;local api=type(C_Spell)=="table" and C_Spell or {};local book=type(C_SpellBook)=="table" and C_SpellBook or {}
    local cached=F.spellUpdateActive and F.spellStatus and F.spellStatus[spec.key]
    if cached then
        -- Metadata is shared per spell; a caller owns its per-unit range view.
        -- Never change an earlier caller's record when the next unit is read.
        local result={id=cached.id,learned=cached.learned,usable=cached.usable,mana=cached.mana,ready=cached.ready}
        local rangeOK,rangeRaw;local rangeSource=api.IsSpellInRange
        if cached.id>0 then result.range,rangeOK,rangeRaw=R.observeRange(rangeSource or IsSpellInRange,rangeSource and cached.id or spec.name,unit) else result.range={} end
        return result,rangeOK,rangeRaw,nil,nil,nil,rangeSource
    end
    -- The Paladin producer just resolved these healing ranks by name. Do
    -- not share a binding override, an uncertain rank or any per-unit data.
    local preview=F.spellUpdateActive and spec.healing and not spec.pinnedSpellID and F.spellStatus[spec.name]
    local id,knownRank
    if preview and preview.infoAPI==api.GetSpellInfo and preview.knownAPI==(book.IsSpellKnown or IsSpellKnown) then
        id=preview.id;knownRank=G.scalar(true)
    else
        local ok,info=pcall(api.GetSpellInfo or function() end,spec.name)
        id=ok and numeric(G.field(info,"spellID")) or nil
    end
    if spec.pinnedSpellID then
        local learned=G.read(book.IsSpellKnown or IsSpellKnown,1,spec.pinnedSpellID)
        local pinnedInfo=S.readableCall(api.GetSpellInfo,spec.pinnedSpellID)
        if learned.value==true and S.safeField(pinnedInfo,"name")==spec.name then id=spec.pinnedSpellID
        else
            local missing={id=0,learned=learned.value==false and learned or {},usable={},mana={},range={},ready={}}
            if F.spellUpdateActive then F.spellStatus[spec.key]=missing end
            return missing
        end
    end
    local queriedID=id
    knownRank=knownRank or id and G.read(book.IsSpellKnown or IsSpellKnown,1,id)
    if not knownRank or knownRank.value~=true then
        local candidate,ambiguous
        for _,known in ipairs(S.setupKnownSpells or {}) do
            if known.name==spec.name and type(known.id)=="number" and G.read(book.IsSpellKnown or IsSpellKnown,1,known.id).value==true then
                if candidate and candidate~=known.id then ambiguous=true end
                candidate=known.id
            end
        end
        -- Numeric spell IDs do not encode rank, especially for Forever's
        -- replacement spells. Only one verified fallback is unambiguous.
        if candidate then id=not ambiguous and candidate or nil end
    end
    if (spec.healing or spec.buff) and S.bindingsValid then
        local chosen
        local family=F.druid and S.managedSpells and S.managedSpells.entries["DRUID:"..(spec.managedName or spec.name)]
        if family and S.managedSpells.current(family) then chosen=family end
        for _,mapping in ipairs(S.setupMappings or {}) do
            if not F.druid and mapping.name==spec.name and mapping.key and (not spec.pinnedSpellID or mapping.id==id) and (not chosen or chosen.kind~="spell" and mapping.kind=="spell") then chosen=mapping end
        end
        if chosen and type(chosen.id)=="number" and chosen.id>0 then id=chosen.id end
    end
    local result={id=id or 0,ready=unqueried}
    local rangeOK,rangeRaw,usableOK,usableRaw,manaRaw,usableSource
    local rangeSource=api.IsSpellInRange
    if id then
        result.learned=id==queriedID and knownRank or G.read(book.IsSpellKnown or IsSpellKnown,1,id)
        result.usable,result.mana,usableOK,usableRaw,manaRaw,usableSource=R.readUsability(api.IsSpellUsable or IsUsableSpell,id)
        result.range,rangeOK,rangeRaw=R.observeRange(rangeSource or IsSpellInRange,rangeSource and id or spec.name,unit)
        -- Off-GCD abilities need the native cooldown's ignore-GCD mode; a
        -- public global cooldown must not be mistaken for their own cooldown.
        if not spec.offGlobalCooldown then
            local cdOK,cd=pcall(api.GetSpellCooldown or function() end,id)
            if cdOK then
                local ready=G.cooldownReady(cd)
                if ready~=nil then result.ready=G.scalar(ready) end
            end
        end
    else
        result.learned,result.usable,result.mana,result.range=result.ready,result.ready,result.ready,result.ready
    end
    if F.spellUpdateActive then F.spellStatus[spec.key]=result end
    return result,rangeOK,rangeRaw,usableOK,usableRaw,manaRaw,rangeSource,usableSource
end
function F.memberBytes(index,unit,identity,class,role,now,spells)
    local G=ns.features.GroupContext;local S=ns.state
    local values,at
    if F.shaman or F.druid then values,at={{},{},{}},now else values,at=F.scan(unit,identity,now) end
    local age=type(at)=="number" and math.floor(math.max(0,now-at)*1000) or 65535
    local scope=identity~="" and 2 or 0
    local packet=(F.druid and S.bytes(#F.deliverySpecs(),1) or "")..S.bytes(F.revision,4)..S.bytes(scope,1)..S.bytes(G.code(F.melee(unit,class,role)),1)..S.bytes(math.min(65535,age),2)
    for action,spec in ipairs(F.deliverySpecs()) do
        local spell=spells and spells[spec.key] or F.spell(spec,unit);local aura=F.druid and (F.druidAuras and F.druidAuras[unit] and F.druidAuras[unit][spec.key] or {}) or values[blessing(spec.name) or 0] or {}
        -- G.code already maps missing flags to unknown. Avoid eight-element
        -- scratch arrays and placeholder tables for every spell on every unit.
        local flags=G.code(spell.learned)+G.code(spell.usable)*4+G.code(spell.mana)*16+G.code(spell.ready)*64
            +G.code(spell.range)*256+G.code(aura.present)*1024+G.code(aura.own)*4096+G.code(aura.other)*16384
        flags=flags+S.spellUseCode(spec.key)*65536
        packet=packet..S.bytes(spell.id,4)..S.bytes(flags,3)..S.bytes(F.druid and (aura.nativeFlags or 0) or 0,1)
    end
    if F.druid then packet=packet..S.bytes(F.druidGeometry and F.druidGeometry[unit] or 0,1)..S.bytes(F.druidAuraRevisions and F.druidAuraRevisions[unit] or 0,4) end
    if index==1 then
        local r=F.attempt;local identity=r and r.identity or ""
        local age=r and math.floor(math.max(0,now-(r.eventAt or r.at))*1000) or 65535
        packet=packet..S.bytes(r and r.sequence or 0,4)..S.bytes(r and r.revision or 0,4)..S.bytes(r and r.index or 0,1)..S.bytes(r and r.id or 0,4)..S.bytes(r and r.kind or 0,1)..S.bytes(math.min(65535,age),2)..S.bytes(#identity,1)..identity
    end
    return packet
end

-- Courtesy observations share the same class spell and selector keys.
do
    local C={units={"target","mouseover"}}
    F.courtesy=C
    -- Legacy courtesy codes remain stable for historical packet decoding.
    -- Current courtesy packets use shared HHT5 spell and selector bindings.
    function C.key(code)
        if code<1 or code>32 then return nil end
        if code<=10 then return "CTRL-NUMPAD"..(code-1) end
        if code<=20 then return "CTRL-SHIFT-NUMPAD"..(code-11) end
        if code<=30 then return "ALT-CTRL-SHIFT-"..(code-21) end
        return code==31 and "ALT-CTRL-SHIFT-NUMPADPLUS" or "ALT-CTRL-SHIFT-NUMPADMINUS"
    end
    local function candidate(unit)
        local G=ns.features.GroupContext
        return G.read(UnitIsPlayer,1,unit).value==true and G.read(UnitCanAssist,1,"player",unit).value==true and G.text(G.read(UnitGUID,1,unit),40) or ""
    end
    function C.packet(now,tick)
        local G=ns.features.GroupContext;local S=ns.state
        local ids={candidate("target"),candidate("mouseover")}
        if ids[1]=="" and ids[2]=="" then return nil end
        local packet=ns.wire.schemas.courtesyBlessings..S.bytes(S.setupSession,4)..S.bytes(tick,4)..S.bytes(F.revision,4)
        for _,spec in ipairs(F.actions) do
            local spell=F.spell(spec,"player");local flags=S.spellUseCode(spec.key)*256
            for i,v in ipairs({spell.learned,spell.usable,spell.mana,spell.ready}) do flags=flags+G.code(v)*4^(i-1) end
            packet=packet..S.bytes(spell.id,4)..S.bytes(flags,2)
        end
        for member,unit in ipairs(C.units) do
            local identity=ids[member];local name=identity~="" and G.fullName(unit,24) or ""
            local flags=0
            for i,v in ipairs({G.read(UnitExists,1,unit),G.read(UnitIsDeadOrGhost,1,unit),G.read(UnitIsConnected,1,unit),G.read(UnitIsVisible,1,unit),G.read(UnitCanAssist,1,"player",unit),G.read(UnitAffectingCombat,1,unit),G.read(UnitIsPlayer,1,unit)}) do flags=flags+G.code(v)*4^(i-1) end
            local class=G.text(G.read(UnitClass,2,unit),16);local role=G.text(G.read(UnitGroupRolesAssigned,1,unit),12)
            local classID=0;for i,key in ipairs({"HUNTER","SHAMAN","WARRIOR","WARLOCK","DRUID","ROGUE","PALADIN","PRIEST","MAGE"}) do if class==key then classID=i end end
            local roleID=role=="TANK" and 1 or role=="HEALER" and 2 or role=="DAMAGER" and 3 or role=="NONE" and 4 or 0
            local values,at=F.scan(unit,identity,now);local age=at and math.min(65535,math.floor(math.max(0,now-at)*1000)) or 65535
            local scope=identity~="" and 2 or 0
            packet=packet..S.bytes(flags,2)..S.bytes(G.code(F.melee(unit,class,role)),1)..S.bytes(scope,1)..S.bytes(age,2)..S.bytes(classID,1)..S.bytes(roleID,1)..S.bytes(#identity,1)..identity..S.bytes(#name,1)..name
            for action,spec in ipairs(F.actions) do
                local spell=F.spell(spec,unit);local aura=values[action] or {};local code=0
                local f=G.code(spell.range)+G.code(aura.present)*4+G.code(aura.own)*16+G.code(aura.other)*64
                packet=packet..S.bytes(f,1)..S.bytes(code,1)
            end
        end
        packet=packet..S.bytes(S.adler32(packet),4);assert(#packet<=198)
        return packet
    end
end
