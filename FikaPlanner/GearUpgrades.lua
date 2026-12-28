-- The upgrades of the planned character (spec/gear.md, Upgrades): per slot every piece that beats the worn one, for its level
-- and the next five, and the best buy of each slot. The Upgrades view (UpgradesView.lua) and the mini planner show them.
-- A full AH has thousands of pieces a class can wear, so they are compared in the background, a few ms per frame; prices are
-- then read for the ones that beat what you wear.

local _, Planner = ...

local compareMs, nextLevels, soonLevels = 4, 5, 3
-- A best buy is more than this better; a smaller one is a small upgrade, and one under the last value is noise.
local bestGain, smallGain, listedGain, soonGain = 0.10, 0.02, 0.005, 0.25
-- An empty slot, or a worn piece with almost no stats, counts as a plain white item: this share of a full green.
local whiteShare = 0.15
-- All your gold weighs as much as this many full greens in a big slot (Head), so a cheaper piece that is as good wins and a
-- dear one has to be worth it. A point of ranged DPS weighs as much as this many points of the best stat.
local goldInGreens, dpsInStatPoints = 1.28, 1.67
-- The plan's scores are rounded to 0.1, so a piece with the very same stats can score 0.05 more.
local scoreRounding = 0.0501

local rowKeys = { "Head", "Neck", "Shoulder", "Back", "Chest", "Wrist", "Hands", "Waist", "Legs", "Feet", "Finger", "Finger2",
	"Trinket", "Trinket2", "MainHand", "OffHand", "Ranged" }
local siblingRows = { Finger = "Finger2", Finger2 = "Finger", Trinket = "Trinket2", Trinket2 = "Trinket" }
local function slotOfRow(rowKey) return (rowKey:gsub("2$", "")) end

-- What the best random suffix gives per point of a green, with these weights.
local bestPointByWeights = setmetatable({}, { __mode = "k" })
local function bestPoint(weights)
	local best = bestPointByWeights[weights]
	if not best then
		best = 0
		for _, suffix in pairs(Planner.randomSuffixes) do
			local score = 0
			for stat, share in pairs(suffix.shares) do score = score + share / 10000 * (weights[stat] or 0) end
			best = math.max(best, score)
		end
		bestPointByWeights[weights] = best
	end
	return best
end

-- Every named piece of a plan, once: { key (its item id), slot, itemID, item, source, dps, firstBandIndex, scores }. Suffix picks
-- ("any green") stand for the listings AH has, so they are left out.
local planPiecesByBands = setmetatable({}, { __mode = "k" })
local function planPiecesOf(bands)
	if planPiecesByBands[bands] then return planPiecesByBands[bands] end
	local pieces, bySlotAndID = {}, {}
	for bandIndex, band in ipairs(bands) do
		for _, list in ipairs({ band.items, band.alternatives or {} }) do
			for _, item in ipairs(list) do
				if not Planner.IsSuffixPick(item) then
					local slotKey = item.slot .. ":" .. item.itemID
					local piece = bySlotAndID[slotKey]
					if not piece then
						piece = { key = item.itemID, slot = item.slot, itemID = item.itemID, item = item, source = item.source or {}, dps = item.dps,
							firstBandIndex = bandIndex, scores = {} }
						bySlotAndID[slotKey] = piece
						pieces[#pieces + 1] = piece
					end
					piece.scores[bandIndex] = piece.scores[bandIndex] or item.score or 0
				end
			end
		end
	end
	planPiecesByBands[bands] = pieces
	return pieces
end

-- The level from which a plan puts a one-hander in the off hand; nil for a class that does not.
local function offHandWeaponLevelOf(bands)
	for _, band in ipairs(bands) do
		for _, list in ipairs({ band.items, band.alternatives or {} }) do
			for _, item in ipairs(list) do
				if item.slot == "OffHand" and not Planner.IsSuffixPick(item) and Planner.GearSlotOf(item.itemID) == "MainHand" then return band.minLevel end
			end
		end
	end
end

-- The level a plan piece can be worn at: what the game says, for a quest the level it is given at. The page names a piece only
-- in the bands where it is among the best, so its first band counts only when the class wears its armor type from there.
local function planPieceStart(piece, bands, classFile)
	local band = bands[piece.firstBandIndex]
	local requiredLevel = select(5, C_Item.GetItemInfo(piece.itemID))
	if not requiredLevel then
		Planner.RequestItemData(piece.itemID)
		return band.minLevel
	end
	local level = math.max(requiredLevel, piece.source.minLevel or 1)
	if level <= 1 then return band.minLevel end
	if level < band.minLevel and piece.slot ~= "Ranged" and not Planner.CanUseGear(piece.itemID, piece.slot, classFile, level) then return band.minLevel end
	return math.max(bands[1].minLevel, level)
end

----------------------------------------------------------------------------------------------------
-- The comparison, in the background
----------------------------------------------------------------------------------------------------
local function dpsOf(ownPiece) return (ownPiece.stats or {}).ITEM_MOD_DAMAGE_PER_SECOND_SHORT or 0 end

-- The score of a row's worn piece in a band, kept.
local function wornScore(row, bandIndex, weightsByBand)
	if not row.worn then return 0 end
	local score = row.wornScores[bandIndex]
	if not score then
		local weights = weightsByBand[bandIndex]
		score = Planner.GearScore(row.worn.stats, weights)
		-- A ranged weapon's score is its other stats, like the pieces it is compared with.
		if row.slot == "Ranged" then score = score - dpsOf(row.worn) * (weights.ITEM_MOD_DAMAGE_PER_SECOND_SHORT or 0) end
		row.wornScores[bandIndex] = score
	end
	return score
end

-- What a plain white item scores in a slot at a level, kept.
local function whiteScore(job, slot, level)
	local bySlot = job.whiteScores[slot] or {}
	job.whiteScores[slot] = bySlot
	if not bySlot[level] then
		bySlot[level] = math.max(0.01, whiteShare * Planner.GreenGearPoints(slot, level) * bestPoint(job.weightsByBand[job.bandByLevel[level]]))
	end
	return bySlot[level]
end

-- How much better a piece is than the worn one of a row, at the level it is worn first or yours: 0.44 is 44% better. Nil when
-- it is not. A ranged weapon or wand is its DPS.
local function gainOver(job, row, piece)
	local level = math.max(job.level, piece.start)
	local bandIndex = job.bandByLevel[level]
	local score, had = piece.score, wornScore(row, bandIndex, job.weightsByBand)
	if row.slot == "Ranged" and piece.dps then
		local wornDps = row.worn and dpsOf(row.worn) or 0
		-- No upgrade within 10% DPS of a worn one with better stats.
		if piece.dps <= wornDps + scoreRounding or wornDps >= piece.dps * 0.9 and had > score + scoreRounding then return nil end
		return piece.dps / math.max(wornDps, piece.dps * whiteShare) - 1
	end
	-- A two-hander takes the off hand's place too.
	if row.key == "MainHand" and piece.isTwoHand and job.rowByKey.OffHand then had = had + wornScore(job.rowByKey.OffHand, bandIndex, job.weightsByBand) end
	if score <= had + scoreRounding then return nil end
	return score / math.max(had, whiteScore(job, row.slot, level)) - 1
end

-- One for either hand, not a main hand one.
local function isOneHandWeapon(itemID) return select(4, C_Item.GetItemInfoInstant(itemID)) == "INVTYPE_WEAPON" end

-- A piece: { key, itemID, start, score (at the level it is worn first or yours), dps, isTwoHand }, and source for one that AH
-- did not list. Its place in the lists: row.pieces and row.gains, one entry each, so thousands stay small.
local function compareInRow(job, row, piece)
	local gain = gainOver(job, row, piece)
	if gain and gain > listedGain then row.pieces[#row.pieces + 1], row.gains[#row.gains + 1] = piece, gain end
end
local comparePiece
function comparePiece(job, slot, piece)
	if piece.start > job.to then return end
	local seenKeys = job.seenKeys[slot] or {}
	job.seenKeys[slot] = seenKeys
	if not seenKeys[piece.key] then
		for _, row in ipairs(job.rowsBySlot[slot] or {}) do compareInRow(job, row, piece) end
		-- A piece AH sells comes from the plan's page, this visit and the scan: once is enough.
		if not piece.source or Planner.IsSoldAtAuction(piece.itemID, piece.source) then seenKeys[piece.key] = true end
	end
	-- A dual wielder's one-hander fits the off hand too.
	if slot == "MainHand" and job.offHandWeaponLevel and not piece.isTwoHand and math.max(job.level, piece.start) >= job.offHandWeaponLevel
		and isOneHandWeapon(piece.itemID) then comparePiece(job, "OffHand", piece) end
end

local function comparePlanPiece(job, piece)
	-- Far above the levels shown: no item data is asked for it.
	if job.bands[piece.firstBandIndex].minLevel > job.to + nextLevels or not Planner.GearFitsClassSlot(piece.itemID, piece.slot, job.classFile) then return end
	local source = piece.source
	-- A craft that binds on pickup needs the profession.
	if source.kind == "crafted" and not job.professionRanks[source.profession] and not Planner.IsSoldAtAuction(piece.itemID, source) then return end
	local start = planPieceStart(piece, job.bands, job.classFile)
	if start > job.to then return end
	comparePiece(job, piece.slot, { key = piece.key, itemID = piece.itemID, start = start, score = Planner.GearScoreAt(piece, job.bandByLevel[math.max(job.level, start)]),
		dps = piece.dps, isTwoHand = Planner.IsTwoHander(piece.itemID), source = source, item = piece.item })
end

local function compareVisitListing(job, listing)
	local slot, candidate = Planner.VisitGearCandidate(listing, job.bands, job.extras)
	if not candidate or candidate.start > job.to or candidate.bestScore <= 0 and not candidate.option.dps then return end
	comparePiece(job, slot, { key = (listing.itemKey.itemSuffix or 0) == 0 and listing.itemKey.itemID or listing.key, itemID = listing.itemKey.itemID,
		start = candidate.start, score = candidate.scores[job.bandByLevel[math.max(job.level, candidate.start)]] or candidate.bestScore,
		dps = candidate.option.dps, isTwoHand = candidate.isTwoHand })
end

-- The random suffix of an AH piece's key ("item id:item level:suffix id") as an AH item key, nil for a named one.
local function itemKeyOf(key)
	if type(key) ~= "string" then return nil end
	local itemID, itemLevel, suffixID = key:match("^(%d+):(%d+):(%d+)$")
	return itemID and { itemID = tonumber(itemID), itemLevel = tonumber(itemLevel), itemSuffix = tonumber(suffixID), battlePetSpeciesID = 0 } or nil
end
local function placeOf(piece, ownership)
	local itemKey = itemKeyOf(piece.key)
	return Planner.GearPlace({ itemID = piece.itemID, itemKey = itemKey, listingSuffix = itemKey and Planner.randomSuffixes[itemKey.itemSuffix] }, ownership)
end

-- A piece in the bags or bank that no list named (a quest reward you did not put on yet).
local function compareOwnPiece(job, owned)
	local slot = Planner.GearSlotOf(owned.itemID)
	local requiredLevel = select(5, C_Item.GetItemInfo(owned.link or owned.itemID))
	if owned.status == "equipped" or not slot or not requiredLevel or requiredLevel > job.to or not job.rowsBySlot[slot]
		or not Planner.GearFitsClassSlot(owned.itemID, slot, job.classFile)
		or slot ~= "Ranged" and not Planner.CanUseGear(owned.itemID, slot, job.classFile, math.max(job.level, requiredLevel)) then return end
	local start, stats = math.max(job.bands[1].minLevel, requiredLevel), owned.stats or {}
	local weights = job.weightsByBand[job.bandByLevel[math.max(job.level, start)]]
	local ownPiece = { key = "own:" .. (owned.link or owned.itemID), itemID = owned.itemID, link = owned.link, start = start,
		score = Planner.GearScore(stats, weights) - (slot == "Ranged" and dpsOf(owned) * (weights.ITEM_MOD_DAMAGE_PER_SECOND_SHORT or 0) or 0),
		dps = slot == "Ranged" and stats.ITEM_MOD_DAMAGE_PER_SECOND_SHORT or nil, isTwoHand = Planner.IsTwoHander(owned.itemID), source = {}, place = owned.status }
	local isSuffixCopy = owned.link ~= nil and Planner.IsSuffixLink(owned.link, owned.itemID)
	-- Whether a listed piece is this copy: the same item, and of a random-suffix one the same suffix.
	local function isThisCopy(piece)
		if piece.itemID ~= owned.itemID or piece.link then return false end
		local itemKey = itemKeyOf(piece.key)
		if not itemKey then return not isSuffixCopy end
		return isSuffixCopy and owned.link:find(Planner.randomSuffixes[itemKey.itemSuffix].phrase .. "]", 1, true) ~= nil
	end
	local rows = {}
	for _, row in ipairs(job.rowsBySlot[slot]) do rows[#rows + 1] = row end
	if slot == "MainHand" and job.offHandWeaponLevel and job.level >= job.offHandWeaponLevel and isOneHandWeapon(owned.itemID) then rows[#rows + 1] = job.rowByKey.OffHand end
	for _, row in ipairs(rows) do
		local isListed = false
		for _, piece in ipairs(row.pieces) do isListed = isListed or isThisCopy(piece) end
		if not isListed then compareInRow(job, row, ownPiece) end
	end
end

-- The pieces that are only in the mail: bought, they are gone from AH's lists. Of a random-suffix item only the suffixes bought
-- here are known.
local function mailListings(ownership)
	local listings = {}
	for itemID in pairs(not ownership.isClassPlan and ownership.mailPlaces or {}) do
		if Planner.GearSlotOf(itemID) then
			local suffixes = ownership.mailPlaces[itemID] == "bought" and Planner.SuffixesInMail(itemID) or {}
			if not next(suffixes) then listings[#listings + 1] = { key = "item:" .. itemID, itemKey = { itemID = itemID, itemLevel = 0, itemSuffix = 0 } } end
			for suffixID, itemLevel in pairs(suffixes) do
				listings[#listings + 1] = { key = itemID .. ":" .. itemLevel .. ":" .. suffixID,
					itemKey = { itemID = itemID, itemLevel = itemLevel, itemSuffix = suffixID, battlePetSpeciesID = 0 } }
			end
		end
	end
	return listings
end

-- The lists to walk, each with what compares one of its elements. Your own pieces last: they check the others.
local function listsOf(job)
	local lists = { { planPiecesOf(job.bands), comparePlanPiece }, { mailListings(job.ownership), compareVisitListing },
		{ Planner.VisitGearListings(), compareVisitListing } }
	for slot, pieces in pairs(job.scannedPieces) do
		lists[#lists + 1] = { pieces, function(_, piece) comparePiece(job, slot, piece) end }
	end
	lists[#lists + 1] = { job.ownership.isClassPlan and {} or job.ownership.pieces or {}, compareOwnPiece }
	return lists
end

-- The finished comparison, and the one being worked out.
local finished, job
local function stepJob()
	if not job then return end
	if InCombatLockdown() then
		C_Timer.After(1, stepJob)
		return
	end
	local stopAt, steps = debugprofilestop() + compareMs, 0
	while job.lists[job.listAt] do
		local list = job.lists[job.listAt]
		local element = list[1][job.at]
		if element then
			list[2](job, element)
			job.at = job.at + 1
		else
			job.listAt, job.at = job.listAt + 1, 1
		end
		steps = steps + 1
		if steps % 10 == 0 and debugprofilestop() >= stopAt then
			C_Timer.After(0, stepJob)
			return
		end
	end
	finished, job = job, nil
	finished.lists, finished.seenKeys, finished.scannedPieces = nil, nil, nil
	Planner.gearUpgradesVersion = Planner.gearUpgradesVersion + 1
	Planner.RequestRefresh("listings")
	-- The mini planner counts them on its Gear switch.
	Planner.RequestRefresh("prices")
end
Planner.gearUpgradesVersion = 0

-- What the comparison reads of the character: its gear by link, its professions, class and level. Not the bags' other items:
-- they change with every loot.
local function gearText(plan, ownership)
	local parts = { tostring(plan.classFile), tostring(plan.specName), tostring(plan.characterGUID), tostring(ownership.isClassPlan), plan.level }
	for _, piece in ipairs(ownership.isClassPlan and {} or ownership.pieces or {}) do
		if Planner.GearSlotOf(piece.itemID) then parts[#parts + 1] = piece.status .. (piece.inventorySlot or "") .. (piece.link or piece.itemID) end
	end
	for _, profession in ipairs(plan.professions or {}) do parts[#parts + 1] = profession.name end
	local inMail = {}
	for itemID, place in pairs(not ownership.isClassPlan and ownership.mailPlaces or {}) do
		if Planner.GearSlotOf(itemID) then
			inMail[#inMail + 1] = place .. itemID
			for suffixID in pairs(place == "bought" and Planner.SuffixesInMail(itemID) or {}) do inMail[#inMail + 1] = itemID .. ":" .. suffixID end
		end
	end
	table.sort(inMail)
	parts[#parts + 1] = table.concat(inMail, ",")
	return table.concat(parts, "|")
end

-- The comparison for a plan, or the one before it for the same character while a new one is worked out. Nil before the first.
local function comparisonOf(plan, bands, ownership)
	local extras = { classFile = plan.classFile, weights = ownership.weights, level = plan.level }
	local _, scannedPieces, isScanPending = Planner.ScannedGear(bands, extras)
	local gear = gearText(plan, ownership)
	local function isCurrent(other)
		-- A running one ends first when only a new listing came: Check AH brings some with every page.
		return other and other.bands == bands and other.gear == gear and other.scanned == scannedPieces and (other == job or other.seenGearVersion == Planner.seenGearVersion)
			and other.visit == Planner.auctionVisit and other.itemDataVersion == Planner.itemDataVersion
	end
	-- Without the scan's pieces the lists would show and then change: they wait for it.
	if not isScanPending and not isCurrent(finished) and not isCurrent(job) then
		local isRunning = job ~= nil
		local lastLevel = bands[#bands].maxLevel
		local level = math.max(bands[1].minLevel, math.min(lastLevel, plan.level))
		job = { bands = bands, gear = gear, scanned = scannedPieces, scannedPieces = scannedPieces, seenGearVersion = Planner.seenGearVersion, visit = Planner.auctionVisit,
			itemDataVersion = Planner.itemDataVersion, characterKey = Planner.GearPlanKey(plan), classFile = plan.classFile, specName = plan.specName, ownership = ownership,
			extras = extras, professionRanks = ownership.professionRanks, level = level, to = math.min(lastLevel, level + nextLevels), bandByLevel = {}, weightsByBand = {},
			whiteScores = {}, rows = {}, rowByKey = {}, rowsBySlot = {}, seenKeys = {}, listAt = 1, at = 1 }
		for shownLevel = level, job.to do job.bandByLevel[shownLevel] = Planner.CurrentBandIndex(bands, shownLevel) or 1 end
		for bandIndex, band in ipairs(bands) do job.weightsByBand[bandIndex] = Planner.BandWeights(band, ownership) or {} end
		local wornByRow = {}
		for _, piece in ipairs(ownership.isClassPlan and {} or ownership.pieces or {}) do
			local rowKey = piece.status == "equipped" and Planner.gearRowKeyByInventorySlot[piece.inventorySlot]
			if rowKey then wornByRow[rowKey] = piece end
		end
		for _, rowKey in ipairs(rowKeys) do
			-- With a two-hander in the main hand there is no off hand to buy for.
			if not (rowKey == "OffHand" and wornByRow.MainHand and Planner.IsTwoHander(wornByRow.MainHand.itemID)) then
				local row = { key = rowKey, slot = slotOfRow(rowKey), worn = wornByRow[rowKey], wornScores = {}, pieces = {}, gains = {} }
				job.rows[#job.rows + 1], job.rowByKey[rowKey] = row, row
				job.rowsBySlot[row.slot] = job.rowsBySlot[row.slot] or {}
				table.insert(job.rowsBySlot[row.slot], row)
			end
		end
		job.offHandWeaponLevel = job.rowByKey.OffHand and offHandWeaponLevelOf(bands)
		job.lists = listsOf(job)
		if not isRunning then C_Timer.After(0, stepJob) end
	end
	local isSamePlan = finished and finished.bands == bands and finished.characterKey == Planner.GearPlanKey(plan) and finished.specName == plan.specName
	return isSamePlan and finished or nil, gear
end

----------------------------------------------------------------------------------------------------
-- The prices, and the best buys
----------------------------------------------------------------------------------------------------
-- The upgrades of a plan: { plan, ownership, level, to, rows }, a row per slot { key, slot, worn, pieces, gains (each piece that
-- beats the worn one and by how much) }. Kept until the comparison, your gear or a price it read changes. Nil without a gear plan.
-- isReady false: still being worked out.
local kept
-- Whether no price the upgrades read changed since: at AH other prices come all the time.
local function arePricesKept(upgrades)
	if upgrades.priceVersion == Planner.priceVersion and upgrades.searchCount == Planner.priceSearchCount then return true end
	local changedItems = Planner.PriceChangedItems(upgrades.priceVersion, upgrades.searchCount)
	if not changedItems then return false end
	for itemID in pairs(changedItems) do if upgrades.readItemIDs[itemID] then return false end end
	upgrades.priceVersion, upgrades.searchCount = Planner.priceVersion, Planner.priceSearchCount
	return true
end
-- What you have of the things the crafts take, and the recipes you know.
local function craftStock(upgrades, ownership)
	local counts = {}
	for index, itemID in ipairs(upgrades.craftItemIDs) do
		counts[index] = (ownership.carriedBags[itemID] or 0) + (ownership.bank[itemID] or 0) + (ownership.inMail[itemID] or 0)
	end
	return table.concat(counts, ",") .. tostring(ownership.knownRecipes)
end
function Planner.GearUpgrades(plan)
	local bands = Planner.GearBands(plan.classFile, plan.specName)
	if not bands then return nil end
	local ownership = Planner.CollectOwnership(plan)
	local comparison, gear = comparisonOf(plan, bands, ownership)
	if not comparison then return { plan = plan, ownership = ownership, level = plan.level, rows = {}, rowByKey = {}, isReady = false } end
	local favor = Planner.PlanFavor(plan)
	local key = table.concat({ Planner.gearListingsVersion, Planner.itemDataVersion, tostring(favor) }, ":")
	if kept and kept.comparison == comparison and kept.key == key and arePricesKept(kept) then
		-- Other bags with the same gear: only the crafts read them.
		if kept.ownership ~= ownership and comparison.gear == gear and craftStock(kept, ownership) == craftStock(kept, kept.ownership) then kept.ownership = ownership end
		if kept.ownership == ownership then return kept end
	end
	local scan = Planner.GearScan()
	-- The items you have, so only their pieces are looked at closer.
	local ownedIDs = {}
	for _, piece in ipairs(not ownership.isClassPlan and ownership.pieces or {}) do ownedIDs[piece.itemID] = true end
	for itemID in pairs(not ownership.isClassPlan and ownership.mailPlaces or {}) do ownedIDs[itemID] = true end
	kept = { comparison = comparison, ownership = ownership, key = key, plan = plan, level = comparison.level, to = comparison.to, rows = comparison.rows,
		rowByKey = comparison.rowByKey, bandByLevel = comparison.bandByLevel, weightsByBand = comparison.weightsByBand, isReady = true, ownedIDs = ownedIDs,
		scannedNamed = scan and scan.named or {}, scannedSuffixed = scan and scan.suffixed or {}, favor = favor,
		priceVersion = Planner.priceVersion, searchCount = Planner.priceSearchCount, readItemIDs = {}, craftItemIDs = {}, planPrices = {}, offersByRow = {} }
	return kept
end

-- The items a craft buys at AH: its reagents, its pattern, and every crate and its fill for missing Favor.
local function craftItemIDs(craft)
	local itemIDs = {}
	for _, reagentRow in ipairs(craft.rows) do if not reagentRow.vendor then itemIDs[#itemIDs + 1] = reagentRow.itemID end end
	itemIDs[#itemIDs + 1] = craft.patternItemID
	for _, crate in ipairs(craft.missingFavor > 0 and Planner.crates.list or {}) do
		itemIDs[#itemIDs + 1], itemIDs[#itemIDs + 2] = crate.itemID, crate.fillItemID
	end
	return itemIDs
end

-- A plan or own piece's price, how it is had and its craft: { price, kind, craft }, kept with the upgrades.
local function planPriceOf(upgrades, piece)
	local known = upgrades.planPrices[piece.key]
	if known then return known end
	local source, ownership = piece.source, upgrades.ownership
	known = {}
	upgrades.planPrices[piece.key] = known
	if piece.item and Planner.IsSoldAtAuction(piece.itemID, source) then
		local price, _, isNoneListed = Planner.NamedGearPrice(piece.itemID)
		known.price = not isNoneListed and price or nil
		upgrades.readItemIDs[piece.itemID] = true
	end
	if known.price then
		known.kind = "buy"
	elseif source.kind == "crafted" and ownership.professionRanks[source.profession] then
		known.craft = Planner.GearCraft(piece.item, ownership, upgrades.favor)
		known.kind, known.price = "craft", known.craft.total
		for _, itemID in ipairs(craftItemIDs(known.craft)) do
			upgrades.readItemIDs[itemID] = true
			upgrades.craftItemIDs[#upgrades.craftItemIDs + 1] = itemID
		end
	elseif source.kind == "vendor" or piece.item and Planner.IsHardToGet(piece.item) then
		known.kind = source.kind
	end
	return known
end

-- What a piece costs now and how it is had. kind: "buy" (for sale at AH), "craft" (its pattern and reagents), "quest", "drop",
-- "rare" or "vendor"; nil: nothing sells it now. Read for thousands of pieces at a time: a scanned one is one lookup.
local function priceOf(upgrades, piece)
	if piece.source then
		local known = planPriceOf(upgrades, piece)
		return known.price, known.kind
	end
	local key, price = piece.key, nil
	if type(key) == "number" then
		price = Planner.NamedGearPrices()[key] or upgrades.scannedNamed[key]
	else
		local listing = Planner.GearListings()[key]
		price = listing and listing.price or upgrades.scannedSuffixed[key]
	end
	return price, price and "buy" or nil
end

local function ownPlaceOf(upgrades, piece)
	return upgrades.ownedIDs[piece.itemID] and (piece.place or placeOf(piece, upgrades.ownership)) or nil
end

-- A piece as the views show it: { rowKey, slot, key, itemID, itemKey, listingSuffix, link, planItem, source, start, isNext, gain, price,
-- kind, craft, place, isBoe }. Made for the shown ones, kept with the upgrades.
local function offerOf(upgrades, row, piece, gain)
	local offers = upgrades.offersByRow[row.key] or {}
	upgrades.offersByRow[row.key] = offers
	local offer = offers[piece]
	if not offer then
		local price, kind = priceOf(upgrades, piece)
		local itemKey = itemKeyOf(piece.key)
		offer = { rowKey = row.key, slot = row.slot, key = piece.key, itemID = piece.itemID, itemKey = itemKey, listingSuffix = itemKey and Planner.randomSuffixes[itemKey.itemSuffix],
			link = piece.link, planItem = piece.item, source = piece.source or {}, start = piece.start, isNext = piece.start > upgrades.level, gain = gain, price = price,
			kind = kind, craft = piece.source and planPriceOf(upgrades, piece).craft or nil, place = ownPlaceOf(upgrades, piece) }
		-- One you bought is still a BoE when AH has none left. A craft to make is with what binds to you.
		offer.isBoe = kind == "buy" or offer.place ~= nil and (piece.source == nil or select(14, C_Item.GetItemInfo(piece.link or piece.itemID)) == 2)
		offers[piece] = offer
	end
	return offer
end

-- Every upgrade of a row that can be had or is yours. One you wear in the other ring's or hand's place is no piece to get.
function Planner.GearRowOffers(upgrades, row)
	local offers = {}
	for index, piece in ipairs(row.pieces) do
		local offer = offerOf(upgrades, row, piece, row.gains[index])
		if offer.place ~= "equipped" and (offer.place or offer.kind) then offers[#offers + 1] = offer end
	end
	return offers
end

-- The Upgrades view's left side: { best, soon, small, none }, each a list of { row, offer }, the biggest upgrade first. best: a
-- buy per slot, the most upgrade for its cost. soon: a piece within three levels beats it by 25% or more. small: a buy of 10%
-- or less. none: nothing at AH; offer is a quest, drop or vendor piece, or nil. A piece you got already keeps its row.
-- maxCopper: no piece above it. Kept with the upgrades until your gold changes.
function Planner.GearBestBuys(upgrades, maxCopper)
	local money = math.max(1, GetMoney())
	local known = upgrades.bestBuys
	if known and known.money == money and known.maxCopper == maxCopper then return known.groups end
	local level = upgrades.level
	local bandIndex = upgrades.isReady and upgrades.bandByLevel[level]
	local point = bandIndex and bestPoint(upgrades.weightsByBand[bandIndex]) or 0
	-- The value of a copper, and of a point of ranged DPS, in score.
	local copperWeight, dpsWeight = goldInGreens * Planner.GreenGearPoints("Head", level) * point / money, dpsInStatPoints * point
	local groups, takenKeys = { best = {}, soon = {}, small = {}, none = {} }, {}
	local ownedIDs, browsedNamed, scannedNamed, listings, scannedSuffixed = upgrades.ownedIDs, Planner.NamedGearPrices(), upgrades.scannedNamed,
		Planner.GearListings(), upgrades.scannedSuffixed
	-- Written out, no calls for a listed piece: a full AH has thousands that beat a poor one, and each new price reads them again.
	local function fill(row)
		-- What the other ring, trinket or hand takes.
		local pieces, gains, takenKey = row.pieces, row.gains, takenKeys[siblingRows[row.key] or row.key == "OffHand" and "MainHand"]
		local isRanged = row.slot == "Ranged"
		-- A two-hander takes the off hand's place: its value is less by what that gives.
		local offHand = row.key == "MainHand" and upgrades.rowByKey.OffHand
		local lostOffHand = offHand and wornScore(offHand, bandIndex, upgrades.weightsByBand) or 0
		local owned, ownedGain, ownedNext, ownedNextGain
		local free, freeGain
		-- What you have, the best thing AH does not sell, and what is for sale: its index and price.
		local saleIndexes, salePrices, saleCount, lastLevel = {}, {}, 0, level + soonLevels
		for index = 1, #pieces do
			local piece = pieces[index]
			local key = piece.key
			local place = ownedIDs[piece.itemID] and ownPlaceOf(upgrades, piece)
			if key == takenKey or place == "equipped" then
				-- The other ring's.
			elseif place then
				local gain = gains[index]
				if piece.start > level then
					if piece.start <= lastLevel and gain > (ownedNextGain or 0) then ownedNext, ownedNextGain = piece, gain end
				elseif gain > (ownedGain or 0) then
					owned, ownedGain = piece, gain
				end
			elseif piece.start <= lastLevel then
				local price, kind
				if piece.source then
					price, kind = priceOf(upgrades, piece)
				else
					local listing = listings[key]
					price, kind = listing and listing.price or browsedNamed[key] or scannedSuffixed[key] or scannedNamed[key], "buy"
				end
				if kind == "buy" or kind == "craft" then
					if price and not (maxCopper and price > maxCopper) then
						saleCount = saleCount + 1
						saleIndexes[saleCount], salePrices[saleCount] = index, price
					end
				elseif kind and piece.start <= level and gains[index] > (freeGain or smallGain) then
					free, freeGain = piece, gains[index]
				end
			end
		end
		-- The most value in reach of your gold; nothing in reach: the most value. And the cheapest small one: they are all
		-- about as good.
		local today, todayGain, todayValue, isTodayAffordable, small, smallPrice, smallestGain
		-- What you have already must be beaten by as much as what you wear.
		local leastGain = ownedGain and (1 + bestGain) * (1 + ownedGain) - 1 or bestGain
		for at = 1, saleCount do
			local index, price = saleIndexes[at], salePrices[at]
			local piece, gain = pieces[index], gains[index]
			if piece.start <= level then
				if gain > leastGain then
					local value, isAffordable = (isRanged and piece.dps and piece.dps * dpsWeight or piece.score) - price * copperWeight, price <= money
					if piece.isTwoHand then value = value - lostOffHand end
					if not today or isAffordable and not isTodayAffordable or isAffordable == isTodayAffordable and value > todayValue then
						today, todayGain, todayValue, isTodayAffordable = piece, gain, value, isAffordable
					end
				elseif gain > smallGain and gain <= bestGain and (not smallPrice or price < smallPrice) then
					small, smallPrice, smallestGain = piece, price, gain
				end
			end
		end
		if not today and owned then today, todayGain, todayValue = owned, ownedGain, (isRanged and owned.dps and owned.dps * dpsWeight or owned.score) - (owned.isTwoHand and lostOffHand or 0) end
		-- Worth waiting for: in reach of your gold, and with its cost still more value than what you would buy today.
		local function isMuchBetter(gain) return gain >= soonGain and (1 + gain) / (1 + (todayGain or 0)) - 1 >= soonGain end
		local soon, soonGainShown, soonValue
		if ownedNext and isMuchBetter(ownedNextGain) then
			soon, soonGainShown = ownedNext, ownedNextGain
		else
			for at = 1, saleCount do
				local piece, gain, price = pieces[saleIndexes[at]], gains[saleIndexes[at]], salePrices[at]
				if piece.start > level and price <= money and isMuchBetter(gain) then
					local value = (isRanged and piece.dps and piece.dps * dpsWeight or piece.score) - price * copperWeight - (piece.isTwoHand and lostOffHand or 0)
					if value > (soonValue or todayValue or -math.huge) then soon, soonGainShown, soonValue = piece, gain, value end
				end
			end
		end
		local group, piece, gain
		if soon then group, piece, gain = groups.soon, soon, soonGainShown
		elseif today then group, piece, gain = todayGain > bestGain and groups.best or groups.small, today, todayGain
		elseif small then group, piece, gain = groups.small, small, smallestGain
		else group, piece, gain = groups.none, free, freeGain end
		takenKeys[row.key] = piece and piece.key
		group[#group + 1] = { row = row, offer = piece and offerOf(upgrades, row, piece, gain) or nil }
	end
	-- The weaker ring first: the best one goes there, the other takes the next.
	for _, row in ipairs(upgrades.rows) do
		local sibling = siblingRows[row.key] and upgrades.rowByKey[siblingRows[row.key]]
		if not sibling then
			fill(row)
		elseif row.key == row.slot then
			local isSiblingWeaker = wornScore(sibling, bandIndex, upgrades.weightsByBand) < wornScore(row, bandIndex, upgrades.weightsByBand)
			fill(isSiblingWeaker and sibling or row)
			fill(isSiblingWeaker and row or sibling)
		end
	end
	local orderOf = {}
	for index, row in ipairs(upgrades.rows) do orderOf[row] = index end
	for _, group in pairs(groups) do
		table.sort(group, function(left, right)
			local leftGain, rightGain = left.offer and left.offer.gain or -1, right.offer and right.offer.gain or -1
			if leftGain ~= rightGain then return leftGain > rightGain end
			return orderOf[left.row] < orderOf[right.row]
		end)
	end
	upgrades.bestBuys = { money = money, maxCopper = maxCopper, groups = groups }
	return groups
end

-- What Check AH searches: the plan's pieces AH can sell that beat what you wear, what the crafts take, and each slot's greens
-- and blues of any suffix (Planner.GearCheckRequests).
function Planner.GearUpgradeRequests(upgrades)
	local itemIDs, browsedRows, exampleBySlot = {}, {}, {}
	for _, band in ipairs(Planner.GearBands(upgrades.plan.classFile, upgrades.plan.specName)) do
		for _, item in ipairs(band.items) do exampleBySlot[item.slot] = exampleBySlot[item.slot] or item end
	end
	for _, row in ipairs(upgrades.rows) do
		for _, piece in ipairs(row.pieces) do
			if piece.item and not ownPlaceOf(upgrades, piece) then
				if Planner.IsSoldAtAuction(piece.itemID, piece.source) then itemIDs[#itemIDs + 1] = piece.itemID end
				local craft = planPriceOf(upgrades, piece).craft
				for _, itemID in ipairs(craft and craftItemIDs(craft) or {}) do itemIDs[#itemIDs + 1] = itemID end
			end
		end
		browsedRows[#browsedRows + 1] = { item = exampleBySlot[row.slot] }
	end
	return Planner.GearCheckRequests({ isRange = true, entries = {} }, upgrades.ownership, nil,
		{ itemIDs = itemIDs, rows = browsedRows, wearLevel = upgrades.to, from = math.max(1, upgrades.level - 9), to = upgrades.to })
end

-- What Buy buys: that piece once, with its suffix.
function Planner.GearOfferPurchase(offer, name)
	return { itemID = offer.itemID, itemKey = offer.itemKey, name = name, count = 1, shownTotal = offer.price, bagsVersion = Planner.bagsVersion }
end

-- What a click on Craft does now: the shopping list of that one craft and its buy state (Planner.BuyActionBarState).
function Planner.GearCraftBuyState(offer, upgrades)
	local option = { key = "craft:" .. offer.itemID, kind = "craft", itemID = offer.itemID, entry = offer.planItem, source = offer.source, isCraft = true }
	local rows = Planner.GearShoppingRows({ isRange = true, entries = { { item = offer.planItem, slot = { chosen = option, shown = option } } } },
		upgrades.ownership, Planner.PlanFavor(upgrades.plan))
	return Planner.BuyActionBarState(rows)
end

-- The count on the mini planner's Gear switch: best buys of 50% or more you do not have yet. isShown: the Gear view shows, so
-- the count is its list's; else new prices count at most every 10 s: at AH they come all the time.
local bigCount = { value = 0 }
function Planner.BigGearUpgradeCount(isShown)
	local plan = Planner.ResolvePlan()
	local key = table.concat({ tostring(plan.characterGUID), tostring(plan.classFile), tostring(plan.specName), plan.level, Planner.planVersion,
		Planner.itemDataVersion, Planner.scannedGearVersion, Planner.gearUpgradesVersion }, ":")
	if not isShown and bigCount.key == key and GetTime() - bigCount.countedAt < 10 then return bigCount.value end
	bigCount.key, bigCount.countedAt, bigCount.value = key, GetTime(), 0
	local upgrades = Planner.GearUpgrades(plan)
	for _, entry in ipairs(upgrades and Planner.GearBestBuys(upgrades).best or {}) do
		if entry.offer.gain >= 0.5 and not entry.offer.place then bigCount.value = bigCount.value + 1 end
	end
	return bigCount.value
end

----------------------------------------------------------------------------------------------------
-- How a piece reads
----------------------------------------------------------------------------------------------------
-- Where a piece you have is, in green.
local placeTexts = { equipped = "Equipped", bags = "In bags", bank = "In bank", bought = "Bought", mail = "In the mail" }
function Planner.GearPlaceText(place)
	if place == "carried" then return "On " .. UnitName("player") end
	return placeTexts[place]
end

-- The tooltip lines of a craft's parts.
function Planner.GearCraftLines(craft)
	local Style = Planner.Style
	local lines = {
		{ "Reagents", craft.cost.unpriced and "No price yet" or Style.GoldText(craft.cost.craft), craft.cost.unpriced and "amber" or "text" },
		{ "Pattern", craft.isKnown and "Known" or craft.favorCost and (craft.favorCost .. " Favor")
			or craft.patternPrice and (craft.patternPrice > 0 and Style.GoldText(craft.patternPrice) or "Have it") or "No price yet",
			craft.isKnown and "green" or (not craft.patternPrice) and "amber" or "text" },
	}
	if craft.cratePlan then
		local plan, crate = craft.cratePlan, craft.crateChoice.crate
		lines[#lines + 1] = { string.format("%d %s + %d %s", plan.crateCount, plan.crateCount == 1 and "crate" or "crates", plan.fillCount,
			C_Item.GetItemInfo(crate.fillItemID) or crate.fillName), Style.GoldText(plan.cost) }
		lines[#lines + 1] = { "Turn-in silver", "-" .. Style.GoldText(plan.cost - plan.netCost), "textDim" }
	end
	if craft.total then lines[#lines + 1] = { "Craft", Style.GoldText(craft.total) } end
	local ageText = not craft.cost.unpriced and Planner.PriceAgeText(craft.cost.maxAge)
	if ageText then lines[#lines + 1] = { ageText, nil, "amber" } end
	return lines
end

-- The color of an upgrade by its size; a worse piece is red.
function Planner.GearGainColor(percent)
	-- As the number reads: 49.6% shows as 50%.
	percent = math.floor(percent * 100 + 0.5) / 100
	if percent < 0 then return "worse" end
	if percent < 0.10 then return "upgradeSmall" end
	if percent < 0.25 then return "upgradeMedium" end
	if percent < 0.50 then return "upgradeLarge" end
	return "upgradeHuge"
end

-- "+44%", and "200%+" at most: over an empty slot or a poor piece the number says nothing more.
function Planner.GearGainText(gain)
	if gain >= 2 then return "200%+" end
	return "+" .. math.floor(gain * 100 + 0.5) .. "%"
end

-- An upgrade's name in two parts, its item quality: the suffix of a listing ("of Agility") tells the stats, so a name that
-- does not fit loses the end of its first part.
function Planner.GearOfferName(offer)
	local name, _, quality = C_Item.GetItemInfo(offer.link or offer.itemID)
	if not name then
		Planner.RequestItemData(offer.itemID)
		name, quality = Planner.KeptGearName(offer.itemID)
	end
	if offer.link then name = offer.link:match("%[(.-)%]") or name end
	return name or offer.planItem and offer.planItem.name or ("item " .. offer.itemID), offer.listingSuffix and " " .. offer.listingSuffix.phrase or "", quality or offer.itemKey and 2
end
function Planner.GearOfferFullName(offer)
	local name, suffixText = Planner.GearOfferName(offer)
	return name .. suffixText
end

local sourceLabels = { quest = "Quest", drop = "Drop", rare = "Drop", vendor = "Vendor" }
function Planner.GearSourceLabel(offer) return sourceLabels[offer.kind] end

-- The tooltip lines of how a piece is had: a quest's name, zone and level, a drop's mob, zone and chance, a vendor, or a
-- craft's parts.
function Planner.GearOfferLines(offer)
	local source, lines = offer.source, {}
	local function add(label, value)
		if value then lines[#lines + 1] = { label, tostring(value), "text" } end
	end
	if offer.kind == "quest" then
		add("Quest", source.quest or source.text)
		add("Zone", source.dungeon or source.where)
		add("Level", source.minLevel)
	elseif offer.kind == "drop" or offer.kind == "rare" then
		add("Drops from", source.npc)
		add("Zone", source.dungeon or source.where)
		add("Drop chance", source.chance)
	elseif offer.kind == "vendor" then
		local vendor, zone = source.text:match("^(.-), (.+)$")
		add("Vendor", vendor or source.text)
		add("Zone", zone)
	elseif offer.craft then
		return Planner.GearCraftLines(offer.craft)
	end
	return lines
end

-- The game's tooltip of a piece on GameTooltip, with how it is had.
function Planner.ShowGearOfferTooltip(owner, offer, anchor)
	GameTooltip:SetOwner(owner, anchor)
	Planner.SetPieceTooltip(offer)
	Planner.Style.AddTooltipBlock(Planner.GearOfferLines(offer))
end

-- A click on a piece: right-click searches AH for it, a modified click links it. True when it was one of them.
function Planner.HandleGearOfferClick(offer, button)
	if button == "RightButton" then
		-- Its full name: a search for the item id would find every other suffix too.
		Planner.SearchItemAtAuction(nil, Planner.GearOfferFullName(offer))
		return true
	end
	if not IsModifiedClick() then return false end
	local link = offer.link or select(2, C_Item.GetItemInfo(offer.itemID))
	if link then HandleModifiedItemClick(link) end
	return true
end
