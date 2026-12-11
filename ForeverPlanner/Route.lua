-- Route logic for the Professions tab and the Gear tab's crafted pieces. No frames here, so the offline test can
-- run all of it.

local _, Planner = ...

-- The step to work on: the first one that ends above the current skill. Nil when the route is done.
function Planner.FindStepIndex(route, skill)
	for stepIndex, step in ipairs(route.steps) do
		if skill < step.to then return stepIndex end
	end
end

local function colorAt(colors, skill)
	if skill < colors.yellow then return "orange" end
	if skill < colors.green then return "yellow" end
	if skill < colors.gray then return "green" end
	return "gray"
end

local workingOvertimeSpellID = 1225451

-- This character's Working Overtime rank, from the Legacy perks CollectState reads.
function Planner.WorkingOvertimeRank()
	for _, perk in ipairs(ForeverPlannerDB.legacyPerks or {}) do
		if perk.spellId == workingOvertimeSpellID then return perk.rank end
	end
	return 0
end

-- CollectState bumps planVersion after it reads the perks.
local overtimeFactor, overtimePlanVersion = 1, nil

-- The chance that one craft gives a point: 1 while orange, then (gray - skill) / (gray - yellow), from 1 at yellow
-- down to 0 at gray, times 1.04 per Working Overtime rank. Classic formula, perk from own tests: basics/legacy.md.
local function chanceAt(colors, skill)
	if colors.missedAt == skill then return colors.missedChance end
	if skill < colors.yellow then return 1 end
	if overtimePlanVersion ~= Planner.planVersion then
		overtimeFactor, overtimePlanVersion = 1 + 0.04 * Planner.WorkingOvertimeRank(), Planner.planVersion
	end
	return math.min(1, math.max(0, (colors.gray - skill) / (colors.gray - colors.yellow)) * overtimeFactor)
end

-- Your own misses at your skill (ForeverPlannerDB.skillUps, at your Working Overtime rank) win over the formula when
-- they are 5 or more and would happen under 1% of the time at its chance: Boots of the Enchanter missed 19 times at
-- 181 at 36%. The chance there is 1 / (misses + 1).
local unlikelyMissShare, minMisses = 0.01, 5
local missesBySpellSkill, missesLogVersion, missesRank
local followedLog = {}

local function missesAt(spellID, skill)
	local rank = Planner.WorkingOvertimeRank()
	if missesLogVersion ~= Planner.skillUpLogVersion or missesRank ~= rank then
		missesBySpellSkill, missesLogVersion, missesRank = {}, Planner.skillUpLogVersion, rank
		for _, entry in pairs(ForeverPlannerDB.skillUps or {}) do
			if entry.overtimeRank == rank then
				local key = entry.spellId .. ":" .. entry.skill
				local misses = missesBySpellSkill[key] or { crafts = 0, points = 0 }
				misses.crafts, misses.points = misses.crafts + entry.crafts, misses.points + entry.points
				missesBySpellSkill[key] = misses
			end
		end
	end
	local misses = missesBySpellSkill[spellID .. ":" .. skill]
	return misses and misses.points == 0 and misses.crafts or 0
end

-- Gives each recipe that misses far too often at this skill its own colors with the chance from your log; skill nil
-- (another character's plan) puts the data's colors back. Returns the changed recipes for the path's cache key.
function Planner.FollowSkillUpLog(recipes, skill)
	local followed = followedLog[recipes]
	if followed and followed.skill == skill and followed.logVersion == Planner.skillUpLogVersion and followed.planVersion == Planner.planVersion then
		return followed.signature
	end
	local parts = {}
	for _, recipe in ipairs(recipes) do
		local colors = recipe.formulaColors or recipe.colors
		local misses = skill and missesAt(recipe.spellID, skill) or 0
		local chance = misses > 0 and chanceAt(colors, skill) or 0
		if misses >= minMisses and chance > 0 and (1 - chance) ^ misses < unlikelyMissShare then
			local missedChance = math.min(chance, 1 / (misses + 1))
			-- The same table while nothing changed: path caches are keyed on it.
			if recipe.colors.missedAt ~= skill or recipe.colors.missedChance ~= missedChance then
				recipe.formulaColors = colors
				recipe.colors = { orange = colors.orange, yellow = colors.yellow, green = colors.green, gray = colors.gray,
					missedAt = skill, missedChance = missedChance }
			end
			parts[#parts + 1] = recipe.spellID .. ":" .. misses
		elseif recipe.formulaColors then
			recipe.colors, recipe.formulaColors = recipe.formulaColors, nil
		end
	end
	local signature = table.concat(parts, ",")
	followedLog[recipes] = { skill = skill, logVersion = Planner.skillUpLogVersion, planVersion = Planner.planVersion, signature = signature }
	return signature
end

-- The crafts left in a step: your planned crafts on the current step (plannedCrafts, Planner.PlanStepCrafts), else the
-- guide's count before you start it, then 1 / chance crafts per point from your skill to the step's end. Never more
-- than the guide's count.
function Planner.CraftsLeft(step, skill)
	if skill >= step.to then return 0 end
	if step.plannedCrafts then return step.plannedCrafts end
	if skill <= step.from then return step.crafts end
	-- No colors: a step from the journey tables. The guide's count, scaled.
	if not step.colors then return math.ceil(step.crafts * (step.to - skill) / (step.to - step.from)) end
	return math.min(step.crafts, Planner.CraftsFor(step.colors, skill, step.to, step.extras) or step.crafts)
end

-- The chance of a point from one craft and the reagents you make for it in the same profession (extras: { colors,
-- count } each, a Heavy Armor Kit for a Forceful one): each of those crafts can give a point too.
function Planner.PointsWithExtras(colors, skill, extras)
	local chance = chanceAt(colors, skill)
	if chance == 0 then return 0 end
	for _, extra in ipairs(extras or {}) do chance = chance + extra.count * chanceAt(extra.colors, skill) end
	return chance
end

-- The crafts from skill `from` to `to` for a recipe with these colors, counted like CraftsLeft. Nil when a point
-- in the range is gray. extras: the same profession's reagents you make for it, see PointsWithExtras.
function Planner.CraftsFor(colors, from, to, extras)
	local crafts = 0
	for point = from, to - 1 do
		local chance = extras and Planner.PointsWithExtras(colors, point, extras) or chanceAt(colors, point)
		if chance == 0 then return nil end
		crafts = crafts + 1 / chance
	end
	-- 1 + 1.03 + 1.05 is 3.08 crafts, so 4; the small margin keeps a sum like 10.0000001 at 10.
	return math.ceil(crafts - 1e-6)
end

-- z for each "Spare reagents" setting: the share of runs whose reagents last to the step's end.
local zBySpareChance = { [0.75] = 0.674, [0.9] = 1.282, [0.95] = 1.645, [0.99] = 2.326 }

-- Crafts to buy for on top of CraftsLeft, so a step's reagents last to its end that share of the time and not only
-- on average: the mean plus z standard deviations of its crafts (a point takes 1 / chance crafts, variance (1 - chance) /
-- chance^2), rounded once, less the rounded mean. The spread uses the recipe's own chance only: its made reagents'
-- points are extra rolls, not one surer roll. 0 when every craft gives a point or the setting is off (0).
function Planner.SpareCrafts(step, skill, spareChance)
	local z = zBySpareChance[spareChance]
	if not z or not step.colors or skill >= step.to then return 0 end
	-- Kept on the step for the redraws in between: the chances change only with the skill and the perk (planVersion).
	local cached = step.spareCrafts
	if cached and cached.skill == skill and cached.z == z and cached.planVersion == Planner.planVersion then return cached.count end
	local mean, variance = 0, 0
	for point = math.max(skill, step.from), step.to - 1 do
		local chance = chanceAt(step.colors, point)
		if chance > 0 then mean, variance = mean + 1 / chance, variance + (1 - chance) / chance ^ 2 end
	end
	local count = math.ceil(mean + z * math.sqrt(variance) - 1e-6) - math.ceil(mean - 1e-6)
	step.spareCrafts = { skill = skill, z = z, planVersion = Planner.planVersion, count = count }
	return count
end

-- Points per craft at this skill for a recipe with these colors, nil when gray.
function Planner.PointsPerCraft(colors, skill)
	local chance = chanceAt(colors, skill)
	return chance > 0 and chance or nil
end

-- A step belongs to the rank its first skill point is in. A step can go on past that rank's cap (one recipe is one
-- step); the next rank's row follows it.
function Planner.RankIndexForStep(route, step)
	for rankIndex, rank in ipairs(route.ranks) do
		if rank.maxSkill > step.from then return rankIndex end
	end
	return #route.ranks
end

-- "trained", "ready" (you can train it now) or "gated", with the level and skill still missing.
-- profession: { rank = skill, max = cap }; a cap of 0 means not learned.
function Planner.RankGate(rank, profession, playerLevel)
	if profession.max >= rank.maxSkill then return { state = "trained" } end
	local gate = { state = "ready" }
	if playerLevel < rank.level then gate.state, gate.level = "gated", rank.level end
	if profession.rank < rank.learnSkill then gate.state, gate.skill = "gated", rank.learnSkill end
	return gate
end

-- The rank to train before you can go on with a step, or nil while your skill is under your cap: the crafts up to
-- the cap can be done first.
function Planner.RankNeededForStep(route, step, profession)
	if step.to <= profession.max or math.max(step.from, profession.rank) < profession.max then return nil end
	return Planner.NextRank(route, profession.max)
end

function Planner.RecipeColor(step, skill)
	return colorAt(step.colors, skill)
end

-- The first rank with a higher cap than the one you have. A max skill of 0 means not learned yet.
function Planner.NextRank(route, maxSkill)
	for _, rank in ipairs(route.ranks) do
		if rank.maxSkill > maxSkill then return rank end
	end
end

-- "Thunder Bluff 41.5, 42.6" without its coordinates: they go in the map pin's tooltip, not in the text.
function Planner.PlaceName(where)
	return (where:gsub(" [%d%.]+,? [%d%.]+$", ""))
end

-- The crafted item's icon. The recipe spells of this client show the "W" missing-texture icon, so the spell
-- texture is only for a step without an item, and the question mark for one without either.
function Planner.StepIcon(step)
	return step.itemID and C_Item.GetItemIconByID(step.itemID) or step.spellID and C_Spell.GetSpellTexture(step.spellID) or 134400
end

function Planner.SkillUpChance(step, skill)
	return chanceAt(step.colors, skill)
end

-- The first skill under a 100% chance: the recipe's yellow, or later when Working Overtime keeps early yellow at 100%.
-- The skill-up bars paint orange up to it, so orange always means a sure point.
function Planner.SureSkillEnd(colors)
	local skill = colors.yellow
	while skill < colors.gray and chanceAt(colors, skill) >= 1 do skill = skill + 1 end
	return skill
end

-- The map id of a zone by its name ("The Barrens"), read from this client's own map tree, so the gear data
-- needs no map ids. Nil when this client has no map by that name.
local mapInfoByZoneName
function Planner.MapIDForZone(zoneName)
	if not mapInfoByZoneName then
		mapInfoByZoneName = {}
		local rootMapID = C_Map.GetFallbackWorldMapID()
		local parentMapID = rootMapID
		while parentMapID and parentMapID > 0 do
			rootMapID = parentMapID
			local mapInfo = C_Map.GetMapInfo(parentMapID)
			parentMapID = mapInfo and mapInfo.parentMapID
		end
		for _, mapInfo in ipairs(C_Map.GetMapChildrenInfo(rootMapID, nil, true) or {}) do
			-- A zone wins over a dungeon floor or a micro map with the same name.
			local known = mapInfoByZoneName[mapInfo.name]
			if not known or (mapInfo.mapType == Enum.UIMapType.Zone and known.mapType ~= Enum.UIMapType.Zone) then
				mapInfoByZoneName[mapInfo.name] = mapInfo
			end
		end
	end
	local mapInfo = mapInfoByZoneName[zoneName]
	return mapInfo and mapInfo.mapID
end

-- Puts a map pin on a place from the gear data ({ zone, x, y }) and tracks it. False when there is no pin.
function Planner.ShowPlaceOnMap(place)
	local mapID = place.zone and Planner.MapIDForZone(place.zone)
	if not (mapID and C_Map.CanSetUserWaypointOnMap and C_Map.CanSetUserWaypointOnMap(mapID)) then return false end
	C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(mapID, place.x / 100, place.y / 100))
	if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
	return true
end

-- One row per reagent of steps firstIndex to lastIndex. Bags and bank go to the earlier steps first, and what the
-- route makes itself (a cured hide, an oil) goes to the later steps that use it, so only the rest is needed.
function Planner.ReagentRows(route, skill, firstIndex, lastIndex, bagCounts, bankCounts, mailCounts)
	local currentIndex = Planner.FindStepIndex(route, skill)
	local rows, rowByItemID, neededBefore, neededThrough, madeByRoute = {}, {}, {}, {}, {}
	for stepIndex = currentIndex or #route.steps + 1, lastIndex do
		local step = route.steps[stepIndex]
		local craftsLeft = Planner.CraftsLeft(step, skill)
		for _, reagent in ipairs(step.reagents) do
			local itemID = reagent.itemID
			local fromRoute = math.min(madeByRoute[itemID] or 0, craftsLeft * reagent.count)
			if madeByRoute[itemID] then madeByRoute[itemID] = madeByRoute[itemID] - fromRoute end
			local reagentCount = craftsLeft * reagent.count - fromRoute
			neededThrough[itemID] = (neededThrough[itemID] or 0) + reagentCount
			neededBefore[itemID] = neededBefore[itemID] or 0
			if stepIndex < firstIndex then
				neededBefore[itemID] = neededBefore[itemID] + reagentCount
			elseif not rowByItemID[itemID] then
				rowByItemID[itemID] = { itemID = itemID, name = reagent.name, vendor = reagent.vendor,
					isAuctionCheaper = reagent.isAuctionCheaper, madeWith = reagent.madeWith }
				rows[#rows + 1] = rowByItemID[itemID]
			end
		end
		if step.itemID then madeByRoute[step.itemID] = (madeByRoute[step.itemID] or 0) + craftsLeft end
	end
	local neededRows = {}
	for _, row in ipairs(rows) do
		row.bags, row.bank, row.inMail = bagCounts[row.itemID] or 0, bankCounts[row.itemID] or 0, mailCounts and mailCounts[row.itemID] or 0
		local have = row.bags + row.bank + row.inMail
		row.need = neededThrough[row.itemID] - neededBefore[row.itemID]
		row.buy = math.max(0, neededThrough[row.itemID] - have) - math.max(0, neededBefore[row.itemID] - have)
		-- A reagent the route makes in full needs no row.
		if row.need > 0 then neededRows[#neededRows + 1] = row end
	end
	return neededRows
end

-- The client's own item name, so exact searches also work on non-English clients. Falls back to the
-- guide's name while the item is not cached yet.
function Planner.ItemName(row)
	return row.shownName or C_Item.GetItemInfo(row.itemID) or row.name
end

-- The reagents to buy at the Auction House for these rows: name and count. Vendor reagents are left out,
-- unless the AH sells them for less (the vials).
function Planner.ReagentBuyList(rows)
	local buyList = {}
	for _, row in ipairs(rows) do
		if row.buy > 0 and (not row.vendor or row.isAuctionCheaper) then buyList[#buyList + 1] = { name = Planner.ItemName(row), count = row.buy } end
	end
	return buyList
end

-- Why there is nothing to search for these rows, and true when that is because you have every reagent.
function Planner.ReagentNothingReason(rows)
	if #rows == 0 then return "No reagent list for this step yet" end
	for _, row in ipairs(rows) do
		if row.buy > 0 then return "The rest is sold by vendors" end
	end
	return "You have every reagent", true
end

-- The order of a reagent list: what is still to buy first, then what was bought and waits in the mail, then what
-- you have. Within each group the route's order stays.
function Planner.ShoppingOrder(rows)
	local groups = { {}, {}, {} }
	for _, row in ipairs(rows) do
		local group = row.buy > 0 and groups[1] or row.inMail > 0 and groups[2] or groups[3]
		group[#group + 1] = row
	end
	local ordered = {}
	for _, group in ipairs(groups) do
		for _, row in ipairs(group) do ordered[#ordered + 1] = row end
	end
	return ordered
end