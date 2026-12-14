-- Auto pet only consumes observations from the current selected enemy.
local _, ns = ...
local S, T = ns.state, {}
ns.features.HunterPetThreat = T

-- A public false is authoritative. When the comparison is unavailable, only
-- two current, readable GUIDs can distinguish a match from a mismatch.
function T.matchesTarget()
    local read = S.readableCall
    local same = read(UnitIsUnit, "pettarget", "target")
    if type(same) == "boolean" then return same end
    if same ~= nil then return nil end
    local petTarget = read(UnitGUID, "pettarget")
    if type(petTarget) ~= "string" or petTarget == "" then return nil end
    local target = read(UnitGUID, "target")
    if type(target) ~= "string" or target == "" then return nil end
    return petTarget == target
end

-- Threat 2 is contested. Detailed threat can prove tanking without a
-- readable status, but only an explicit 3 proves a secure group tank.
local function threat(read, unit)
    local status = read(UnitThreatSituation, unit, "target")
    if status == 0 or status == 1 or status == 2 or status == 3 then
        return status >= 2, status == 3
    end
    if type(UnitDetailedThreatSituation) ~= "function" then return end
    local ok, holding, level = pcall(UnitDetailedThreatSituation, unit, "target")
    if not ok or S.isSecret(holding) or type(holding) ~= "boolean" then return end
    if S.isSecret(level) or level == nil then return holding, false end
    if (level == 0 or level == 1) and not holding then return false, false end
    if (level == 2 or level == 3) and holding then return true, level == 3 end
end

local function teammate(read)
    if read(UnitIsPlayer, "targettarget") ~= true or read(UnitCanAssist, "player", "targettarget") ~= true then return end
    local index = read(UnitInRaid, "targettarget")
    if type(index) == "number" and index >= 1 and index <= 40 and index == math.floor(index) then
        local unit = "raid"..index
        if read(UnitIsUnit, "targettarget", unit) == true then return unit end
        return
    end
    if read(UnitInParty, "targettarget") ~= true then return end
    for i = 1, 4 do
        local unit = "party"..i
        if read(UnitIsUnit, "targettarget", unit) == true then return unit end
    end
end

local function groupHolder(read, unit, secure)
    if read(UnitIsConnected, unit) ~= true then return 0 end
    local role = read(UnitGroupRolesAssigned, unit)
    local main = role ~= "TANK" and read(GetPartyAssignment, "MAINTANK", unit)
    if role == "TANK" or main == true then return secure and 4 or 5 end
    if main == false and (role == "HEALER" or role == "DAMAGER") then return 2 end
    return 0
end

-- The client may withhold targettarget identity even though it supplies
-- threat for the exact selected enemy by party token. Require one secure
-- holder for a rescue. Never guess from a class, a damaged health bar or
-- general combat involvement. Skip the group scan for pets and solo play.
local function hiddenVictim(read, petHolds)
    if petHolds then return 0 end
    local holding, secure = threat(read, "player")
    local raid = read(IsInRaid)
    local count = read(GetNumGroupMembers)
    if type(raid) ~= "boolean" or type(count) ~= "number" or count < 2
        or count > (raid and 40 or 5) or count ~= math.floor(count) then
        return secure and 1 or 0
    end
    local holder, certain
    for i = 1, raid and count or count - 1 do
        local unit = (raid and "raid" or "party")..i
        local tanking, stable = threat(read, unit)
        if tanking then
            local self = false
            if raid then self = read(UnitIsUnit, unit, "player") end
            if self == nil then return 0 end
            if not self then
                if holding or holder then return 0 end
                holder, certain = unit, stable
            end
        end
    end
    if secure then return 1 end
    if not holder or read(UnitExists, holder) ~= true or read(UnitIsPlayer, holder) ~= true
        or read(UnitIsDeadOrGhost, holder) ~= false or read(UnitCanAssist, "player", holder) ~= true then return 0 end
    local role = groupHolder(read, holder, certain)
    if role == 2 and not certain then return 0 end
    return role
end

local function victim(read)
    local petHolds = threat(read, "pet")
    local present = read(UnitExists, "targettarget")
    if present == false then return petHolds and 3 or 0 end
    if present ~= true then return hiddenVictim(read, petHolds) end
    local dead = read(UnitIsDeadOrGhost, "targettarget")
    if dead == true then return 0 end
    if dead ~= false then return hiddenVictim(read, petHolds) end
    local isPet = read(UnitIsUnit, "targettarget", "pet")
    if isPet == true then return petHolds and 3 or 0 end
    -- A cast can temporarily point at someone other than the threat holder.
    if petHolds then return 0 end
    local self = read(UnitIsUnit, "targettarget", "player")
    if self == true and isPet == false then return threat(read, "player") and 1 or 0 end
    -- A dungeon may hide target-of-target comparisons while still
    -- explicitly reporting secure Hunter threat on the selected enemy.
    if self ~= false then return hiddenVictim(read, petHolds) end
    local unit = teammate(read)
    if not unit then return 0 end
    local holding, secure = threat(read, unit)
    local role = groupHolder(read, unit, secure)
    if role == 2 and not holding then return 0 end
    return role
end

-- Victim: unknown, player, verified non-tank, pet, secure tank, other tank.
-- 0 unknown, 1 absent/different, 2 same, 3 identity unavailable with
-- a pet target present. Mode 3 only carries explicit @target skills.
function T.read()
    local read = S.readableCall
    if read(UnitExists, "target") ~= true or read(UnitCanAttack, "player", "target") ~= true
        or read(UnitIsDeadOrGhost, "target") ~= false
        or read(UnitExists, "pet") ~= true or read(UnitIsDeadOrGhost, "pet") ~= false then return 0, 0 end
    local combat = read(UnitAffectingCombat, "target")
    if combat == false then return 0, 0 end
    local present = read(UnitExists, "pettarget")
    if present == false then return 0, 1 end
    if present ~= true then return 0, 0 end
    local same = T.matchesTarget()
    if same == false then return 0, 1 end
    if same == nil then
        -- The app must verify current combat on the selected enemy,
        -- the pet and the Hunter. Never infer a match from a send.
        if read(UnitIsPlayer, "target") ~= false then return 0, 0 end
        return victim(read), 3
    end
    if combat ~= true then return 0, 0 end
    if read(UnitIsPlayer, "target") ~= false then return 0, 2 end
    return victim(read), 2
end
