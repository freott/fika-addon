-- The Onyxia buff (Rallying Cry of the Dragonslayer, 2 hours): a step to a capital city when it is missing or almost gone, and
-- the time left. Warchief's Blessing (1 hour) only shows. Buffs are read out of combat; in a fight the last look counts.
local _, grinder = ...
local ONYXIA, WARCHIEF = 22888, 16609
local buffIDs = { ONYXIA, WARCHIEF }
-- With less than this left the way to the city starts.
local RENEW_SECONDS = 600
local SKIP_SECONDS = 7200
-- Orgrimmar, Thunder Bluff and Undercity: a head turned in gives its buff in every capital city.
local capitalMapIDs = { [1454] = true, [1456] = true, [1458] = true }
-- The flight masters, inside each city. Kalimdor is continent 1.
local undercity = { name = "Undercity", mapID = 1458, x = 63.5, y = 48.5, radius = 15 }
local kalimdorCities = {
    ["Orgrimmar"] = { name = "Orgrimmar", mapID = 1454, x = 45.4, y = 63.9, radius = 15 },
    ["Thunder Bluff"] = { name = "Thunder Bluff", mapID = 1456, x = 47.0, y = 49.8, radius = 15 },
}

local expiresAt = {}
local isInCapital = false

-- Once for every redraw: the buffs, and whether the player is in a capital city.
function grinder.ReadBuffs()
    local mapID = C_Map.GetBestMapForUnit("player")
    isInCapital = not Fika.IsSecret(mapID) and capitalMapIDs[mapID] == true
    if InCombatLockdown() or UnitIsDeadOrGhost("player") then return end
    for index = 1, #buffIDs do
        local spellID = buffIDs[index]
        local aura = C_UnitAuras.GetPlayerAuraBySpellID(spellID)
        local expires = aura and aura.expirationTime
        if not Fika.IsSecret(expires) then expiresAt[spellID] = expires end
    end
end

local function secondsLeft(spellID) return math.max(0, (expiresAt[spellID] or 0) - GetTime()) end

-- Names the buffs of this moment in a visit.
function grinder.BuffKey()
    local hasOnyxia, hasWarchief = secondsLeft(ONYXIA) > 0, secondsLeft(WARCHIEF) > 0
    return hasOnyxia and (hasWarchief and "both" or "onyxia") or hasWarchief and "warchief" or "none"
end

-- At the last redraw: a new zone redraws.
function grinder.IsInCapital() return isInCapital end

-- The step the player sees: the one of the route, before it a class quest, and before that the way to the Onyxia buff. Past the
-- end of the route there is no buff step.
function grinder.ShownStep()
    local character, routeStep = grinder.character, grinder.CurrentStep()
    local step = grinder.ClassQuestStep(routeStep) or routeStep
    if not routeStep or not grinder.settings.isBuffOn or secondsLeft(ONYXIA) >= RENEW_SECONDS then return step end
    if (character.buffSkippedUntil or 0) > time() then return step end
    return { kind = "buff", key = "buff", index = step.index, routeStep = step }
end

function grinder.SkipBuff() grinder.character.buffSkippedUntil = time() + SKIP_SECONDS end

-- The capital city on the player's continent; the route says which one in Kalimdor. In a dungeon the route's first camp decides.
function grinder.BuffCity()
    local _, _, _, continentID = UnitPosition("player")
    local isInKalimdor = grinder.route.camps[1].isInKalimdor
    if not Fika.IsSecret(continentID) and (continentID == 0 or continentID == 1) then isInKalimdor = continentID == 1 end
    return isInKalimdor and kalimdorCities[grinder.route.kalimdorCity] or undercity
end

-- nil in a capital city: the player is there.
function grinder.BuffPlace() return not grinder.IsInCapital() and grinder.BuffCity() or nil end

-- "Onyxia 1 h 12 min · Warchief 14 min".
function grinder.BuffText()
    local onyxia, warchief = secondsLeft(ONYXIA), secondsLeft(WARCHIEF)
    local text = onyxia > 0 and "Onyxia " .. grinder.TimeText(onyxia) or "No Onyxia buff"
    if warchief > 0 then return text .. " · Warchief " .. grinder.TimeText(warchief) end
    return grinder.IsInCapital() and text .. " · no Warchief yet" or text
end

-- Buffs are heard only in a capital city, where they are given.
function grinder.ListenForBuffs()
    if grinder.IsOn() and grinder.settings.isBuffOn and grinder.IsInCapital() then
        grinder.events:RegisterUnitEvent("UNIT_AURA", "player")
    else
        grinder.events:UnregisterEvent("UNIT_AURA")
    end
end

-- What the Onyxia buff gives: XP per hour with it against without it, at the same camps, so a better camp or a higher level
-- does not count as the buff. Only camps with minSeconds of both, alone. nil without one, else the percent and the camps.
function grinder.OnyxiaGain(minSeconds)
    local camps = {}
    local function add(visit)
        if visit.groupSize > 1 then return end
        local camp = camps[visit.camp] or { with = { seconds = 0, xp = 0 }, without = { seconds = 0, xp = 0 } }
        camps[visit.camp] = camp
        for key, part in pairs(visit.buffs or {}) do
            local total = (key == "onyxia" or key == "both") and camp.with or camp.without
            total.seconds, total.xp = total.seconds + part.seconds, total.xp + part.xp
        end
    end
    for _, visit in ipairs(grinder.settings.visits) do add(visit) end
    if grinder.LiveVisit() then add(grinder.LiveVisit()) end
    local xp, expected, count = 0, 0, 0
    for _, camp in pairs(camps) do
        if camp.with.seconds >= minSeconds and camp.without.seconds >= minSeconds and camp.without.xp > 0 then
            count, xp = count + 1, xp + camp.with.xp
            expected = expected + camp.without.xp / camp.without.seconds * camp.with.seconds
        end
    end
    if count == 0 then return nil end
    return math.floor((xp / expected - 1) * 100 + 0.5), count
end
