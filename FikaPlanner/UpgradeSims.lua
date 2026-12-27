-- Gear upgrades from wowsims: the text its Import > Addon reads, the CSV its Drops results export, what each upgrade
-- drops from (Data/ItemSources.lua) and whether the sims still fit the worn gear. The view is UpgradesView.lua.

local _, Planner = ...

-- wowsims' gear slots in its order: { name, inventory slot, group }. Slots of one group count as one.
local simSlots = {
	{ "Head", 1 }, { "Neck", 2 }, { "Shoulders", 3 }, { "Back", 15 }, { "Chest", 5 }, { "Wrist", 9 }, { "Hands", 10 }, { "Waist", 6 }, { "Legs", 7 },
	{ "Feet", 8 }, { "Ring", 11 }, { "Ring", 12 }, { "Trinket", 13 }, { "Trinket", 14 }, { "Main Hand", 16 }, { "Off Hand", 17 }, { "Ranged", 18 },
}
-- A smaller gain is within the sims' noise.
local minPercent = 0.3
Planner.upgradeSimLevel = 60

----------------------------------------------------------------------------------------------------
-- The character as text for wowsims
----------------------------------------------------------------------------------------------------
local professionNames = { [164] = "Blacksmithing", [165] = "Leatherworking", [171] = "Alchemy", [182] = "Herbalism", [186] = "Mining",
	[197] = "Tailoring", [202] = "Engineering", [333] = "Enchanting", [393] = "Skinning" }

-- The points per talent as wowsims writes them: a digit per talent in the order of Planner.talentTrees, trees split by
-- "-", zeros at a tree's end left out. nil when the talents could not be read.
function Planner.SimTalentString(talents, classFile)
	local trees = Planner.talentTrees[classFile]
	for _, group in ipairs(talents and talents.groups or {}) do
		if group.group == talents.activeGroup and trees then
			local ranks = {}
			for _, tree in ipairs(group.trees) do
				for _, talent in ipairs(tree.talents) do
					ranks[talent.spellId] = talent.rank
					-- The game can move a talent to another spell; its definition stays.
					if talent.definitionId then ranks["definition:" .. talent.definitionId] = talent.rank end
				end
			end
			local parts = {}
			for index, tree in ipairs(trees) do
				local digits = {}
				for position, talent in ipairs(tree.talents) do digits[position] = ranks["definition:" .. talent.definitionID] or ranks[talent.spellID] or 0 end
				parts[index] = table.concat(digits):gsub("0+$", "")
			end
			-- wowsims leaves out empty trees at the end: "02-1", not "02-1-".
			return (table.concat(parts, "-"):gsub("%-+$", ""))
		end
	end
end

-- wowsims has one Skyborne race per faction; the game's file name for undead is "Scourge".
local function simRace(raceFile, faction)
	if raceFile:lower():find("skyborne") then return faction == "Horde" and "WindshaperSkyborne" or "HighOrderSkyborne" end
	return raceFile == "Scourge" and "Undead" or raceFile
end

-- What a character's record needs besides its gear, saved with the state (Planner.CollectState).
function Planner.SaveSimCharacter(character, talents)
	character.simRace = simRace(select(2, UnitRace("player")), (UnitFactionGroup("player")))
	character.simTalents = Planner.SimTalentString(talents, select(2, UnitClass("player")))
end

local function planCharacter(plan)
	return plan.character or Planner.CharacterRecord()
end

-- The text wowsims' Import > Addon reads (the format of its own exporter addon).
function Planner.SimImportText(plan)
	local character = planCharacter(plan)
	local wornBySlot, items, professions = {}, {}, {}
	for _, worn in ipairs(character.equipment or {}) do wornBySlot[worn.slot] = worn end
	for _, slot in ipairs(simSlots) do
		local worn = wornBySlot[slot[2]]
		if worn then items[#items + 1] = { id = worn.id, enchant = worn.enchantId, random_suffix = worn.suffixId } end
	end
	for _, profession in ipairs(character.professions or {}) do
		local name = professionNames[profession.skillLine]
		if name then professions[#professions + 1] = { name = name, level = profession.rank } end
	end
	return Planner.EncodeJson({ version = "Fika Planner", flavor = "forever", class = plan.classFile:lower(), race = character.simRace, level = plan.level,
		talents = character.simTalents, professions = professions, gear = { items = items } })
end

local simPages = {
	DRUID = { Balance = "druid/balance", Restoration = "druid/restoration", default = "druid/feralcat" }, HUNTER = { default = "hunter/dps" },
	MAGE = { default = "mage/dps" }, PALADIN = { Holy = "paladin/holy", Protection = "paladin/protection", default = "paladin/retribution" },
	PRIEST = { Shadow = "priest/dps", default = "priest/healer" }, ROGUE = { default = "rogue/dps" },
	SHAMAN = { Elemental = "shaman/elemental", Restoration = "shaman/restoration", default = "shaman/enhancement" },
	WARLOCK = { default = "warlock/dps" }, WARRIOR = { Protection = "warrior/protection", default = "warrior/dps" },
}
function Planner.SimPageAddress(plan)
	local pages = simPages[plan.classFile]
	return "https://www.wowsims.com/forever/" .. (pages[plan.specName] or pages.default) .. "/"
end

----------------------------------------------------------------------------------------------------
-- The CSV of the results
----------------------------------------------------------------------------------------------------
-- Reads the fields one by one. A delimiter inside quotes is text.
local function fieldReader(text, delimiter)
	local position, last = 1, #text
	return function()
		if position > last then return nil end
		local start, from, isQuoted = position, position, false
		while true do
			local at = text:find(isQuoted and '"' or ('["' .. delimiter .. "]"), from)
			if not at then
				position = last + 1
				return text:sub(start)
			end
			from = at + 1
			if text:byte(at) == 34 then
				isQuoted = not isQuoted
			else
				position = from
				return text:sub(start, at - 1)
			end
		end
	end
end

-- Whether gear holds more of an item than the other gear: a weapon that only moved to the other hand is not new.
local function hasMoreOf(itemID, gear, otherGear)
	local extra = 0
	for index = 1, #simSlots do
		if gear[index] == itemID then extra = extra + 1 end
		if otherGear[index] == itemID then extra = extra - 1 end
	end
	return extra > 0
end

-- A Drops result lists the biggest gain first and the worn gear, the only row without a rank, where the losses start: after
-- that row no upgrade comes.
function Planner.HasAllUpgrades(text)
	return text:find("[,\t][,\t]yes[,\t]") ~= nil
end

-- The item a row adds to the worn gear, and its slot.
local function addedItem(gear, wornGear)
	for slotIndex, itemID in ipairs(gear) do
		if itemID ~= 0 and itemID ~= wornGear[slotIndex] and hasMoreOf(itemID, gear, wornGear) then return itemID, slotIndex end
	end
end

local function byGain(left, right)
	if left.gain ~= right.gain then return left.gain > right.gain end
	return left.itemID < right.itemID
end

-- The rows of a wowsims result CSV: { metric, worn = the worn gear's row, rows = the others in the file's order }, or nil
-- when the text is something else. A row: { rank ("" for none), gain, percent, value, talents, gear (item id per slot, 0 for
-- none), names, enchants ("" for none), links }. The line breaks do not count: a paste can lose them, so rows are read by
-- their number of columns, and a row's last field runs into the next row's first one. Neither is used.
local function readResults(text)
	text = text:gsub("[\r\n]+", "")
	local nextField = fieldReader(text, text:sub(1, 200):find("\t", 1, true) and "\t" or ",")
	local columnByName, columnCount = {}, 0
	local metric
	repeat
		local name = nextField()
		columnCount = columnCount + 1
		if not name or columnCount > 40 then return nil end
		columnByName[name] = columnCount
		if name:find("_margin_95", 1, true) then metric = name:gsub("_margin_95", "") end
	until name == "bundle"
	local rankColumn, wornColumn, talentsColumn = columnByName.rank, columnByName.current_gear, columnByName.talents_string
	local gainColumn, percentColumn, valueColumn = columnByName.diff, columnByName.diff_pct, columnByName[metric or ""]
	if not (rankColumn and wornColumn and talentsColumn and gainColumn and percentColumn and valueColumn) then return nil end
	local firstSlotColumn = columnCount + 1
	for _ = 1, #simSlots do
		local name, link, itemID = nextField(), nextField(), nextField()
		if not nextField() or link ~= name .. " wowhead" or itemID ~= name .. " item id" then return nil end
	end
	columnCount = columnCount + 4 * #simSlots

	-- Less damage taken is the better one.
	local sign = (metric == "dtps" or metric == "tmi") and -1 or 1
	local results = { metric = metric, rows = {} }
	local isFirstRankSeen = false
	while true do
		local fields = {}
		for column = 2, columnCount do fields[column] = nextField() end
		if not fields[columnCount - 1] then break end
		-- A second fight in the file starts at rank 1 again: only the first one counts.
		if fields[rankColumn] == "1" then
			if isFirstRankSeen then break end
			isFirstRankSeen = true
		end
		local row = { rank = fields[rankColumn], gain = sign * (tonumber(fields[gainColumn]) or 0), percent = sign * (tonumber(fields[percentColumn]) or 0),
			value = tonumber(fields[valueColumn]) or 0, talents = fields[talentsColumn], gear = {}, names = {}, enchants = {}, links = {} }
		for slotIndex = 1, #simSlots do
			local column = firstSlotColumn + 4 * (slotIndex - 1)
			row.names[slotIndex], row.links[slotIndex] = fields[column], fields[column + 1]
			row.gear[slotIndex], row.enchants[slotIndex] = tonumber(fields[column + 2]) or 0, fields[column + 3]
		end
		row.enchants[#simSlots] = "" -- the field that runs into the next row
		if fields[wornColumn] == "yes" and not results.worn then results.worn = row else results.rows[#results.rows + 1] = row end
	end
	return results.worn and results or nil
end

-- "Deathbringer (Enchant Weapon - Crusader)": the enchant the sim put on it is no part of the name.
local function pieceName(row, slotIndex)
	local name = row.names[slotIndex]:gsub('"', "")
	if row.enchants[slotIndex] ~= "" then name = name:gsub(" %(.*%)$", "") end
	return name
end

-- The best losses of each slot, for the best full set (BestSet.lua): a piece that only loses because it breaks a set bonus.
local lossesPerSlot = 4
local function bestLosses(losses)
	table.sort(losses, byGain)
	local kept, countBySlot = {}, {}
	for _, loss in ipairs(losses) do
		local count = (countBySlot[loss.slotIndex] or 0) + 1
		countBySlot[loss.slotIndex] = count
		if count <= lossesPerSlot then kept[#kept + 1] = loss end
	end
	return kept
end

-- The results of a Drops run: { metric, value, gear (item id per slot, 0 for none), enchants (per slot, "" for none), talents,
-- upgrades = { { itemID, slotIndex, gain, percent, name, isSuffix (one of the item's random suffixes) }, ... } best first,
-- losses = the best ones per slot, others = ",id,..." (simmed, no upgrade) }, or nil when the text is something else.
function Planner.ParseSimResults(text)
	local results = readResults(text)
	-- Only a Drops result gives the worn gear no rank; the site's other modes rank it with the rest.
	if not results or results.worn.rank ~= "" or #results.rows == 0 then return nil end
	local worn = results.worn
	local result = { metric = results.metric, value = worn.value, gear = worn.gear, enchants = worn.enchants, talents = worn.talents, upgrades = {} }

	-- An item simmed in both rings or hands counts once, in its best slot.
	local bestByItem, items = {}, {}
	for _, row in ipairs(results.rows) do
		local itemID, slotIndex = addedItem(row.gear, result.gear)
		local best = itemID and bestByItem[itemID]
		if itemID and (not best or row.gain > best.gain) then
			if not best then items[#items + 1] = itemID end
			bestByItem[itemID] = { itemID = itemID, slotIndex = slotIndex, gain = row.gain, percent = row.percent, name = pieceName(row, slotIndex),
				isSuffix = row.links[slotIndex]:find("bonus=", 1, true) ~= nil or nil }
		end
	end
	local others, losses = {}, {}
	for _, itemID in ipairs(items) do
		local best = bestByItem[itemID]
		if best.percent >= minPercent then
			result.upgrades[#result.upgrades + 1] = best
		else
			others[#others + 1], losses[#losses + 1] = itemID, best
		end
	end
	table.sort(result.upgrades, byGain)
	result.others, result.losses = "," .. table.concat(others, ",") .. ",", bestLosses(losses)
	return result
end

----------------------------------------------------------------------------------------------------
-- The saved results against the worn gear
----------------------------------------------------------------------------------------------------
-- Item id per slot, 0 for none.
local function wornGear(plan)
	local gear, wornBySlot = {}, {}
	for _, worn in ipairs(plan.character and plan.character.equipment or {}) do wornBySlot[worn.slot] = worn.id end
	for slotIndex, slot in ipairs(simSlots) do
		gear[slotIndex] = plan.character and wornBySlot[slot[2]] or not plan.character and GetInventoryItemID("player", slot[2]) or 0
	end
	return gear
end

-- A worn item the sims did not have makes them out of date when it is one of their upgrades, or when they do not rate it
-- and it is of a higher item level than the piece it took the place of. So a fishing pole or a riding trinket changes
-- nothing. The losses at the end of a long paste are not read (Planner.HasAllUpgrades), so "not rated" can be a loss.
local function isNewGear(sims, itemID, slotIndex)
	for _, upgrade in ipairs(sims.upgrades) do
		if upgrade.itemID == itemID then return true end
	end
	if sims.others:find("," .. itemID .. ",", 1, true) then return false end
	local itemLevel = select(4, C_Item.GetItemInfo(itemID))
	if not itemLevel then Planner.RequestItemData(itemID) end
	return itemLevel ~= nil and itemLevel > sims.itemLevels[slotIndex]
end

-- What changed since the sims: { items = { item id, ... }, slots = { [slot name] = true }, isTalents }, nil when nothing did.
function Planner.SimChanges(sims, plan)
	local changes
	local gear = wornGear(plan)
	for slotIndex, itemID in ipairs(gear) do
		local oldItemID = sims.gear[slotIndex]
		if itemID ~= 0 and itemID ~= oldItemID and hasMoreOf(itemID, gear, sims.gear) and isNewGear(sims, itemID, slotIndex) then
			changes = changes or { items = {}, slots = {} }
			changes.items[#changes.items + 1] = itemID
			changes.slots[simSlots[slotIndex][1]] = true
		end
	end
	-- The gain of an off hand was simmed beside the old main hand and against the old off hand.
	if changes and changes.slots["Main Hand"] and gear[16] ~= sims.gear[16] then changes.slots["Off Hand"] = true end
	local talents = planCharacter(plan).simTalents
	if talents and sims.talents ~= "" and talents ~= sims.talents then
		changes = changes or { items = {}, slots = {} }
		changes.isTalents = true
	end
	return changes
end

-- The gear as text, with or without its enchants. Two rings or trinkets that changed places are the same gear.
local function gearText(gear, enchants)
	local pieces = {}
	for slotIndex, itemID in ipairs(gear) do
		pieces[slotIndex] = simSlots[slotIndex][1] .. itemID .. ":" .. (enchants and enchants[slotIndex] or "")
	end
	table.sort(pieces)
	return table.concat(pieces, ",")
end

-- Two runs count as one when the character is the same in both: nil then, else what differs. A DPS more than 2% apart
-- means other settings on the site. Results saved before the enchants were kept have none to compare.
local function simDifference(sims, result)
	if gearText(sims.gear) ~= gearText(result.gear) then return "gear" end
	if sims.enchants and gearText(sims.gear, sims.enchants) ~= gearText(result.gear, result.enchants) then return "enchants" end
	if sims.talents ~= result.talents then return "talents" end
	if sims.metric ~= result.metric or math.abs(sims.value - result.value) > 0.02 * sims.value then return "sim settings" end
end

-- Adds the earlier results of the same character to the new ones. An item in both keeps its new result; an earlier upgrade
-- that is now a loss stays when a long paste did not get to it (Planner.HasAllUpgrades).
local function addEarlier(result, sims)
	local isNew, others = {}, { result.others:sub(2, -2) }
	for _, upgrade in ipairs(result.upgrades) do isNew[upgrade.itemID] = true end
	for itemID in result.others:gmatch("%d+") do isNew[tonumber(itemID)] = true end
	for _, upgrade in ipairs(sims.upgrades) do
		if not isNew[upgrade.itemID] then result.upgrades[#result.upgrades + 1] = upgrade end
	end
	if others[1] == "" then others[1] = nil end
	for itemID in sims.others:gmatch("%d+") do
		if not isNew[tonumber(itemID)] then others[#others + 1] = itemID end
	end
	result.others = "," .. table.concat(others, ",") .. ","
	table.sort(result.upgrades, byGain)
	local losses = {}
	for _, loss in ipairs(result.losses) do losses[#losses + 1] = loss end
	for _, loss in ipairs(sims.losses or {}) do
		if not isNew[loss.itemID] then losses[#losses + 1] = loss end
	end
	result.losses = bestLosses(losses)
	result.toldItems = sims.toldItems
end

-- Saves pasted results for the planned character: added to the saved ones when they are of the same character, else in
-- their place. Returns what is wrong with them or nil, then what was done, for the status line.
function Planner.SaveSimResults(plan, text)
	local result = Planner.ParseSimResults(text)
	if not result then return "This is not a Drops result. Open the file in Notepad, copy all and paste it here." end
	local sameCount, wornCount = 0, 0
	for slotIndex, itemID in ipairs(wornGear(plan)) do
		if itemID ~= 0 then wornCount = wornCount + 1 end
		if itemID ~= 0 and itemID == result.gear[slotIndex] then sameCount = sameCount + 1 end
	end
	if sameCount * 2 < wornCount then return "This result is for other gear than you wear. Start again at step 1." end
	-- The item levels as they are now: the game forgets the data of a piece that is no longer worn.
	result.itemLevels = {}
	for slotIndex, itemID in ipairs(result.gear) do result.itemLevels[slotIndex] = itemID ~= 0 and select(4, C_Item.GetItemInfo(itemID)) or 0 end
	result.savedAt = time()
	local character = planCharacter(plan)
	local sims, done = character.upgradeSims, nil
	local difference = sims and simDifference(sims, result)
	if difference then
		done = "Replaced: other " .. difference .. " than last time"
	elseif sims then
		local wasSaved, newCount = {}, 0
		for _, upgrade in ipairs(sims.upgrades) do wasSaved[upgrade.itemID] = true end
		for _, upgrade in ipairs(result.upgrades) do if not wasSaved[upgrade.itemID] then newCount = newCount + 1 end end
		addEarlier(result, sims)
		done = string.format("Added: %d new, %d in all", newCount, #result.upgrades)
	end
	character.upgradeSims = result
	return nil, done
end

function Planner.ClearSimResults(plan)
	local character = planCharacter(plan)
	character.upgradeSims, character.bestSets = nil, nil
end

----------------------------------------------------------------------------------------------------
-- Where the upgrades come from
----------------------------------------------------------------------------------------------------
-- The ways to get each of these items: item id to { { kind, place, who, chance }, ... }. Read from the data's strings once
-- per results.
local function sourcesOf(upgrades)
	local sources = {}
	for _, upgrade in ipairs(upgrades) do sources[upgrade.itemID] = {} end
	for _, place in ipairs(Planner.itemSources) do
		for who, items in place[3]:gmatch("([^|;]*)|([^;]*)") do
			for itemID, chance, token in items:gmatch("(%d+):?([%d%.]*)(t?)") do
				local found = sources[tonumber(itemID)]
				if found then found[#found + 1] = { kind = place[1], place = place[2], who = who, chance = tonumber(chance),
					isToken = token == "t" } end
			end
		end
	end
	return sources
end

local indexByInventorySlot = {}
for slotIndex, slot in ipairs(simSlots) do indexByInventorySlot[slot[2]] = slotIndex end
-- For the best full set (BestSet.lua).
Planner.simParts = { indexByInventorySlot = indexByInventorySlot, slots = simSlots, minPercent = minPercent, byGain = byGain, readResults = readResults, pieceName = pieceName, wornGear = wornGear, planCharacter = planCharacter,
	sourcesOf = sourcesOf }

local placeKinds = { raid = 1, dungeon = 2, world = 2, reputation = 3, other = 4 }
local standings = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
local sourcesCache = {}

-- The upgrades and the places that have them, for the view: { sims, changes, upgrades = { { itemID, slot, gain, percent, name,
-- isOwned, isOld (simmed against a piece you no longer wear), sources }, ... }, groups = { [1 raids, 2 dungeons and world,
-- 3 reputation, 4 other] = { place, ... } } }. A place: { name, kind, entries = { { upgrade, who, chance }, ... }, chance
-- (percent that one of the upgrades still to get drops in a run), gainPerRun, reserve (the entry to soft reserve), standing }.
-- slots: { { name, worn = { { itemID, link }, ... }, entries, best (the biggest one you do not have) }, ... }, every slot in the game's order.
-- nil without results.
function Planner.UpgradeSims(plan, ownership)
	local sims = planCharacter(plan).upgradeSims
	if not sims then return nil end
	if sourcesCache.sims ~= sims then sourcesCache = { sims = sims, sources = sourcesOf(sims.upgrades) } end
	local changes = Planner.SimChanges(sims, plan)
	local upgrades, placeByName, groups = {}, {}, { {}, {}, {}, {} }
	for _, saved in ipairs(sims.upgrades) do
		local slot = simSlots[saved.slotIndex][1]
		local upgrade = { itemID = saved.itemID, slot = slot, gain = saved.gain, percent = saved.percent, name = saved.name,
			isSuffix = saved.isSuffix,
			-- The item in the bags can have another suffix.
			isOwned = not saved.isSuffix and Planner.IsGearOwned({ itemID = saved.itemID }, ownership), isOld = changes ~= nil and changes.slots[slot] == true,
			sources = sourcesCache.sources[saved.itemID] }
		upgrades[#upgrades + 1] = upgrade
		local sources = #upgrade.sources > 0 and upgrade.sources or { { kind = "other", place = "Other", who = "" } }
		for _, source in ipairs(sources) do
			local place = placeByName[source.place]
			if not place then
				place = { name = source.place, kind = source.kind, entries = {}, gainPerRun = 0 }
				placeByName[source.place] = place
				table.insert(groups[placeKinds[source.kind]], place)
			end
			-- The chance is the item's with any suffix, not of this one.
			local chance = not saved.isSuffix and source.chance or nil
			-- Two bosses of one place can drop it: one entry, with the better chance.
			local entry = place.entries[#place.entries]
			if entry and entry.upgrade == upgrade then
				if (chance or 0) > (entry.chance or 0) then entry.who, entry.chance = source.who, chance end
			else
				place.entries[#place.entries + 1] = { upgrade = upgrade, who = source.who, chance = chance, isToken = source.isToken }
			end
		end
	end
	for _, group in ipairs(groups) do
		for _, place in ipairs(group) do
			local missChance, bestValue, lowestStanding = 1, 0, nil
			-- The set pieces of one slot come from one token: the best one (the first) counts.
			local countedTokens = {}
			for _, entry in ipairs(place.entries) do
				local upgrade = entry.upgrade
				local isToGet = not upgrade.isOwned and not upgrade.isOld
				if place.kind == "reputation" then
					local standing = tonumber(entry.who)
					if isToGet then lowestStanding = math.min(lowestStanding or standing, standing) end
					entry.who = standings[standing] or ""
				end
				local tokenKey = entry.isToken and entry.who .. upgrade.slot
				if entry.chance and isToGet and not countedTokens[tokenKey or ""] then
					if tokenKey then countedTokens[tokenKey] = true end
					local value = entry.chance / 100 * upgrade.gain
					missChance, place.gainPerRun = missChance * (1 - entry.chance / 100), place.gainPerRun + value
					if place.kind == "raid" and value > bestValue then place.reserve, bestValue = entry, value end
				end
			end
			place.chance = missChance < 1 and 100 * (1 - missChance) or nil
			place.standing = lowestStanding and standings[lowestStanding]
		end
		table.sort(group, function(left, right)
			if left.gainPerRun ~= right.gainPerRun then return left.gainPerRun > right.gainPerRun end
			local leftGain, rightGain = left.entries[1].upgrade.gain, right.entries[1].upgrade.gain
			if leftGain ~= rightGain then return leftGain > rightGain end
			return left.name < right.name
		end)
	end
	local slots, slotByName = {}, {}
	-- The piece the gains are against: the simmed one, or the new one in a changed slot. Its link has its enchant and suffix.
	local linkByItem, wornBySlot = {}, {}
	for _, worn in ipairs(planCharacter(plan).equipment or {}) do linkByItem[worn.id], wornBySlot[worn.slot] = worn.link, worn end
	local wornNow = wornGear(plan)
	for slotIndex, simmedID in ipairs(sims.gear) do
		local name = simSlots[slotIndex][1]
		local itemID = changes and changes.slots[name] and wornNow[slotIndex] or simmedID
		local slot = slotByName[name]
		if not slot then
			slot = { name = name, worn = {}, entries = {} }
			slots[#slots + 1], slotByName[name] = slot, slot
		end
		if itemID ~= 0 then 
			local worn = wornBySlot[simSlots[slotIndex][2]]
			slot.worn[#slot.worn + 1] = { itemID = itemID, link = worn and worn.id == itemID and worn.link or linkByItem[itemID] }
		end
	end
	for _, upgrade in ipairs(upgrades) do
		-- The place with the best chance stands for the upgrade.
		local best
		for _, source in ipairs(upgrade.sources) do
			if not best or (source.chance or 0) > (best.chance or 0) then best = source end
		end
		local slot = slotByName[upgrade.slot]
		local entry = { upgrade = upgrade, who = best and (best.kind == "reputation" and standings[tonumber(best.who)] or best.who) or "", place = best and best.place or "Other",
			kind = best and best.kind, chance = best and not upgrade.isSuffix and best.chance or nil }
		upgrade.entry = entry
		slot.entries[#slot.entries + 1] = entry
		if not slot.best and not upgrade.isOwned then slot.best = entry end
	end
	return { sims = sims, changes = changes, upgrades = upgrades, groups = groups, placeByName = placeByName, slots = slots, slotByName = slotByName }
end
