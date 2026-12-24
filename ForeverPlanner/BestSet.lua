-- The best full set: a Drops run compares one piece at a time, so a worn set bonus (Darkmantle) beats every single piece.
-- From that run's results this picks the pieces to try in the slots of the worn set, writes them as text for wowsims'
-- Combinations > Import From Bags, and reads the CSV of its best full sets. The view is BestSetView.lua.

local _, Planner = ...
local sim = Planner.simParts
-- Head to feet in Planner.simParts.slots: the slots of armor sets.
local armorSlotCount = 10
-- The best pieces tried per slot, and the most full sets one run may have (a few minutes in a browser).
local triedPerSlot, maxCombinations = 2, 2500
-- A piece you have that no sim rated is tried when its item level is at most this much lower than the worn one's.
local itemLevelRoom = 10
local slotByEquipLocation = { INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_CLOAK = 4, INVTYPE_CHEST = 5, INVTYPE_ROBE = 5,
	INVTYPE_WRIST = 6, INVTYPE_HAND = 7, INVTYPE_WAIST = 8, INVTYPE_LEGS = 9, INVTYPE_FEET = 10 }

local function armorSlotOf(itemID)
	return slotByEquipLocation[select(4, C_Item.GetItemInfoInstant(itemID))]
end

-- The armor sets with one of these items: { name, pieces = { [item id] = slot index } } each.
local function setsWith(isWanted)
	local found = {}
	for _, armorSet in ipairs(Planner.armorSets) do
		local pieces, hasWanted = {}, false
		for itemID, slotIndex in armorSet[2]:gmatch("(%d+):(%d+)") do
			itemID = tonumber(itemID)
			pieces[itemID] = tonumber(slotIndex)
			hasWanted = hasWanted or isWanted[itemID] == true
		end
		if hasWanted then found[#found + 1] = { name = armorSet[1], pieces = pieces } end
	end
	return found
end

-- The slots where a worn set counts (2 pieces or more), and the name of the biggest one: { [slot index] = true }, name.
-- nil without a set.
local wornSetCache = {}
function Planner.WornSetSlots(gear)
	local key = table.concat(gear, ",", 1, armorSlotCount)
	if wornSetCache.key == key then return wornSetCache.slots, wornSetCache.name end
	local isWorn = {}
	for slotIndex = 1, armorSlotCount do isWorn[gear[slotIndex]] = true end
	local slots, name, mostPieces = nil, nil, 0
	for _, armorSet in ipairs(setsWith(isWorn)) do
		local setSlots = {}
		for slotIndex = 1, armorSlotCount do
			if armorSet.pieces[gear[slotIndex]] then setSlots[#setSlots + 1] = slotIndex end
		end
		if #setSlots >= 2 then
			slots = slots or {}
			for _, slotIndex in ipairs(setSlots) do slots[slotIndex] = true end
			if #setSlots > mostPieces then name, mostPieces = armorSet.name, #setSlots end
		end
	end
	wornSetCache = { key = key, slots = slots, name = name }
	return slots, name
end

-- When a paste of a Drops result has all that counts: every upgrade, and the pieces to try per slot of the worn set, which
-- come among the losses. check(text) takes the paste part by part and returns true at the end. Not past about 1.5 MB.
local maxParts = 180
function Planner.SimPasteCheck(plan)
	local gear = sim.wornGear(plan)
	local missing, isSeen, partCount, hasAllUpgrades = {}, {}, 0, false
	for slotIndex in pairs(Planner.WornSetSlots(gear) or {}) do missing[slotIndex] = triedPerSlot end
	for slotIndex = 1, armorSlotCount do isSeen[gear[slotIndex]] = true end
	return function(text)
		partCount = partCount + 1
		hasAllUpgrades = hasAllUpgrades or Planner.HasAllUpgrades(text)
		if next(missing) then
			-- An id is whole only when something follows it: the part can end inside one.
			for itemID in text:gmatch("item=(%d+)%D") do
				itemID = tonumber(itemID)
				if not isSeen[itemID] then
					isSeen[itemID] = true
					local slotIndex = armorSlotOf(itemID)
					if missing[slotIndex] then missing[slotIndex] = missing[slotIndex] > 1 and missing[slotIndex] - 1 or nil end
				end
			end
		end
		return hasAllUpgrades and (next(missing) == nil or partCount >= maxParts)
	end
end

----------------------------------------------------------------------------------------------------
-- The pieces to try
----------------------------------------------------------------------------------------------------
-- An item's level, kept from its last read: the game forgets item data. nil while it was never read; it is asked for.
local itemLevels = {}
local function itemLevelOf(itemID)
	local itemLevel = select(4, C_Item.GetItemInfo(itemID))
	if itemLevel then itemLevels[itemID] = itemLevel elseif not itemLevels[itemID] then Planner.RequestItemData(itemID) end
	return itemLevels[itemID]
end

-- The gear you have for the worn set's slots, not worn: slot index to { { itemID, itemLevel }, ... }, highest first; and
-- whether the data of one is still loading (that one is left out).
local function ownedPieces(ownership, setSlots, gear)
	local bySlot, isListed, isLoading = {}, {}, false
	for slotIndex = 1, armorSlotCount do isListed[gear[slotIndex]] = true end
	for _, piece in ipairs(ownership.pieces) do
		local slotIndex = not isListed[piece.itemID] and armorSlotOf(piece.itemID)
		if slotIndex and setSlots[slotIndex] then
			isListed[piece.itemID] = true
			local itemLevel = itemLevelOf(piece.itemID)
			if itemLevel then
				bySlot[slotIndex] = bySlot[slotIndex] or {}
				table.insert(bySlot[slotIndex], { itemID = piece.itemID, itemLevel = itemLevel })
			else
				isLoading = true
			end
		end
	end
	for _, pieces in pairs(bySlot) do
		table.sort(pieces, function(left, right)
			if left.itemLevel ~= right.itemLevel then return left.itemLevel > right.itemLevel end
			return left.itemID < right.itemID
		end)
	end
	return bySlot, isLoading
end

-- The pieces to try: { slots = { { name, items = { { itemID, isOwned }, ... } }, ... }, combinations (full sets with the worn
-- pieces), text (for Import From Bags), key (the pieces, to see a change), isIncomplete (the saved results do not have the
-- pieces of every slot), isLoading (item data of a piece you have is not there yet) }. isOwnedOnly: only what you have. nil without a worn set.
function Planner.BestSetPieces(plan, ownership, isOwnedOnly)
	local sims = sim.planCharacter(plan).upgradeSims
	local gear = sim.wornGear(plan)
	local setSlots = Planner.WornSetSlots(gear)
	if not sims or not setSlots then return nil end
	local ownedBySlot, isLoading = ownedPieces(ownership, setSlots, gear)
	-- What the Drops run rated for these slots, best first. All of them lose the same set bonus, so their order holds.
	local ratedBySlot, gainByItem = {}, {}
	-- The best upgrade of the slots outside the worn set: it is tried against a set piece that comes along there.
	local upgradeBySlot = {}
	for _, upgrade in ipairs(sims.upgrades) do
		if not upgrade.isSuffix and not upgradeBySlot[upgrade.slotIndex] then upgradeBySlot[upgrade.slotIndex] = upgrade.itemID end
	end
	for _, list in ipairs({ sims.upgrades, sims.losses or {} }) do
		for _, rated in ipairs(list) do
			if setSlots[rated.slotIndex] and not rated.isSuffix and rated.itemID ~= gear[rated.slotIndex] then
				ratedBySlot[rated.slotIndex] = ratedBySlot[rated.slotIndex] or {}
				table.insert(ratedBySlot[rated.slotIndex], rated)
				gainByItem[rated.itemID] = rated.gain
			end
		end
	end
	local itemsBySlot, isPicked = {}, {}
	local function pick(slotIndex, itemID, isSetPiece)
		if isPicked[itemID] or itemID == gear[slotIndex] then return end
		isPicked[itemID] = true
		itemsBySlot[slotIndex] = itemsBySlot[slotIndex] or {}
		table.insert(itemsBySlot[slotIndex], { itemID = itemID, isSetPiece = isSetPiece })
	end
	for slotIndex = 1, armorSlotCount do
		if setSlots[slotIndex] then
			local rated, owned = ratedBySlot[slotIndex] or {}, ownedBySlot[slotIndex] or {}
			table.sort(rated, sim.byGain)
			local wornLevel = itemLevelOf(gear[slotIndex]) or sims.itemLevels[slotIndex]
			if isOwnedOnly then
				for index, piece in ipairs(owned) do
					if index <= triedPerSlot + 1 and piece.itemLevel >= wornLevel - itemLevelRoom then pick(slotIndex, piece.itemID) end
				end
			else
				for index = 1, math.min(triedPerSlot, #rated) do pick(slotIndex, rated[index].itemID) end
				-- The best piece you have comes along too: the best rated one, else the highest one no sim has rated.
				local bestOwned
				for _, piece in ipairs(owned) do
					local gain = gainByItem[piece.itemID]
					if gain and (not bestOwned or gain > gainByItem[bestOwned]) then bestOwned = piece.itemID end
				end
				local highest = owned[1]
				if not bestOwned and highest and highest.itemLevel >= wornLevel - itemLevelRoom
					and not sims.others:find("," .. highest.itemID .. ",", 1, true) then bestOwned = highest.itemID end
				if bestOwned then pick(slotIndex, bestOwned) end
			end
		end
	end
	-- A piece of another set brings the rest of its set, also in the slots outside the worn set: alone it shows nothing of
	-- its bonus. A set can have more versions of a piece, one per spec: the pieces that are the same one in the list's order.
	if not isOwnedOnly then
		for _, armorSet in ipairs(setsWith(isPicked)) do
			local idsBySlot = {}
			for itemID, slotIndex in pairs(armorSet.pieces) do
				idsBySlot[slotIndex] = idsBySlot[slotIndex] or {}
				table.insert(idsBySlot[slotIndex], itemID)
			end
			local isWornSet, version, bestGain = false, 1, nil
			local hasPicked = {}
			for slotIndex, ids in pairs(idsBySlot) do
				table.sort(ids)
				for index, itemID in ipairs(ids) do
					isWornSet = isWornSet or gear[slotIndex] == itemID
					if isPicked[itemID] then
						hasPicked[slotIndex] = true
						local gain = gainByItem[itemID] or -math.huge
						if not bestGain or gain > bestGain then version, bestGain = index, gain end
					end
				end
			end
			if not isWornSet then
				for slotIndex, ids in pairs(idsBySlot) do
					if not hasPicked[slotIndex] then pick(slotIndex, ids[math.min(version, #ids)], true) end
					if not setSlots[slotIndex] and upgradeBySlot[slotIndex] then pick(slotIndex, upgradeBySlot[slotIndex]) end
				end
				for slotIndex, items in pairs(itemsBySlot) do
					for _, entry in ipairs(items) do entry.isSetPiece = entry.isSetPiece or armorSet.pieces[entry.itemID] == slotIndex end
				end
			end
		end
	end
	local isIncomplete = false
	for slotIndex in pairs(setSlots) do isIncomplete = isIncomplete or (not isOwnedOnly and itemsBySlot[slotIndex] == nil) end
	local function countCombinations()
		local combinations = 1
		for _, items in pairs(itemsBySlot) do combinations = combinations * (#items + 1) end
		return combinations
	end
	-- Too many for one run: the slot with the most pieces, the last of them, loses its last one that is no set piece, else its last one.
	while countCombinations() > maxCombinations do
		local fullest
		for slotIndex = 1, armorSlotCount do
			if itemsBySlot[slotIndex] and (not fullest or #itemsBySlot[slotIndex] >= #itemsBySlot[fullest]) then fullest = slotIndex end
		end
		local items = itemsBySlot[fullest]
		local dropped = #items
		for index = #items, 1, -1 do
			if not items[index].isSetPiece then
				dropped = index
				break
			end
		end
		table.remove(items, dropped)
		if #items == 0 then itemsBySlot[fullest] = nil end
	end
	local slots, ids, specs = {}, {}, {}
	for slotIndex = 1, armorSlotCount do
		local items = itemsBySlot[slotIndex]
		if items then
			for _, item in ipairs(items) do
				item.isOwned = Planner.IsGearOwned({ itemID = item.itemID }, ownership)
				ids[#ids + 1], specs[#specs + 1] = item.itemID, { id = item.itemID }
			end
			slots[#slots + 1] = { name = sim.slots[slotIndex][1], items = items }
		end
	end
	table.sort(ids)
	return { slots = slots, combinations = countCombinations(), text = Planner.EncodeJson({ class = plan.classFile:lower(), items = specs }),
		key = table.concat(ids, ","), isIncomplete = isIncomplete, isLoading = isLoading }
end

----------------------------------------------------------------------------------------------------
-- The results
----------------------------------------------------------------------------------------------------
-- The full sets of a Combinations result that beat the worn gear, best first: { gear, talents, sets = { { gain, percent, pieces =
-- { { slotIndex, itemID, name }, ... } }, ... } }, or nil when the text is something else.
function Planner.ParseBestSets(text)
	local results = sim.readResults(text)
	-- In a Drops result the worn gear has no rank.
	if not results or results.worn.rank == "" then return nil end
	local worn = results.worn
	local found = { metric = results.metric, gear = worn.gear, talents = worn.talents, sets = {} }
	for _, row in ipairs(results.rows) do
		local pieces = {}
		for slotIndex, itemID in ipairs(row.gear) do
			if itemID ~= worn.gear[slotIndex] and itemID ~= 0 then
				pieces[#pieces + 1] = { slotIndex = slotIndex, itemID = itemID, name = sim.pieceName(row, slotIndex) }
			end
		end
		if row.percent >= sim.minPercent and #pieces > 0 then found.sets[#found.sets + 1] = { gain = row.gain, percent = row.percent, pieces = pieces } end
	end
	table.sort(found.sets, function(left, right) return left.gain > right.gain end)
	return found
end

-- The armor and talents a result is for, as text.
local function setupText(gear, talents)
	return table.concat(gear, ",", 1, armorSlotCount) .. "|" .. (talents or "")
end

-- Saves a pasted Combinations result. Returns what is wrong with it, or nil.
function Planner.SaveBestSets(plan, ownership, text, isOwnedOnly)
	local found = Planner.ParseBestSets(text)
	if not found then return "This is not a Combinations result. Open the file in Notepad, copy all and paste it here." end
	local gear = sim.wornGear(plan)
	for slotIndex = 1, armorSlotCount do
		if found.gear[slotIndex] ~= gear[slotIndex] then return "This result is for other gear than you wear. Use Run sims first, so wowsims has your gear." end
	end
	-- wowsims keeps the pieces of the run before, so a run with what you have can hold others.
	for _, set in ipairs(isOwnedOnly and found.sets or {}) do
		for _, piece in ipairs(set.pieces) do
			if not Planner.IsGearOwned({ itemID = piece.itemID }, ownership) then
				return "This result has pieces you do not have. Click Clear Items on wowsims before Import From Bags, then sim again."
			end
		end
	end
	local pieces = Planner.BestSetPieces(plan, ownership, isOwnedOnly)
	found.savedAt, found.key = time(), pieces and pieces.key
	local character = sim.planCharacter(plan)
	character.bestSets = character.bestSets or {}
	character.bestSets[isOwnedOnly and "owned" or "all"] = found
end

-- Per saved result, until the next paste drops it.
local sourcesCache = setmetatable({}, { __mode = "k" })
local function sourcesFor(found)
	if sourcesCache[found] then return sourcesCache[found] end
	local items = {}
	for _, set in ipairs(found.sets) do
		for _, piece in ipairs(set.pieces) do items[#items + 1] = piece end
	end
	sourcesCache[found] = sim.sourcesOf(items)
	return sourcesCache[found]
end

local standings = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
-- One of the two rows: { state = "none" (not simmed), "loading" (item data), "keep" (the worn set wins) or "sets", isCertain (known without a run), isOld (other armor, talents or, for
-- what you have, other pieces since), savedAt, sets = { { gain, ownedCount, pieces = { { slot, itemID, name, wornID, wornLink, isOwned,
-- status (where you have it: "bags", "bank"), who, place, kind, chance }, ... } }, ... } }.
local function bestSetRow(plan, ownership, found, key)
	if not found then return { state = "none", sets = {} } end
	local gear, talents = sim.wornGear(plan), sim.planCharacter(plan).simTalents or found.talents
	local row = { state = #found.sets > 0 and "sets" or "keep", savedAt = found.savedAt, sets = {},
		isOld = setupText(gear, talents) ~= setupText(found.gear, found.talents) or (key ~= nil and key ~= found.key) }
	local sources = sourcesFor(found)
	local statusByItem, linkBySlot = {}, {}
	for _, piece in ipairs(ownership.pieces) do statusByItem[piece.itemID] = statusByItem[piece.itemID] or piece.status end
	for _, worn in ipairs(sim.planCharacter(plan).equipment or {}) do linkBySlot[worn.slot] = worn.id == found.gear[sim.indexByInventorySlot[worn.slot]] and worn.link or nil end
	for index, set in ipairs(found.sets) do
		local shown = { gain = set.gain, percent = set.percent, ownedCount = 0, pieces = {} }
		for _, piece in ipairs(set.pieces) do
			local best
			for _, source in ipairs(sources[piece.itemID]) do
				if not best or (source.chance or 0) > (best.chance or 0) then best = source end
			end
			local isOwned = Planner.IsGearOwned({ itemID = piece.itemID }, ownership)
			if isOwned then shown.ownedCount = shown.ownedCount + 1 end
			shown.pieces[#shown.pieces + 1] = { slot = sim.slots[piece.slotIndex][1], itemID = piece.itemID, name = piece.name, wornID = found.gear[piece.slotIndex],
				wornLink = linkBySlot[sim.slots[piece.slotIndex][2]], status = statusByItem[piece.itemID],
				isOwned = isOwned, place = best and best.place or "Other", kind = best and best.kind, chance = best and best.chance,
				who = best and (best.kind == "reputation" and standings[tonumber(best.who)] or best.who) or "" }
		end
		row.sets[index] = shown
	end
	return row
end

-- The rows on top of the slots: { setName, all, owned }. nil without a worn set or without results of a Drops run.
function Planner.BestSets(plan, ownership)
	local character = sim.planCharacter(plan)
	local slots, setName = Planner.WornSetSlots(sim.wornGear(plan))
	if not slots or not character.upgradeSims then return nil end
	local saved = character.bestSets or {}
	local ownedPiecesToTry = Planner.BestSetPieces(plan, ownership, true)
	local owned = bestSetRow(plan, ownership, saved.owned, ownedPiecesToTry.key)
	-- Nothing else to wear, or only pieces of one slot that the Drops run already rated worse: no sim needed.
	local isCertain = #ownedPiecesToTry.slots <= 1 and not ownedPiecesToTry.isLoading
	for _, item in ipairs(isCertain and ownedPiecesToTry.slots[1] and ownedPiecesToTry.slots[1].items or {}) do
		isCertain = isCertain and character.upgradeSims.others:find("," .. item.itemID .. ",", 1, true) ~= nil
	end
	if ownedPiecesToTry.isLoading and owned.state == "none" then owned.state = "loading" end
	if isCertain then owned = { state = "keep", isCertain = true, sets = {} } end
	return { setName = setName, slots = slots, all = bestSetRow(plan, ownership, saved.all), owned = owned }
end
