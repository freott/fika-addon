-- The rogue's Poisons card on the Professions tab: the poisons of the Consumables plan at the planned character's level,
-- what is short and the crafts it takes. No skill route: crafting what you carry is the whole job. No frames here, so the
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
-- (ForeverPlannerDB.legacyPerks), so another character's plan keeps the reagents.
local function legacyPerkRank(name)
	for _, perk in ipairs(ForeverPlannerDB.legacyPerks or {}) do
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
	local record = ForeverPlannerDB.characters[UnitGUID("player")] or {}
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
		local price = reagent.vendorPrice and reagent.vendorPrice * discount or Planner.ItemAuctionPrice(reagent.itemID)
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

-- One row per carried item the character crafts with Poisons at its level: { carryRow, recipe, have, need, crafts,
-- reagents, isUntrained, step }. Short rows first in plan order, then the stocked ones. reagents: what one craft takes
-- (none for a poison with Reagent Economy). step: the recipe as a step for the shopping list and the button
-- (Planner.ShoppingRows, Planner.ActionBarState), its crafts from skill 0 on; nil when stocked or untrained. Each craft
-- makes what the game's recipe says (record.craftRecipes, saved when the Poisons window opens), else one.
function Planner.PoisonRows(plan, ownership)
	local consumablePlan = Planner.ConsumablePlan(plan.classFile)
	if not consumablePlan then return {} end
	local band = bandAt(consumablePlan, plan.level)
	local professions = plan.character and plan.character.professions or Planner.ReadProfessions()
	local carryRows = Planner.BandRows(plan, consumablePlan, band, ownership, professions, Planner.MainHandWeaponKind(plan))
	local isFree = Planner.HasReagentEconomy(plan)
	local craftRecipes, knownRecipes = ownership.craftRecipes or {}, ownership.knownRecipes or {}
	-- The learned recipes are read when the Poisons window opens (Planner.CollectRecipes, which also saves the items they
	-- make); before that every recipe of the level counts as known. A recipe learned at a trainer saves only itself.
	local isKnownSaved = false
	for _, recipe in ipairs(Planner.poisons.recipes) do isKnownSaved = isKnownSaved or (ownership.knownCraftItems or {})[recipe.itemID] ~= nil end
	local shortRows, stockedRows = {}, {}
	for _, carryRow in ipairs(carryRows) do
		local recipe = Planner.PoisonRecipe(carryRow.pick.itemIDs[1])
		if recipe and recipe.level <= plan.level then
			local short = math.max(0, carryRow.need - carryRow.have)
			local made = craftRecipes[recipe.itemID] and craftRecipes[recipe.itemID].made or 1
			local crafts = math.ceil(short / math.max(1, made))
			local row = { carryRow = carryRow, recipe = recipe, have = carryRow.have, need = carryRow.need, crafts = crafts,
				reagents = (isFree and recipe.isFreeWithReagentEconomy) and {} or recipe.reagents,
				isUntrained = isKnownSaved and not knownRecipes[recipe.spellID] }
			if crafts > 0 and not row.isUntrained then
				row.step = { recipe = recipe.name, spellID = recipe.spellID, itemID = recipe.itemID, source = recipe, reagents = row.reagents,
					isKnown = true, from = 1, to = 2, crafts = crafts }
			end
			local rows = crafts > 0 and shortRows or stockedRows
			rows[#rows + 1] = row
		end
	end
	for _, row in ipairs(stockedRows) do shortRows[#shortRows + 1] = row end
	return shortRows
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
