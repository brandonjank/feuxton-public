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
local function assignManaged(e,restoreLast)
 if restoreLast and type(SetOverrideBinding)~="function" then return end
 for _,key in ipairs(ns.wire.managedKeys.recipient) do
  if not T.reserved[key] and not ns.keyPolicy.managedReason(key) and action(key,false)=="" and action(key,true)=="" then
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
function T.raidHeld(unit,guid,now)
 local e=T.raid
 return e and e.unit==unit and e.identity==guid and e.pinUntil and now<e.pinUntil
end
local function disarmRaid(e)
 if e.buttonUnit then e.button:SetAttribute("type",nil);e.buttonUnit=nil end
end
function T.raidSelector(unit,guid,now)
 local S=ns.state
 if not S.managedSpells.available() or S.readableCall(InCombatLockdown)~=false then return end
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
 if not T.current(e) then return end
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
 local identity=G.text(G.read(UnitGUID,1,"target"),40)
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
