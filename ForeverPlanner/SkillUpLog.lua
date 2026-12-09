-- No source says how the Legacy perk Working Overtime changes the skill-up chance. While it is learned, each
-- craft counts in ForeverPlannerDB.skillUps by perk rank, recipe and skill, and goes out with /fe.
local _, Planner = ...

-- Enum.TradeskillRelativeDifficulty: the recipe's color in the profession window.
local colorNames = { [0] = "orange", [1] = "yellow", [2] = "green", [3] = "gray" }

local overtimeRank = 0
-- The skill after the last skill-up line, per skill line. The next craft can start before a skill-up shows, so the
-- skill is never read at a cast.
local skillBySkillLine = {}
-- The last finished craft: the skill-up lines until the next one belong to it.
local lastCraft

local function professionSkill(skillLine)
	for _, profession in ipairs(Planner.ReadProfessions()) do
		if profession.skillLine == skillLine then return profession.rank, profession.max end
	end
end

local function saveLastCraft()
	local craft = lastCraft
	lastCraft = nil
	-- At the skill cap a craft cannot give a point.
	if not craft or craft.skill >= craft.maxSkill then return end
	local key = craft.rank .. ":" .. craft.spellId .. ":" .. craft.skill
	local entry = ForeverPlannerDB.skillUps[key]
	if not entry then
		entry = { overtimeRank = craft.rank, spellId = craft.spellId, skill = craft.skill, color = craft.color, crafts = 0, points = 0 }
		ForeverPlannerDB.skillUps[key] = entry
	end
	entry.crafts, entry.points = entry.crafts + 1, entry.points + craft.points
	Planner.skillUpLogVersion = Planner.skillUpLogVersion + 1
end

local function onCraftEvent(_, event, unit, _, spellID)
	if InCombatLockdown() then return end
	if event == "CHAT_MSG_SKILL" then
		if not lastCraft then return end
		local skill = professionSkill(lastCraft.skillLine)
		lastCraft.points = lastCraft.points + skill - skillBySkillLine[lastCraft.skillLine]
		skillBySkillLine[lastCraft.skillLine] = skill
		return
	end
	-- Held events come back after combat without their arguments.
	if unit ~= "player" then return end
	local recipeInfo = C_TradeSkillUI.GetRecipeInfo(spellID)
	local skillLine = recipeInfo and Planner.OpenProfessionSkillLine()
	if not skillLine then return end
	local skill, maxSkill = professionSkill(skillLine)
	if not skill then return end
	saveLastCraft()
	skillBySkillLine[skillLine] = skillBySkillLine[skillLine] or skill
	lastCraft = {
		spellId = spellID, skillLine = skillLine, skill = skillBySkillLine[skillLine], maxSkill = maxSkill,
		color = colorNames[recipeInfo.relativeDifficulty], rank = overtimeRank, points = 0,
	}
end

local craftFrame = CreateFrame("Frame")
craftFrame:SetScript("OnEvent", Planner.MeasuredEvents(onCraftEvent))

-- Crafts count only while the profession window shows and Working Overtime is learned.
function Planner.WatchCrafts(isWindowShown)
	overtimeRank = isWindowShown and Planner.WorkingOvertimeRank() or 0
	if overtimeRank > 0 then
		craftFrame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
		craftFrame:RegisterEvent("CHAT_MSG_SKILL")
	else
		craftFrame:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
		craftFrame:UnregisterEvent("CHAT_MSG_SKILL")
		saveLastCraft()
		skillBySkillLine = {}
	end
end
