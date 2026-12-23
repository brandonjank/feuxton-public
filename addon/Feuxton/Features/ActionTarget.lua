-- Native Action Targeting is separate from the selected target and its receipts.
local _, ns = ...
local S = ns.state
local A = {inactive=1, active=2, unknown=3, packedSize=25, sentryPackedSize=20, legacySentryPackedSize=19, tankAssistPackedSize=23}
ns.features.ActionTarget=A

local unit="softenemy"
local uintLimit=4294967296
local session,generation=nil,0
local lastGuid,lastHard,lastTick,stable

local function configuredMode()
    local read=S.readableCall
    local value=read(S.safeField(C_CVar,"GetCVar") or GetCVar,"SoftTargetEnemy")
    if type(value)=="string" then value=tonumber(value) end
    if type(value)=="number" and value>=0 and value<=3 and value==math.floor(value) then return value end
end

local function usingGamepad()
    local read=S.readableCall
    local value=read(IsUsingGamepad)
    if type(value)=="boolean" then return value end
    -- A populated or unreadable device list proves nothing about active input.
    local devices=read(S.safeField(C_GamePad,"GetAllDeviceIDs"))
    if type(devices)=="table" then
        local ok,first=pcall(next,devices)
        if ok and not S.isSecret(first) and first==nil then return false end
    end
end

function A.mode()
    local configured=configuredMode()
    local gamepad=usingGamepad()
    if configured==0 then return A.inactive,configured,gamepad end
    if configured==3 then return A.active,configured,gamepad end
    if configured==1 or configured==2 then
        if type(gamepad)=="boolean" then
            local active=(configured==1)==gamepad
            return active and A.active or A.inactive,configured,gamepad
        end
    end
    return A.unknown,configured,gamepad
end

function A.pilotEnabled()
    return not S.isSecret(FeuxtonDB) and type(FeuxtonDB)=="table" and S.safeField(FeuxtonDB,"actionTargetPilot")==true
end

function A.invalidate()
    lastGuid,lastHard,lastTick,stable=nil,nil,nil,false
end

local function ordinal(value,limit)
    return not S.isSecret(value) and type(value)=="number" and value>=0 and value<limit and value==math.floor(value)
end

local function observe(guid,hard,tick)
    if session~=S.setupSession then
        A.invalidate()
        session,generation=S.setupSession,0
    end
    if guid~=lastGuid or hard~=lastHard then
        generation=generation%(uintLimit-1)+1
        stable=false
    elseif tick~=lastTick then
        stable=(tick-lastTick)%uintLimit==1
    end
    lastGuid,lastHard,lastTick=guid,hard,tick
end

local function arcaneRoute()
    local read=S.readableCall
    if not S.bindingsValid or type(S.actionTargetArcaneBinding)~="function" then return 0,0 end
    local binding=read(S.actionTargetArcaneBinding)
    local id=S.safeField(binding,"spellID")
    local key=S.compactBindingCode(S.safeField(binding,"key"))
    if not ordinal(id,2147483648) or id==0 or key==0 then return 0,0 end
    local current=S.safeField(read(S.spellAPI.GetSpellInfo,"Arcane Shot"),"spellID")
    local known=read(S.bookAPI.IsSpellKnown,id)
    if type(known)~="boolean" then known=read(IsSpellKnown,id) end
    if current~=id or known~=true then return 0,0 end
    return id,key
end

function A.packet(tick,coreMode)
    local mode,configured=A.mode()
    if coreMode~=A.active or mode~=A.active or not ordinal(tick,uintLimit) or not ordinal(S.setupSession,uintLimit) or not ordinal(S.auraGeneration,256) then
        A.invalidate()
        return nil
    end

    local read=S.readableCall
    local hard,hardAbsent=S.auraGeneration,read(UnitExists,"target")==false
    local exists=read(UnitExists,unit)==true
    local guid=hardAbsent and exists and read(UnitGUID,unit)
    if type(guid)=="string" and #guid>0 and #guid<=80 then observe(guid,hard,tick) else A.invalidate() end

    local flags=(exists and 32 or 0)+(hardAbsent and 64 or 0)
    local keyboardPilot=(configured==2 or configured==3) and A.pilotEnabled() and ns.features.GroupContext.player("class").value=="HUNTER"
    if keyboardPilot then flags=flags+16 end
    local id,key=0,0
    if lastGuid then
        if stable then flags=flags+8 end
        local living=read(UnitIsDeadOrGhost,unit)==false and read(UnitCanAttack,"player",unit)==true
            and read(UnitIsEnemy,unit,"player")==true and read(UnitPlayerControlled,unit)==false
            and not ns.features.TankAggro.isSelectedTotem(unit)
        if living then
            flags=flags+1
            local engaged=ns.features.GroupContext.player("combat").value==true and read(UnitAffectingCombat,unit)==true
                and ns.features.ControlEffects.engaged(unit)==true
            if engaged then
                flags=flags+2
                if keyboardPilot then
                    id,key=arcaneRoute()
                    local inRange=id>0 and read(S.spellAPI.IsSpellInRange,id,unit)
                    if inRange==true or inRange==1 then flags=flags+4 end
                end
            end
        end
    end
    local packet=ns.wire.schemas.actionTarget..S.bytes(S.setupSession,4)..S.bytes(tick,4)..S.bytes(hard,1)
        ..S.bytes(lastGuid and generation or 0,4)..S.bytes(flags,1)..S.bytes(id,4)..S.bytes(key,2)
    return packet..S.bytes(S.adler32(packet),4)
end

-- An inactive soft target leaves HAT1 available for a shorter, disjoint
-- selected-target report. Older readers skip this optional source by length.
local function singleKey(action,key)
    if S.isSecret(key) or type(key)~="string" or ns.keyPolicy.reason(key) then return 0 end
    local code
    if action=="TURNRIGHT" and key=="RIGHT" then code=39
    elseif action=="TURNLEFT" and key=="LEFT" then code=37
    elseif action=="TARGETNEARESTENEMY" and key=="TAB" then code=9
    else
        code=S.compactBindingCode(key)
        if code==0 or code>255 then return 0 end
    end
    -- Re-read both the saved assignment and effective override every update.
    if S.readableCall(GetBindingAction,key,false)~=action or S.readableCall(GetBindingAction,key,true)~=action then return 0 end
    return code
end

local function commandKey(action)
    local ok,first,second=pcall(GetBindingKey,action)
    if not ok then return 0 end
    local code=singleKey(action,first)
    if code==0 then code=singleKey(action,second) end
    return code
end

local function tri(value)
    return value==true and 2 or value==false and 1 or 0
end

local function hostileNpc(read,guid)
    if type(guid)~="string" then return nil end
    if #guid>80 or not guid:match("^Creature%-%d+") then return false end
    local reaction=read(UnitReaction,"target","player")
    local enemy,attackable=read(UnitIsEnemy,"target","player"),read(UnitCanAttack,"player","target")
    local player,controlled=read(UnitIsPlayer,"target"),read(UnitPlayerControlled,"target")
    if not ordinal(reaction,9) or reaction<1 or not (tri(enemy)>0 and tri(attackable)>0 and tri(player)>0 and tri(controlled)>0) then return nil end
    if type(UnitIsOtherPlayersPet)=="function" and read(UnitIsOtherPlayersPet,"target")~=false then return nil end
    return reaction<=3 and enemy and attackable and not player and not controlled and not ns.features.TankAggro.isSelectedTotem("target")
end

local function tapSupported()
    if S.isSecret(UnitIsTapDenied) then return false end
    return type(UnitIsTapDenied)=="function" or (UnitIsTapDenied==nil and
        type(UnitIsTapped)=="function" and type(UnitIsTappedByPlayer)=="function")
end

local function tapAllowed(read)
    -- Only an absent API selects the older pair. A failed, restricted or
    -- inconclusive current check must never be repaired by the legacy route.
    if UnitIsTapDenied==nil then
        local tapped,mine=read(UnitIsTapped,"target"),read(UnitIsTappedByPlayer,"target")
        if type(tapped)~="boolean" or type(mine)~="boolean" or (mine and not tapped) then return nil end
        return not tapped or mine
    end
    local denied=read(UnitIsTapDenied,"target")
    if denied==true then return false end
    if denied~=false then return nil end
    if type(UnitIsTapped)=="function" then
        local tapped=read(UnitIsTapped,"target")
        if tapped==true then return read(UnitIsTappedByPlayer,"target") end
        if tapped~=false then return nil end
    end
    return true
end

function A.sentryPacket(tick,coreMode,budget,recoveryOnly)
    if budget and budget<A.legacySentryPackedSize then return nil end
    if coreMode~=A.inactive or A.mode()~=A.inactive or S.bindingsValid~=true
        or not ordinal(tick,uintLimit) or not ordinal(S.setupSession,uintLimit) or not ordinal(S.auraGeneration,256) then return nil end
    local read,hard=S.readableCall,S.auraGeneration
    local exists=read(UnitExists,"target")
    if type(exists)~="boolean" then return nil end
    local dead,hostile,tap,guid,stationary
    if exists then dead=read(UnitIsDeadOrGhost,"target") end
    local elder=ns.features.Tangleclaw
    -- A verified focus can also qualify during a full setup fragment.
    -- Leave encounters, ordinary Sentry and the active soft target on their normal path.
    if recoveryOnly and (exists and dead~=true or elder and elder.active
        or read(UnitAffectingCombat,"player")~=true) then return nil end
    local focusOnly=recoveryOnly and read(GetPartyAssignment,"MAINTANK","player")~=true
    if focusOnly and read(UnitExists,"focus")~=true then return nil end
    if elder and (elder.active or elder.prepare) and (not budget or budget>=A.sentryPackedSize) then
        local ok,request,key,nativeReason=pcall(elder.offer,exists,dead,hard,tick)
        if ok and request then
            if hard~=S.auraGeneration or read(UnitExists,"target")~=exists then return nil end
            -- 'T' has no movement, Tab or assist fields. Fits the normal 23-byte page.
            local packet=ns.wire.schemas.actionTarget..S.bytes(S.setupSession,4)..S.bytes(tick,4)
                ..string.char(hard,nativeReason and 69 or 84,tri(exists)+4*tri(dead),nativeReason or 0,request)..S.bytes(key,2)
            return packet..S.bytes(S.adler32(packet),4)
        end
    end
    if type(UnitReaction)~="function" or not tapSupported() then return nil end
    if exists then
        guid=read(UnitGUID,"target")
        if dead==false then
            hostile=hostileNpc(read,guid)
            tap=tapAllowed(read)
        end
    end
    local speed=read(GetUnitSpeed,"player")
    if type(speed)=="number" and speed>=0 then stationary=speed==0 end
    if read(IsMouselooking)==true or read(IsPlayerMoving)==true then stationary=false end
    local turn,nearest=commandKey("TURNRIGHT"),commandKey("TARGETNEARESTENEMY")
    -- At the old exact budget, preserve the original page and checksum.
    local extended=not budget or budget>=A.sentryPackedSize
    local left=extended and commandKey("TURNLEFT") or 0
    if (turn~=0 and turn==nearest) or (left~=0 and (left==turn or left==nearest)) then return nil end
    local assist
    if not budget or budget>=A.tankAssistPackedSize then
        local selectors=ns.features.RecipientTargeting
        assist=read(selectors and selectors.tankAssist,exists,focusOnly)
    end
    if hard~=S.auraGeneration or read(UnitExists,"target")~=exists or (exists and read(UnitGUID,"target")~=guid) then return nil end
    local flags=tri(exists)+4*tri(dead)+16*tri(hostile)+64*tri(tap)+256*tri(stationary)
    local packet=ns.wire.schemas.actionTarget..S.bytes(S.setupSession,4)..S.bytes(tick,4)
        ..string.char(hard,83)..S.bytes(flags,2)..(extended and string.char(turn,nearest,left) or string.char(turn,nearest))
    if type(assist)=="string" and #assist==3 then packet=packet..assist
    elseif recoveryOnly then return nil end
    return packet..S.bytes(S.adler32(packet),4)
end

local events=CreateFrame("Frame")
for _,event in ipairs({"PLAYER_SOFT_ENEMY_CHANGED","PLAYER_TARGET_CHANGED","PLAYER_ENTERING_WORLD"}) do
    pcall(events.RegisterEvent,events,event)
end
events:SetScript("OnEvent",A.invalidate)

if type(SlashCmdList)=="table" then
    SLASH_FEUXTONACTIONTARGET1="/feuxtonactiontarget"
    SlashCmdList.FEUXTONACTIONTARGET=function(message)
        local choice=type(message)=="string" and message:lower():match("^%s*(%a*)%s*$")
        if choice=="on" or choice=="off" then
            if S.readableCall(InCombatLockdown)~=false then print("Feuxton: change the Action Targeting pilot outside combat.");return end
            if S.isSecret(FeuxtonDB) then return end
            if type(FeuxtonDB)~="table" then FeuxtonDB={} end
            FeuxtonDB.actionTargetPilot=choice=="on" or nil
            A.invalidate()
            if type(S.bindingsChanged)=="function" then S.bindingsChanged() elseif ns.markSetupDirty then ns.markSetupDirty() end
        elseif choice~="" then
            print("Feuxton: use /feuxtonactiontarget to inspect, or add on/off to set the Hunter pilot.")
            return
        end
        local mode,configured=A.mode()
        local state=mode==A.active and "active" or mode==A.inactive and "inactive" or "unknown"
        local read=S.readableCall
        local function label(value) return value==true and "yes" or value==false and "no" or "unknown" end
        local pilot=A.pilotEnabled() and "on" or "off"
        local restriction=configured==1 and " (controller-only, read-only)" or ""
        print("Feuxton: Action Targeting "..state..", SoftTargetEnemy="..tostring(configured or "unknown")
            ..", using gamepad="..label(read(IsUsingGamepad))..", hard target="..label(read(UnitExists,"target"))
            ..", soft enemy="..label(read(UnitExists,unit))..", Hunter pilot "..pilot..restriction..".")
    end
end
