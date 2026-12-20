-- Native spell colors, independent of the player's action bars. Secret
-- booleans go directly to supported native color APIs, never Lua decisions.
local _, ns = ...
local R={}
ns.features.RangeTracking=R
-- These helpers are for owned solid-color signals only. Factories establish
-- the white base once; live public or restricted colors always reach vertices.
function R.initialize(dot,r,g,b,a)
    dot:SetColorTexture(1,1,1,1)
    dot:SetVertexColor(r,g,b,a)
end

function R.paintColor(dot,r,g,b,a) dot:SetVertexColor(r,g,b,a) end
function R.paintFlag(dot,value)
    if ns.state.isSecret(value) or type(value)~="boolean" then R.paintColor(dot,1,.65,0,1)
    elseif value then R.paintColor(dot,0,1,0,1)
    else R.paintColor(dot,.2,.2,.2,1) end
end
-- Native-client comparison found broad per-update lookup/validation more
-- expensive than these reads. Keep direct guarded calls; a producer may share
-- one explicitly observed raw result locally with its own native pixel.
function R.range(fn,arg,unit)
    return pcall(fn,arg,unit)
end
function R.usability(fn,arg)
    return pcall(fn,arg)
end
function R.observeRange(fn,arg,unit)
    if type(fn)~="function" then return {status="unavailable"},false,nil end
    local ok,value=R.range(fn,arg,unit)
    if not ok then return {status="error"},false,value end
    return ns.features.GroupContext.scalar(value),true,value
end
function R.readRange(fn,arg,unit)
    local observation=R.observeRange(fn,arg,unit)
    return observation
end
function R.readUsability(fn,arg)
    if type(fn)~="function" then return {status="unavailable"},{status="unavailable"},false,nil,nil end
    local ok,usable,mana=R.usability(fn,arg)
    if not ok then return {status="error"},{status="error"},false,nil,nil end
    local G=ns.features.GroupContext
    return G.scalar(usable),G.scalar(mana),true,usable,mana,fn
end
-- Reuse immutable public palette endpoints, never a game observation or the
-- result of evaluating a restricted boolean. Reset if the API is replaced.
local paletteFactory,palette=nil,{}
local function publicColor(r,g,b,a)
    local S=ns.state
    if S.isSecret(r) or S.isSecret(g) or S.isSecret(b) or S.isSecret(a)
        or type(r)~="number" or type(g)~="number" or type(b)~="number" or type(a)~="number"
        or r~=r or g~=g or b~=b or a~=a then
        return CreateColor(r,g,b,a)
    end
    if paletteFactory~=CreateColor then paletteFactory=CreateColor;palette={} end
    local red=palette[r];if not red then red={};palette[r]=red end
    local green=red[g];if not green then green={};red[g]=green end
    local blue=green[b];if not blue then blue={};green[b]=blue end
    local result=blue[a]
    if not result then result=CreateColor(r,g,b,a);blue[a]=result end
    return result
end
local function color(dot,value,yes,no)
    if ns.state.isSecret(value) then
        if type(C_CurveUtil)~="table" or type(C_CurveUtil.EvaluateColorFromBoolean)~="function" or type(CreateColor)~="function" then return false end
        local result=C_CurveUtil.EvaluateColorFromBoolean(value,publicColor(unpack(yes)),publicColor(unpack(no)))
        dot:SetVertexColor(result:GetRGBA());return true
    end
    if type(value)~="boolean" then return false end
    dot:SetVertexColor(unpack(value and yes or no));return true
end
R.paintBoolean=color

-- These flags describe whether the current render succeeded, never its
-- restricted value. Only the dedicated flag pixels may skip repeated writes.
function R.spellFlags(signals,rangeOK,usableOK,direct,amber)
    local code=rangeOK and (direct and 2 or 1) or (amber and 3 or 0)
    if signals.rangeFlag~=code then
        signals.rangeFlag=nil
        if code==2 then signals[2]:SetVertexColor(0,1,1,1)
        elseif code==3 then signals[2]:SetVertexColor(1,.65,0,1)
        else R.paintFlag(signals[2],rangeOK) end
        signals.rangeFlag=code
    end
    if signals.usableFlag~=usableOK then
        signals.usableFlag=nil
        R.paintFlag(signals[4],usableOK)
        signals.usableFlag=usableOK
    end
end
-- Movement may also be restricted in combat. Paint the native boolean without
-- testing its value in Lua; the desktop observes the rendered flag.
function R.movement(dot)
    local S=ns.state
    local ok,value=pcall(IsPlayerMoving or function() end)
    if not ok or (not S.isSecret(value) and type(value)~="boolean") then
        local speed=S.readableCall(GetUnitSpeed,"player")
        value=nil
        if type(speed)=="number" then value=speed>0 end
    end
    dot:SetColorTexture(1,1,1,1)
    local painted,result=pcall(color,dot,value,{0,1,0,1},{.2,.2,.2,1})
    if not painted or result~=true then
        dot:SetVertexColor(1,1,1,1)
        dot:SetColorTexture(1,.65,0,1)
        return false
    end
    return true
end
local WHITE,OUT_OF_RANGE,NOT_USABLE={1,1,1,1},{1,0,0,1},{.4,.4,.4,1}
local function paintUsability(S,signals,usable,mana)
    if S.isSecret(mana) then
        if type(C_CurveUtil)~="table" or type(C_CurveUtil.EvaluateColorFromBoolean)~="function" or type(CreateColor)~="function" then return false end
        local blocked
        if S.isSecret(usable) then blocked=C_CurveUtil.EvaluateColorFromBoolean(usable,publicColor(1,1,1,1),publicColor(.4,.4,.4,1))
        elseif type(usable)=="boolean" then blocked=usable and publicColor(1,1,1,1) or publicColor(.4,.4,.4,1)
        else return false end
        local result=C_CurveUtil.EvaluateColorFromBoolean(mana,publicColor(.5,.5,1,1),blocked)
        signals[3]:SetVertexColor(result:GetRGBA());return true
    end
    if mana==true then signals[3]:SetVertexColor(.5,.5,1,1);return true end
    if mana~=false then return false end
    return color(signals[3],usable,WHITE,NOT_USABLE)
end
function R.render(signals,id,unit,observedRange,range,observedUsability,usable,mana,rangeSource,usableSource)
    local S=ns.state
    if type(id)~="number" or id<=0 then
        R.paintColor(signals[1],1,.65,0,1);R.paintColor(signals[3],1,.65,0,1)
        return false,false
    end
    local api=S.spellAPI or {}
    unit=unit or "target"
    -- A producer may pass its immediately preceding query for this exact
    -- spell/unit and API. Legacy name-based queries cannot stand in for the
    -- native numeric-ID call. Raw values never enter public records or a map.
    local rangeOK,usableOK=false,false
    local ok=observedRange==true and rangeSource~=nil and rangeSource==api.IsSpellInRange
    if not ok then ok,range=R.range(api.IsSpellInRange or function() end,id,unit) end
    if ok then
        local painted,result=pcall(color,signals[1],range,WHITE,OUT_OF_RANGE)
        rangeOK=painted and result==true
    end
    if not rangeOK then R.paintColor(signals[1],1,.65,0,1) end
    local ok=observedUsability==true and usableSource~=nil and usableSource==api.IsSpellUsable
    if not ok then ok,usable,mana=R.usability(api.IsSpellUsable or function() end,id) end
    if ok then
        local painted,result=pcall(paintUsability,S,signals,usable,mana)
        usableOK=painted and result==true
    end
    if not usableOK then R.paintColor(signals[3],1,.65,0,1) end
    return rangeOK,usableOK
end

-- Lazy, finite native-client comparison. It never paints gameplay state or
-- changes production sampling. Saved results contain timings/counts only.
do
    local lab
    local warmupCycles,measuredCycles=4,24
    -- Former 0.213 sampler, retained only for the isolated comparison. Its
    -- maps and raw references are never read by production spell updates.
    local legacy={}
    local updateToken,rangeSamples,usabilitySamples
    local function legacyCounter(key)
        local performance=ns.state.performance
        if not performance or not performance.enabled then return end
    end
    function legacy.beginUpdate()
        updateToken={};rangeSamples={};usabilitySamples={};return updateToken
    end
    function legacy.endUpdate()
        updateToken=nil;rangeSamples=nil;usabilitySamples=nil
    end
    local function sampleKey(fn,arg,unit,withUnit)
        local S=ns.state
        if not updateToken or S.isSecret(fn) or type(fn)~="function" or S.isSecret(arg) then return false end
        local kind=type(arg)
        if kind~="number" and kind~="string" then return false end
        if kind=="number" and (arg~=arg or arg==math.huge or arg==-math.huge) then return false end
        if withUnit and (S.isSecret(unit) or type(unit)~="string") then return false end
        return true
    end
    function legacy.range(fn,arg,unit)
        if not sampleKey(fn,arg,unit,true) then return pcall(fn,arg,unit) end
        local spells=rangeSamples[fn];if not spells then spells={};rangeSamples[fn]=spells end
        local units=spells[arg];if not units then units={};spells[arg]=units end
        local sample=units[unit]
        if not sample then legacyCounter("rangeQueries");local ok,value=pcall(fn,arg,unit);sample={ok,value};units[unit]=sample
        else legacyCounter("rangeReused") end
        return sample[1],sample[2]
    end
    function legacy.usability(fn,arg)
        if not sampleKey(fn,arg,nil,false) then return pcall(fn,arg) end
        local spells=usabilitySamples[fn];if not spells then spells={};usabilitySamples[fn]=spells end
        local sample=spells[arg]
        if not sample then legacyCounter("usabilityQueries");local ok,usable,mana=pcall(fn,arg);sample={ok,usable,mana};spells[arg]=sample
        else legacyCounter("usabilityReused") end
        return sample[1],sample[2],sample[3]
    end
    local function publicNumber(value)
        return not ns.state.isSecret(value) and type(value)=="number" and value==value and value~=math.huge and value~=-math.huge
    end
    local function clock()
        if type(debugprofilestop)~="function" then return nil end
        local ok,value=pcall(debugprofilestop)
        if ok and publicNumber(value) then return value end
    end
    local function publicFlag(fn,...)
        if type(fn)~="function" then return 0 end
        local ok,value=pcall(fn,...)
        if not ok or ns.state.isSecret(value) or type(value)~="boolean" then return 0 end
        return value and 2 or 1
    end
    local function stats()
        return {values={},invalidClock=0,errors=0,batches=0,requests=0}
    end
    local function summary(row)
        local values,total,maximum={},0,0
        for _,value in ipairs(row.values) do values[#values+1]=value;total=total+value;maximum=math.max(maximum,value) end
        table.sort(values)
        local count=#values
        return {sampleCount=count,meanMs=count>0 and total/count or 0,
            p50Ms=count>0 and values[math.ceil(count*.5)] or 0,p95Ms=count>0 and values[math.ceil(count*.95)] or 0,
            maximumMs=maximum,totalMs=total,invalidClock=row.invalidClock,errors=row.errors,batches=row.batches,requests=row.requests,
            samples=values}
    end
    local function save()
        if not lab then return end
        local direct,sampled=summary(lab.direct),summary(lab.sampled)
        local orders={};for i,value in ipairs(lab.orders) do orders[i]=value end
        local report={schema=1,samplerRevision=213,status=lab.status,errorCode=lab.errorCode or 0,build=lab.build,interface=lab.interface,
            combat=lab.combat,targetAvailable=lab.targetAvailable,combatAfter=lab.combatAfter or lab.combat,targetAfter=lab.targetAfter or lab.targetAvailable,
            contextChanges=lab.contextChanges or 0,knownSpellCount=lab.knownSpellCount,
            rangeAPI=lab.rangeDescriptor,usabilityAPI=lab.useDescriptor,clockAPI="debugprofilestop",
            rangeUnique=lab.rangeUnique,rangeRequests=lab.rangeRequests,usabilityUnique=lab.useUnique,usabilityRequests=lab.useRequests,
            requestsPerBatch=lab.traceCount,warmupCycles=warmupCycles,measuredCycles=measuredCycles,completedCycles=lab.cycle,
            directQueries=lab.directQueries or 0,sampledQueries=lab.sampledQueries or 0,
            directQueryErrors=lab.directQueryErrors or 0,sampledQueryErrors=lab.sampledQueryErrors or 0,
            direct=direct,sampled=sampled,orders=orders,ratioAvailable=direct.sampleCount>0 and sampled.sampleCount>0 and direct.meanMs>0 and 1 or 0,
            sampledToDirect=direct.meanMs>0 and sampled.meanMs/direct.meanMs or 0}
        if type(FeuxtonDB)~="table" then FeuxtonDB={} end
        FeuxtonDB.readTest=report
        return report
    end
    local function stop(status,code)
        if not lab then return end
        lab.status=status;lab.errorCode=code or 0
        lab.frame:SetScript("OnUpdate",nil);lab.trace=nil
        save()
    end
    local function execute(trace,sampled)
        local failures=0
        for _,request in ipairs(trace) do
            local ok
            if request.kind==1 then
                if sampled then ok=legacy.range(request.fn,request.arg,request.unit)
                else ok=pcall(request.fn,request.arg,request.unit) end
            elseif sampled then ok=legacy.usability(request.fn,request.arg)
            else ok=pcall(request.fn,request.arg) end
            if not ok then failures=failures+1 end
        end
        return failures
    end
    local function batch(trace,sampled,timed)
        -- Reentrant diagnostics must not replace a comparison's private scope.
        if updateToken then return false,0,nil,1 end
        local performance=ns.state.performance
        local enabled=performance and performance.enabled
        if performance then performance.enabled=false end
        local started=timed and clock() or nil
        local scope
        local ok,failures=pcall(function()
            if sampled then scope=legacy.beginUpdate() end
            return execute(trace,sampled)
        end)
        if sampled then legacy.endUpdate(scope) end
        local finished=timed and clock() or nil
        if performance then performance.enabled=enabled end
        if not ok then return false,0,nil,2 end
        local duration
        if started and finished and finished>=started then
            local elapsed=finished-started;if publicNumber(elapsed) then duration=elapsed end
        end
        return true,failures,duration,0
    end
    local function counted(trace,sampled)
        local wrapped,prepared,calls={},{},0
        for _,request in ipairs(trace) do
            local fn=wrapped[request.fn]
            if not fn then
                local original=request.fn
                fn=function(...) calls=calls+1;return original(...) end
                wrapped[original]=fn
            end
            prepared[#prepared+1]={kind=request.kind,fn=fn,arg=request.arg,unit=request.unit}
        end
        local ok,failures,_,code=batch(prepared,sampled,false)
        return ok,calls,failures,code
    end
    local function prepare()
        local S=ns.state;local api=S.spellAPI or {};local book=S.bookAPI or {}
        local rangeFn,useFn=api.IsSpellInRange or IsSpellInRange,api.IsSpellUsable or IsUsableSpell
        if type(rangeFn)~="function" or type(useFn)~="function" then return nil,3 end
        local ok,_,class=pcall(UnitClass,"player")
        if not ok or S.isSecret(class) or type(class)~="string" then return nil,4 end
        local module=ns.classes and ns.classes[class]
        local specs=class=="HUNTER" and S.hunterSpecs or module and module.specs
        if type(specs)~="table" then return nil,4 end
        local spells,seen={},{}
        for _,spec in ipairs(specs) do
            local info=S.readableCall(api.GetSpellInfo,spec.name);local id=S.safeField(info,"spellID")
            local known=publicNumber(id) and id>0 and id==math.floor(id) and S.readableCall(book.IsSpellKnown or IsSpellKnown,id)
            if known==true and not seen[id] then
                spells[#spells+1]={id=id,name=spec.name};seen[id]=true
                if #spells==15 then break end
            end
        end
        if #spells<3 then return nil,5 end
        local targetAvailable=publicFlag(UnitExists,"target")
        if targetAvailable~=2 then return nil,6 end
        local trace={}
        for _,spell in ipairs(spells) do for _,unit in ipairs({"target","player"}) do
            trace[#trace+1]={kind=1,fn=rangeFn,arg=api.IsSpellInRange and spell.id or spell.name,unit=unit}
        end end
        local rangeUnique=#trace;local repeated=math.floor(rangeUnique*.37+.5)
        for i=1,repeated do trace[#trace+1]=trace[i] end
        local rangeRequests=#trace
        for _,spell in ipairs(spells) do trace[#trace+1]={kind=2,fn=useFn,arg=spell.id} end
        for i=1,#spells do trace[#trace+1]=trace[rangeRequests+i] end
        assert(#trace<=80,"Read comparison request bound")
        local build,interface=0,0
        if type(GetBuildInfo)=="function" then
            local valid,_,rawBuild,_,rawInterface=pcall(GetBuildInfo)
            if valid then
                if not S.isSecret(rawBuild) and (type(rawBuild)=="string" or type(rawBuild)=="number") then
                    local number=tonumber(rawBuild);if publicNumber(number) and number>=0 then build=number end
                end
                if publicNumber(rawInterface) and rawInterface>=0 then interface=rawInterface end
            end
        end
        return {trace=trace,traceCount=#trace,knownSpellCount=#spells,rangeUnique=rangeUnique,rangeRequests=rangeRequests,
            useUnique=#spells,useRequests=#spells*2,build=build,interface=interface,combat=publicFlag(UnitAffectingCombat,"player"),targetAvailable=targetAvailable,
            rangeDescriptor=api.IsSpellInRange and "C_Spell.IsSpellInRange" or "IsSpellInRange",
            useDescriptor=api.IsSpellUsable and "C_Spell.IsSpellUsable" or "IsUsableSpell"}
    end
    local function step()
        if not lab or lab.status~=1 then return end
        lab.combatAfter=publicFlag(UnitAffectingCombat,"player");lab.targetAfter=publicFlag(UnitExists,"target")
        if lab.combatAfter~=lab.combat then lab.contextChanges=(lab.contextChanges or 0)+1 end
        if lab.targetAfter~=2 then stop(4,9);return end
        local cycle=lab.cycle+1;local order=cycle%2==1 and {false,true,true,false} or {true,false,false,true}
        local measured=cycle>warmupCycles
        for _,sampled in ipairs(order) do
            local ok,failures,duration,code=batch(lab.trace,sampled,true)
            if not ok then stop(4,code);return end
            local row=sampled and lab.sampled or lab.direct
            row.errors=row.errors+failures
            if measured then
                row.batches=row.batches+1;row.requests=row.requests+lab.traceCount
                if duration then row.values[#row.values+1]=duration else row.invalidClock=row.invalidClock+1 end
            end
            if failures>0 then stop(4,7);return end
        end
        lab.cycle=cycle;lab.orders[#lab.orders+1]=cycle%2==1 and 1 or 2
        if cycle>=warmupCycles+measuredCycles then
            stop(2);print("Feuxton read comparison complete; /feuxtonreadtest report. A later /reload saves the numeric report.")
        else save() end
    end
    local function run()
        if lab and lab.status==1 then stop(3) end
        local ok,prepared,code=pcall(prepare)
        if not ok or not prepared then
            print("Feuxton: read comparison unavailable ("..tostring(ok and code or 8).."). Select a target and use a loaded class with at least three learned spells.")
            return
        end
        local frame=lab and lab.frame or CreateFrame("Frame")
        lab=prepared;lab.frame=frame;lab.status=1;lab.errorCode=0;lab.cycle=0;lab.orders={};lab.direct=stats();lab.sampled=stats();lab.elapsed=0
        local directOK,directCalls,directErrors,directCode=counted(lab.trace,false)
        local sampledOK,sampledCalls,sampledErrors,sampledCode=counted(lab.trace,true)
        lab.directQueries=directCalls;lab.sampledQueries=sampledCalls;lab.directQueryErrors=directErrors;lab.sampledQueryErrors=sampledErrors
        if not directOK or not sampledOK or directErrors>0 or sampledErrors>0 then stop(4,not directOK and directCode or not sampledOK and sampledCode or 7);return end
        save()
        frame:SetScript("OnUpdate",function(_,elapsed)
            if not lab or lab.status~=1 then return end
            lab.elapsed=lab.elapsed+elapsed;if lab.elapsed<.1 then return end;lab.elapsed=0
            local completed=pcall(step)
            if not completed then stop(4,8) end
        end)
        print("Feuxton: read comparison running for 28 bounded cycles; production sampling and casting are unchanged.")
    end
    local function report()
        local result=lab and save() or type(FeuxtonDB)=="table" and FeuxtonDB.readTest
        if type(result)~="table" then print("Feuxton: no read comparison; /feuxtonreadtest run.");return end
        local state=({"Running","Complete","Stopped","Failed"})[result.status] or "Unknown"
        local lines={"Feuxton native read comparison · direct versus former 0.213 sampler",string.format("%s; build %d / interface %d; combat %d to %d / target available %d to %d (0 unknown, 1 no, 2 yes); %d changed-context cycles.",state,result.build,result.interface,result.combat,result.combatAfter,result.targetAvailable,result.targetAfter,result.contextChanges),
            string.format("%d learned spells; range %d unique / %d requests; usability %d unique / %d requests; %d requests per batch.",result.knownSpellCount,result.rangeUnique,result.rangeRequests,result.usabilityUnique,result.usabilityRequests,result.requestsPerBatch),
            string.format("%d/%d cycles; first %d warm-up; ABBA/BAAB alternation; two guarded clocks per batch.",result.completedCycles,result.warmupCycles+result.measuredCycles,result.warmupCycles),
            string.format("Untimed native-call check: direct %d / sampled %d; query failures %d / %d.",result.directQueries,result.sampledQueries,result.directQueryErrors,result.sampledQueryErrors)}
        for _,key in ipairs({"direct","sampled"}) do
            local row=result[key]
            lines[#lines+1]=string.format("%s: mean %.4f / p50 %.4f / p95 %.4f ms; %d samples; %d invalid clocks; %d query errors.",key,row.meanMs,row.p50Ms,row.p95Ms,row.sampleCount,row.invalidClock,row.errors)
        end
        lines[#lines+1]=result.ratioAvailable==1 and string.format("Sampled/direct %.4f; below 1 favors sampling. Error code %d. Counters disabled for both methods.",result.sampledToDirect,result.errorCode) or string.format("Ratio unavailable. Error code %d. Counters disabled for both methods.",result.errorCode)
        lines[#lines+1]="Read-only fixed trace on selected target and player. Public/restricted query values are neither inspected nor saved. This comparison does not measure whole-addon savings."
        local S=ns.state
        if S.edit and S.panel then S.edit:SetText(table.concat(lines,"\n"));S.panel:Show();S.edit:SetFocus();S.edit:HighlightText()
        else print(table.concat(lines,"\n")) end
    end
    if type(SlashCmdList)=="table" then
        SLASH_FEUXTONREADTEST1="/feuxtonreadtest"
        SlashCmdList.FEUXTONREADTEST=function(message)
            message=(message or ""):lower():match("^%s*(.-)%s*$")
            if message=="run" then run()
            elseif message=="report" then report()
            elseif message=="off" then if lab and lab.status==1 then stop(3) end;print("Feuxton read comparison OFF.")
            else print("Feuxton: /feuxtonreadtest run, /feuxtonreadtest report, /feuxtonreadtest off.") end
        end
    end
end

-- Shared read-only player-centered census for the production spell-reach link.
-- This is a lower bound of engaged enemies in one learned spell's reach. It
-- says nothing about enemy-to-enemy distance or a target-centered AoE radius.
-- Only public guarded values are sampled; restricted results remain unknown.
do
    local C={reasonNames={
        [0]="matched",[1]="absent",[2]="self",[3]="dead",[4]="notAttackable",
        [5]="notCombat",[6]="notVisible",[7]="engagementUnknown",[8]="identityUnknown",
        [9]="probeUnavailable",[10]="rangeUnknown",[11]="outOfRange",
        [12]="eligibilityUnknown",[13]="duplicate"}}
    ns.features.RangeCensus=C
    local candidates={HUNTER={"Serpent Sting","Arcane Shot"},WARLOCK={"Corruption","Shadow Bolt"},
        PALADIN={"Judgement","Exorcism"},SHAMAN={"Lightning Bolt","Flame Shock"},DRUID={"Wrath","Moonfire"}}
    local tokens,order={}, {41,42}
    for i=1,40 do tokens[i]="nameplate"..i;order[#order+1]=i end
    tokens[41]="target";tokens[42]="mouseover"
    -- Only the immediate HUD consumer opts in to read-only constant rows.
    -- Run sample() for every slot and never reuse a prior observation.
    local absentRows={}
    for i,token in ipairs(tokens) do absentRows[i]={unit=token,status=1,reason=1,alias=0} end
    local cachedProbe
    local function public(fn,...)
        if type(fn)~="function" then return nil end
        return ns.state.readableCall(fn,...)
    end
    local function number(value)
        return not ns.state.isSecret(value) and type(value)=="number" and value==value and value~=math.huge and value~=-math.huge
    end
    local function known(id,book)
        local result=public(book.IsSpellKnown,id)
        if type(result)~="boolean" then result=public(IsSpellKnown,id) end
        return result==true
    end
    local function classKey()
        local class=ns.features.GroupContext.player("class").value
        if type(class)=="string" and #class<=24 then return class end
    end
    function C.invalidate() cachedProbe=nil end
    local function probe()
        local S=ns.state;local class=classKey();local api=S.spellAPI or {};local book=S.bookAPI or {}
        local now=public(GetTime)
        if cachedProbe and cachedProbe.class==class and cachedProbe.infoAPI==api.GetSpellInfo
            and cachedProbe.knownAPI==book.IsSpellKnown and number(now) and now>=cachedProbe.at and now-cachedProbe.at<1
            and (cachedProbe.id==0 or known(cachedProbe.id,book)) then return cachedProbe end
        local result={class=class,id=0,range=0,name=nil,at=number(now) and now or 0,infoAPI=api.GetSpellInfo,knownAPI=book.IsSpellKnown}
        for _,name in ipairs(candidates[class] or {}) do
            local info=public(api.GetSpellInfo,name);local id=S.safeField(info,"spellID")
            local minimum,maximum=S.safeField(info,"minRange"),S.safeField(info,"maxRange")
            if number(id) and id>0 and id<2147483648 and id==math.floor(id) and known(id,book)
                and number(minimum) and number(maximum) and minimum>=0 and maximum>0 and maximum<=100 and minimum<=maximum then
                result.id=id;result.range=maximum;result.minRangeYards=minimum;result.maxRangeYards=maximum;result.name=name;break
            end
        end
        cachedProbe=number(now) and result or nil
        return result
    end
    local function identity(unit)
        local guid=public(UnitGUID,unit)
        -- Keep diagnostics bounded. An unavailable/restricted identity cannot
        -- become a unique enemy, and no truncated identity is ever compared.
        if type(guid)=="string" and #guid>0 and #guid<=64 and guid:match("^[%w%-]+$") then return guid end
    end
    -- Compact record states: 0 unknown, 1 excluded, 2 confirmed, 3 duplicate.
    -- Public GUIDs are used only inside this capture, never exported in records.
    local function sample(unit,index,selected,seen,playerGUID)
        local exists=public(UnitExists,unit)
        if exists==false then return 1,1,0,false end
        if exists~=true then return 0,12,0,false end
        local guid=identity(unit)
        if not guid then return 0,8,0,true end
        local alias=seen[guid]
        if alias then return 3,13,alias,false end
        seen[guid]=index
        if guid==playerGUID or public(UnitIsUnit,unit,"player")==true then return 1,2,0,false end
        local dead=public(UnitIsDeadOrGhost,unit)
        if dead==true then return 1,3,0,false end
        if dead~=false then return 0,12,0,false end
        local hostile=public(UnitCanAttack,"player",unit)
        if hostile==false then return 1,4,0,false end
        if hostile~=true then return 0,12,0,false end
        local combat=public(UnitAffectingCombat,unit)
        if combat==false then return 1,5,0,false end
        if combat~=true then return 0,12,0,false end
        local visible=public(UnitIsVisible,unit)
        if visible==false then return 1,6,0,false end
        if visible~=true then return 0,12,0,false end
        local support=ns.features.ControlEffects
        local engaged=public(support and support.engaged,unit)
        if engaged~=true then return 0,7,0,false end
        if selected.id==0 then return 0,9,0,false end
        local api=ns.state.spellAPI or {};local rangeFn=api.IsSpellInRange or IsSpellInRange
        if type(rangeFn)~="function" then return 0,10,0,false end
        local ok,inRange=R.range(rangeFn,api.IsSpellInRange and selected.id or selected.name,unit)
        -- This diagnostic deliberately does not render or inspect a secret
        -- result. Restricted range observations remain unknown here.
        if not ok or ns.state.isSecret(inRange) or type(inRange)~="boolean" then return 0,10,0,false end
        return inRange and 2 or 1,inRange and 0 or 11,0,false
    end
    function C.capture(includeRecords,sharedAbsent)
        local selected=probe();local result={probeID=selected.id,rangeYards=selected.range,minRangeYards=selected.minRangeYards,maxRangeYards=selected.maxRangeYards,
            confirmed=0,unknown=0,excluded=0,sampled=42,duplicate=0,identityUnknown=0}
        local seen,playerGUID={},identity("player")
        if includeRecords==true then result.records={} end
        -- Prefer the explicit target/mouseover aliases before nameplates. Each
        -- public GUID gets at most one range query in this capture, never a
        -- carried-over observation from a previous capture or another spell.
        for _,index in ipairs(order) do
            local state,reason,alias,identityUnknown=sample(tokens[index],index,selected,seen,playerGUID)
            if state==2 then result.confirmed=result.confirmed+1
            elseif state==0 then result.unknown=result.unknown+1
            elseif state==1 then result.excluded=result.excluded+1
            else result.duplicate=result.duplicate+1 end
            if identityUnknown then result.identityUnknown=result.identityUnknown+1 end
            if result.records then
                result.records[index]=sharedAbsent==true and state==1 and reason==1 and alias==0 and absentRows[index]
                    or {unit=tokens[index],status=state,reason=reason,alias=alias}
            end
        end
        return result
    end
end
