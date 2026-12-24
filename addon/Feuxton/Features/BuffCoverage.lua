-- Optional, bounded public benefit pages. Only a complete Paladin self scan
-- can produce a combat page. No gameplay commands or raw
-- restricted values are retained; loss of this page never removes core data.
local _,ns=...
local B={cursor=0,identities={},urgentBurst=0}
ns.features.BuffCoverage=B
local units={"player","party1","party2","party3","party4","focus","target","mouseover"}
local raidPage=9
local function number(value,low,high)
 return not ns.state.isSecret(value) and type(value)=="number" and value==value and value~=math.huge and value~=-math.huge and value>=low and value<=high and value or nil
end
-- Callers only pass literal booleans. The containing aura rows are still per scan.
local yes,no={status="observed",value=true},{status="observed",value=false}
local function observed(v)return v and yes or no end
-- These costs are native values for the exact prepared ranks in one HHU1
-- publication. No restricted scalar is inspected, retained, or encoded in RGB.
function B.invalidateNativeCosts()
 local native=B.nativeCosts;if not native then return end
 native.marker:SetVertexColor(0,0,0,1)
 for _,cell in ipairs(native.stamp)do cell:SetVertexColor(0,0,0,1)end
 -- Clear the certificate and hide the previous publication together.
 if native.visible then
  for _,widget in ipairs(native.widgets)do widget.bar:Hide();widget.valid:Hide()end
  native.visible=false
 end
end
local function renderNativeCosts(packet,readings)
 local S=ns.state;local F=ns.features.Healing;local bridge=ns.features.SpellBridge
 if not F or F.classKey~="PALADIN" or F.druid or not S.resourcePanel or not bridge or #readings~=3 then return end
 local native=B.nativeCosts
 if not native then
  -- In the compact Paladin panel the first row has room beside the class
  -- stamps. Preserve the calibrated width and the three cost witnesses.
  local compact=S.currentBridgeProfile and S.currentBridgeProfile.narrowPaladin
  local panel=compact and S.paladinNativePanel or S.resourcePanel
  local left,row=compact and 76 or 340,compact and 0 or 12
  local function cell(x)
   local texture=panel:CreateTexture(nil,"OVERLAY");texture:SetSize(4,4);texture:SetPoint("TOPLEFT",x,-row)
   texture:SetColorTexture(1,1,1,1);texture:SetVertexColor(0,0,0,1);return texture
  end
  native={widgets={},stamp={},marker=cell(left+296)};B.nativeCosts=native
  for i=1,3 do native.widgets[i]=bridge.createManaCost(panel,left+(i-1)*98,row,88)end
  for i=1,4 do native.stamp[i]=cell(left+302+(i-1)*6)end
 end
 for i,reading in ipairs(readings)do
  local widget=native.widgets[i]
  bridge.renderManaCost(widget,reading.id,reading.learned)
  if not native.visible then widget.bar:Show();widget.valid:Show()end
 end
 native.visible=true
 -- Publish the certificate last. A failed/partial render remains ineligible.
 for i=1,4 do local value=packet:byte(#packet-4+i)/255;native.stamp[i]:SetVertexColor(value,value,value,1)end
 native.marker:SetVertexColor(0,1,1,1)
end
local nameIndex,relations={},{}
for _,effect in ipairs(ns.buffCatalog and ns.buffCatalog.effects or {})do
 for _,name in ipairs({effect.displayName,unpack(effect.aliases or {})})do
  if type(name)=="string"then local previous=nameIndex[name];if previous==nil then nameIndex[name]=effect elseif previous~=false and previous.familyKey~=effect.familyKey then nameIndex[name]=false end end
 end
end
for _,relation in ipairs(ns.buffCatalog and ns.buffCatalog.relations or {})do
 if relation.kind=="Unqualified"then relations[relation.left]=relations[relation.left]or {};relations[relation.left][relation.right]=true;relations[relation.right]=relations[relation.right]or {};relations[relation.right][relation.left]=true end
end
function B.initialize()
 if B.events then return end
 B.events=CreateFrame("Frame",nil,UIParent)
 for _,event in ipairs({"UNIT_AURA","UNIT_LEVEL","PLAYER_TARGET_CHANGED","UPDATE_MOUSEOVER_UNIT","GROUP_ROSTER_UPDATE"})do pcall(B.events.RegisterEvent,B.events,event)end
 B.events:SetScript("OnEvent",function(_,event,unit)
  local F=ns.features.Healing;if not F then return end
  if event=="PLAYER_TARGET_CHANGED"then F.cache.target=nil
  elseif event=="UPDATE_MOUSEOVER_UNIT"then F.cache.mouseover=nil
  elseif event=="GROUP_ROSTER_UPDATE"then F.cache={};B.identities={}
  elseif not ns.state.isSecret(unit) and type(unit)=="string"then F.cache[unit]=nil end
 end)
end
local function specs()
 local F=ns.features.Healing
 return F and F.buffSpecs and F.buffSpecs() or {}
end
function ns.state.buffProviderFamilies()
 local F=ns.features.Healing;local S=ns.state;local result={};local seen={}
 for _,spec in ipairs(specs())do
  local effect=ns.buffCatalog and ns.buffCatalog.byAbility[spec.key]
  local entry=F.delivery(spec);local spell=F.spell(spec,"player")
  if effect and entry and spell.learned.value==true and spell.usable.value==true and spell.mana.value==false and S.spellUseCode(spec.key)~=1 and not seen[effect.familyKey]then seen[effect.familyKey]=true;result[#result+1]=effect.familyKey end
 end
 return result
end
if type(ns.state.buffCoordinationEnabled)~="function"then function ns.state.buffCoordinationEnabled()return type(FeuxtonDB)=="table"and FeuxtonDB.buffCoordination==true end end
local function identity(unit)
 local G=ns.features.GroupContext
 if G.read(UnitExists,1,unit).value~=true or G.read(UnitIsPlayer,1,unit).value~=true or G.read(UnitCanAssist,1,"player",unit).value~=true or G.read(UnitIsDeadOrGhost,1,unit).value~=false or G.read(UnitIsConnected,1,unit).value~=true or G.read(UnitIsVisible,1,unit).value~=true then return "" end
 return G.text(G.read(UnitGUID,1,unit),40)
end
local function family(spec)
 local catalog=ns.buffCatalog
 return catalog and catalog.byAbility and catalog.byAbility[spec.key]
end
local function familyMatch(auraID,name,wanted)
 local catalog=ns.buffCatalog;local known=catalog and catalog.auraIndex and catalog.auraIndex[auraID]
 if known and known.familyKey==wanted.familyKey then return true,known end
 -- Existing class buff names remain readable evidence, but this does not
 -- promote an unqualified external/placement spell into a known aura alias.
 if wanted.sourceKind~="camp" and (name==wanted.displayName or name==wanted.name) then return true,nil end
 local named=nameIndex[name]
 if named and named.sourceKind=="class" and named.familyKey==wanted.familyKey then return true,nil end
 return false
end
local function combatSelf(F,G)
 return F.classKey=="PALADIN" and G.player("combat").value==true
end
function B.scan(unit,guid,now)
 local F=ns.features.Healing;local G=ns.features.GroupContext;local S=ns.state
 local unknown={{},{},{}}
 local lockdown=S.readableCall(InCombatLockdown)
 local combat=lockdown==true
 if type(now)~="number" or lockdown~=false and (not combat or unit~="player" or not combatSelf(F,G)) then return unknown,nil,{} end
 local cached=F.cache[unit]
 if cached and cached.identity==guid and cached.session==S.setupSession and cached.combat==combat and cached.buffEntries and now>=cached.at and now-cached.at<.25 then
  if cached.incomplete then return unknown,nil,{} end
  return cached.values,cached.at,cached.buffEntries
 end
 local definitions=specs();local result,values={},{{},{},{}};local protected,protectedUnknown=false,false
 for _,spec in ipairs(definitions)do result[spec.key]={}end
 local api=type(C_UnitAuras)=="table" and C_UnitAuras or {};local complete,unqualified=false,false
 if type(api.GetAuraDataByIndex)=="function" then
  for index=1,combat and 40 or 80 do
   local ok,aura=pcall(api.GetAuraDataByIndex,unit,index,"HELPFUL")
   if not ok or S.isSecret(aura)then break end
   if aura==nil then complete=true;break end
   local name=G.text(G.field(aura,"name"),80)
   if name==""then break end
   local spell=G.field(aura,"spellId");local auraID=spell.status=="observed" and number(spell.value,1,2147483647)
   if auraID and auraID~=math.floor(auraID)then auraID=nil end
   if combat and not auraID then break end
   local catalog=ns.buffCatalog;local exact=catalog and catalog.auraIndex and catalog.auraIndex[auraID];local named=nameIndex[name]
   if exact and exact.protectedEffect or combat and named and named.protectedEffect then
    local source=G.text(G.field(aura,"sourceUnit"),16);local owns=source~="" and G.read(UnitIsUnit,1,source,"player")or {}
    if owns.status=="observed" and owns.value==true then protected=true
    elseif owns.status~="observed" or combat and owns.value~=false then protectedUnknown=true end
   end
   for i,spec in ipairs(definitions)do
    local definition=family(spec);local matches,known=false,nil
    if definition then matches,known=familyMatch(auraID,name,definition)else matches=name==spec.name end
    local related=exact or named
    if definition and related and ((relations[definition.key]and relations[definition.key][related.key])or related.sourceKind=="camp" and not exact and related.familyKey==definition.familyKey)then
     local row=result[spec.key];row.relationshipUnqualified=true;row.relatedID=row.relatedID or auraID;row.unqualifiedCamp=row.unqualifiedCamp or related.sourceKind=="camp"
    end
    if matches then
     local row=result[spec.key];row.present=observed(true)
     local source=G.text(G.field(aura,"sourceUnit"),16);local owns=source~="" and G.read(UnitIsUnit,1,source,"player") or {}
     local mine;if owns.status=="observed"then mine=owns.value end
     if combat and (not known or mine~=true and mine~=false) then unqualified=true end
     local ordinary=not known or known.sourceKind~="camp"
     if ordinary then
      local legacy=values[i];legacy.present=observed(true)
      if mine==true then legacy.own=observed(true)elseif mine==false then legacy.other=observed(true)else legacy.unknownOwner=true end
     end
     if mine==true then row.own=observed(true)elseif mine==false then row.other=observed(true)else row.unknownOwner=true end
     if not row.auraID or not row.ownClass and mine==true or ordinary and mine==true then
      row.auraID=auraID;row.sourceKind=known and known.sourceKind
      row.ownClass=ordinary and mine==true
      row.providerGuid=source~=""and G.text(G.read(UnitGUID,1,source),40)or nil
      local expiration=G.field(aura,"expirationTime");local ending=expiration.status=="observed" and number(expiration.value,0,math.huge)
      row.remainingSeconds=ending and ending>0 and math.min(65534,math.floor(math.max(0,ending-now))) or nil
     end
    end
   end
  end
 end
 if combat and (not complete or protectedUnknown or unqualified) then
  -- The roster and optional page may ask for this same sample in one update.
  -- Remember only that the scan failed, never a partial or restricted value.
  F.cache[unit]={identity=guid,session=S.setupSession,combat=true,at=now,buffEntries={},incomplete=true}
  return unknown,nil,{}
 end
 for i,spec in ipairs(definitions)do
  local row=result[spec.key]
  if complete and not row.present then row.present=observed(false)end
  if complete and row.present and row.present.value==false then row.own=observed(false);row.other=observed(false)
  elseif complete and not row.unknownOwner and(row.own or row.other)then row.own=row.own or observed(false);row.other=row.other or observed(false)end
  local legacy=values[i]
  if legacy then
   if complete and not legacy.present then legacy.present=observed(false)end
   if complete and legacy.present and legacy.present.value==false then legacy.own=observed(false);legacy.other=observed(false)
   elseif complete and not legacy.unknownOwner and(legacy.own or legacy.other)then legacy.own=legacy.own or observed(false);legacy.other=legacy.other or observed(false)end
  end
 end
 F.cache[unit]={identity=guid,session=S.setupSession,combat=combat,at=now,values=values,buffEntries=result,slotProtected=protected and observed(true)or complete and not protectedUnknown and observed(false)or {}};return values,now,result
end
local function choose()
 local F=ns.features.Healing
 -- Courtesy identity changes receive the next page. Druid's new default
 -- coverage is self/party only, so it does not silently add courtesy actions.
 if not F.druid and B.urgentBurst<2 then
  for i=7,8 do local guid=identity(units[i]);if guid~=B.identities[i]then B.identities[i]=guid;if guid~=""then B.urgentBurst=B.urgentBurst+1;return i,guid end end end
 end
 if F.druid then
  local selected=identity("target")
  if selected~=B.identities[7]then B.identities[7]=selected;if selected~=""then for i=1,6 do if identity(units[i])==selected then return i,selected end end end end
 end
 B.urgentBurst=0
 local maximum=F.druid and 6 or 8
 for unused=1,maximum do B.cursor=B.cursor%maximum+1;local guid=identity(units[B.cursor]);if guid~=""then return B.cursor,guid end end
end
local function raidRecipient(unit)
 local G=ns.features.GroupContext
 if G.read(UnitIsUnit,1,unit,"player").value~=false then return end
 local combat=G.read(UnitAffectingCombat,1,unit)
 if G.code(combat)~=1 then return end
 local guid=identity(unit)
 if guid~="" then return guid end
end
local function chooseRaid(now,advance)
 local G=ns.features.GroupContext;local T=ns.features.RecipientTargeting
 local count=number(G.read(GetNumGroupMembers,1).value,1,40)
 if not count or count~=math.floor(count) then B.raid=nil;return end
 local previous=B.raid
 if previous and previous.index<=count and now>=previous.at and now-previous.at<4 and raidRecipient(previous.unit)==previous.guid then
  local selected=G.text(G.read(UnitGUID,1,"target"),40)==previous.guid
  local held=T.raidHeld(previous.unit,previous.guid,now)
  -- Keep the same ticket through selection, spell confirmation and restore.
  -- Manual retargets or an expired hold let the other raid members progress.
  if not previous.selected or selected then
   previous.selected=selected
   if held or selected then return previous,true end
   if now-previous.at<1.2 then return advance and previous or nil end
  end
 end
 B.raid=nil
 if not advance then return end
 for unused=1,math.min(4,count) do
  B.raidCursor=(B.raidCursor or 0)%count+1
  local unit="raid"..B.raidCursor
  local guid=raidRecipient(unit)
  if guid then B.raid={unit=unit,guid=guid,index=B.raidCursor,at=now};return B.raid end
 end
end
function B.packet(now,tick)
 B.invalidateNativeCosts()
 local S=ns.state;local G=ns.features.GroupContext;local F=ns.features.Healing
 local definitions=specs();local lockdown=S.readableCall(InCombatLockdown);local combat=lockdown==true
 if ns.features.PaladinWisdom then pcall(ns.features.PaladinWisdom.update,now,tick,F,lockdown) end
 if #definitions==0 or lockdown~=false and (not combat or not combatSelf(F,G)) then return nil end
 B.initialize()
 local index,guid,unit,raid,held
 if combat then
  B.raid=nil
  index,unit=1,"player";guid=identity(unit)
  if guid=="" then return nil end
 else
  B.pages=(B.pages or 0)+1
  local urgent=false
  if not F.druid then for i=7,8 do local candidate=identity(units[i]);if candidate~=""and candidate~=B.identities[i]then urgent=true;break end end end
  if F.classKey=="PALADIN" and S.readableCall(IsInRaid)==true and G.read(UnitAffectingCombat,1,"player").value==false then
   raid,held=chooseRaid(now,not urgent and B.pages%2==0)
  else B.raid=nil end
  local C=ns.features.BuffCoordination
  if not held and not urgent and B.pages%4==0 and C and type(C.packet)=="function"then local peer=C.packet(now,tick);if peer then return peer end end
  if raid then index,guid,unit=raidPage,raid.guid,raid.unit
  else index,guid=choose();if not index then return nil end;unit=units[index] end
 end
 local _,at,coverage=B.scan(unit,guid,now)
 if not at or now<at or now-at>1 then return nil end
 local roster=S.transportPackets[ns.wire.ids.rosterFirst];if not roster then return nil end
 local rosterTick=0;for i=0,3 do rosterTick=rosterTick+roster.packet:byte(9+i)*256^i end
 local function providerIndex(guid)
  if not guid or guid==""then return 7 end
  for source=0,4 do local row=S.transportPackets[ns.wire.ids.rosterFirst+source];local wire=row and row.packet
   if wire and wire:sub(9,12)==roster.packet:sub(9,12)then local size=wire:byte(21);if size and size<=40 and wire:sub(22,21+size)==guid then return source end end
  end
  return 7
 end
 local level=G.read(UnitLevel,1,unit);level=level.status=="observed" and number(level.value,1,100) or 255
 if level~=math.floor(level)then level=255 end
 local protection=G.code(F.cache[unit]and F.cache[unit].slotProtected)+(combat and 4 or 0)
 local packet=ns.wire.schemas.buffCoverage..S.bytes(S.setupSession,4)..S.bytes(tick,4)..S.bytes(index-1,1)..S.bytes(rosterTick,4)..S.bytes(F.revision,4)..S.bytes(level,1)..S.bytes(math.floor((now-at)*1000),2)..S.bytes(protection,1)..S.bytes(#guid,1)..guid..S.bytes(#definitions,1)
 local costReadings={};local raidRange=false;local combatKeys={}
 local managed=S.managedSpells
 for i,spec in ipairs(definitions)do
  local sample=F.spell(spec,unit)
  local entry=combat and F.receiptsAvailable and managed and managed.combatBlessing and managed.combatBlessing(spec)
  local delivery=entry or F.delivery(spec);local id=delivery and delivery.id or 0
  costReadings[i]={id=id,learned=id>0 and sample.id==id and sample.learned.value==true}
  if combat then
   local code=entry and costReadings[i].learned and S.compactBindingCode(entry.key) or 0
   combatKeys[i]=S.bytes(code>0 and code<=2047 and code+(entry.playerOwned==true and 32768 or 0) or 0,2)
  end
  if raid and costReadings[i].learned and sample.range.value~=false then raidRange=true end
  local flags=0
  for n,v in ipairs({sample.learned,sample.usable,sample.mana,sample.ready,sample.range})do flags=flags+G.code(v)*4^(n-1)end
  flags=flags+S.spellUseCode(spec.key)*1024
  local aura=coverage[spec.key]or {};local cover=G.code(aura.present)+G.code(aura.own)*4+G.code(aura.other)*16
  if aura.relationshipUnqualified then flags=flags+4096 end
  if aura.unqualifiedCamp then flags=flags+8192 end
  local provider=providerIndex(aura.providerGuid)
  if provider>=4 then flags=flags+16384 end
  cover=cover+provider%4*64
  -- A present-but-unidentified class effect cannot become confirmed absence.
  if aura.present and aura.present.value==true and not aura.auraID then cover=0 end
  if id==0 then flags=flags-flags%4 end -- no prepared rank is not learned proof
  local slot=F.druid and spec.deliverySlot or i==3 and 3 or i-1
  packet=packet..S.bytes(slot,1)..S.bytes(id,4)..S.bytes(flags,2)..S.bytes(aura.auraID or aura.relatedID or 0,4)..S.bytes(cover,1)..S.bytes(aura.remainingSeconds or 65535,2)
 end
 if raid then
  if not held and not raidRange then B.raid=nil;return end
  local recipientClass=G.classID(G.text(G.read(UnitClass,2,unit),16))
  if raidRecipient(unit)~=guid then return end
  local selector=ns.features.RecipientTargeting.raidSelector(unit,guid,now)
  if not selector or selector==0 then return end
  -- Keep confirmed out-of-combat in the low two bits. An unreadable class
  -- produces the original HHU1 trailer, with no inferred class.
  packet=packet..S.bytes(raid.index,1)..S.bytes(selector,2)..S.bytes(1+recipientClass*4,1)
 elseif combat then
  packet=packet..table.concat(combatKeys)
 end
 packet=packet..S.bytes(S.adler32(packet),4);assert(#packet<=(combat and 119 or raid and 117 or 113),"Optional buff page capacity")
 renderNativeCosts(packet,costReadings)
 return packet
end
