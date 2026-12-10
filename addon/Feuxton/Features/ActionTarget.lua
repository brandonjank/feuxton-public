-- Native Action Targeting is separate from the selected target and its receipts.
local _, ns = ...
local S = ns.state
local A = {inactive=1, active=2, unknown=3, packedSize=25}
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
