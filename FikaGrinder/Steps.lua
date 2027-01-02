-- The route as steps, and which one is the current one. A camp is one step (grind to its last level), with a step before it
-- for each quest tip to accept and one after it to turn in. A step is done by what the character has: its level and quests.
local _, grinder = ...

-- Saved for every character: the switches, the places, visits (Measure.lua) and votes (Votes.lua). characters[guid]: isOn, skippedQuests, the step the
-- player went to, liveVisit, class, levels (Levels.lua), buffSkippedUntil, picks (Options.lua), routeKey,
-- classQuests and chosenChain (ClassQuests.lua).
function grinder.LoadSettings()
    FikaGrinderDB = FikaGrinderDB or {}
    local settings = FikaGrinderDB
    for _, key in ipairs({ "isArrowOn", "areTipsOn", "isMeasuring", "isBuffOn", "areOptionalOn", "areMapPinsOn" }) do
        if settings[key] == nil then settings[key] = true end
    end
    settings.characters, settings.visits, settings.votes = settings.characters or {}, settings.visits or {}, settings.votes or {}
    local guid = UnitGUID("player")
    settings.characters[guid] = settings.characters[guid] or {}
    grinder.settings, grinder.character = settings, settings.characters[guid]
    grinder.character.skippedQuests = grinder.character.skippedQuests or {}
    grinder.character.picks = grinder.character.picks or {}
    grinder.character.levels = grinder.character.levels or {}
    grinder.character.classQuests = grinder.character.classQuests or {}
    grinder.character.class = select(2, UnitClass("player"))
    grinder.SelectRoute()
end

-- grinder.route: the one saved for the character. The first time it is the one for its race, else the first.
function grinder.SelectRoute()
    local character, race = grinder.character, select(2, UnitRace("player"))
    local routesByKey = {}
    for _, route in ipairs(grinder.routes) do
        routesByKey[route.key] = route
        if route.race and route.race == race then character.routeKey = character.routeKey or route.key end
    end
    grinder.route = routesByKey[character.routeKey] or grinder.routes[1]
    character.routeKey = grinder.route.key
end

-- The step the player went to belongs to the old route.
function grinder.PickRoute(routeKey)
    grinder.character.routeKey, grinder.character.chosenStep, grinder.character.isChosenDone = routeKey, nil, nil
    grinder.SelectRoute()
    grinder.BuildSteps()
end

-- Every step in order. key names it in the saved data.
function grinder.BuildSteps()
    local steps, goals = {}, {}
    local function add(step)
        step.index = #steps + 1
        steps[step.index] = step
    end
    for campIndex, camp in ipairs(grinder.route.camps) do
        local hasTips = grinder.settings.areTipsOn
        for _, quest in ipairs(hasTips and camp.quests or {}) do
            if quest.isAcceptedHere then goals[quest.questID] = camp end
            if quest.isAcceptedHere then add({ kind = "accept", key = "accept:" .. quest.questID, quest = quest, camp = camp, campIndex = campIndex }) end
        end
        add({ kind = "grind", key = "grind:" .. camp.name, camp = camp, campIndex = campIndex })
        for _, quest in ipairs(hasTips and camp.quests or {}) do
            if quest.isTurnedInHere then add({ kind = "turnIn", key = "turnIn:" .. quest.questID, quest = quest, goal = goals[quest.questID], camp = camp, campIndex = campIndex }) end
        end
    end
    grinder.steps = steps
    grinder.ForgetClassQuest()
end

function grinder.IsStepDone(step)
    if step.kind == "buff" or step.kind == "classQuest" then return false end
    if step.kind == "grind" then return UnitLevel("player") >= step.camp.maxLevel end
    local questID = step.quest.questID
    if grinder.character.skippedQuests[questID] or C_QuestLog.IsQuestFlaggedCompleted(questID) then return true end
    local isInLog = C_QuestLog.IsOnQuest(questID)
    if step.kind == "turnIn" then return not isInLog end
    -- Past the camp, or at another camp than the quest's, it is a detour.
    return isInLog or grinder.CampAt(step.campIndex) ~= step.camp or UnitLevel("player") >= step.quest.lastLevel
end

-- The current step, nil at the end of the route: the first one not done, from the step the player went to. A done step the
-- player went back to stays until they go on.
function grinder.CurrentStep()
    local character = grinder.character
    local first = 1
    for _, step in ipairs(grinder.steps) do
        if step.key == character.chosenStep then
            if character.isChosenDone then return step end
            first = step.index
            break
        end
    end
    for index = first, #grinder.steps do
        if not grinder.IsStepDone(grinder.steps[index]) then return grinder.steps[index] end
    end
end

function grinder.GoToStep(step)
    grinder.character.chosenStep = step.key
    grinder.character.isChosenDone = grinder.IsStepDone(step)
end

-- To the step beside the current one; direction is 1 or -1. At the end of the route, back goes to its last step.
-- Quest tips that are done or skipped are passed over: nothing is left to do there.
function grinder.MoveStep(direction)
    local step = grinder.CurrentStep()
    local index = (step and step.index or #grinder.steps + 1) + direction
    while grinder.steps[index] and grinder.steps[index].kind ~= "grind" and grinder.IsStepDone(grinder.steps[index]) do index = index + direction end
    if grinder.steps[index] then grinder.GoToStep(grinder.steps[index]) end
end

function grinder.GoToCamp(campIndex)
    local grindStep
    for _, step in ipairs(grinder.steps) do
        if step.campIndex == campIndex then
            if step.kind ~= "turnIn" and not grinder.IsStepDone(step) then return grinder.GoToStep(step) end
            if step.kind == "grind" then grindStep = step end
        end
    end
    grinder.GoToStep(grindStep)
end

function grinder.SkipQuest(questID) grinder.character.skippedQuests[questID] = true end

-- The camp to stand in, and whether the player picked it.
function grinder.CampOf(step) return grinder.CampAt(step.campIndex) end

-- A quest to turn in with something left to do: the step goes to the camp of its mobs first.
function grinder.IsUnfinished(step) return step.kind == "turnIn" and C_QuestLog.IsOnQuest(step.quest.questID) and not grinder.IsQuestReady(step.quest.questID) end

-- Where a step sends the player: { name, mapID, x, y, radius }. nil for the Onyxia buff in a capital city.
function grinder.PlaceOf(step)
    if step.kind == "buff" then return grinder.BuffPlace() end
    if step.kind == "classQuest" then return step.place end
    if step.kind == "grind" then return (grinder.CampOf(step)) end
    return grinder.IsUnfinished(step) and step.goal or step.quest.giver
end

-- north and west in yards, and the continent, of a place on a map. The same place is asked again and again: kept.
local worldPlaces = {}
function grinder.WorldPlace(place)
    local key = place.mapID .. ":" .. place.x .. ":" .. place.y
    if not worldPlaces[key] then
        local continentID, position = C_Map.GetWorldPosFromMapPos(place.mapID, CreateVector2D(place.x / 100, place.y / 100))
        if not position then return nil end
        worldPlaces[key] = { north = position.x, west = position.y, continentID = continentID }
    end
    return worldPlaces[key]
end

-- "5/8  2/5": each objective of a quest in the log, nil without one.
function grinder.QuestProgress(questID)
    if not C_QuestLog.IsOnQuest(questID) then return nil end
    local counts = {}
    for _, objective in ipairs(C_QuestLog.GetQuestObjectives(questID) or {}) do
        if (objective.numRequired or 0) > 0 then
            counts[#counts + 1] = (objective.numFulfilled or 0) .. "/" .. objective.numRequired
        end
    end
    return counts[1] and table.concat(counts, "  ") or nil
end
