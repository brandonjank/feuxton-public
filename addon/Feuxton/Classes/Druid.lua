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
 ["druid.starfire"]={["nativeAuraCandidates"]={48517},["auraName"]="Eclipse (Solar)",["aura"]="player"},["druid.moonkinForm"]={["noToggle"]=true},["druid.bearForm"]={["noToggle"]=true},["druid.direBearForm"]={["noToggle"]=true},["druid.catForm"]={["noToggle"]=true},["druid.prowl"]={["noToggle"]=true,["aura"]="player"},["druid.faerieFireFeral"]={["auraName"]="Faerie Fire"},["druid.markOfTheWild"]={["aura"]="player"},["druid.thorns"]={["aura"]="player"},["druid.barkskin"]={["aura"]="player"},["druid.frenziedRegeneration"]={["aura"]="player"},["druid.enrage"]={["aura"]="player"},["druid.innervate"]={["aura"]="player"},["druid.naturesSwiftness"]={["aura"]="player"},["druid.healingTouchEfficient"]={["pinnedSpellID"]=5188}}
-- Mike's 70938 recordings show native positives for these Rake and Rip
-- ranks. The 71309 recording also shows rank 9904 Rake present and expiring.
-- This certifies the filter identity only; current native pixels still own
-- presence/absence. Other builds/ranks retain first-presence verification.
spellOverrides["druid.rake"]={nativeAuraIDs={["70938"]={[1822]=1822},["71309"]={[9904]=9904}}}
spellOverrides["druid.rip"]={nativeAuraIDs={["70938"]={[9492]=9492}}}
-- Balance on 71542. The player's matching cast receipts and HARMFUL|PLAYER
-- indicators confirmed these three rank filters. The live indicator still
-- supplies the value. Other ranks and clients need independent evidence.
spellOverrides["druid.faerieFire"]={nativeAuraIDs={["71542"]={[9907]=9907}}}
spellOverrides["druid.moonfire"]={nativeAuraIDs={["71542"]={[9835]=9835}}}
spellOverrides["druid.insectSwarm"]={nativeAuraIDs={["71542"]={[24977]=24977}}}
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
function H.initializePreview()
 local S=ns.state;local G=ns.features.GroupContext;local R=ns.features.RangeTracking;local B=ns.features.SpellBridge
 if G.text(G.read(UnitClass,2,"player"),16)~="DRUID" then return end
 local bridge=B.create(S.hud,H.specs,true,B.compactGeometry);H.bridge=bridge;S.druidNativePanel=bridge.panel;bridge.panel:SetHeight(124)
 local function dot(x,y)local d=bridge.panel:CreateTexture(nil,"OVERLAY");d:SetSize(4,4);d:SetPoint("TOPLEFT",x,-y);R.initialize(d,1,.65,0,1);return d end
 local combatDot=dot(474,58);H.combatDot=combatDot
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
  local readings,castTimes={},{};for i,spec in ipairs(H.specs)do
   local r,rangeOK,rangeRaw,usableOK,usableRaw,manaRaw,rangeSource,usableSource=F.spell(spec,spec.unit or"target");readings[i]=r
   local known=r.learned.status=="observed"and r.learned.value
   local _,info=B.render(bridge,i,r.id,known,spec,rangeOK,rangeRaw,usableOK,usableRaw,manaRaw,rangeSource,usableSource)
   -- The tile just queried this exact resolved rank. Reuse only its public
   -- cast time for this update; native values and metadata failures stay fresh.
   castTimes[i]=integer(S,S.safeField(info,"castTime"),0,10000)
   B.renderPowerCost(bridge.tiles[i].manaCost,r.id,known==true,spec.powerType or 0)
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
   local r=readings[i];local key=S.managedSpells and S.managedSpells.deliveryCode("DRUID",spec.managedName or spec.name) or 0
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
  S.publishTransportPacket(ns.wire.ids.druidPreview,packet..S.bytes(sum,4))
 end
 bridge.panel:SetScript("OnUpdate",function(_,dt)elapsed=elapsed+dt;if elapsed<S.updateInterval()then return end;elapsed=0;local ok,err=pcall(render);H.lastError=not ok and S.describe(err)or nil;if not ok then S.publishTransportPacket(ns.wire.ids.druidPreview,nil)end end)
 S.profileScript(bridge.panel,"OnUpdate","Druid bridge")
end
