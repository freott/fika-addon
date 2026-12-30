-- Biome sims for Gear > Sims > Biomes: per raid, each monster type of its bosses and each kind of zone where an item gains.
-- Combines the saved Drops result (SimUpgrades.lua) with the biome bonuses (Data/BiomeBonuses.lua) and biome item list
-- (Fika.biomeItems, Fika.biomeRaids). No frames here, so the offline test runs all of it. The view is BiomesView.lua.

local _, Planner = ...
local sim = Planner.simParts

-- Biome item slot names (Fika.biomeItems) to sim slot names (Planner.simParts.slots).
local biomeSlotNames = {
	head = "Head", neck = "Neck", shoulder = "Shoulders", back = "Back", chest = "Chest", wrist = "Wrist",
	hands = "Hands", waist = "Waist", legs = "Legs", feet = "Feet", finger = "Ring", trinket = "Trinket",
	mainHand = "Main Hand", oneHand = "Main Hand", offHand = "Off Hand", ranged = "Ranged",
}
-- Dual slots take two pieces in the total; every other slot takes one.
local slotCapacity = { Ring = 2, Trinket = 2 }

-- Per-character blacklist: character.biomeBlacklist[itemID] = true.
local blacklistVersion = 0
function Planner.SetBiomeBlacklisted(plan, itemID, isBlacklisted)
	local character = sim.planCharacter(plan)
	local blacklist = character.biomeBlacklist
	if isBlacklisted then
		if blacklist and blacklist[itemID] then return end
		character.biomeBlacklist = blacklist or {}
		character.biomeBlacklist[itemID] = true
	else
		if not (blacklist and blacklist[itemID]) then return end
		blacklist[itemID] = nil
		if not next(blacklist) then character.biomeBlacklist = nil end
	end
	blacklistVersion = blacklistVersion + 1
	Planner.NoteBiomeSimsChanged()
end

-- Fika HUD's raid window shows the numbers too; the HUD can be off.
function Planner.NoteBiomeSimsChanged()
	if Fika.OnBiomeSimsChanged then Fika.OnBiomeSimsChanged() end
end

-- Item sources read once per saved Drops result.
local sourcesCache = {}
local function sourcesFor(sims)
	if sourcesCache.sims == sims then return sourcesCache.sources end
	local items = {}
	for _, upgrade in ipairs(sims.upgrades) do items[#items + 1] = upgrade end
	for _, item in ipairs(Fika.biomeItems) do
		if item.slot then items[#items + 1] = item end
	end
	sourcesCache = { sims = sims, sources = sim.sourcesOf(items) }
	return sourcesCache.sources
end

-- An item with both physical and spell bonuses appears twice in Fika.biomeItems;
-- Fika.BiomeItemsForCharacter lists only the first, so knownBonus sums all entries by id.
local biomeItemsByID = {}
for _, item in ipairs(Fika.biomeItems) do
	local list = biomeItemsByID[item.itemID]
	if not list then
		list = {}
		biomeItemsByID[item.itemID] = list
	end
	list[#list + 1] = item
end

-- Known DPS from the item's bonus against match; nil when no bonus applies or its DPS is unknown.
local function knownBonus(item, match, bonuses)
	local total
	for _, entry in ipairs(biomeItemsByID[item.itemID]) do
		local amount = entry.against[match]
		local part
		if type(amount) == "number" then
			local perPoint
			if entry.kind == "spell" then perPoint = bonuses.dpsPerSpellPower else perPoint = bonuses.dpsPerAttackPower end
			part = perPoint and amount * perPoint or nil
		elseif amount then
			local byItem = entry.slot and bonuses.procs or not entry.slot and bonuses.potions
			part = byItem and byItem[entry.itemID] or nil
		end
		if part then total = (total or 0) + part end
	end
	return total
end
sim.knownBonus = knownBonus

local function itemBonus(item, match, bonuses)
	return knownBonus(item, match, bonuses) or 0
end

local function byGain(left, right)
	if left.gain ~= right.gain then return left.gain > right.gain end
	if left.isOwned ~= right.isOwned then return left.isOwned end
	return left.itemID < right.itemID
end

-- Picks the best pieces per slot for a group: best owned pieces go in owned, better missing pieces go in missing and add
-- their difference to totalGain, and every other candidate becomes an alternative under the last listed row of its slot.
local function buildGroup(raid, typeName, isZone, bosses, candidates)
	local bySlot = {}
	for _, candidate in ipairs(candidates) do
		local slot = candidate.slot
		bySlot[slot] = bySlot[slot] or {}
		table.insert(bySlot[slot], candidate)
	end
	local owned, missing, ownedGain, totalGain = {}, {}, 0, 0
	for slot, list in pairs(bySlot) do
		table.sort(list, byGain)
		local capacity = slotCapacity[slot] or 1
		local isPicked, lastOwned, lastMissing = {}, nil, nil
		local pickedOwned = 0
		for _, row in ipairs(list) do
			if row.isOwned and pickedOwned < capacity then
				pickedOwned = pickedOwned + 1
				isPicked[row] = true
				ownedGain = ownedGain + row.gain
				owned[#owned + 1] = row
				lastOwned = row
			end
		end
		for index = 1, math.min(capacity, #list) do
			local row = list[index]
			totalGain = totalGain + row.gain
			if not row.isOwned then
				isPicked[row] = true
				missing[#missing + 1] = row
				lastMissing = row
			end
		end
		local host = lastMissing or lastOwned
		for _, row in ipairs(list) do
			if not isPicked[row] then host.alternatives[#host.alternatives + 1] = row end
		end
	end
	table.sort(owned, byGain)
	table.sort(missing, byGain)
	return {
		key = raid.name .. "|" .. typeName, raid = raid, type = typeName, isZone = isZone, bosses = bosses,
		owned = owned, missing = missing, ownedCount = #owned, totalCount = #owned + #missing,
		ownedGain = ownedGain, missingGain = math.max(0, totalGain - ownedGain), totalGain = totalGain,
	}
end

local function makeRow(entry, gain, bonus)
	return {
		itemID = entry.itemID, name = entry.name, slot = entry.slot, gain = gain, plainGain = entry.plainGain, bonus = bonus,
		isOwned = entry.isOwned, place = entry.place, source = entry.source, alternatives = {},
	}
end

-- Cached per computed result. Cleared when any of these change: the saved Drops result (character.upgradeSims),
-- ownership (bags, bank, worn gear, mail, plan version), planned character, class, spec, faction, build bonuses
-- (character talents) or the character's biome blacklist (Planner.SetBiomeBlacklisted).
local resultCache = {}

-- Per raid of Fika.biomeRaids its monster-type and zone groups, plus the character's blacklisted items.
-- Returns nil without saved Drops results or biome bonuses for the character's build.
function Planner.BiomeSims(plan, ownership)
	local character = sim.planCharacter(plan)
	local sims = character and character.upgradeSims
	local build = Planner.CharacterBisBuild(plan)
	local bonuses = build and (Planner.biomeBonuses[plan.classFile] or {})[build.name]
	if not (sims and bonuses) then return nil end

	local blacklist = character.biomeBlacklist
	local faction = character.faction or UnitFactionGroup("player")
	local specName = plan.character and plan.specName or (plan.classFile ~= select(2, UnitClass("player")) and plan.specName or nil)
	if resultCache.sims == sims and resultCache.biomeGains == sims.biomeGains and resultCache.ownership == ownership and resultCache.character == character
		and resultCache.classFile == plan.classFile and resultCache.specName == specName and resultCache.faction == faction
		and resultCache.bonuses == bonuses and resultCache.blacklistVersion == blacklistVersion and resultCache.blacklist == blacklist then
		return resultCache.result
	end

	local sources = sourcesFor(sims)
	local minGain = sims.value * sim.minPercent / 100
	local upgradeByItem, simmedSlotByItem = {}, {}
	for _, upgrade in ipairs(sims.upgrades) do upgradeByItem[upgrade.itemID] = upgrade end
	for slotIndex, itemID in ipairs(sims.gear) do
		if itemID ~= 0 then simmedSlotByItem[itemID] = slotIndex end
	end

	local function sourceOf(itemID, biomeItem, isSuffix)
		if biomeItem and not biomeItem.slot then
			return biomeItem.where and biomeItem.where ~= "" and { who = "", place = biomeItem.where, kind = "other" } or nil
		end
		local itemSources = sources[itemID]
		if not (itemSources and itemSources[1]) then return nil end
		local best = sim.bestSource(itemSources)
		if isSuffix then best.chance = nil end
		return best
	end

	local biomeItems = Fika.BiomeItemsForCharacter(plan.classFile, faction, specName)
	local biomeEntries, biomeByItem, plainGainByItem = {}, {}, {}
	for _, item in ipairs(biomeItems) do
		biomeByItem[item.itemID] = item
		if not (blacklist and blacklist[item.itemID]) then
			local plainGain, slot, isSuffix
			if not item.slot then
				plainGain, slot = 0, "Potion"
			else
				local upgrade = upgradeByItem[item.itemID]
				if upgrade then
					plainGain, slot, isSuffix = upgrade.gain, sim.slots[upgrade.slotIndex][1], upgrade.isSuffix
				elseif sims.biomeGains and sims.biomeGains[item.itemID] then
					local simmed = sims.biomeGains[item.itemID]
					plainGain, slot = simmed.gain, sim.slots[simmed.slotIndex][1]
				elseif simmedSlotByItem[item.itemID] then
					plainGain, slot = 0, sim.slots[simmedSlotByItem[item.itemID]][1]
				end
			end
			plainGainByItem[item.itemID] = plainGain
			local source = plainGain ~= nil and slot and sourceOf(item.itemID, item, isSuffix) or nil
			if source then
				local place = not isSuffix and Planner.GearPlace({ itemID = item.itemID }, ownership) or nil
				biomeEntries[#biomeEntries + 1] = {
					item = item, itemID = item.itemID, name = item.name, slot = slot, plainGain = plainGain,
					source = source, place = place, isOwned = place ~= nil,
				}
			end
		end
	end

	-- An item of the other faction can be in the paste, and is no upgrade to get.
	local isOtherFaction = {}
	for _, item in ipairs(Fika.biomeItems) do isOtherFaction[item.itemID] = item.faction ~= nil and item.faction ~= faction end
	local plainEntries = {}
	for _, upgrade in ipairs(sims.upgrades) do
		if not biomeByItem[upgrade.itemID] and not isOtherFaction[upgrade.itemID] and not (blacklist and blacklist[upgrade.itemID]) and upgrade.gain >= minGain then
			local source = sourceOf(upgrade.itemID, nil, upgrade.isSuffix)
			if source then
				local place = not upgrade.isSuffix and Planner.GearPlace({ itemID = upgrade.itemID }, ownership) or nil
				plainEntries[#plainEntries + 1] = {
					itemID = upgrade.itemID, name = upgrade.name, slot = sim.slots[upgrade.slotIndex][1], plainGain = upgrade.gain,
					source = source, place = place, isOwned = place ~= nil,
				}
			end
		end
	end

	local function buildForGroup(typeName, group)
		local gainByItem, missing = {}, {}
		for _, item in ipairs(biomeItems) do
			if item.against[typeName] then
				if blacklist and blacklist[item.itemID] then
					gainByItem[item.itemID] = false
				else
					local bonus = knownBonus(item, typeName, bonuses)
					local plainGain = plainGainByItem[item.itemID]
					if bonus ~= nil and plainGain ~= nil then
						local gain = plainGain + bonus
						gainByItem[item.itemID] = gain >= minGain and gain or false
					end
				end
			end
		end
		for _, row in ipairs(group and group.missing or {}) do
			local item = biomeByItem[row.itemID]
			if item and item.against[typeName] then missing[#missing + 1] = { itemID = row.itemID, gain = row.gain } end
		end
		return { gainByItem = gainByItem, missing = missing }
	end

	local raids, groupByKey, forRaid = {}, {}, {}
	for _, raid in ipairs(Fika.biomeRaids) do
		local bossesByType, typeOrder = {}, {}
		for _, boss in ipairs(raid.bosses) do
			for _, monsterType in ipairs(boss.types) do
				if not bossesByType[monsterType] then
					bossesByType[monsterType] = {}
					typeOrder[#typeOrder + 1] = monsterType
				end
				table.insert(bossesByType[monsterType], boss)
			end
		end
		local groups, raidSims = {}, {}
		for _, monsterType in ipairs(typeOrder) do
			local candidates = {}
			for _, entry in ipairs(biomeEntries) do
				local bonus = itemBonus(entry.item, monsterType, bonuses)
				for _, place in ipairs(raid.places) do bonus = bonus + itemBonus(entry.item, place, bonuses) end
				local gain = entry.plainGain + bonus
				if gain >= minGain then candidates[#candidates + 1] = makeRow(entry, gain, bonus) end
			end
			for _, entry in ipairs(plainEntries) do
				candidates[#candidates + 1] = makeRow(entry, entry.plainGain, 0)
			end
			local group = buildGroup(raid, monsterType, false, bossesByType[monsterType], candidates)
			groups[#groups + 1], groupByKey[group.key] = group, group
			raidSims[monsterType] = buildForGroup(monsterType, group)
		end
		for _, place in ipairs(raid.places) do
			local candidates = {}
			for _, entry in ipairs(biomeEntries) do
				local bonus = itemBonus(entry.item, place, bonuses)
				local gain = entry.plainGain + bonus
				if bonus > 0 and gain >= minGain then candidates[#candidates + 1] = makeRow(entry, gain, bonus) end
			end
			local group
			if #candidates > 0 then
				group = buildGroup(raid, place, true, {}, candidates)
				groups[#groups + 1], groupByKey[group.key] = group, group
			end
			local zoneSims = buildForGroup(place, group)
			if group or next(zoneSims.gainByItem) ~= nil then raidSims[place] = zoneSims end
		end
		table.sort(groups, function(left, right)
			if left.isZone ~= right.isZone then return not left.isZone end
			if left.totalGain ~= right.totalGain then return left.totalGain > right.totalGain end
			return left.type < right.type
		end)
		raids[#raids + 1] = { name = raid.name, mapID = raid.mapID, places = raid.places, groups = groups }
		forRaid[raid.name] = raidSims
	end

	local blacklisted = {}
	for itemID in pairs(blacklist or {}) do
		local biomeItem = biomeByItem[itemID]
		local upgrade = upgradeByItem[itemID]
		local name = biomeItem and biomeItem.name or upgrade and upgrade.name or ""
		local slot = biomeItem and (biomeItem.slot and biomeSlotNames[biomeItem.slot] or "Potion")
			or upgrade and sim.slots[upgrade.slotIndex][1] or ""
		blacklisted[#blacklisted + 1] = { itemID = itemID, name = name, slot = slot }
	end
	table.sort(blacklisted, function(left, right)
		if left.name ~= right.name then return left.name < right.name end
		return left.itemID < right.itemID
	end)

	local result = { sims = sims, metric = sims.metric:upper(), buildName = build.name, raids = raids, groupByKey = groupByKey, blacklisted = blacklisted, forRaid = forRaid }
	resultCache = {
		sims = sims, biomeGains = sims.biomeGains, ownership = ownership, character = character, classFile = plan.classFile, specName = specName,
		faction = faction, bonuses = bonuses, blacklistVersion = blacklistVersion, blacklist = blacklist, result = result,
	}
	return result
end

-- For Fika HUD's raid window, for the logged-in character: per monster type and kind of zone { gainByItem, missing }. nil without sims for
-- its build, or with other talents since.
function Fika.BiomeSimsForRaid(raidName)
	local plan = Planner.ResolvePlan(true)
	local model = Planner.BiomeSims(plan, Planner.CollectOwnership(plan))
	local talents = sim.planCharacter(plan).simTalents
	if not model or talents and model.sims.talents ~= "" and talents ~= model.sims.talents then return nil end
	return model.forRaid[raidName]
end

-- The inventory slot an item's gain is for: the one that holds the piece it was simmed against, which can have moved to the other
-- hand, ring or trinket slot since. nil when that piece is not worn any more.
function Fika.SimmedBiomeSlot(itemID)
	local sims = Planner.CharacterRecord().upgradeSims
	local slotIndex = sims.biomeGains and sims.biomeGains[itemID] and sims.biomeGains[itemID].slotIndex
	for _, upgrade in ipairs(sims.upgrades) do
		if upgrade.itemID == itemID then slotIndex = upgrade.slotIndex end
	end
	if not slotIndex then return nil end
	local slotName = sim.slots[slotIndex][1]
	local isWeapon = slotName == "Main Hand" or slotName == "Off Hand"
	for otherIndex, slot in ipairs(sim.slots) do
		local isSameKind = slot[1] == slotName or isWeapon and (slot[1] == "Main Hand" or slot[1] == "Off Hand")
		if isSameKind and GetInventoryItemID("player", slot[2]) == sims.gear[slotIndex] then return sim.slots[otherIndex][2] end
	end
end
