-- The route as steps, and which one is the current one. A camp is one step (grind to its last level), with a step before it
-- for each quest tip to accept and one after it to turn in. A step is done by what the character has: its level and quests.
local _, grinder = ...

-- Saved for every character: the switches, the places and visits (Measure.lua). characters[guid]: isOn, skippedQuests, the step the
-- player went to, liveVisit, class, levels (Levels.lua) and buffSkippedUntil.
function grinder.LoadSettings()
    FikaGrinderDB = FikaGrinderDB or {}
    local settings = FikaGrinderDB
    for _, key in ipairs({ "isArrowOn", "areTipsOn", "isMeasuring", "isBuffOn" }) do
        if settings[key] == nil then settings[key] = true end
    end
    settings.characters, settings.visits = settings.characters or {}, settings.visits or {}
    local guid = UnitGUID("player")
    settings.characters[guid] = settings.characters[guid] or {}
    grinder.settings, grinder.character = settings, settings.characters[guid]
    grinder.character.skippedQuests = grinder.character.skippedQuests or {}
    grinder.character.levels = grinder.character.levels or {}
    grinder.character.class = select(2, UnitClass("player"))
end

-- Every step in order. key names it in the saved data.
function grinder.BuildSteps()
    local steps = {}
    local function add(step)
        step.index = #steps + 1
        steps[step.index] = step
    end
    for campIndex, camp in ipairs(grinder.route.camps) do
        local hasTips = grinder.settings.areTipsOn
        for _, quest in ipairs(hasTips and camp.quests or {}) do
            if quest.isAcceptedHere then add({ kind = "accept", key = "accept:" .. quest.questID, quest = quest, camp = camp, campIndex = campIndex }) end
        end
        add({ kind = "grind", key = "grind:" .. camp.name, camp = camp, campIndex = campIndex })
        for _, quest in ipairs(hasTips and camp.quests or {}) do
            if quest.isTurnedInHere then add({ kind = "turnIn", key = "turnIn:" .. quest.questID, quest = quest, camp = camp, campIndex = campIndex }) end
        end
    end
    grinder.steps = steps
end

function grinder.IsStepDone(step)
    if step.kind == "buff" then return false end
    if step.kind == "grind" then return UnitLevel("player") >= step.camp.maxLevel end
    local questID = step.quest.questID
    if grinder.character.skippedQuests[questID] or C_QuestLog.IsQuestFlaggedCompleted(questID) then return true end
    local isInLog = C_QuestLog.IsOnQuest(questID)
    if step.kind == "turnIn" then return not isInLog end
    -- Past the camp the quest is a detour.
    return isInLog or UnitLevel("player") >= step.quest.lastLevel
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

-- The camps the player called full. Not saved: a full camp is empty again at the next login.
local fullCamps = {}
function grinder.SetCampFull(camp, isFull) fullCamps[camp.name] = isFull or nil end

-- The camp to stand in: the step's own, or its backup while that one is full. The second value is true for the backup.
function grinder.CampOf(step)
    if step.camp.backup and fullCamps[step.camp.name] then return step.camp.backup, true end
    return step.camp, false
end

-- Where a step sends the player: { name, mapID, x, y, radius }. nil for the Onyxia buff in a capital city.
function grinder.PlaceOf(step)
    if step.kind == "buff" then return grinder.BuffPlace() end
    if step.kind == "grind" then return (grinder.CampOf(step)) end
    return step.quest.giver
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
