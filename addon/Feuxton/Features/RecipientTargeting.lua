-- Shared recipient selectors and public confirmation. No ordinary Lua targets
-- or casts; native secure buttons are activated only by hardware input.
local _,ns=...
local T={revision=0,entries={},reserved={}}
ns.features.RecipientTargeting=T
T.units={"player","party1","party2","party3","party4","focus","mouseover","lasttarget","clear"}
T.commands={"TARGETSELF","TARGETPARTYMEMBER1","TARGETPARTYMEMBER2","TARGETPARTYMEMBER3","TARGETPARTYMEMBER4","TARGETFOCUS","TARGETMOUSEOVER","TARGETLASTTARGET"}
local function action(key,override) return ns.state.readableCall(GetBindingAction,key,override) end
function T.current(e)
 if not e or not e.key then return false end
 local reason=e.existing and ns.keyPolicy.reason or ns.keyPolicy.managedReason
 return not reason(e.key) and ns.state.compactBindingCode(e.key)>0
  and action(e.key,true)==e.action and (e.existing or action(e.key,false)=="")
end
local function targetButton(name,unit)
 local button=CreateFrame("Button",name,UIParent,"SecureActionButtonTemplate")
 button:SetSize(1,1);button:SetPoint("TOPLEFT",UIParent,"TOPLEFT",-10000,10000);button:SetAlpha(0)
 button:RegisterForClicks("AnyDown","AnyUp");button:SetAttribute("useOnKeyDown",true)
 button:SetAttribute("checkselfcast",false);button:SetAttribute("checkfocuscast",false);button:SetAttribute("checkmouseovercast",false)
 button:SetAttribute("type","target");button:SetAttribute("unit",unit)
 return button
end
local function assignManaged(e,restoreLast,pool,keepFree)
 if restoreLast and type(SetOverrideBinding)~="function" then return end
 for _,key in ipairs(pool or ns.wire.managedKeys.recipient) do
  if not T.reserved[key] and not ns.keyPolicy.managedReason(key) and action(key,false)=="" and action(key,true)=="" then
   if keepFree and keepFree>0 then
    keepFree=keepFree-1
   else
    local ok
    if restoreLast then ok=pcall(SetOverrideBinding,e.owner,false,key,e.action)
    else ok=pcall(SetOverrideBindingClick,e.owner,false,key,e.name,"LeftButton") end
    if ok and action(key,true)==e.action then T.reserved[key]=true;e.key=key;return end
    -- A rejected stock action cannot be repaired by spending more keys.
    if restoreLast then ClearOverrideBindings(e.owner);return end
    T.reserved[key]=true
   end
  end
 end
end

-- In a full Paladin raid the two dispel banks can consume every ordinary
-- spell shortcut before a spec change. Leave room for Seal of Command
-- and both Repentance buttons. If this would lose a dispel, use the room.
local function assignDispel(e,pools,paladinRaid)
 local spare=ns.wire.managedKeys.spellOverflow
 for _,pool in ipairs(pools) do
  assignManaged(e,false,pool,paladinRaid and pool==spare and 3)
  if e.key then return end
 end
 if paladinRaid then assignManaged(e,false,spare) end
end

-- An index owns one direct spell button, never a target/restore transaction.
-- These are the last claimants on spare keys. Never override a player key.
local raidButtons,partyButtons={},{}
local prepareRaidSelectors
function T.poisonUnit(i,party)
 if not party then return "raid"..i end
 return i==1 and "player" or "party"..(i-1)
end
function T.preparePoison(count,id,party)
 if ns.state.readableCall(InCombatLockdown)~=false then return end
 local poisonButtons=party and partyButtons or raidButtons
 for _,bank in ipairs({raidButtons,partyButtons}) do
  for index,e in ipairs(bank) do
   if e.key and (bank~=poisonButtons or index>count or id~=e.id or not T.current(e)) then
    ClearOverrideBindings(e.owner);T.reserved[e.key]=nil;e.key=nil
   end
  end
 end
 if not id then return end
 local paladinRaid=not party and count>0 and prepareRaidSelectors(id==1152 or id==4987)
 local keys=ns.wire.managedKeys
 -- Only HRP1 accepts these extra compact chords on earlier clients.
 -- A Cleanse button can also be used by HPM1, whose key list is fixed.
 local pools=paladinRaid and id==1152 and {keys.recipient,keys.raidPurify,keys.spellOverflow,keys.spell}
   or {keys.recipient,keys.spellOverflow,keys.spell}
 for i=1,count do
  local e=poisonButtons[i]
  if not e then
   local name=(party and "FeuxtonPoisonParty" or "FeuxtonPoisonRaid")..i
   local button=targetButton(name,T.poisonUnit(i,party))
   button:SetAttribute("type","spell")
   e={owner=button,name=name,action="CLICK "..name..":LeftButton"}
   poisonButtons[i]=e
  end
  if e.id~=id then e.owner:SetAttribute("spell",id);e.id=id end
  -- Paladin self dispels have their own secure button. The poison scanner
  -- deliberately never publishes the player's own raid slot.
  if not e.key and not (paladinRaid and ns.state.readableCall(UnitIsUnit,T.poisonUnit(i,false),"player")==true) then
   assignDispel(e,pools,paladinRaid)
  end
 end
end
function T.poisonCode(i,id,party)
 local e=(party and partyButtons or raidButtons)[i]
 if e and e.id==id and T.current(e) then return ns.state.compactBindingCode(e.key) end
end

-- Keep Purify delivery intact. If poison already has a Cleanse button on
-- this exact unit, share it. Otherwise use only an unbound spare chord.
local polyParty,polyRaid={},{}
local function releasePoly(e)
 if e.key then ClearOverrideBindings(e.owner);T.reserved[e.key]=nil;e.key=nil end
end
-- Allocate direct buttons only after every group slot has had a turn.
-- Release them before reallocating the group, including party/raid changes.
local directPoly={}
function T.releaseDirectPolymorph()
 if ns.state.readableCall(InCombatLockdown)~=false then return end
 for _,e in pairs(directPoly) do releasePoly(e) end
end
function T.prepareDirectPolymorph()
 if ns.state.readableCall(InCombatLockdown)~=false then return end
 for _,unit in ipairs({"target","mouseover"}) do
  local e=directPoly[unit]
  if not e then
   local name="FeuxtonPolyDirect"..unit
   local b=targetButton(name,unit)
   b:SetAttribute("type","spell");b:SetAttribute("spell",4987)
   e={owner=b,name=name,action="CLICK "..name..":LeftButton"}
   directPoly[unit]=e
  end
  local keys=ns.wire.managedKeys
  if not e.key then assignManaged(e,false,keys.groupCleanse) end
  if not e.key then assignManaged(e,false,keys.recipient) end
  if not e.key then assignManaged(e,false,keys.spellOverflow,3) end
  if not e.key then assignManaged(e,false,keys.spell) end
 end
end
function T.directPolymorphCode(unit)
 local e=directPoly[unit]
 if T.current(e) then return ns.state.compactBindingCode(e.key) end
end

function T.preparePolymorph(order,party)
 if ns.state.readableCall(InCombatLockdown)~=false then return end
 T.releaseDirectPolymorph()
 local bank=party and polyParty or polyRaid
 local ranks={}
 for rank,i in ipairs(order) do
  if not T.poisonCode(i,4987,party) then ranks[i]=rank end
 end
 for _,buttons in ipairs({polyParty,polyRaid}) do
  for i,e in pairs(buttons) do
   if buttons~=bank or not ranks[i] or not T.current(e) then releasePoly(e) end
  end
 end
 local paladinRaid=not party and #order>0 and prepareRaidSelectors(true)
 local keys=ns.wire.managedKeys
 for rank,i in ipairs(order) do
  if ranks[i] then
   local e=bank[i]
   if not e then
    local name=(party and "FeuxtonPolyParty" or "FeuxtonPolyRaid")..i
    local b=targetButton(name,T.poisonUnit(i,party))
    b:SetAttribute("type","spell");b:SetAttribute("spell",4987)
    e={owner=b,name=name,action="CLICK "..name..":LeftButton"}
    bank[i]=e
   end
   if not e.key then
    assignDispel(e,{keys.groupCleanse,keys.recipient,keys.spellOverflow,keys.spell},paladinRaid)
    -- A newly assigned healer may have joined an already full bank.
    if not e.key then
     for n=#order,rank+1,-1 do
      local spare=bank[order[n]]
      if spare and spare.key then
       local key=spare.key;releasePoly(spare);assignManaged(e,false,{key});break
      end
     end
    end
   end
  end
 end
end
function T.polymorphCode(i,party)
 local shared=T.poisonCode(i,4987,party)
 if shared then return shared end
 local e=(party and polyParty or polyRaid)[i]
 if T.current(e) then return ns.state.compactBindingCode(e.key) end
end

-- Each selector has its own key. Target the enemy directly, without borrowing
-- a friendly selector or using /assist, which can also start attacking.
local tankSelector,focusSelector,setFocusSelector,elderSelector,tank,nextTankScan,tankPinUntil
local tankEvents=CreateFrame("Frame")
for _,event in ipairs({"PLAYER_LOGIN","PLAYER_ENTERING_WORLD","PLAYER_REGEN_ENABLED",
 "GROUP_ROSTER_UPDATE","PLAYER_ROLES_ASSIGNED","UPDATE_BINDINGS"}) do
 pcall(tankEvents.RegisterEvent,tankEvents,event)
end
tankEvents:SetScript("OnEvent",function() nextTankScan=nil end)

local function teammateIdentity(read,unit)
 if read(UnitExists,unit)~=true or read(UnitIsPlayer,unit)~=true or read(UnitIsUnit,unit,"player")~=false
  or read(UnitIsConnected,unit)~=true or read(UnitIsDeadOrGhost,unit)~=false then return end
 local guid=read(UnitGUID,unit)
 if type(guid)=="string" and guid~="" then return guid end
end
local function findTank(read)
 local count=read(GetNumGroupMembers)
 if type(count)~="number" or count<2 or count>40 or count~=math.floor(count) then return end
 local raid=read(IsInRaid)
 if type(raid)~="boolean" or not raid and count>5 then return end
 local selfMain=read(GetPartyAssignment,"MAINTANK","player")
 if type(selfMain)~="boolean" then return nil,true end
 local fallback
 for i=1,raid and count or count-1 do
  local unit=(raid and "raid" or "party")..i
  local main=read(GetPartyAssignment,"MAINTANK",unit)
  if main==true or not selfMain and main==false and not fallback and read(UnitGroupRolesAssigned,unit)=="TANK" then
   local guid=teammateIdentity(read,unit)
   if guid then
    local candidate={unit=unit,target=unit.."target",identity=guid,code=raid and 10+i or i,raid=raid,coTank=selfMain}
    if main then return candidate,true end
    fallback=candidate
   end
  end
 end
 return fallback,true
end
local function currentTank(read,hasTarget)
 if not tank or read(IsInRaid)~=tank.raid or teammateIdentity(read,tank.unit)~=tank.identity then return false end
 local selfMain=read(GetPartyAssignment,"MAINTANK","player")
 local main=read(GetPartyAssignment,"MAINTANK",tank.unit)
 if selfMain==true then
  -- The other marked tank is a recovery path only. A focus request
  -- supplies no target state and can never use this branch.
  return main==true and (hasTarget==false or hasTarget==true and read(UnitIsDeadOrGhost,"target")==true)
   and read(UnitAffectingCombat,"player")==true and read(UnitCanAssist,"player",tank.unit)==true
 end
 return selfMain==false and (main==true or main==false and read(UnitGroupRolesAssigned,tank.unit)=="TANK")
end
local function mayFocus(read)
 return read(InCombatLockdown)==false and read(UnitAffectingCombat,"player")==false
  and read(UnitExists,"focus")==false and currentTank(read) and read(UnitCanAssist,"player",tank.unit)==true
end
local function armFocus(button)
 local read=ns.state.readableCall
 if read(InCombatLockdown)~=false then return end
 button:SetAttribute("type",nil)
 local now=read(GetTime)
 if not nextTankScan or type(now)~="number" or not setFocusSelector.validUntil or now>setFocusSelector.validUntil
  or not T.current(setFocusSelector) or not mayFocus(read) then return end
 -- The native macro still checks focus and combat when executed, even if
 -- the player set their own focus after the app read an empty slot.
 button:SetAttribute("macrotext","/stopmacro [@focus,exists][combat]\n/focus [nocombat,@"..tank.unit..",exists,help,nodead]")
 button:SetAttribute("type","macro")
end
local function disarmFocus(button)
 if ns.state.readableCall(InCombatLockdown)==false then button:SetAttribute("type",nil) end
end
local function refreshSelector(e,name,unit,macro)
 if not unit then
  if e and e.unit then
   e.button:SetAttribute("type",nil);e.unit=nil;e.validUntil=nil
   if e.key then ClearOverrideBindings(e.owner) end
  end
  return e
 end
 if not e then
  e={name=name,action="CLICK "..name..":LeftButton",owner=CreateFrame("Frame",nil,UIParent),button=targetButton(name,"none")}
  e.button:SetAttribute("type",nil)
  if unit=="setfocus" then
   e.button:SetAttribute("unit",nil)
   e.button:SetScript("PreClick",armFocus);e.button:SetScript("PostClick",disarmFocus)
  end
 end
 if e.unit~=unit then
  e.unit=unit
  if macro then
   e.button:SetAttribute("unit",nil);e.button:SetAttribute("macrotext",macro);e.button:SetAttribute("type","macro")
  elseif unit~="setfocus" then e.button:SetAttribute("unit",unit);e.button:SetAttribute("type","target") end
 end
 if not T.current(e) then
  if e.key then
   ClearOverrideBindings(e.owner)
   if not ns.keyPolicy.managedReason(e.key) and action(e.key,false)=="" and action(e.key,true)=="" then
    pcall(SetOverrideBindingClick,e.owner,false,e.key,e.name,"LeftButton")
   else e.key=nil end
  end
  if not e.key then assignManaged(e,false) end
 end
 return e
end
-- Fixed, target-only selector. Never reassign a button or chord in combat.
function T.prepareElder(enabled)
 if ns.state.readableCall(InCombatLockdown)~=false or not ns.state.managedSpells.available() then return end
 local feature=ns.features.Tangleclaw
 elderSelector=refreshSelector(elderSelector,"FeuxtonRecipientElderTotem",enabled and "elder",feature.macro)
 return not enabled or T.current(elderSelector)
end
function T.elderKey()
 if elderSelector and elderSelector.unit and T.current(elderSelector) then
  return ns.state.compactBindingCode(elderSelector.key)
 end
end
local function refreshTank(now)
 local S=ns.state
 local read=S.readableCall
 nextTankScan=now+5
 local chosen,grouped=findTank(read)
 local same=tank and chosen and tank.unit==chosen.unit and tank.identity==chosen.identity
 if read(InCombatLockdown)~=false or not S.managedSpells.available() then
  -- Roster events in combat may invalidate selectors but never retarget them.
  if not same then tank=nil end
  return
 end
 -- A published key for the previous tank must not select a replacement.
 if chosen and not same and tankPinUntil and now<=tankPinUntil then
  chosen=nil;nextTankScan=tankPinUntil+.01
 end
 tank=chosen
 focusSelector=refreshSelector(focusSelector,"FeuxtonRecipientFocusTarget",grouped and "focustarget")
 tankSelector=refreshSelector(tankSelector,"FeuxtonRecipientTankTarget",tank and tank.target)
 setFocusSelector=refreshSelector(setFocusSelector,"FeuxtonRecipientSetTankFocus",tank and not tank.coTank and "setfocus")
end
-- A full setup fragment can leave no room to call tankAssist before
-- lockdown. Prepare the fixed focus selector or a marked tank in advance.
function T.prepareCoTank(now)
 if type(now)~="number" or nextTankScan and now<nextTankScan then return end
 local read=ns.state.readableCall
 if read(InCombatLockdown)~=false then return end
 if read(GetPartyAssignment,"MAINTANK","player")==true then refreshTank(now);return end
 -- Prepare just the fixed focus button while the normal page is full.
 if read(IsInGroup)==true and ns.state.managedSpells.available() and not T.current(focusSelector) then
  focusSelector=refreshSelector(focusSelector,"FeuxtonRecipientFocusTarget","focustarget")
 end
end
local function friendlyFocus(read)
 if not teammateIdentity(read,"focus") or read(UnitCanAssist,"player","focus")~=true then return false end
 if read(UnitInParty,"focus")==true then return true end
 local index=read(UnitInRaid,"focus")
 return type(index)=="number" and index>=1 and index<=40 and index==math.floor(index)
end
local function engaged(read,enemy,hasTarget)
 return read(UnitExists,enemy)==true and read(UnitIsDeadOrGhost,enemy)==false and read(UnitCanAttack,"player",enemy)==true
  and read(UnitAffectingCombat,enemy)==true and (not hasTarget or read(UnitIsUnit,enemy,"target")==false)
end
local function selectorBytes(e,code)
 return string.char(code)..ns.state.bytes(ns.state.compactBindingCode(e.key),2)
end
function T.tankAssist(hasTarget,focusOnly)
 local S=ns.state
 local read=S.readableCall
 local now=read(GetTime)
 if type(now)~="number" then return end
 if not nextTankScan or now>=nextTankScan then refreshTank(now) end
 if not tank and not (focusSelector and focusSelector.unit) then return end
 local focus=read(UnitExists,"focus")
 if focus==true and focusSelector and focusSelector.unit and friendlyFocus(read)
  and engaged(read,"focustarget",hasTarget) and T.current(focusSelector) then return selectorBytes(focusSelector,5) end
 if focusOnly or not tank then return end
 if focus==false and mayFocus(read) and T.current(setFocusSelector) then
  tankPinUntil=now+.75;setFocusSelector.validUntil=tankPinUntil
  return selectorBytes(setFocusSelector,tank.code+64)
 end
 if currentTank(read,hasTarget) and engaged(read,tank.target,hasTarget) and T.current(tankSelector) then
  tankPinUntil=now+.75
  return selectorBytes(tankSelector,tank.code)
 end
end
function T.raidHeld(unit,guid,now)
 local e=T.raid
 return e and e.unit==unit and e.identity==guid and e.pinUntil and now<e.pinUntil
end
local function disarmRaid(e)
 if e.buttonUnit then e.button:SetAttribute("type",nil);e.buttonUnit=nil end
end
local function ensureRaidSelector(now)
 local S=ns.state
 if type(now)~="number" or not S.managedSpells.available() or S.readableCall(InCombatLockdown)~=false then return end
 local e=T.raid
 if not e then
  local name="FeuxtonRecipientRaid"
  e={name=name,action="CLICK "..name..":LeftButton",owner=CreateFrame("Frame",nil,UIParent),button=targetButton(name,"none")}
  T.raid=e
  e.button:SetAttribute("type",nil)
  e.button:SetScript("PreClick",function(_,mouse,down)
   if down==false or S.readableCall(InCombatLockdown)~=false then return end
   local at=S.readableCall(GetTime)
   local valid=T.current(e) and type(at)=="number" and e.activeUntil and at<=e.activeUntil and S.readableCall(IsInRaid)==true and
    S.readableCall(UnitAffectingCombat,"player")==false and S.readableCall(UnitGUID,e.unit)==e.identity and
    S.readableCall(UnitIsDeadOrGhost,e.unit)==false and S.readableCall(UnitIsConnected,e.unit)==true and
    S.readableCall(UnitCanAssist,"player",e.unit)==true and S.readableCall(UnitAffectingCombat,e.unit)==false
   if not valid then disarmRaid(e);return end
   e.pinUntil=at+3
  end)
 end
 if not T.current(e) and (not e.nextScan or now>=e.nextScan) then
  e.nextScan=now+1
  if not e.key then assignManaged(e,false)
  elseif action(e.key,false)=="" and action(e.key,true)=="" and not ns.keyPolicy.managedReason(e.key) then
   pcall(SetOverrideBindingClick,e.owner,false,e.key,e.name,"LeftButton")
  end
 end
 if T.current(e) then return e end
end
-- Poison and Polymorph run before the optional group pages on some
-- logins. Give shared selectors their normal first claim on recipient
-- shortcuts. The raid button stays disarmed until a qualified page.
prepareRaidSelectors=function(paladin)
 local read=ns.state.readableCall
 if read(IsInRaid)~=true then return end
 local now=read(GetTime)
 if type(now)~="number" then return end
 T.refresh()
 if not nextTankScan or now>=nextTankScan then refreshTank(now) end
 if paladin then ensureRaidSelector(now) end
 return paladin
end
function T.raidSelector(unit,guid,now)
 local S=ns.state
 local e=ensureRaidSelector(now)
 if not e then return end
 if e.unit~=unit or e.identity~=guid then
  -- Do not let a recently published chord select the next raid member.
  disarmRaid(e)
  if e.activeUntil and now<=e.activeUntil then return end
  e.unit=unit;e.identity=guid;e.pinUntil=nil
 end
 if e.buttonUnit~=unit then
  e.button:SetAttribute("unit",unit);e.button:SetAttribute("type","target");e.buttonUnit=unit
 end
 e.activeUntil=now+.75
 return S.compactBindingCode(e.key)
end
function T.refresh()
 local S=ns.state
 if S.readableCall(InCombatLockdown)~=false or not S.managedSpells.available() then return end
 local now=S.readableCall(GetTime)
 if type(now)~="number" or T.nextScan and now<T.nextScan then return end
 T.nextScan=now+1
 if not T.owner then
  T.owner=CreateFrame("Frame",nil,UIParent);T.owner:RegisterEvent("UPDATE_BINDINGS")
  T.owner:SetScript("OnEvent",function() T.nextScan=nil end)
 end
 local signature={}
 for i,unit in ipairs(T.units) do
  local e=T.entries[i]
  local existing
  local command=T.commands[i]
  if command and type(GetBindingKey)=="function" then
   local ok,a,b=pcall(GetBindingKey,command)
   if ok then for _,key in ipairs({a or false,b or false}) do
    if type(key)=="string" and not ns.keyPolicy.reason(key) and S.compactBindingCode(key)>0 and action(key,true)==command then existing=key;break end
   end end
  end
  if existing then
   if not e or e.key~=existing or not e.existing then
    if e and e.owner then ClearOverrideBindings(e.owner) end
    e={key=existing,action=command,existing=true};T.entries[i]=e
   end
  elseif not T.current(e) or e.existing then
   e=e and not e.existing and e or {};e.key=nil;e.existing=false
   if e.owner then ClearOverrideBindings(e.owner) else e.owner=CreateFrame("Frame",nil,UIParent) end
   local restoreLast=unit=="lasttarget"
   if restoreLast then
    -- Use the stock binding so WoW owns its previous-target history.
    e.action=command
   elseif not e.button then
    e.name="FeuxtonRecipient"..i;e.action="CLICK "..e.name..":LeftButton"
    e.button=targetButton(e.name,unit=="clear" and "none" or unit)
   end
   assignManaged(e,restoreLast)
   T.entries[i]=e
  end
  signature[i]=T.current(e) and e.key..":"..e.action or ""
 end
 local value=table.concat(signature,"|")
 if value~=T.signature then T.signature=value;T.revision=(T.revision+1)%4294967296 end
end
function T.packet(now,tick)
 local S=ns.state;local G=ns.features.GroupContext;local F=ns.features.Healing
 local flags=G.code(G.read(UnitExists,1,"target"))
 for i=1,7 do flags=flags+G.code(G.read(UnitIsUnit,1,"target",T.units[i]))*4^i end
 -- Match the native vitals GUID bound. Instance creatures can exceed the
 -- roster's 40 bytes. G.text omits oversized identities instead of clipping.
 local identity=G.text(G.read(UnitGUID,1,"target"),64)
 -- HHT5 advertises the shared beneficial-button self fallback. Every class
 -- supplies its own bounded spell list; no recipient/spell key permutations.
 local packet=ns.wire.schemas.recipientTargeting..S.bytes(S.setupSession,4)..S.bytes(tick,4)..S.bytes(S.auraGeneration,1)..S.bytes(F.revision,4)..S.bytes(flags,2)..S.bytes(#identity,1)..identity
 local existing=0
 for i=1,9 do local e=T.entries[i];local valid=T.current(e)
  packet=packet..S.bytes(valid and S.compactBindingCode(e.key) or 0,2)
  if valid and e.existing then existing=existing+2^(i-1) end
 end
 local spells=F.targetingSpecs()
 local delivery={}
 for i,spec in ipairs(spells) do
  local e=F.delivery(spec)
  if e and e.playerFriendly then existing=existing+2^(i+8) end
  delivery[i]=S.bytes(e and e.id or 0,4)..S.bytes(e and S.compactBindingCode(e.key) or 0,2)
 end
 -- Bits 0–8 identify reused WoW/player selector keys. Bits 9–13 identify player-owned
 -- bindings for the five regular Paladin recipient spells.
 packet=packet..S.bytes(existing,2)..S.bytes(#spells,1)..table.concat(delivery)
 return packet..S.bytes(S.adler32(packet),4)
end
