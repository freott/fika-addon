-- The slots of the Sims view: each gear slot's pieces in the order of the BiS list, what each gives on the worn gear (SimUpgrades.lua), and
-- the other pieces it needs to be an upgrade (SimGroups.lua). The view is SimsView.lua.

local _, Planner = ...

-- The groups of other pieces that make an item an upgrade, the fewest pieces first: { { gain (of the group), pieces = { { itemID, isOwned }, ... } },
-- ... }, or nil. The ones worn by now are not to get any more, and their gain is there already.
local function optionsFor(partners, itemID, ownership, isWorn)
	local options = {}
	for _, partnerGroup in ipairs(partners and partners.byItem[itemID] or {}) do
		local pieces, wornIDs = {}, {}
		for _, partnerID in ipairs(partnerGroup.itemIDs) do
			if isWorn[partnerID] then
				wornIDs[#wornIDs + 1] = partnerID
			else
				pieces[#pieces + 1] = { itemID = partnerID, isOwned = Planner.IsGearOwned({ itemID = partnerID }, ownership) }
			end
		end
		options[#options + 1] = { gain = partnerGroup.gain - Planner.SimSetGain(partners, wornIDs), pieces = pieces }
	end
	if #options == 0 then return nil end
	table.sort(options, function(left, right)
		if #left.pieces ~= #right.pieces then return #left.pieces < #right.pieces end
		return left.gain > right.gain
	end)
	-- An upgrade alone needs no group.
	return #options[1].pieces == 0 and { options[1] } or options
end

-- model: Planner.SimUpgrades, groups: Planner.SimGroups. Returns { { name, pieces, shown }, ... } and the same by name. pieces: { itemID, link, name, source, rank (in the BiS
-- list), isBis, isOwned, isWorn, upgrade (its own gain), options (optionsFor), hasGain }. shown: the pieces for the row of the
-- slot, the BiS pieces not worn, and the next one in the list that is an upgrade when none of them is; else what is worn.
function Planner.SimSlots(plan, ownership, model, groups)
	local bisList = Planner.BisList(plan, ownership, Planner.CharacterBisBuild(plan))
	local sim = Planner.simParts
	-- Groups simmed with another set, other talents or for another number say nothing about the gear now.
	local partners = groups and not groups.isOtherSetup and groups.metric == model.sims.metric and Planner.SimPartners(plan) or nil
	local partnerItems = {}
	for itemID in pairs(partners and partners.byItem or {}) do partnerItems[#partnerItems + 1] = { itemID = itemID } end
	table.sort(partnerItems, function(left, right) return left.itemID < right.itemID end)
	local partnerSources = sim.sourcesOf(partnerItems)
	local isWorn = {}
	for _, itemID in ipairs(sim.wornGear(plan)) do isWorn[itemID] = true end
	local slots, slotByName = {}, {}
	for slotIndex, simmedSlot in ipairs(model.slots) do
		local slot = { name = simmedSlot.name, pieces = {}, shown = {} }
		local entryByItem, isListed = {}, {}
		for _, entry in ipairs(simmedSlot.entries) do entryByItem[entry.upgrade.itemID] = entry end
		local function add(piece)
			-- Nobody knows yet where it comes from: no help.
			if not (piece.source.kind or piece.isBis or piece.isSuffix or piece.isOwned or piece.isWorn) then return end
			isListed[piece.itemID] = true
			if not piece.isWorn then
				local entry = entryByItem[piece.itemID]
				piece.upgrade = entry and entry.upgrade
				piece.options = not piece.upgrade and optionsFor(partners, piece.itemID, ownership, isWorn) or nil
				piece.hasGain = piece.upgrade ~= nil or piece.options ~= nil
			end
			slot.pieces[#slot.pieces + 1] = piece
		end
		local bisSlot = bisList and bisList.slotByName[slot.name]
		for _, item in ipairs(bisSlot and bisSlot.items or {}) do
			add({ itemID = item.itemID, name = Planner.GearItemName(item.itemID) .. (item.suffix and " " .. item.suffix or ""), isSuffix = item.suffix ~= nil, source = item.source,
				rank = item.rank, isBis = item.isBis, isOwned = item.isOwned, isWorn = item.isWorn })
		end
		for _, entry in ipairs(simmedSlot.entries) do
			local upgrade = entry.upgrade
			if not isListed[upgrade.itemID] then
				add({ itemID = upgrade.itemID, name = upgrade.name, isSuffix = upgrade.isSuffix, source = entry, isOwned = upgrade.isOwned, isWorn = isWorn[upgrade.itemID] == true })
			end
		end
		-- The BiS list and the run name only the best ones: a piece that wins in a group can be neither.
		for _, item in ipairs(partnerItems) do
			local itemID = item.itemID
			if not isListed[itemID] and sim.slots[partners.byItem[itemID].slotIndex][1] == slot.name then
				add({ itemID = itemID, name = Planner.GearItemName(itemID), source = sim.bestSource(partnerSources[itemID]), isOwned = Planner.IsGearOwned({ itemID = itemID }, ownership),
					isWorn = isWorn[itemID] == true })
			end
		end
		for _, worn in ipairs(simmedSlot.worn) do
			if not isListed[worn.itemID] then add({ itemID = worn.itemID, link = worn.link, name = Planner.GearItemName(worn.itemID), source = {}, isOwned = true, isWorn = true }) end
		end
		local hasGain, wornPiece = false, nil
		for _, piece in ipairs(slot.pieces) do
			if piece.isBis and not piece.isWorn then
				slot.shown[#slot.shown + 1] = piece
				hasGain = hasGain or piece.hasGain
			end
			wornPiece = wornPiece or piece.isWorn and piece
		end
		for _, piece in ipairs(slot.pieces) do
			if not hasGain and piece.hasGain and not piece.isBis then
				slot.shown[#slot.shown + 1] = piece
				hasGain = true
			end
		end
		if #slot.shown == 0 then slot.shown[1] = wornPiece end
		slots[slotIndex], slotByName[slot.name] = slot, slot
	end
	return slots, slotByName
end
