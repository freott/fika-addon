-- Upgrades at AH (spec/gear.md, Upgrades at AH): per slot the piece to buy now, against what the planned character wears.
-- Never a quest or a drop, and never picked by itself: the player picks a piece, and it joins the timeline and the
-- shopping list. The Gear tab shows them beside the timeline, the mini planner as a list, the biggest first.

local _, Planner = ...

-- The piece shown is the cheapest with at least this much of the best upgrade the gold can buy: the last few points of a
-- slot often cost ten times as much.
local enoughOfBest = 2 / 3
-- The plan's scores are rounded to 0.1, so a piece with the very same stats can score 0.05 more.
local scoreRounding = 0.0501

local siblingRows = { Finger = "Finger2", Finger2 = "Finger", Trinket = "Trinket2", Trinket2 = "Trinket" }

-- Whether a band of the levels from..to lists the piece, or one after them (an AH piece starts at the level it needs, see
-- Planner.GearEntryStart: the callers check that).
function Planner.IsGearListedInRange(entry, bands, from, to)
	for index, band in ipairs(bands) do
		if (entry.scores[index] or index < entry.firstBandIndex) and band.maxLevel >= from and band.minLevel <= to then return true end
	end
	return false
end

-- The band to score a piece in: the one of its first level, or of your level when that is later.
local function scoreBand(timeline, start, level)
	return Planner.CurrentBandIndex(timeline.bands, math.max(start, level)) or 1
end

-- What a row's pieces compare to: the piece worn there, else the best one you have for it (in the bags, bank or mail). A
-- second ring or trinket you have, but do not wear, counts for the weaker of the two rows; one worn in the other row never.
local function baselineOf(timeline, row, weakerRowKey, info)
	local best
	for _, entry in ipairs(row.entries) do
		local isCarried = not info.ownership.isClassPlan and Planner.IsGearOwned(entry.item, info.ownership)
			and (not siblingRows[row.key] or (row.key == weakerRowKey and not info.ownership.equipped[entry.item.itemID]))
		if entry.isWorn or isCarried then
			-- One in the bags from the level it needs, also when the plan lists it only for later.
			local start = entry.isWorn and Planner.GearEntryStart(timeline, entry) or select(5, C_Item.GetItemInfo(entry.item.itemID)) or 0
			if start <= info.to and (not best or Planner.IsGearBetter(entry, best, scoreBand(timeline, start, info.level))) then best = entry end
		end
	end
	return best
end

-- The pieces in the bags and bank for the slot that the levels can wear: no upgrade over what you wear when a better one
-- lies in your bags. For the two rings or trinkets the weaker row's.
local function carriedPieces(row, weakerRowKey, info)
	local pieces = {}
	if info.ownership.isClassPlan or (siblingRows[row.key] and row.key ~= weakerRowKey) then return pieces end
	for _, piece in ipairs(info.ownership.pieces or {}) do
		if piece.status ~= "equipped" and Planner.GearSlotOf(piece.itemID) == row.slot
			and Planner.GearFitsClassSlot(piece.itemID, row.slot, info.ownership.classFile) then
			local requiredLevel = select(5, C_Item.GetItemInfo(piece.link or piece.itemID))
			if requiredLevel and requiredLevel <= info.to then pieces[#pieces + 1] = piece end
		end
	end
	return pieces
end
-- Whether one of them is as good as a piece in a band: a ranged weapon or wand by its DPS.
local function isCarriedAsGood(pieces, entry, bandIndex, isByDps, info)
	local weights = Planner.BandWeights(info.timeline.bands[bandIndex], info.ownership) or {}
	for _, piece in ipairs(pieces) do
		local stats = piece.stats or {}
		if isByDps then
			if (stats.ITEM_MOD_DAMAGE_PER_SECOND_SHORT or 0) + scoreRounding >= entry.item.dps then return true end
		elseif Planner.GearScore(stats, weights) + scoreRounding >= Planner.GearScoreAt(entry, bandIndex) then
			return true
		end
	end
	return false
end

-- The pieces of the levels from..to that beat what you have, per row, whatever they cost: { entry, start, upgrade, percent,
-- isByDps }. Kept until the timeline, a pick, your gear or the levels change; prices do not change them.
local candidateCache = {}
local function candidatesOf(info)
	local timeline = info.timeline
	local key = table.concat({ Planner.planVersion, Planner.bagsVersion, Planner.itemDataVersion, info.from, info.to, info.level }, ":")
	if candidateCache.timeline == timeline and candidateCache.ownership == info.ownership and candidateCache.key == key then return candidateCache.byRow end
	local byRow = {}
	local mainHand = Planner.GearBlockAt(info.blocksByRow.MainHand or {}, info.to)
	local wornOffHand
	for _, entry in ipairs(timeline.byKey.OffHand and timeline.byKey.OffHand.entries or {}) do if entry.isWorn then wornOffHand = entry end end
	for _, row in ipairs(timeline.rows) do
		local siblingKey = siblingRows[row.key]
		local weakerRowKey
		if siblingKey then
			local worn = { [row.key] = 0, [siblingKey] = 0 }
			for rowKey in pairs(worn) do
				for _, entry in ipairs(timeline.byKey[rowKey] and timeline.byKey[rowKey].entries or {}) do
					if entry.isWorn then worn[rowKey] = Planner.GearScoreAt(entry, scoreBand(timeline, info.level, info.level)) end
				end
			end
			-- A tie goes to the first row.
			weakerRowKey = worn[row.key] < worn[siblingKey] and row.key or worn[siblingKey] < worn[row.key] and siblingKey or row.slot
			if not timeline.byKey[siblingKey] then weakerRowKey = row.key end
		end
		local baseline = baselineOf(timeline, row, weakerRowKey, info)
		local carried = carriedPieces(row, weakerRowKey, info)
		local candidates = {}
		-- With a two-hander in the main hand there is no off hand to buy for.
		local isHidden = row.key == "OffHand" and mainHand ~= nil and Planner.IsTwoHander(mainHand.entry.item.itemID)
		for _, entry in ipairs(isHidden and {} or row.entries) do
			-- The cheap checks first: a plan has hundreds of quests and drops.
			local canBuy = not entry.isWorn and not Planner.IsHardToGet(entry.item) and not Planner.IsSuffixPick(entry.item)
				and Planner.IsGearListedInRange(entry, timeline.bands, info.from, info.to)
			local start = canBuy and Planner.GearEntryStart(timeline, entry)
			if start and start <= info.to
				and (info.ownership.isClassPlan or not Planner.IsGearOwned(entry.item, info.ownership)) then
				local bandIndex = scoreBand(timeline, start, info.level)
				-- A two-hander takes the off hand's place too.
				local lostOffHand = row.key == "MainHand" and wornOffHand and Planner.IsTwoHander(entry.item.itemID) and Planner.GearScoreAt(wornOffHand, bandIndex) or 0
				local upgrade, percent, isByDps = Planner.GearUpgrade(entry, baseline, bandIndex, lostOffHand)
				-- Within 10% DPS the better stats win, as the slot ranks them (rankWands): no upgrade then.
				if isByDps and baseline and baseline.item.dps >= entry.item.dps * 0.9
					and Planner.GearScoreAt(baseline, bandIndex) > Planner.GearScoreAt(entry, bandIndex) + scoreRounding then upgrade = 0 end
				if upgrade > scoreRounding and not isCarriedAsGood(carried, entry, bandIndex, isByDps, info) then
					candidates[#candidates + 1] = { entry = entry, start = start, upgrade = upgrade, percent = percent, isByDps = isByDps }
				end
			end
		end
		byRow[row.key] = { candidates = candidates, weakerRowKey = weakerRowKey, baseline = baseline, isHidden = isHidden }
	end
	candidateCache.timeline, candidateCache.ownership, candidateCache.key, candidateCache.byRow = timeline, info.ownership, key, byRow
	return byRow
end

-- info: { timeline, blocksByRow, ticks, ownership, from, to (the shopping range), level (the planned character's), money }.
-- Returns byRow (row key -> { rowKey, slot, entry, start, upgrade, percent, isByDps, price, option, moreCount, isPicked }) and
-- the same rows as a list, the biggest upgrade first. moreCount: the row's other upgrades with a price.
function Planner.AuctionUpgrades(info)
	if info.upgradesByRow then return info.upgradesByRow, info.upgradesList end
	local byRow, list, candidatesByRow = {}, {}, candidatesOf(info)
	local takenKeys = {}
	-- A ring you picked in the other row is taken before either row gets its suggestion.
	local function isPickedInSibling(row, entry)
		local siblingKey = siblingRows[row.key]
		return siblingKey ~= nil and Planner.IsGearTicked({ key = entry.key }, info.ticks[siblingKey])
	end
	local function fill(row)
		local rowCandidates = candidatesByRow[row.key]
		local rowTicks = info.ticks[row.key]
		local priced, picked, best = {}, nil, nil
		local hasAffordable = false
		for _, candidate in ipairs(rowCandidates.candidates) do
			local option = Planner.GearEntryOption(candidate.entry, info.ownership)
			local isPicked = Planner.IsGearTicked(candidate.entry, rowTicks)
			local isTaken = not isPicked and siblingRows[row.key] ~= nil
				and (takenKeys[siblingRows[row.key]] == candidate.entry.key or isPickedInSibling(row, candidate.entry))
			if option.isSold and not isTaken and ((option.price and not option.isNoneListed) or isPicked) then
				local offer = { rowKey = row.key, slot = row.slot, entry = candidate.entry, start = candidate.start, upgrade = candidate.upgrade,
					percent = candidate.percent, isByDps = candidate.isByDps, isNew = rowCandidates.baseline == nil, price = option.price, option = option, isPicked = isPicked }
				offer.isAffordable = offer.price ~= nil and (not info.money or offer.price <= info.money)
				hasAffordable = hasAffordable or offer.isAffordable
				if offer.price and not option.isNoneListed then priced[#priced + 1] = offer end
				-- The pick of the range's last level shows.
				if isPicked and (not picked or offer.start > picked.start or (offer.start == picked.start and offer.upgrade > picked.upgrade)) then picked = offer end
			end
		end
		local bestUpgrade = 0
		for _, offer in ipairs(priced) do
			if offer.isAffordable or not hasAffordable then bestUpgrade = math.max(bestUpgrade, offer.upgrade) end
		end
		for _, offer in ipairs(priced) do
			if (offer.isAffordable or not hasAffordable) and offer.upgrade >= bestUpgrade * enoughOfBest
				and (not best or offer.price < best.price or (offer.price == best.price and offer.upgrade > best.upgrade)) then best = offer end
		end
		local shown = picked or best
		if not shown then return end
		takenKeys[row.key] = shown.entry.key
		shown.moreCount = #priced
		for _, offer in ipairs(priced) do if offer == shown then shown.moreCount = #priced - 1 end end
		byRow[row.key] = shown
		list[#list + 1] = shown
	end
	-- The weaker ring first: the best one goes there, the other row takes the next.
	for _, row in ipairs(info.timeline.rows) do
		local siblingKey = siblingRows[row.key]
		if not siblingKey then
			fill(row)
		elseif candidatesByRow[row.key].weakerRowKey == row.key then
			fill(row)
			if info.timeline.byKey[siblingKey] then fill(info.timeline.byKey[siblingKey]) end
		end
	end
	table.sort(list, function(left, right)
		if left.percent ~= right.percent then return left.percent > right.percent end
		if left.upgrade ~= right.upgrade then return left.upgrade > right.upgrade end
		return left.rowKey < right.rowKey
	end)
	info.upgradesByRow, info.upgradesList = byRow, list
	return byRow, list
end

-- What Check AH searches for the upgrades: the named pieces AH can sell, and the rows with something to find (their greens
-- of any random suffix are browsed per slot, see Planner.GearCheckRequests).
function Planner.AuctionUpgradeChecks(info)
	local itemIDs, rowsToBrowse, candidatesByRow, shownByRow = {}, {}, candidatesOf(info), Planner.AuctionUpgrades(info)
	for _, row in ipairs(info.timeline.rows) do
		local candidates = candidatesByRow[row.key].candidates
		for _, candidate in ipairs(candidates) do
			-- A full scan leaves hundreds of listed pieces: only the one its row shows is searched, the slot's browse asks for the rest.
			local isLeftOut = candidate.entry.isListing and not (shownByRow[row.key] and shownByRow[row.key].entry == candidate.entry)
			if not candidate.entry.item.itemKey and not isLeftOut and Planner.GearEntryOption(candidate.entry, info.ownership).isSold then
				itemIDs[#itemIDs + 1] = candidate.entry.item.itemID
			end
		end
		if not candidatesByRow[row.key].isHidden then rowsToBrowse[#rowsToBrowse + 1] = { item = row.entries[1] and row.entries[1].item } end
	end
	return { itemIDs = itemIDs, rows = rowsToBrowse, to = info.to }
end

-- Picks a piece for its row, or takes the pick back.
function Planner.ToggleAuctionUpgrade(guid, offer)
	Planner.ToggleGearTick(guid, offer.rowKey, offer.entry, not offer.isPicked)
end

-- What the Gear tab and the mini planner's Gear view shop for: the planned character's gear, its picks and the levels from
-- its own up to the picked one (windowState.gearLevel; a level at or below its own alone). Nil without a gear plan.
-- The same table until the plan, your gear, the prices, the listings, the levels or your gold change, so a redraw that
-- changes nothing costs nothing; its upgrades and searches are kept on it.
-- No ticks saved: one table, so the kept blocks stay valid.
local noTicks = {}
local keptShopping
function Planner.GearShopping(plan)
	local bands = Planner.GearBands(plan.classFile, plan.specName)
	if not bands then return nil end
	local ownership, planSettings = Planner.CollectOwnership(plan), Planner.PlanSettings(Planner.GearPlanKey(plan))
	local firstLevel, lastLevel = bands[1].minLevel, bands[#bands].maxLevel
	local nowLevel = math.max(firstLevel, math.min(lastLevel, plan.level))
	local level = math.max(firstLevel, math.min(lastLevel, Planner.WindowState().gearLevel or nowLevel))
	local key = table.concat({ Planner.planVersion, Planner.bagsVersion, Planner.itemDataVersion, Planner.gearListingsVersion, Planner.priceVersion,
		Planner.priceSearchCount or 0, level, nowLevel, GetMoney() }, ":")
	if keptShopping and keptShopping.key == key and keptShopping.ownership == ownership and keptShopping.bands == bands then return keptShopping end
	local ticks = planSettings.gearTicks or noTicks
	local extras = Planner.GearExtras(ownership, planSettings.gearAdded, planSettings.gearTicks)
	local from, to = level > nowLevel and nowLevel or level, level
	local range = Planner.GearRange(bands, from, to, ticks, extras, ownership)
	local enchantRows = Planner.GearEnchantRows(range, ownership, Planner.GearEnchantChoices(planSettings), planSettings.enchantSkips or {})
	local timeline = Planner.GearTimeline(bands, extras)
	keptShopping = { key = key, plan = plan, bands = bands, ownership = ownership, firstLevel = firstLevel, lastLevel = lastLevel, level = nowLevel,
		pickedLevel = level, ticks = ticks, extras = extras, from = from, to = to, range = range, enchantRows = enchantRows, timeline = timeline,
		blocksByRow = Planner.GearAllBlocks(timeline, ticks), money = GetMoney(), checkOwner = "gear:" .. from .. ":" .. to }
	return keptShopping
end

-- Check AH for them: { label, shortLabel, isEnabled, tooltip, Start() }.
function Planner.GearCheckState(shopping)
	local answered, total = Planner.GearCheckProgress(shopping.checkOwner)
	local isChecking = answered ~= nil and answered < total
	shopping.requests = shopping.requests
		or Planner.GearCheckRequests(shopping.range, shopping.ownership, shopping.enchantRows, Planner.AuctionUpgradeChecks(shopping))
	local requests = shopping.requests
	local blocker = not Planner.isAuctionHouseOpen and "Open the Auction House"
		or #requests.itemIDs + #requests.browses == 0 and "Nothing to check for these levels" or nil
	return { label = isChecking and ("Checking " .. answered .. " / " .. total) or "Check AH",
		shortLabel = isChecking and (answered .. " / " .. total) or "Check AH", isEnabled = blocker == nil and not isChecking,
		tooltip = blocker or string.format("Searches %d %s and %s.", #requests.itemIDs, #requests.itemIDs == 1 and "item" or "items",
			#requests.browses == 1 and "browses 1 slot" or ("browses " .. #requests.browses .. " slots")),
		Start = function()
			if Planner.StartGearCheck(requests, shopping.checkOwner) then
				Planner.RefreshWindow()
				Planner.RefreshMini()
			end
		end }
end

-- The upgrades of half again as good as what you wear or more, not picked yet: the count on the mini planner's Gear
-- switch. isShown: the Gear view shows, so the count is its list's; else new prices count at most every 10 s: at AH they
-- come all the time.
local hugeCount = { value = 0 }
function Planner.HugeAuctionUpgradeCount(isShown)
	local plan = Planner.ResolvePlan()
	local key = table.concat({ tostring(plan.characterGUID), tostring(plan.classFile), tostring(plan.specName), Planner.planVersion, Planner.bagsVersion,
		Planner.itemDataVersion, Planner.scannedGearVersion, tostring(Planner.WindowState().gearLevel), GetMoney() }, ":")
	if not isShown and hugeCount.key == key and GetTime() - hugeCount.countedAt < 10 then return hugeCount.value end
	hugeCount.key, hugeCount.countedAt, hugeCount.value = key, GetTime(), 0
	local shopping = Planner.GearShopping(plan)
	if not shopping then return 0 end
	local _, offers = Planner.AuctionUpgrades(shopping)
	for _, offer in ipairs(offers) do
		if offer.percent >= 0.5 and not offer.isPicked then hugeCount.value = hugeCount.value + 1 end
	end
	return hugeCount.value
end
