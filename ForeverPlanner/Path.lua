-- The Professions tab's one route, always the best path, the shopping list up to the goal, and the action
-- bar: buy at the AH or a vendor, train, craft. No frames here, so the offline test can run all of it.

local _, Planner = ...

-- A recipe the path may use. Patterns that cost Merchant's Favor or a totem, need a quest or a specialization, and
-- crafts with a cooldown (transmutes, Mooncloth) are left out; camp tools (Tanning Rack, Loom) stay.
local excludedNeeds = { "Favor", "Totem", "quest", "Leatherworking", "Philosopher's Stone", "Moonwell" }
-- The recipe data never changes, so each recipe's needs are read once.
local isNeedPlannable = {}
function Planner.IsRecipePlannable(recipe)
	if ForeverPlannerDB.blockedRecipes[recipe.spellID] then return false end
	local isPlannable = isNeedPlannable[recipe]
	if isPlannable == nil then
		isPlannable = true
		for _, word in ipairs(excludedNeeds) do
			if recipe.needs and recipe.needs:find(word, 1, true) then isPlannable = false end
		end
		isNeedPlannable[recipe] = isPlannable
	end
	return isPlannable
end

-- The skill a recipe can be learned at: its orange skill, or more where its trainer asks more (learnSkill).
local function learnSkill(recipe) return recipe.learnSkill or recipe.colors.orange end
Planner.LearnSkill = learnSkill

-- Horde capitals, for "Trainers and vendors outside cities".
local cityZones = { Orgrimmar = true, ["Thunder Bluff"] = true, Undercity = true }
Planner.cityZones = cityZones

-- A vendor's stock of a bop pattern: what the vendor showed when it was open wins over the data. Nil for no limit.
-- Second: whether the game showed it (Wowhead's stock is often the old Classic one).
local function vendorStock(recipe, source)
	local seenByVendor = ForeverPlannerDB.patternStockByItem[recipe.patternItemID]
	local seenStock = seenByVendor and seenByVendor[source.name]
	if seenStock then return seenStock >= 0 and seenStock or nil, true end
	return source.stock, false
end
Planner.PatternVendorStock = vendorStock

-- A pattern that takes effort to get: it binds on pickup and no vendor sells it without a stock limit.
function Planner.IsHardPattern(recipe)
	if recipe.learn ~= "bop" then return false end
	for _, source in ipairs(recipe.sources) do
		if source.kind == "vendor" and not vendorStock(recipe, source) then return false end
	end
	return true
end

-- The vendor of a bop pattern the path buys from: the cheapest the pattern filters let in. Nil when they let none in.
local function allowedPatternVendor(recipe)
	local settings = ForeverPlannerDB.settings
	local picked
	for _, source in ipairs(recipe.sources or {}) do
		if source.kind == "vendor" and (settings.includeLimitedPatterns or not vendorStock(recipe, source))
			and (not settings.onlyCityTrainers or cityZones[source.place]) and (not picked or source.cost < picked.cost) then
			picked = source
		end
	end
	return picked
end
Planner.AllowedPatternVendor = allowedPatternVendor

-- The vendor to show for a pattern: the one the path buys from, else its first vendor. Nil without a vendor.
function Planner.PatternVendor(recipe)
	local picked = allowedPatternVendor(recipe)
	if picked then return picked end
	for _, source in ipairs(recipe.sources or {}) do
		if source.kind == "vendor" then return source end
	end
end

-- What a bop pattern costs through the sources the pattern filters let in: the cheapest such vendor, else 0 for a
-- drop or quest. Nil when the filters leave no source. One source is enough.
function Planner.BopPatternCost(recipe)
	local vendor = allowedPatternVendor(recipe)
	if vendor then return vendor.cost end
	if not ForeverPlannerDB.settings.includeDropPatterns then return nil end
	for _, source in ipairs(recipe.sources) do
		if source.kind ~= "vendor" then return 0 end
	end
end

function Planner.ToggleBlockedRecipe(spellID)
	ForeverPlannerDB.blockedRecipes[spellID] = not ForeverPlannerDB.blockedRecipes[spellID] or nil
end

-- Bags, bank and bought items in the mail.
function Planner.HaveCount(stock, itemID)
	return (stock.carriedBags[itemID] or 0) + (stock.bank[itemID] or 0) + (stock.inMail[itemID] or 0)
end

local function isRecipeKnown(recipe, context)
	return context.knownRecipes[recipe.spellID] or (recipe.learn == "known" and context.professionMax > 0) or false
end

-- BopPatternCost once per recipe and context: makers ask for it on every path step.
local function bopCostIn(recipe, context)
	local costs = context.bopPatternCosts
	if not costs then
		costs = {}
		context.bopPatternCosts = costs
	end
	local cost = costs[recipe]
	if cost == nil then
		cost = Planner.BopPatternCost(recipe) or false
		costs[recipe] = cost
	end
	return cost or nil
end

-- With onlyCityTrainers, a trainer recipe that no trainer in a Horde capital teaches. A profession without a trainer
-- in a capital leaves every recipe in. context.cityTrainerRank: the highest rank a capital trainer teaches, false for none.
local function isTrainerOutsideCities(recipe, context)
	if recipe.learn ~= "trainer" or not ForeverPlannerDB.settings.onlyCityTrainers then return false end
	local trainers = context.route.trainers or {}
	if context.cityTrainerRank == nil then
		context.cityTrainerRank = false
		for _, trainer in ipairs(trainers) do
			if cityZones[trainer.zone] then context.cityTrainerRank = math.max(context.cityTrainerRank or 0, trainer.rankIndex) end
		end
	end
	if not context.cityTrainerRank then return false end
	local whereName = recipe.where and recipe.where:match("^([^,]+)")
	for _, trainer in ipairs(trainers) do
		if trainer.name == whereName then return trainer.rankIndex > context.cityTrainerRank end
	end
	return false
end

-- A recipe the pattern filters leave out: a trainer outside the capitals, or a bop pattern none of whose sources they
-- let in. Patterns at AH always count. Known recipes and patterns you have always count.
function Planner.IsOutOfReach(recipe, context)
	if isRecipeKnown(recipe, context) then return false end
	if isTrainerOutsideCities(recipe, context) then return true end
	if recipe.learn ~= "bop" or Planner.HaveCount(context.stock, recipe.patternItemID) > 0 then return false end
	return bopCostIn(recipe, context) == nil
end
local isOutOfReach = Planner.IsOutOfReach

-- The camp tool a recipe needs (a Blueprint object in Planner.camps: Tanning Rack, Sewing Machine), or nil. The
-- camp Anvil is left out: a city anvil does the same.
local campToolByName, campToolOf = nil, {}
function Planner.CampTool(recipe)
	if not recipe.needs then return nil end
	if not campToolByName then
		campToolByName = {}
		for _, camp in ipairs(Planner.camps or {}) do
			if camp.isBlueprint and camp.name ~= "Anvil" then campToolByName[camp.name] = camp end
		end
	end
	local tool = campToolOf[recipe]
	if tool == nil then
		tool = false
		for part in recipe.needs:gmatch("[^;]+") do tool = tool or campToolByName[part:match("^%s*(.-)%s*$")] or false end
		campToolOf[recipe] = tool
	end
	return tool or nil
end

-- What one owned item counts at: the ones you bought at what you paid, so a buy at the planned price leaves the plan's
-- money as it was; the rest at saleEach.
-- Every recipe that makes another recipe's reagent, by that item: { recipe, profession } each, in profession name
-- order. Only reagents are indexed, to save memory.
local makersByItem
local function makersOf(itemID)
	if not makersByItem then
		makersByItem = {}
		local names, isReagent = {}, {}
		for name, recipes in pairs(Planner.recipes) do
			names[#names + 1] = name
			for _, recipe in ipairs(recipes) do
				for _, reagent in ipairs(recipe.reagents) do isReagent[reagent.itemID] = true end
			end
		end
		table.sort(names)
		for _, name in ipairs(names) do
			for _, recipe in ipairs(Planner.recipes[name]) do
				if recipe.itemID and isReagent[recipe.itemID] then
					local list = makersByItem[recipe.itemID] or {}
					list[#list + 1] = { recipe = recipe, profession = name }
					makersByItem[recipe.itemID] = list
				end
			end
		end
	end
	return makersByItem[itemID]
end

-- What an item in context.boughtForPath is (Planner.BoughtForPath): bought, so what you paid counts as nothing, or made
-- from what you bought, so it counts as nothing at all.
local paidItem, madeItem = 1, 2

local function ownedValue(itemID, have, saleEach, context)
	local paid, found = Planner.BoughtPaid(itemID, have)
	local boughtForPath = context.boughtForPath and context.boughtForPath[itemID]
	if boughtForPath == madeItem then return 0 end
	if boughtForPath then paid = 0 end
	return (paid + (have - found) * saleEach) / have
end

-- What a recipe's camp tool costs: it is used up when placed, so one you own counts at what it sells for, else one
-- at AH. Nothing without a tool. Nil without a price.
local function toolCost(recipe, context)
	local tool = Planner.CampTool(recipe)
	if not tool then return 0 end
	if context.boughtForPath and context.boughtForPath[tool.itemID] then return 0 end
	if Planner.HaveCount(context.stock, tool.itemID) > 0 then return (Planner.SaleValue(tool.itemID)) end
	return (Planner.ItemAuctionPrice(tool.itemID))
end

-- What you hold and paid for that your saved path uses, { [item id] = paidItem or madeItem }: its patterns, reagents
-- (also of what it makes for itself) and camp tools, and the reagents it makes, in a step before or for a step. Nil for
-- nothing. As context.boughtForPath they cost nothing, so no other path looks better for dropping them.
function Planner.BoughtForPath(pathSteps, recipeBySpell, stock)
	local bought, isMade, isUsed = nil, {}, {}
	local function add(itemID, kind)
		bought = bought or {}
		bought[itemID] = kind
	end
	local function addPaid(itemID)
		local have = itemID and Planner.HaveCount(stock, itemID) or 0
		if have > 0 and select(2, Planner.BoughtPaid(itemID, have)) > 0 then add(itemID, paidItem) end
	end
	local function addRecipe(recipe)
		addPaid(recipe.patternItemID)
		for _, reagent in ipairs(recipe.reagents) do
			isUsed[reagent.itemID] = true
			addPaid(reagent.itemID)
		end
		-- The history keeps no price of a tool.
		local tool = Planner.CampTool(recipe)
		if tool and Planner.HaveCount(stock, tool.itemID) > 0 then add(tool.itemID, paidItem) end
	end
	for _, saved in ipairs(pathSteps) do
		local recipe, isMaker = recipeBySpell[saved.spellID], {}
		for makerSpellID in (saved.makesKey or ""):gmatch("%d+") do isMaker[tonumber(makerSpellID)] = true end
		if recipe then
			addRecipe(recipe)
			if recipe.itemID then isMade[recipe.itemID] = true end
			-- A maker can be of another profession.
			for _, reagent in ipairs(next(isMaker) and recipe.reagents or {}) do
				for _, maker in ipairs(makersOf(reagent.itemID) or {}) do
					if isMaker[maker.recipe.spellID] then
						addRecipe(maker.recipe)
						isMade[reagent.itemID] = true
					end
				end
			end
		end
	end
	for itemID in pairs(isMade) do
		if isUsed[itemID] and Planner.HaveCount(stock, itemID) > 0 then add(itemID, madeItem) end
	end
	return bought
end

-- What learning a recipe still costs: nothing when you know it, what you paid for a pattern you hold (nothing for a
-- gift or a drop), else the trainer fee, the vendor's price or the AH price of the pattern. Nil when the AH has no
-- price for the pattern.
local function learnCost(recipe, context)
	if isRecipeKnown(recipe, context) then return 0 end
	if recipe.patternItemID and Planner.HaveCount(context.stock, recipe.patternItemID) > 0 then
		if context.boughtForPath and context.boughtForPath[recipe.patternItemID] then return 0 end
		return (Planner.BoughtPaid(recipe.patternItemID, 1))
	end
	if recipe.learn == "ah" then return (Planner.ItemAuctionPrice(recipe.patternItemID)) end
	if recipe.learn == "bop" then return bopCostIn(recipe, context) or recipe.cost or 0 end
	return recipe.cost or 0
end

-- How long one craft of a recipe takes, in seconds. The game's own number, read once: a haste buff never moves the path.
local craftSecondsBySpell = {}
function Planner.CraftSeconds(recipe)
	local seconds = craftSecondsBySpell[recipe.spellID]
	if not seconds then
		local info = C_Spell.GetSpellInfo(recipe.spellID)
		seconds = info and info.castTime / 1000 or 0
		if info then craftSecondsBySpell[recipe.spellID] = seconds end
	end
	return seconds
end

-- The Skill up buttons, in their order: what a second of crafting and one more step count in the choice of path, in
-- copper. Cheapest is about profit alone (a second is a tie break); Balanced is 10g an hour, Fastest 360g.
Planner.pathSpeeds = {
	{ key = "cheapest", label = "Cheapest", secondCost = 0.1, stepCost = 100 },
	{ key = "balanced", label = "Balanced", secondCost = 28, stepCost = 1700 },
	{ key = "fastest", label = "Fastest", secondCost = 1000, stepCost = 10000 },
}
function Planner.PathSpeed(routePlan)
	for _, speed in ipairs(Planner.pathSpeeds) do
		if speed.key == (routePlan.speed or "balanced") then return speed end
	end
end

-- What a path reads of the stock and prices, by reagent and by recipe, read once for both passes. context.pathReads
-- shares them between the paths of one redraw and StepOptions, while nothing can change. Paths of another speed share
-- the prices, not the candidates: which reagents may pay to make depends on it.
local function pathReadsOf(context)
	local shared = context.pathReads or {}
	shared.reagents, shared.recipes, shared.bySpeed = shared.reagents or {}, shared.recipes or {}, shared.bySpeed or {}
	local secondCost = context.secondCost or 0
	local reads = shared.bySpeed[secondCost] or { reagents = shared.reagents, recipes = shared.recipes }
	shared.bySpeed[secondCost] = reads
	return reads
end
local function reagentRead(reagent, context, reads)
	local read = reads.reagents[reagent.itemID]
	if not read then
		local have = Planner.HaveCount(context.stock, reagent.itemID)
		read = { have = have, buyPrice = Planner.BuyPrice(reagent.itemID, reagent.vendor, reagent.vendorPrice) or false,
			ownValue = have > 0 and ownedValue(reagent.itemID, have, Planner.SaleValue(reagent.itemID) or 0, context) or 0 }
		reads.reagents[reagent.itemID] = read
	end
	return read
end
-- An item that does not stack (gear, bags). Before its data loads: weapons and armor, which never stack.
function Planner.IsSingleItem(itemID, classID)
	local maxStack = select(8, C_Item.GetItemInfo(itemID))
	if maxStack then return maxStack <= 1 end
	classID = classID or select(6, C_Item.GetItemInfoInstant(itemID))
	return classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor
end

-- How many crafts of a recipe sell at AH: the player's count, else the default for items that do not stack (gear, bags)
-- or for items that stack. math.huge for All. Also returns the default.
function Planner.AuctionSalesCount(recipe)
	local settings = ForeverPlannerDB.settings
	local default = Planner.IsSingleItem(recipe.itemID) and settings.auctionSalesGear or settings.auctionSalesStackable
	local count = ForeverPlannerDB.auctionSalesByRecipe[recipe.spellID] or default
	return count < 0 and math.huge or count, default < 0 and math.huge or default
end

-- A change of any AH count or another setting of the settings panel: caches keyed on settings read the version. Your
-- saved path keeps its recipes; Switch to better path shows what the change would gain.
function Planner.AuctionCountsChanged()
	ForeverPlannerDB.auctionCountsVersion = (ForeverPlannerDB.auctionCountsVersion or 0) + 1
end

-- What one craft sells for on average when the path makes this many: the first auctionCount at AH, the rest the rest
-- way (a vendor, or disenchanted when that pays more). Without crafts all fit in the AH count, unless that is none.
local function averageSale(read, crafts)
	if read.sellsTo ~= "ah" then return read.sale end
	if read.auctionCount == 0 then return read.restValue or 0 end
	if not crafts or crafts <= read.auctionCount then return read.auctionNet end
	return (read.auctionCount * read.auctionNet + (crafts - read.auctionCount) * (read.restValue or 0)) / crafts
end

local function recipeRead(recipe, context, reads)
	local read = reads.recipes[recipe]
	if not read then
		local auctionCount = math.max(0, Planner.AuctionSalesCount(recipe) - Planner.HeldCrafts(recipe.itemID))
		local sale, sellsTo, auctionNet, vendorSell, _, restValue, restWay = Planner.SaleValue(recipe.itemID, nil, auctionCount)
		read = { sale = sale or 0, sellsTo = sellsTo, auctionNet = auctionNet, vendorSell = vendorSell, restValue = restValue, restWay = restWay,
			learnCost = learnCost(recipe, context),
			toolCost = toolCost(recipe, context), itemID = recipe.itemID, isNeverListed = not auctionNet and Planner.AuctionListingState(recipe.itemID) == "never",
			isKnown = isRecipeKnown(recipe, context), auctionCount = auctionCount }
		reads.recipes[recipe] = read
	end
	return read
end

-- One reagent's cost: what you own counts at what you paid or what it sells for (ownedValue), what you buy at the
-- cheaper of the AH and a vendor.
-- usage: how many the last path used; past what you own the rest is bought. Nil when a price is missing.
local function unitCost(read, itemID, usage)
	if read.have == 0 then return read.buyPrice or nil end
	local used = usage and usage[itemID] or 0
	if used <= read.have then return read.ownValue end
	if not read.buyPrice then return nil end
	return (read.have * read.ownValue + (used - read.have) * read.buyPrice) / used
end

-- One craft in money: { reagents, sale, sellsTo, auctionNet, vendorSell, restValue, restWay, auctionCount, net, unpriced, isGuess }. net is reagents
-- minus the average sale over the crafts; below 0 it is a profit. reagents: the recipe's own or a variant's.
local function recipeMoney(reagents, costOf, read, crafts)
	local money = { reagents = 0 }
	for _, reagent in ipairs(reagents) do
		local cost = costOf[reagent.itemID]
		if cost then money.reagents = money.reagents + cost * reagent.count
		elseif not money.unpriced then money.unpriced = reagent end
	end
	-- The never-listed guess depends on these reagents, so it is priced here, not in the cached read.
	if read.isNeverListed and not money.unpriced then
		local guess = { auctionCount = read.auctionCount }
		guess.sale, guess.sellsTo, guess.auctionNet, guess.vendorSell, money.isGuess, guess.restValue, guess.restWay =
			Planner.SaleValue(read.itemID, money.reagents, read.auctionCount)
		guess.sale = guess.sale or 0
		read = guess
	end
	money.sale, money.sellsTo, money.auctionNet, money.vendorSell = averageSale(read, crafts), read.sellsTo, read.auctionNet, read.vendorSell
	money.restValue, money.restWay = read.restValue, read.restWay
	money.auctionCount = read.auctionCount
	money.net = money.reagents - money.sale
	return money
end

-- A spike counts only at 1g or more over usual in all, so a cheap reagent or pattern never warns or moves the path.
local spikeFloor = 10000

-- A candidate with a price spike (Planner.PriceSpikeUsual) on points crafts, like PathPriceSpikes: an AH reagent you
-- hold none of (a vendor caps its own), or its AH crafts' sale over the rest way at usual.
local function hasPriceSpike(candidate, context, reads, points)
	for _, reagent in ipairs(candidate.reagents) do
		local price, where = Planner.BuyPrice(reagent.itemID, reagent.vendor, reagent.vendorPrice)
		local usual = where == "ah" and not reagent.vendor and reagentRead(reagent, context, reads).have == 0
			and Planner.PriceSpikeUsual(reagent.itemID, Planner.ItemAuctionPrice(reagent.itemID))
		if usual and (price - usual) * reagent.count * points >= spikeFloor then return true end
	end
	local read = recipeRead(candidate.recipe, context, reads)
	if read.sellsTo ~= "ah" or (read.auctionCount or 0) == 0 then return false end
	local now = Planner.ItemAuctionPrice(candidate.recipe.itemID)
	local usual = now and Planner.PriceSpikeUsual(candidate.recipe.itemID, now)
	local keep = 1 - Planner.auctionCut
	local gap = usual and now * keep - math.max(usual * keep, read.restValue or 0)
	return gap ~= nil and gap * math.min(read.auctionCount, points) >= spikeFloor
end

-- The guide's own recipe wins a tie: other recipes cost this much more per point.
local tieBreak = 0.01

----------------------------------------------------------------------------------------------------
-- Reagents you make yourself: a recipe whose reagent another recipe makes gets variants that make it. In the same
-- profession those crafts give points too; for another profession only the price counts.
----------------------------------------------------------------------------------------------------
-- A profession's skill line by its name, from the route data.
function Planner.ProfessionSkillLine(name)
	for _, route in pairs(Planner.routes) do
		if route.name == name then return route.skillLine end
	end
end

-- How you could make a reagent, or nil: { itemID, name, count, recipe, profession, isSame, isKnown, learnCost, minPoint }.
-- The recipe must be known or learnable, at its learn skill or more; another profession's pattern counts once. A
-- reagent you buy instead (context.boughtReagents, the Craft row's switch) has none, unless isBoughtIgnored.
local function makerFor(reagent, context, isBoughtIgnored)
	local makers = makersOf(reagent.itemID)
	if not makers then return nil end
	if not isBoughtIgnored and context.boughtReagents and context.boughtReagents[reagent.itemID] then return nil end
	for _, maker in ipairs(makers) do
		local recipe, isSame = maker.recipe, maker.profession == context.route.name
		local other = not isSame and context.professions and context.professions[maker.profession]
		if Planner.IsRecipePlannable(recipe) and (isSame or (other and other.rank >= learnSkill(recipe))) and not isOutOfReach(recipe, context) then
			local isKnown = context.knownRecipes[recipe.spellID] or (recipe.learn == "known" and (isSame and context.professionMax or other.max) > 0) or false
			local cost = isKnown and 0 or learnCost(recipe, context)
			if cost then
				return { itemID = reagent.itemID, name = reagent.name, count = reagent.count, recipe = recipe, profession = maker.profession,
					isSame = isSame, isKnown = isKnown, learnCost = cost, minPoint = isSame and (recipe.learnSkill or recipe.colors.orange) or nil }
			end
		end
	end
end

-- The Craft rows' switches: each reagent your steps make (isOn), then each one you buy instead that a step takes and
-- you could make. { make, isOn } each; ProfessionsTab adds saving, what making saves on your path.
function Planner.MakeSwitches(steps, boughtReagents, context)
	local switches, isListed = {}, {}
	for _, step in ipairs(steps) do
		for _, make in ipairs(step.makes or {}) do
			if not isListed[make.itemID] then
				isListed[make.itemID] = true
				switches[#switches + 1] = { make = make, isOn = true }
			end
		end
	end
	for _, step in ipairs(steps) do
		for _, reagent in ipairs(step.source and step.source.reagents or {}) do
			local make = boughtReagents and boughtReagents[reagent.itemID] and not isListed[reagent.itemID] and makerFor(reagent, context, true)
			if make then
				isListed[reagent.itemID] = true
				switches[#switches + 1] = { make = make, isOn = false }
			end
		end
	end
	return switches
end

-- The mixes of made and bought reagents of a recipe: each set of the reagents you can make and that may pay
-- (isWorth), from the first two. A reagent your path makes (kept: maker spell id set) is always one, past the two too.
local makesLimit = 2
local function makeChoices(recipe, context, isWorth, kept)
	local makes = {}
	for _, reagent in ipairs(recipe.reagents) do
		local make = (#makes < makesLimit or kept) and makerFor(reagent, context)
		local isKept = make and kept and kept[make.recipe.spellID]
		if make and (isKept or (#makes < makesLimit and isWorth(make, reagent))) then makes[#makes + 1] = make end
	end
	local choices = {}
	for mask = 1, 2 ^ #makes - 1 do
		local chosen = {}
		for bit = 1, #makes do
			if math.floor(mask / 2 ^ (bit - 1)) % 2 == 1 then chosen[#chosen + 1] = makes[bit] end
		end
		choices[#choices + 1] = chosen
	end
	return choices
end

-- A variant's reagents: the recipe's own, each made one swapped for its recipe's reagents times its count, merged by
-- item. forName: the made item a reagent is for, for the panel.
local function variantReagents(recipe, chosen)
	local madeBy, list, byItem = {}, {}, {}
	for _, make in ipairs(chosen) do madeBy[make.itemID] = make end
	local function add(reagent, count, forName)
		local entry = byItem[reagent.itemID]
		if entry then
			entry.count = entry.count + count
			return
		end
		entry = { itemID = reagent.itemID, name = reagent.name, count = count, vendorPrice = reagent.vendorPrice, vendor = reagent.vendor, forName = forName }
		byItem[reagent.itemID] = entry
		list[#list + 1] = entry
	end
	for _, reagent in ipairs(recipe.reagents) do
		local make = madeBy[reagent.itemID]
		if make then
			for _, inner in ipairs(make.recipe.reagents) do add(inner, inner.count * make.count, make.name) end
		else
			add(reagent, reagent.count, nil)
		end
	end
	return list
end

-- "Heavy Armor Kit, Elixir of Giant Growth": what a step or option makes for itself.
function Planner.MakesText(makes)
	local names = {}
	for _, make in ipairs(makes or {}) do names[#names + 1] = make.name end
	return table.concat(names, ", ")
end

-- A step's name with what it makes for itself: "Forceful Heavy Armor Kit + your Heavy Armor Kit".
function Planner.StepTitle(step)
	if not step.makes then return step.recipe end
	return step.recipe .. " + your " .. Planner.MakesText(step.makes)
end

-- The key that tells a step's recipe and variant apart: the spell id, plus "+id+id" of what it makes.
function Planner.PathStepKey(step)
	return step.makesKey and (step.spellID .. step.makesKey) or step.spellID
end

-- What every path of one route and skill shares, kept in the reads: the guide's steps, the recipes by spell, the
-- first pass's candidates and per point the priced ones. Returns { context, reads, startSkill, target }.
local candidatesFor
local function newPlanner(context)
	local route = context.route
	local planner = { context = context, reads = pathReadsOf(context), startSkill = math.max(context.skill, route.steps[1].from),
		target = math.min(context.goal or math.huge, route.steps[#route.steps].to), secondCost = context.secondCost or 0, stepCost = context.stepCost or 0 }
	local reads, startSkill, target = planner.reads, planner.startSkill, planner.target
	if not reads.guideAt then
		reads.recipeBySpell, reads.guideAt, reads.guideSpellAt, reads.guideSpells = {}, {}, {}, {}
		for _, recipe in ipairs(context.recipes) do reads.recipeBySpell[recipe.spellID] = recipe end
		for _, step in ipairs(route.steps) do
			reads.guideSpells[step.spellID] = true
			for point = step.from, step.to - 1 do reads.guideAt[point], reads.guideSpellAt[point] = step, step.spellID end
		end
	end
	-- Per recipe its crafts and tie breaks summed by point (trackOf), and crafts by recipe colors and range.
	reads.tracks, reads.craftsFor = reads.tracks or {}, reads.craftsFor or {}
	if not reads.firstCandidates then candidatesFor(planner, nil) end
	local first = reads.firstCandidates
	-- Per point the usable candidates with a price in the first pass, in recipe order, each recipe's variants after it.
	if not reads.pricedAt then
		local pricedAt = {}
		for index, candidate in ipairs(first.candidates) do
			local colors = candidate.recipe.colors
			if candidate.isUsable and candidate.isPriced then
				for point = math.max(candidate.minPoint, startSkill), math.min(colors.gray, target) - 1 do
					local priced = pricedAt[point]
					if not priced then
						priced = {}
						pricedAt[point] = priced
					end
					priced[#priced + 1] = index
				end
			end
		end
		-- With "Recipes with a price spike" skipped, a spiked recipe is used only where no other is left; then a craft
		-- over the max cost only where no recipe costs less, and 25 crafts for 2 points is no plan anyone follows: below
		-- the minimum chance a recipe is used only where no recipe has more.
		local settings = ForeverPlannerDB.settings
		local minSkillUpChance, maxCraftCost = settings.minSkillUpChance, settings.maxCraftCost
		local isOverCost, hasOverCost, hasSpiked = {}, false, false
		reads.spiked = {}
		for index, candidate in ipairs(first.candidates) do
			if maxCraftCost >= 0 and candidate.money.reagents > maxCraftCost then isOverCost[index], hasOverCost = true, true end
			if settings.skipPriceSpikes and candidate.isUsable and candidate.isPriced then
				local points = math.max(1, math.min(candidate.recipe.colors.gray, target) - math.max(candidate.minPoint, startSkill))
				if hasPriceSpike(candidate, planner.context, reads, points) then reads.spiked[index], hasSpiked = true, true end
			end
		end
		for point, priced in pairs(pricedAt) do
			if hasSpiked then
				local keptCount = 0
				for position = 1, #priced do
					if not reads.spiked[priced[position]] then
						keptCount = keptCount + 1
						priced[keptCount] = priced[position]
					end
				end
				if keptCount > 0 then
					for position = #priced, keptCount + 1, -1 do priced[position] = nil end
				end
			end
			if hasOverCost then
				local cheapCount = 0
				for position = 1, #priced do
					if not isOverCost[priced[position]] then
						cheapCount = cheapCount + 1
						priced[cheapCount] = priced[position]
					end
				end
				if cheapCount > 0 then
					for position = #priced, cheapCount + 1, -1 do priced[position] = nil end
				end
			end
			local likelyCount = 0
			for position = 1, #priced do
				local candidate = first.candidates[priced[position]]
				local colors = candidate.recipe.colors
				local chance = candidate.extras and Planner.PointsWithExtras(colors, point, candidate.extras) or Planner.PointsPerCraft(colors, point)
				if chance and chance >= minSkillUpChance then
					likelyCount = likelyCount + 1
					priced[likelyCount] = priced[position]
				end
			end
			if likelyCount > 0 then
				for position = #priced, likelyCount + 1, -1 do priced[position] = nil end
			end
		end
		reads.pricedAt = pricedAt
		-- The last point at which each recipe (all its variants) is priced or the guide's: a lock past it ends in a root (walk).
		local lastPricedOf, groupOf = {}, first.groupOf
		for point, priced in pairs(pricedAt) do
			for position = 1, #priced do
				local group = groupOf[priced[position]]
				if point > (lastPricedOf[group] or -1) then lastPricedOf[group] = point end
			end
		end
		for point, step in pairs(reads.guideAt) do
			local index = first.candidateBySpell[step.spellID]
			local group = index and groupOf[index]
			if group and point > (lastPricedOf[group] or -1) then lastPricedOf[group] = point end
		end
		reads.lastPricedOf = lastPricedOf
	end
	return planner
end

local noReagents, noneUsable, huge = {}, {}, math.huge

-- What one craft sells for past its AH count: a vendor or disenchanting, or its one price when it does not go to AH.
local function restSale(money) return money.sellsTo == "ah" and money.restValue or money.sellsTo ~= "ah" and money.sale or 0 end

-- One craft's time in seconds, with the reagents it makes for itself.
local function secondsPerCraft(recipe, makes)
	local seconds = Planner.CraftSeconds(recipe)
	for _, make in ipairs(makes or noReagents) do seconds = seconds + make.count * Planner.CraftSeconds(make.recipe) end
	return seconds
end

-- The candidates of a pass by number: { recipe, reagents, key, group, money, learnCost, baseLearn, isKnown, isPriced,
-- isUsable, minPoint }, a recipe's variants after it. A later pass fills only changed ones, on first use.
function candidatesFor(planner, usage, craftsBySpell)
	local context, reads, startSkill, target = planner.context, planner.reads, planner.startSkill, planner.target
	local first = reads.firstCandidates
	if first and usage then
		local costOf, isOverused = setmetatable({}, { __index = first.costOf }), {}
		for itemID, used in pairs(usage) do
			local read = reads.reagents[itemID]
			if read.have > 0 and used > read.have then
				costOf[itemID], isOverused[itemID] = unitCost(read, itemID, usage) or false, true
			end
		end
		local isChanged = setmetatable({}, { __index = function(set, index)
			local candidate, isChanged = first.candidates[index], false
			if candidate then
				isChanged = craftsBySpell[candidate.recipe.spellID] ~= nil
				for _, reagent in ipairs(isChanged and noReagents or candidate.reagents) do
					if isOverused[reagent.itemID] then
						isChanged = true
						break
					end
				end
			end
			rawset(set, index, isChanged)
			return isChanged
		end })
		-- A changed candidate reads its other fields from the first pass's.
		local candidates = setmetatable({}, { __index = function(list, index)
			local candidate = first.candidates[index]
			if candidate and isChanged[index] then
				local recipe = candidate.recipe
				local money = recipeMoney(candidate.reagents, costOf, recipeRead(recipe, context, reads), craftsBySpell[recipe.spellID])
				candidate = setmetatable({ money = money, isPriced = not money.unpriced and candidate.learnCost ~= nil }, { __index = candidate })
			end
			if candidate then rawset(list, index, candidate) end
			return candidate
		end })
		return candidates, isChanged
	end
	if first then return first.candidates end
	local costOf, candidates, candidateBySpell, candidateAt, candidateByKey, groupOf = {}, {}, {}, {}, {}, {}
	local function priceReagents(reagents)
		for _, reagent in ipairs(reagents) do
			if costOf[reagent.itemID] == nil then
				costOf[reagent.itemID] = unitCost(reagentRead(reagent, context, reads), reagent.itemID, nil) or false
			end
		end
	end
	-- Making a reagent may pay when it costs less than buying it, or when its crafts give points for less. Else no
	-- variant makes it: there are many (every leather), and each costs path time.
	local function isWorthMaking(recipe, money, make, reagent)
		priceReagents(make.recipe.reagents)
		priceReagents({ reagent })
		local makeCost = 0
		for _, inner in ipairs(make.recipe.reagents) do
			if not costOf[inner.itemID] then return false end
			makeCost = makeCost + costOf[inner.itemID] * inner.count
		end
		local buyCost = costOf[reagent.itemID]
		if not buyCost or makeCost < buyCost then return true end
		if not make.isSame or money.unpriced then return false end
		local first = math.max(recipe.learnSkill or recipe.colors.orange, make.minPoint, startSkill)
		local makerPoints, recipePoints = Planner.PointsPerCraft(make.recipe.colors, first), Planner.PointsPerCraft(recipe.colors, first)
		if not (makerPoints and recipePoints) then return false end
		local makeTime = planner.secondCost * Planner.CraftSeconds(make.recipe)
		return (makeCost - buyCost + makeTime) / makerPoints
			< (money.reagents - restSale(money) + planner.secondCost * secondsPerCraft(recipe)) / recipePoints
	end
	local function add(candidate, group)
		candidates[#candidates + 1] = candidate
		candidate.group = group or #candidates
		candidateByKey[candidate.key] = #candidates
		groupOf[#candidates] = candidate.group
		return #candidates
	end
	for recipeIndex, recipe in ipairs(context.recipes) do
		local colors = recipe.colors
		local learnAt = recipe.learnSkill or colors.orange
		local isUsable = colors.gray > startSkill and learnAt < target and Planner.IsRecipePlannable(recipe) and not isOutOfReach(recipe, context)
		-- A guide recipe stands in for points without a priced one, unless the player blocked it.
		-- A recipe your saved path uses stays there when a setting leaves it out, so it is kept for its locks only.
		local isStandIn = reads.guideSpells[recipe.spellID] or (context.keptSpells and context.keptSpells[recipe.spellID])
		if isUsable or (isStandIn and not ForeverPlannerDB.blockedRecipes[recipe.spellID]) then
			priceReagents(recipe.reagents)
			local read = recipeRead(recipe, context, reads)
			local money = recipeMoney(recipe.reagents, costOf, read)
			-- The walk pays the tool on each recipe's run, like its pattern (a check per run start against the plan's
			-- tools cost the AH visit too much); planSteps counts it once per path. toolCost false: no price.
			local learnAndTool = read.learnCost and read.toolCost and read.learnCost + read.toolCost
			local candidate = { recipe = recipe, reagents = recipe.reagents, key = recipe.spellID, money = money, learnCost = learnAndTool,
				toolCost = read.toolCost or false, baseLearn = read.learnCost, isKnown = read.isKnown, minPoint = learnAt }
			candidate.isPriced = not money.unpriced and candidate.learnCost ~= nil
			candidate.isUsable = isUsable
			local baseIndex = add(candidate)
			candidateBySpell[recipe.spellID] = baseIndex
			candidateAt[recipeIndex] = baseIndex
			-- Its variants that make reagents: only priced ones, and only where they can make a point. A reagent your path
			-- makes stays a choice when buying gets cheaper, so its lock keeps what you bought the reagents for.
			local function isWorth(make, reagent) return isWorthMaking(recipe, money, make, reagent) end
			local kept = context.keptMakes and context.keptMakes[recipe.spellID]
			for _, chosen in ipairs(isUsable and makeChoices(recipe, context, isWorth, kept) or {}) do
				local reagents = variantReagents(recipe, chosen)
				priceReagents(reagents)
				local variantMoney = recipeMoney(reagents, costOf, read)
				local makesLearn, minPoint, extras, spells = 0, learnAt, nil, {}
				for _, make in ipairs(chosen) do
					makesLearn = makesLearn + make.learnCost
					spells[#spells + 1] = make.recipe.spellID
					if make.isSame then
						minPoint = math.max(minPoint, make.minPoint)
						extras = extras or {}
						extras[#extras + 1] = { colors = make.recipe.colors, count = make.count, spellID = make.recipe.spellID }
					end
				end
				table.sort(spells)
				local variant = { recipe = recipe, reagents = reagents, makes = chosen, makesKey = "+" .. table.concat(spells, "+"), extras = extras,
					money = variantMoney, baseLearn = read.learnCost, learnCost = learnAndTool and learnAndTool + makesLearn,
					toolCost = read.toolCost or false, isKnown = read.isKnown,
					minPoint = minPoint }
				variant.key = recipe.spellID .. variant.makesKey
				variant.isPriced = not variantMoney.unpriced and variant.learnCost ~= nil
				variant.isUsable = variant.isPriced and minPoint < math.min(colors.gray, target)
				if variant.isUsable then add(variant, baseIndex) end
			end
		end
	end
	reads.firstCandidates = { costOf = costOf, candidates = candidates, candidateBySpell = candidateBySpell, candidateAt = candidateAt,
		candidateByKey = candidateByKey, groupOf = groupOf }
	return candidates
end

-- A lock's candidate: its variant when it is still one, else its recipe's own.
local function lockIndex(reads, lock)
	local first = reads.firstCandidates
	return lock.makesKey and first.candidateByKey[lock.spellID .. lock.makesKey] or first.candidateBySpell[lock.spellID]
end

-- The lock of each point: a locked step whose recipe is in the recipes and not blacklisted. A later lock wins.
-- A step whose end you set (autoTo) also stops its recipe at that end: lockAt.stops[point] is that step, at its end.
-- A lock with isOnlyRun is its recipe's one run: no point before it uses the recipe (lockAt.onlyRun).
local function lockMap(planner, lockedSteps)
	local lockAt, recipeBySpell, stops, lastLockedOf = {}, planner.reads.recipeBySpell, {}, {}
	for _, locked in ipairs(lockedSteps or {}) do
		if recipeBySpell[locked.spellID] and not ForeverPlannerDB.blockedRecipes[locked.spellID] then
			for point = math.max(locked.from, planner.startSkill), locked.to - 1 do lockAt[point] = locked end
			local lockedIndex = lockIndex(planner.reads, locked)
			local group = lockedIndex and planner.reads.firstCandidates.groupOf[lockedIndex]
			if group and locked.to - 1 > (lastLockedOf[group] or -1) then lastLockedOf[group] = locked.to - 1 end
			if locked.autoTo then stops[locked.to] = locked end
			local index = locked.isOnlyRun and lockIndex(planner.reads, locked)
			if index then lockAt.onlyRun = { group = planner.reads.firstCandidates.groupOf[index], from = locked.from } end
		end
	end
	lockAt.stops, lockAt.lastLockedOf = stops, lastLockedOf
	return lockAt
end

-- The last points of the path that are all locked: where they start, and their runs ({ from, to, lock }). Each can only
-- use its lock's recipe whatever the costs before, so the plan stops at the first one and the rest follows the locks.
local function lockedTail(planner, lockAt)
	local reads, reversed, point = planner.reads, {}, planner.target - 1
	while point >= planner.startSkill do
		local lock = lockAt[point]
		if not (lock and lockIndex(reads, lock)) then break end
		local run = reversed[#reversed]
		if run and run.lock == lock then run.from = point else reversed[#reversed + 1] = { from = point, to = point + 1, lock = lock } end
		point = point - 1
	end
	local runs = {}
	for index = #reversed, 1, -1 do runs[#runs + 1] = reversed[index] end
	return point + 1, runs
end

-- A candidate's crafts (1 / skill-up chance; 0.4 points per craft where gray) and tie breaks summed up to each point,
-- so a run's crafts are one subtraction. Kept per candidate key for the paths that share the reads.
local function fillTrack(planner, candidate, track, point)
	local recipe, extras = candidate.recipe, candidate.extras
	local crafts, ties, guideSpellAt, colors, spellID = track.crafts, track.ties, planner.reads.guideSpellAt, recipe.colors, recipe.spellID
	local isGuideCandidate = not candidate.makes
	for x = track.filledTo, point - 1 do
		local points = Planner.PointsPerCraft(colors, x)
		if points and extras then points = Planner.PointsWithExtras(colors, x, extras) end
		crafts[x + 1] = crafts[x] + 1 / (points or 0.4)
		ties[x + 1] = ties[x] + ((isGuideCandidate and guideSpellAt[x] == spellID) and 0 or tieBreak)
	end
	track.filledTo = point
end
local function trackOf(planner, candidate, point)
	local track = planner.reads.tracks[candidate.key]
	if not track or point < track.first then
		track = { first = point, filledTo = point, crafts = { [point] = 0 }, ties = { [point] = 0 } }
		planner.reads.tracks[candidate.key] = track
		fillTrack(planner, candidate, track, math.min(math.max(candidate.recipe.colors.gray, point + 1), planner.target))
	end
	return track
end

-- A run of one candidate: the points in a row it can make. It costs its learn cost and stepCost once, perCraft for its
-- first firstCount crafts (sold at AH, or needed by a later step), perLaterCraft after that. Its first points wait in a
-- cheapest-first queue.
local function newRun(planner, candidate, point)
	local run = { candidate = candidate, track = trackOf(planner, candidate, point), head = 1, tail = 0, starts = {}, befores = {},
		values = {}, nextLater = point, laterBest = math.huge, perCraft = 0, perLaterCraft = 0, firstCount = math.huge, learn = 0 }
	if candidate.isPriced then
		local money = candidate.money
		local spent = money.reagents + planner.secondCost * secondsPerCraft(candidate.recipe, candidate.makes)
		run.perLaterCraft, run.learn = spent - restSale(money), candidate.learnCost + planner.stepCost
		run.perCraft = run.perLaterCraft
		if money.sellsTo == "ah" then run.perCraft, run.firstCount = spent - money.auctionNet, money.auctionCount end
		-- The first crafts a later step uses (laterNeeds): what it would make itself is made anyway, for free here. The walk
		-- knows one price change per run, so the crafts past the need count at the rest value, not at AH.
		local need = candidate.need
		if need then
			run.firstCount, run.learn = need.crafts, need.madeShare > 0 and 0 or candidate.learnCost
			-- One it buys: what making costs more than buying, plus its time.
			run.perCraft = (1 - need.madeShare) * (money.reagents - need.buyPrice + planner.secondCost * Planner.CraftSeconds(candidate.recipe))
		end
	end
	return run
end

-- Plans kept per point: the cheapest few, each with another last recipe. 3 lose about 1% of the reagent spend to an
-- exhaustive search; more cost time for almost nothing.
local plansKept = 3

-- A plan up to a point: { cost, index, point, start, before, used (its candidates, through __index to the plan
-- before) }. A walk's state: per point the plans kept (plansAt), what forced each point, and the open runs.
local function newWalk(planner)
	local start = planner.startSkill
	return { point = start, plansAt = { [start] = { { cost = 0, index = 0, point = start, used = {} } } }, kinds = {}, runs = {} }
end

-- Plans the points from walkState.point up to walkEnd, or to a point without any recipe (walkState.lastPoint is the one
-- before it). A run's cost is exact past its AH count too, so the path costs what PathCost says.
local function walk(planner, walkState, candidates, lockAt, walkEnd, snapshotAt)
	local reads = planner.reads
	local candidateBySpell, guideAt, pricedAt = reads.firstCandidates.candidateBySpell, reads.guideAt, reads.pricedAt
	local groupOf, lastPricedOf = reads.firstCandidates.groupOf, reads.lastPricedOf
	local plansAt, kinds, runs = walkState.plansAt, walkState.kinds, walkState.runs
	-- A run can start only after a plan that never used its recipe (any variant), so a recipe makes one run and its AH
	-- count counts once. The plan a run of this candidate can start after at this point: the cheapest kept one.
	local function before(index, group, at)
		local plans, isForced = plansAt[at], kinds[at]
		for position = 1, #plans do
			local plan = plans[position]
			if isForced and plan.index ~= index or not isForced and not plan.used[group] then return plan end
		end
	end
	local active, keptCosts, keptIndexes, keptStarts, keptBefores = {}, {}, {}, {}, {}
	local isFirstPass = candidates == reads.firstCandidates.candidates and not walkState.needs
	local point = walkState.point
	while point < walkEnd do
		if snapshotAt and snapshotAt[point] then
			local kept = {}
			for index, run in pairs(runs) do
				local copy = {}
				for key, value in pairs(run) do copy[key] = value end
				copy.starts, copy.befores, copy.values, copy.head, copy.tail = {}, {}, {}, 1, run.tail - run.head + 1
				for position = run.head, run.tail do
					local to = position - run.head + 1
					copy.starts[to], copy.befores[to], copy.values[to] = run.starts[position], run.befores[position], run.values[position]
				end
				kept[index] = copy
			end
			walkState.snapshots[point] = kept
		end
		-- The recipes the point can use: a locked step's, the guide's when its prices are missing or no recipe has a
		-- price here, else every priced one.
		local forcedIndex, forcedKind
		local lock = lockAt[point]
		if lock then
			forcedIndex, forcedKind = lockIndex(reads, lock), "locked"
		else
			local guideIndex = guideAt[point] and candidateBySpell[guideAt[point].spellID]
			if guideIndex and not candidates[guideIndex].isPriced then forcedIndex, forcedKind = guideIndex, "fallback" end
		end
		local activeCount, pointActive = 0, active
		if forcedIndex then
			active[1], activeCount = forcedIndex, 1
		elseif isFirstPass then
			-- The first pass's candidates are the ones pricedAt lists: all have a price.
			pointActive = pricedAt[point] or noneUsable
			activeCount = #pointActive
		else
			local isListed = {}
			for _, index in ipairs(pricedAt[point] or noneUsable) do
				if candidates[index].isPriced then
					activeCount = activeCount + 1
					active[activeCount], isListed[index] = index, true
				end
			end
			-- A craft a later step needs is made anyway: every point it can give counts, also one no setting would take.
			for _, index in ipairs(walkState.needs and walkState.needs.indexes or noneUsable) do
				local candidate = candidates[index]
				if not isListed[index] and candidate.isPriced and point >= candidate.minPoint and point < candidate.recipe.colors.gray then
					activeCount = activeCount + 1
					active[activeCount] = index
				end
			end
			if activeCount == 0 and guideAt[point] and candidateBySpell[guideAt[point].spellID] then
				forcedIndex, forcedKind, activeCount, pointActive = candidateBySpell[guideAt[point].spellID], "fallback", 1, active
				active[1] = forcedIndex
			end
		end
		-- No recipe at all for this point (a gap in the guide): the path ends before it.
		if activeCount == 0 then
			walkState.lastPoint = point - 1
			break
		end
		-- A step whose end you set stops its recipe there: no run of it goes on past your end (the path
		-- carried the run on and undid a shorter end).
		local stopLock = not forcedIndex and lockAt.stops and lockAt.stops[point]
		local stopIndex = stopLock and lockIndex(reads, stopLock)
		local onlyRun = not forcedIndex and lockAt.onlyRun
		if stopIndex or (onlyRun and point < onlyRun.from) then
			local stopGroup, onlyGroup, filtered = stopIndex and groupOf[stopIndex], onlyRun and point < onlyRun.from and onlyRun.group, {}
			for position = 1, activeCount do
				local index = pointActive[position]
				if groupOf[index] ~= stopGroup and groupOf[index] ~= onlyGroup then filtered[#filtered + 1] = index end
			end
			-- No other recipe here (the others are past the max craft cost or under the chance): the stopped one goes
			-- on. An end here would drop the rest of the path.
			if #filtered > 0 then pointActive, activeCount = filtered, #filtered end
		end
		kinds[point] = forcedKind or false
		local nextRuns, kept = {}, 0
		local firstPlan, isForcedPoint = plansAt[point][1], kinds[point]
		local firstIndex, firstUsed = firstPlan.index, firstPlan.used
		for position = 1, activeCount do
			local index = pointActive[position]
			local run = runs[index] or newRun(planner, candidates[index], point)
			nextRuns[index] = run
			local track = run.track
			if track.filledTo <= point then fillTrack(planner, run.candidate, track, point + 1) end
			local crafts, ties = track.crafts, track.ties
			local starts, befores, values, head, tail = run.starts, run.befores, run.values, run.head, run.tail
			local learn, perCraft, group = run.learn, run.perCraft, groupOf[index]
			-- This point as the run's first one.
			local prior = firstPlan
			if isForcedPoint and firstIndex == index or not isForcedPoint and firstUsed[group] then prior = before(index, group, point) end
			if prior then
				local value = prior.cost + learn - perCraft * crafts[point] - ties[point]
				while tail >= head and values[tail] >= value do tail = tail - 1 end
				tail = tail + 1
				starts[tail], befores[tail], values[tail] = point, prior, value
			end
			-- First points from which the crafts up to here pass firstCount: their later crafts count at perLaterCraft.
			-- Without a limit (math.huge) none does; at later = point + 1 the difference is 0.
			local craftsEnd, later = crafts[point + 1], run.nextLater
			if craftsEnd - crafts[later] > run.firstCount then
				local firstCount, perLaterCraft = run.firstCount, run.perLaterCraft
				while later <= point and craftsEnd - crafts[later] > firstCount do
					local laterPrior = plansAt[later][1]
					local isForcedLater = kinds[later]
					if isForcedLater and laterPrior.index == index or not isForcedLater and laterPrior.used[group] then laterPrior = before(index, group, later) end
					if laterPrior then
						local value = laterPrior.cost + learn - perLaterCraft * crafts[later] - ties[later]
						if value < run.laterBest then run.laterBest, run.laterStart, run.laterBefore = value, later, laterPrior end
					end
					later = later + 1
				end
				run.nextLater = later
				while head <= tail and starts[head] < later do head = head + 1 end
			end
			run.head, run.tail = head, tail
			local tieEnd, cost, isQueued = ties[point + 1], huge, false
			if head <= tail then cost, isQueued = values[head] + perCraft * craftsEnd + tieEnd, true end
			local laterStart = run.laterStart
			if laterStart then
				local laterCost = run.laterBest + run.perLaterCraft * craftsEnd + (perCraft - run.perLaterCraft) * run.firstCount + tieEnd
				if laterCost < cost then cost, isQueued = laterCost, false end
			end
			-- Kept when among the cheapest; points are looked at in candidate order, so a tie keeps the first candidate.
			if (isQueued or laterStart) and (kept < plansKept or cost < keptCosts[kept]) then
				local runStart, runBefore = laterStart, run.laterBefore
				if isQueued then runStart, runBefore = starts[head], befores[head] end
				local slot = kept < plansKept and kept + 1 or kept
				kept = slot
				while slot > 1 and keptCosts[slot - 1] > cost do
					keptCosts[slot], keptIndexes[slot], keptStarts[slot], keptBefores[slot] = keptCosts[slot - 1], keptIndexes[slot - 1], keptStarts[slot - 1],
						keptBefores[slot - 1]
					slot = slot - 1
				end
				keptCosts[slot], keptIndexes[slot], keptStarts[slot], keptBefores[slot] = cost, index, runStart, runBefore
			end
		end
		if kept == 0 then
			walkState.lastPoint = point - 1
			break
		end
		local plans = {}
		for slot = 1, kept do
			local runBefore = keptBefores[slot]
			plans[slot] = { cost = keptCosts[slot], index = keptIndexes[slot], point = point + 1, start = keptStarts[slot], before = runBefore,
				used = setmetatable({ [groupOf[keptIndexes[slot]]] = true }, { __index = runBefore.used }) }
		end
		-- A root: the one plan after a lock's last point, when its recipe can never be used again. No later point
		-- reads a cost from before it, so it counts from 0, and paths with other locks before it walk the same from here.
		if forcedKind == "locked" and kept == 1 then
			local group = groupOf[keptIndexes[1]]
			if not (walkState.needs and walkState.needs.byIndex[group]) and point >= (lastPricedOf[group] or -1) and point >= (lockAt.lastLockedOf[group] or -1) then plans[1].cost, plans[1].isRoot = 0, true end
		end
		runs = nextRuns
		plansAt[point + 1] = plans
		point = point + 1
	end
	walkState.point, walkState.runs = point, runs
end

-- The steps of a walked plan: one step per run of points with the same recipe, then the locked tail's runs.
local function planSteps(planner, walkState, candidates, tailStart, tailRuns)
	local reads, startSkill = planner.reads, planner.startSkill
	local guideAt, craftsFor = reads.guideAt, reads.craftsFor
	local lastPoint = walkState.lastPoint or walkState.point - 1
	local steps, stepChoices, stepKinds = {}, {}, {}
	-- A recipe's run is one step, also across a rank cap and from a lock into the free points.
	local function addRun(from, to, candidateIndex, kind)
		local step = steps[#steps]
		if step and stepChoices[#steps] == candidateIndex and (stepKinds[#steps] == "fallback") == (kind == "fallback") then
			step.to = to
		else
			local candidate = candidates[candidateIndex]
			local recipe = candidate.recipe
			steps[#steps + 1] = { from = from, to = to, recipe = recipe.name, spellID = recipe.spellID, itemID = recipe.itemID,
				colors = recipe.colors, reagents = candidate.reagents, source = recipe, money = candidate.money, candidateIndex = candidateIndex,
				learnCost = candidate.learnCost, baseLearn = candidate.baseLearn, toolCost = candidate.toolCost, isKnown = candidate.isKnown, isLocked = kind == "locked",
				isFallback = kind == "fallback", makes = candidate.makes, makesKey = candidate.makesKey, extras = candidate.extras }
			stepChoices[#steps], stepKinds[#steps] = candidateIndex, kind
		end
	end
	-- Back from the last point, run by run, cut where the kind changes: from, to, candidate and kind each, last run first.
	local runs, kinds = {}, walkState.kinds
	local lastPlans = walkState.plansAt[lastPoint + 1]
	local plan, rootFrom, rootTo = lastPlans and lastPlans[1], walkState.rootFrom, walkState.rootTo
	if rootFrom and plan == rootFrom then plan = rootTo end
	while plan and plan.index > 0 do
		local runEnd = plan.point
		for from = plan.point - 1, plan.start, -1 do
			if from == plan.start or kinds[from - 1] ~= kinds[from] then
				local size = #runs
				runs[size + 1], runs[size + 2], runs[size + 3], runs[size + 4] = from, runEnd, plan.index, kinds[from]
				runEnd = from
			end
		end
		plan = plan.before
		if rootFrom and plan == rootFrom then plan = rootTo end
	end
	for position = #runs - 3, 1, -4 do addRun(runs[position], runs[position + 1], runs[position + 2], runs[position + 3]) end
	if not walkState.lastPoint and tailStart < planner.target then
		for _, run in ipairs(tailRuns) do
			-- A goal (context.goal) ends the path: a lock past it is cut there.
			local from, to = math.max(run.from, tailStart + 1), math.min(run.to, planner.target)
			if from < to then addRun(from, to, lockIndex(reads, run.lock), "locked") end
		end
	end
	-- A recipe used again later is learned once: its later steps cost no pattern. So is what a step makes for itself.
	-- A camp tool is paid on its first step only.
	local isLearned, isToolPaid, isMadeEarlier = {}, {}, {}
	for _, step in ipairs(steps) do
		-- What an earlier step already makes gives its points there, not again in this one.
		local extras, extraKey = nil, step.spellID .. ""
		for _, extra in ipairs(step.extras or noReagents) do
			if not isMadeEarlier[extra.spellID] then
				extras = extras or {}
				extras[#extras + 1], extraKey = extra, extraKey .. "+" .. extra.spellID
			end
		end
		step.extras, isMadeEarlier[step.spellID] = extras, true
		local cacheKey = extras and extraKey or step.colors
		local craftsByRange = craftsFor[cacheKey]
		if not craftsByRange then
			craftsByRange = {}
			craftsFor[cacheKey] = craftsByRange
		end
		local rangeKey = step.from * 1000 + step.to
		local crafts = craftsByRange[rangeKey]
		if crafts == nil then
			crafts = Planner.CraftsFor(step.colors, step.from, step.to, step.extras) or false
			craftsByRange[rangeKey] = crafts
		end
		step.crafts = crafts or (guideAt[step.from] and guideAt[step.from].crafts) or 1
		local learn = step.baseLearn
		if isLearned[step.spellID] then learn = 0 end
		isLearned[step.spellID] = true
		for _, make in ipairs(step.makes or {}) do
			if learn and not isLearned[make.recipe.spellID] then learn = learn + make.learnCost end
			isLearned[make.recipe.spellID] = true
		end
		step.learnCost = learn
		local tool = Planner.CampTool(step.source)
		if tool and step.toolCost then
			if isToolPaid[tool.name] then step.toolCost = 0 end
			if step.toolCost > 0 then isToolPaid[tool.name] = true end
		end
	end
	-- The crafts each step sells at AH: a recipe's AH count goes to its first steps.
	local auctionLeft = {}
	for _, step in ipairs(steps) do
		if step.money.sellsTo == "ah" then
			local left = auctionLeft[step.spellID] or step.money.auctionCount
			step.auctionCrafts = math.min(step.crafts, left)
			auctionLeft[step.spellID] = left - step.auctionCrafts
		end
	end
	return steps
end

-- What a path's steps use of each reagent, less what an earlier step makes or, made for the step itself, you own
-- (linkSteps), and whether that is more than you own of any.
local function usageOf(planner, steps)
	local usage, isOverused = {}, false
	local function add(itemID, count) usage[itemID] = (usage[itemID] or 0) + count end
	for _, step in ipairs(steps) do
		for _, reagent in ipairs(step.reagents) do add(reagent.itemID, step.crafts * reagent.count) end
		local isMadeHere = {}
		for _, make in ipairs(step.makes or noReagents) do isMadeHere[make.itemID] = true end
		for itemID, count in pairs(step.fromPath) do
			if not isMadeHere[itemID] then add(itemID, -count) end
		end
		for _, make in ipairs(step.makes or noReagents) do
			for _, inner in ipairs(make.recipe.reagents) do add(inner.itemID, -(step.madeBefore[make.itemID] or 0) * inner.count) end
			-- The ones you own go into this step (ownedSaving), so a later step does not count them again.
			add(make.itemID, (step.madeBefore[make.itemID] or 0) - (step.fromPath[make.itemID] or 0))
		end
	end
	for itemID, used in pairs(usage) do
		local read = planner.reads.reagents[itemID]
		if read and read.have > 0 and used > read.have then isOverused = true end
	end
	return usage, isOverused
end

-- StepOptions' first pass for a lock that ends at shared.lockEnd: when it ends in a root, an earlier option whose
-- lock ended in a root with the same plan before it walked the same points from there. This option takes those
-- points, with its own root in place of the earlier one's. shared.walks keeps them by lock end and plan before.
local function walkFromRoot(planner, walkState, candidates, lockAt, walkEnd, shared)
	local lockEnd = shared.lockEnd
	walk(planner, walkState, candidates, lockAt, math.min(lockEnd, walkEnd))
	local plans = lockEnd < walkEnd and not walkState.lastPoint and walkState.plansAt[lockEnd]
	local root = plans and plans[1]
	if not (root and root.isRoot) then
		walk(planner, walkState, candidates, lockAt, walkEnd)
		return walkState
	end
	local walksBefore = shared.walks[lockEnd] or {}
	shared.walks[lockEnd] = walksBefore
	local earlier = walksBefore[root.before]
	if not earlier then
		walk(planner, walkState, candidates, lockAt, walkEnd)
		walksBefore[root.before] = { walkState = walkState, root = root }
		return walkState
	end
	local ownPlans, ownKinds, earlierState = walkState.plansAt, walkState.kinds, earlier.walkState
	return { point = earlierState.point, lastPoint = earlierState.lastPoint, rootFrom = earlier.root, rootTo = root,
		plansAt = setmetatable({}, { __index = function(_, point) return (point > lockEnd and earlierState.plansAt or ownPlans)[point] end }),
		kinds = setmetatable({}, { __index = function(_, point) return (point >= lockEnd and earlierState.kinds or ownKinds)[point] end }) }
end

-- What the steps take of items the same profession makes, past the copies you own: { byIndex, indexes }, by candidate
-- index { crafts, madeShare (of them, what a step makes for itself), buyPrice }. Only steps from the maker's first skill
-- on. Nil for none. freeEnd: from there on every point is locked, so a maker with no point before it is left out.
local function laterNeeds(planner, steps, freeEnd)
	local context, first, reads = planner.context, planner.reads.firstCandidates, planner.reads
	local byIndex, indexes = {}, {}
	for _, step in ipairs(steps) do
		for _, reagent in ipairs(step.source.reagents) do
			local isBought = context.boughtReagents and context.boughtReagents[reagent.itemID]
			for _, maker in ipairs(not isBought and makersOf(reagent.itemID) or noReagents) do
				local index = maker.profession == context.route.name and first.candidateBySpell[maker.recipe.spellID]
				local candidate = index and first.candidates[index]
				if candidate and candidate.isUsable and candidate.isPriced and step.from >= candidate.minPoint and candidate.minPoint < freeEnd
					and maker.recipe.colors.gray > planner.startSkill then
					local need = byIndex[index]
					if not need then
						local read = reagentRead(reagent, context, reads)
						need = { used = 0, made = 0, have = read.have, buyPrice = read.buyPrice or 0 }
						byIndex[index], indexes[#indexes + 1] = need, index
					end
					local used, isMade = step.crafts * reagent.count, false
					for _, make in ipairs(step.makes or noReagents) do isMade = isMade or make.itemID == reagent.itemID end
					need.used, need.made = need.used + used, need.made + (isMade and used or 0)
				end
			end
		end
	end
	table.sort(indexes)
	local kept = {}
	for _, index in ipairs(indexes) do
		local need = byIndex[index]
		need.crafts, need.madeShare = need.used - need.have, need.made / need.used
		if need.crafts > 0 then kept[#kept + 1] = index else byIndex[index] = nil end
	end
	return #kept > 0 and { byIndex = byIndex, indexes = kept } or nil
end

-- Whether a path planned with needs asks for others: another maker, or it makes more than its own steps use.
local function hasOtherNeeds(planner, needs, ownNeeds, steps)
	local byIndex, ownByIndex = needs and needs.byIndex or noReagents, ownNeeds and ownNeeds.byIndex or noReagents
	for index in pairs(byIndex) do
		if not ownByIndex[index] then return true end
	end
	for index in pairs(ownByIndex) do
		if not byIndex[index] then return true end
	end
	for _, step in ipairs(steps) do
		if byIndex[planner.reads.firstCandidates.groupOf[step.candidateIndex]] and step.neededCrafts < step.crafts then return true end
	end
	return false
end

-- The needs of planner.neededBy, a path planned before: StepOptions starts each option with your path's needs.
local function givenNeedsOf(planner)
	if not planner.neededBy then return nil end
	if planner.givenNeeds == nil then planner.givenNeeds = laterNeeds(planner, planner.neededBy, planner.target) or false end
	return planner.givenNeeds or nil
end

-- The candidates where the crafts a later step needs count as made anyway.
local function withNeeds(candidates, needs)
	if not needs then return candidates end
	local needed = {}
	for index, need in pairs(needs.byIndex) do needed[index] = setmetatable({ need = need }, { __index = candidates[index] }) end
	return setmetatable(needed, { __index = candidates })
end

-- What one owned copy cost that a step would make: nothing when it is made from what you bought for your path
-- (context.boughtForPath), else what you paid for it or its reagents, so crafting ahead never moves the path's money.
-- makeCost: its reagents now, for the copies the history does not know.
local function ownedMakeCost(itemID, makeCost, context)
	if context.boughtForPath and context.boughtForPath[itemID] == madeItem then return 0 end
	local have = Planner.HaveCount(context.stock, itemID)
	local paid, bought = Planner.BoughtPaid(itemID, have)
	local spent, made = Planner.MadeCost(itemID, have - bought)
	return (paid + spent + (have - bought - made) * makeCost) / have
end

-- Links what a step makes to the later steps that use it. The maker gets neededCrafts (kept, not sold) and neededScore,
-- neededGold, neededSeconds (what pathScore counts for them). The later step gets fromPath (by item: from earlier
-- steps), madeBefore (of what it makes for itself: from earlier steps or owned), and pathSaving and pathSpendSaving, the
-- reagents it no longer pays (StepCost, StepSpend). ownedSaving: for what it makes for itself and you own, its reagents
-- less what the owned ones cost you. usage: what the steps' money was priced with (candidatesFor).
local function linkSteps(planner, steps, usage)
	local reads, context = planner.reads, planner.context
	local function craftsOf(step) return step.plannedCrafts or step.crafts end
	for _, step in ipairs(steps) do
		step.neededCrafts, step.neededScore, step.neededGold, step.neededSeconds = 0, 0, 0, 0
		step.ownedSaving = 0
		step.pathSaving, step.pathSpendSaving, step.fromPath, step.madeBefore, step.linkedCrafts = 0, 0, {}, {}, craftsOf(step)
	end
	for index, step in ipairs(steps) do
		-- What you own goes to the steps up to this one first.
		local owned = Planner.HaveCount(context.stock, step.itemID)
		for earlierIndex = 1, owned > 0 and index or 0 do
			local earlier = steps[earlierIndex]
			for _, reagent in ipairs(earlier.source.reagents) do
				if reagent.itemID == step.itemID then owned = math.max(0, owned - craftsOf(earlier) * reagent.count + (earlier.fromPath[step.itemID] or 0)) end
			end
		end
		local uses, left = {}, -owned
		for laterIndex = index + 1, #steps do
			local later = steps[laterIndex]
			for _, reagent in ipairs(later.source.reagents) do
				if reagent.itemID == step.itemID then
					local count = craftsOf(later) * reagent.count - (later.fromPath[reagent.itemID] or 0)
					uses[#uses + 1], left = { step = later, reagent = reagent, count = count }, left + count
				end
			end
		end
		left = math.min(craftsOf(step), left)
		local spendEach, buyPrice, unitPrice = 0, nil, nil
		if left > 0 then
			for _, reagent in ipairs(step.reagents) do spendEach = spendEach + (reagentRead(reagent, context, reads).buyPrice or 0) * reagent.count end
			local read = reagentRead(uses[1].reagent, context, reads)
			buyPrice, unitPrice = read.buyPrice or 0, unitCost(read, step.itemID, usage) or 0
		end
		for _, use in ipairs(uses) do
			local later, count = use.step, math.min(left, use.count)
			if count > 0 then
				local isMade = false
				for _, make in ipairs(later.makes or noReagents) do isMade = isMade or make.itemID == step.itemID end
				left, step.neededCrafts = left - count, step.neededCrafts + count
				later.fromPath[step.itemID] = (later.fromPath[step.itemID] or 0) + count
				later.pathSaving = later.pathSaving + count * (isMade and step.money.reagents or unitPrice)
				later.pathSpendSaving = later.pathSpendSaving + count * (isMade and spendEach or buyPrice)
				if isMade then
					later.madeBefore[step.itemID] = (later.madeBefore[step.itemID] or 0) + count
				else
					-- Without a price for its reagents the maker counts at what it saves.
					local gold = step.money.unpriced and 0 or step.money.reagents - unitPrice
					step.neededScore = step.neededScore + count * (gold + planner.secondCost * Planner.CraftSeconds(step.source))
					step.neededGold = step.neededGold + count * gold
					step.neededSeconds = step.neededSeconds + count * Planner.CraftSeconds(step.source)
				end
			end
		end
	end
	-- The copies you own go to the first steps that use them, also as they are.
	local ownedLeft, isMadeItem = {}, {}
	for _, step in ipairs(steps) do
		for _, make in ipairs(step.makes or noReagents) do isMadeItem[make.itemID] = true end
	end
	for _, step in ipairs(steps) do
		for _, reagent in ipairs(next(isMadeItem) and step.source.reagents or noReagents) do
			local itemID = reagent.itemID
			if isMadeItem[itemID] then
				local owned = ownedLeft[itemID] or Planner.HaveCount(context.stock, itemID)
				local used = math.min(owned, math.max(0, craftsOf(step) * reagent.count - (step.fromPath[itemID] or 0)))
				ownedLeft[itemID], step.madeBefore[itemID] = owned - used, (step.fromPath[itemID] or 0) + used
				for _, make in ipairs(used > 0 and not step.money.unpriced and step.makes or noReagents) do
					if make.itemID == itemID then
						local makeCost = 0
						for _, inner in ipairs(make.recipe.reagents) do
							makeCost = makeCost + (unitCost(reagentRead(inner, context, reads), inner.itemID, usage) or 0) * inner.count
						end
						step.ownedSaving = step.ownedSaving + used * (makeCost - ownedMakeCost(itemID, makeCost, context))
					end
				end
			end
		end
	end
end

-- What the choice of path counts a path at, lowest best (its gold, craft time and stepCost), then of it its gold (what
-- PathCost says, below 0 a profit) and its craft time. A step without a price counts its time only. Crafts a later step uses are a step only in name:
-- made anyway, so no stepCost.
local function scorePath(planner, steps)
	local score, cost, seconds = 0, 0, 0
	for _, step in ipairs(steps) do
		local once, crafts = (step.learnCost or 0) + (step.toolCost or 0), (step.plannedCrafts or step.crafts) - step.neededCrafts
		local money, craftSeconds, gold = step.money, secondsPerCraft(step.source, step.makes), 0
		if not money.unpriced then
			local atAuction = math.min(step.auctionCrafts or 0, crafts)
			gold = crafts * money.reagents - atAuction * (money.auctionNet or 0) - (crafts - atAuction) * restSale(money) - step.ownedSaving
		end
		score = score + once + (step.neededCrafts > 0 and 0 or planner.stepCost) + step.neededScore + gold + crafts * planner.secondCost * craftSeconds
		cost = cost + once + step.neededGold + gold
		seconds = seconds + step.neededSeconds + crafts * craftSeconds
		-- What it makes for itself and you own takes no time: madeBefore less what earlier steps made (counted there).
		for _, make in ipairs(step.makes or noReagents) do
			local owned = (step.madeBefore[make.itemID] or 0) - (step.fromPath[make.itemID] or 0)
			seconds = seconds - owned * Planner.CraftSeconds(make.recipe)
			score = score - owned * planner.secondCost * Planner.CraftSeconds(make.recipe)
		end
	end
	return score, cost, seconds
end

-- Your path once its current step has other crafts than planned (plannedCrafts: what is left, or added): linked again,
-- with leftSeconds for its speed button, the sum of its rows. score stays the plan's, to compare paths by.
function Planner.LinkPlannedCrafts(context, steps)
	local current = steps[1]
	if not current or (current.plannedCrafts or current.crafts) == current.linkedCrafts then return end
	local planner = { reads = pathReadsOf(context), context = context, secondCost = context.secondCost or 0, stepCost = context.stepCost or 0 }
	linkSteps(planner, steps, steps.usage)
	steps.leftSeconds = select(3, scorePath(planner, steps))
end

-- How often a path is planned again with the needs of the one before: a step that needed bolts can leave the path.
local needPasses = 3

-- A path with these locks. Owned reagents count at sale value only as far as they go; a second pass prices the rest
-- as bought, and gives what later steps need its own points (the cheaper pass wins). firstWalk: the first pass's state
-- at a later start, else it starts at the skill. shared: see walkFromRoot.
local function planPath(planner, lockAt, tailStart, tailRuns, firstWalk, shared)
	local walkEnd = tailStart < planner.target and tailStart + 1 or planner.target
	-- With the needs known (planner.neededBy) the first pass plans with them, and that is enough while the path's own
	-- needs are the same.
	local givenNeeds = givenNeedsOf(planner)
	local candidates = withNeeds(candidatesFor(planner, nil), givenNeeds)
	local walkState = firstWalk or newWalk(planner)
	walkState.needs = givenNeeds
	if shared then
		walkState = walkFromRoot(planner, walkState, candidates, lockAt, walkEnd, shared)
	else
		walk(planner, walkState, candidates, lockAt, walkEnd)
	end
	local steps = planSteps(planner, walkState, candidates, tailStart, tailRuns)
	linkSteps(planner, steps)
	local usage, isOverused = usageOf(planner, steps)
	local isRepriced = false
	-- A fully locked path has no point to give to what its steps need.
	local isNeedsOpen = tailStart > planner.startSkill
	local needs = isNeedsOpen and laterNeeds(planner, steps, tailStart) or nil
	if isOverused or isNeedsOpen and hasOtherNeeds(planner, givenNeeds, needs, steps) then
		local pricedCandidates = candidatesFor(planner, usage, {})
		-- The first pass counted all it uses as owned and won against the second. Priced at what it uses, a
		-- tie (a step without a price counts 0) goes to the second pass, which knows what is bought.
		for _, step in ipairs(steps) do step.money = pricedCandidates[step.candidateIndex].money end
		linkSteps(planner, steps, usage)
		steps.usage = usage
		local score = scorePath(planner, steps)
		for _ = 1, needPasses do
			local nextCandidates = withNeeds(pricedCandidates, needs)
			walkState = newWalk(planner)
			walkState.needs = needs
			walk(planner, walkState, nextCandidates, lockAt, walkEnd)
			local nextSteps = planSteps(planner, walkState, nextCandidates, tailStart, tailRuns)
			linkSteps(planner, nextSteps, usage)
			local nextScore = scorePath(planner, nextSteps)
			local ownNeeds = isNeedsOpen and laterNeeds(planner, nextSteps, tailStart) or nil
			local isOtherNeeds = isNeedsOpen and hasOtherNeeds(planner, needs, ownNeeds, nextSteps)
			if nextScore <= score then steps, score, isRepriced = nextSteps, nextScore, true end
			if not isOtherNeeds then break end
			needs = ownNeeds
		end
		if isRepriced then usage, isOverused = usageOf(planner, steps) end
	end
	-- The money of a recipe the path makes past its AH count: what one craft sells for on average.
	local craftsBySpell, isPastCount = {}, false
	for _, step in ipairs(steps) do
		craftsBySpell[step.spellID] = (craftsBySpell[step.spellID] or 0) + step.crafts
		local count = step.money.auctionCount
		if step.money.sellsTo == "ah" and count and craftsBySpell[step.spellID] > count then isPastCount = true end
	end
	if isPastCount or isRepriced then
		local averaged = candidatesFor(planner, isOverused and usage or {}, craftsBySpell)
		for _, step in ipairs(steps) do step.money = averaged[step.candidateIndex].money end
		steps.usage = isOverused and usage or nil
		linkSteps(planner, steps, steps.usage)
	end
	steps.score, steps.cost, steps.seconds = scorePath(planner, steps)
	return steps
end

-- The open step's reagents you could make but buy because making costs at least as much, for a dim line in Instead:
-- { make, makeCost, buyCost, crafts, loss } each.
function Planner.UnpaidMakes(context, openStep)
	local unpaid, isMade = {}, {}
	for _, make in ipairs(openStep.makes or {}) do isMade[make.itemID] = true end
	local crafts = Planner.CraftsLeft(openStep, context.skill)
	for _, reagent in ipairs(openStep.source and openStep.source.reagents or {}) do
		-- What an earlier step makes is not bought.
		local bought = crafts * reagent.count - (openStep.fromPath and openStep.fromPath[reagent.itemID] or 0)
		local make = bought > 0 and not isMade[reagent.itemID] and makerFor(reagent, context)
		local buyCost = make and Planner.BuyPrice(reagent.itemID, reagent.vendor, reagent.vendorPrice)
		local makeCost = buyCost and 0
		for _, inner in ipairs(buyCost and make.recipe.reagents or {}) do
			local price = makeCost and Planner.BuyPrice(inner.itemID, inner.vendor, inner.vendorPrice)
			makeCost = price and makeCost + price * inner.count or nil
		end
		if makeCost and makeCost >= buyCost and crafts > 0 then
			unpaid[#unpaid + 1] = { make = make, makeCost = makeCost, buyCost = buyCost, crafts = crafts, loss = (makeCost - buyCost) * bought }
		end
	end
	return unpaid
end

-- The first pass's candidates of a context, recipes and their variants, for the offline test.
function Planner.PathCandidates(context)
	return newPlanner(context).reads.firstCandidates.candidates
end

-- The best path to the route's end (or context.goal), as route-like steps plus source, money, learnCost, isKnown,
-- isLocked and isFallback, with score, cost and seconds (scorePath) on the list. context.neededBy: see givenNeedsOf. secondCost (copper a second of crafting) and stepCost steer the choice only, never the costs shown.
function Planner.BestPath(context)
	local planner = newPlanner(context)
	planner.neededBy = context.neededBy
	local lockAt = lockMap(planner, context.lockedSteps)
	local tailStart, tailRuns = lockedTail(planner, lockAt)
	return planPath(planner, lockAt, tailStart, tailRuns)
end

-- A step's cost from this skill: its crafts left at the net cost per craft, the recipe if you still have to get it and
-- its camp tool. Below 0 it is a profit. Nil without prices.
function Planner.StepCost(step, skill)
	local money = step.money
	if money.unpriced or not step.learnCost or step.toolCost == false then return nil end
	local once = step.learnCost + (step.toolCost or 0)
	local crafts = Planner.CraftsLeft(step, skill)
	-- What a later step uses is not sold; that later step does not pay for it again.
	local sold = math.max(0, crafts - (step.neededCrafts or 0))
	once = once - (step.pathSaving or 0) - (step.ownedSaving or 0)
	if not step.auctionCrafts then return money.reagents * crafts - money.sale * sold + once end
	local atAuction = math.min(step.auctionCrafts, sold)
	return money.reagents * crafts - atAuction * money.auctionNet - (sold - atAuction) * (money.restValue or 0) + once
end

-- What a step costs to buy from this skill: its crafts left at reagentsEach (one craft's reagents at their buy price,
-- also the ones you own), the recipe and the camp tool. Nothing for what the crafts sell for. Nil without prices.
function Planner.StepSpend(step, skill, reagentsEach)
	if not reagentsEach or not step.learnCost or step.toolCost == false then return nil end
	return math.max(0, reagentsEach * Planner.CraftsLeft(step, skill) - (step.pathSpendSaving or 0)) + step.learnCost + (step.toolCost or 0)
end

-- How long a step's crafts from this skill take, in seconds, with the reagents it makes for itself: not those you
-- own or an earlier step makes.
function Planner.StepSeconds(step, skill)
	local crafts, seconds = Planner.CraftsLeft(step, skill), 0
	for _, make in ipairs(step.makes or {}) do
		seconds = seconds + math.max(0, crafts * make.count - (step.madeBefore[make.itemID] or 0)) * Planner.CraftSeconds(make.recipe)
	end
	return seconds + crafts * Planner.CraftSeconds(step.source)
end

-- A path's cost from this skill: its priced steps. Below 0 it is a profit.
function Planner.PathCost(steps, skill)
	local total = 0
	for _, step in ipairs(steps) do total = total + (Planner.StepCost(step, skill) or 0) end
	return total
end

function Planner.HasUnpricedStep(steps, skill)
	for _, step in ipairs(steps) do
		if not Planner.StepCost(step, skill) then return true end
	end
	return false
end

-- Where the best path uses another recipe than yours: { from, to, yours, best, gain, seconds (craft time saved) } each, in skill order. A recipe
-- only one path learns adds its price to its first change; one both learn costs nothing extra. Nil without a price.
function Planner.PathChanges(yourSteps, bestSteps, skill)
	-- Steps are in skill order and points are asked in order: each list keeps its place.
	local places = {}
	local function stepAt(steps, point)
		local index = places[steps] or 1
		while steps[index] and steps[index].to <= point do index = index + 1 end
		places[steps] = index
		local step = steps[index]
		if step and step.from <= point then return step end
	end
	-- The part of a step's crafts, money (without learning and tools) and craft time in a range.
	local function rangePart(step, from, to)
		local crafts, cost = Planner.CraftsLeft(step, skill), Planner.StepCost(step, skill)
		if crafts == 0 then return cost and 0, 0 end
		local share = 1
		if from > math.max(step.from, skill) or to < step.to then
			share = math.min(1, (Planner.CraftsFor(step.colors, from, to, step.extras) or step.crafts * (to - from) / (step.to - step.from)) / crafts)
		end
		return cost and (cost - step.learnCost - step.toolCost) * share, Planner.StepSeconds(step, skill) * share
	end
	-- What each path pays to learn each recipe.
	local function learnCosts(steps)
		local costs = {}
		for _, step in ipairs(steps) do costs[step.spellID] = (costs[step.spellID] or 0) + (step.learnCost or 0) end
		return costs
	end
	local changes = {}
	if #bestSteps == 0 then return changes end
	for point = bestSteps[1].from, bestSteps[#bestSteps].to - 1 do
		local yours, best = stepAt(yourSteps, point), stepAt(bestSteps, point)
		local bestKey = best and Planner.PathStepKey(best)
		local yourKey = yours and Planner.PathStepKey(yours)
		if best and yourKey ~= bestKey then
			local change = changes[#changes]
			-- The points of one change stay one row.
			if change and change.to == point and Planner.PathStepKey(change.best) == bestKey
				and (change.yours and Planner.PathStepKey(change.yours)) == yourKey then
				change.to = point + 1
			else
				changes[#changes + 1] = { from = point, to = point + 1, yours = yours, best = best }
			end
		end
	end
	local yourLearn, bestLearn, isLearnCounted = learnCosts(yourSteps), learnCosts(bestSteps), {}
	local function learnGain(step)
		if not step or isLearnCounted[step.spellID] or (yourLearn[step.spellID] ~= nil) == (bestLearn[step.spellID] ~= nil) then return 0 end
		isLearnCounted[step.spellID] = true
		return (yourLearn[step.spellID] or 0) - (bestLearn[step.spellID] or 0)
	end
	for _, change in ipairs(changes) do
		local yourCost, yourSeconds
		if change.yours then yourCost, yourSeconds = rangePart(change.yours, change.from, change.to) end
		local bestCost, bestSeconds = rangePart(change.best, change.from, change.to)
		change.seconds = (yourSeconds or 0) - bestSeconds
		change.gain = yourCost and bestCost and yourCost - bestCost + learnGain(change.yours) + learnGain(change.best) or nil
	end
	return changes
end

-- The setting your step's recipe breaks from..to, where the path no longer takes it: "spike" (skipPriceSpikes), "cost"
-- (maxCraftCost), "chance" (minSkillUpChance), "trainer" (outside cities), "vendor" (outside cities), "limited" or "drop" (pattern filters). Nil
-- when it breaks none.
function Planner.SettingsBreak(context, step, from, to)
	local reads = newPlanner(context).reads
	local index = lockIndex(reads, step)
	local candidate = index and reads.firstCandidates.candidates[index]
	if not candidate then return nil end
	local recipe, settings = candidate.recipe, ForeverPlannerDB.settings
	if not candidate.isUsable then
		if isRecipeKnown(recipe, context) or not Planner.IsRecipePlannable(recipe) then return nil end
		if isTrainerOutsideCities(recipe, context) then return "trainer" end
		if recipe.learn ~= "bop" or not isOutOfReach(recipe, context) then return nil end
		for _, source in ipairs(recipe.sources) do
			if source.kind == "vendor" then
				if not settings.includeLimitedPatterns and vendorStock(recipe, source) then return "limited" end
				if settings.onlyCityTrainers and not cityZones[source.place] then return "vendor" end
			end
		end
		return "drop"
	end
	for point = math.max(from, candidate.minPoint), to - 1 do
		local isTaken = false
		for _, priced in ipairs(reads.pricedAt[point] or noneUsable) do
			if priced == index then isTaken = true end
		end
		if not isTaken then
			-- What a later step needs is made at every point it can give (walk).
			if (step.neededCrafts or 0) > 0 then return nil end
			if reads.spiked[index] then return "spike" end
			if settings.maxCraftCost >= 0 and candidate.money.reagents > settings.maxCraftCost then return "cost" end
			local colors = recipe.colors
			local chance = candidate.extras and Planner.PointsWithExtras(colors, point, candidate.extras) or Planner.PointsPerCraft(colors, point)
			if chance and chance < settings.minSkillUpChance then return "chance" end
		end
	end
	return nil
end

-- Instead of a step: each other recipe that can do part of it, from its first point to the step's end, with the rest
-- of the route planned again around it (BestPath with its own lock). A recipe goes only where the lowest skill-up
-- chance lets the path use it. By the planner's own score, best first, so none beats the path.
function Planner.StepOptions(context, routeSteps, openStep)
	local skill = context.skill
	local otherLocks = {}
	for _, locked in ipairs(context.lockedSteps or {}) do
		if locked.to <= openStep.from or locked.from >= openStep.to then otherLocks[#otherLocks + 1] = locked end
	end
	local options, unpricedNames, blockedRecipes = {}, {}, {}
	local planner = newPlanner(context)
	planner.neededBy = routeSteps
	local firstPass, pricedAt = planner.reads.firstCandidates, planner.reads.pricedAt
	-- A candidate the path can choose at this point: it has a price and passes the lowest skill-up chance.
	local pricedSets = {}
	local function isPricedAt(point, index)
		local set = pricedSets[point]
		if not set then
			set = {}
			for _, priced in ipairs(pricedAt[point] or noneUsable) do set[priced] = true end
			pricedSets[point] = set
		end
		return set[index] == true
	end
	local function addOption(recipe, from, steps, isInRoute, makesKey, makes)
		local option = { recipe = recipe, steps = steps, run = {}, routeCost = 0, crafts = 0, pathCrafts = 0, sale = 0, reagents = 0,
			learnCost = 0, isInRoute = isInRoute, makesKey = makesKey, makes = makes }
		local isPriced = true
		for _, step in ipairs(steps) do
			local cost, stepCrafts = Planner.StepCost(step, skill), Planner.CraftsLeft(step, skill)
			option.pathCrafts = option.pathCrafts + stepCrafts
			option.routeCost = option.routeCost + (cost or 0)
			local last = option.run[#option.run]
			-- The step before the open one can be the same recipe, locked up to from: the path makes them one step.
			if step.spellID == recipe.spellID and step.makesKey == makesKey
				and (last and last.to == step.from or not last and step.from <= from and from < step.to) then
				option.run[#option.run + 1] = step
				if not cost then isPriced = false end
				local crafts = Planner.CraftsLeft(step, math.max(skill, from))
				option.crafts = option.crafts + crafts
				option.sale = option.sale + crafts * step.money.sale
				option.reagents = option.reagents + crafts * step.money.reagents
				option.learnCost = option.learnCost + (step.learnCost or 0)
			end
		end
		option.score = steps.score
		if not isInRoute and (not isPriced or #option.run == 0) then
			unpricedNames[#unpricedNames + 1] = recipe.name
			return
		end
		options[#options + 1] = option
	end
	addOption(openStep.source, openStep.from, routeSteps, true, openStep.makesKey, openStep.makes)
	-- What to do with each recipe of the step, in recipe order: list it as blocked or without a price, or plan it from
	-- its first point.
	local planned, snapshotAt, lastFrom = {}, {}, nil
	for _, recipe in ipairs(context.recipes) do
		local colors = recipe.colors
		local isOpenRecipe = recipe.spellID == openStep.spellID and not openStep.makesKey
		local isInStep = not isOpenRecipe and learnSkill(recipe) < openStep.to and colors.gray > openStep.from
		if isInStep and ForeverPlannerDB.blockedRecipes[recipe.spellID] then
			planned[#planned + 1] = { recipe = recipe, isBlocked = true }
		elseif isInStep and Planner.IsRecipePlannable(recipe) and not isOutOfReach(recipe, context) then
			local index = firstPass.candidateBySpell[recipe.spellID]
			local from = math.max(openStep.from, learnSkill(recipe))
			-- A recipe without a price in the first pass has none in its path either: no need to plan it.
			planned[#planned + 1] = { recipe = recipe, from = from, index = index, isUnpriced = index ~= nil and not firstPass.candidates[index].isPriced }
			if not planned[#planned].isUnpriced then
				snapshotAt[from] = true
				lastFrom = math.max(lastFrom or from, from)
			end
		end
	end
	-- The open step's recipe made another way (its variants that make reagents, from their own first point; they all
	-- have a price). Other recipes are listed bought: the best path picks their variants itself.
	local openKey = Planner.PathStepKey(openStep)
	for _, candidate in ipairs(firstPass.candidates) do
		local colors = candidate.recipe.colors
		if candidate.makesKey and candidate.recipe.spellID == openStep.spellID and candidate.isUsable and candidate.key ~= openKey
			and candidate.minPoint < openStep.to and colors.gray > openStep.from then
			local from = math.max(openStep.from, candidate.minPoint)
			planned[#planned + 1] = { recipe = candidate.recipe, from = from, index = firstPass.candidateByKey[candidate.key], makesKey = candidate.makesKey,
				makes = candidate.makes }
			snapshotAt[from] = true
			lastFrom = math.max(lastFrom or from, from)
		end
	end
	-- The first pass with the other locks alone, up to the last option's first point: an option plans the same points
	-- before its own, so it starts from that state.
	local baseLockAt = lockMap(planner, otherLocks)
	local baseTailStart, baseTailRuns = lockedTail(planner, baseLockAt)
	local base = newWalk(planner)
	base.snapshots = {}
	base.needs = givenNeedsOf(planner)
	if lastFrom then walk(planner, base, withNeeds(firstPass.candidates, base.needs), baseLockAt, math.min(planner.target, lastFrom + 1), snapshotAt) end
	local sharedWalks = {}
	for _, entry in ipairs(planned) do
		local recipe, from = entry.recipe, entry.from
		if entry.isBlocked then
			blockedRecipes[#blockedRecipes + 1] = recipe
		elseif entry.isUnpriced then
			unpricedNames[#unpricedNames + 1] = recipe.name
		elseif isPricedAt(from, entry.index) then
			-- The lock stops where the chance rule takes the recipe out of the path's choice.
			local lockEnd = from
			while lockEnd < math.min(openStep.to, recipe.colors.gray) and isPricedAt(lockEnd, entry.index) do lockEnd = lockEnd + 1 end
			local optionLock = { spellID = recipe.spellID, from = from, to = lockEnd, makesKey = entry.makesKey }
			local lockAt = setmetatable({}, { __index = baseLockAt })
			for point = math.max(from, planner.startSkill), optionLock.to - 1 do lockAt[point] = optionLock end
			local group = firstPass.groupOf[entry.index]
			lockAt.lastLockedOf = setmetatable({ [group] = math.max(baseLockAt.lastLockedOf[group] or -1, lockEnd - 1) },
				{ __index = baseLockAt.lastLockedOf })
			-- The other locks hold no point of the open step, so the option's lock joins the locked tail only when it
			-- reaches the step's end and the tail starts there.
			local tailStart, tailRuns = baseTailStart, baseTailRuns
			if baseTailStart == openStep.to and optionLock.to == openStep.to then
				tailStart, tailRuns = from, { { from = from, to = openStep.to, lock = optionLock } }
				for _, run in ipairs(baseTailRuns) do tailRuns[#tailRuns + 1] = run end
			end
			local snapshot, firstWalk = base.snapshots[from], nil
			if snapshot then
				firstWalk = { point = from, plansAt = setmetatable({}, { __index = base.plansAt }), kinds = setmetatable({}, { __index = base.kinds }), runs = {} }
				for index, run in pairs(snapshot) do
					local copy = {}
					for key, value in pairs(run) do copy[key] = value end
					copy.starts, copy.befores, copy.values = {}, {}, {}
					for position = run.head, run.tail do
						copy.starts[position], copy.befores[position], copy.values[position] = run.starts[position], run.befores[position], run.values[position]
					end
					firstWalk.runs[index] = copy
				end
			end
			local steps = planPath(planner, lockAt, tailStart, tailRuns, firstWalk, { lockEnd = lockEnd, walks = sharedWalks })
			-- A recipe makes one run in a path: when the path picks it again elsewhere, it is planned again without that.
			local isUsedElsewhere = false
			for _, step in ipairs(steps) do
				if step.spellID == recipe.spellID and not step.isLocked and (step.to < from or step.from > optionLock.to) then isUsedElsewhere = true end
			end
			if isUsedElsewhere then
				optionLock.isOnlyRun = true
				lockAt.onlyRun = { group = group, from = from }
				steps = planPath(planner, lockAt, tailStart, tailRuns)
			end
			addOption(recipe, from, steps, false, entry.makesKey, entry.makes)
		end
	end
	table.sort(options, function(first, second)
		if first.score ~= second.score then return first.score < second.score end
		return first.isInRoute and not second.isInRoute
	end)
	table.sort(unpricedNames)
	return options, unpricedNames, blockedRecipes
end

-- The reagents of the remaining guide steps that have no price, by item id, for the route's head.
function Planner.UnpricedItems(route, skill)
	local unpriced, names = {}, {}
	for _, step in ipairs(route.steps) do
		if step.to > skill then
			for _, reagent in ipairs(step.reagents or {}) do
				if not unpriced[reagent.itemID] and not Planner.BuyPrice(reagent.itemID, reagent.vendor) then
					unpriced[reagent.itemID] = true
					names[#names + 1] = Planner.ItemName(reagent)
				end
			end
		end
	end
	return names
end

----------------------------------------------------------------------------------------------------
-- Your path, per logged-in character, planned character and route: pathSteps.
-- pathSteps keeps its recipes until your own click changes it.
----------------------------------------------------------------------------------------------------
function Planner.StepKey(step)
	return step.spellID .. ":" .. step.from
end

function Planner.RoutePlan(planKey, routeName)
	local planSettings = Planner.PlanSettings()
	planSettings.routePlans = planSettings.routePlans or {}
	local key = planKey .. ":" .. routeName
	local routePlan = planSettings.routePlans[key] or {}
	planSettings.routePlans[key] = routePlan
	-- Old saves locked every ticked step and kept ticks; both are dropped, and your path starts as the best one. Earlier
	-- paths are gone: the done rows show the path you took.
	routePlan.lockedSteps, routePlan.earlierPaths, routePlan.rankTicks, routePlan.stepTicks = nil, nil, nil, nil
	routePlan.pathSteps = routePlan.pathSteps or {}
	return routePlan
end

-- What your saved steps make, from each makesKey ("+18401+3780"): recipe spell id to a set of maker spell ids. Every
-- path keeps those variants (makeChoices), also when buying gets cheaper.
function Planner.KeptMakes(pathSteps)
	local keptMakes = {}
	for _, saved in ipairs(pathSteps) do
		for makerSpellID in (saved.makesKey or ""):gmatch("%d+") do
			keptMakes[saved.spellID] = keptMakes[saved.spellID] or {}
			keptMakes[saved.spellID][tonumber(makerSpellID)] = true
		end
	end
	return keptMakes
end

-- Saved steps with a made reagent switched: each step whose recipe takes make.itemID gets its maker in its makesKey
-- (isMade), or loses it. A new list; the recipes and ranges stay, so only the reagent changes.
function Planner.StepsWithMake(pathSteps, recipeBySpell, make, isMade)
	local result = {}
	for _, saved in ipairs(pathSteps) do
		local spells, isUsed = {}, false
		for makerSpellID in (saved.makesKey or ""):gmatch("%d+") do
			if tonumber(makerSpellID) ~= make.recipe.spellID then spells[#spells + 1] = tonumber(makerSpellID) end
		end
		for _, reagent in ipairs(recipeBySpell[saved.spellID] and recipeBySpell[saved.spellID].reagents or {}) do
			if reagent.itemID == make.itemID then isUsed = true end
		end
		if isMade and isUsed then spells[#spells + 1] = make.recipe.spellID end
		table.sort(spells)
		local copy = {}
		for key, value in pairs(saved) do copy[key] = value end
		copy.makesKey = #spells > 0 and ("+" .. table.concat(spells, "+")) or nil
		-- Made reagents give points too, so a changed step plans its crafts again (Planner.PlanStepCrafts).
		if copy.makesKey ~= saved.makesKey then copy.craftsLeft, copy.craftsTo = nil, nil end
		result[#result + 1] = copy
	end
	return result
end

-- Your path with one made reagent switched (isMade: made, else bought), for what the switch saves. runPath(context,
-- cacheName) plans it (ProfessionsTab caches it). It gets its own candidates: the shared reads keep the variants of
-- your switches. Reagent and recipe reads do not depend on them, so they are shared.
function Planner.PathOtherWay(context, routePlan, recipeBySpell, make, isMade, runPath)
	local otherContext = {}
	for key, value in pairs(context) do otherContext[key] = value end
	local reads = context.pathReads or {}
	otherContext.pathReads = { reagents = reads.reagents, recipes = reads.recipes }
	otherContext.boughtReagents = {}
	for itemID in pairs(routePlan.boughtReagents or {}) do otherContext.boughtReagents[itemID] = true end
	otherContext.boughtReagents[make.itemID] = not isMade or nil
	otherContext.lockedSteps = Planner.StepsWithMake(routePlan.pathSteps, recipeBySpell, make, isMade)
	otherContext.keptMakes = Planner.KeptMakes(otherContext.lockedSteps)
	return runPath(otherContext, (isMade and "make " or "buy ") .. make.itemID)
end

-- The Craft row's switch: buy a reagent your path makes (isMade false), or make it again. Per route plan.
function Planner.SetReagentMade(routePlan, recipeBySpell, make, isMade)
	routePlan.boughtReagents = routePlan.boughtReagents or {}
	routePlan.boughtReagents[make.itemID] = not isMade or nil
	if not next(routePlan.boughtReagents) then routePlan.boughtReagents = nil end
	routePlan.pathSteps = Planner.StepsWithMake(routePlan.pathSteps, recipeBySpell, make, isMade)
end

-- Saves these steps as your path: the recipe and range of each.
function Planner.SavePath(routePlan, steps)
	routePlan.pathSteps = {}
	for _, step in ipairs(steps) do
		routePlan.pathSteps[#routePlan.pathSteps + 1] = { spellID = step.spellID, from = step.from, to = step.to, makesKey = step.makesKey }
	end
end

-- The saved step a shown step comes from: the same recipe at its start. The current step starts at your skill, so
-- it can start after its saved start.
local function savedStepOf(routePlan, step)
	for _, saved in ipairs(routePlan.pathSteps) do
		if saved.spellID == step.spellID and saved.makesKey == step.makesKey and saved.from <= step.from and step.from < saved.to then return saved end
	end
end

-- Your own end for a step: later steps start at that skill or later, and a shorter step leaves its points to the path.
-- The saved step keeps the end the path chose (autoTo); nil goes back to it.
function Planner.SetStepEnd(routePlan, steps, step, to)
	local entries, editedIndex = {}, nil
	for _, shown in ipairs(steps) do
		local previous = savedStepOf(routePlan, shown)
		entries[#entries + 1] = { spellID = shown.spellID, from = shown.from, to = shown.to, makesKey = shown.makesKey, autoTo = previous and previous.autoTo,
			craftsLeft = previous and previous.craftsLeft, craftsTo = previous and previous.craftsTo }
		if shown == step then editedIndex = #entries end
	end
	local edited = editedIndex and entries[editedIndex]
	if not edited then return end
	if to == nil then to = edited.autoTo or edited.to end
	if to ~= edited.to then edited.autoTo = edited.autoTo or edited.to end
	if edited.autoTo == to then edited.autoTo = nil end
	edited.to = to
	routePlan.pathSteps = {}
	for index, entry in ipairs(entries) do
		if index > editedIndex and entry.from < to then entry.from = to end
		if entry.from < entry.to then routePlan.pathSteps[#routePlan.pathSteps + 1] = entry end
	end
end

-- Copies of saved path steps; crafts left count only for the step you craft on now.
local function copyEntries(entries)
	if not entries then return nil end
	local copies = {}
	for index, entry in ipairs(entries) do
		local copy = {}
		for key, value in pairs(entry) do copy[key] = value end
		copy.craftsLeft, copy.craftsTo = nil, nil
		copies[index] = copy
	end
	return copies
end

-- Puts a recipe back on its range of your path ({ spellID, makesKey, from, to }): the steps there give it those points,
-- but a swap keeps its own.
function Planner.PutPathStep(routePlan, entry)
	local pieces = { { from = entry.from, to = entry.to } }
	for _, swap in ipairs(routePlan.swaps or {}) do
		local cut = {}
		for _, piece in ipairs(pieces) do
			if swap.to <= piece.from or swap.from >= piece.to then
				cut[#cut + 1] = piece
			else
				if piece.from < swap.from then cut[#cut + 1] = { from = piece.from, to = swap.from } end
				if swap.to < piece.to then cut[#cut + 1] = { from = swap.to, to = piece.to } end
			end
		end
		pieces = cut
	end
	local steps = routePlan.pathSteps
	for _, piece in ipairs(pieces) do
		local kept = {}
		for _, saved in ipairs(steps) do
			if saved.to <= piece.from or saved.from >= piece.to then
				kept[#kept + 1] = saved
			else
				if saved.from < piece.from then
					local head = copyEntries({ saved })[1]
					head.to, head.autoTo, head.craftsLeft, head.craftsTo = piece.from, nil, saved.craftsLeft, saved.craftsTo
					kept[#kept + 1] = head
				end
				if saved.to > piece.to then
					local tail = copyEntries({ saved })[1]
					tail.from = piece.to
					kept[#kept + 1] = tail
				end
			end
		end
		kept[#kept + 1] = { spellID = entry.spellID, makesKey = entry.makesKey, from = piece.from, to = piece.to }
		steps = kept
	end
	table.sort(steps, function(a, b) return a.from < b.from end)
	routePlan.pathSteps = steps
end

-- A swap whose range is behind your skill is done: the path has nothing left to keep for it.
function Planner.DropDoneSwaps(routePlan, skill)
	if not routePlan.swaps then return end
	local left = {}
	for _, swap in ipairs(routePlan.swaps) do
		if swap.to > skill then left[#left + 1] = swap end
	end
	routePlan.swaps = #left > 0 and left or nil
end

-- A blacklisted recipe leaves your path: its steps and swaps wait in blockedSteps, and come back to their range when
-- it is off the blacklist again. Each change keeps the path before it.
function Planner.FollowBlacklist(routePlan)
	local blocked = ForeverPlannerDB.blockedRecipes
	local waiting = {}
	for _, item in ipairs(routePlan.blockedSteps or {}) do
		if blocked[item.spellID] then
			waiting[#waiting + 1] = item
		else
			-- Its steps first: PutPathStep keeps clear of every swap, its own too.
			for _, step in ipairs(item.steps) do Planner.PutPathStep(routePlan, step) end
			for _, swap in ipairs(item.swaps or {}) do
				local isCovered = false
				for _, other in ipairs(routePlan.swaps or {}) do
					if other.from < swap.to and swap.from < other.to then isCovered = true end
				end
				if not isCovered then
					routePlan.swaps = routePlan.swaps or {}
					routePlan.swaps[#routePlan.swaps + 1] = swap
				end
			end
		end
	end
	local kept, movedBySpell, movedSpells = {}, {}, {}
	for _, saved in ipairs(routePlan.pathSteps) do
		if blocked[saved.spellID] then
			if not movedBySpell[saved.spellID] then
				movedBySpell[saved.spellID] = {}
				movedSpells[#movedSpells + 1] = saved.spellID
			end
			table.insert(movedBySpell[saved.spellID], saved)
		else
			kept[#kept + 1] = saved
		end
	end
	for _, spellID in ipairs(movedSpells) do
		local swapsKept, swapsMoved = {}, {}
		for _, swap in ipairs(routePlan.swaps or {}) do
			if swap.spellID == spellID then swapsMoved[#swapsMoved + 1] = swap else swapsKept[#swapsKept + 1] = swap end
		end
		routePlan.swaps = #swapsKept > 0 and swapsKept or nil
		waiting[#waiting + 1] = { spellID = spellID, steps = movedBySpell[spellID], swaps = #swapsMoved > 0 and swapsMoved or nil }
	end
	if #movedSpells > 0 then routePlan.pathSteps = kept end
	routePlan.blockedSteps = #waiting > 0 and waiting or nil
end

-- The points your saved path has no step for (a raised goal, a blacklisted recipe's range, a shorter step end) take
-- the steps the path planned there, once: from then on they keep their recipes too.
function Planner.FillPath(routePlan, steps)
	local saved, isAdded = routePlan.pathSteps, false
	for _, step in ipairs(steps) do
		local point = step.from
		while point < step.to do
			local cover
			for _, entry in ipairs(saved) do
				if entry.from <= point and point < entry.to then cover = entry end
			end
			if cover then
				point = cover.to
			else
				local runEnd = step.to
				for _, entry in ipairs(saved) do
					if entry.from > point and entry.from < runEnd then runEnd = entry.from end
				end
				saved[#saved + 1] = { spellID = step.spellID, makesKey = step.makesKey, from = point, to = runEnd }
				isAdded = true
				point = runEnd
			end
		end
	end
	if isAdded then table.sort(saved, function(a, b) return a.from < b.from end) end
end

-- Your planned crafts on the current step are kept on its saved path step (craftsLeft): the crafts left when it first
-- shows, one less per craft, more by Add crafts. Skill-ups never change them, so the plan holds while you craft.
local function savedStepAt(routePlan, spellID, skill)
	for _, saved in ipairs(routePlan.pathSteps) do
		if saved.spellID == spellID and saved.from <= skill and skill < saved.to then return saved end
	end
end

-- Made reagents count for skill points (step.extras) only while they are still to make: not once your copies cover the
-- step and nothing is left to make more from.
local function extrasToMake(step, stock)
	local extras
	for _, make in ipairs(step.makes or {}) do
		local canMake = Planner.HaveCount(stock, make.itemID) < step.crafts * make.count
		if not canMake then
			canMake = true
			for _, inner in ipairs(make.recipe.reagents) do canMake = canMake and Planner.HaveCount(stock, inner.itemID) >= inner.count end
		end
		if make.isSame and canMake then
			extras = extras or {}
			extras[#extras + 1] = { colors = make.recipe.colors, count = make.count, spellID = make.recipe.spellID }
		end
	end
	return extras
end

function Planner.PlanStepCrafts(routePlan, step, skill, stock)
	if step.makes then step.extras = extrasToMake(step, stock) end
	local saved = savedStepAt(routePlan, step.spellID, skill)
	step.plannedCrafts = nil
	if not saved then return end
	-- Planned for another step end (your end, the path filled after it, a goal): plan again. The step starts at your skill.
	if saved.craftsTo ~= step.to then saved.craftsLeft, saved.craftsTo = nil, step.to end
	saved.craftsLeft = saved.craftsLeft or step.makes and Planner.CraftsFor(step.colors, skill, step.to, step.extras) or Planner.CraftsLeft(step, skill)
	step.plannedCrafts = saved.craftsLeft
end

-- A craft of the open profession (History.lua): one planned craft less on your own path's step at your skill. Its
-- reagents leave the bags a moment after the cast, so the count goes down at the next bag update
-- (Planner.ApplyStepCrafts): a reagent's have and need change in the same redraw.
local craftedSteps = {}
function Planner.NoteStepCraft(spellID)
	local skillLine = Planner.OpenProfessionSkillLine()
	for _, route in pairs(Planner.routes) do
		if route.skillLine == skillLine then
			for _, profession in ipairs(Planner.ReadProfessions()) do
				local saved = profession.skillLine == skillLine and savedStepAt(Planner.RoutePlan("self", route.name), spellID, profession.rank)
				if saved and saved.craftsLeft then craftedSteps[#craftedSteps + 1] = saved end
			end
		end
	end
end
function Planner.ApplyStepCrafts()
	if #craftedSteps == 0 then return end
	for _, saved in ipairs(craftedSteps) do
		if saved.craftsLeft and saved.craftsLeft > 0 then saved.craftsLeft = saved.craftsLeft - 1 end
	end
	craftedSteps = {}
	Planner.RequestRefresh("plan")
end

-- Add crafts: the planned crafts ran out below the step's end.
function Planner.AddStepCrafts(routePlan, step, skill, count)
	local saved = savedStepAt(routePlan, step.spellID, skill)
	if saved then saved.craftsLeft = (saved.craftsLeft or 0) + count end
end

-- The end the path chose for a step whose end you set yourself, else nil.
function Planner.StepAutoEnd(routePlan, step)
	local saved = savedStepOf(routePlan, step)
	-- The path can carry the run on to the same end when nothing else is left there: not edited then.
	return saved and saved.autoTo ~= step.to and saved.autoTo or nil
end

-- Whether a step of your path ends where you set it, not where the path chose.
function Planner.IsStepEndEdited(routePlan, step)
	return Planner.StepAutoEnd(routePlan, step) ~= nil
end

----------------------------------------------------------------------------------------------------
-- The shopping list
----------------------------------------------------------------------------------------------------
-- One row per item the steps to the goal need, in route order, in the section where it is cheapest now. What an earlier
-- step makes counts for the later ones. craftLimit: buy for only the first this many crafts; nil for all.

-- What crafts of a step take: { reagent, count, perCraft } each, see ShoppingRows. A reagent the step makes is one need
-- with its make: it comes first from what earlier steps make (madeByRoute), then from the copies you own that earlier
-- steps left (ownedLeft, shared); the rest (toMake) is not in its count but made from the maker's reagents (madeFor,
-- madeCrafts: that make and how many of it they are for). useCount: all the crafts take of it, for USED IN.
local function stepNeeds(step, crafts, stock, ownedLeft, madeByRoute)
	local needs = {}
	-- A reagent used as it is takes from the copies you own too, so a later step that makes it counts what is left.
	local function useOwned(itemID, count)
		local owned = ownedLeft[itemID] or Planner.HaveCount(stock, itemID)
		ownedLeft[itemID] = math.max(0, owned - math.max(0, count - (madeByRoute[itemID] or 0)))
	end
	if not step.makes then
		for _, reagent in ipairs(step.reagents) do
			needs[#needs + 1] = { reagent = reagent, count = crafts * reagent.count, perCraft = reagent.count }
			useOwned(reagent.itemID, crafts * reagent.count)
		end
		return needs
	end
	local madeBy = {}
	for _, make in ipairs(step.makes) do madeBy[make.itemID] = make end
	for _, reagent in ipairs(step.source.reagents) do
		local make, count = madeBy[reagent.itemID], crafts * reagent.count
		if make then
			local fromRoute = math.min(madeByRoute[reagent.itemID] or 0, count)
			local owned = ownedLeft[reagent.itemID] or Planner.HaveCount(stock, reagent.itemID)
			local fromOwned = math.min(owned, count - fromRoute)
			ownedLeft[reagent.itemID] = owned - fromOwned
			local toMake = count - fromRoute - fromOwned
			needs[#needs + 1] = { reagent = reagent, count = count - toMake, perCraft = reagent.count, make = make, toMake = toMake, useCount = count }
			for _, inner in ipairs(make.recipe.reagents) do
				needs[#needs + 1] = { reagent = inner, count = toMake * inner.count, perCraft = inner.count, madeFor = make, madeCrafts = toMake }
			end
		else
			needs[#needs + 1] = { reagent = reagent, count = count, perCraft = reagent.count }
			useOwned(reagent.itemID, count)
		end
	end
	return needs
end

-- rankItems: what the ranks of these steps take, a book or a quest's items, like reagents with counts.
-- spareChance: Skill up only, Planner.spareReagentChance when settings.buysSpareReagents, else 0; each step the craft limit covers whole gets its
-- Planner.SpareCrafts on top, so bad luck does not send you back to AH.
local vendorTripMargin = 500

function Planner.ShoppingRows(stepsToGoal, skill, stock, craftLimit, rankItems, spareChance)
	local rows, rowByItemID, madeByRoute = {}, {}, {}
	local craftsByStep, spareByStep, craftsLeft = {}, {}, craftLimit or math.huge
	for _, step in ipairs(stepsToGoal) do
		local stepCrafts = Planner.CraftsLeft(step, skill)
		craftsByStep[step] = math.min(stepCrafts, craftsLeft)
		craftsLeft = craftsLeft - craftsByStep[step]
		if spareChance and craftsByStep[step] == stepCrafts and stepCrafts > 0 then
			spareByStep[step] = Planner.SpareCrafts(step, skill, spareChance)
			craftsByStep[step] = stepCrafts + spareByStep[step]
		end
	end
	local function rowFor(itemID, name)
		if not rowByItemID[itemID] then
			rowByItemID[itemID] = { itemID = itemID, name = name, need = 0 }
			rows[#rows + 1] = rowByItemID[itemID]
		end
		return rowByItemID[itemID]
	end
	for _, step in ipairs(stepsToGoal) do
		local recipe = step.source
		if not step.isKnown and recipe.patternItemID and craftsByStep[step] > 0 then
			local row = rowFor(recipe.patternItemID, "Pattern: " .. recipe.name)
			row.need, row.isPattern, row.patternRecipe = 1, true, recipe
		end
		for _, make in ipairs(step.makes or {}) do
			local maker = make.recipe
			if not make.isKnown and maker.patternItemID and craftsByStep[step] > 0 then
				local row = rowFor(maker.patternItemID, "Pattern: " .. maker.name)
				row.need, row.isPattern, row.patternRecipe = 1, true, maker
			end
		end
		-- One camp tool for the whole list.
		local tool = Planner.CampTool(recipe)
		if tool and craftsByStep[step] > 0 then
			local row = rowFor(tool.itemID, tool.name)
			row.need, row.reagent, row.campTool = 1, { itemID = tool.itemID, name = tool.name }, tool
		end
	end
	for _, item in ipairs(rankItems or {}) do
		local row = rowFor(item.itemID, item.name)
		row.need, row.reagent = row.need + item.count, item
	end
	-- What each row is for (row.uses, the tile tooltip's USED IN): a step, or a made reagent of all steps (its crafts
	-- summed, isMade). { name, itemID, spellID, crafts, spare, perCraft, count }; count is what it adds to the row's need.
	-- key: the step, or the made reagent's item id.
	local useByRow = {}
	local function addUse(row, key, name, itemID, spellID, spare, perCraft, isMade, crafts, count)
		local byKey = useByRow[row]
		if not byKey then
			byKey = {}
			useByRow[row], row.uses = byKey, {}
		end
		local use = byKey[key]
		if not use then
			use = { name = name, itemID = itemID, spellID = spellID, perCraft = perCraft, crafts = 0, spare = 0, count = 0 }
			byKey[key] = use
			row.uses[#row.uses + 1] = use
		end
		use.crafts, use.spare, use.count = use.crafts + crafts, use.spare + spare, use.count + count
		use.isMade = use.isMade or isMade
	end
	local ownedLeft = {}
	for _, step in ipairs(stepsToGoal) do
		local crafts = craftsByStep[step]
		for _, need in ipairs(stepNeeds(step, crafts, stock, ownedLeft, madeByRoute)) do
			local reagent, count = need.reagent, need.count
			local fromRoute = math.min(madeByRoute[reagent.itemID] or 0, count)
			if fromRoute > 0 then madeByRoute[reagent.itemID] = madeByRoute[reagent.itemID] - fromRoute end
			local row = rowFor(reagent.itemID, reagent.name)
			row.need, row.reagent = row.need + count - fromRoute, reagent
			if need.make then row.make, row.toMake = row.make or need.make, (row.toMake or 0) + need.toMake end
			-- What this use adds to the row's need and what is made of it: what earlier steps make is not in it.
			local used = (need.useCount or count) - fromRoute
			local made = need.madeFor
			if made and used > 0 then
				addUse(row, made.itemID, made.recipe.name, made.itemID, made.recipe.spellID, 0, need.perCraft, true, need.madeCrafts, used)
			elseif not made and used > 0 then
				-- A step that crafts a reagent you also make for later steps shares its row (Bolt of Runecloth).
				addUse(row, step.itemID or step, step.recipe, step.itemID, step.source.spellID, spareByStep[step] or 0, need.perCraft, false, crafts, used)
			end
		end
		if step.itemID then madeByRoute[step.itemID] = (madeByRoute[step.itemID] or 0) + crafts end
	end
	return Planner.PriceShoppingRows(rows, stock)
end

-- Prices the rows of a shopping list, for both tabs: what you have, what to buy, AH or vendor, the section and the line
-- total. A row: { itemID, name, need } with reagent ({ vendor, vendorPrice }) or isPattern and patternRecipe; a
-- reagent the path makes also has make and toMake (made, not in need), and Professions rows have uses (USED IN).
-- Returns the rows with a need, in order.
function Planner.PriceShoppingRows(rows, stock)
	local neededRows = {}
	-- At a vendor that sells the item for gold there is no trip to weigh: it wins when it saves at all.
	local soldHere = {}
	if Planner.isMerchantOpen then
		for index = 1, GetMerchantNumItems() do
			local itemID = GetMerchantItemID(index)
			local info = itemID and C_MerchantFrame.GetItemInfo(index)
			if info and info.price > 0 and not info.hasExtendedCost and info.numAvailable ~= 0 then soldHere[itemID] = true end
		end
	end
	for _, row in ipairs(rows) do
		row.bags, row.bank, row.inMail = stock.carriedBags[row.itemID] or 0, stock.bank[row.itemID] or 0, stock.inMail[row.itemID] or 0
		row.have = row.bags + row.bank + row.inMail
		-- A gear piece to buy: the slot is not done, so the one you have is not it (another suffix, or a piece the
		-- band cannot wear yet).
		if row.isPiece then row.bags, row.bank, row.inMail, row.have = 0, 0, 0, 0 end
		if row.boughtCount then row.inMail, row.have = row.boughtCount, row.boughtCount end
		row.buy = math.max(0, row.need - row.have)
		local isVendorItem, vendorPrice
		if row.isPattern then
			local recipe = row.patternRecipe
			isVendorItem = recipe.learn == "vendor" or recipe.learn == "bop"
			vendorPrice = isVendorItem and recipe.cost or nil
		else
			isVendorItem = row.reagent.vendor
			vendorPrice = isVendorItem and (Planner.VendorPrice(row.itemID) or row.reagent.vendorPrice) or nil
		end
		local auctionPrice
		if row.isPiece then auctionPrice = row.piecePrice else auctionPrice = Planner.ItemAuctionPrice(row.itemID) end
		row.vendorPrice, row.auctionPrice = vendorPrice, auctionPrice
		-- At AH what the line costs now, else what it costs when you get there.
		if row.isPiece or row.isPattern then row.auctionTotal = auctionPrice and auctionPrice * row.buy
		else row.auctionTotal = Planner.AuctionCost(row.itemID, row.buy) end
		if auctionPrice and not vendorPrice and not row.isPiece then Planner.NotePlanCount(row.itemID, row.need) end
		-- The whole line, not one item: when AH costs under 5s more in all, the trip to the vendor is not worth it.
		local tripMargin = soldHere[row.itemID] and 1 or vendorTripMargin
		local isAuctionCloseEnough = auctionPrice and (not vendorPrice or row.auctionTotal - vendorPrice * row.buy < tripMargin)
		local where = (isAuctionCloseEnough or not isVendorItem) and "ah" or "vendor"
		row.unitPrice = where == "ah" and auctionPrice or vendorPrice
		-- A reagent the path makes (row.toMake, not in row.need) is never bought: with nothing to buy it is crafted. A step
		-- that uses it as it is still buys what it lacks, and the tile shows that.
		if row.buy == 0 and (row.toMake or 0) > 0 then
			row.section, row.unitPrice = "craft", nil
		elseif row.buy > 0 or row.inMail > 0 then
			row.section = where
		else
			row.section = "bags"
			row.unitPrice = Planner.SaleValue(row.itemID)
		end
		-- At AH the price each is the average of what the line takes, not the cheapest listing.
		if row.section == "ah" and row.buy > 0 and row.auctionTotal then row.unitPrice = math.ceil(row.auctionTotal / row.buy) end
		row.total = row.section == "ah" and row.auctionTotal or row.unitPrice and row.unitPrice * row.buy or nil
		if row.need > 0 or (row.toMake or 0) > 0 then neededRows[#neededRows + 1] = row end
	end
	return neededRows
end

-- The prices of a path far above AH usual (Planner.PriceSpikeUsual): what the shopping list buys at AH and what the
-- steps sell at AH, each only when it is at least 1g over usual in all, so a cheap pattern never warns. A vendor item
-- never spikes: the vendor caps its price. Usual is made of each day's lowest price, so the lowest now is compared. { byStep, itemIDs }: each step's spikes by step key, a list of { itemID,
-- name, price, usual, isSale } that the route row and its open panel name, and the set of spiked items. Each spiked
-- shopping row gets spikeUsual, for its tile and the Buy button. isBuysOnly (the mini planner's state): only the rows,
-- for the Buy button.
function Planner.PathPriceSpikes(steps, skill, shoppingRows, isBuysOnly)
	local spikes = { byStep = {}, itemIDs = {} }
	local function addSpike(step, spike)
		local key = Planner.StepKey(step)
		spikes.byStep[key] = spikes.byStep[key] or {}
		table.insert(spikes.byStep[key], spike)
		spikes.itemIDs[spike.itemID] = true
	end
	for _, row in ipairs(shoppingRows) do
		local usual = row.section == "ah" and row.buy > 0 and not row.vendorPrice and Planner.PriceSpikeUsual(row.itemID, row.auctionPrice)
		if usual and row.buy * (row.unitPrice - usual) < spikeFloor then usual = nil end
		row.spikeUsual = usual or nil
		if usual and not isBuysOnly then
			spikes.itemIDs[row.itemID] = true
			for _, step in ipairs(steps) do
				local isUsed = row.isPattern and step.source == row.patternRecipe
				for _, make in ipairs(step.makes or {}) do
					if row.isPattern and make.recipe == row.patternRecipe then isUsed = true end
				end
				for _, reagent in ipairs(step.reagents or {}) do
					if reagent.itemID == row.itemID then isUsed = true end
				end
				if isUsed then
					addSpike(step, { itemID = row.itemID, name = row.name, price = row.unitPrice, usual = usual })
					-- A pattern is paid once, by the first step that uses it.
					if row.isPattern then break end
				end
			end
		end
	end
	if isBuysOnly then return spikes end
	local keep = 1 - Planner.auctionCut
	for _, step in ipairs(steps) do
		local count = step.itemID and step.auctionCrafts and math.min(step.auctionCrafts, math.max(0, Planner.CraftsLeft(step, skill) - (step.neededCrafts or 0))) or 0
		local now = count > 0 and Planner.ItemAuctionPrice(step.itemID)
		local usual = now and Planner.PriceSpikeUsual(step.itemID, now)
		local gap = usual and now * keep - math.max(usual * keep, step.money.restValue or 0)
		if gap and count * gap >= spikeFloor then
			addSpike(step, { itemID = step.itemID, name = step.recipe, price = now, usual = usual, isSale = true })
		end
	end
	return spikes
end

-- What the steps to the goal of a profession take from the bags, bank and mail (item id to count), saved per planned character
-- and route each time the Professions tab works them out, for Selling to keep. A profession not shown since
-- a change keeps its last saved needs.
Planner.professionNeedsVersion = 0

function Planner.SaveProfessionNeeds(guid, routeName, rows)
	local planSettings = Planner.PlanSettings(guid)
	planSettings.professionNeeds = planSettings.professionNeeds or {}
	local needs, old, isSame = {}, planSettings.professionNeeds[routeName] or {}, true
	for _, row in ipairs(rows) do
		local count = row.need
		if count > 0 then
			needs[row.itemID] = count
			if old[row.itemID] ~= count then isSame = false end
		end
	end
	for itemID in pairs(old) do
		if not needs[itemID] then isSame = false end
	end
	-- Worked out and nothing needed is saved too (empty): without it the route's own reagents stay (SellMarks.lua).
	if isSame and planSettings.professionNeeds[routeName] then return end
	planSettings.professionNeeds[routeName] = needs
	Planner.professionNeedsVersion = Planner.professionNeedsVersion + 1
end

-- The saved needs of every profession of a character: { total = item id to count, byRoute = route name to its needs }.
function Planner.ProfessionNeeds(guid)
	local total, byRoute = {}, Planner.PlanSettings(guid).professionNeeds or {}
	for _, needs in pairs(byRoute) do
		for itemID, count in pairs(needs) do total[itemID] = (total[itemID] or 0) + count end
	end
	return { total = total, byRoute = byRoute }
end

-- The rows of one section, and what is still to buy there: { rows, total, toBuy (rows with buy > 0), unpriced }.
function Planner.ShoppingSection(rows, section)
	local result = { rows = {}, total = 0, toBuy = 0, inMail = 0 }
	for _, row in ipairs(rows) do
		if row.section == section then
			result.rows[#result.rows + 1] = row
			if row.buy > 0 then
				result.toBuy = result.toBuy + 1
				if row.total then result.total = result.total + row.total else result.unpriced = (result.unpriced or 0) + 1 end
			end
			result.inMail = result.inMail + row.inMail
		end
	end
	return result
end

----------------------------------------------------------------------------------------------------
-- The action bar: one button that follows where the player is.
----------------------------------------------------------------------------------------------------
-- "130 Silken Thread and 69 Fine Thread", "3 items".
local function itemsText(entries)
	if #entries > 2 then return #entries .. " items" end
	local parts = {}
	for _, entry in ipairs(entries) do parts[#parts + 1] = entry.count .. " " .. entry.name end
	return table.concat(parts, " and ")
end

-- Every item by name, for the craft notice: "10 Wild Steelbloom, 10 Goldthorn and 10 Leaded Vial"; "12 items" past 3,
-- so the notice's 4 lines hold it.
local function allItemsText(entries)
	if #entries > 3 then return #entries .. " items" end
	local parts = {}
	for _, entry in ipairs(entries) do parts[#parts + 1] = entry.count .. " " .. entry.name end
	local last = table.remove(parts)
	return #parts > 0 and (table.concat(parts, ", ") .. " and " .. last) or last
end
Planner.AllItemsText = allItemsText

-- The crafts you can make now from your bags, up to the step's crafts left.
function Planner.CraftCount(step, skill, bagCounts, skillCap)
	-- Past your cap a craft gives no skill: only the crafts up to it.
	local count = Planner.CraftsLeft(step, skill)
	if skillCap and skillCap < step.to then
		local from = math.max(skill, step.from)
		local toCap = skillCap <= from and 0 or step.colors and Planner.CraftsFor(step.colors, from, skillCap, step.extras)
			or math.ceil(step.crafts * (skillCap - from) / (step.to - step.from))
		count = math.min(count, toCap)
	end
	for _, reagent in ipairs(bagCounts and step.reagents or {}) do count = math.min(count, math.floor((bagCounts[reagent.itemID] or 0) / reagent.count)) end
	return count
end

-- What the open vendor sells of the vendor rows still to buy: never more than needed, rounded up to the vendor's
-- bundle and capped by limited stock. Items with another currency are left out. An AH row the vendor sells is bought
-- here too when it costs at most 1g more than at AH: you stand at the vendor, AH is a trip away.
local vendorOverAuctionLimit = 10000
function Planner.MerchantOffers(rows)
	local indexByItemID = {}
	for index = 1, GetMerchantNumItems() do
		local itemID = GetMerchantItemID(index)
		if itemID and not indexByItemID[itemID] then indexByItemID[itemID] = index end
	end
	local offers = {}
	for _, row in ipairs(rows) do
		local index = (row.section == "vendor" or row.section == "ah") and row.buy > 0 and indexByItemID[row.itemID]
		local info = index and C_MerchantFrame.GetItemInfo(index)
		if info and info.price > 0 and not info.hasExtendedCost and info.numAvailable ~= 0 then
			local stackCount = math.max(1, info.stackCount or 1)
			local count = info.numAvailable > 0 and math.min(row.buy, info.numAvailable) or row.buy
			count = math.ceil(count / stackCount) * stackCount
			local total = count / stackCount * info.price
			if row.section == "vendor" or not row.total or total <= row.total + vendorOverAuctionLimit then
				offers[#offers + 1] = { index = index, itemID = row.itemID, name = Planner.ItemName(row), count = count, stackCount = stackCount,
					bundlePrice = info.price, perClick = math.max(stackCount, GetMerchantItemMaxStack(index) or stackCount), total = total }
			end
		end
	end
	return offers
end

-- Free slots per bag family: 0 for plain bags, else a quiver's or a pouch's family (C_Container.GetContainerNumFreeSlots).
local function freeBagSlots()
	local free = { [0] = 0 }
	for bag = 0, NUM_BAG_SLOTS do
		local slots, bagFamily = C_Container.GetContainerNumFreeSlots(bag)
		free[bagFamily or 0] = (free[bagFamily or 0] or 0) + (slots or 0)
	end
	return free
end

-- Takes count slots for an item: a special bag its family fits first (arrows in a quiver), then plain bags. False
-- when they do not hold it, nothing taken.
local function takeBagSlots(free, itemID, count)
	local getFamily = C_Item.GetItemFamily or GetItemFamily
	local itemFamily = getFamily and getFamily(itemID) or 0
	local fitting = {}
	for bagFamily, slots in pairs(free) do
		if bagFamily ~= 0 and itemFamily and bit.band(itemFamily, bagFamily) ~= 0 then fitting[#fitting + 1] = bagFamily end
	end
	local room = free[0]
	for _, bagFamily in ipairs(fitting) do room = room + free[bagFamily] end
	if count > room then return false end
	for _, bagFamily in ipairs(fitting) do
		local taken = math.min(count, free[bagFamily])
		free[bagFamily], count = free[bagFamily] - taken, count - taken
	end
	free[0] = free[0] - count
	return true
end

-- Buys each offer in as many clicks as it takes, the most per click (BuyMerchantItem). Stops before a click your money
-- or bag space cannot take. Returns what it bought and why it stopped: nil, "money" or "bags".
function Planner.BuyFromMerchant(offers)
	if InCombatLockdown() or not Planner.isMerchantOpen then return {}, nil end
	local moneyLeft, freeSlots, bagCounts = GetMoney(), freeBagSlots(), Planner.CountBagItems()
	local bought, stopReason = {}, nil
	for _, offer in ipairs(offers) do
		local stackSize = math.max(1, select(8, C_Item.GetItemInfo(offer.itemID)) or offer.perClick)
		local carried = bagCounts[offer.itemID] or 0
		local room = carried % stackSize > 0 and stackSize - carried % stackSize or 0
		local left, boughtCount = offer.count, 0
		while left > 0 do
			local count = math.ceil(math.min(left, offer.perClick) / offer.stackCount) * offer.stackCount
			local cost = count / offer.stackCount * offer.bundlePrice
			local slotsNeeded = math.max(0, math.ceil((count - room) / stackSize))
			if cost > moneyLeft then stopReason = "money" end
			if not stopReason and not takeBagSlots(freeSlots, offer.itemID, slotsNeeded) then stopReason = "bags" end
			if stopReason then break end
			BuyMerchantItem(offer.index, count)
			moneyLeft, left, boughtCount = moneyLeft - cost, left - count, boughtCount + count
			room = room + slotsNeeded * stackSize - count
		end
		if boughtCount > 0 then bought[#bought + 1] = { name = offer.name, count = boughtCount } end
		if stopReason then break end
	end
	if #bought > 0 then Planner.Print("bought " .. itemsText(bought) .. ".") end
	if stopReason then Planner.Print(stopReason == "money" and "stopped: not enough money for the next stack." or "stopped: your bags are full.") end
	return bought, stopReason
end

-- Whether a trainer service is this rank of this profession: "Expert" with "Leatherworking", or "Expert Leatherworker".
local function isRankService(name, subText, route, rank)
	local text = name .. " " .. (subText or "")
	return text:find(rank.name, 1, true) ~= nil and text:find(route.name:sub(1, #route.name - 3), 1, true) ~= nil
end

-- What the open trainer can teach now for this route: the next rank, and the recipes of the path's steps you do not
-- know yet that are taught by trainers. { index, name, cost, isRank } each, the rank first.
function Planner.TrainerServices(route, profession, steps)
	local nextRank = Planner.NextRank(route, profession.max)
	local wanted = {}
	for _, step in ipairs(steps) do
		if not step.isKnown and step.source.learn == "trainer" then wanted[step.recipe] = true end
		for _, make in ipairs(step.makes or {}) do
			if not make.isKnown and make.recipe.learn == "trainer" then wanted[make.recipe.name] = true end
		end
	end
	local services = {}
	for index = 1, GetNumTrainerServices() do
		local name, serviceType, _, _, subText = GetTrainerServiceInfo(index)
		if name and serviceType == "available" then
			local isRank = nextRank ~= nil and isRankService(name, subText, route, nextRank)
			if isRank or wanted[name] then
				local service = { index = index, name = isRank and nextRank.name or name, cost = GetTrainerServiceCost(index) or 0, isRank = isRank }
				table.insert(services, isRank and 1 or #services + 1, service)
			end
		end
	end
	return services
end

-- The trainer button's click: the rank first, then the recipes, as far as your money goes. The game may renumber
-- the list after a purchase, so the highest index goes first.
function Planner.TrainServices(services)
	if InCombatLockdown() or not Planner.isTrainerOpen then return {} end
	local moneyLeft, picked = GetMoney(), {}
	for _, service in ipairs(services) do
		if service.cost <= moneyLeft then
			picked[#picked + 1] = service
			moneyLeft = moneyLeft - service.cost
		end
	end
	local byIndex = {}
	for _, service in ipairs(picked) do byIndex[#byIndex + 1] = service end
	table.sort(byIndex, function(first, second) return first.index > second.index end)
	for _, service in ipairs(byIndex) do BuyTrainerService(service.index) end
	if #picked < #services then Planner.Print("stopped: not enough money to train the rest.") end
	return picked
end

-- "Train Artisan and 3 recipes", "Train Heavy Armor Kit", and the total.
function Planner.TrainLabel(services)
	local rankName, recipeCount, recipeName, total = nil, 0, nil, 0
	for _, service in ipairs(services) do
		total = total + service.cost
		if service.isRank then rankName = service.name else recipeCount, recipeName = recipeCount + 1, service.name end
	end
	local recipes = recipeCount == 1 and recipeName or (recipeCount .. " recipes")
	local what = rankName and (recipeCount > 0 and (rankName .. " and " .. recipes) or rankName) or recipes
	return "Train " .. what, total
end

-- Crafts the step's recipe, as many as the bags allow (C_TradeSkillUI.CraftRecipe). With skillLine the queue stops at
-- the step's end or your max skill (History.lua), so lucky skill-ups waste no crafts. spellID: a reagent the step makes
-- for itself.
function Planner.CraftStep(step, count, skillLine, spellID, skillCap)
	if InCombatLockdown() or count < 1 then return false end
	Planner.craftStop = skillLine and { skillLine = skillLine, skill = math.min(step.to, skillCap or step.to) } or nil
	C_TradeSkillUI.CraftRecipe(spellID or step.spellID, count)
	Planner.StartCraftBar(spellID or step.spellID, count)
	return true
end

-- The Craft button's tooltip: where the queue stops (Planner.CraftStep) and that the rest is cancelled.
function Planner.CraftStopTooltip(state)
	local reason = state.stopReason or state.stopSkill == state.skillMax and "your max skill"
		or state.stopSkill == state.skillCap and "one below your max skill" or "the end of this step"
	return "Stops at " .. state.stopSkill .. ", " .. reason .. ". The crafts left are cancelled and their reagents stay in your bags."
end

-- Vendors are not in this client's data, so each open vendor that sells a route reagent is saved for that item, account
-- wide: ForeverPlannerDB.vendorsByItem, item id to { name, zone, x, y }. The last vendor seen wins. So is the stock of
-- each pattern it sells. A bop pattern the data puts at this vendor but missing from its full list is sold out: the game
-- hides a limited item while it has none. Not one that needs favor or a quest (the game hides it then too), and not
-- one the vendor showed with no limit before.
local routeReagentIDs, patternItemIDs, bopPatternIDsByVendor
function Planner.SaveRouteVendors()
	if not routeReagentIDs then
		routeReagentIDs, patternItemIDs, bopPatternIDsByVendor = {}, {}, {}
		for _, recipes in pairs(Planner.recipes) do
			for _, recipe in ipairs(recipes) do
				for _, reagent in ipairs(recipe.reagents) do routeReagentIDs[reagent.itemID] = true end
				if recipe.patternItemID then patternItemIDs[recipe.patternItemID] = true end
				if recipe.learn == "bop" and recipe.patternItemID and not recipe.needs then
					for _, source in ipairs(recipe.sources or {}) do
						if source.kind == "vendor" then
							bopPatternIDsByVendor[source.name] = bopPatternIDsByVendor[source.name] or {}
							bopPatternIDsByVendor[source.name][recipe.patternItemID] = true
						end
					end
				end
			end
		end
		for _, recipe in ipairs(Planner.poisons and Planner.poisons.recipes or {}) do
			for _, reagent in ipairs(recipe.reagents) do routeReagentIDs[reagent.itemID] = true end
		end
	end
	local npcName, mapID = UnitName("npc"), C_Map.GetBestMapForUnit("player")
	local mapInfo = mapID and C_Map.GetMapInfo(mapID)
	if not (npcName and mapInfo) then return end
	local vendor = { name = npcName, zone = mapInfo.name }
	local position = C_Map.GetPlayerMapPosition(mapID, "player")
	if position then
		local x, y = position:GetXY()
		vendor.x, vendor.y = math.floor(x * 1000 + 0.5) / 10, math.floor(y * 1000 + 0.5) / 10
	end
	local itemCount = GetMerchantNumItems()
	local isFiltered = GetMerchantFilter and LE_LOOT_FILTER_ALL and GetMerchantFilter() ~= LE_LOOT_FILTER_ALL
	local soldItemIDs, listedPatternIDs, isListComplete = {}, {}, itemCount > 0 and not isFiltered
	for index = 1, itemCount do
		local itemID = GetMerchantItemID(index)
		if not itemID then isListComplete = false end
		if itemID and routeReagentIDs[itemID] then
			ForeverPlannerDB.vendorsByItem[itemID] = vendor
			soldItemIDs[itemID] = true
		elseif itemID and patternItemIDs[itemID] then
			local stockByVendor = ForeverPlannerDB.patternStockByItem[itemID] or {}
			stockByVendor[npcName] = C_MerchantFrame.GetItemInfo(index).numAvailable
			ForeverPlannerDB.patternStockByItem[itemID] = stockByVendor
			listedPatternIDs[itemID] = true
		end
	end
	for patternID in pairs(isListComplete and bopPatternIDsByVendor[npcName] or {}) do
		local stockByVendor = ForeverPlannerDB.patternStockByItem[patternID] or {}
		if not listedPatternIDs[patternID] and stockByVendor[npcName] ~= -1 then
			stockByVendor[npcName] = 0
			ForeverPlannerDB.patternStockByItem[patternID] = stockByVendor
		end
	end
	ForeverPlannerDB.vendorItemsByPlace[vendor.name .. ", " .. vendor.zone] = soldItemIDs
end

-- Planner.vendors (Data/Vendors.lua) by item id, for this character's faction.
local dataVendorsByItemID, dataVendorsSource
local noVendors = {}
local function dataVendorsFor(itemID)
	if dataVendorsSource ~= Planner.vendors then
		dataVendorsByItemID, dataVendorsSource = {}, Planner.vendors
		local faction = UnitFactionGroup("player")
		for _, vendor in ipairs(Planner.vendors or {}) do
			if not vendor.faction or vendor.faction == faction then
				for _, vendorItemID in ipairs(vendor.itemIDs) do
					dataVendorsByItemID[vendorItemID] = dataVendorsByItemID[vendorItemID] or {}
					table.insert(dataVendorsByItemID[vendorItemID], vendor)
				end
			end
		end
	end
	return dataVendorsByItemID[itemID] or noVendors
end

-- "Kyrai, Orgrimmar", kept per place table.
local textByPlace = {}
local function placeText(place)
	local text = textByPlace[place]
	if not text then
		text = place.name .. ", " .. place.zone
		textByPlace[place] = text
	end
	return text
end

-- A place's continent and world position, kept per place table: places do not move.
local worldPositionByPlace = {}
function Planner.PlaceWorldPosition(place)
	local known = worldPositionByPlace[place]
	if known == nil then
		known = false
		local mapID = Planner.MapIDForZone(place.zone)
		-- A vendor seen in an instance has no x and y.
		if mapID and place.x and place.y and C_Map.GetWorldPosFromMapPos then
			local instanceID, position = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(place.x / 100, place.y / 100))
			if position then
				local placeY, placeX = position:GetXY()
				known = { instanceID = instanceID, y = placeY, x = placeX }
			end
		end
		worldPositionByPlace[place] = known
	end
	return known
end

local worldPosition = Planner.PlaceWorldPosition

-- Squared world distance from the player, huge on another continent or when the client cannot tell.
local function distanceToPlayer(place, playerY, playerX, playerInstanceID)
	local position = playerX and worldPosition(place)
	if not position or position.instanceID ~= playerInstanceID then return math.huge end
	return (position.x - playerX) ^ 2 + (position.y - playerY) ^ 2
end

-- The vendor that sells the most of the vendor rows still to buy, the closest on a tie: one you opened
-- (ForeverPlannerDB.vendorsByItem) or one from Data/Vendors.lua, unless you opened it and it lacks the item.
function Planner.ClosestVendor(rows)
	local itemCountByText, vendorByText = {}, {}
	for _, row in ipairs(rows) do
		if row.buy > 0 then
			local rowVendors = { ForeverPlannerDB.vendorsByItem[row.itemID] }
			for _, vendor in ipairs(dataVendorsFor(row.itemID)) do
				local soldItemIDs = ForeverPlannerDB.vendorItemsByPlace[placeText(vendor)]
				if not soldItemIDs or soldItemIDs[row.itemID] then rowVendors[#rowVendors + 1] = vendor end
			end
			local isCounted = {}
			for _, vendor in ipairs(rowVendors) do
				local text = placeText(vendor)
				if not isCounted[text] then
					isCounted[text] = true
					itemCountByText[text] = (itemCountByText[text] or 0) + 1
					-- An opened vendor's own spot beats the data's.
					if not vendorByText[text] or vendor == rowVendors[1] then vendorByText[text] = vendor end
				end
			end
		end
	end
	local bestText, bestCount, bestDistance
	local playerY, playerX, _, playerInstanceID = UnitPosition("player")
	for text, itemCount in pairs(itemCountByText) do
		if not bestCount or itemCount >= bestCount then
			local distance = distanceToPlayer(vendorByText[text], playerY, playerX, playerInstanceID)
			if not bestCount or itemCount > bestCount or distance < bestDistance then
				bestText, bestCount, bestDistance = text, itemCount, distance
			end
		end
	end
	return bestText and vendorByText[bestText]
end

-- The town a trainer's pin names: the capital for one in a capital ("Valley of Honor, Orgrimmar" is Orgrimmar).
function Planner.TrainerTown(trainer)
	return cityZones[trainer.zone] and trainer.zone or trainer.where:match("^([^,]+)")
end

-- Up to 3 trainers that teach a rank or a recipe, one per town (the closest there): capitals first, then the closest.
-- With onlyCityTrainers only the capitals, when one teaches it.
-- A recipe's where names the lowest trainer that teaches it, since a field per recipe cost 9 KB at load.
function Planner.TrainersFor(route, rank, recipe)
	local rankIndex
	if recipe then
		local whereName = recipe.where and recipe.where:match("^([^,]+)")
		for _, trainer in ipairs(route.trainers or {}) do
			if trainer.name == whereName then rankIndex = trainer.rankIndex end
		end
	else
		for index, candidate in ipairs(route.ranks) do
			if candidate == rank then rankIndex = index end
		end
	end
	local trainers = {}
	-- A rank from a book or a quest is not trained: its own vendor or quest giver, never a trainer of a higher rank.
	if not (rankIndex and route.trainers and (recipe or not (rank and rank.learnBy))) then return trainers end
	local playerY, playerX, _, playerInstanceID = UnitPosition("player")
	local distanceOf, orderOf, trainerByTown = {}, {}, {}
	for order, trainer in ipairs(route.trainers) do
		-- Artisan trainers turn away anyone below Artisan skill ("You're not ready for my instruction yet"), so they
		-- teach only Artisan.
		if trainer.rankIndex == rankIndex or (trainer.rankIndex > rankIndex and route.ranks[trainer.rankIndex].name ~= "Artisan") then
			distanceOf[trainer], orderOf[trainer] = distanceToPlayer(trainer, playerY, playerX, playerInstanceID), order
			local town = Planner.TrainerTown(trainer)
			if not trainerByTown[town] or distanceOf[trainer] < distanceOf[trainerByTown[town]] then trainerByTown[town] = trainer end
		end
	end
	local hasCity = false
	for _, trainer in pairs(trainerByTown) do hasCity = hasCity or cityZones[trainer.zone] == true end
	local isCityOnly = hasCity and ForeverPlannerDB.settings.onlyCityTrainers
	for _, trainer in pairs(trainerByTown) do
		if not isCityOnly or cityZones[trainer.zone] then trainers[#trainers + 1] = trainer end
	end
	table.sort(trainers, function(a, b)
		local aCity, bCity = cityZones[a.zone] == true, cityZones[b.zone] == true
		if aCity ~= bCity then return aCity end
		if distanceOf[a] ~= distanceOf[b] then return distanceOf[a] < distanceOf[b] end
		return orderOf[a] < orderOf[b]
	end)
	for index = #trainers, 4, -1 do trainers[index] = nil end
	return trainers
end

-- The first of Planner.TrainersFor: { name, where }. Without a route trainer, the rank's own trainer or the recipe's
-- where.
function Planner.FirstTrainer(route, rank, recipe)
	local first = Planner.TrainersFor(route, rank, recipe)[1]
	if first then return first end
	local text = recipe and recipe.where or (rank.trainer .. ", " .. rank.where)
	local name, place = text:match("^([^,]+), (.+)$")
	-- With its map spot when the text has one, so the footer can pin it.
	local spot = Planner.PlaceFromWhere(text)
	return { name = name, where = Planner.PlaceName(place), zone = spot and spot.zone, x = spot and spot.x, y = spot and spot.y }
end

-- Several trainers with a map spot: the footer and the rank row show each as a pin. Nil for one.
function Planner.TrainerPlaces(route, rank, recipe)
	local places = {}
	for _, trainer in ipairs(Planner.TrainersFor(route, rank, recipe)) do
		if trainer.x then places[#places + 1] = trainer end
	end
	return #places > 1 and places or nil
end

-- "Doctor Herbert Halsey, Undercity" per trainer, one line each.
function Planner.TrainerLines(route, rank, recipe)
	local trainers, lines = Planner.TrainersFor(route, rank, recipe), {}
	if #trainers == 0 then trainers = { Planner.FirstTrainer(route, rank, recipe) } end
	for _, trainer in ipairs(trainers) do lines[#lines + 1] = trainer.name .. ", " .. trainer.where end
	return table.concat(lines, "\n")
end

-- Where to buy the vendor rows still to buy: "Kyrai, Orgrimmar" (Planner.ClosestVendor), or a vendor pattern's own
-- source. Also returns the vendor when it has a map position.
local function vendorPlace(rows)
	local vendor = Planner.ClosestVendor(rows)
	if vendor then return vendor.name .. ", " .. vendor.zone, vendor.x and vendor or nil end
	for _, row in ipairs(rows) do
		if row.buy > 0 and row.isPattern and row.patternRecipe.where then
			return Planner.PlaceName(row.patternRecipe.where), Planner.PlaceFromWhere(row.patternRecipe.where)
		end
	end
end

-- A reagent the list still makes in this profession that gives points now: made before the recipe that uses it, for all
-- the steps ahead at once, since the same crafts give fewer points later. The craft stops at the step's end, where the
-- path is worked out again. The current step's own recipe is no such reagent: the step crafts it. Nil when none gives
-- points or the bags hold nothing for one.
local function makeFirstState(context, skillCap)
	local step, route, skill = context.currentStep, context.route, context.skill
	local bagCounts = Planner.CountBagItems()
	for _, row in ipairs(context.rows) do
		local make, count = row.make, row.toMake or 0
		if make and count > 0 and make.isSame and make.isKnown and make.recipe.spellID ~= step.spellID and skill < skillCap and Planner.PointsPerCraft(make.recipe.colors, skill) then
			for _, inner in ipairs(make.recipe.reagents) do count = math.min(count, math.floor((bagCounts[inner.itemID] or 0) / inner.count)) end
			if count > 0 then
				if Planner.OpenProfessionSkillLine() == route.skillLine then
					local recipe = make.recipe
					return { mode = "craft", label = "Craft " .. count .. " " .. recipe.name, shortLabel = "Craft " .. count,
						isEnabled = not InCombatLockdown(), highlight = "step", glyph = "hammer", craftCount = count, craftSpellID = recipe.spellID,
						craftItemID = make.itemID, craftName = recipe.name,
						-- The card over the button shows what it crafts.
						step = { recipe = recipe.name, spellID = recipe.spellID, itemID = make.itemID, source = recipe, colors = recipe.colors,
							reagents = recipe.reagents, from = skill, to = math.min(step.to, recipe.colors.gray), plannedCrafts = count } }
				elseif C_TradeSkillUI.OpenTradeSkill then
					return { mode = "open", label = "Open " .. route.name, isEnabled = not InCombatLockdown(), glyph = "hammer", skillLine = route.skillLine }
				end
			end
		end
	end
end

-- A step that makes reagents: the recipe while the bags hold its reagents, else the first made reagent still short
-- ("Craft 14 Heavy Armor Kit"), or a button that opens its profession. Nil when none can be crafted now.
local function makesCraftState(context, craftsLeft)
	local step, route = context.currentStep, context.route
	local bagCounts, openLine = Planner.CountBagItems(), Planner.OpenProfessionSkillLine()
	if craftsLeft < 1 then return nil end
	if openLine == route.skillLine then
		local count = craftsLeft
		for _, reagent in ipairs(step.source.reagents) do count = math.min(count, math.floor((bagCounts[reagent.itemID] or 0) / reagent.count)) end
		if count > 0 then
			return { mode = "craft", label = "Craft " .. count .. " " .. step.recipe, shortLabel = "Craft " .. count,
				isEnabled = not InCombatLockdown(), highlight = "step", glyph = "hammer", craftCount = count, craftName = step.recipe }
		end
	end
	for _, make in ipairs(step.makes) do
		local short = craftsLeft * make.count - (bagCounts[make.itemID] or 0)
		local count = short
		for _, inner in ipairs(make.recipe.reagents) do count = math.min(count, math.floor((bagCounts[inner.itemID] or 0) / inner.count)) end
		if count > 0 and make.isKnown then
			local skillLine = make.isSame and route.skillLine or Planner.ProfessionSkillLine(make.profession)
			if openLine == skillLine then
				return { mode = "craft", label = "Craft " .. count .. " " .. make.recipe.name, shortLabel = "Craft " .. count,
					isEnabled = not InCombatLockdown(), highlight = "step", glyph = "hammer", craftCount = count, craftSpellID = make.recipe.spellID,
					craftItemID = make.itemID, craftName = make.recipe.name }
			elseif skillLine and C_TradeSkillUI.OpenTradeSkill then
				return { mode = "open", label = "Open " .. make.profession, isEnabled = not InCombatLockdown(), glyph = "hammer", skillLine = skillLine }
			end
		end
	end
end

-- The average crafts for the points left to the step's end or your cap.
local function craftsToStepEnd(step, skill, skillCap)
	local to = math.min(step.to, skillCap)
	return step.colors and Planner.CraftsFor(step.colors, skill, to, step.extras) or (to - skill)
end

-- The bags hold reagents for a craft of the current step: Craft with the profession window open on it, else a button
-- that opens it. Nil otherwise. With your planned crafts done, the crafts for the points left, and the click adds them.
-- skillCap: the crafts stop there, or at the step's end when that is lower.
local function bagCraftState(context, skillCap)
	local route, profession, step = context.route, context.profession, context.currentStep
	if not (context.isOwnPlan and step) or Planner.RankNeededForStep(route, step, profession) then return nil end
	local makeFirst = makeFirstState(context, skillCap)
	if makeFirst then makeFirst.skillCap = skillCap end
	if makeFirst or not step.isKnown then return makeFirst end
	local addCount = step.plannedCrafts == 0 and craftsToStepEnd(step, context.skill, skillCap) or nil
	local craftsLeft = addCount or Planner.CraftCount(step, context.skill, nil, skillCap)
	local state
	if step.makes then
		state = makesCraftState(context, craftsLeft)
	else
		local count, bagCounts = craftsLeft, Planner.CountBagItems()
		for _, reagent in ipairs(step.reagents) do count = math.min(count, math.floor((bagCounts[reagent.itemID] or 0) / reagent.count)) end
		if count < 1 then return nil end
		if Planner.OpenProfessionSkillLine() == route.skillLine then
			state = { mode = "craft", label = "Craft " .. count .. " " .. step.recipe, shortLabel = "Craft " .. count,
				isEnabled = not InCombatLockdown(), highlight = "step", glyph = "hammer", craftCount = count, craftName = step.recipe }
		elseif C_TradeSkillUI.OpenTradeSkill then
			state = { mode = "open", label = "Open " .. route.name, isEnabled = not InCombatLockdown(), glyph = "hammer", skillLine = route.skillLine }
		end
	end
	if state and state.mode == "craft" then state.addCount, state.skillCap = addCount, skillCap end
	return state
end

-- The current step's recipe is still to learn: the recipe you know that the bags hold reagents for and that costs least
-- per point, counted like the path (gold and craft time). It stops where its skill-up chance gets under your lowest one,
-- at goalSkill or at skillCap. One already under that chance only when there is no other. Not one that needs a camp tool:
-- the bags do not say if it is placed. Nil when there is none.
local function knownCraftState(context, skillCap, goalSkill)
	local settings, bagCounts, skill = ForeverPlannerDB.settings, Planner.CountBagItems(), context.skill
	local pathContext, reads = context.pathContext, pathReadsOf(context.pathContext)
	local best, bestCost
	for _, recipe in ipairs(pathContext.recipes) do
		local chance = Planner.PointsPerCraft(recipe.colors, skill)
		if chance and isRecipeKnown(recipe, pathContext) and Planner.IsRecipePlannable(recipe) and not Planner.CampTool(recipe) then
			local isLowChance = chance < settings.minSkillUpChance
			local stopSkill = skill
			while stopSkill < math.min(skillCap, goalSkill) and (Planner.PointsPerCraft(recipe.colors, stopSkill) or -1) >= (isLowChance and 0 or settings.minSkillUpChance) do
				stopSkill = stopSkill + 1
			end
			local count, costOf = Planner.CraftsFor(recipe.colors, skill, stopSkill), {}
			for _, reagent in ipairs(recipe.reagents) do
				count = math.min(count, math.floor((bagCounts[reagent.itemID] or 0) / reagent.count))
				costOf[reagent.itemID] = unitCost(reagentRead(reagent, pathContext, reads), reagent.itemID)
			end
			local money = count > 0 and recipeMoney(recipe.reagents, costOf, recipeRead(recipe, pathContext, reads), count)
			if money and not (settings.maxCraftCost >= 0 and money.reagents > settings.maxCraftCost) then
				-- Without a price it comes after every recipe that has one.
				local pointCost = money.unpriced and math.huge
					or (money.net + Planner.CraftSeconds(recipe) * pathContext.secondCost) / chance
				if not best or best.isLowChance and not isLowChance or best.isLowChance == isLowChance and pointCost < bestCost then
					best, bestCost = { recipe = recipe, count = count, stopSkill = stopSkill, isLowChance = isLowChance }, pointCost
				end
			end
		end
	end
	if not best then return nil end
	if Planner.OpenProfessionSkillLine() == context.route.skillLine then
		local recipe = best.recipe
		return { mode = "craft", label = "Craft " .. best.count .. " " .. recipe.name, shortLabel = "Craft " .. best.count,
			isEnabled = not InCombatLockdown(), glyph = "hammer", craftCount = best.count, craftSpellID = recipe.spellID,
			craftItemID = recipe.itemID, craftName = recipe.name, skillCap = skillCap,
			-- The click's queue stops at this recipe's end, not at the current step's.
			craftStep = { spellID = recipe.spellID, to = best.stopSkill },
			stopReason = best.stopSkill < skillCap and (best.stopSkill == goalSkill and "your goal" or "where its skill-up chance gets too low") or nil }
	elseif C_TradeSkillUI.OpenTradeSkill then
		return { mode = "open", label = "Open " .. context.route.name, isEnabled = not InCombatLockdown(), glyph = "hammer", skillLine = context.route.skillLine }
	end
end

-- The button that buys these offers at the open vendor (Planner.MerchantOffers).
function Planner.VendorBuyState(offers)
	local total = 0
	for _, offer in ipairs(offers) do total = total + offer.total end
	return { mode = "vendor", label = "Buy " .. itemsText(offers), price = total,
		shortLabel = #offers == 1 and ("Buy " .. offers[1].count) or ("Buy " .. #offers .. " items"), isEnabled = not InCombatLockdown(),
		highlight = "vendor", glyph = "vendor", offers = offers }
end

-- At AH the first of these vendor rows that AH sells too, bought there. The line above has the vendor and its price
-- (a Consumables row can lack one).
local function vendorItemAtAuctionState(vendorRows)
	for _, row in ipairs(vendorRows) do
		if row.buy > 0 and row.auctionTotal and not Planner.IsSoldOutAtAuction(row.itemID) then
			local placeText, place = vendorPlace({ row })
			local label, blocker = "Buy " .. row.buy .. " " .. Planner.ItemName(row) .. " at AH", Planner.BuyBlocker()
			return { mode = "ah", title = placeText or "a vendor", place = place, placeVerb = not row.total and "Sold at" or nil, vendorTotal = row.total,
				label = label, noticeText = label, price = row.auctionTotal, shortLabel = "Buy " .. row.buy .. " at AH",
				isEnabled = blocker == nil, blocker = blocker, highlight = "ah", glyph = "auction", purchase = Planner.RowPurchase(row) }
		end
	end
end

-- Buy: at a vendor or AH what it sells, else the off button with where to buy (away, its rank line kept for the craft
-- notice). Nil with nothing to buy.
local function buyState(rows, auctionSection, vendorSection, away)
	if Planner.isMerchantOpen then
		local offers = Planner.MerchantOffers(rows)
		if #offers > 0 then return Planner.VendorBuyState(offers) end
	end
	local auctionRows = {}
	for _, row in ipairs(auctionSection.rows) do
		if row.buy > 0 then auctionRows[#auctionRows + 1] = { count = row.buy, name = Planner.ItemName(row), row = row } end
	end
	-- Patterns first, so no reagents are bought for a recipe you then cannot or will not get. A vendor pattern still to
	-- get leads, and the AH reagents wait on the quieter button.
	local patternRows, patternVendorRows = {}, {}
	for _, row in ipairs(vendorSection.rows) do
		if row.buy > 0 and row.isPattern then
			patternRows[#patternRows + 1] = { count = row.buy, name = Planner.ItemName(row) }
			patternVendorRows[#patternVendorRows + 1] = row
		end
	end
	local isPatternFirst = #patternRows > 0 and not (auctionRows[1] and auctionRows[1].row.isPattern)
	local auctionState
	if Planner.isAuctionHouseOpen and #auctionRows > 0 then
		local row = auctionRows[1].row
		-- The section keeps the bought rows ("In your mail"), so the count goes up as you buy.
		local shownCount = #auctionSection.rows
		auctionState = { mode = "ah", itemIndex = shownCount - #auctionRows + 1, itemCount = shownCount,
			leftTotal = not auctionSection.unpriced and auctionSection.total or nil,
			label = "Buy " .. row.buy .. " " .. Planner.ItemName(row), price = row.total, shortLabel = "Buy " .. row.buy,
			isEnabled = Planner.BuyBlocker() == nil, blocker = Planner.BuyBlocker(), highlight = "ah", glyph = "auction", spikeUsual = row.spikeUsual, unitPrice = row.unitPrice,
			purchase = Planner.RowPurchase(row) }
		if not isPatternFirst then return auctionState end
	end
	local vendorItemState = Planner.isAuctionHouseOpen and vendorItemAtAuctionState(isPatternFirst and patternVendorRows or vendorSection.rows)
	if vendorItemState then return vendorItemState end
	if isPatternFirst then
		local placeText, place = vendorPlace(patternVendorRows)
		away.title, away.place, away.placeVerb = placeText or "Vendor", place, "Buy at"
		away.glyph = place and "pin" or "vendor"
		away.label = "Buy " .. itemsText(patternRows)
		local total = 0
		for _, row in ipairs(patternVendorRows) do total = row.total and total and total + row.total end
		away.price = total
		away.shortLabel = "Buy " .. #patternRows .. (#patternRows == 1 and " pattern" or " patterns")
		away.noticeText = "Buy " .. allItemsText(patternRows) .. " at " .. (placeText or "a vendor")
		-- The pattern is not at AH: the other vendor items wait there too, once the AH items are bought.
		away.second = auctionState or Planner.isAuctionHouseOpen and vendorItemAtAuctionState(vendorSection.rows) or nil
		return away
	end
	if #auctionRows > 0 then
		away.glyph = "auction"
		away.label = "Buy " .. itemsText(auctionRows) .. (#auctionRows > 2 and " at AH" or "")
		away.price = not auctionSection.unpriced and auctionSection.total or nil
		away.shortLabel = "Buy " .. #auctionRows .. (#auctionRows == 1 and " item" or " items")
		away.blocker = "Open the Auction House"
		away.noticeText = "Buy " .. allItemsText(auctionRows) .. " at AH"
		return away
	end
	if vendorSection.toBuy > 0 then
		local vendorRows = {}
		for _, row in ipairs(vendorSection.rows) do
			if row.buy > 0 then vendorRows[#vendorRows + 1] = { count = row.buy, name = Planner.ItemName(row) } end
		end
		local placeText, place = vendorPlace(vendorSection.rows)
		away.title, away.place, away.placeVerb = placeText or "Vendor", place, "Buy at"
		away.glyph = place and "pin" or "vendor"
		away.label = "Buy " .. itemsText(vendorRows)
		away.price = not vendorSection.unpriced and vendorSection.total or nil
		away.shortLabel = "Buy " .. #vendorRows .. (#vendorRows == 1 and " item" or " items")
		away.noticeText = "Buy " .. allItemsText(vendorRows) .. " at " .. (placeText or "a vendor")
		return away
	end
end

-- What the button under the shopping list shows: { mode ("craft", "learn", "train", "vendor", "ah" or "away"), title,
-- label, price, shortLabel, isEnabled, highlight, glyph, place, second, ... } plus what the click needs. second: a
-- quieter button beside it in the same shape, Buy beside Craft or Craft beside Buy.
-- The Gear and Consumables tabs' button: buy at AH item by item, buy at a vendor, else where to go. Nil with nothing
-- to buy.
function Planner.BuyActionBarState(rows)
	return buyState(rows, Planner.ShoppingSection(rows, "ah"), Planner.ShoppingSection(rows, "vendor"), { mode = "away", isEnabled = false, glyph = "pin" })
end

function Planner.ActionBarState(context)
	local route, profession, step = context.route, context.profession, context.currentStep
	local neededRank = step and Planner.RankNeededForStep(route, step, profession)
	local rows = context.rows
	local auctionSection, vendorSection = Planner.ShoppingSection(rows, "ah"), Planner.ShoppingSection(rows, "vendor")
	-- A trainer rank you can learn now while the route goes on past your cap: Train takes Craft's place, Craft goes beside
	-- it. Crafts up to the cap would only stop you there, and a placed tool (Fermenter) is gone once you walk away.
	local nextRank = Planner.NextRank(route, profession.max)
	local lastStep = context.steps and context.steps[#context.steps] or step
	local isEarlyRank = context.isOwnPlan and step and not neededRank and nextRank and not nextRank.learnBy and lastStep.to > profession.max
		and Planner.RankGate(nextRank, profession, context.level).state == "ready"
	-- Beside a rank to train the crafts stop one point under your max: the craft in progress still finishes when the queue
	-- stops, so none is made at your max.
	local skillCap = isEarlyRank and profession.max - 1 or profession.max
	local craftState = bagCraftState(context, skillCap)
	-- Beside Train: the crafts you can still do first. context.pathContext: Skill up only.
	local trainSecond = isEarlyRank and craftState or nil
	if not craftState and context.pathContext and context.isOwnPlan and step and not neededRank and not step.isKnown
		and (isEarlyRank or step.source.learn == "trainer") then
		trainSecond = knownCraftState(context, skillCap, lastStep.to)
	end
	if trainSecond and trainSecond.mode == "craft" then
		local stopStep = trainSecond.craftStep or step
		trainSecond.stopSkill, trainSecond.skillMax = math.min(stopStep.to, trainSecond.skillCap), profession.max
	elseif trainSecond then
		trainSecond.shortLabel = "Open"
	end
	-- Your planned crafts are done below the step's end and the bags hold nothing for a craft: the average crafts for
	-- the points left.
	if context.isOwnPlan and step and step.plannedCrafts == 0 and not neededRank and not craftState and not trainSecond then
		local count = craftsToStepEnd(step, context.skill, skillCap)
		local addState = { mode = "add", label = "Add " .. count .. (count == 1 and " craft" or " crafts"), isEnabled = true, glyph = "plus", addCount = count }
		if not isEarlyRank then return addState end
		addState.shortLabel = "Add " .. count
		trainSecond = count > 0 and addState or nil
	end
	-- Away: the off button it will be there, and where to go when the glyph does not say it.
	local away = { mode = "away", isEnabled = false, glyph = "pin" }
	-- The next rank: also for the craft notice at your max skill, while reagents are still to buy.
	local rankToTrain = step and (neededRank or isEarlyRank) and (nextRank or neededRank)
	local rankGate = rankToTrain and Planner.RankGate(rankToTrain, profession, context.level)
	local rankTrainer = rankGate and not (rankGate.level or rankGate.skill) and Planner.FirstTrainer(route, rankToTrain)
	local rankLabel = rankToTrain and (rankToTrain.learnBy == "quest" and ("Quest: " .. rankToTrain.quest)
		or rankToTrain.learnBy == "book" and ("Use " .. rankToTrain.items[1].name) or ("Train " .. rankToTrain.name))
	away.rankText = rankToTrain and (rankLabel .. (rankGate.level and (" at level " .. rankGate.level) or rankGate.skill and (" at skill " .. rankGate.skill)
		or (" at " .. rankTrainer.name .. ", " .. rankTrainer.where)))
	local buy = buyState(rows, auctionSection, vendorSection, away)
	-- At a vendor or AH, Buy first and Craft beside it; elsewhere Craft first and Buy beside it, with where to buy above.
	-- A vendor item beside a vendor pattern AH does not sell gives way to Craft.
	if craftState and buy and buy.mode == "away" and buy.second and buy.second.title then buy.second = nil end
	if buy and (buy.mode ~= "away" or buy.second) then
		buy.second = buy.second or craftState or trainSecond
		return buy
	end
	if craftState and craftState.mode == "craft" and not isEarlyRank then
		craftState.second = buy
		return craftState
	end
	-- The pattern is in the bags but not learned: use it (a secure item button over the footer's, ProfessionsTab).
	local patternItemID = step and not step.isKnown and step.source.patternItemID
	if context.isOwnPlan and patternItemID and not neededRank and (Planner.CountBagItems()[patternItemID] or 0) > 0 then
		return { mode = "learn", label = "Learn " .. step.recipe, isEnabled = not InCombatLockdown(), glyph = "star",
			itemID = patternItemID }
	end
	-- The same for a made reagent's pattern.
	for _, make in ipairs(context.isOwnPlan and step and not neededRank and step.makes or {}) do
		local makerPatternID = not make.isKnown and make.recipe.patternItemID
		if makerPatternID and (Planner.CountBagItems()[makerPatternID] or 0) > 0 then
			return { mode = "learn", label = "Learn " .. make.recipe.name, isEnabled = not InCombatLockdown(), glyph = "star", itemID = makerPatternID }
		end
	end
	-- A rank learned from a book: use it once it is in the bags.
	local book = nextRank and nextRank.learnBy == "book" and nextRank.items[1]
	if context.isOwnPlan and book and (Planner.CountBagItems()[book.itemID] or 0) > 0 and Planner.RankGate(nextRank, profession, context.level).state == "ready" then
		return { mode = "learn", label = "Use " .. book.name, isEnabled = not InCombatLockdown(), glyph = "star", itemID = book.itemID }
	end
	if context.isOwnPlan and Planner.isTrainerOpen then
		local services = Planner.TrainerServices(route, profession, context.steps)
		if #services > 0 then
			local label, total = Planner.TrainLabel(services)
			return { mode = "train", label = label, price = total > 0 and total or nil, shortLabel = "Train " .. #services,
				isEnabled = not InCombatLockdown(), highlight = "rank", glyph = "star", services = services, second = trainSecond }
		end
	end
	if craftState and not isEarlyRank then
		craftState.second = buy
		return craftState
	end
	if buy then
		buy.second = trainSecond
		return buy
	end
	if not step then return nil end
	away.second = trainSecond
	if rankToTrain then
		away.label = rankLabel
		if rankGate.level then
			away.title, away.glyph = rankToTrain.name .. " at level " .. rankGate.level, "lock"
		elseif rankGate.skill then
			away.title, away.glyph = rankToTrain.name .. " at skill " .. rankGate.skill, "lock"
		else
			away.title = rankTrainer.name .. ", " .. rankTrainer.where
			away.places = Planner.TrainerPlaces(route, rankToTrain)
			away.place = away.places and away.places[1] or rankTrainer.x and rankTrainer or nil
			away.placeVerb = rankToTrain.learnBy == "quest" and "Quest from" or "Train at"
		end
		away.noticeText = away.rankText
		return away
	end
	if not step.isKnown and step.source.learn == "trainer" then
		local stepRank = route.ranks[Planner.RankIndexForStep(route, step)]
		local trainer = Planner.FirstTrainer(route, stepRank, step.source)
		away.title, away.label, away.shortLabel = trainer.name .. ", " .. trainer.where, "Train " .. step.recipe, "Train"
		away.places = Planner.TrainerPlaces(route, stepRank, step.source)
		away.place, away.placeVerb = away.places and away.places[1] or trainer.x and trainer or nil, "Train at"
		away.noticeText = away.label .. " at " .. away.title
		return away
	end
	away.label = "Craft " .. Planner.CraftsLeft(step, context.skill) .. " " .. step.recipe
	away.shortLabel = "Craft " .. Planner.CraftsLeft(step, context.skill)
	-- The reagents are had but not in the bags: bought ones wait in the mail, or they are in the bank.
	local bagCounts = Planner.CountBagItems()
	local isInMail, isInBank = false, false
	for _, reagent in ipairs(step.reagents) do
		if (bagCounts[reagent.itemID] or 0) < reagent.count then
			for _, row in ipairs(rows) do
				if row.itemID == reagent.itemID then
					isInMail = isInMail or (row.inMail or 0) > 0
					isInBank = isInBank or (row.bank or 0) > 0
				end
			end
		end
	end
	if isInMail or isInBank then
		away.title, away.glyph = isInMail and "Get your reagents from the mail" or "Take your reagents from the bank", "pin"
		away.blocker = isInMail and "Open a mailbox and take them." or "Open your bank and take them."
		return away
	end
	-- Away from the profession window: a button that opens it (C_TradeSkillUI.OpenTradeSkill, own character only).
	if context.isOwnPlan and C_TradeSkillUI.OpenTradeSkill and Planner.OpenProfessionSkillLine() ~= route.skillLine then
		return { mode = "open", label = "Open " .. route.name, isEnabled = not InCombatLockdown(), glyph = "hammer",
			skillLine = route.skillLine }
	end
	away.title, away.glyph = "Open " .. route.name, "hammer"
	return away
end
