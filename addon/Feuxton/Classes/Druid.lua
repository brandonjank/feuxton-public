-- Druid observations. Shared app policies own decisions, forms and delivery.
local _,ns=...
local H={coreSlotCount=2,denseBridgeLayout=ns.spellPanelLayout("druid-500-v1",{1,144/255,24/255})}
ns.classes.DRUID=H
H.specs=ns.spellCatalog.DRUID.specs
-- Class-owned native certificates, rank choices and form/queue handling.
-- Forever logs the Wrath proc as Eclipse (408255). The existing Wrath
-- aura slot feeds Starfire. Never infer charges from a cast or a talent.
local spellOverrides={
 ["druid.wrath"]={aura="player",auraName="Eclipse",exactAuraID=408255,nativeAuraCandidates={408255}},
 ["druid.starfire"]={["nativeAuraCandidates"]={48517},["auraName"]="Eclipse (Solar)",["aura"]="player"},["druid.moonkinForm"]={["noToggle"]=true},["druid.bearForm"]={["noToggle"]=true},["druid.direBearForm"]={["noToggle"]=true},["druid.catForm"]={["noToggle"]=true},["druid.prowl"]={["noToggle"]=true,["aura"]="player"},["druid.faerieFireFeral"]={["auraName"]="Faerie Fire"},["druid.markOfTheWild"]={["aura"]="player"},["druid.thorns"]={["aura"]="player"},["druid.barkskin"]={["aura"]="player"},["druid.frenziedRegeneration"]={["aura"]="player"},["druid.enrage"]={["aura"]="player"},["druid.innervate"]={aura="player",nativeAuraIDs={["71619"]={[29166]=29166}}},["druid.naturesSwiftness"]={["aura"]="player"},["druid.healingTouchEfficient"]={["pinnedSpellID"]=5188}}
-- Mike's 70938 recordings show native positives for these Rake and Rip
-- ranks. The 71309 recording also shows rank 9904 Rake present and expiring.
-- This certifies the filter identity only; current native pixels still own
-- presence/absence. Other builds/ranks retain first-presence verification.
spellOverrides["druid.rake"]={nativeAuraIDs={["70938"]={[1822]=1822},["71309"]={[9904]=9904}}}
spellOverrides["druid.rip"]={nativeAuraIDs={["70938"]={[9492]=9492}}}
-- The 71619 extension is limited to the two damage effects. Matching
-- cast receipts and HARMFUL|PLAYER indicators confirmed the exact ranks.
-- Keep Faerie Fire on its existing checks. New clients need new evidence.
spellOverrides["druid.faerieFire"]={nativeAuraIDs={["71542"]={[9907]=9907}}}
spellOverrides["druid.moonfire"]={nativeAuraIDs={["71542"]={[9835]=9835},["71619"]={[9835]=9835}}}
spellOverrides["druid.insectSwarm"]={nativeAuraIDs={["71542"]={[24977]=24977},["71619"]={[24977]=24977}}}
for _,spec in ipairs(H.specs) do for field,value in pairs(spellOverrides[spec.key] or {}) do spec[field]=value end end
H.healingSpecs={H.specs[2],H.specs[25],H.specs[26],H.specs[27],H.specs[28],H.specs[38]}
H.buffSpecs={H.specs[30],H.specs[31]}
H.buffAbilityKeys={};for i,spec in ipairs(H.buffSpecs)do H.buffAbilityKeys[i]=spec.key end
H.targetingSpecs={};for i,spec in ipairs(H.healingSpecs)do H.targetingSpecs[i]=spec end
for i,spec in ipairs(H.buffSpecs)do spec.deliverySlot=5+i;H.targetingSpecs[6+i]=spec end
H.auraSpecs={};for i,spec in ipairs(H.specs)do H.auraSpecs[i]=spec end
H.auraSpecs[40]={key="druid.clearcasting",name="Clearcasting",auraName="Clearcasting",aura="player",nativeAuraCandidates={16870},auraX=460,auraY=58}
local function integer(S,value,low,high)
 return not S.isSecret(value) and type(value)=="number" and value==math.floor(value) and value>=low and value<=high and value or nil
end
function H.biteMinimum(S,id,known)
 if known~=true then return nil end
 local locale=S.readableCall(GetLocale)
 if locale~="enUS"and locale~="enGB"then return nil end
 local text=S.setupString(S.readableCall(S.spellAPI.GetSpellDescription or GetSpellDescription,id))
 if not text or #text>512 then return nil end
 text=text:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")
 local values,count={},0
 for point,low,high in text:gmatch("([1-5])%s+points?%s*:%s*([%d,]+)%s*%-%s*([%d,]+)%s+damage")do
  point=tonumber(point);low=tonumber((low:gsub(",","")));high=tonumber((high:gsub(",","")))
  if values[point]or not low or not high or low<1 or high<low or high>1000000000 then return nil end
  values[point]=low;count=count+1
 end
 if count~=5 then return nil end
 for point=2,5 do if values[point]<values[point-1]then return nil end end
 return values
end
-- The class slots have their own AuraContainer. Refreshing the shared
-- target strip does not rebind those slots after an A -> B -> A switch.
-- Ask for a full view once, then let one paint complete before trusting
-- a native match or absence. Public evidence remains independent.
local balanceDebuff={["druid.faerieFire"]=true,["druid.moonfire"]=true,["druid.insectSwarm"]=true}
function H.targetAurasReady(bridge,generation,now)
 local current=bridge.targetContainer
 if not current then return false end
 if bridge.targetGeneration~=generation or bridge.refreshedContainer~=current then
  bridge.targetGeneration=generation;bridge.refreshedContainer=current
  bridge.refreshRetryAt=nil;bridge.targetSettledAt=nil
 end
 if bridge.targetSettledAt then return now>=bridge.targetSettledAt end
 if bridge.refreshRetryAt and now<bridge.refreshRetryAt then return false end
 local ok,result=pcall(current.UpdateAllAuras,current)
 if ok and result~=false then bridge.targetSettledAt=now+.1
 else bridge.refreshRetryAt=now+.5 end
 return false
end
-- Two combat-only overrides share their selected spell's learned rank, mana
-- cost and cooldown. Neither macro has a selected-target fallback.
local spread={
 {key="druid.mouseoverInsectSwarm",primary="druid.insectSwarm",ranks={5570,24974,24975,24976,24977},family="Feuxton Mouseover Insect Swarm",x=482,rangeX=454},
 {key="druid.mouseoverMoonfire",primary="druid.moonfire",ranks={8921,8924,8925,8926,8927,8928,8929,9833,9834,9835},family="Feuxton Mouseover Moonfire",x=490,rangeX=468}
}
for _,action in ipairs(spread)do
 for i,spec in ipairs(H.specs)do
  if action.primary==spec.key then action.slot=i;action.spec=spec end
 end
end
local selfStorm="Feuxton Hurricane at player"
local stormRanks={16914,17401,17402}
local stormSlot
for i,spec in ipairs(H.specs)do
 if spec.key=="druid.hurricane" then stormSlot=i end
end
function H.extraCandidates(candidates)
 local result={}
 for _,action in ipairs(spread)do
  for _,candidate in ipairs(candidates)do
   if candidate.abilityKey==action.primary and candidate.id==action.ranks[#action.ranks] then
    result[#result+1]=ns.state.hostileMouseoverCandidate(candidate,action.ranks,action.key,action.family)
    break
   end
  end
 end
 -- A distinct secure action. It is never exported as the regular
 -- Hurricane, which must keep its original cursor macro.
 for _,candidate in ipairs(candidates)do
  if candidate.abilityKey=="druid.hurricane" and candidate.id==17402 and candidate.groundAtCursor then
   local spell=ns.state.pinnedMacroSpell(candidate,stormRanks)
   if spell then
    result[#result+1]={id=17402,name=candidate.name,unit="player",abilityKey="druid.playerHurricane",
     managedName=selfStorm,groundAtPlayerSpell=spell}
   end
   break
  end
 end
 return result
end

-- Compact Druid tiles stop at x=388 on the last row. Recipient signals
-- end at 451. This optional strip stays above the shared bars at y=72.
-- Its checksum includes the current Druid checksum, so a missing or old
-- strip cannot be used or invalidate any part of the ordinary class packet.
local function createSpread(panel,dot)
 local B,R=ns.features.SpellBridge,ns.features.RangeTracking
 local h={panel=panel,onlySpecifiedAuras=true,localAuraOnly=true,verifiedAuras={},generation=1,cells={},specs={},ranges={},backgrounds={}}
 -- Keep the whole checksum row above Clearcasting (460..467,58..65).
 -- Native boolean dots start with orange vertex color. A public RGB
 -- payload needs a neutral vertex color or the client filters its bytes.
 local function payload(x,y,size)
  local cell=dot(x,y)
  cell:SetSize(size,size)
  R.paintColor(cell,1,1,1,1)
  cell:SetColorTexture(0,0,0,1)
  return cell
 end
 for i=1,9 do h.cells[i]=payload(454+(i-1)*5,52,4) end
 for i,a in ipairs(spread)do
  h.ranges[i]=dot(a.rangeX,58)
  local bg=dot(a.x,58);bg:SetSize(6,6);R.paintColor(bg,0,.25,1,1);h.backgrounds[i]=bg
  h.specs[i]={key=a.key,name=a.spec.name,aura="mouseover",auraFilter="HARMFUL|PLAYER",
    nativeAuraIDs=a.spec.nativeAuraIDs,auraX=a.x,auraY=58,auraSize=6}
 end
 -- A 2px lane between rows 52..55 and 58..65. Public counts live
 -- in the checksum. Restricted range results use native widgets.
 -- Each six-pixel block holds the original range, the optional
 -- checksummed evidence and an independent restricted range result.
 h.melee={};h.enemyCells={};h.packRange={}
 for i=1,7 do
  local x=454+(i-1)*6
  local function compact(offset)
   local cell=dot(x+offset,56);cell:SetSize(2,2);return cell
  end
  h.melee[i]=compact(0);h.enemyCells[i]=payload(x+2,56,2);h.packRange[i]=compact(4)
 end
 h.health=B.createManaCost(panel,454,66,36)
 -- No overlap with the hover (66..69) or shared power bars (72+).
 h.priceCells={}
 for i=1,8 do h.priceCells[i]=payload(454+(i-1)*5,70,2) end
 local reset=CreateFrame("Frame",nil,panel)
 reset:RegisterEvent("PLAYER_REGEN_ENABLED");reset:RegisterEvent("PLAYER_LEAVING_WORLD")
 reset:SetScript("OnEvent",function()h.sinceCombat=nil;h.lastCombat=nil end)
 local events=CreateFrame("Frame",nil,panel);events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
 events:SetScript("OnEvent",function()h.generation=h.generation%4294967295+1 end)
 h.events=events
 return h
end
local function hoverIdentity(S)
 local ok,value=pcall(UnitGUID,"mouseover")
 if not ok then return end
 -- Restricted identities use the mouseover generation only. In either
 -- case, all hostile, visibility, engagement and distinctness tests must pass.
 if S.isSecret(value) then return "" end
 if type(value)=="string" and #value<=64 and value:match("^Creature%-%w[%w%-]*$") then return value end
end
local function hoverBody(h,readings,now,bool,gauge)
 local S=ns.state
 local B,G=ns.features.SpellBridge,ns.features.GroupContext
 local read=S.readableCall
 local values={}
 for i,a in ipairs(spread)do
  local r=readings[a.slot]
  values[i]={id=r.id,learned=r.learned}
 end
 -- Create the dedicated filter container before lockdown. No target value
 -- is used to initialize or refresh the other unit's auras.
 if read(InCombatLockdown)==false or read(UnitExists,"mouseover")==true then B.auras(h,h.specs,values) end
 if not S.bindingsValid or read(UnitExists,"mouseover")~=true then h.targetGeneration=nil;return end
 local generation,identity=h.generation,hoverIdentity(S)
 if not identity or read(UnitIsUnit,"mouseover","target")~=false or read(UnitAffectingCombat,"mouseover")~=true
  or read(UnitCanAttack,"player","mouseover")~=true or read(UnitIsDeadOrGhost,"mouseover")~=false
  or read(UnitIsVisible,"mouseover")~=true or read(UnitPlayerControlled,"mouseover")~=false
  or ns.features.TankAggro.isSelectedTotem("mouseover") then h.targetGeneration=nil;return end
 if identity~=h.previous then h.previous=identity;h.targetGeneration=nil end
 h.targetContainer=h.containers and h.containers[1]
 if now<(h.settledAt or math.huge) or not H.targetAurasReady(h,generation,now) then return end
 if not gauge(h.health,UnitHealth("mouseover"),UnitHealthMax("mouseover"))then return end
 local body=S.bytes(generation,4)..S.bytes(S.adler32(identity),4)
 local any=false
 for i,a in ipairs(spread)do
  local v=values[i]
  local entry=S.managedSpells.delivery("DRUID",a.family)
  local code,flags=0,0
  if v.id==a.ranks[#a.ranks] and v.learned.value==true and entry and entry.id==v.id and entry.combatMouseoverKey==a.key then
   code=S.compactBindingCode(entry.key)
   if code==S.managedSpells.deliveryCode("DRUID",a.spec.name)then code=0 end
   if code>0 then
    any=true
    local ok,raw=pcall(S.spellAPI.IsSpellInRange,v.id,"mouseover")
    if not ok then raw=nil elseif not S.isSecret(raw) and type(raw)=="number"then raw=raw==1 end
    bool(h.ranges[i],raw)
    flags=G.code(G.scalar(raw))+4*G.code(v.aura or {})+(h.configured and h.configured[i] and 16 or 0)+(h.absence and h.absence[i] and 32 or 0)
   end
  end
  body=body..S.bytes(code,2)..S.bytes(flags,1)
 end
 if not any or generation~=h.generation or identity~=hoverIdentity(S) or read(UnitExists,"mouseover")~=true then return end
 return body
end
local function groundCode(S,readings)
 if not S.bindingsValid or not stormSlot then return 0 end
 local spell=readings[stormSlot]
 if spell.id~=17402 or spell.learned.value~=true then return 0 end
 local M=S.managedSpells
 local entry=M.delivery("DRUID",selfStorm)
 if not entry or entry.id~=17402 or not entry.groundAtPlayerSpell or entry.unit~="player"
  or entry.key~=ns.wire.managedKeys.playerGround[1] then return 0 end
 local standard=M.deliveryCode("DRUID","Hurricane")
 local code=S.compactBindingCode(entry.key)
 if standard==0 or standard==code then return 0 end
 return code
end
-- A Druid with hidden nameplates can still prove a pack using the
-- group's explicit targets. Build an independent lower bound per update.
-- No stored unit, world coordinates, or interaction with target selection.
local partyTargets={"target","mouseover","focus","pettarget"}
local raidTargets={"target","mouseover","focus","pettarget"}
for i=1,4 do partyTargets[#partyTargets+1]="party"..i.."target" end
for i=1,40 do raidTargets[#raidTargets+1]="raid"..i.."target" end
local function currentEnemy(S,X,unit)
 local read=S.readableCall
 if read(UnitExists,unit)~=true or read(UnitIsDeadOrGhost,unit)~=false
  or read(UnitCanAttack,"player",unit)~=true or read(UnitAffectingCombat,unit)~=true
  or read(UnitIsVisible,unit)~=true or read(UnitPlayerControlled,unit)~=false or read(UnitIsPlayer,unit)~=false
  or X.engaged(unit)~=true or ns.features.TankAggro.isSelectedTotem(unit) then return false end
 local guid=read(UnitGUID,unit)
 if guid and (type(guid)~="string" or not guid:match("^Creature%-%w[%w%-]*$"))then return false end
 return true,guid
end
local function packAtPlayer(h,bool,rejected)
 local S,X=ns.state,ns.features.ControlEffects
 local read=S.readableCall
 if read(UnitAffectingCombat,"player")~=true and read(InCombatLockdown)~=true then return 0 end
 local probe,reach=X.nearbyProbe()
 if probe~=6603 or reach~=5 then return 0 end
 local tokens=read(IsInRaid)==true and raidTargets or partyTargets
 local confirmed,native=0,0
 local seen,used={},{}
 for _,unit in ipairs(tokens)do
  local valid,id=currentEnemy(S,X,unit)
  if not valid then rejected[unit]=true end
  if valid and not (id and used[id]) then
   -- UnitIsUnit has to positively distinguish every counted token,
   -- including cases where the client withholds the underlying GUID.
   for _,other in ipairs(seen)do
    if read(UnitIsUnit,unit,other)~=false then valid=false;break end
   end
   if valid then
    local ok,result=X.readMeleeRange(unit,probe)
    local restricted=ok and S.isSecret(result)
    if not ok or not restricted and result~=true then rejected[unit]=true end
    if ok and (restricted and native<#h.melee or not restricted and result==true) then
     if restricted then
      native=native+1;bool(h.melee[native],result)
     else confirmed=confirmed+1 end
     seen[#seen+1]=unit
     if id then used[id]=true end
     if confirmed>=5 then return 5*4 end
    end
   end
  end
 end
 return confirmed*4+native*32
end
-- DBE1 adds exact creature evidence to Balance without changing DRS2,
-- the DBM1 mouseover, or the shared targeting and nameplate observations.
-- A restricted number is never converted to bytes. A readable Creature
-- GUID may independently supply the entry. Public disagreement is unknown.
local function natureBlocked(id)
 -- Only verified encounters. A bleed immunity is independent of Nature.
 return id==5709 or id==5719 or id==5720 or id==5721 or id==5722
  or id==272561 or id==262081 or id==8317
end
-- Stratholme Wailing Banshees can cast a short, dispellable shield.
-- A miss is not a shield. Read the exact helpful effect on this unit.
local shieldName
local function magicShield(S,unit)
 local api=C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName
 if type(api)~="function" then return end
 local name=shieldName or S.readableCall(S.spellAPI.GetSpellName,19645)
 if type(name)~="string" or name=="" then return end
 shieldName=name
 local ok,aura=pcall(api,unit,name,"HELPFUL")
 if not ok or S.isSecret(aura) then return end
 if aura==nil then return false end
 local id=S.safeField(aura,"spellId") or S.safeField(aura,"spellID")
 if type(id)=="number" and id>0 then return id==19645 end
end

local plates={}
for i=1,40 do plates[i]="nameplate"..i end

-- A single bounded set. Confirm every alias comparison even with two
-- public GUIDs. A missing nameplate or an unreadable range adds nothing.
local function hurricanePack(h,bool,rejected)
 local S,X=ns.state,ns.features.ControlEffects
 local read=S.readableCall
 if read(UnitAffectingCombat,"player")~=true then return 0 end
 local probe,reach=X.nearbyProbe()
 if probe~=6603 or reach~=5 then return 0 end
 local public,native=0,0
 local seen,used={},{}
 local function add(unit)
  if rejected[unit] then return end
  local id,guid=S.publicCreature(unit)
  if not id or natureBlocked(id) or guid and used[guid] then return end
  if not currentEnemy(S,X,unit) then return end
  local ok,value=X.readMeleeRange(unit,probe)
  if not ok then return end
  local restricted=S.isSecret(value)
  if restricted and native>=#h.packRange or not restricted and value~=true then return end
  for _,other in ipairs(seen)do
   if read(UnitIsUnit,unit,other)~=false then return end
  end
  if S.fullImmunity(unit,true)~=false then return end
  local shield=magicShield(S,unit)
  if shield or id==10464 and shield~=false then return end
  local again,identity=S.publicCreature(unit)
  if again~=id or identity~=guid then return end
  if restricted then native=native+1;bool(h.packRange[native],value)
  else public=public+1 end
  seen[#seen+1]=unit
  if guid then used[guid]=true end
 end
 local targets=read(IsInRaid)==true and raidTargets or partyTargets
 for i=1,2 do
  for _,unit in ipairs(i==1 and targets or plates)do
   add(unit)
   if public>=5 then return 5 end
  end
 end
 return public+native*8
end

local function renderEnemies(h,readings,sum,bool,rejected)
 local S=ns.state
 local gen,hoverGen=S.auraGeneration,h.generation
 local target=S.publicCreature("target") or 0
 local hover=S.publicCreature("mouseover") or 0
 local count=0
 -- Ordinary cursor delivery in explicit Multi is independent of the
 -- optional player key. Measure the pack even when that key is absent.
 local spell=stormSlot and readings[stormSlot]
 if spell and spell.id==17402 and spell.learned.value==true then count=hurricanePack(h,bool,rejected) end
 if target>0 and magicShield(S,"target") then count=count+64 end
 if hover>0 and magicShield(S,"mouseover") then count=count+128 end
 if gen~=S.auraGeneration or hoverGen~=h.generation then return end
 S.paintEnemyStrip(h.enemyCells,"DBE1",sum,gen,hoverGen,target,hover,count)
end

-- DBC1 uses only public prices from this paint. No secondary spell
-- queries and no conversion of restricted numbers. Zero means use the
-- original tile, including its native free-cast indicator.
local priced={["druid.wrath"]=true,["druid.starfire"]=true,["druid.insectSwarm"]=true,["druid.moonfire"]=true,["druid.hurricane"]=true}
local function budgetFlags(h,S,now)
 local read=S.readableCall
 if read(UnitAffectingCombat,"player")~=true then
  h.sinceCombat=nil;h.lastCombat=nil;return 0
 end
 if not h.lastCombat or now<h.lastCombat or now-h.lastCombat>.75 then h.sinceCombat=now end
 h.lastCombat=now
 if not S.publicCreature("target") or read(UnitAffectingCombat,"target")~=true then return 0 end
 local flags=now-h.sinceCombat>=8 and 1 or 0
 if read(IsEncounterInProgress)~=true or read(IsInInstance)~=true then return flags end
 local G=ns.features.GroupContext
 local kind=G.text(G.read(IsInInstance,2),16)
 if kind~="party" and kind~="raid" then return flags end
 if read(UnitIsBossMob,"target")==true then return flags+2 end
 for i=1,5 do
  if read(UnitIsUnit,"target","boss"..i)==true then return flags+2 end
 end
 return flags
end
local function renderPrices(h,prices,sum,now)
 local S=ns.state
 local gen=S.auraGeneration
 local flags=budgetFlags(h,S,now)
 local function cost(key)return S.bytes(prices[key] or 0,2) end
 local body="DBC1"..cost("druid.wrath")..cost("druid.starfire")..cost("druid.insectSwarm")
  ..S.bytes(gen,1)..S.bytes(flags,1)..cost("druid.moonfire")..S.bytes(prices.maximum or 0,2)..S.bytes(1,1)
  ..cost("druid.hurricane")..S.bytes(0,1)
 if gen==S.auraGeneration then S.paintCheckedStrip(h.priceCells,body,sum) end
end

local function renderSpread(h,readings,sum,now,bool,gauge,rejected)
 local S=ns.state
 local hoverOK,hover=pcall(hoverBody,h,readings,now,bool,gauge)
 H.hoverError=not hoverOK and S.describe(hover) or nil
 if not hoverOK then h.targetGeneration=nil;hover=nil end
 local keyOK,key=pcall(groundCode,S,readings)
 H.groundError=not keyOK and S.describe(key) or nil
 if not keyOK then key=0 end
 if not hover and key==0 then return end
 -- Low two bits are the exact rank. The next three carry a public
 -- count (capped at five), and the top three the native sample size.
 -- Failure of the extra sample cannot suppress a valid mouseover.
 local flags=0
 if key>0 then
  local ok,value=pcall(packAtPlayer,h,bool,rejected)
  flags=3+(ok and value or 0)
  H.packError=not ok and S.describe(value) or nil
 end
 local body="DBM1"..(hover or string.rep(string.char(0),14))..S.bytes(S.auraGeneration,1)
  ..S.bytes(hover and 1 or 0,1)..S.bytes(key,2)..S.bytes(flags,1)
 local packet=body..S.bytes(S.adler32(body..S.bytes(sum,4)),4)
 -- Commit the header only once all other cells are ready.
 for i=#h.cells,1,-1 do
  local c=h.cells[i]
  local r,g,b=packet:byte(i*3-2,i*3)
  c:SetColorTexture(r/255,g/255,b/255,1)
 end
end

function H.initializePreview()
 local S=ns.state;local G=ns.features.GroupContext;local R=ns.features.RangeTracking;local B=ns.features.SpellBridge
 if G.text(G.read(UnitClass,2,"player"),16)~="DRUID" then return end
 local bridge=B.create(S.hud,H.specs,true,B.compactGeometry);H.bridge=bridge;S.druidNativePanel=bridge.panel;bridge.panel:SetHeight(124)
 local function dot(x,y)local d=bridge.panel:CreateTexture(nil,"OVERLAY");d:SetSize(4,4);d:SetPoint("TOPLEFT",x,-y);R.initialize(d,1,.65,0,1);return d end
 local combatDot=dot(474,58);H.combatDot=combatDot
 local spreadReady,hover=pcall(createSpread,bridge.panel,dot)
 H.spread=spreadReady and hover or nil
 local resources={};H.resources=resources
 local function resource(x,y)local widget=B.createManaCost(bridge.panel,x,y,128);R.initialize(widget.valid,1,.65,0,1);return widget end
 for i,power in ipairs({0,1,3})do resources[i]=resource(140,86+(i-1)*5);resources[i].powerType=power end
 local combo=resource(4,96);H.combo=combo
 local stacks=resource(4,101);H.stacks=stacks
 local clearcastingBackground=dot(H.auraSpecs[40].auraX,H.auraSpecs[40].auraY);clearcastingBackground:SetSize(8,8);R.paintColor(clearcastingBackground,0,.25,1,1)
 local attackerDots={};H.attackerDots=attackerDots
 -- Keep the 40 nearby indicators at x=256..335 clear on this row.
 for i=1,40 do
  local x=i<=10 and 204+(i-1)*5 or 340+(i-11)*5
  attackerDots[i]={dot(4+(i-1)*5,119),dot(x,119)}
 end
 H.recipientDots={};H.recipientBridges={};H.recipientSpecs={}
 for index,unit in ipairs(G.tokens)do
  local x,y=394,52+(index-1)*4;local group={range={},geometry={dot(x+48,y),dot(x+54,y)}};H.recipientDots[index]=group
  for action=1,6 do group.range[action]=dot(x+(action-1)*6,y)end
  for _,offset in ipairs({36,42})do local background=dot(x+offset,y);R.paintColor(background,0,.25,1,1)end
  H.recipientBridges[unit]={panel=bridge.panel,verifiedAuras={},onlySpecifiedAuras=true}
  H.recipientSpecs[unit]={{key="druid.rejuvenation",name="Rejuvenation",aura=unit,auraFilter="HELPFUL|PLAYER",auraX=x+36,auraY=y,auraSize=4},{key="druid.regrowth",name="Regrowth",aura=unit,auraFilter="HELPFUL|PLAYER",auraX=x+42,auraY=y,auraSize=4}}
 end
 local function bool(d,value)local ok,painted=pcall(R.paintBoolean,d,value,{0,1,0,1},{1,0,0,1});if not ok or painted~=true then R.paintColor(d,1,.65,0,1)end end
 local function gauge(widget,current,maximum)
  local ok=pcall(function()
   if not S.isSecret(maximum)and(type(maximum)~="number"or maximum<=0 or maximum~=maximum or maximum==math.huge)then error("Resource maximum unavailable")end
   if not S.isSecret(current)and(type(current)~="number"or current<0 or current~=current or current==math.huge)then error("Resource value unavailable")end
   widget.bar:SetMinMaxValues(0,maximum);widget.bar:SetValue(current)
  end)
  bool(widget.valid,ok and true or nil)
  return ok
 end
 local function renderCombo(formID)
  local ok,count=pcall(GetComboPoints,"player","target")
  if ok and (S.isSecret(count) or integer(S,count,0,10)~=nil) and gauge(combo,count,32)then return end
  -- Some clients expose the active combo pool through the power API. Use it
  -- only on a living hostile selection in Cat Form and with a confirmed pool.
  local power=S.safeField(S.safeField(Enum,"PowerType"),"ComboPoints")
  if formID==768 and power==4 and S.readableCall(UnitExists,"target")==true
   and S.readableCall(UnitIsDeadOrGhost,"target")==false and S.readableCall(UnitCanAttack,"player","target")==true then
   local maximum=integer(S,S.readableCall(UnitPowerMax,"player",power),1,10)
   if maximum then
    ok,count=pcall(UnitPower,"player",power)
    if ok and (S.isSecret(count) or integer(S,count,0,maximum)~=nil)then gauge(combo,count,32);return end
   end
  end
  bool(combo.valid,nil)
 end
 function H.observeRecipient(index,unit,identity,spells)
  local F=ns.features.Healing;local own=H.recipientBridges[unit]
  local specs=H.recipientSpecs[unit]
  local reads={spells["druid.rejuvenation"],spells["druid.regrowth"]}
  local eligible=identity~=""and G.read(UnitIsVisible,1,unit).value==true and G.read(UnitCanAssist,1,"player",unit).value==true
  if eligible then B.auras(own,specs,reads)end
  F.druidAuras=F.druidAuras or {};F.druidAuras[unit]={};F.druidAuraRevisions=F.druidAuraRevisions or {};F.druidAuraRevisions[unit]=own.auraRevision or 0
  for i,spec in ipairs(specs)do
   local settled=eligible and GetTime()>=(own.settledAt or math.huge);local aura=eligible and reads[i].aura or {}
   F.druidAuras[unit][spec.key]={present=aura,own=aura,nativeFlags=(settled and own.absence and own.absence[i]and 1 or 0)+(settled and own.configured and own.configured[i]and 2 or 0)}
  end
  local near15,near30
  if identity~=""then
   if unit=="player"then near15=true;near30=true
   else local distance,checked=G.readPair(UnitDistanceSquared,unit);if checked.value==true and distance.status=="observed"and type(distance.value)=="number"and distance.value>=0 then near15=distance.value<=225;near30=distance.value<=900 end end
  end
  bool(H.recipientDots[index].geometry[1],near15);bool(H.recipientDots[index].geometry[2],near30)
  F.druidGeometry=F.druidGeometry or {};F.druidGeometry[unit]=(near15==true and 2 or near15==false and 1 or 0)+(near30==true and 2 or near30==false and 1 or 0)*4
 end
 local errorEvents=CreateFrame("Frame",nil,bridge.panel);errorEvents:RegisterEvent("UI_ERROR_MESSAGE");errorEvents:RegisterEvent("PLAYER_TARGET_CHANGED")
 errorEvents:SetScript("OnEvent",function(_,event,id,text)
  if event=="PLAYER_TARGET_CHANGED"then H.behindAt=nil;bridge.targetGeneration=nil;return end
  local code=integer(S,id,0,2147483647);local label=G.text(G.scalar(text),200)
  local expected=S.readableCall(function()return LE_GAME_ERR_BADATTACKPOS end);local expectedText=S.readableCall(function()return SPELL_FAILED_NOT_BEHIND end)
  if(type(expected)=="number"and code==expected)or(type(expectedText)=="string"and label==expectedText)then H.behindSequence=((H.behindSequence or 0)+1)%4294967296;H.behindAt=GetTime();H.behindGeneration=S.auraGeneration end
 end)
 local tick,elapsed=0,0
 local function render()
  if not S.executionBytes then return end
  local F=ns.features.Healing;tick=(tick+1)%4294967296
  local level=integer(S,G.player("level").value,1,100);if not level then error("Level unavailable")end
  local readings,castTimes,prices={},{},{};for i,spec in ipairs(H.specs)do
   local r,rangeOK,rangeRaw,usableOK,usableRaw,manaRaw,rangeSource,usableSource=F.spell(spec,spec.unit or"target");readings[i]=r
   local known=r.learned.status=="observed"and r.learned.value
   local _,info=B.render(bridge,i,r.id,known,spec,rangeOK,rangeRaw,usableOK,usableRaw,manaRaw,rangeSource,usableSource)
   -- The tile just queried this exact resolved rank. Reuse only its public
   -- cast time for this update; native values and metadata failures stay fresh.
   castTimes[i]=integer(S,S.safeField(info,"castTime"),0,10000)
   local widget=bridge.tiles[i].manaCost
   local price=B.renderPowerCost(widget,r.id,known==true,spec.powerType or 0)
   if priced[spec.key] and known==true and widget.feuxtonPowerType==0 and integer(S,price,1,65535) then
    local max=integer(S,widget.feuxtonPowerMaximum,1,65535)
    if max and price<=max then
     prices.maximum=prices.maximum and prices.maximum~=max and 0 or max
     prices[spec.key]=price
    end
   end
  end
  local auraReads={};for i,spec in ipairs(H.specs)do auraReads[i]=readings[i]end
  auraReads[40]={id=16870,learned={status="observed",value=true}}
  B.auras(bridge,H.auraSpecs,auraReads)
  local combat=G.player("combat");bool(combatDot,G.nativePlayerCombat(combat))
  local form=G.read(GetShapeshiftForm,1);local caster,formID={},4294967295
  if form.status=="observed"and integer(S,form.value,0,32)then caster={status="observed",value=form.value==0};if form.value==0 then formID=0 else local id=S.specialActionSpell(form.value);if id then formID=id end end end
  local power=integer(S,S.readableCall(UnitPowerType,"player"),0,31)or 255
  for _,widget in ipairs(resources)do local ok=pcall(function()gauge(widget,UnitPower("player",widget.powerType),UnitPowerMax("player",widget.powerType))end);if not ok then bool(widget.valid,nil)end end
  renderCombo(formID)
  local stackValue
  if type(C_UnitAuras)=="table"and type(C_UnitAuras.GetAuraDataBySpellName)=="function"then local ok,aura=pcall(C_UnitAuras.GetAuraDataBySpellName,"target","Lacerate","HARMFUL|PLAYER");if ok and not S.isSecret(aura)and type(aura)=="table"then local success,value=pcall(function()return aura.applications end);if success then stackValue=value end end end
  gauge(stacks,stackValue,32)
  local X=ns.features.ControlEffects;local probe,reach=X.nearbyProbe()
  for i,pair in ipairs(attackerDots)do local unit="nameplate"..i;local onPlayer,near;local exists=S.readableCall(UnitExists,unit)
   if exists==false then onPlayer=false;near=false
   elseif exists==true and S.readableCall(UnitIsDeadOrGhost,unit)==false and S.readableCall(UnitCanAttack,"player",unit)==true then
    local ok,value=pcall(UnitIsUnit,unit.."target","player");if ok then onPlayer=value end
    if probe>0 and reach>0 and reach<=8 then local ok,value=X.readMeleeRange(unit,probe);if ok then near=value end end
   end;bool(pair[1],onPlayer);bool(pair[2],near)
  end
  local packet=ns.wire.schemas.druidPreview..S.bytes(S.setupSession,4)..S.bytes(tick,4)..S.bytes(level,1)..S.bytes(S.updateRateMs,2)..S.bytes(S.auraGeneration,1)..S.bytes(#H.specs,1)..S.bytes(S.bindingsValid and 2 or 0,1)
  local now=GetTime()
  local settled=now>=(bridge.settledAt or math.huge)
  local targetReady=H.targetAurasReady(bridge,S.auraGeneration,now)
  for i,spec in ipairs(H.specs)do
   -- A managed key can outlive a failed rank lookup. Keep the rest of DRS2 valid.
   local r=readings[i];local key=r.id>0 and S.managedSpells and S.managedSpells.deliveryCode("DRUID",spec.managedName or spec.name) or 0
   local flags=0;for j,value in ipairs({r.learned,r.usable,r.mana,r.range,r.ready,r.aura or{}})do flags=flags+G.code(value)*4^(j-1)end
   local ms=castTimes[i]
   if ms==nil then local info=S.readableCall(S.spellAPI.GetSpellInfo,r.id);ms=integer(S,S.safeField(info,"castTime"),0,10000)end
   ms=ms or 65535
   -- Do not invalidate earned proof for unrelated filters (e.g. Feral
   -- bleeds) during the Balance target refresh.
   local ready=settled and (not balanceDebuff[spec.key] or targetReady)
   local usage=S.spellUseCode(spec.key)+(ready and bridge.absence and bridge.absence[i]and 4 or 0)+(ready and bridge.configured and bridge.configured[i]and 8 or 0)
   packet=packet..S.bytes(r.id,4)..S.bytes(key,2)..S.bytes(flags,2)..S.bytes(usage,1)..S.bytes(ms,2)
  end
  local stealth=G.read(IsStealthed,1);if stealth.status~="observed"then stealth=readings[11].aura or{}end
  local attacking=G.read(S.spellAPI.IsCurrentSpell or IsCurrentSpell,1,6603)
  local states=G.code(stealth)+G.code(readings[1].aura)*4+G.code(readings[3].aura)*16+G.code(auraReads[40].aura)*64+G.code(attacking)*256+(settled and bridge.configured and bridge.configured[40]and 1024 or 0)+(settled and bridge.absence and bridge.absence[40]and 2048 or 0)
  local targetLevel=integer(S,S.readableCall(UnitLevel,"target"),-1,100);targetLevel=targetLevel==-1 and 65534 or targetLevel or 65535
  local classification=G.text(G.read(UnitClassification,1,"target"),20);local types={normal=1,elite=2,rareelite=3,rare=4,worldboss=5,trivial=6,minus=7}
  local age=H.behindAt and H.behindGeneration==S.auraGeneration and math.min(65534,math.max(0,math.floor((GetTime()-H.behindAt)*1000)))or 65535
  local maul=G.read(S.spellAPI.IsCurrentSpell or IsCurrentSpell,1,readings[23].id)
  local function binding(name)local e=S.managedSpells and S.managedSpells.entries["DRUID:"..name];return S.bindingsValid and S.managedSpells.current(e)and S.compactBindingCode(e.key)or 0 end
  local activeID,activeKind=ns.features.CastTracking.activityIdentity()
  packet=packet..S.executionBytes(2)..S.bytes(G.code(combat),1)..S.bytes(G.code(caster),1)..S.bytes(formID,4)..S.bytes(power,1)..S.bytes(states,2)..S.bytes(targetLevel,2)..S.bytes(types[classification]or 0,1)..S.bytes(bridge.auraRevision or 0,4)..S.bytes(H.behindSequence or 0,4)..S.bytes(age,2)..S.bytes(G.code(maul),1)..S.bytes(binding("Feuxton Stop Casting"),2)..S.bytes(binding("Feuxton Cancel Form"),2)..S.bytes(activeID,4)..S.bytes(activeKind,1)
  local bite=readings[18];local minimum=H.biteMinimum(S,bite.id,formID==768 and bite.learned.status=="observed"and bite.learned.value)
  for point=1,5 do packet=packet..S.bytes(minimum and minimum[point]or 4294967295,4)end
  local sum=S.adler32(packet);for i,d in ipairs(bridge.stamp)do local value=math.floor(sum/256^(i-1))%256/255;d:SetColorTexture(value,value,value,1)end
  if H.spread then
   -- Every frame begins invalid. Optional telemetry cannot stop Druid
   -- healing or damage if hover facts become restricted.
   H.spread.cells[1]:SetColorTexture(0,0,0,1)
   -- The legacy pack and the stricter one inspect the same group tokens.
   -- Share only exclusions within this paint. A candidate still needs
   -- its own identity, engagement, range, immunity and alias checks.
   local rejected={}
   local ok,err=pcall(renderSpread,H.spread,readings,sum,now,bool,gauge,rejected)
   H.spreadError=not ok and S.describe(err) or nil
   H.spread.enemyCells[1]:SetColorTexture(0,0,0,1)
   local valid,issue=pcall(renderEnemies,H.spread,readings,sum,bool,rejected)
   H.enemyError=not valid and S.describe(issue) or nil
   H.spread.priceCells[1]:SetColorTexture(0,0,0,1)
   local painted,err=pcall(renderPrices,H.spread,prices,sum,now)
   H.priceError=not painted and S.describe(err) or nil
  end
  S.publishTransportPacket(ns.wire.ids.druidPreview,packet..S.bytes(sum,4))
 end
 bridge.panel:SetScript("OnUpdate",function(_,dt)elapsed=elapsed+dt;if elapsed<S.updateInterval()then return end;elapsed=0;local ok,err=pcall(render);H.lastError=not ok and S.describe(err)or nil;if not ok then S.publishTransportPacket(ns.wire.ids.druidPreview,nil)end end)
 S.profileScript(bridge.panel,"OnUpdate","Druid bridge")
end
