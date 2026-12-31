-- The rogue's Poisons card on the Professions tab: every poison the recipes make at the planned character's level, the
-- Consumables counts, what is short and the crafts it takes. No skill route: crafting what you carry is the whole job. No frames here, so the
-- offline test can run it.

local _, Planner = ...

-- Made item id to its recipe, built once: the data never changes.
local recipeByItem
function Planner.PoisonRecipe(itemID)
	if not recipeByItem then
		recipeByItem = {}
		for _, recipe in ipairs(Planner.poisons and Planner.poisons.recipes or {}) do recipeByItem[recipe.itemID] = recipe end
	end
	return recipeByItem[itemID]
end

-- Whether the plan is a rogue at the level Poisons is learned: the card shows then.
function Planner.HasPoisonsCard(plan)
	local poisons = Planner.poisons
	return poisons ~= nil and plan.classFile == poisons.classFile and (plan.level or 0) >= poisons.level
end

-- The Legacy perk Reagent Economy makes poisons cost nothing. The perks are read for the logged-in character only
-- (FikaPlannerDB.legacyPerks), so another character's plan keeps the reagents.
local function legacyPerkRank(name)
	for _, perk in ipairs(FikaPlannerDB.legacyPerks or {}) do
		if perk.name == name then return perk.rank or 0 end
	end
	return 0
end

function Planner.HasReagentEconomy(plan)
	if plan.character or plan.isClassPlan then return false end
	return legacyPerkRank("Reagent Economy") > 0
end

-- What one poison costs the logged-in character to craft, for Cheap at AH (Planner.AuctionDeal): nothing with Reagent
-- Economy, else each reagent at the guide's vendor price less this character's Bartering (5% per rank). Not Auctionator's
-- vendor price: one account-wide cache that holds the discounts of whichever character last opened the vendor. Nil when
-- it is not a poison the logged-in character crafts at its level, or its recipe is not learned yet.
function Planner.PoisonCraftCostEach(itemID)
	local recipe = Planner.PoisonRecipe(itemID)
	if not recipe then return nil end
	local _, classFile = UnitClass("player")
	if classFile ~= Planner.poisons.classFile or UnitLevel("player") < recipe.level then return nil end
	local record = FikaPlannerDB.characters[UnitGUID("player")] or {}
	-- Like Planner.PoisonRows: until the Poisons window has saved the learned recipes, every recipe of the level counts.
	local knownCraftItems, isKnownSaved = record.knownCraftItems or {}, false
	for _, poison in ipairs(Planner.poisons.recipes) do
		if knownCraftItems[poison.itemID] ~= nil then isKnownSaved = true break end
	end
	if isKnownSaved and not (record.knownRecipes or {})[recipe.spellID] then return nil end
	if recipe.isFreeWithReagentEconomy and legacyPerkRank("Reagent Economy") > 0 then return 0 end
	local discount = 1 - 0.05 * math.min(2, legacyPerkRank("Bartering"))
	local cost = 0
	for _, reagent in ipairs(recipe.reagents) do
		local price = reagent.vendorPrice and reagent.vendorPrice * discount or Planner.AuctionPlanPrice(reagent.itemID)
		if not price then return nil end
		cost = cost + price * reagent.count
	end
	local saved = (record.craftRecipes or {})[itemID]
	return cost / (saved and saved.made or 1)
end

-- The band of the Consumables plan at a level: the last one that starts at or below it, else the first.
local function bandAt(consumablePlan, level)
	local band = consumablePlan.bands[1]
	for _, candidate in ipairs(consumablePlan.bands) do
		if candidate.minLevel <= level then band = candidate end
	end
	return band
end

-- A poison's family key; Blinding Powder is in no family (the game-file list lacks it), so it is its own.
local function familyKey(itemID)
	return Planner.ConsumableFamily(itemID) or ("item:" .. itemID)
end

-- Family key to its recipes, built once: the data never changes.
local recipesByFamily
local function familyRecipes(itemID)
	if not recipesByFamily then
		recipesByFamily = {}
		for _, recipe in ipairs(Planner.poisons and Planner.poisons.recipes or {}) do
			local key = familyKey(recipe.itemID)
			recipesByFamily[key] = recipesByFamily[key] or {}
			table.insert(recipesByFamily[key], recipe)
		end
	end
	return recipesByFamily[familyKey(itemID)]
end

-- The best recipe up to a level of a poison no recipe makes, by its family: Deadly Poison IV for an added Deadly
-- Poison V (its book has no known drop). nil for an item a recipe makes or one of no poison family.
function Planner.FamilyPoisonRecipe(itemID, level)
	if Planner.PoisonRecipe(itemID) then return nil end
	local best
	for _, recipe in ipairs(familyRecipes(itemID) or {}) do
		if recipe.level <= level and (not best or recipe.level > best.level) then best = recipe end
	end
	return best
end

local function ownedCount(ownership, itemID)
	local carriedBags = ownership.carriedBags or ownership.bags or {}
	return (carriedBags[itemID] or 0) + ((ownership.bank or {})[itemID] or 0) + ((ownership.inMail or {})[itemID] or 0)
end

-- The Poisons card's rows, from the recipe data, so a poison never goes missing: { recipe, have, need, crafts,
-- reagents, isUntrained, step, carryRow, removedRow }. First a row per Consumables carry row a poison recipe makes, at
-- its count and stock (an added Deadly Poison V, which no recipe makes, is crafted as Deadly Poison IV; its tile counts
-- both, Planner.CarryRows); then each poison family with no such row at its best rank up to the level, need 0
-- (removedRow: its removed Consumables row, to bring back). Short rows first, then the stocked ones, then the ones
-- with no count. Second return: every other rank up to the level, { recipe, bags, reagents, isUntrained }, the ones in
-- the bags first. reagents: what one craft takes (none for a poison with Reagent Economy). step: the recipe as a step
-- for the shopping list and the button (Planner.ShoppingRows, Planner.ActionBarState), its crafts from skill 0 on; nil
-- when nothing to craft or untrained. Each craft makes what the game's recipe says (record.craftRecipes, saved when
-- the Poisons window opens), else one.
function Planner.PoisonRows(plan, ownership)
	local consumablePlan = Planner.ConsumablePlan(plan.classFile, plan.specName)
	local carryRows, removedRows = {}, {}
	if consumablePlan then
		local band = bandAt(consumablePlan, plan.level)
		local professions = plan.character and plan.character.professions or Planner.ReadProfessions()
		local _
		carryRows, _, removedRows = Planner.BandRows(plan, consumablePlan, band, ownership, professions, Planner.MainHandWeaponKind(plan))
	end
	local isFree = Planner.HasReagentEconomy(plan)
	local craftRecipes, knownRecipes = ownership.craftRecipes or {}, ownership.knownRecipes or {}
	-- The learned recipes are read when the Poisons window opens (Planner.CollectRecipes, which also saves the items they
	-- make); before that every recipe of the level counts as known. A recipe learned at a trainer saves only itself.
	local isKnownSaved = false
	for _, recipe in ipairs(Planner.poisons.recipes) do isKnownSaved = isKnownSaved or (ownership.knownCraftItems or {})[recipe.itemID] ~= nil end
	local function reagentsOf(recipe) return (isFree and recipe.isFreeWithReagentEconomy) and {} or recipe.reagents end
	local function isUntrained(recipe) return isKnownSaved and not knownRecipes[recipe.spellID] end
	local shortRows, stockedRows, countlessRows, shownRecipes, carriedFamilies = {}, {}, {}, {}, {}
	local function addRow(recipe, have, need, carryRow, removedRow)
		local made = craftRecipes[recipe.itemID] and craftRecipes[recipe.itemID].made or 1
		-- Skipped on the Consumables tab: nothing to craft or buy for it.
		local short = carryRow and carryRow.isSkipped and 0 or math.max(0, need - have)
		local crafts = math.ceil(short / math.max(1, made))
		local row = { recipe = recipe, have = have, need = need, crafts = crafts, carryRow = carryRow, removedRow = removedRow,
			reagents = reagentsOf(recipe), isUntrained = isUntrained(recipe) }
		if crafts > 0 and not row.isUntrained then
			row.step = { recipe = recipe.name, spellID = recipe.spellID, itemID = recipe.itemID, source = recipe, reagents = row.reagents,
				isKnown = true, from = 1, to = 2, crafts = crafts }
		end
		local rows = need == 0 and countlessRows or crafts > 0 and shortRows or stockedRows
		rows[#rows + 1] = row
		shownRecipes[recipe] = true
	end
	for _, carryRow in ipairs(carryRows) do
		local itemID = carryRow.pick.itemIDs[1]
		local recipe = Planner.PoisonRecipe(itemID) or Planner.FamilyPoisonRecipe(itemID, plan.level)
		if recipe and recipe.level <= plan.level and not shownRecipes[recipe] then
			addRow(recipe, carryRow.have, carryRow.need, carryRow)
			carriedFamilies[familyKey(recipe.itemID)] = true
		end
	end
	local removedByFamily = {}
	for _, removedRow in ipairs(removedRows or {}) do
		if removedRow.pick then removedByFamily[familyKey(removedRow.pick.itemIDs[1])] = removedRow end
	end
	-- The best rank of each family with no carry row, in recipe order.
	local bestByFamily, families = {}, {}
	for _, recipe in ipairs(Planner.poisons.recipes) do
		local family = familyKey(recipe.itemID)
		if recipe.level <= plan.level and not carriedFamilies[family] then
			if not bestByFamily[family] then families[#families + 1] = family end
			if not bestByFamily[family] or recipe.level > bestByFamily[family].level then bestByFamily[family] = recipe end
		end
	end
	for _, family in ipairs(families) do
		local recipe = bestByFamily[family]
		addRow(recipe, ownedCount(ownership, recipe.itemID), 0, nil, removedByFamily[family])
	end
	local heldRanks, emptyRanks = {}, {}
	for _, recipe in ipairs(Planner.poisons.recipes) do
		if recipe.level <= plan.level and not shownRecipes[recipe] then
			local bags = (ownership.carriedBags or ownership.bags or {})[recipe.itemID] or 0
			local ranks = bags > 0 and heldRanks or emptyRanks
			ranks[#ranks + 1] = { recipe = recipe, bags = bags, reagents = reagentsOf(recipe), isUntrained = isUntrained(recipe) }
		end
	end
	for _, row in ipairs(stockedRows) do shortRows[#shortRows + 1] = row end
	for _, row in ipairs(countlessRows) do shortRows[#shortRows + 1] = row end
	for _, lowerRank in ipairs(emptyRanks) do heldRanks[#heldRanks + 1] = lowerRank end
	return shortRows, heldRanks
end

-- The step the Craft button takes: the first short poison the bags hold reagents for, else the first short one. The
-- bags are the logged-in character's, so another character's plan takes the first.
function Planner.PoisonCurrentStep(rows, isOwnPlan)
	local bagCounts = isOwnPlan and Planner.CountBagItems() or nil
	local first
	for _, row in ipairs(rows) do
		if row.step then
			first = first or row.step
			local canCraft = bagCounts ~= nil
			for _, reagent in ipairs(bagCounts and row.step.reagents or {}) do
				if (bagCounts[reagent.itemID] or 0) < reagent.count then canCraft = false end
			end
			if canCraft then return row.step end
		end
	end
	return first
end
