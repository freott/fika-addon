-- Measures the camps: XP, kills, time, coins, deaths and where the kills were, one record (a visit) per stay at a camp. Only
-- fights near the camp count, and a long time without one is taken out. In a fight it only adds up numbers.
local _, grinder = ...
-- A gap between fights up to this many seconds is part of the camp (eating, waiting for mobs). A longer one is a break.
local BREAK_SECONDS = 180
-- After this the next fight is a new visit.
local NEW_VISIT_SECONDS = 1800
-- Yards from the middle of the camp that still count as the camp.
local CAMP_RANGE = 250
-- XP this soon after a fight is from a kill. Other XP is a quest or a discovery.
local KILL_XP_SECONDS = 5
local SPOT_YARDS = 20
local MAX_VISITS = 300

local isPaused = false
local fightStartedAt, fightEndedAt
local lastXP, lastXPMax, lastMoney

function grinder.IsMeasuring() return grinder.IsOn() and grinder.settings.isMeasuring end
function grinder.IsPaused() return isPaused end
function grinder.LiveVisit() return grinder.character.liveVisit end

-- Yards north and west of the middle of a camp, nil when the game does not say where the player is.
local function offsetFrom(camp)
    local place = grinder.WorldPlace(camp)
    local north, west, _, continentID = UnitPosition("player")
    if not place or Fika.IsSecret(north, west) or not north then return nil end
    if continentID ~= place.continentID then return math.huge, math.huge end
    return north - place.north, west - place.west
end

local function isNear(camp)
    local north, west = offsetFrom(camp)
    return north == nil or north * north + west * west <= CAMP_RANGE * CAMP_RANGE, north, west
end

local function levelRecord(visit)
    local key = tostring(UnitLevel("player"))
    visit.levels[key] = visit.levels[key] or { seconds = 0, xp = 0, kills = 0 }
    return visit.levels[key]
end

-- The part of the visit with the buffs of this moment.
local function buffRecord(visit)
    visit.buffs = visit.buffs or {}
    local key = grinder.BuffKey()
    visit.buffs[key] = visit.buffs[key] or { seconds = 0, xp = 0, kills = 0 }
    return visit.buffs[key]
end

-- Adds the time since the last thing that happened, or counts it as a break. Returns the parts of the visit that go on now: the
-- level's and the buffs'.
local function addTime(visit, now)
    local gap, level, buffs = math.max(0, now - visit.lastAt), levelRecord(visit), buffRecord(visit)
    visit.lastAt = now
    if gap == 0 then return level, buffs end
    if gap > BREAK_SECONDS and not fightStartedAt then
        visit.breakSeconds = visit.breakSeconds + gap
        return level, buffs
    end
    visit.seconds = visit.seconds + gap
    level.seconds = level.seconds + gap
    buffs.seconds = buffs.seconds + gap
    grinder.AddCampTime(gap)
    return level, buffs
end

local function closeVisit()
    local visit = grinder.character.liveVisit
    grinder.character.liveVisit, fightStartedAt = nil, nil
    if not visit or visit.kills == 0 then return end
    local visits = grinder.settings.visits
    visits[#visits + 1] = visit
    if #visits > MAX_VISITS then table.remove(visits, 1) end
end
grinder.CloseVisit = closeVisit

local function startVisit(camp, isOption, now)
    local _, classFile = UnitClass("player")
    grinder.character.liveVisit = {
        camp = camp.name, zone = camp.zone, mapID = camp.mapID, x = camp.x, y = camp.y, isOption = isOption or nil,
        route = grinder.route.key, class = classFile,
        addonVersion = C_AddOns.GetAddOnMetadata("FikaGrinder", "Version"), startedAt = now, lastAt = now, startLevel = UnitLevel("player"),
        seconds = 0, breakSeconds = 0, fightSeconds = 0, kills = 0, xp = 0, restedXP = 0, otherXP = 0, coins = 0, deaths = 0, groupSize = 0,
        levels = {}, spots = {}, buffs = {},
    }
    return grinder.character.liveVisit
end

local function onFightStart(now)
    local step = grinder.CurrentStep()
    if not step or step.kind ~= "grind" then return end
    local camp = grinder.CampOf(step)
    if not isNear(camp) then return end
    local visit = grinder.character.liveVisit
    if visit and (visit.camp ~= camp.name or now - visit.lastAt > NEW_VISIT_SECONDS) then
        closeVisit()
        visit = nil
    end
    visit = visit or startVisit(camp, camp ~= step.camp, now)
    addTime(visit, now)
    visit.groupSize = math.max(visit.groupSize, GetNumGroupMembers())
    fightStartedAt = now
end

local function onFightEnd(now)
    local visit = grinder.character.liveVisit
    if visit and fightStartedAt then
        addTime(visit, now)
        visit.fightSeconds = visit.fightSeconds + now - fightStartedAt
        fightEndedAt = now
    end
    fightStartedAt = nil
end

local function onXP(now, gain, isRested)
    local visit = grinder.character.liveVisit
    if not visit or gain <= 0 then return end
    if not fightStartedAt and now - (fightEndedAt or 0) > KILL_XP_SECONDS then
        if isNear(visit) then visit.otherXP = visit.otherXP + gain end
        return
    end
    local level, buffs = addTime(visit, now)
    -- Rested doubles a kill's XP: half of it is the bonus.
    local bonus = isRested and math.floor(gain / 2) or 0
    visit.kills, visit.xp, visit.restedXP = visit.kills + 1, visit.xp + gain - bonus, visit.restedXP + bonus
    level.kills, level.xp = level.kills + 1, level.xp + gain - bonus
    buffs.kills, buffs.xp = buffs.kills + 1, buffs.xp + gain - bonus
    local north, west = offsetFrom(visit)
    if north and north ~= math.huge then
        local spot = math.floor(north / SPOT_YARDS + 0.5) * SPOT_YARDS .. ":" .. math.floor(west / SPOT_YARDS + 0.5) * SPOT_YARDS
        visit.spots[spot] = (visit.spots[spot] or 0) + 1
    end
end

-- The XP since the last look. Less XP than before is a new level. Rested XP left before the gain makes it a rested one.
local lastRested
local function readXP()
    local xp, gain = UnitXP("player"), 0
    if lastXP then gain = xp >= lastXP and xp - lastXP or lastXPMax - lastXP + xp end
    local wasRested = (lastRested or 0) > 0
    lastXP, lastXPMax, lastRested = xp, UnitXPMax("player"), GetXPExhaustion() or 0
    return gain, wasRested
end

local function readMoney()
    local money = GetMoney()
    local gain = money - (lastMoney or money)
    lastMoney = money
    return gain
end

-- Every event of the addon, also in a fight.
function grinder.Measure(event)
    if event == "PLAYER_ENTERING_WORLD" then
        readXP()
        readMoney()
        return
    end
    local now = time()
    local isCounting = grinder.IsMeasuring() and not isPaused
    if event == "PLAYER_XP_UPDATE" then
        local gain, isRested = readXP()
        if isCounting then onXP(now, gain, isRested) end
    elseif event == "PLAYER_MONEY" then
        local gain = readMoney()
        local visit = grinder.character.liveVisit
        -- What a vendor pays is no loot.
        if isCounting and visit and gain > 0 and not (MerchantFrame and MerchantFrame:IsShown()) and isNear(visit) then visit.coins = visit.coins + gain end
    elseif not isCounting then
        fightStartedAt = nil
    elseif event == "PLAYER_REGEN_DISABLED" then
        onFightStart(now)
    elseif event == "PLAYER_REGEN_ENABLED" then
        onFightEnd(now)
    elseif event == "PLAYER_DEAD" and grinder.character.liveVisit and isNear(grinder.character.liveVisit) then
        grinder.character.liveVisit.deaths = grinder.character.liveVisit.deaths + 1
    end
end

-- Paused, nothing counts. The time of the pause is a break. Not saved: after a login it counts again.
function grinder.SetPaused(isOn)
    local visit, now = grinder.character.liveVisit, time()
    if visit and isOn and not isPaused then onFightEnd(now) end
    if visit and isPaused and not isOn then
        visit.breakSeconds = visit.breakSeconds + math.max(0, now - visit.lastAt)
        visit.lastAt = now
        if InCombatLockdown() then fightStartedAt = now end
    end
    isPaused = isOn
    grinder.TickLevel()
end

-- Throws the measure of this stay away. The next fight starts a new one.
function grinder.ResetVisit()
    grinder.character.liveVisit, fightStartedAt, fightEndedAt = nil, nil, nil
    isPaused = false
    grinder.TickLevel()
end

function grinder.MarkCampFull(camp)
    local visit = grinder.character.liveVisit
    if visit and visit.camp == camp.name then visit.isCalledFull = true end
end

function grinder.PerHour(amount, seconds) return seconds > 0 and math.floor(amount * 3600 / seconds + 0.5) or 0 end

-- Each measured camp with its visits added up, by the route's order: { camp, seconds, xp, kills, coins, deaths, visits }. Visits in a group
-- count apart: XP is shared there.
function grinder.MeasuredCamps()
    local byName, camps = {}, {}
    local function add(visit)
        if visit.groupSize > 1 then return end
        local total = byName[visit.camp]
        if not total then
            total = { camp = visit.camp, seconds = 0, xp = 0, kills = 0, coins = 0, deaths = 0, visits = 0 }
            byName[visit.camp] = total
        end
        for _, key in ipairs({ "seconds", "xp", "kills", "coins", "deaths" }) do total[key] = total[key] + visit[key] end
        total.visits = total.visits + 1
    end
    for _, visit in ipairs(grinder.settings.visits) do add(visit) end
    if grinder.character.liveVisit then add(grinder.character.liveVisit) end
    local function take(camp)
        if byName[camp.name] then
            camps[#camps + 1] = byName[camp.name]
            byName[camp.name] = nil
        end
    end
    for campIndex in ipairs(grinder.route.camps) do
        for _, camp in ipairs(grinder.CampsAt(campIndex)) do take(camp) end
    end
    -- Camps that are no longer in the route.
    local others = {}
    for name in pairs(byName) do others[#others + 1] = name end
    table.sort(others)
    for _, name in ipairs(others) do camps[#camps + 1] = byName[name] end
    return camps
end

-- For Fika Planner's export: every visit, the votes, and the time per level of each character by its class and route. No character name.
function Fika.GrindingLog()
    grinder.TickLevel()
    local levelTimes = {}
    for _, character in pairs(grinder.settings.characters) do
        if character.levels and next(character.levels) then levelTimes[#levelTimes + 1] = { class = character.class, route = character.routeKey, levels = character.levels } end
    end
    return { route = grinder.route.title, visits = grinder.settings.visits, votes = grinder.settings.votes, liveVisit = grinder.character.liveVisit, levelTimes = levelTimes }
end
