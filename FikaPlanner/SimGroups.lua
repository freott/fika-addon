-- Upgrade groups: pieces that pay off only together. A Drops run compares one piece at a time, so a worn set (Darkmantle) beats
-- every single piece, and a new set's bonus never shows. This picks the pieces to try from the BiS list (BisList.lua), writes them as text for
-- wowsims' Combinations > Import From Bags, and reads the CSV of its full sets. SimSlots.lua shows them, SimGroupsView.lua has the steps.

local _, Planner = ...
local sim = Planner.simParts
-- Head to feet in Planner.simParts.slots: the slots of armor sets.
local armorSlotCount = 10
-- The most full sets one run may have. The site sims each with 10,000 fights: 256 sets take about as long as a Drops run.
local maxCombinations = 600
-- A piece you have that the BiS list does not name is tried when its item level is at most this much lower than the worn one's.
local itemLevelRoom = 10
-- The groups listed per count of pieces still to get.
local listedPerRow = 5
local slotByEquipLocation = { INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_CLOAK = 4, INVTYPE_CHEST = 5, INVTYPE_ROBE = 5,
	INVTYPE_WRIST = 6, INVTYPE_HAND = 7, INVTYPE_WAIST = 8, INVTYPE_LEGS = 9, INVTYPE_FEET = 10 }

local function armorSlotOf(itemID)
	return slotByEquipLocation[select(4, C_Item.GetItemInfoInstant(itemID))]
end

-- What the groups are against: { name, slots = { [slot index] = true } (where the worn sets that are not in the BiS set count, 2
-- pieces or more; the name is the biggest one's) }; with isCompleting when no such set is worn, but a set of the BiS set is not
-- complete (the name is that one's). nil when there is neither.
local function targetSet(gear, build)
	local bisCounts, slotsByName = Planner.BisSetCounts(build), {}
	for slotIndex = 1, armorSlotCount do
		local setName = Planner.ArmorSetName(gear[slotIndex])
		if setName then
			slotsByName[setName] = slotsByName[setName] or {}
			table.insert(slotsByName[setName], slotIndex)
		end
	end
	local target = { slots = {} }
	local mostPieces = 0
	for setName, slotIndexes in pairs(slotsByName) do
		if #slotIndexes >= 2 and not bisCounts[setName] then
			for _, slotIndex in ipairs(slotIndexes) do target.slots[slotIndex] = true end
			if #slotIndexes > mostPieces or #slotIndexes == mostPieces and setName < target.name then target.name, mostPieces = setName, #slotIndexes end
		end
	end
	if target.name then return target end
	for setName, count in pairs(bisCounts) do
		if #(slotsByName[setName] or {}) < count and (not target.name or setName < target.name) then target.name, target.isCompleting = setName, true end
	end
	return target.name and target or nil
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

-- The gear you have for the worn set's slots that your class wears, not worn: slot index to { { itemID, itemLevel }, ... },
-- highest first.
local function ownedPieces(plan, ownership, setSlots, gear)
	local bySlot, isListed, isWearable = {}, {}, {}
	for _, subClassID in ipairs(Planner.WearableArmorSubClasses(plan.classFile, plan.level)) do isWearable[subClassID] = true end
	for slotIndex = 1, armorSlotCount do isListed[gear[slotIndex]] = true end
	for _, piece in ipairs(ownership.pieces) do
		local slotIndex = not isListed[piece.itemID] and armorSlotOf(piece.itemID)
		if slotIndex and setSlots[slotIndex] and isWearable[select(7, C_Item.GetItemInfoInstant(piece.itemID))] then
			isListed[piece.itemID] = true
			local itemLevel = itemLevelOf(piece.itemID)
			if itemLevel then
				bySlot[slotIndex] = bySlot[slotIndex] or {}
				table.insert(bySlot[slotIndex], { itemID = piece.itemID, itemLevel = itemLevel })
			end
		end
	end
	for _, pieces in pairs(bySlot) do
		table.sort(pieces, function(left, right)
			if left.itemLevel ~= right.itemLevel then return left.itemLevel > right.itemLevel end
			return left.itemID < right.itemID
		end)
	end
	return bySlot
end

-- The pieces to try: { target (targetSet), slots = { { name, items = { { itemID, isOwned }, ... } }, ... }, combinations (full sets with
-- the worn pieces), text (for Import From Bags) }. nil when no set is in the way or to complete, and without a BiS list for
-- the character's talents.
function Planner.SimGroupPieces(plan, ownership)
	local build = Planner.CharacterBisBuild(plan)
	local gear = sim.wornGear(plan)
	local target = build and targetSet(gear, build)
	if not target then return nil end
	local setSlots = target.slots
	local ownedBySlot = ownedPieces(plan, ownership, setSlots, gear)
	local function isOwned(itemID) return Planner.IsGearOwned({ itemID = itemID }, ownership) end
	-- The list's pieces for a slot, the BiS set's first, then best first. One with a random suffix is left out: AH rarely has
	-- that suffix.
	local function listedItems(slotIndex)
		local listed = {}
		local slot = build.slotByName[sim.slots[slotIndex][1]]
		for _, isBis in ipairs({ true, false }) do
			for _, item in ipairs(slot and slot.items or {}) do
				if item.isBis == isBis and not item.suffix and item.itemID ~= gear[slotIndex] then listed[#listed + 1] = item end
			end
		end
		return listed
	end
	local itemsBySlot, isPicked = {}, {}
	local function pick(slotIndex, itemID, gain)
		if isPicked[itemID] or itemID == gear[slotIndex] then return end
		isPicked[itemID] = true
		itemsBySlot[slotIndex] = itemsBySlot[slotIndex] or {}
		table.insert(itemsBySlot[slotIndex], { itemID = itemID, gain = gain or -math.huge, isOwned = isOwned(itemID) })
	end
	-- Of the listed pieces of one set the best one, or the one you have: a raid set's pieces are also crafted.
	local function setVersion(listed, setName)
		local best
		for _, item in ipairs(listed) do
			if Planner.ArmorSetName(item.itemID) == setName and (not best or isOwned(item.itemID) and not isOwned(best.itemID)) then best = item end
		end
		return best
	end
	local function pickBest(slotIndex)
		local listed = listedItems(slotIndex)
		local setName = listed[1] and Planner.ArmorSetName(listed[1].itemID)
		local best = setName and setVersion(listed, setName) or listed[1]
		if best then pick(slotIndex, best.itemID, best.gain) end
	end
	for slotIndex = 1, armorSlotCount do
		if setSlots[slotIndex] then
			pickBest(slotIndex)
			-- The best piece you have comes along: the best listed one, else the highest one the list does not name.
			local bestOwned
			for _, item in ipairs(listedItems(slotIndex)) do
				if isOwned(item.itemID) and (not bestOwned or item.gain > bestOwned.gain) then bestOwned = item end
			end
			local highest = (ownedBySlot[slotIndex] or {})[1]
			if bestOwned then
				pick(slotIndex, bestOwned.itemID, bestOwned.gain)
			elseif highest and highest.itemLevel >= (itemLevelOf(gear[slotIndex]) or 0) - itemLevelRoom then
				pick(slotIndex, highest.itemID)
			end
		end
	end
	-- The whole armor sets of the BiS set, also in the slots outside the worn set: one piece alone shows nothing of the bonus.
	-- The best piece of such a slot stays out: it wins or loses alone, as the Drops run says.
	for slotIndex = 1, armorSlotCount do
		for setName in pairs(Planner.BisSetCounts(build)) do
			local setPiece = Planner.ArmorSetName(gear[slotIndex]) ~= setName and setVersion(listedItems(slotIndex), setName)
			if setPiece then
				pick(slotIndex, setPiece.itemID, setPiece.gain)
				for _, item in ipairs(itemsBySlot[slotIndex] or {}) do item.isSetPiece = item.isSetPiece or item.itemID == setPiece.itemID end
			end
		end
	end
	-- The missing pieces of the worn sets: one more keeps their bonus when another slot gives its piece up. A set has pieces for more
	-- specs under one name: yours is the one you have, else the one the list names; with neither only a slot's single piece is sure.
	for wornSlot = 1, armorSlotCount do
		local wornSet = setSlots[wornSlot] and Planner.ArmorSetName(gear[wornSlot])
		for slotIndex, itemIDs in pairs(wornSet and Planner.ArmorSetPieces(wornSet) or {}) do
			if Planner.ArmorSetName(gear[slotIndex]) ~= wornSet then
				local listed = setVersion(listedItems(slotIndex), wornSet)
				local setItemID = listed and listed.itemID or #itemIDs == 1 and itemIDs[1] or nil
				for _, itemID in ipairs(itemIDs) do
					if isOwned(itemID) and not (setItemID and isOwned(setItemID)) then setItemID = itemID end
				end
				if setItemID then pick(slotIndex, setItemID, listed and listed.itemID == setItemID and listed.gain or nil) end
			end
		end
	end
	local function countCombinations()
		local combinations = 1
		for _, items in pairs(itemsBySlot) do combinations = combinations * (#items + 1) end
		return combinations
	end
	-- Too many for one run: beside the BiS set's sets, the pieces the list does not name go first, then the worst you do not have.
	local function keepRank(item) return item.isSetPiece and 2 or item.isOwned and item.gain > -math.huge and 1 or 0 end
	while countCombinations() > maxCombinations do
		local worstSlot, worstIndex, worst
		for slotIndex = 1, armorSlotCount do
			for index, item in ipairs(itemsBySlot[slotIndex] or {}) do
				if not worst or keepRank(item) < keepRank(worst) or keepRank(item) == keepRank(worst) and item.gain < worst.gain then
					worstSlot, worstIndex, worst = slotIndex, index, item
				end
			end
		end
		table.remove(itemsBySlot[worstSlot], worstIndex)
		if #itemsBySlot[worstSlot] == 0 then itemsBySlot[worstSlot] = nil end
	end
	local slots, specs = {}, {}
	for slotIndex = 1, armorSlotCount do
		local items = itemsBySlot[slotIndex]
		if items then
			for _, item in ipairs(items) do specs[#specs + 1] = { id = item.itemID } end
			slots[#slots + 1] = { name = sim.slots[slotIndex][1], items = items }
		end
	end
	if #slots == 0 then return nil end
	return { target = target, slots = slots, combinations = countCombinations(), text = Planner.EncodeJson({ class = plan.classFile:lower(), items = specs }) }
end

----------------------------------------------------------------------------------------------------
-- The results
----------------------------------------------------------------------------------------------------
-- A Combinations result lists the best set first and ranks the worn gear with the rest: after its row no better set comes.
function Planner.HasAllSimGroups(text)
	return text:find("[,\t]%d+[,\t]yes[,\t]") ~= nil
end

-- The most percent that groups inside this one give when they count apart, each piece in one of them.
local function partsPercent(group, smallerGroups)
	local bitByItem = {}
	for index, piece in ipairs(group.pieces) do bitByItem[piece.itemID] = 2 ^ (index - 1) end
	local parts = {}
	for _, smaller in ipairs(smallerGroups) do
		local bits, isPart = 0, true
		for _, piece in ipairs(smaller.pieces) do
			if bitByItem[piece.itemID] then bits = bits + bitByItem[piece.itemID] else isPart = false end
		end
		if isPart then parts[#parts + 1] = { bits = bits, percent = smaller.percent } end
	end
	local bestByBits = {}
	local function best(freeBits)
		if bestByBits[freeBits] then return bestByBits[freeBits] end
		local percent = 0
		for _, part in ipairs(parts) do
			if bit.band(part.bits, freeBits) == part.bits then percent = math.max(percent, part.percent + best(freeBits - part.bits)) end
		end
		bestByBits[freeBits] = percent
		return percent
	end
	return best(2 ^ #group.pieces - 1)
end

local function piecesKey(itemIDs) return table.concat(itemIDs, ",") end

-- What each piece needs. better: the sets that beat the worn gear, the ones with the fewest pieces first. byItem: item id to the smallest
-- groups of other pieces with which it adds to the worn gear, { slotIndex, { gain (of the whole group), itemIDs }, ... }, where each piece
-- adds to the others; a piece that wins alone has one without others. gainByPieces: the gain of each set, by its item ids from head to feet.
-- isEachNeeded: false in a result saved before that was checked (Planner.SimPartners).
local function partnersOf(better)
	local partners = { byItem = {}, gainByPieces = {}, isEachNeeded = true }
	local sets = {}
	for index, group in ipairs(better) do
		local set = { itemIDs = {}, has = {} }
		for pieceIndex, piece in ipairs(group.pieces) do set.itemIDs[pieceIndex], set.has[piece.itemID] = piece.itemID, true end
		sets[index], partners.gainByPieces[piecesKey(set.itemIDs)] = set, group.gain
	end
	local function isInside(itemIDs, set)
		for _, itemID in ipairs(itemIDs) do if not set.has[itemID] then return false end end
		return true
	end
	-- A group that is as good with only some of its pieces is none. The difference of two percents can fall a hair short.
	local function isEachNeeded(index)
		for smaller = 1, index - 1 do
			if better[index].percent - better[smaller].percent < sim.minPercent - 0.001 and isInside(sets[smaller].itemIDs, sets[index]) then return false end
		end
		return true
	end
	for index, group in ipairs(better) do
		for _, piece in ipairs(isEachNeeded(index) and group.pieces or {}) do
			local options = partners.byItem[piece.itemID] or { slotIndex = piece.slotIndex }
			local hasSmaller = false
			for _, smaller in ipairs(options) do hasSmaller = hasSmaller or isInside(smaller.itemIDs, sets[index]) end
			if not hasSmaller then
				local otherIDs = {}
				for _, itemID in ipairs(sets[index].itemIDs) do if itemID ~= piece.itemID then otherIDs[#otherIDs + 1] = itemID end end
				options[#options + 1] = { gain = group.gain, itemIDs = otherIDs }
				partners.byItem[piece.itemID] = options
			end
		end
	end
	return partners
end

-- The partners (partnersOf) of the character's saved Combinations result, nil without one. One saved by a version that
-- kept none, or named pieces a group does as well without, has them of its groups.
function Planner.SimPartners(plan)
	local found = sim.planCharacter(plan).upgradeGroups
	if not found then return nil end
	local saved = found.partners
	if not saved or not saved.isEachNeeded then
		found.partners = partnersOf(found.groups)
		if saved then found.partners.gainByPieces = saved.gainByPieces end
	end
	return found.partners
end

-- What a set of these pieces (item ids from head to feet) gives.
function Planner.SimSetGain(partners, itemIDs) return partners.gainByPieces[piecesKey(itemIDs)] or 0 end

-- The groups of a Combinations result that beat the worn gear: { gear, talents, metric, isTopOnly (the site listed its 5 best sets only), partners (partnersOf), groups =
-- { { gain, percent, pieces = { { slotIndex, itemID, name }, ... } }, ... } }, smallest first, or nil when the text is something
-- else. Left out: a group no better than its parts, worn side by side (a helm that wins alone beside two set pieces).
function Planner.ParseSimGroups(text)
	local results = sim.readResults(text)
	-- In a Drops result the worn gear has no rank.
	if not results or results.worn.rank == "" then return nil end
	local worn = results.worn
	local better = {}
	for _, row in ipairs(results.rows) do
		local pieces = {}
		for slotIndex, itemID in ipairs(row.gear) do
			if itemID ~= worn.gear[slotIndex] and itemID ~= 0 then
				pieces[#pieces + 1] = { slotIndex = slotIndex, itemID = itemID, name = sim.pieceName(row, slotIndex) }
			end
		end
		if row.percent >= sim.minPercent and #pieces > 0 then better[#better + 1] = { gain = row.gain, percent = row.percent, pieces = pieces } end
	end
	table.sort(better, function(left, right)
		if #left.pieces ~= #right.pieces then return #left.pieces < #right.pieces end
		return left.gain > right.gain
	end)
	local found = { metric = results.metric, gear = worn.gear, talents = worn.talents, isTopOnly = #better == 5 and #results.rows == 5, groups = {}, partners = partnersOf(better) }
	for _, group in ipairs(better) do
		if group.percent >= partsPercent(group, found.groups) + sim.minPercent then found.groups[#found.groups + 1] = group end
	end
	return found
end

-- The armor and talents a result is for, as text.
local function setupText(gear, talents)
	return table.concat(gear, ",", 1, armorSlotCount) .. "|" .. (talents or "")
end

-- The bag tags keep the pieces of the groups (Planner.SimGroupItemIDs).
function Planner.NoteSimGroupsChanged()
	Planner.planVersion = Planner.planVersion + 1
	Planner.RequestRefresh("plan")
end

-- Saves a pasted Combinations result. Returns what is wrong with it, or nil.
function Planner.SaveSimGroups(plan, ownership, text)
	local found = Planner.ParseSimGroups(text)
	if not found then return "This is not a Combinations result. Open the file in Notepad, copy all and paste it here." end
	local gear = sim.wornGear(plan)
	for slotIndex = 1, armorSlotCount do
		if found.gear[slotIndex] ~= gear[slotIndex] then return "This result is for other gear than you wear. Use Run sims first, so wowsims has your gear." end
	end
	-- Without All the site lists its 5 best sets, which need the most pieces.
	local pieces = Planner.SimGroupPieces(plan, ownership)
	if found.isTopOnly and pieces and pieces.combinations > 8 then
		return "This result has only the 5 best sets. Tick All at Top results on wowsims, then sim again."
	end
	local triedItemIDs = {}
	for _, slot in ipairs(pieces and pieces.slots or {}) do
		for _, item in ipairs(slot.items) do triedItemIDs[#triedItemIDs + 1] = item.itemID end
	end
	found.savedAt, found.isTopOnly, found.triedItemIDs = time(), nil, "," .. table.concat(triedItemIDs, ",") .. ","
	sim.planCharacter(plan).upgradeGroups = found
	Planner.NoteSimGroupsChanged()
end

-- Per saved result, until the next paste drops it.
local sourcesCache = setmetatable({}, { __mode = "k" })
local function sourcesFor(found)
	if sourcesCache[found] then return sourcesCache[found] end
	local items = {}
	for _, group in ipairs(found.groups) do
		for _, piece in ipairs(group.pieces) do items[#items + 1] = piece end
	end
	sourcesCache[found] = sim.sourcesOf(items)
	return sourcesCache[found]
end

-- The rows over the slots: { setName, isCompleting (targetSet), state = "none" (not simmed), "keep" (nothing beats the worn set) or "groups",
-- isOld (other armor or talents since, or a piece of yours the sim did not try), isOtherSetup (other talents, or armor no sim knows), savedAt, rows = { { missingCount, groups = { { gain, percent, pieces = { { slot,
-- itemID, name, wornID, wornLink, isOwned, who, place, kind, chance }, ... } }, ... } }, ... } }: per count of pieces still to get the best groups,
-- the fewest first, each row better than the one before. nil without pieces to try or results of a Drops run.
function Planner.SimGroups(plan, ownership)
	local character = sim.planCharacter(plan)
	local gear = sim.wornGear(plan)
	local pieces = character.upgradeSims and Planner.SimGroupPieces(plan, ownership)
	if not pieces then return nil end
	local found = character.upgradeGroups
	if not found then return { setName = pieces.target.name, isCompleting = pieces.target.isCompleting, state = "none", rows = {} } end
	local shown = { setName = pieces.target.name, isCompleting = pieces.target.isCompleting, savedAt = found.savedAt, metric = found.metric, rows = {},
		isOld = setupText(gear, character.simTalents or found.talents) ~= setupText(found.gear, found.talents),
		isOtherSetup = character.simTalents ~= nil and character.simTalents ~= found.talents }
	-- A piece the sims know changes little: the groups still hold, though a new sim is more exact.
	local isKnown = {}
	for _, upgrade in ipairs(character.upgradeSims.upgrades) do isKnown[upgrade.itemID] = true end
	for slotIndex = 1, armorSlotCount do
		local itemID = gear[slotIndex]
		if itemID ~= found.gear[slotIndex] and not isKnown[itemID] and not found.triedItemIDs:find("," .. itemID .. ",", 1, true) then shown.isOtherSetup = true end
	end
	for _, slot in ipairs(pieces.slots) do
		for _, item in ipairs(slot.items) do
			shown.isOld = shown.isOld or item.isOwned and found.triedItemIDs:find("," .. item.itemID .. ",", 1, true) == nil
		end
	end
	local sources, linkBySlot = sourcesFor(found), {}
	for _, worn in ipairs(character.equipment or {}) do linkBySlot[worn.slot] = worn.id == found.gear[sim.indexByInventorySlot[worn.slot]] and worn.link or nil end
	-- The groups you wear by now: one in the same slots counts from there, one in other slots by itself.
	local wornGroups, waitingGroups = {}, {}
	for _, group in ipairs(found.groups) do
		local isWorn = true
		for _, piece in ipairs(group.pieces) do isWorn = isWorn and gear[piece.slotIndex] == piece.itemID end
		table.insert(isWorn and wornGroups or waitingGroups, group)
	end
	local function wornPart(group)
		local isInGroup, gain, percent = {}, 0, 0
		for _, piece in ipairs(group.pieces) do isInGroup[piece.slotIndex] = true end
		for _, worn in ipairs(wornGroups) do
			local isShared = false
			for _, piece in ipairs(worn.pieces) do isShared = isShared or isInGroup[piece.slotIndex] == true end
			if isShared and worn.percent > percent then gain, percent = worn.gain, worn.percent end
		end
		return gain, percent
	end
	local groupsByMissing, mostMissing = {}, 0
	for _, group in ipairs(waitingGroups) do
		-- One piece that wins alone is a plain upgrade: it is in the list already.
		if #group.pieces > 1 then
			local wornGain, wornPercent = wornPart(group)
			local entry = { gain = group.gain - wornGain, percent = group.percent - wornPercent, pieces = {} }
			local missingCount = 0
			for _, piece in ipairs(group.pieces) do
				local shownPiece = sim.bestSource(sources[piece.itemID])
				shownPiece.slot, shownPiece.itemID, shownPiece.name = sim.slots[piece.slotIndex][1], piece.itemID, piece.name
				shownPiece.wornID, shownPiece.wornLink = found.gear[piece.slotIndex], linkBySlot[sim.slots[piece.slotIndex][2]]
				shownPiece.isOwned = Planner.IsGearOwned({ itemID = piece.itemID }, ownership)
				if not shownPiece.isOwned then missingCount = missingCount + 1 end
				entry.pieces[#entry.pieces + 1] = shownPiece
			end
			groupsByMissing[missingCount] = groupsByMissing[missingCount] or {}
			table.insert(groupsByMissing[missingCount], entry)
			mostMissing = math.max(mostMissing, missingCount)
		end
	end
	local bestPercent = 0
	for missingCount = 0, mostMissing do
		local row = { missingCount = missingCount, groups = {} }
		for _, group in ipairs(groupsByMissing[missingCount] or {}) do
			-- Only those the row before does not beat.
			if group.percent >= bestPercent + sim.minPercent then row.groups[#row.groups + 1] = group end
		end
		table.sort(row.groups, function(left, right) return left.gain > right.gain end)
		for index = #row.groups, listedPerRow + 1, -1 do row.groups[index] = nil end
		if #row.groups > 0 then
			bestPercent = row.groups[1].percent
			shown.rows[#shown.rows + 1] = row
		end
	end
	shown.state = #shown.rows > 0 and "groups" or "keep"
	return shown
end

-- The pieces you hold for a group, for the bag tags: they are not for sale while you wait for the rest.
function Planner.SimGroupItemIDs(plan)
	local itemIDs = {}
	local found = sim.planCharacter(plan).upgradeGroups
	for _, group in ipairs(found and found.groups or {}) do
		for _, piece in ipairs(group.pieces) do itemIDs[piece.itemID] = true end
	end
	return itemIDs, found and found.savedAt or 0
end
