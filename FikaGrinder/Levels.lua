-- The time each level took, all of it: at the camps, in a city or inn, away (AFK or paused), and the rest, which is travel and
-- quests. Saved per character, only while the camps are measured. An event adds the time since the last one; no timer.
local _, grinder = ...

local lastAt, lastLevel, wasAway, isResting

local function recordOf(level)
    local levels = grinder.character.levels
    if not levels[level] then
        local xpMax = UnitXPMax("player")
        -- startShare: how much of the level was done before the measure began.
        levels[level] = { total = 0, camp = 0, city = 0, away = 0, startShare = xpMax > 0 and math.floor(UnitXP("player") * 100 / xpMax) or 0 }
    end
    return levels[level]
end

-- newLevel comes with the level up event, which can be earlier than UnitLevel.
function grinder.TickLevel(newLevel)
    if not grinder.IsMeasuring() then
        lastAt = nil
        return
    end
    local now = time()
    if lastAt then
        local record, gap = recordOf(lastLevel), math.max(0, now - lastAt)
        record.total = record.total + gap
        if wasAway then
            record.away = record.away + gap
        elseif isResting then
            record.city = record.city + gap
        end
    end
    lastAt, lastLevel = now, tostring(newLevel or UnitLevel("player"))
    local isAFK = UnitIsAFK("player")
    if not Fika.IsSecret(isAFK) then wasAway = isAFK or grinder.IsPaused() end
    isResting = IsResting()
end

-- The time at a camp, from Measure.lua.
function grinder.AddCampTime(seconds)
    if not lastLevel then return end
    local record = recordOf(lastLevel)
    record.camp = record.camp + seconds
end

-- Every measured level, lowest first: { level, seconds (without the time away), camp, city, other, away, startShare }.
function grinder.LevelTimes()
    local rows = {}
    for level, record in pairs(grinder.character.levels) do
        local seconds = record.total - record.away
        rows[#rows + 1] = { level = tonumber(level), seconds = seconds, camp = record.camp, city = record.city, away = record.away,
            other = math.max(0, seconds - record.camp - record.city), startShare = record.startShare }
    end
    table.sort(rows, function(a, b) return a.level < b.level end)
    return rows
end
