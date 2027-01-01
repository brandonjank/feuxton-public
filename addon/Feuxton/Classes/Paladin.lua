-- Paladin catalog, capability probe and class observation transport.
local _, ns = ...
local paladin={}
ns.classes.PALADIN=paladin
paladin.denseBridgeLayout={key="paladin-500-v1",width=500,narrowPaladin=true,gridPitch=1,gauges=98,native=28,units=98,unitHeight=20,activity=14,headerActivity=true,resources=98,setup=112,grid=112,roster=112,rosterX=174,rosterPitch=108,rosterColumns=3,coreStamp=108,targetStamp=122,nativeVitalsTop=135,nativeVitalsHeight=110,nativeNameHeight=14,marker={1,64/255,192/255}}
paladin.specs=ns.spellCatalog.PALADIN.specs
-- A public per-spell loss-of-control cooldown can outlast the visible aura.
-- Never inspect its times or treat it as a general stun. Unknown is zero.
local function controlCode(S,read,id)
    if not id or id<=0 then return 0 end
    local active=S.safeField(S.readableCall(read,id),"isActive")
    return active==true and 2 or active==false and 1 or 0
end
-- The ten optional control pixels are mutually exclusive by build. FRM1
-- carries Ret pressure and a separate Valthalak self-save flag. Neither
-- can authorize a target change, a taunt or a change of tank assignment.
function paladin.controlCooldownPacket(outer)
    local S=ns.state
    if S.paladinProtectionPending or not outer or #outer<23 or outer:byte(13)~=7 then return end
    local protection=S.paladinProtectionActive==true
    local stamp=protection and paladin.controlChecksum or not protection and paladin.pressureChecksum
    if not stamp then return end
    local source=S.transportPackets[ns.wire.ids.paladinPreview]
    local packet=source and source.packet
    if not packet or packet:sub(5,8)~=outer:sub(5,8) or packet:sub(-4)~=stamp then return end
    if not protection then
        -- Omitting the enemy checks the highest threat even with a friendly
        -- target. A readable 0/1 wins over incidental physical splash damage.
        local pressure=ns.features.CastTracking.incomingMelee and ns.features.CastTracking.incomingMelee()
        local status=S.readableCall(UnitThreatSituation,"player")
        local boss=ns.features.ControlEffects and ns.features.ControlEffects.valthalak
        local valthalak=boss and boss()==true
        local code=0
        if status==2 or status==3 then code=status
        elseif status==nil and pressure==true then code=4
        elseif valthalak and (status==0 or status==1) then code=1 end
        if valthalak then code=code+8 end
        if code==0 then return end
        local page="FRM1"..outer:sub(5,13)..outer:sub(-4)..stamp..packet:sub(9,12)..S.bytes(code,1)
        return page..S.bytes(S.adler32(page),4)
    end
    local read=type(C_Spell)=="table" and C_Spell.GetSpellLossOfControlCooldownInfo
    if type(read)~="function" then return end
    local fury=paladin.controlFuryID
    local flags=controlCode(S,read,4987)+4*controlCode(S,read,1152)+16*controlCode(S,read,fury)
    local page="FLC1"..outer:sub(5,13)..outer:sub(-4)..paladin.controlChecksum..S.bytes(fury,4)..S.bytes(flags,1)
    return page..S.bytes(S.adler32(page),4)
end
-- FAL1 is an optional companion to FLC1. Publish the actual learned,
-- bound ranks, including a downranked Consecration. Never infer another
-- spell's loss of control or read protected times.
local attackIndex={judgement=1,swiftJudgement=2,holyStrike=3,holyShield=4,consecration=5,sealRighteousness=6}
function paladin.attackControlPacket(control)
    local ids=paladin.controlAttacks
    if not ids or not control or #control~=30 or control:sub(1,4)~="FLC1"
        or control:sub(18,21)~=paladin.controlChecksum or ns.state.paladinProtectionPending
        or ns.state.paladinProtectionActive~=true then return end
    local read=type(C_Spell)=="table" and C_Spell.GetSpellLossOfControlCooldownInfo
    if type(read)~="function" then return end
    local S=ns.state
    local flags,ranks=0,""
    for i=1,6 do
        local id=ids[i] or 0
        flags=flags+controlCode(S,read,id)*4^(i-1)
        ranks=ranks..S.bytes(id,4)
    end
    if flags==0 then return end
    local page="FAL1"..control:sub(5,21)..S.bytes(flags,2)..ranks
    return page..S.bytes(S.adler32(page),4)
end
local buildOK,_,buildID,_,interface=pcall(GetBuildInfo)
local clientBuild=buildOK and interface==16001 and tonumber(buildID)
-- The launch rules replaced the self reset with a targeted Seal attack.
local swiftUnleashesSeal=type(clientBuild)=="number" and clientBuild>=70938
paladin.swiftUnleashesSeal=swiftUnleashesSeal
-- Forever can bind/cast 1239570 while the ranked Holy Shield aura uses a
-- classic ID. A verified member needs a filter for the whole family.
local holyShieldRanks={[20925]=true,[20927]=true,[20928]=true,[1239570]=true}
local wisdomRanks={[20166]=true,[20356]=true,[20357]=true}
local utilitySpellIDs={sealWisdom=wisdomRanks,templarsBulwark={[1311015]=true}}
local targetClassifications={normal=1,elite=2,rareelite=3,rare=4,worldboss=5,trivial=6,minus=7}
local previewSpecs={}
-- Stop melee swings before selected-target incapacitation; recovery owns any follow-up.
for _,spec in ipairs(paladin.specs) do
    previewSpecs[spec.key:sub(9)]=spec
    if spec.key=="paladin.repentance" then spec.stopAttack=true end
    if spec.key=="paladin.swiftJudgement" and swiftUnleashesSeal then spec.unit="target" end
end

-- The Scryer trial has no reliable public start event. Only this instance
-- supplies the optional HHPD extension. A selected creature identifies its
-- own wave, so a wipe, skipped wave or target change needs no remembered phase.
local trial={
    spells={previewSpecs.sealJustice,previewSpecs.sealLight},
    auraIDs={20357,20164,20293,20349},
    ids={[14514]=1,[14518]=2,[14513]=3,[14520]=4,[14512]=5,[14519]=6,[14511]=7,[14521]=8,[14516]=9},
    labels={"Banal Spirit","Aspect of Banality","Malicious Spirit","Aspect of Malice",
        "Corrupted Spirit","Aspect of Corruption","Shadowed Spirit","Aspect of Shadow"},
    names={["Death Knight Darkreaver"]=9},
}
for index,name in ipairs(trial.labels) do trial.names[name]=index end

-- The last 54 pixels beside the packed vitals are outside all six digit
-- columns. No Lua comparison, formatting or caching of a restricted name.
-- The eight static references and selected name share the same font and HUD.
local function createTrialStrip(S)
    local profile=S.currentBridgeProfile
    if not profile or not profile.packedVitals or profile.nativeVitalsTop~=189 then return end
    -- Never allocate another nine FontStrings per tick if the client cannot
    -- render a set of reference names. Retry only on a new HUD or explicit test.
    if trial.attemptedOn==S.hud then return end
    trial.attemptedOn=S.hud
    trial.stage="frame"
    local frame=CreateFrame("Frame",nil,S.hud)
    frame:Hide();frame:EnableMouse(false);frame:SetSize(54,90)
    frame:SetPoint("TOPLEFT",S.hud,"TOPLEFT",446,-(profile.nativeVitalsTop+18))
    frame:SetClipsChildren(true)
    local black=frame:CreateTexture(nil,"BACKGROUND")
    black:SetAllPoints(frame);black:SetColorTexture(0,0,0,1)
    local labels,marks={},{}
    trial.stage="labels"
    for i=0,8 do
        local mark=frame:CreateTexture(nil,"ARTWORK")
        mark:SetPoint("TOPLEFT",frame,"TOPLEFT",0,-10*i);mark:SetSize(2,2)
        mark:SetColorTexture(1,1,1,1);marks[i]=mark
        local label=frame:CreateFontString(nil,"OVERLAY")
        label:SetPoint("TOPLEFT",frame,"TOPLEFT",3,-10*i)
        label:SetSize(180,10);label:SetJustifyH("LEFT");label:SetJustifyV("MIDDLE")
        label:SetShadowOffset(0,0);label:SetShadowColor(0,0,0,0);label:SetTextColor(1,1,1,1)
        label:SetWordWrap(false)
        if label.SetNonSpaceWrap then label:SetNonSpaceWrap(false) end
        labels[i]=label
    end
    -- At physical HUD scale Aspect of Corruption measured 63/54/51/37
    -- pixels at sizes 7/6/5/4. UIParent measurements differ. Only measure
    -- our eight public reference labels, never the selected name.
    trial.stage="font"
    for size=7,4,-1 do
        local fits,widest=true,0
        for i=0,8 do
            local label=labels[i]
            if label:SetFont("Fonts\\ARIALN.TTF",size,"MONOCHROME")==false then fits=false end
            if i>0 then
                label:SetText(trial.labels[i])
                local width=label:GetStringWidth()
                if type(width)=="number" then
                    widest=math.max(widest,width)
                    if width>49 then fits=false end
                end
            end
        end
        trial.widest=widest
        if fits then
            trial.stage="ready"
            return {frame=frame,marks=marks,live=labels[0],size=size}
        end
    end
    trial.stage="references too wide or font unavailable"
end
function paladin.trialStripVisible() return trial.strip and trial.strip.visible or false end
local function paintTrialStrip(S,tick,test)
    local group=ns.features.PaladinPolymorph
    if group then group.hide() end
    if not trial.strip then trial.strip=createTrialStrip(S) end
    local strip=trial.strip
    if not strip then return false end
    trial.stage="native text"
    strip.live:SetText("")
    if test and test>0 then
        strip.live:SetText(trial.labels[test])
    else
        local name=UnitName("target")
        strip.live:SetText(name)
    end
    trial.stage="stamps"
    local generation=S.auraGeneration
    for i=0,8 do
        strip.marks[i]:SetVertexColor(((test==0 and 36 or test and 26 or 16)+24*i)/255,(generation*37%256)/255,(tick*17%256)/255,1)
    end
    if not strip.visible then strip.frame:Show();strip.visible=true end
    trial.stage="rendered"
    return true
end
-- A diagnostic inside the dungeon is only allowed while idle with no
-- selection. A restricted or failed query cannot certify an empty target.
local function emptyTrialSelection(S)
    if S.readableCall(UnitAffectingCombat,"player")~=false then return false end
    local ok,exists=pcall(UnitExists,"target")
    return ok and not S.isSecret(exists) and (exists==nil or exists==false)
end
local function showTrialStrip(S,tick,needed,inDungeon)
    local test
    if trial.checkAt then
        local age=GetTime()-trial.checkAt
        if trial.localCheck then
            if age>=0 and age<16 and inDungeon and not needed and emptyTrialSelection(S) then
                test=math.floor(age*2)%8+1
            else
                trial.checkAt=nil;trial.localCheck=nil
            end
        elseif age<0 or age>=180 or inDungeon then
            trial.checkAt=nil
        elseif age<16 and S.readableCall(UnitAffectingCombat,"player")==false then
            test=math.floor(age*2)%8+1
        elseif S.readableCall(UnitExists,"target")==true and S.readableCall(UnitCanAttack,"player","target")==true
            and S.readableCall(UnitIsDeadOrGhost,"target")==false then test=0 end
    end
    if needed or test then
        local ok,painted=pcall(paintTrialStrip,S,tick,test)
        if ok and painted then return true,test~=nil and trial.localCheck end
    end
    if trial.strip and trial.strip.visible then trial.strip.frame:Hide();trial.strip.visible=false end
    return false
end
local function trialPreflight(command)
    local S=ns.state
    if command=="status" then
        local strip=trial.strip
        print("Feuxton trial reader",trial.stage or "idle",strip and strip.size or "-",strip and strip.visible and "visible" or "hidden","width",trial.widest or "-")
        return
    end
    if not S.paladinPanel then
        print("Feuxton trial check requires a Paladin.");return
    end
    if not S.currentBridgeProfile or not S.currentBridgeProfile.packedVitals then
        print("Feuxton trial check requires the rectangular Paladin HUD.");return
    end
    local inside=paladin.inScholomance()
    if S.readableCall(UnitAffectingCombat,"player")~=false or inside and not emptyTrialSelection(S) then
        print("Feuxton trial check needs you out of combat with no target in Scholomance.");return
    end
    if not trial.strip then trial.attemptedOn=nil end
    trial.checkAt=GetTime();trial.localCheck=inside
    if inside then
        print("Feuxton trial check started. Stay out of combat with no target for 16 seconds. No Scryer needed.");return
    end
    print("Feuxton trial check started. Wait 16 seconds, then select an ordinary enemy within 3 minutes. This check sends no inputs.")
end
if type(SlashCmdList)=="table" then
    SLASH_FEUXTONTRIALTEST1="/feuxtontrialtest"
    SlashCmdList.FEUXTONTRIALTEST=trialPreflight
end
function paladin.inScholomance(inside,kind)
    local group=ns.features.GroupContext
    if not inside then inside,kind=group.playerInstance() end
    if inside.value~=true or kind.value~="party" then return false end
    local map=group.read(GetInstanceInfo,8)
    if map.status=="observed" and type(map.value)=="number" and map.value>0 then return map.value==289 end
    return ns.state.readableCall(GetRealZoneText)=="Scholomance"
end
-- Selected-target Hammer exceptions only. A public NPC identity here
-- never blocks damage, a direct interrupt or a separate mouseover.
local barrowHammer={
    [266592]="Deepscar Wendigo",[266595]="Deepscar Seer",
    [267535]="Blackmaw Ursa",[277691]="Oghma"
}
local barrowEntry={}
for id,name in pairs(barrowHammer) do barrowEntry[name]=id end
function paladin.justiceImmune(classification)
    local read=ns.state.readableCall
    local id=read(UnitCreatureID,"target")
    if id==0 then id=nil end
    if id~=nil and id~=247207 and not barrowHammer[id] then return false end
    local guid=read(UnitGUID,"target")
    if guid~=nil then
        if type(guid)~="string" then return false end
        -- Preserve the original Blackmaw Behemoth Vehicle / Creature rule.
        if guid:match("^Vehicle%-%d+%-%d+%-%d+%-%d+%-247207%-%x+$")
            or guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-247207%-%x+$") then
            return id==nil or id==247207
        end
        local entry=guid:match("^Creature%-%d+%-%d+%-3052%-%d+%-(%d+)%-%x+$")
        local observed=entry and tonumber(entry)
        if not barrowHammer[observed] or id and id~=observed then return false end
        id=observed
    elseif id==247207 then return true end
    if not id and classification~="elite" and classification~="worldboss" then return false end
    local name=read(UnitName,"target")
    local instance
    if not id and classification=="elite" and name=="Blackmaw Behemoth" then
        instance=2974
    else
        -- All four entries were observed only in Barrow Deeps. A public,
        -- exact elite/boss name can stand alone only with full NPC and map
        -- evidence. Never override a conflicting readable ID or name.
        if not id and not barrowEntry[name] or id and name~=nil and barrowHammer[id]~=name then return false end
        instance=3052
    end
    local map=ns.features.GroupContext.read(GetInstanceInfo,8)
    return map.status=="observed" and map.value==instance and read(UnitIsPlayer,"target")==false
        and read(UnitPlayerControlled,"target")==false and read(UnitCanAttack,"player","target")==true
end
local function trialUnit(unit)
    local read=ns.state.readableCall
    local guid=read(UnitGUID,unit)
    local id=read(UnitCreatureID,unit)
    if guid~=nil then
        if type(guid)~="string" then return 255 end
        local entry=tonumber((guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-%x+$")))
        if not entry then return 255 end
        if id~=nil and id~=0 and id~=entry then return 255 end
        return trial.ids[entry] or 0
    end
    if type(id)=="number" and id>0 and id==math.floor(id) then return trial.ids[id] or 0 end
    if read(UnitIsPlayer,unit)~=false or read(UnitPlayerControlled,unit)~=false
        or read(UnitCanAttack,"player",unit)~=true then return 255 end
    local name=read(UnitName,unit)
    if type(name)~="string" or name=="" then name=read(UnitFullName,unit) end
    if type(name)~="string" or name=="" then name=read(GetUnitName,unit,false) end
    if type(name)~="string" or name=="" then return 255 end
    return trial.names[name] or 0
end
local function trialTarget()
    local read=ns.state.readableCall
    if read(UnitExists,"target")~=true then return 0 end
    local code=trialUnit("target")
    -- Only an exact match to the current selection can supply its identity.
    -- Never borrow a nearby spirit's school for a different target.
    if code==255 and read(UnitCanAttack,"player","target")==true then
        for i=1,40 do
            local unit="nameplate"..i
            if read(UnitExists,unit)==true and read(UnitIsUnit,unit,"target")==true then
                code=trialUnit(unit)
                break
            end
        end
    end
    local now=GetTime()
    if code>=1 and code<=8 then
        trial.lastSpiritAt=now
    elseif code==9 then
        trial.lastSpiritAt=nil
    elseif code==255 then
        -- In the room, leave the selection unresolved until a current
        -- rendered name distinguishes ordinary trash from trial enemies.
        local room=read(GetSubZoneText)
        if room~="The Great Ossuary" and room~="Great Ossuary"
            and (not trial.lastSpiritAt or now-trial.lastSpiritAt>=12) then return 0 end
    end
    return code
end
local function trialCrowd(code,native)
    if not native and (code<1 or code>8) then return 0 end
    local read=ns.state.readableCall
    local count,found,complete=0,false,true
    -- Count each nameplate once. A visible crowd is positive evidence even
    -- when another plate is restricted. A sparse sample must include target.
    for i=1,40 do
        local unit="nameplate"..i
        -- A successful nil means an unused nameplate token on some builds.
        -- A failed query or a restricted result cannot certify a small pack.
        local ok,exists=pcall(UnitExists,unit)
        if not ok or ns.state.isSecret(exists) then complete=false
        elseif exists==true then
            local kind=not native and trialUnit(unit)
            -- For a rendered target, the identity isn't known to Lua.
            -- Count every possible hostile as an upper bound. Never
            -- assert that extra unreadable plates are actually spirits.
            if native then
                if read(UnitCanAttack,"player",unit)~=false and read(UnitIsDeadOrGhost,unit)~=true
                    and read(UnitAffectingCombat,unit)~=false then
                    count=count+1
                    if read(UnitIsUnit,unit,"target")==true then found=true end
                end
            elseif kind==255 then
                if read(UnitCanAttack,"player",unit)~=false then complete=false end
            elseif kind>=1 and kind<=8 then
                local dead,combat=read(UnitIsDeadOrGhost,unit),read(UnitAffectingCombat,unit)
                if dead==false and combat==true then
                    count=count+1
                    if read(UnitIsUnit,unit,"target")==true and kind==code then found=true end
                elseif dead==nil or combat==nil then complete=false end
            end
        elseif exists~=false and exists~=nil then complete=false end
    end
    if native then return count<=2 and found and complete and 32 or 0 end
    return (count>=3 and 16 or 0)+(found and complete and 32 or 0)
end

function paladin.capture()
    local group=ns.features.GroupContext
    local S=ns.state
    -- Explicit diagnostic collection only. Existing scans preserve bars/macros/keys.
    local combat=group.read(InCombatLockdown,1)
    if combat.status=="observed" and combat.value==false and type(S.discoverBindings)=="function" then S.discoverBindings() end
    local api=type(C_Spell)=="table" and C_Spell or {}
    local book=type(C_SpellBook)=="table" and C_SpellBook or {}
    local snapshot={class=group.read(UnitClass,2,"player"),level=group.read(UnitLevel,1,"player"),combat=group.read(InCombatLockdown,1),mainHandAttackSpeed=group.read(UnitAttackSpeed,1,"player"),mainHandItem=group.read(GetInventoryItemID,1,"player",16),shieldItem=group.read(GetInventoryItemID,1,"player",17),spells={}}
    local heals={}
    for _,spec in ipairs(paladin.specs) do
        local ok,info=false,nil
        if type(api.GetSpellInfo)=="function" then ok,info=pcall(api.GetSpellInfo,spec.name) end
        local id=ok and group.field(info,"spellID") or {status="error"}
        local spell={key=spec.key,name=spec.name,id=id,castTimeMs=group.field(info,"castTime"),minimumRange=group.field(info,"minRange"),maximumRange=group.field(info,"maxRange"),learned={status="unknown"},usable={status="unknown"},insufficientPower={status="unknown"},targetRange={status="unknown"}}
        if id.status=="observed" and type(id.value)=="number" then
            spell.learned=group.read(book.IsSpellKnown or IsSpellKnown,1,id.value)
            spell.usable,spell.insufficientPower=ns.features.RangeTracking.readUsability(api.IsSpellUsable or IsUsableSpell,id.value)
            spell.targetRange=ns.features.RangeTracking.readRange(api.IsSpellInRange or IsSpellInRange,api.IsSpellInRange and id.value or spec.name,"target")
        end
        spell.bindings={}
        for _,mapping in ipairs(S.setupMappings or {}) do
            local mappedID,mappedName=group.field(mapping,"id"),group.field(mapping,"name")
            if (id.status=="observed" and mappedID.status=="observed" and mappedID.value==id.value) or (mappedName.status=="observed" and mappedName.value==spec.name) then
                spell.bindings[#spell.bindings+1]={id=mappedID,slot=group.field(mapping,"slot"),key=group.field(mapping,"key"),key2=group.field(mapping,"key2"),kind=group.field(mapping,"kind"),action=group.field(mapping,"action")}
            end
        end
        spell.bindingScan=group.read(function() return S.bindingsValid end,1)
        spell.bindingScanCombat=combat
        snapshot.spells[#snapshot.spells+1]=spell
        if spec.healing then heals[#heals+1]=spell end
    end
    snapshot.party=group.capture(heals)
    return snapshot
end
local function signal(value)
    return value and value.status=="observed" and tostring(value.value) or value and value.status or "unknown"
end
function paladin.report()
    local snapshot=paladin.capture()
    local lines={"Feuxton Paladin/party capability probe", "Class: "..signal(snapshot.class).." | Level: "..signal(snapshot.level).." | Combat: "..signal(snapshot.combat),"Main-hand attack speed (may include haste): "..signal(snapshot.mainHandAttackSpeed),"Main-hand item: "..signal(snapshot.mainHandItem).." | Offhand item: "..signal(snapshot.shieldItem)}
    lines[#lines+1]="Preview error: "..(paladin.lastPreviewError or "none").." | Cached base delay ms: "..(paladin.weaponDelayMs or 0).." | Native absence: awaiting live rank-family validation"
    for _,spell in ipairs(snapshot.spells) do
        lines[#lines+1]=spell.name..": ID="..signal(spell.id).." | Learned="..signal(spell.learned).." | Cast ms="..signal(spell.castTimeMs).." | Range="..signal(spell.minimumRange).."-"..signal(spell.maximumRange).." | Usable="..signal(spell.usable).." | Mana shortage="..signal(spell.insufficientPower).." | Enemy range="..signal(spell.targetRange)
        lines[#lines+1]="  Binding scan="..signal(spell.bindingScan).." | Collected in combat="..signal(spell.bindingScanCombat).." | Mappings="..#spell.bindings
        for _,binding in ipairs(spell.bindings) do lines[#lines+1]="  Binding: "..signal(binding.key).." / "..signal(binding.key2).." | Bound ID="..signal(binding.id).." | Slot="..signal(binding.slot).." | Kind="..signal(binding.kind).." | Action="..signal(binding.action) end
    end
    lines[#lines+1]="Party: "..signal(snapshot.party.groupCount).." | Raid: "..signal(snapshot.party.inRaid)
    for _,member in ipairs(snapshot.party.members) do
        lines[#lines+1]=member.unit..": Exists="..signal(member.exists).." | Name="..signal(member.name).." | Identity="..signal(member.identity).." | Class="..signal(member.class)
        lines[#lines+1]="  Is self="..signal(member.isPlayer).." | Is focus="..signal(member.isFocus).." | Main tank assignment="..signal(member.mainTank)
        lines[#lines+1]="  Dead="..signal(member.dead).." | Connected="..signal(member.connected).." | Visible="..signal(member.visible).." | Assistable="..signal(member.assistable).." | Combat="..signal(member.combat).." | Role="..signal(member.role)
        lines[#lines+1]="  Health="..signal(member.health).." / "..signal(member.maximumHealth).." | Fraction="..signal(member.healthFraction)
        for _,key in ipairs({"paladin.holyLight","paladin.flashLight"}) do lines[#lines+1]="  "..key.." range to this member="..signal(member.ranges[key]) end
        for index,aura in ipairs(member.auras) do lines[#lines+1]="  Aura "..index..": "..(aura.status or "ID="..signal(aura.spellID).." Name="..signal(aura.name)) end
    end
    lines[#lines+1]="Restricted health/aura data requires native HUD widgets; it is never treated as absent or zero. This command sends no gameplay keys."
    return table.concat(lines,"\n")
end
if type(SlashCmdList)=="table" then
SLASH_FEUXTONPALADIN1="/feuxtonpaladinprobe"
SlashCmdList.FEUXTONPALADIN=function()
    local ok,text=pcall(paladin.report)
    if not ok then print("Feuxton: Paladin/party probe failed.");return end
    if type(FeuxtonDB)~="table" then FeuxtonDB={} end
    FeuxtonDB.paladinPartyReport=text
    FeuxtonDB.paladinPartyReportAt=type(GetServerTime)=="function" and ns.features.GroupContext.read(GetServerTime,1) or nil
    FeuxtonDB.paladinPartyReportVersion=2
    local S=ns.state
    if not S.panel or not S.edit then print("Feuxton: diagnostic window not ready.");return end
    S.edit:SetText(text);S.panel:Show();S.edit:SetFocus();S.edit:HighlightText()
end
end


-- HHP5 observation stream. The desktop owns foreground-only input; Lua sends no casts.
paladin.previewKeys={};paladin.packetKeys={}
for i,key in ipairs(ns.spellCatalog.PALADIN.previewKeys) do paladin.previewKeys[i]=key:match("%.(.+)") end
for i,key in ipairs(ns.spellCatalog.PALADIN.packetKeys) do paladin.packetKeys[i]=key:match("%.(.+)") end
local protectionKeys={unpack(paladin.packetKeys)}
for _,key in ipairs(ns.spellCatalog.PALADIN.protectionKeys) do protectionKeys[#protectionKeys+1]=key:match("%.(.+)") end
local retKeys={unpack(paladin.packetKeys)}
retKeys[#retKeys+1]="hammerWrath"
local ordinaryKeys={unpack(paladin.packetKeys)}
local utilitySlots={}
for index,key in ipairs(ns.spellCatalog.PALADIN.utilityKeys) do
    local short=key:match("%.(.+)")
    utilitySlots[short]=index
    for _,keys in ipairs({ordinaryKeys,retKeys,protectionKeys}) do keys[#keys+1]=short end
end
for _,keys in ipairs({ordinaryKeys,retKeys,protectionKeys}) do keys[#keys+1]="divineShield" end
local trialKeys={}
for _,keys in ipairs({ordinaryKeys,retKeys,protectionKeys}) do
    local extended={unpack(keys)}
    for _,spec in ipairs(trial.spells) do extended[#extended+1]=spec.key:sub(9) end
    trialKeys[keys]=extended
end
local baseSlots=#paladin.packetKeys
local protectionCount=#ns.spellCatalog.PALADIN.protectionKeys
local utilityCount=#ns.spellCatalog.PALADIN.utilityKeys
local firstUtility=baseSlots+protectionCount+1
-- Align every spell on the same column grid. Utility dials and auras share
-- the space above the four range signals, leaving room for the hover timer.
local nativeSplit,primaryCount,columnPitch=28,14,44
local gridLeft,primaryColumns=6,10
local utilityLeft=gridLeft+(primaryCount%primaryColumns)*columnPitch
local utilityColumns=math.floor((500-utilityLeft)/columnPitch)
local finalTile=firstUtility+utilityCount -- Divine Shield

-- Keep the movable link anchored at its header. All fixed timing and name
-- widgets come before the optional vitals, whose last slots remain clear.
function paladin.configureRectangle(profile)
    local timing=profile.nativeVitalsTop
    profile.key="paladin-500-v2"
    profile.marker={1,16/255,32/255}
    profile.packedVitals=true
    profile.hoverClockX=utilityLeft+(finalTile-primaryCount-utilityColumns)*columnPitch
    profile.nativeSignalsTop=timing
    profile.nativeNameTop=timing+profile.nativeSignalsHeight
    profile.nativeVitalsTop=profile.nativeNameTop+profile.nativeNameHeight
    profile.nativeReferenceTop=profile.nativeVitalsTop+4
    profile.footerTop=profile.nativeNameTop-20
    profile.height=profile.nativeVitalsTop+profile.nativeVitalsHeight
end

local compactArt
local secondaryTiles={}
local function nativeBand(S,y)
    if y<nativeSplit then return S.paladinNativePanel,y end
    return S.paladinNativeTail,y-nativeSplit
end
local function nativeTileOrigin(index)
    if index<=primaryCount then
        local slot=index-1
        return gridLeft+slot%primaryColumns*columnPitch,4+math.floor(slot/primaryColumns)*24
    end
    local slot=index-primaryCount-1
    if compactArt then return utilityLeft+slot%utilityColumns*columnPitch,nativeSplit+math.floor(slot/utilityColumns)*20 end
    return 186+slot%9*34,28+math.floor(slot/9)*20
end
local function nativeAuraOrigin(index)
    local x,y=nativeTileOrigin(index)
    if index<=primaryCount then return x+36,y end
    if compactArt then return x+30,y end
    return x+10,y+6
end
local shieldX,holyShieldX,forbearanceX=446,462,474
paladin.bindingCode=ns.state.compactBindingCode
-- Restricted remaining time goes directly through the native color API. Lua
-- never compares or serializes it. Orange means no supported rendering path.
function paladin.renderHealWindows(readings,healMs,S)
    for i=1,2 do
        local tile=paladin.nativeTiles[i];local pixel=tile.healWindow
        if not pixel then
            local x,y=nativeTileOrigin(i)
            pixel=S.paladinNativePanel:CreateTexture(nil,"OVERLAY");pixel:SetSize(4,4);pixel:SetPoint("TOPLEFT",x+30,-y-16);tile.healWindow=pixel
        end
        pixel:SetColorTexture(1,.65,0,1)
        if healMs>0 then pcall(function()
            -- Fixed user policy: both damage cooldowns must have at least
            -- 2.5 seconds remaining, independent of update rate/cast rank.
            local threshold=2.5
            if tile.windowThreshold~=threshold then
                local curve=C_CurveUtil.CreateColorCurve();curve:SetType(Enum.LuaCurveType.Step)
                curve:AddPoint(0,CreateColor(1,0,0,1));curve:AddPoint(threshold,CreateColor(0,1,0,1))
                tile.windowCurve=curve;tile.windowThreshold=threshold
            end
            local duration=C_Spell.GetSpellCooldownDuration(readings[i].bound,true)
            local color=duration:EvaluateRemainingDuration(tile.windowCurve)
            pixel:SetColorTexture(color:GetRGBA())
        end) end
    end
end
local auraSlots={[3]=true,[4]=true,[5]=true,[7]=true,[10]=true,[11]=true,[12]=true,[14]=true,[17]=true}

-- Static weapon tooltip speed is the base delay. UnitAttackSpeed includes haste.
-- Missing, secret, localized or conflicting tooltip lines remain unknown.
function paladin.refreshWeapon()
    paladin.weaponID,paladin.weaponDelayMs=0,0
    local S=ns.state;local group=ns.features.GroupContext
    if S.readableCall(InCombatLockdown)~=false then return end
    local item=group.read(GetInventoryItemID,1,"player",16)
    if item.status~="observed" or type(item.value)~="number" or item.value<=0 or item.value>=2147483648 or item.value~=math.floor(item.value) then return end
    paladin.weaponID=item.value
    local api=type(C_TooltipInfo)=="table" and C_TooltipInfo or {}
    local ok,data=pcall(api.GetInventoryItem or function() end,"player",16)
    if not ok or S.isSecret(data) or type(data)~="table" then return end
    local lines;ok,lines=pcall(function() return data.lines end)
    if not ok or S.isSecret(lines) or type(lines)~="table" then return end
    local found
    for i=1,80 do
        local line;ok,line=pcall(function() return lines[i] end)
        if not ok or S.isSecret(line) then return end
        if line==nil then break end
        local text=group.text(group.field(line,"rightText"),100)
        local speed=tonumber(text:match("^%s*Speed%s+(%d+%.?%d*)%s*$"))
        if speed then
            local ms=math.floor(speed*1000+0.5)
            if ms<500 or ms>10000 or (found and found~=ms) then return end
            found=ms
        end
    end
    paladin.weaponDelayMs=found or 0
end

-- PLAYER_SWING is a native clock anchor, not proof that damage landed or that
-- a seal was consumed. Preserve that distinction in the read-only transport.
local function publicNumber(S,value,minimum,maximum)
    return not S.isSecret(value) and type(value)=="number" and value==value and value>=minimum and value<=maximum
end

-- Bulwark is an absorb, so aura presence alone cannot postpone a real heal.
-- Publish positive recovery proof only for the exact aura's readable capacity
-- and lifetime. Restricted or unavailable values leave the LoH fallback open.
function paladin.bulwarkRecoveryProof(S,group,spellID)
    local api=type(C_UnitAuras)=="table" and C_UnitAuras or {}
    if type(api.GetPlayerAuraBySpellID)~="function" or not publicNumber(S,spellID,1,2147483647) then return false end
    local ok,aura=pcall(api.GetPlayerAuraBySpellID,spellID)
    if not ok or S.isSecret(aura) or type(aura)~="table" then return false end
    local id=group.field(aura,"spellId")
    local expires=group.field(aura,"expirationTime")
    local now=S.readableCall(GetTime)
    if id.value~=spellID or not publicNumber(S,now,0,math.huge) or now==math.huge
        or not publicNumber(S,expires.value,now+3,now+60) then return false end
    local pointsOK,points=pcall(function() return aura.points end)
    if not pointsOK or S.isSecret(points) or type(points)~="table" then return false end
    local absorbOK,absorb=pcall(function() return points[1] end)
    local maximum=group.read(UnitHealthMax,1,"player")
    return absorbOK and publicNumber(S,maximum.value,1,2147483647)
        and publicNumber(S,absorb,maximum.value/4,2147483647)
end

function paladin.resetSwingClock()
    local previous=paladin.swingClock
    paladin.swingClock={sequence=previous and previous.sequence or 0}
end
function paladin.observeSwingClock(duration,hand)
    local S=ns.state;local group=ns.features.GroupContext
    if not publicNumber(S,hand,0,2) or hand~=math.floor(hand) then paladin.resetSwingClock();return end
    if hand~=0 then return end
    local previous=paladin.swingClock or {sequence=0}
    local clock={sequence=(previous.sequence+1)%4294967296}
    local now=S.readableCall(GetTime)
    if publicNumber(S,now,0,math.huge) and now~=math.huge then clock.at=now end
    if publicNumber(S,duration,0.001,60) then clock.durationMs=math.floor(duration*1000+0.5) end
    local generation=S.auraGeneration
    local exists=group.read(UnitExists,1,"target")
    local dead=group.read(UnitIsDeadOrGhost,1,"target")
    local attackable=group.read(UnitCanAttack,1,"player","target")
    if publicNumber(S,generation,0,255) and generation==math.floor(generation)
        and exists.status=="observed" and exists.value==true and dead.status=="observed" and dead.value==false
        and attackable.status=="observed" and attackable.value==true then clock.targetGeneration=generation end
    paladin.swingClock=clock
end
function paladin.swingClockBytes()
    local S=ns.state;local clock=paladin.swingClock or {sequence=0};local flags=paladin.swingClockRegistered and 1 or 0
    local age,duration,generation=65535,65535,0
    local now=S.readableCall(GetTime)
    if flags==1 and publicNumber(S,now,0,math.huge) and now~=math.huge and clock.at and now>=clock.at then
        flags=flags+2;age=math.min(65534,math.floor((now-clock.at)*1000))
        if clock.durationMs then flags=flags+4;duration=clock.durationMs end
        if clock.targetGeneration then flags=flags+8;generation=clock.targetGeneration end
    end
    return S.bytes(flags,1)..S.bytes(clock.sequence,4)..S.bytes(age,2)..S.bytes(duration,2)..S.bytes(generation,1)
end

-- Draw dial bases above the black panel fill, beneath the native swipe.
-- Same-layer ordering can leave every ready spell reading solid black.
local function nativeCooldown(parent,dial)
    local cooldown=CreateFrame("Cooldown",nil,parent,"CooldownFrameTemplate")
    cooldown:SetAllPoints(dial)
    cooldown:SetDrawEdge(false);cooldown:SetDrawSwipe(true)
    cooldown:SetSwipeColor(0,0,0,1);cooldown:SetHideCountdownNumbers(true)
    return cooldown
end
-- The two extra GCD dials and four exact-rank filters fit in the unused
-- corners of the existing 500 px panel, clear of stamp and shield records.
local function initializeTrial(panel)
    local frame=CreateFrame("Frame",nil,panel)
    frame:SetAllPoints(panel);frame:Hide()
    trial.frame=frame
    local function dot(layer,size,x,y)
        local t=frame:CreateTexture(nil,layer)
        t:SetSize(size,size);t:SetPoint("TOPLEFT",x,-y)
        return t
    end
    for i=1,4 do dot("ARTWORK",8,446+(i-1)*9,20):SetColorTexture(0,.25,1,1) end
    trial.tiles={}
    for i,spec in ipairs(trial.spells) do
        local tile={visualSignals={},dial=dot("BORDER",8,482+(i-1)*9,20),icon=dot("ARTWORK",4,132+(i-1)*6,0)}
        tile.cooldown=nativeCooldown(frame,tile.dial)
        for j=1,4 do
            local signal=dot("OVERLAY",4,70+(i-1)*24+(j-1)*6,0)
            ns.features.RangeTracking.initialize(signal,1,.65,0,1)
            tile.visualSignals[j]=signal
        end
        trial.tiles[spec.key]=tile
    end
end
local function initializeNative(S)
    local panel=CreateFrame("Frame",nil,S.hud);S.paladinNativePanel=panel
    panel:SetSize(500,68);panel:SetPoint("TOPLEFT",S.hud,"TOPLEFT",0,-626);panel:Hide()
    local tail=CreateFrame("Frame",nil,panel);S.paladinNativeTail=tail
    tail:SetSize(500,68-nativeSplit);tail:SetPoint("TOPLEFT",panel,"TOPLEFT",0,-nativeSplit)
    local bg=panel:CreateTexture(nil,"BACKGROUND");bg:SetPoint("TOPLEFT",0,0);bg:SetSize(500,nativeSplit);bg:SetColorTexture(0,0,0,1)
    local lower=tail:CreateTexture(nil,"BACKGROUND");lower:SetAllPoints();lower:SetColorTexture(0,0,0,1)
    local function cell(layer,size,x,y)
        local band,offset=nativeBand(S,y)
        local region=band:CreateTexture(nil,layer)
        region:SetSize(size,size);region:SetPoint("TOPLEFT",x,-offset)
        return region
    end
    local function aura(x,y)
        local region=cell("ARTWORK",8,x,y);region:SetColorTexture(0,0.25,1,1)
        return region
    end
    local function rgbCells(count,x,y)
        local cells={}
        for i=1,count do
            local dot=cell("OVERLAY",4,x+(i-1)*6,y);dot:SetColorTexture(0,0,0,1);cells[i]=dot
        end
        return cells
    end
    for i,color in ipairs({{0,1,1},{1,0.5,0},{1,0,1}}) do
        cell("OVERLAY",4,4+(i-1)*6,0):SetColorTexture(color[1],color[2],color[3],1)
    end
    paladin.shieldSource=rgbCells(1,shieldX+10,6)[1]
    paladin.shieldAura=aura(shieldX,4)
    aura(holyShieldX,4)
    paladin.forbearanceSource=rgbCells(1,forbearanceX+10,6)[1]
    paladin.castIdentityCells=rgbCells(3,24,0)
    paladin.nativeStamp=rgbCells(4,44,0)
    paladin.divineShieldCells=rgbCells(6,446,12)
    paladin.divineShieldCancelCells=rgbCells(2,482,12)
    -- Dedicated DI witness above the shield records. It never joins the
    -- ordinary spell slots or acquires a self-cast binding.
    local intervention={dial=cell("BORDER",8,492,4),known=true,spellID=19752}
    intervention.cooldown=nativeCooldown(panel,intervention.dial)
    intervention.dial:Hide();intervention.cooldown:Hide()
    paladin.interventionTile=intervention
    initializeTrial(panel)
    local function spellTile(key,index)
        local x,y=nativeTileOrigin(index)
        local band,offset=nativeBand(S,y)
        local large=index<=primaryCount
        local size=large and 16 or 8
        local tile={icon=cell("ARTWORK",size,x,y),dial=cell("BORDER",size,x+(large and 18 or 0),y+(large and 0 or 8)),visualSignals={}}
        local spec=previewSpecs[key:sub(9)]
        tile.offGlobalCooldown=spec and spec.offGlobalCooldown==true or false
        tile.cooldown=nativeCooldown(band,tile.dial)
        if large or index==17 or index==firstUtility then tile.aura=aura(nativeAuraOrigin(index)) end
        for j=1,4 do
            local dot=cell("OVERLAY",4,x+(large and 0 or 10)+(j-1)*6,y+(large and 16 or 0))
            ns.features.RangeTracking.initialize(dot,1,.65,0,1);tile.visualSignals[j]=dot
        end
        if index~=17 then tile.manaCost=ns.features.SpellBridge.createManaCost(band,x,offset+(large and 20 or 16),28) end
        if not large then secondaryTiles[index]=tile end
        local use=S.attachSpellUse(band,tile.icon,key);use.useDot:ClearAllPoints();use.useDot:SetPoint("TOPRIGHT",tile.icon,"TOPRIGHT",0,0)
        return tile
    end
    paladin.nativeTiles={}
    for i,key in ipairs(paladin.packetKeys) do
        paladin.nativeTiles[i]=spellTile("paladin."..key,i)
    end
    paladin.protectionTiles={}
    for i,key in ipairs(ns.spellCatalog.PALADIN.protectionKeys) do
        paladin.protectionTiles[i]=spellTile(key,baseSlots+i)
    end
    paladin.utilityTiles={}
    for i,key in ipairs(ns.spellCatalog.PALADIN.utilityKeys) do
        paladin.utilityTiles[i]=spellTile(key,firstUtility+i-1)
    end
    paladin.divineShieldTile=spellTile("paladin.divineShield",finalTile)
end

function paladin.configureNativeBands(profile)
    local S=ns.state
    ns.paladinTopGeometry.point(S.paladinNativeTail,S.hud,0,profile.native+nativeSplit)
    if not profile.packedVitals or compactArt then return end
    -- Saved variables select the layout only after widget construction.
    -- Reposition once before native aura adoption, never on each tick.
    compactArt=true
    paladin.auraConfiguration=nil
    local function move(widget,x,y)
        widget:ClearAllPoints()
        widget:SetPoint("TOPLEFT",x,nativeSplit-y)
    end
    for index=primaryCount+1,finalTile do
        local tile=secondaryTiles[index]
        local x,y=nativeTileOrigin(index)
        tile.icon:SetSize(16,16)
        move(tile.icon,x,y)
        move(tile.dial,x+18,y)
        for j,dot in ipairs(tile.visualSignals) do move(dot,x+18+(j-1)*6,y+10) end
        if tile.aura then move(tile.aura,nativeAuraOrigin(index)) end
        if tile.manaCost then
            move(tile.manaCost.bar,x,y+16)
            move(tile.manaCost.valid,x+30,y+16)
        end
    end
end

local function paintRGB(cells,bytes)
    -- The checksum changes each tick, but the spell and binding bytes
    -- usually do not. Only remember complete public paints.
    local previous=cells.painted
    if previous==bytes then return end
    cells.painted=nil
    for i,dot in ipairs(cells) do
        local first=(i-1)*3+1
        local r,g,b=string.byte(bytes,first,i*3)
        local oldR,oldG,oldB
        if previous then oldR,oldG,oldB=string.byte(previous,first,i*3) end
        if oldR~=r or oldG~=g or oldB~=b then dot:SetColorTexture(r/255,g/255,b/255,1) end
    end
    cells.painted=bytes
end

local function renderNative(tile,bound,learned,chosen,info,S,rangeRead,rangeRaw,usableRead,usableRaw,manaRaw,rangeSource,usableSource,cooldownSample)
    tile.spellID=bound>0 and bound or nil;tile.known=learned.status=="observed" and learned.value or false
    S.renderSpellIcon(tile,info)
    S.renderCooldown(tile,false,cooldownSample)
    local rangeOK,usableOK=false,false
    -- Exact special-bar auras, Hammer of Wrath and verified macros use direct
    -- spell evidence. The special bar has no normal action-slot button.
    local direct=chosen and (chosen.managed or chosen.specialIndex or chosen.abilityKey=="paladin.hammerWrath" or chosen.hostileMacroSpell~=nil or chosen.selfMacroSpell~=nil)
    if direct then
        -- The public packet checks target range. Self/pet native indicators
        -- still need their own direct range query; usability has no unit.
        rangeOK,usableOK=ns.features.RangeTracking.render(tile.visualSignals,bound,chosen.unit,chosen.unit=="target" and rangeRead or nil,rangeRaw,usableRead,usableRaw,manaRaw,rangeSource,usableSource)
    elseif chosen and chosen.kind=="spell" then
        local button=chosen.button
        if button and S.readableCall(button.IsVisible,button)==true and S.safeField(button,"action")==chosen.slot then
            local hotkey=button.HotKey
            if type(hotkey)~="table" and type(hotkey)~="userdata" then hotkey=nil end
            local method=hotkey and type(hotkey.GetVertexColor)=="function" and "GetVertexColor" or "GetTextColor"
            rangeOK=S.mirrorColor(tile.visualSignals[1],hotkey,method,true)
            local icon=button.icon or button.Icon
            if type(icon)=="table" or type(icon)=="userdata" then usableOK=S.mirrorColor(tile.visualSignals[3],icon,"GetVertexColor",true) end
        end
    end
    local R=ns.features.RangeTracking
    -- Direct reads already clear failed pixels. Bar mirrors still need
    -- explicit unknown colors. Cyan is reserved for direct range proof.
    R.spellFlags(tile.visualSignals,rangeOK,usableOK,direct,false)
    if not direct then
        if not rangeOK then R.paintColor(tile.visualSignals[1],1,.65,0,1) end
        if not usableOK then R.paintColor(tile.visualSignals[3],1,.65,0,1) end
    end
end

local function retSignalContext(S)
    local echoes=S.setupTalentNames and S.setupTalentNames["Unsealed Wrath"]==true
    return not S.paladinProtectionActive and not S.paladinProtectionPending and (S.paladinRetributionActive or echoes),echoes
end
local function sameAuraReadings(current,previous)
    local nextSlot=1
    for i,reading in ipairs(current) do
        local old=previous[i]
        if not old or reading.name~=old.name or reading.bound~=old.bound or reading.learned~=old.learned or
                (reading.auraID or 0)~=(old.auraID or 0) then return false end
        nextSlot=i+1
    end
    return previous[nextSlot]==nil
end
-- Independent container so a Wisdom/Righteousness family slot cannot
-- consume the aura before the exact-rank witness has seen it.
local function trialSignals(enabled,S)
    if not enabled then
        if trial.active then trial.frame:Hide();trial.active=false;trial.lastSpiritAt=nil end
        return 0
    end
    if not trial.active then
        trial.frame:Show();trial.active=true
        trial.settledAt=GetTime()+.6
    end
    if not trial.configured and S.readableCall(InCombatLockdown)==false then
        trial.configured=true
        local ok=pcall(function()
            local container=CreateFrame("AuraContainer",nil,trial.frame,"CustomAuraContainerTemplate")
            container:SetAllPoints(trial.frame)
            local mask=0
            for i,id in ipairs(trial.auraIDs) do
                local x=446+(i-1)*9
                local added=pcall(container.AddAuraSlot,container,"paladin.ossuary"..i,"HELPFUL",
                    {candidateFilters={includeSpellIDs={[id]=true}},initializeFrame=function(button)
                        button:SetSize(8,8);button:SetPoint("TOPLEFT",container,"TOPLEFT",x,-20);button:EnableMouse(false)
                        local icon=button:CreateTexture(nil,"ARTWORK");icon:SetAllPoints(button);button:SetIcon(icon)
                        local signal=button:CreateTexture(nil,"OVERLAY");signal:SetAllPoints(button);signal:SetColorTexture(0,1,0,1)
                    end})
                if added then mask=mask+2^(i-1) end
            end
            container:SetUnit("player");container:SetEnabled(true)
            trial.mask=mask
            trial.settledAt=GetTime()+.6
        end)
        if not ok then trial.mask=0 end
    end
    return GetTime()>=trial.settledAt and trial.mask or 0
end
local function refreshNativeAuras(readings,wisdomID,bulwarkID,S)
    local protection=S.paladinProtectionActive==true
    local bulwarkKey=protection and "paladin.protectionBulwark" or "paladin.templarsBulwark"
    local retTiming,echoes=retSignalContext(S)
    local revision,complete=S.setupKnownSpellRevision or 0,S.setupBookAvailable==true
    local previous=paladin.auraConfiguration
    -- Compare public filter configuration without serializing every slot on every update.
    retTiming,echoes=not not retTiming,not not echoes
    if previous and previous.revision==revision and previous.complete==complete and previous.echoes==echoes and
            previous.retTiming==retTiming and previous.protection==protection and previous.wisdomID==wisdomID and previous.bulwarkID==bulwarkID and
            sameAuraReadings(readings,previous.readings) then return end
    if S.readableCall(InCombatLockdown)~=false then
        paladin.auraConfiguration=nil;paladin.auraMask=0;paladin.auraAbsenceMask=0;paladin.wisdomAuraReady=false;paladin.combatAuraPage=nil
        return
    end
    paladin.auraConfiguration={revision=revision,complete=complete,retTiming=retTiming,echoes=echoes,protection=protection,
        wisdomID=wisdomID,bulwarkID=bulwarkID,readings=readings}
    paladin.auraMask=0;paladin.auraAbsenceMask=0;paladin.wisdomAuraReady=false;paladin.auraSettledAt=GetTime()+0.6
    paladin.signalAuraRevision=((paladin.signalAuraRevision or 0)+1)%4294967296
    paladin.combatAuraPage=nil
    if ns.retireNativeSignalAuras then pcall(ns.retireNativeSignalAuras,paladin) end
    local function retire(container)
        if not container then return end
        pcall(container.SetEnabled,container,false);pcall(container.SetUnit,container,nil);pcall(container.Hide,container)
    end
    retire(paladin.nativeAuras);retire(paladin.nativeTailAuras)
    paladin.nativeAuras,paladin.nativeTailAuras=nil,nil
    -- This is the only harmful player aura in this panel. Give it its
    -- own exact filter, independent of seal, echo and defensive pages.
    -- No Lua code reads the restricted button or its visibility.
    local panel=S.paladinNativePanel
    if paladin.forbearancePanel~=panel or not paladin.forbearanceContainer then
        retire(paladin.forbearanceContainer)
        paladin.forbearanceContainer,paladin.forbearancePanel,paladin.forbearanceSettledAt=nil,nil,nil
        local slot
        local registered=pcall(function()
            slot=CreateFrame("AuraContainer",nil,panel,"CustomAuraContainerTemplate")
            slot:SetPoint("TOPLEFT",panel,"TOPLEFT",forbearanceX,-4);slot:SetSize(8,8)
            slot:AddAuraSlot("paladin.forbearance","HARMFUL",{
                candidateFilters={includeSpellIDs={[25771]=true}},initializeFrame=function(button)
                    button:SetSize(8,8);button:SetPoint("TOPLEFT",slot,"TOPLEFT",0,0);button:EnableMouse(false)
                    local signal=button:CreateTexture(nil,"OVERLAY")
                    signal:SetAllPoints(button);signal:SetColorTexture(0,1,0,1)
                end})
            slot:SetUnit("player");slot:SetEnabled(true)
        end)
        if registered then
            paladin.forbearanceContainer,paladin.forbearancePanel=slot,panel
            -- A new page of helpful auras must not hide an already settled debuff.
            paladin.forbearanceSettledAt=GetTime()+0.6
        else retire(slot) end
    end
    paladin.forbearanceAuraReady=paladin.forbearanceContainer~=nil
    local top,tail
    local function auraBand(y)
        local band,offset=nativeBand(S,y)
        local container
        if y<nativeSplit then container=top else container=tail end
        if not container then
            container=CreateFrame("AuraContainer",nil,band,"CustomAuraContainerTemplate")
            if y<nativeSplit then top=container else tail=container end
            container:SetAllPoints(band)
        end
        return container,offset
    end
    local ok=pcall(function()
        local root=auraBand(0)
        local mask,absence=0,0
        local echoFilters={{"paladin.echoFury",1311701},{"paladin.echoRighteousness",1311704}}
        -- Keep the five-slot page. Bulwark takes precedence for hybrid
        -- builds. Protection has its own permanently reserved defensive page.
        local commandSlot=retTiming and echoes and not bulwarkID
        local fifth=commandSlot and "paladin.echoCommand" or "paladin.templarsBulwark"
        local retired=commandSlot and "paladin.templarsBulwark" or "paladin.echoCommand"
        if commandSlot then echoFilters[3]={"paladin.echoCommand",1311703} end
        local function reserveAuraPage(keys)
            local wanted
            for _,key in ipairs(keys) do
                local index=ns.declareNativeSignalAura(paladin,key,"player",paladin.signalAuraRevision,"HELPFUL",0,key==fifth and retired or nil)
                if not index then return nil end
                local candidate=math.floor((index-1)/5)
                if wanted and candidate~=wanted then return nil end
                wanted=candidate
            end
            return wanted
        end
        local _,page=pcall(reserveAuraPage,{"paladin.sealRighteousness","paladin.sealFury",echoFilters[1][1],echoFilters[2][1],fifth})
        local _,defensivePage=pcall(reserveAuraPage,{"paladin.divineProtection","paladin.blessingProtection","paladin.divineShield","paladin.holyShield","paladin.protectionBulwark"})
        if retTiming and type(page)=="number" then paladin.combatAuraPage=page end
        if protection and type(defensivePage)=="number" then paladin.combatAuraPage=defensivePage end
        for i,reading in ipairs(readings) do
            if (auraSlots[i] or i==19 or i==20) and reading.learned==true then
                local ids={[reading.bound]=true}
                for _,spell in ipairs(S.setupKnownSpells or {}) do if spell.name==reading.name then ids[spell.id]=true end end
                local knownHolyShield=i==20 and holyShieldRanks[reading.bound]
                if knownHolyShield then for id in pairs(holyShieldRanks) do ids[id]=true end end
                -- A public player aura identifies this server's actual aura ID,
                -- which can differ from the cast ID. Only a verified identity
                -- or the complete known Holy Shield family qualifies absence.
                if reading.auraID then ids[reading.auraID]=true end
                local confirmsAbsence=reading.auraID or knownHolyShield
                if confirmsAbsence then absence=absence+2^(i-1) end
                local slotX,slotY
                if i>=19 then slotX,slotY=i==20 and holyShieldX or shieldX,4
                else slotX,slotY=nativeAuraOrigin(i) end
                local container,offset=auraBand(slotY)
                local auraKey=i==20 and "paladin.holyShield" or i==19 and "paladin.divineShield" or "paladin."..paladin.packetKeys[i]
                local signalIndex
                local timedProtection=protection and (i==14 or i==17 or i==19)
                if ns.declareNativeSignalAura and (i~=19 or timedProtection) then
                    local declared,index=pcall(ns.declareNativeSignalAura,paladin,auraKey,"player",paladin.signalAuraRevision,"HELPFUL",(confirmsAbsence or timedProtection) and 2 or 1)
                    if declared then signalIndex=index end
                end
                container:AddAuraSlot(auraKey,"HELPFUL",{candidateFilters={includeSpellIDs=ids},initializeFrame=function(button)
                    button:SetSize(8,8);button:SetPoint("TOPLEFT",container,"TOPLEFT",slotX,-offset);button:EnableMouse(false)
                    local icon=button:CreateTexture(nil,"ARTWORK");icon:SetAllPoints(button);button:SetIcon(icon)
                    local signal=button:CreateTexture(nil,"OVERLAY");signal:SetAllPoints(button);signal:SetColorTexture(0,1,0,1)
                    if signalIndex and ns.attachNativeSignalAura then pcall(ns.attachNativeSignalAura,signalIndex,button) end
                end})
                mask=mask+2^(i-1)
            end
        end
        if wisdomID then
            local x,y=nativeAuraOrigin(firstUtility)
            local container,offset=auraBand(y)
            -- All three verified self-applied Wisdom ranks share this slot so
            -- manual rank changes cannot be mistaken for absence in combat.
            container:AddAuraSlot("paladin.sealWisdom","HELPFUL",{candidateFilters={includeSpellIDs=wisdomRanks},initializeFrame=function(button)
                button:SetSize(8,8);button:SetPoint("TOPLEFT",container,"TOPLEFT",x,-offset);button:EnableMouse(false)
                local icon=button:CreateTexture(nil,"ARTWORK");icon:SetAllPoints(button);button:SetIcon(icon)
                local signal=button:CreateTexture(nil,"OVERLAY");signal:SetAllPoints(button);signal:SetColorTexture(0,1,0,1)
            end})
        end
        -- Exact Forever aura IDs. Restricted durations and counts stay on
        -- the existing native widgets.
        local function exactTimedAura(key,id)
            if not ns.declareNativeSignalAura or not ns.attachNativeSignalAura then return false end
            local declared,signalIndex=pcall(ns.declareNativeSignalAura,paladin,key,"player",paladin.signalAuraRevision,"HELPFUL",2)
            if not declared or not signalIndex then return false end
            return pcall(root.AddAuraSlot,root,key,"HELPFUL",{candidateFilters={includeSpellIDs={[id]=true}},initializeFrame=function(button)
                button:SetSize(1,1);button:SetPoint("TOPLEFT",root,"TOPLEFT",0,0);button:EnableMouse(false)
                local icon=button:CreateTexture(nil,"ARTWORK");icon:SetAllPoints(button);icon:SetAlpha(0);button:SetIcon(icon)
                pcall(ns.attachNativeSignalAura,signalIndex,button)
            end})
        end
        if retTiming and echoes then
            for _,echo in ipairs(echoFilters) do
                exactTimedAura(echo[1],echo[2])
            end
        end
        -- Aura page visibility freezes in combat. Bulwark needs this page
        -- before a pull even in Protection, without pinning cooldown pages.
        local bulwarkPage=protection and defensivePage or page
        if bulwarkID and type(bulwarkPage)=="number" and exactTimedAura(bulwarkKey,bulwarkID) then paladin.combatAuraPage=bulwarkPage end
        root:SetUnit("player");root:SetEnabled(true)
        if tail then tail:SetUnit("player");tail:SetEnabled(true) end
        paladin.auraMask=mask;paladin.auraAbsenceMask=absence
    end)
    if ok then paladin.nativeAuras,paladin.nativeTailAuras=top,tail;paladin.wisdomAuraReady=wisdomID~=nil
    else paladin.combatAuraPage=nil;retire(top);retire(tail) end
end

function paladin.initializePreview()
    local S=ns.state;local group=ns.features.GroupContext
    local panel=CreateFrame("Frame",nil,S.hud);S.paladinPanel=panel;panel:SetSize(668,12);panel:SetPoint("TOPLEFT",S.hud,"TOPLEFT",0,-614)
    local background=panel:CreateTexture(nil,"BACKGROUND");background:SetAllPoints();background:SetColorTexture(0,0,0,1)
    initializeNative(S)
    local tick,total,weaponRetry=0,0,0
    local mappingSource,mappingCandidates
    local function previewBinding(spec,id)
        if S.bindingsValid and (spec.key=="paladin.blessingProtection" or spec.key=="paladin.layHands") then
            local family="PALADIN:"..spec.name
            local chosen=S.managedSpells.deliveries[family]
            if chosen and chosen.playerContextSelf then
                -- Both keys can be current. Choose which can deliver self
                -- from this update without sending a target-selection key.
                if chosen.id==id then return S.managedSpells.delivery("PALADIN",spec.name) end
                local fallback=S.managedSpells.entries[family]
                if currentManaged(fallback) then return fallback end
                return
            end
        end
        local mappings=S.bindingsValid and S.setupMappings or nil
        if mappings~=mappingSource then
            mappingSource,mappingCandidates=mappings,mappings and {} or nil
        end
        if not mappings then return end
        local candidates=mappingCandidates[spec]
        if not candidates or candidates.id~=id then
            -- Discovery publishes a new mapping array after refreshing delivery identities.
            candidates={id=id}
            for _,mapping in ipairs(mappings) do
                local correctTarget=not spec.harmfulOnly or mapping.harmfulOnly==true or mapping.hostileMacroSpell==spec.name
                if spec.ossuary and not mapping.managed and mapping.kind~="spell" and mapping.selfMacroSpell~=spec.name then correctTarget=false end
                if correctTarget and S.spellRankMatches(spec,mapping.id) and ((id>0 and mapping.id==id) or (not mapping.playerOwned and mapping.name==spec.name)) then
                    candidates[#candidates+1]=mapping
                end
            end
            mappingCandidates[spec]=candidates
        end
        local chosen
        for _,mapping in ipairs(candidates) do
            -- Recheck the actual action and key on every observation, including in combat.
            if mapping.key and (not chosen or mapping.playerOwned and not chosen.playerOwned or
                mapping.playerOwned==chosen.playerOwned and chosen.kind~="spell" and mapping.kind=="spell") and S.mappingCurrent(mapping) then
                chosen=mapping
            end
        end
        return chosen
    end
    panel:RegisterEvent("PLAYER_LOGIN");panel:RegisterEvent("PLAYER_EQUIPMENT_CHANGED");panel:RegisterEvent("PLAYER_REGEN_ENABLED")
    for _,event in ipairs({"PLAYER_ENTERING_WORLD","PLAYER_DEAD","PLAYER_LEAVE_COMBAT","PLAYER_SWING"}) do pcall(panel.RegisterEvent,panel,event) end
    paladin.swingClockRegistered=S.readableCall(panel.IsEventRegistered,panel,"PLAYER_SWING")==true
    paladin.resetSwingClock()
    panel:SetScript("OnEvent",function(self,event,slot,hand)
        if event=="PLAYER_SWING" then
            if group.text(group.read(UnitClass,2,"player"),16)=="PALADIN" then paladin.observeSwingClock(slot,hand) end
            return
        end
        if event=="PLAYER_LOGIN" or event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_DEAD" or event=="PLAYER_LEAVE_COMBAT" or event=="PLAYER_EQUIPMENT_CHANGED" then paladin.resetSwingClock() end
        if event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_DEAD" or event=="PLAYER_LEAVE_COMBAT" then return end
        if event=="PLAYER_EQUIPMENT_CHANGED" and (S.isSecret(slot) or slot~=16) then return end
        if event=="PLAYER_REGEN_ENABLED" and (paladin.weaponDelayMs or 0)>0 then return end
        if group.text(group.read(UnitClass,2,"player"),16)=="PALADIN" then pcall(paladin.refreshWeapon) end
    end)
    -- Diagnostic scopes exist only during this synchronous preview render.
    -- OFF still calls the original helpers and does not read a profiling clock.
    local previewProfile
    local function timedPart(part,original,...)
        local context=previewProfile
        local start=S.profileClock()
        local ok,reason=pcall(original,...)
        local finish=S.profileClock()
        if start and finish and finish>=start then context[part]=context[part]+finish-start
        else context.valid=false end
        if not ok then error(reason,0) end
    end
    -- Preserve return arity and native scalars on the Lua stack only. No
    -- raw API result is inspected, put in a table or retained by diagnostics.
    local function finishValues(part,start,...)
        local context=previewProfile;local finish=S.profileClock()
        if start and finish and finish>=start then context[part]=context[part]+finish-start
        else context.valid=false end
        return ...
    end
    local function timedValues(part,original,...)
        local start=S.profileClock()
        return finishValues(part,start,original(...))
    end
    local function valueScope(part,original)
        if type(original)~="function" then return original end
        return function(...)return timedValues(part,original,...)end
    end
    local function timedNative(...)timedPart("native",renderNative,...)end
    local function timedMana(...)timedPart("native",ns.features.SpellBridge.renderManaCost,...)end
    local function timedHeal(...)timedPart("native",paladin.renderHealWindows,...)end
    local function timedRGB(...)timedPart("native",paintRGB,...)end
    local function timedAuras(...)timedPart("auras",refreshNativeAuras,...)end
    local function bindingSelection(spec,id)
        local chosen=previewBinding(spec,id)
        local visualChosen=chosen
        local key=chosen and chosen.key or "";local keyCode=paladin.bindingCode(key)
        if keyCode==0 then chosen=nil end
        return chosen,visualChosen,keyCode
    end
    local function encodeRecord(bound,chosen,keyCode,flags)
        return S.bytes(bound,4)..S.bytes(chosen and chosen.slot or 0,2)..S.bytes(chosen and (chosen.kind=="spell" and 1 or 2) or 0,1)..S.bytes(keyCode,2)..S.bytes(flags,2)
    end
    local function render()
        if group.text(group.player("class"),16)~="PALADIN" then S.publishTransportPacket(ns.wire.ids.paladinPreview,nil);S.paladinNativePanel:Hide();return end
        if previewProfile then previewProfile.active=true end
        local drawNative=previewProfile and timedNative or renderNative
        local drawMana=previewProfile and timedMana or ns.features.SpellBridge.renderManaCost
        local drawHeal=previewProfile and timedHeal or paladin.renderHealWindows
        local drawRGB=previewProfile and timedRGB or paintRGB
        local updateAuras=previewProfile and timedAuras or refreshNativeAuras
        S.paladinNativePanel:Show()
        if GetTime()>=weaponRetry and (paladin.weaponDelayMs or 0)==0 and S.readableCall(InCombatLockdown)==false then paladin.refreshWeapon();weaponRetry=GetTime()+1 end
        local api=type(C_Spell)=="table" and C_Spell or {};local book=type(C_SpellBook)=="table" and C_SpellBook or {}
        -- Profiling OFF only selects existing function references. The ON
        -- closures capture functions, never observations or restricted scalars.
        local readInfo=api.GetSpellInfo;local readKnown=book.IsSpellKnown or IsSpellKnown
        local readCooldown=api.GetSpellCooldown
        local readUsability=ns.features.RangeTracking.readUsability
        local readRange=ns.features.RangeTracking.observeRange
        local chooseBinding=bindingSelection;local validateKey=paladin.bindingCode
        local currentMapping=S.mappingCurrent
        local currentManaged=S.managedSpells and S.managedSpells.current
        local threatBinding=ns.features.Threat.readyBinding
        local encodeAbility=encodeRecord;local encodeChecksum=S.adler32
        if previewProfile then
            readInfo=valueScope("reads",readInfo);readKnown=valueScope("reads",readKnown)
            readCooldown=valueScope("reads",readCooldown)
            readUsability=valueScope("reads",readUsability);readRange=valueScope("reads",readRange)
            chooseBinding=valueScope("binding",chooseBinding);validateKey=valueScope("binding",validateKey)
            currentMapping=valueScope("binding",currentMapping);currentManaged=valueScope("binding",currentManaged)
            threatBinding=valueScope("binding",threatBinding)
            encodeAbility=valueScope("encoding",encodeAbility);encodeChecksum=valueScope("encoding",encodeChecksum)
        end
        tick=(tick+1)%4294967296
        local level=group.player("level");level=level.status=="observed" and type(level.value)=="number" and level.value>=1 and level.value<=100 and math.floor(level.value)==level.value and level.value or 0
        local swiftMode=swiftUnleashesSeal and 4 or 0
        local packet=ns.wire.schemas.paladinPreview..S.bytes(S.setupSession,4)..S.bytes(tick,4)..S.bytes(level,1)..S.bytes(S.updateRateMs,2)..S.bytes((S.bindingsValid and 2 or 0)+swiftMode,1)
        -- The first readable aura match owns the proc count, even if later rows are restricted.
        local protection=S.paladinProtectionActive==true
        local auras,auraIDs,complete={},{},false
        S.righteousFuryDueAt=nil
        local holyShieldCount,wrathStacks,continueWrath
        local B=ns.features.SpellBridge
        if type(C_UnitAuras)=="table" and type(C_UnitAuras.GetAuraDataByIndex)=="function" then
            for i=1,40 do
                local ok,aura=pcall(C_UnitAuras.GetAuraDataByIndex,"player",i,"HELPFUL")
                if not ok or S.isSecret(aura) then break end
                if aura==nil then complete=true;break end
                local name=S.safeField(aura,"name")
                if type(name)~="string" or name=="" or #name>80 then break end
                auras[name]=true
                local auraID=S.safeField(aura,"spellId")
                if type(auraID)=="number" and auraID>0 and auraID<2147483648 and math.floor(auraID)==auraID then auraIDs[name]=auraID end
                if protection and auraID==25780 then
                    -- Share the public scan. Restricted or timeless auras cannot request a refresh.
                    local expiry=group.field(aura,"expirationTime")
                    if expiry.status=="observed" and type(expiry.value)=="number" then
                        local now=GetTime()
                        if expiry.value>now and expiry.value-now<300 then S.righteousFuryDueAt=now end
                    end
                end
                if wrathStacks==nil and name=="Unsealed Wrath" then wrathStacks=B.stackCountFromAura("player",name,3,aura,group.scalar(auraID)) end
                if protection and name=="Holy Shield" then
                    local count=group.field(aura,"applications")
                    if count.status=="observed" and publicNumber(S,count.value,0,32) and math.floor(count.value)==count.value then holyShieldCount=count.value end
                end
                if i==40 then continueWrath=true end
            end
        end
        if wrathStacks==nil then
            if complete then wrathStacks=B.stackCountFromAura("player","Unsealed Wrath",3,nil)
            elseif continueWrath then wrathStacks=B.stackCount("player","Unsealed Wrath",3,41) end
        end
        paladin.rangeSpecs={};local nativeReadings={};local protectionRecords={};local utilityRecords={}
        local wisdomID,bulwarkID,utilityMask=nil,nil,0
        local verifyAuraIDs
        local last=paladin.auraConfiguration
        local prior=last and last.readings
        local healing=ns.features.Healing
        local divineShieldRecord
        local controlFuryID=0
        local controlAttacks=protection and {} or nil
        local retTiming=retSignalContext(S)
        local retClocks=retTiming and {} or nil
        local records=protection and protectionKeys or retTiming and retKeys or ordinaryKeys
        local inside,kind=group.playerInstance()
        local ossuary=paladin.inScholomance(inside,kind)
        local trialMask=trialSignals(ossuary,S)
        local trialRecords
        if ossuary then records=trialKeys[records];trialRecords={} end
        for index,shortKey in ipairs(records) do
            local divineShield=shortKey=="divineShield"
            local spec=previewSpecs[shortKey]
            local ok,info=pcall(readInfo or function() end,spec.ossuary and spec.rankIDs[1] or spec.name)
            local value=ok and S.safeField(info,"spellID")
            local id=type(value)=="number" and value>0 and value<math.huge and math.floor(value)==value and value or 0
            if not S.spellRankMatches(spec,id) then id=0 end
            local chosen,visualChosen,keyCode=chooseBinding(spec,id)
            local bound=chosen and chosen.id or id;bound=type(bound)=="number" and bound>0 and bound==math.floor(bound) and bound or 0
            if divineShield and bound>=2147483648 then bound=0;chosen=nil;visualChosen=nil;keyCode=0 end
            local learned=bound>0 and group.read(readKnown,1,bound) or {}
            local utilityIndex=utilitySlots[shortKey]
            local isLearned=learned.status=="observed" and learned.value==true
            if protection and shortKey=="sealFury" and isLearned and chosen and bound<2147483648 then controlFuryID=bound end
            local slot=controlAttacks and attackIndex[shortKey]
            if slot and isLearned and chosen and bound<2147483648 and S.spellRankMatches(spec,bound) then
                controlAttacks[slot]=bound
            end
            if not utilityIndex or isLearned and utilitySpellIDs[shortKey][bound] then
            local usable,mana,usableRead,usableRaw,manaRaw,usableSource
            if bound>0 then usable,mana,usableRead,usableRaw,manaRaw,usableSource=readUsability(api.IsSpellUsable or IsUsableSpell,bound) end
            local range,rangeRead,rangeRaw;local rangeSource=api.IsSpellInRange
            if bound>0 and not divineShield and shortKey~="holyWrath" then range,rangeRead,rangeRaw=readRange(rangeSource or IsSpellInRange,rangeSource and bound or spec.name,"target") end
            local readyCode,cooldownSample=0,nil
            -- The readable API includes the global cooldown. Off-GCD abilities
            -- leave this field unknown and use the native ignore-GCD widget,
            -- otherwise an unrelated GCD would override their own readiness.
            if bound>0 and not spec.offGlobalCooldown and type(api.GetSpellCooldown)=="function" then
                local cdOK,cd=pcall(readCooldown,bound)
                if cdOK then
                    -- Reuse this same spell's numeric fallback only within the
                    -- current draw. The duration-object path is still authoritative.
                    if api.GetSpellCooldown==S.spellAPI.GetSpellCooldown and not S.isSecret(cd) and type(cd)=="table" then cooldownSample=cd end
                    local ready=group.cooldownReady(cd)
                    readyCode=ready==true and 2 or ready==false and 1 or 0
                end
            end
            local auraCode=auras[spec.name] and 2 or complete and 1 or 0
            if spec.ossuary and auraCode==2 and auraIDs[spec.name]~=bound then auraCode=0 end
            local flags=group.code(learned)+4*group.code(usable)+16*group.code(mana)+64*group.code(range)+256*readyCode+1024*auraCode
            local record=encodeAbility(bound,chosen,keyCode,flags)
            local extension=index-baseSlots
            if extension>0 and not protection then extension=2 end -- Reuse the Hammer tile's calibration.
            if spec.ossuary then
                local tile=trial.tiles[spec.key]
                trialRecords[#trialRecords+1]=isLearned and record or string.rep(string.char(0),11)
                tile.spellID=isLearned and bound or nil;tile.known=isLearned
                S.renderSpellIcon(tile,isLearned and ok and not S.isSecret(info) and info or nil)
                S.renderCooldown(tile,true,cooldownSample)
                local R=ns.features.RangeTracking
                local _,usableOK=R.render(tile.visualSignals,isLearned and bound or 0,"player",nil,nil,usableRead,usableRaw,manaRaw,nil,usableSource)
                R.paintFlag(tile.visualSignals[4],usableOK)
            else
            if divineShield then
                if isLearned then divineShieldRecord=record end
            elseif utilityIndex then
                utilityRecords[utilityIndex]=record;utilityMask=utilityMask+2^(utilityIndex-1)
                if shortKey=="sealWisdom" then wisdomID=bound else bulwarkID=bound end
            elseif extension>0 then protectionRecords[extension]=record else packet=packet..record end
            local tile=divineShield and paladin.divineShieldTile or utilityIndex and paladin.utilityTiles[utilityIndex] or extension>0 and paladin.protectionTiles[extension] or paladin.nativeTiles[index]
            drawNative(tile,bound,learned,visualChosen,ok and not S.isSecret(info) and info or nil,S,rangeRead,rangeRaw,usableRead,usableRaw,manaRaw,rangeSource,usableSource,cooldownSample)
            if retClocks and isLearned and (shortKey=="judgement" or shortKey=="holyStrike" or shortKey=="hammerWrath") then retClocks[#retClocks+1]=bound end
            if not divineShield and not utilityIndex and extension==2 and not protection and not isLearned then protectionRecords[2]=nil end
            if tile.manaCost then
                local freeIfNoCostRecord=shortKey=="swiftJudgement" and bound==1310994 and bound==id
                drawMana(tile.manaCost,bound,isLearned,freeIfNoCostRecord)
            end
            paladin.verifiedAuraIDs=paladin.verifiedAuraIDs or {}
            local family=spec.key..":"..bound
            if isLearned and auraIDs[spec.name] then
                if verifyAuraIDs==nil then verifyAuraIDs=S.readableCall(InCombatLockdown)==false end
                if verifyAuraIDs then paladin.verifiedAuraIDs[family]=auraIDs[spec.name] end
            end
            -- Reuse immutable filter descriptions only after verifying every
            -- field. The aura configuration can retain the previous list.
            local slot=divineShield and 19 or not utilityIndex and (extension<=0 and index or extension==1 and 20)
            if slot then
                local reading=prior and prior[slot]
                local verified=paladin.verifiedAuraIDs[family]
                if not reading or reading.name~=spec.name or reading.bound~=bound or reading.learned~=isLearned or reading.auraID~=verified then
                    reading={name=spec.name,bound=bound,learned=isLearned,auraID=verified}
                end
                nativeReadings[slot]=reading
            end
            if spec.healing and bound>0 and isLearned then
                local rank={id=bound,name=spec.name}
                paladin.rangeSpecs[#paladin.rangeSpecs+1]=rank
                if bound==id and id<2147483648 and healing.spellUpdateActive then
                    rank.infoAPI=api.GetSpellInfo
                    rank.knownAPI=book.IsSpellKnown or IsSpellKnown
                    healing.spellStatus[spec.name]=rank
                end
            end
            end
            end
        end
        local movement=group.read(GetUnitSpeed,1,"player");movement=movement.status=="observed" and type(movement.value)=="number" and {status="observed",value=movement.value>0} or {}
        local combatCode=group.code(group.player("combat"))
        packet=packet..S.bytes(group.code(movement),1)..S.bytes(combatCode,1)..S.bytes(group.code(group.player("mounted")),1)..S.bytes(group.code(group.player("taxi")),1)
        updateAuras(nativeReadings,wisdomID,bulwarkID,S)
        local auraMask=GetTime()>=(paladin.auraSettledAt or math.huge) and (paladin.auraMask or 0) or 0
        -- The source marker proves that this frame owns a settled Shield filter.
        -- A blue/hidden/occluded cell is unknown, never inferred protection.
        local shieldReady=math.floor(auraMask/262144)%2==1
        paladin.shieldSource:SetColorTexture(0,shieldReady and 1 or 0,0,1)
        local forbearanceReady=paladin.forbearanceAuraReady and paladin.forbearancePanel==S.paladinNativePanel
            and GetTime()>=(paladin.forbearanceSettledAt or math.huge)
        paladin.forbearanceSource:SetColorTexture(0,forbearanceReady and 1 or 0,forbearanceReady and 1 or 0,1)
        -- Absence is available only for a native filter built with an actual
        -- public player aura identity for this bound spell rank.
        local absenceMask=auraMask~=0 and (paladin.auraAbsenceMask or 0) or 0
        packet=packet..S.bytes(paladin.weaponID or 0,4)..S.bytes(paladin.weaponDelayMs or 0,2)..S.bytes(auraMask,2)..S.bytes(absenceMask,2)
        local usage=0
        for i,key in ipairs(ns.spellCatalog.PALADIN.packetKeys) do if i>16 then break end;usage=usage+S.spellUseCode(key)*4^(i-1) end
        packet=packet..S.bytes(S.auraGeneration,1)..S.bytes(usage,4)..S.executionBytes(2)
        -- Instance type is public context; unavailable/secret values stay unknown.
        local instanceCode=0
        if inside.status=="observed" and type(inside.value)=="boolean" then
            if inside.value==false then instanceCode=1
            elseif kind.status=="observed" and type(kind.value)=="string" and kind.value~="" then
                instanceCode=kind.value=="party" and 2 or kind.value=="raid" and 4 or 1
            end
        end
        packet=packet..S.bytes(instanceCode,1)
        local healInfo=group.read(function() return readInfo(nativeReadings[6].bound).castTime end,1)
        local healMs=healInfo.status=="observed" and type(healInfo.value)=="number" and healInfo.value>0 and healInfo.value<=10000 and math.floor(healInfo.value)==healInfo.value and healInfo.value or 0
        drawHeal(nativeReadings,healMs,S)
        local cancel=S.managedSpells and S.managedSpells.entries["PALADIN:Feuxton Remove Fury"]
        local cancelKey=S.bindingsValid and currentManaged(cancel) and validateKey(cancel.key) or 0
        packet=packet..S.bytes(healMs,2)..S.bytes(cancelKey,2)
        local attackKey=0
        if S.bindingsValid then for _,mapping in ipairs(S.setupMappings or {}) do
            if mapping.id==6603 and mapping.startAttack and currentMapping(mapping) then attackKey=validateKey(mapping.key);break end
        end end
        local attacking=group.read(api.IsCurrentSpell or IsCurrentSpell,1,6603)
        if attacking.status~="observed" and type(S.meleeActive)=="boolean" then attacking={status="observed",value=S.meleeActive} end
        packet=packet..S.bytes(group.code(attacking),1)..S.bytes(attackKey,2)..S.bytes(S.spellUseCode("paladin.autoAttack"),1)
        local stopEntry=S.managedSpells and S.managedSpells.entries["PALADIN:Feuxton Stop Casting"]
        local stopKey=S.bindingsValid and currentManaged(stopEntry) and validateKey(stopEntry.key) or 0
        packet=packet..S.bytes(stopKey,2)
        packet=packet..S.bytes(validateKey(threatBinding()),2)
        packet=packet..S.bytes(wrathStacks or 255,1)
        local creature=S.readableCall(UnitCreatureType,"target")
        packet=packet..S.bytes(creature=="Undead" and 2 or creature=="Demon" and 3 or type(creature)=="string" and 1 or 0,1)
        packet=packet..S.bytes(S.spellUseCode("paladin.blessingProtection"),1)..S.bytes(math.floor(auraMask/65536)%2+2*(math.floor(absenceMask/65536)%2),1)
        local flashInfo=group.read(function() return readInfo(nativeReadings[18].bound).castTime end,1)
        local flashMs=flashInfo.status=="observed" and type(flashInfo.value)=="number" and flashInfo.value>0 and flashInfo.value<=10000 and math.floor(flashInfo.value)==flashInfo.value and flashInfo.value or 0
        packet=packet..S.bytes(S.spellUseCode("paladin.flashLight"),1)..S.bytes(flashMs,2)
        local targetLevel=S.readableCall(UnitLevel,"target")
        targetLevel=publicNumber(S,targetLevel,-1,100) and targetLevel==math.floor(targetLevel) and targetLevel or nil
        local classification=group.text(group.read(UnitClassification,1,"target"),20)
        local targetFlags=(targetClassifications[classification] or 0)+(paladin.justiceImmune(classification) and 128 or 0)
        packet=packet..S.bytes(targetLevel==-1 and 65534 or targetLevel or 65535,2)..S.bytes(targetFlags,1)..paladin.swingClockBytes()
        if protection then
            local shield=nativeReadings[20]
            local count=holyShieldCount or (complete and not auras["Holy Shield"] and 0 or 255)
            local proof=math.floor(auraMask/524288)%2+2*(math.floor(absenceMask/524288)%2)
            if not shield or not shield.learned then count=255;proof=0 end
            local protectionUsage=0
            for index,key in ipairs(ns.spellCatalog.PALADIN.protectionKeys) do protectionUsage=protectionUsage+S.spellUseCode(key)*4^(index-1) end
            local takingMelee=ns.features.CastTracking.incomingMelee and ns.features.CastTracking.incomingMelee()
            local incomingCode=takingMelee==true and 2 or takingMelee==false and 1 or 0
            packet=packet..table.concat(protectionRecords)..S.bytes(count,1)..S.bytes(proof,1)..S.bytes(protectionUsage,1)..S.bytes(incomingCode,1)
        elseif S.paladinProtectionPending then
            -- The former active tree was invalidated. Hold dispatch until
            -- the locally refreshed tree settles, even as setup pages lag.
            packet=packet..S.bytes(1,1)
        elseif protectionRecords[2] then
            packet=packet..protectionRecords[2]..S.bytes(S.spellUseCode("paladin.hammerWrath"),1)
        end
        if utilityMask>0 then
            packet=packet:sub(1,15)..S.bytes((S.bindingsValid and 2 or 0)+swiftMode+8*utilityMask,1)..packet:sub(17)
            local utilityFlags=0
            for index,key in ipairs(ns.spellCatalog.PALADIN.utilityKeys) do
                if utilityRecords[index] then
                    packet=packet..utilityRecords[index]
                    utilityFlags=utilityFlags+S.spellUseCode(key)*4^(index-1)
                end
            end
            if wisdomID and paladin.wisdomAuraReady and GetTime()>=(paladin.auraSettledAt or math.huge) then utilityFlags=utilityFlags+48 end
            if bulwarkID and paladin.bulwarkRecoveryProof and paladin.bulwarkRecoveryProof(S,group,bulwarkID) then utilityFlags=utilityFlags+64 end
            packet=packet..S.bytes(utilityFlags,1)
        end
        local code=ossuary and trialTarget()
        local native,checking=showTrialStrip(S,tick,code==255,ossuary)
        -- A diagnostic marker is never valid as a gameplay identity.
        -- Omit the optional extension only for a proven empty test frame.
        if ossuary and not (checking and code==0) then
            local flags=trialMask+trialCrowd(code,native)
            local usage=S.spellUseCode(trial.spells[1].key)+4*S.spellUseCode(trial.spells[2].key)
            packet=packet:sub(1,15)..S.bytes(packet:byte(16)+32,1)..packet:sub(17)
                ..S.bytes(code,1)..table.concat(trialRecords)..S.bytes(flags,1)..S.bytes(usage,1)
        end
        local recovery=ns.features.PaladinWipeRecovery
        local offer=recovery and recovery.offer(instanceCode)
        local intervention=paladin.interventionTile
        if offer and offer:byte(1)==3 then
            intervention.dial:Show();intervention.cooldown:Show()
            S.renderCooldown(intervention,true)
            intervention.active=true
        elseif intervention.active then
            intervention.cooldown:Clear()
            intervention.dial:Hide();intervention.cooldown:Hide()
            intervention.active=nil
        end
        if offer then
            assert(#offer==12)
            packet=packet:sub(1,15)..S.bytes(packet:byte(16)+64,1)..packet:sub(17)..offer
        end
        local checksum=encodeChecksum(packet)
        local activeID,activeKind=ns.features.CastTracking.activityIdentity()
        local active=S.bytes(activeID,4)..S.bytes(activeKind,1)
        -- Associate public RGB identity with this exact checksummed class frame.
        active=active..S.bytes(encodeChecksum(active..S.bytes(checksum,4)),4)
        drawRGB(paladin.castIdentityCells,active)
        -- An optional record in unused pixels preserves existing HHPD framing.
        -- Only the record attached to this packet's checksum can own the tile.
        if divineShieldRecord then
            local associated=S.bytes(checksum,4)
            local shield=string.char(1)..divineShieldRecord..S.bytes(S.spellUseCode("paladin.divineShield"),1)
            drawRGB(paladin.divineShieldCells,shield..S.bytes(encodeChecksum(shield..associated),4)..string.char(0))
            local managed=S.managedSpells
            local cancel=managed and managed.divineShieldCancelFamily and managed.entries["PALADIN:"..managed.divineShieldCancelFamily]
            local code=S.bindingsValid and currentManaged(cancel) and validateKey(cancel.key) or 0
            local key=S.bytes(code,2)
            drawRGB(paladin.divineShieldCancelCells,code>0 and key..S.bytes(encodeChecksum(key..shield..associated),4) or string.rep(string.char(0),6))
        elseif paladin.divineShieldPainted then
            drawRGB(paladin.divineShieldCells,string.rep(string.char(0),18))
            drawRGB(paladin.divineShieldCancelCells,string.rep(string.char(0),6))
        end
        paladin.divineShieldPainted=divineShieldRecord~=nil
        for i,dot in ipairs(paladin.nativeStamp) do local value=math.floor(checksum/256^(i-1))%256/255;dot:SetColorTexture(value,value,value,1) end
        packet=packet..S.bytes(checksum,4);assert(#packet<=(ossuary and 392 or 367)+(offer and 12 or 0))
        paladin.controlFuryID=controlFuryID
        paladin.controlAttacks=controlAttacks
        paladin.controlChecksum=protection and combatCode==2 and packet:sub(-4) or nil
        paladin.pressureChecksum=retTiming and combatCode==2 and packet:sub(-4) or nil
        S.publishTransportPacket(ns.wire.ids.paladinPreview,packet)
        if (retClocks or paladin.combatAuraPage) and ns.setPaladinCombatSignalPage then ns.setPaladinCombatSignalPage(paladin.combatAuraPage,retClocks) end
    end
    local function renderProfiled()
        local start=S.profileClock()
        if not start then return render() end
        local context={native=0,auras=0,reads=0,binding=0,encoding=0,valid=true};previewProfile=context
        local ok,reason=pcall(render)
        previewProfile=nil
        local finish=S.profileClock()
        if ok and context.active and context.valid and finish and finish>=start then
            local residual=finish-start-context.native-context.auras-context.reads-context.binding-context.encoding
            if residual>=0 then
                S.profileElapsed("paladin spell API reads",context.reads)
                S.profileElapsed("paladin binding validation",context.binding)
                S.profileElapsed("paladin records and checksums",context.encoding)
                S.profileElapsed("paladin other preview work",residual)
                S.profileElapsed("paladin native render helpers",context.native)
                S.profileElapsed("paladin aura filters",context.auras)
            end
        end
        if not ok then error(reason,0) end
    end
    panel:SetScript("OnUpdate",function(self,elapsed)
        total=total+elapsed;if total<S.updateInterval() then return end;total=0
        local ok,err=pcall(S.performance.enabled and renderProfiled or render);paladin.lastPreviewError=not ok and S.describe(err) or nil
        if not ok then S.publishTransportPacket(ns.wire.ids.paladinPreview,nil);S.paladinNativePanel:Hide() end
    end)
    S.profileScript(panel,"OnUpdate","paladin preview")
end
