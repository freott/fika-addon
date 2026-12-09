-- Merchant's Favor for the gear plan's Favor patterns: what a pattern costs, what the planned character has, and the
-- cheapest Waylaid Crates for the rest (guides/crates-writs.md). No frames here, so the offline test can run all of it.

local _, Planner = ...

-- Merchant's Favor, https://www.wowhead.com/forever/currency=3402 (guides/crates-writs.md).
Planner.favorCurrencyID = 3402

-- The Favor a piece's pattern costs ("30 Merchant's Favor, Friendly"), or nil when it costs none.
function Planner.FavorCost(item)
	local cost = item.source.cost
	return cost and tonumber(cost:match("(%d+) Merchant's Favor")) or nil
end

-- A Favor pattern needs no more Favor once it is learned (the profession window saved its crafted item) or the
-- piece is owned.
function Planner.IsFavorPatternDone(item, ownership)
	return ownership.knownCraftItems[item.itemID] or Planner.IsGearOwned(item, ownership)
end

-- This character's Favor from the currency API, or nil when this client cannot read it.
function Planner.ReadFavor()
	if not (C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo) then return nil end
	local isRead, info = pcall(C_CurrencyInfo.GetCurrencyInfo, Planner.favorCurrencyID)
	return isRead and info and info.quantity or nil
end

-- The planned character's Favor and when it was saved (nil for the logged-in character, read live). The amount
-- is nil when that character has not saved it yet.
function Planner.PlanFavor(plan)
	if plan.character then return plan.character.favor, plan.character.favorSavedAt end
	return Planner.ReadFavor(), nil
end

-- Every crate with its cost per Favor after the turn-in silver, cheapest first. The prices the shopping list shows
-- (the planner's own AH check when newer, else Auctionator's), else the guide's scan prices; isLive says which.
local rankedCache = {}
function Planner.RankCrates(priceOf)
	-- With the planner's prices the ranking is kept until a price moves: the Gear tab asks per craft on each redraw.
	local isCached = priceOf == nil
	if isCached and rankedCache.priceVersion == Planner.priceVersion and rankedCache.searchCount == Planner.priceSearchCount then return rankedCache.ranked end
	priceOf = priceOf or function(itemID) return (Planner.ItemAuctionPrice(itemID)) end
	local ranked = {}
	for _, crate in ipairs(Planner.crates.list) do
		local liveCratePrice, liveFillPrice = priceOf(crate.itemID), priceOf(crate.fillItemID)
		local cost = (liveCratePrice or crate.scanCratePrice) + (liveFillPrice and liveFillPrice * crate.fillCount or crate.scanFillPrice)
		ranked[#ranked + 1] = {
			crate = crate, cost = cost, perFavor = (cost - crate.silver) / crate.favor,
			isLive = liveCratePrice ~= nil and liveFillPrice ~= nil,
		}
	end
	table.sort(ranked, function(left, right)
		if left.perFavor ~= right.perFavor then return left.perFavor < right.perFavor end
		return left.crate.name < right.crate.name
	end)
	if isCached then rankedCache.ranked, rankedCache.priceVersion, rankedCache.searchCount = ranked, Planner.priceVersion, Planner.priceSearchCount end
	return ranked
end

-- The picked crate (by crate item id), else the cheapest.
function Planner.ChosenCrate(ranked, chosenItemID)
	for _, choice in ipairs(ranked) do
		if choice.crate.itemID == chosenItemID then return choice end
	end
	return ranked[1]
end

-- How many crates and fill items buy missingFavor, and what they cost before and after the turn-in silver.
function Planner.CratePlan(choice, missingFavor)
	local crateCount = math.ceil(math.max(0, missingFavor) / choice.crate.favor)
	return {
		crateCount = crateCount, fillCount = crateCount * choice.crate.fillCount,
		cost = crateCount * choice.cost, netCost = crateCount * (choice.cost - choice.crate.silver),
	}
end

-- "Journeyman Herbs" from "Waylaid Crate: Journeyman Herbs".
function Planner.CrateShortName(crate)
	return (crate.name:gsub("^Waylaid Crate: ", ""))
end
