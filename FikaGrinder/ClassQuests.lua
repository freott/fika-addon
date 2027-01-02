-- The quests of the player's class as steps before the route's own: required ones teach a spell, optional ones give gear. A chain
-- is one step that follows its current part; the quests that open a chain are its first parts.
local _, grinder = ...

-- The chains of the player's race and class: another race starts some of them elsewhere.
local noChains = {}
function grinder.ClassChains()
    local ofRace = grinder.classQuests[select(2, UnitRace("player"))]
    return ofRace and ofRace[select(2, UnitClass("player"))] or noChains
end

-- Whether all objectives are done. Without any it is a quest to only talk or walk: done once taken.
function grinder.IsQuestReady(questID)
    if C_QuestLog.IsComplete and C_QuestLog.IsComplete(questID) then return true end
    for _, objective in ipairs(C_QuestLog.GetQuestObjectives(questID) or {}) do
        if not objective.finished and (objective.numFulfilled or 0) < (objective.numRequired or 1) then return false end
    end
    return true
end

-- The part to do now and its index, nil when the chain is done. It looks from the end: who is past a part never goes back to it.
function grinder.ChainPart(chain)
    for index = #chain.parts, 1, -1 do
        local questID = chain.parts[index].questID
        if C_QuestLog.IsOnQuest(questID) then return chain.parts[index], index end
        if C_QuestLog.IsQuestFlaggedCompleted(questID) then return chain.parts[index + 1], index + 1 end
    end
    return chain.parts[1], 1
end

local function isOpen(chain)
    if not chain.needs then return true end
    for _, other in ipairs(grinder.ClassChains()) do
        if other.name == chain.needs then return grinder.ChainPart(other) == nil end
    end
end

-- put[name]: "skipped", or the level at which the player said Later.
local function isPutAway(chain, level)
    local put = grinder.character.classQuests[chain.name]
    return put == "skipped" or put ~= nil and level <= put
end

local function stepOf(chain, part, partIndex)
    local phase = "accept"
    if C_QuestLog.IsOnQuest(part.questID) then phase = grinder.IsQuestReady(part.questID) and "turnIn" or "finish" end
    local place = phase == "accept" and part.from or phase == "finish" and part.goal or part.to
    return { kind = "classQuest", key = "class:" .. chain.name, chain = chain, part = part, partIndex = partIndex, phase = phase, place = place }
end

-- The step of a chain that can be done now, nil when it waits, is put away or is done.
local function openStep(chain, level)
    if not (chain.isRequired or grinder.settings.areOptionalOn and level <= chain.lastLevel) or isPutAway(chain, level) or not isOpen(chain) then return nil end
    local part, partIndex = grinder.ChainPart(chain)
    return part and level >= part.level and stepOf(chain, part, partIndex) or nil
end

-- The one the player clicked comes first, then the data's order: required before optional.
local function findStep()
    local level, found = UnitLevel("player"), nil
    for _, chain in ipairs(grinder.ClassChains()) do
        if not found or grinder.character.chosenChain == chain.name then found = openStep(chain, level) or found end
    end
    return found
end

-- The steps of every chain that can be done now, for the map.
function grinder.OpenClassQuests()
    local level, steps = UnitLevel("player"), {}
    for _, chain in ipairs(grinder.ClassChains()) do steps[#steps + 1] = openStep(chain, level) end
    return steps
end

-- The step found last, false for none, nil to look again: only quests, the level and the player's own clicks change it, so a
-- kill does not ask the game for every quest.
local lastFound
function grinder.ForgetClassQuest() lastFound = nil end

-- The class quest to do now, before the route's step. nil without one.
function grinder.ClassQuestStep(routeStep)
    if lastFound == nil then lastFound = findStep() or false end
    if not lastFound then return nil end
    lastFound.index, lastFound.routeStep = routeStep and routeStep.index or #grinder.steps, routeStep
    return lastFound
end

-- Hides a chain until the next level.
function grinder.PutChainOff(chain)
    grinder.character.classQuests[chain.name] = UnitLevel("player")
    lastFound = nil
end

function grinder.SkipChain(chain)
    grinder.character.classQuests[chain.name] = "skipped"
    lastFound = nil
end

-- Shows a chain again and before the others.
function grinder.ChooseChain(chain)
    grinder.character.classQuests[chain.name] = nil
    grinder.character.chosenChain = chain.name
    lastFound = nil
end

-- What a chain gives, which part it is at and what it is for, when the quest's own name does not say it.
function grinder.ChainText(step)
    local chain, text = step.chain, step.chain.gives
    if #chain.parts > 1 then text = text .. " · part " .. step.partIndex .. " of " .. #chain.parts end
    if step.part.name ~= chain.name then text = text .. "\nNeeded for " .. chain.name end
    return text
end

-- Where the chain stands, for its row on the Route page.
function grinder.ChainState(chain)
    local part = grinder.ChainPart(chain)
    if not part then return "Done" end
    local level = UnitLevel("player")
    if not isOpen(chain) then return "After " .. chain.needs end
    if grinder.character.classQuests[chain.name] == "skipped" then return "Skipped" end
    if level < part.level then return "Next part at level " .. part.level end
    if chain.lastLevel and level > chain.lastLevel then return "Past its level" end
    return isPutAway(chain, level) and "Later" or "Now: " .. part.name
end
