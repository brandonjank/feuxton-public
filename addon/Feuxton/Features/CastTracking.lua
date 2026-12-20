-- Spell mana budgets. Costs stay paired with the currently resolved spell rank.
local _,ns=...
local P={};ns.features.CastTracking=P
local function fraction(id,known)
    local S=ns.state
    if known~=true or type(id)~="number" or id<=0 then return 255 end
    local maximum=S.readableCall(UnitPowerMax,"player",0)
    if type(maximum)~="number" or maximum<=0 then return 255 end
    local api=S.spellAPI.GetSpellPowerCost or GetSpellPowerCost
    if type(api)~="function" then return 255 end
    local ok,costs=pcall(api,id)
    if not ok or S.isSecret(costs) then return 255 end
    -- API documents nil for a resolved spell without resource costs.
    if costs==nil then return 0 end
    if type(costs)~="table" then return 255 end
    local total=0
    for _,entry in ipairs(costs) do
        local power=S.safeField(entry,"type")
        if type(power)~="number" then return 255 end
        if power==0 then
            local cost=S.safeField(entry,"cost")
            local perSecondOK,perSecond=pcall(function()return entry.costPerSec end)
            if not perSecondOK or S.isSecret(perSecond) then return 255 end
            local minimum=S.safeField(entry,"minCost")
            -- Variable / per-second costs cannot be bounded by an upfront cost.
            if type(cost)~="number" or cost<0 or (perSecond~=nil and (type(perSecond)~="number" or perSecond~=0)) or (minimum~=nil and (type(minimum)~="number" or minimum>cost)) then return 255 end
            total=total+cost
        end
    end
    return math.min(254,math.ceil(total/maximum*200))
end
P.manaFraction=fraction

-- UNIT_COMBAT exposes the victim, action and school. Ignore the secret amount.
-- Physical spells and ranged hits can also count as pressure. Missing or
-- restricted event coverage cannot establish a quiet melee window.
local meleeQuietSeconds=4
local avoidance={MISS=true,DODGE=true,PARRY=true,BLOCK=true,DEFLECT=true,EVADE=true,IMMUNE=true,ABSORB=true}
local incomingWatch,incomingChecked,observedAt,quietSince,pressureAt
local function resetIncomingMelee()
    observedAt,quietSince,pressureAt=nil,nil,nil
end
local function incomingMeleeEvent(_frame,event,unit,action,_flags,_amount,school)
    if event~="UNIT_COMBAT" then resetIncomingMelee();return end
    local S=ns.state
    if S.isSecret(unit) then observedAt,quietSince=nil,nil;return end
    if unit~="player" then return end
    if S.readableCall(UnitAffectingCombat,"player")~=true then resetIncomingMelee();return end
    local now=S.readableCall(GetTime)
    if type(now)~="number" then resetIncomingMelee();return end
    if S.isSecret(action) or type(action)~="string" or action=="" then observedAt=nil;quietSince=nil;return end
    if action=="WOUND" or avoidance[action] then
        if S.isSecret(school) or type(school)~="number" or school<0 or school~=math.floor(school) or action=="WOUND" and school==0 then
            observedAt=nil;quietSince=nil;return
        end
        if school%2==1 or school==0 and avoidance[action] then pressureAt=now end
    end
    observedAt=now
    quietSince=quietSince or now
end
function P.incomingMelee()
    local S=ns.state
    if not incomingChecked then
        incomingChecked=true
        local frame=CreateFrame("Frame")
        local ok=pcall(frame.RegisterUnitEvent,frame,"UNIT_COMBAT","player")
        if ok and S.readableCall(frame.IsEventRegistered,frame,"UNIT_COMBAT")==true then
            frame:RegisterEvent("PLAYER_ENTERING_WORLD")
            frame:RegisterEvent("PLAYER_REGEN_ENABLED")
            frame:RegisterEvent("PLAYER_DEAD")
            frame:SetScript("OnEvent",incomingMeleeEvent)
            incomingWatch=frame
        end
    end
    if not incomingWatch then return nil end
    local now=S.readableCall(GetTime)
    if type(now)~="number" or S.readableCall(UnitAffectingCombat,"player")~=true or
       observedAt and now<observedAt or pressureAt and now<pressureAt then
        resetIncomingMelee();return nil
    end
    if pressureAt and now-pressureAt<meleeQuietSeconds then return true end
    if observedAt and quietSince and now-quietSince>=meleeQuietSeconds then return false end
    return nil
end

-- Public cast events can include failed attempts at OTHER spells while a cast
-- is still active. Keep identity so those failures cannot erase its activity.
function P.newActivityState() return {serial=0} end
local function advanceActivity(state) state.serial=((state.serial or 0)+1)%4294967296 end
local function publicValue(value,kind)
    if ns.state.isSecret(value) or type(value)~=kind then return nil end
    if kind=="string" and value=="" then return nil end
    if kind=="number" and (value<=0 or value~=math.floor(value)) then return nil end
    return value
end
local function clearPolledIdle(state)state.idleFromPoll=nil;state.pollIdleFresh=nil end
-- First Aid use spells, not profession training. Match the app's list even
-- when the last item leaves the bags before the channel starts.
local firstAid={
    [746]=true,[1159]=true,[3267]=true,[3268]=true,[7162]=true,[7926]=true,[7927]=true,[10838]=true,[10839]=true,
    [18608]=true,[18610]=true,[23567]=true,[23568]=true,[23569]=true,[23696]=true,[24412]=true,[24413]=true,
    [24414]=true,[470345]=true,[1290863]=true,[1290865]=true,[1290867]=true,
}
local function bandageUse(id)
    if not id then return false end
    if firstAid[id] then return true end
    local B=ns.features.Bandages
    return B and B.selected and publicValue(B.selected.spellID,"number")==id
end
local function activityTime()
    local now=ns.state.readableCall(GetTime)
    if type(now)=="number" and now>=0 and now<math.huge then return now end
end
local function sameActivity(state,guid,id)
    if guid and state.guid then return guid==state.guid and (not id or not state.id or id==state.id) end
    if id and state.id then return id==state.id end
end
-- A request can precede CHANNEL_START by several captures. It only withholds
-- idle, never establishes a cast, channel, item use or lifecycle identity.
function P.protectedSent(state,guid,id)
    id=publicValue(id,"number")
    if state~=P.currentActivity or state.channelStart or (id~=5384 and not bandageUse(id)) then return false end
    local at=activityTime();if not at then return false end
    -- Feign is instant. Withhold idle until its aura or receipt can reach
    -- the app. A request alone must never authorize Pet Follow.
    local request={at=at,guid=publicValue(guid,"string"),id=id}
    if id==5384 then state.feignSent=request
    elseif not (state.bandageSent and state.bandageSent.succeeded) then state.bandageSent=request end
    return true
end
function P.channelFlag(state,value)
    if value==true or not (state.feignSent or state.bandageSent or state.channelStart) then return value end
    local now=activityTime()
    if state.feignSent then
        local request=state.feignSent
        if now and now>=request.at and now-request.at<(request.succeeded and .3 or .75) then return nil end
        state.feignSent=nil
    end
    if state.bandageSent then
        local at=state.bandageSent.at
        -- A confirmed bandage use can be the only readable event. Its start
        -- may be hidden or fall out of the event ring before the app reads it.
        if now and now>=at and now-at<(state.bandageSent.succeeded and 8.5 or .75) then return nil end
        state.bandageSent=nil
    end
    if state.channelStart then
        local at=state.channelStart
        if now and now>=at and now-at<8.5 then return nil end
        state.channelStart=nil
        -- Retire the old START without manufacturing idle on a restricted poll.
        if state.mode=="channel" then
            advanceActivity(state)
            state.channel=nil;state.mode=nil;state.guid=nil;state.id=nil
        end
    end
    return value
end
local function activityIdentity(state)
    if not state then return 0,0 end
    if state.mode=="cast" and state.cast==true then return state.id or 0,2 end
    if state.mode=="channel" and state.channel==true then return state.id or 0,3 end
    if state.cast==false and state.channel==false and (not state.idleFromPoll or state.pollIdleFresh==true) then return 0,1 end
    return 0,0
end
function P.activityEvent(state,event,guid,id)
    guid=publicValue(guid,"string");id=publicValue(id,"number")
    if event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_DEAD" then
        advanceActivity(state)
        state.bandageSent=nil;state.channelStart=nil;state.feignSent=nil
        clearPolledIdle(state);state.cast=nil;state.channel=nil;state.mode=nil;state.guid=nil;state.id=nil;return true
    end
    if state==P.currentActivity and event=="UNIT_SPELLCAST_SUCCEEDED" and not state.channelStart then
        -- A unit event can be the first public ID, including when SENT
        -- was restricted. Repaint immediately, before the periodic pass.
        if id==5384 and P.protectedSent(state,guid,id) then state.feignSent.succeeded=true;return true end
        if bandageUse(id) then
            if (not state.bandageSent or not sameActivity(state.bandageSent,guid,id)) and
               not P.protectedSent(state,guid,id) then return false end
            if not state.bandageSent.succeeded then
                state.bandageSent.at=activityTime() or state.bandageSent.at
                state.bandageSent.succeeded=true
            end
            return true
        end
    end
    if state.feignSent and (event=="UNIT_SPELLCAST_FAILED" or event=="UNIT_SPELLCAST_INTERRUPTED") and
       sameActivity(state.feignSent,guid,id) then state.feignSent=nil end
    if event=="UNIT_SPELLCAST_START" or event=="UNIT_SPELLCAST_CHANNEL_START" then
        if state==P.currentActivity then
            local channel=event=="UNIT_SPELLCAST_CHANNEL_START"
            -- Preserve the original bound even if the last item has disappeared.
            local same=state.channelStart and sameActivity(state,guid,id)
            local hold=channel and (same or not id or bandageUse(id) or state.bandageSent and sameActivity(state.bandageSent,guid,id))
            state.channelStart=hold and (same and state.channelStart or activityTime()) or nil
            if channel then state.bandageSent=nil end
        end
        advanceActivity(state)
        clearPolledIdle(state)
        state.mode=event=="UNIT_SPELLCAST_START" and "cast" or "channel"
        state.cast=state.mode=="cast";state.channel=state.mode=="channel"
        state.guid=guid;state.id=id;return true
    end
    if state.bandageSent and (event=="UNIT_SPELLCAST_FAILED" and not state.bandageSent.succeeded or event=="UNIT_SPELLCAST_INTERRUPTED" or
       event=="UNIT_SPELLCAST_CHANNEL_STOP") and sameActivity(state.bandageSent,guid,id) then
        state.bandageSent=nil
    end
    if not state.mode then
        if event=="UNIT_SPELLCAST_STOP" or event=="UNIT_SPELLCAST_CHANNEL_STOP" then
            if state.cast~=nil or state.channel~=nil then advanceActivity(state) end
            clearPolledIdle(state);state.cast=nil;state.channel=nil;return true
        end
        return false
    end
    if event=="UNIT_SPELLCAST_SUCCEEDED" and state.mode=="channel" then return false end
    if event=="UNIT_SPELLCAST_STOP" and state.mode~="cast" then return false end
    if event=="UNIT_SPELLCAST_CHANNEL_STOP" and state.mode~="channel" then return false end
    -- A failed use during an existing First Aid channel is not its STOP.
    if state.channelStart and event=="UNIT_SPELLCAST_FAILED" then return false end
    local matches=sameActivity(state,guid,id)
    if matches==true then
        advanceActivity(state)
        state.channelStart=nil
        clearPolledIdle(state);state.cast=false;state.channel=false;state.mode=nil;state.guid=nil;state.id=nil;return true
    end
    -- Unidentified failure is not an end-of-cast observation. An unidentified
    -- STOP becomes unknown until a readable API poll resolves it.
    if matches==nil and (event=="UNIT_SPELLCAST_STOP" or event=="UNIT_SPELLCAST_CHANNEL_STOP") then
        advanceActivity(state)
        clearPolledIdle(state);state[state.mode]=nil;state.mode=nil;state.guid=nil;state.id=nil;return true
    end
    return false
end
local function activityFallback(state,mode)
    -- A previous poll is not current evidence when the API becomes unreadable.
    -- Retained public event state keeps its existing fallback semantics.
    if state.idleFromPoll then return nil end
    return state[mode]
end
function P.activityFlag(state,fn,mode)
    local value=activityFallback(state,mode)
    if mode=="channel" and state.channelStart then value=nil end
    if not ns.state.isSecret(fn) and type(fn)=="function" then
        local ok,name=pcall(fn,"player")
        if ok and not ns.state.isSecret(name) then value=name~=nil end
    end
    if mode=="channel" then return P.channelFlag(state,value) end
    return value
end
local function publicIdle(fn)
    if ns.state.isSecret(fn) or type(fn)~="function" then return false end
    local ok,name=pcall(fn,"player")
    return ok and not ns.state.isSecret(name) and name==nil
end
function P.reconcileActivityIdle(state,castingInfo,channelInfo)
    if not state or state.mode~=nil or state.cast==true or state.channel==true then return false end
    local beforeID,beforeKind=activityIdentity(state)
    local castIdle,channelIdle=publicIdle(castingInfo),publicIdle(channelInfo)
    if castIdle and channelIdle then
        if state.cast~=false or state.channel~=false or state.idleFromPoll then
            state.cast=false;state.channel=false;state.mode=nil;state.guid=nil;state.id=nil
            state.idleFromPoll=true;state.pollIdleFresh=true
        end
    elseif state.idleFromPoll then state.pollIdleFresh=false end
    local id,kind=activityIdentity(state)
    if id~=beforeID or kind~=beforeKind then advanceActivity(state);return true end
    return false
end
-- Public identity from the current START lifecycle. A secret/new START clears
-- the previous ID; no retained receipt is treated as the current cast.
function P.activityIdentity()
    return activityIdentity(P.currentActivity)
end
-- A small independent lifecycle source joins diagnostic native timers to the
-- same completed main frame. It never supplies cast activity to execution.
function P.activityRecord()
    local id,kind=P.activityIdentity();local state=P.currentActivity
    return state and state.serial or 0,kind,id
end
function P.activityPacket()
    local S=ns.state
    -- Reconcile before the completed PCS1 source is consumed by FHS3. Only two
    -- successful public nil reads establish idle; no fallback enters this join.
    P.reconcileActivityIdle(P.currentActivity,UnitCastingInfo,UnitChannelInfo)
    local serial,kind,id=P.activityRecord()
    local packet=ns.wire.schemas.playerLifecycle..S.bytes(S.setupSession,4)..S.bytes(serial,4)..S.bytes(kind,1)..S.bytes(id,4)
    return packet..S.bytes(S.adler32(packet),4)
end

-- Shared public UI rejection feedback. UI_ERROR_MESSAGE contains no spell ID:
-- the optional spell association below is only a short temporal join with an
-- explicit player FAILED event. The app must also own the matching attempt.
local feedbackDefinitions
local categoryGlobals={
    {1,{"LE_GAME_ERR_OUT_OF_RANGE","LE_GAME_ERR_SPELL_FAILED_OUT_OF_RANGE"},{"SPELL_FAILED_OUT_OF_RANGE","ERR_OUT_OF_RANGE","ERR_SPELL_OUT_OF_RANGE"}},
    {2,{"LE_GAME_ERR_BADATTACKPOS","LE_GAME_ERR_BADATTACKFACING","LE_GAME_ERR_SPELL_FAILED_NOT_BEHIND","LE_GAME_ERR_SPELL_FAILED_UNIT_NOT_INFRONT"},{"SPELL_FAILED_UNIT_NOT_INFRONT","SPELL_FAILED_NOT_BEHIND","ERR_BADATTACKFACING","ERR_BADATTACKPOS"}},
    {3,{"LE_GAME_ERR_SPELL_FAILED_LINE_OF_SIGHT","LE_GAME_ERR_LINE_OF_SIGHT"},{"SPELL_FAILED_LINE_OF_SIGHT"}},
    {4,{"LE_GAME_ERR_INVALID_ATTACK_TARGET","LE_GAME_ERR_SPELL_FAILED_BAD_TARGETS","LE_GAME_ERR_SPELL_FAILED_TARGETS_DEAD","LE_GAME_ERR_SPELL_FAILED_TARGET_NOT_DEAD","LE_GAME_ERR_SPELL_FAILED_TARGET_CREATURETYPE","LE_GAME_ERR_SPELL_FAILED_LOWLEVEL"},{"SPELL_FAILED_BAD_TARGETS","SPELL_FAILED_TARGETS_DEAD","SPELL_FAILED_TARGET_NOT_DEAD","SPELL_FAILED_TARGET_NOT_PLAYER","SPELL_FAILED_TARGET_IS_PLAYER","SPELL_FAILED_TARGET_CREATURETYPE","SPELL_FAILED_TARGET_NOT_UNDEAD","SPELL_FAILED_TARGET_NOT_UNDEAD_OR_DEMON","SPELL_FAILED_LOWLEVEL","SPELL_FAILED_TARGET_TOO_LOW","ERR_INVALID_ATTACK_TARGET"}},
    {5,{"LE_GAME_ERR_SPELL_FAILED_IMMUNE","LE_GAME_ERR_ATTACK_IMMUNE","LE_GAME_ERR_SPELL_FAILED_AURA_BOUNCED"},{"SPELL_FAILED_IMMUNE","SPELL_FAILED_AURA_BOUNCED","ERR_ATTACK_IMMUNE_S"}},
    {6,{"LE_GAME_ERR_OUT_OF_MANA","LE_GAME_ERR_OUT_OF_RAGE","LE_GAME_ERR_OUT_OF_ENERGY","LE_GAME_ERR_OUT_OF_FOCUS","LE_GAME_ERR_SPELL_FAILED_NO_POWER"},{"SPELL_FAILED_NO_POWER","ERR_OUT_OF_MANA","ERR_OUT_OF_RAGE","ERR_OUT_OF_ENERGY","ERR_OUT_OF_FOCUS"}},
    {7,{"LE_GAME_ERR_SPELL_COOLDOWN","LE_GAME_ERR_SPELL_FAILED_NOT_READY"},{"SPELL_FAILED_NOT_READY","ERR_SPELL_COOLDOWN"}},
    {8,{"LE_GAME_ERR_SPELL_IN_PROGRESS","LE_GAME_ERR_SPELL_FAILED_SPELL_IN_PROGRESS"},{"SPELL_FAILED_SPELL_IN_PROGRESS","ERR_SPELL_IN_PROGRESS"}},
    {9,{"LE_GAME_ERR_SPELL_FAILED_INTERRUPTED"},{"SPELL_FAILED_INTERRUPTED"}},
}
local function feedbackNumber(value,minimum,maximum)
    if ns.state.isSecret(value) or type(value)~="number" or value~=value or value<minimum or value>maximum or value~=math.floor(value) then return nil end
    return value
end
local function feedbackText(value)
    if ns.state.isSecret(value) or type(value)~="string" or value=="" or #value>200 then return nil end
    return value
end
local function definitions()
    if feedbackDefinitions then return feedbackDefinitions end
    local values={codes={},texts={}}
    local function add(map,key,category)
        if key~=nil then if map[key]~=nil and map[key]~=category then map[key]=false else map[key]=category end end
    end
    for _,row in ipairs(categoryGlobals) do
        for _,name in ipairs(row[2]) do add(values.codes,feedbackNumber(ns.state.readableCall(function()return _G[name]end),1,65535),row[1]) end
        for _,name in ipairs(row[3]) do add(values.texts,feedbackText(ns.state.readableCall(function()return _G[name]end)),row[1]) end
    end
    feedbackDefinitions=values;return values
end
local function feedbackCategory(code,text)
    local known=definitions();local a=code and known.codes[code];local b=text and known.texts[text]
    if a and b and a~=b then return 0 end
    return a or b or 0
end
local function feedbackAdvance(state) state.sequence=((state.sequence or 0)+1)%65536 end
function P.newFeedbackState() return {sequence=0,registered=P.feedbackRegistered==true} end
local function feedbackJoin(state,now,generation)
    local event,failed=state.error,state.failed
    if not event or (event.category==0 and event.code==0) or event.associated or not failed or event.generation~=generation or failed.generation~=generation then return end
    local gap=math.abs(event.at-failed.at)
    if gap>.2 or now-event.at<0 or now-failed.at<0 then return end
    event.associated=true;event.id=failed.id;event.targetGeneration=generation
    -- A reason may arrive one update before FAILED. Publish a new revision
    -- when that same reason gains its explicitly marked temporal association.
    feedbackAdvance(state);event.sequence=state.sequence
end
function P.feedbackEvent(state,event,unit,a,b,c)
    if not state then return end
    local S=ns.state
    if event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_DEAD" or event=="PLAYER_TARGET_CHANGED" then
        state.failed=nil;state.error=nil;state.sent=nil
        if event=="PLAYER_ENTERING_WORLD" then feedbackDefinitions=nil end
        return
    end
    local now=S.readableCall(GetTime)
    local generation=feedbackNumber(S.auraGeneration,0,255)
    if type(now)~="number" or now~=now or now<0 or now>=4294967296 or not generation then state.failed=nil;state.error=nil;return end
    if event=="UI_ERROR_MESSAGE" then
        local code=feedbackNumber(unit,1,65535);local text=feedbackText(a)
        local category=feedbackCategory(code,text)
        if not code and category==0 then return end
        feedbackAdvance(state)
        state.error={at=now,generation=generation,code=code or 0,category=category,sequence=state.sequence}
        feedbackJoin(state,now,generation)
        return
    end
    if S.isSecret(unit) or unit~="player" then
        if event=="UNIT_SPELLCAST_FAILED" then state.failed=nil end
        return
    end
    if event=="UNIT_SPELLCAST_SENT" then
        state.failed=nil;state.error=nil
        state.sent={at=now,id=feedbackNumber(c,1,2147483647),guid=feedbackText(b),generation=generation}
    elseif event=="UNIT_SPELLCAST_START" or event=="UNIT_SPELLCAST_CHANNEL_START" then
        state.failed=nil;state.error=nil
    elseif event=="UNIT_SPELLCAST_SUCCEEDED" then
        state.failed=nil;state.error=nil;state.sent=nil
    elseif event=="UNIT_SPELLCAST_FAILED" then
        local id=feedbackNumber(b,1,2147483647);local guid=feedbackText(a)
        if not id then state.failed=nil;return end
        local sent=state.sent
        if sent and (sent.generation~=generation or sent.id and sent.id~=id or sent.guid and guid and sent.guid~=guid) then state.failed=nil;return end
        state.failed={at=now,id=id,guid=guid,generation=generation}
        feedbackJoin(state,now,generation)
    elseif event=="UNIT_SPELLCAST_INTERRUPTED" then state.failed=nil;state.error=nil end
end
function P.feedbackPacket(tick,now)
    local S=ns.state;local state=P.currentFeedback
    if S.isSecret(now) or type(now)~="number" or now~=now or now<0 or now>=4294967296 then now=S.readableCall(GetTime) end
    if type(now)~="number" or now~=now or now<0 or now>=4294967296 then now=nil end
    local event=state and state.registered and state.error
    local age=type(now)=="number" and event and now-event.at or nil
    if not age or age<0 then event=nil end
    local registered=state and state.registered==true
    local sequence,code,category,id,generation,ageMs,flags=0,0,0,0,0,65535,registered and 1 or 0
    if event then
        sequence=event.sequence;code=event.code;category=event.category
        ageMs=math.min(65534,math.floor(age*1000));flags=flags+(category>0 and 2 or 0)
        if event.associated then id=event.id;generation=event.targetGeneration;flags=flags+4 end
    end
    local packet=ns.wire.schemas.gameCastFeedback..S.bytes(S.setupSession,4)..S.bytes(tick,4)..S.bytes(sequence,2)..S.bytes(code,2)..S.bytes(category,1)..S.bytes(id,4)..S.bytes(generation,1)..S.bytes(ageMs,2)..S.bytes(flags,1)
    return packet..S.bytes(S.adler32(packet),4)
end
