-- Talent plans per class from Data/Talents.lua, plus each character's edited copy. A plan has builds; each starts at
-- a talent point (fromPoint), so a later build is a respec. Points, not levels, so Legacy Talented changes nothing.

local _, Planner = ...

----------------------------------------------------------------------------------------------------
-- The class tree
----------------------------------------------------------------------------------------------------
local talentIndexes = {}

-- Every talent of a class by spell id, with its tree index: { [spellID] = talent }. nil without a tree.
function Planner.TalentIndex(classFile)
	local trees = Planner.talentTrees and Planner.talentTrees[classFile]
	if not trees then return nil end
	if not talentIndexes[classFile] then
		local index = {}
		for treeIndex, tree in ipairs(trees) do
			for _, talent in ipairs(tree.talents) do
				talent.tree = treeIndex
				index[talent.spellID] = talent
			end
		end
		talentIndexes[classFile] = index
	end
	return talentIndexes[classFile]
end

----------------------------------------------------------------------------------------------------
-- The plan: recommended or edited
----------------------------------------------------------------------------------------------------
local function copyBuilds(builds)
	local copies = {}
	for index, build in ipairs(builds) do
		local points = {}
		for pointIndex, spellID in ipairs(build.points) do points[pointIndex] = spellID end
		copies[index] = { name = build.name, fromPoint = build.fromPoint, points = points }
	end
	return copies
end

-- The chosen plan and edits, per character and class: plans[guid].talentPlans[classFile] =
-- { chosenKey, edits = { [plan key] = { builds } } }.
local function savedClass(classFile)
	local planSettings = Planner.PlanSettings()
	planSettings.talentPlans = planSettings.talentPlans or {}
	planSettings.talentPlans[classFile] = planSettings.talentPlans[classFile] or { edits = {} }
	return planSettings.talentPlans[classFile]
end

-- The recommended plans of a class, the default first: { key, name, source, page, builds }. nil without a plan.
function Planner.TalentPlanChoices(classFile)
	return Planner.talentPlans and Planner.talentPlans[classFile]
end

local function chosenRecommended(classFile)
	local choices = Planner.TalentPlanChoices(classFile)
	if not choices then return nil end
	local chosenKey = savedClass(classFile).chosenKey
	for _, choice in ipairs(choices) do
		if choice.key == chosenKey then return choice end
	end
	return choices[1]
end

-- The plan to follow: the picked recommended plan with its edits: { key, name, builds, source, page, isEdited },
-- or nil when the class has none.
function Planner.TalentPlan(classFile)
	local recommended = chosenRecommended(classFile)
	if not recommended then return nil end
	local edited = savedClass(classFile).edits[recommended.key]
	return { key = recommended.key, name = recommended.name, builds = edited and edited.builds or recommended.builds,
		source = recommended.source, page = recommended.page, isEdited = edited ~= nil }
end

-- Picks a recommended plan; the edits of each plan stay with it. Before the first point the plan picks the gear plan
-- (Planner.TalentPlanSpecName), so the gear caches and sell marks start over.
function Planner.ChooseTalentPlan(classFile, key)
	savedClass(classFile).chosenKey = key
	Planner.planVersion = Planner.planVersion + 1
end

-- The builds to change: the saved copy, made from the picked plan on the first edit.
local function editableBuilds(classFile)
	local recommended = chosenRecommended(classFile)
	local edits = savedClass(classFile).edits
	if not edits[recommended.key] then edits[recommended.key] = { builds = copyBuilds(recommended.builds) } end
	return edits[recommended.key].builds
end

function Planner.ResetTalentPlan(classFile)
	savedClass(classFile).edits[chosenRecommended(classFile).key] = nil
end

-- The tree with the most points in the first build of the picked plan, like a spec name. Planner.ResolvePlan uses
-- it before any point is spent, so the Gear tab plans for the picked talents. nil without a plan.
local treePointCounts = {}
function Planner.TalentPlanSpecName(classFile)
	local recommended = chosenRecommended(classFile)
	local index = recommended and Planner.TalentIndex(classFile)
	if not index then return nil end
	local edited = savedClass(classFile).edits[recommended.key]
	local build = (edited and edited.builds or recommended.builds)[1]
	if not build then return nil end
	for treeIndex in pairs(treePointCounts) do treePointCounts[treeIndex] = 0 end
	local bestTree, bestPoints = nil, 0
	for _, spellID in ipairs(build.points) do
		local talent = index[spellID]
		if talent then
			local points = (treePointCounts[talent.tree] or 0) + 1
			treePointCounts[talent.tree] = points
			if points > bestPoints then bestTree, bestPoints = talent.tree, points end
		end
	end
	return bestTree and Planner.talentTrees[classFile][bestTree].name
end

-- The build to follow with this many points: the one with the highest start at or below them.
function Planner.ActiveTalentBuild(builds, availablePoints)
	local activeIndex = 1
	for index, build in ipairs(builds) do
		if build.fromPoint <= math.max(1, availablePoints or 0) then activeIndex = index end
	end
	return activeIndex
end

----------------------------------------------------------------------------------------------------
-- Rows: one per point, with its rank and what blocks it
----------------------------------------------------------------------------------------------------
-- One row per point of a build: { index, spellID, talent, rank, problem }. problem: why the point cannot be taken
-- there ("Needs 10 points in Shadow", "Needs Mind Flay first", "Already at 5/5"), or nil.
function Planner.TalentPointRows(classFile, build)
	local index = Planner.TalentIndex(classFile) or {}
	local trees = Planner.talentTrees[classFile]
	local ranks, treePoints, rows = {}, {}, {}
	for pointIndex, spellID in ipairs(build.points) do
		local talent = index[spellID]
		local row = { index = pointIndex, spellID = spellID, talent = talent }
		if talent then
			local rank = (ranks[spellID] or 0) + 1
			local required = talent.requires and index[talent.requires]
			if rank > talent.maxRank then
				row.problem = string.format("Already at %d/%d", talent.maxRank, talent.maxRank)
			elseif (treePoints[talent.tree] or 0) < 5 * talent.row then
				row.problem = string.format("Needs %d points in %s", 5 * talent.row, trees[talent.tree].name)
			elseif required and (ranks[required.spellID] or 0) < required.maxRank then
				row.problem = "Needs " .. required.name .. " first"
			end
			if not row.problem or rank <= talent.maxRank then
				ranks[spellID] = math.min(rank, talent.maxRank)
				treePoints[talent.tree] = (treePoints[talent.tree] or 0) + 1
			end
			row.rank = math.min(rank, talent.maxRank)
		else
			row.problem = "Not a talent of this class"
			row.rank = 0
		end
		rows[#rows + 1] = row
	end
	return rows
end

----------------------------------------------------------------------------------------------------
-- The character's talents
----------------------------------------------------------------------------------------------------
-- The active spec group: { configID, ranks = { [spellID] = rank }, nodeBySpell, spent, unspent (nil when the client
-- does not say), available }, or nil without the API. Matched to the tree by spell id, else by definition id.
function Planner.ReadTalentState(classFile)
	if not (C_Traits and C_SpecializationInfo and C_SpecializationInfo.GetCombatConfigIDForSpecGroup) then return nil end
	local index = Planner.TalentIndex(classFile) or {}
	local spellByDefinition = {}
	for spellID, talent in pairs(index) do
		if talent.definitionID then spellByDefinition[talent.definitionID] = spellID end
	end
	local configID = C_SpecializationInfo.GetCombatConfigIDForSpecGroup(C_SpecializationInfo.GetActiveSpecGroup() or 1)
	local configInfo = configID and C_Traits.GetConfigInfo(configID)
	local treeID = configInfo and configInfo.treeIDs and configInfo.treeIDs[1]
	if not treeID then return nil end
	local state = { configID = configID, treeID = treeID, ranks = {}, nodeBySpell = {}, spent = 0 }
	for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
		local node = C_Traits.GetNodeInfo(configID, nodeID)
		local entryID = node and (node.activeEntry and node.activeEntry.entryID or (node.entryIDs or {})[1])
		local entry = entryID and C_Traits.GetEntryInfo(configID, entryID)
		local definition = entry and C_Traits.GetDefinitionInfo(entry.definitionID)
		local spellID = definition and (index[definition.spellID] and definition.spellID or spellByDefinition[entry.definitionID])
		if spellID then
			state.nodeBySpell[spellID] = nodeID
			local rank = node.activeRank or node.currentRank or 0
			if rank > 0 then
				state.ranks[spellID] = rank
				state.spent = state.spent + rank
			end
		end
	end
	if C_Traits.GetTreeCurrencyInfo then
		local currencies = C_Traits.GetTreeCurrencyInfo(configID, treeID, false)
		if currencies and currencies[1] then state.unspent = currencies[1].quantity end
	end
	state.available = state.spent + (state.unspent or 0)
	return state
end

-- { buildIndex, build, rows, next, skipped (rows up to the points spent that the character lacks), offPlan (talents
-- with more ranks than the build takes: a respec), needsRespec, isDone }. live: ReadTalentState, or nil.
function Planner.TalentStatus(classFile, plan, live, shownBuildIndex)
	local activeIndex = Planner.ActiveTalentBuild(plan.builds, live and live.available or 0)
	local buildIndex = shownBuildIndex or activeIndex
	local build = plan.builds[buildIndex]
	local rows = Planner.TalentPointRows(classFile, build)
	local status = { buildIndex = buildIndex, activeIndex = activeIndex, build = build, rows = rows, skipped = {}, offPlan = {} }
	if not live then return status end
	local index = Planner.TalentIndex(classFile)
	local planned = {}
	for _, row in ipairs(rows) do
		row.isDone = row.talent ~= nil and (live.ranks[row.spellID] or 0) >= row.rank
		if row.talent then planned[row.spellID] = math.max(planned[row.spellID] or 0, row.rank) end
		if not row.isDone and not status.next then status.next = row end
		if not row.isDone and row.index <= live.spent then status.skipped[#status.skipped + 1] = row end
	end
	for spellID, rank in pairs(live.ranks) do
		if rank > (planned[spellID] or 0) then
			status.offPlan[#status.offPlan + 1] = { talent = index[spellID], rank = rank, planned = planned[spellID] or 0 }
		end
	end
	table.sort(status.offPlan, function(left, right)
		if left.talent.tree ~= right.talent.tree then return left.talent.tree < right.talent.tree end
		if left.talent.row ~= right.talent.row then return left.talent.row < right.talent.row end
		return left.talent.column < right.talent.column
	end)
	status.needsRespec = buildIndex == activeIndex and #status.offPlan > 0
	status.isDone = status.next == nil
	return status
end

-- The level a point comes at, from the points the character has now at its level (nil for a point it has).
function Planner.TalentPointLevel(pointIndex, live, level)
	if not live or pointIndex <= live.available then return nil end
	return level + pointIndex - live.available
end

----------------------------------------------------------------------------------------------------
-- Edits
----------------------------------------------------------------------------------------------------
-- Moves a point one place up (delta -1) or down (+1) in its build. Returns true when it moved.
function Planner.MoveTalentPoint(classFile, buildIndex, pointIndex, delta)
	local points = editableBuilds(classFile)[buildIndex].points
	local otherIndex = pointIndex + delta
	if otherIndex < 1 or otherIndex > #points then return false end
	points[pointIndex], points[otherIndex] = points[otherIndex], points[pointIndex]
	return true
end

function Planner.RemoveTalentPoint(classFile, buildIndex, pointIndex)
	table.remove(editableBuilds(classFile)[buildIndex].points, pointIndex)
end

-- Adds one point of a talent after afterIndex (at the end when nil). Returns false and why when it cannot: the build
-- has 51 points, or the talent all its ranks.
function Planner.AddTalentPoint(classFile, buildIndex, spellID, afterIndex)
	local talent = Planner.TalentIndex(classFile)[spellID]
	local build = Planner.TalentPlan(classFile).builds[buildIndex]
	if #build.points >= 51 then return false, "The build has all 51 points" end
	local rank = 0
	for _, pointSpellID in ipairs(build.points) do
		if pointSpellID == spellID then rank = rank + 1 end
	end
	if rank >= talent.maxRank then return false, string.format("%s is at %d/%d in the build", talent.name, rank, talent.maxRank) end
	local points = editableBuilds(classFile)[buildIndex].points
	table.insert(points, afterIndex and (afterIndex + 1) or (#points + 1), spellID)
	return true
end

-- Makes a build start with the talents the character has: the build's points it has stay in their order, the
-- character's other points follow (by tree and row), then the rest of the build. At most 51 points.
function Planner.UseMyTalents(classFile, buildIndex, live)
	local index = Planner.TalentIndex(classFile)
	local build = editableBuilds(classFile)[buildIndex]
	local used, head, tail = {}, {}, {}
	for _, spellID in ipairs(build.points) do
		if (used[spellID] or 0) < (live.ranks[spellID] or 0) then
			used[spellID] = (used[spellID] or 0) + 1
			head[#head + 1] = spellID
		else
			tail[#tail + 1] = spellID
		end
	end
	local extras = {}
	for spellID, rank in pairs(live.ranks) do
		if index[spellID] and rank > (used[spellID] or 0) then extras[#extras + 1] = spellID end
	end
	table.sort(extras, function(left, right)
		local leftTalent, rightTalent = index[left], index[right]
		if leftTalent.tree ~= rightTalent.tree then return leftTalent.tree < rightTalent.tree end
		if leftTalent.row ~= rightTalent.row then return leftTalent.row < rightTalent.row end
		return leftTalent.column < rightTalent.column
	end)
	for _, spellID in ipairs(extras) do
		for _ = (used[spellID] or 0) + 1, live.ranks[spellID] do head[#head + 1] = spellID end
	end
	for _, spellID in ipairs(tail) do head[#head + 1] = spellID end
	for pointIndex = #head, 52, -1 do head[pointIndex] = nil end
	build.points = head
end

----------------------------------------------------------------------------------------------------
-- Learning a talent (untested in game: C_Traits purchases are how the talent frame learns a rank)
----------------------------------------------------------------------------------------------------
-- Learns one rank of the talent on the active spec group. Returns true, or false and why.
function Planner.LearnTalent(spellID, live)
	if InCombatLockdown() then return false, "Not in combat" end
	local nodeID = live and live.nodeBySpell[spellID]
	if not nodeID or not C_Traits.PurchaseRank then return false, "Learn it in the talent window" end
	if not C_Traits.PurchaseRank(live.configID, nodeID) then return false, "The game did not take the point" end
	if C_Traits.CommitConfig and not C_Traits.CommitConfig(live.configID) then return false, "The game did not save the point" end
	return true
end

----------------------------------------------------------------------------------------------------
-- Notice: a chat line when a point is ready
----------------------------------------------------------------------------------------------------
local noticeFrame = CreateFrame("Frame")
local lastAnnounced
local function announce()
	if InCombatLockdown() then return end
	local _, classFile = UnitClass("player")
	local plan = Planner.TalentPlan(classFile)
	local live = plan and Planner.ReadTalentState(classFile)
	if not live or not live.unspent or live.unspent <= 0 then return end
	local status = Planner.TalentStatus(classFile, plan, live)
	local key = live.available .. ":" .. (status.next and status.next.spellID or 0)
	if key == lastAnnounced then return end
	lastAnnounced = key
	local text
	if status.needsRespec then
		text = string.format("time to respec to %s at a trainer (%d points).", status.build.name, live.available)
	elseif status.next then
		text = string.format("next talent: %s %d/%d.", status.next.talent and status.next.talent.name or "?",
			status.next.rank, status.next.talent and status.next.talent.maxRank or 0)
	end
	if text then print("|cffd4b06bFika Planner:|r " .. text) end
end
local function noticeAfterWait()
	if InCombatLockdown() then
		noticeFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
		return
	end
	local isFine = pcall(announce)
	-- A level or a talent point can change the spec and the level the caches keyed on.
	Planner.planVersion = Planner.planVersion + 1
	if isFine and Planner.RequestRefresh then Planner.RequestRefresh("plan") end
	if Planner.UpdateTalentHighlight then pcall(Planner.UpdateTalentHighlight) end
end
-- The level and the points arrive a moment after the event: 6 s after a loading screen, 1 s after the rest. One
-- pending notice per wait; an event while it waits runs it once more after it, so late points are seen too.
local noticeWaits = { [1] = {}, [6] = {} }
local function noticeAfter(seconds)
	local wait = noticeWaits[seconds]
	if wait.isPending then
		wait.isAgain = true
		return
	end
	wait.isPending = true
	C_Timer.After(seconds, wait.run)
end
for seconds, wait in pairs(noticeWaits) do
	wait.run = function()
		wait.isPending = false
		noticeAfterWait()
		if wait.isAgain then
			wait.isAgain = false
			noticeAfter(seconds)
		end
	end
end
noticeFrame:RegisterEvent("PLAYER_LEVEL_UP")
noticeFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
noticeFrame:RegisterEvent("TRAIT_CONFIG_UPDATED")
noticeFrame:SetScript("OnEvent", function(self, event)
	-- Not in combat: once it ends.
	if InCombatLockdown() then
		self:RegisterEvent("PLAYER_REGEN_ENABLED")
		return
	end
	if event == "PLAYER_REGEN_ENABLED" then self:UnregisterEvent(event) end
	noticeAfter(event == "PLAYER_ENTERING_WORLD" and 6 or 1)
	-- The saved talents (the export, the upgrade sims) follow a respec.
	if event == "TRAIT_CONFIG_UPDATED" then Planner.RequestStateRead(1) end
end)
