-- The BiS lists (Data/BisLists.lua, new every night), the same whatever you wear: the set wowsims has for each build with what other
-- items sim in it, and the set and ranks of Wowhead's gear guide. The view is BisView.lua; SimGroups.lua tries the pieces of
-- wowsims' set against a worn set bonus.

local _, Planner = ...
local sim = Planner.simParts

-- "Head=*278488:0,278237:-13.3;..." read into { { name, items }, ... } and the same by name. readItem(text after the id) gives an
-- item's own fields; isBis: a piece of the BiS set.
local function readSlots(text, readItem)
	local slots, slotByName = {}, {}
	for slotName, list in text:gmatch("([^=;]+)=([^;]*)") do
		local slot = { name = slotName, items = {} }
		for mark, itemID, rest in list:gmatch("(%*?)(%d+):([^,]*)") do
			local item = readItem(rest)
			item.itemID, item.isBis = tonumber(itemID), mark == "*"
			slot.items[#slot.items + 1] = item
		end
		slots[#slots + 1], slotByName[slotName] = slot, slot
	end
	return slots, slotByName
end

local function readSimmedItem(rest)
	local gain, suffix = rest:match("^([%-%d%.]+):?(.*)$")
	return { gain = tonumber(gain), suffix = suffix ~= "" and suffix or nil }
end

local function readRankedItem(rest)
	local rankText, suffix = rest:match("^([^:]*):?(.*)$")
	return { rankText = rankText, suffix = suffix ~= "" and suffix or nil }
end

-- The builds of a class, their strings read once: { name, simmedAt, dps, talents, slots = { { name, items = { { itemID, gain (DPS the set
-- gains with it), suffix ("of the Tiger"), isBis }, ... } best first }, ... }, slotByName, guide = { updated (a day), readAt, slots with
-- { itemID, rankText ("Great"), suffix, isBis }, slotByName } or nil }.
local buildsByClass, dataByClass, noBuilds = {}, {}, {}
-- The ranking's length. The data has the armor set's pieces from further down too, for the upgrade groups.
local rankedCount = 8
function Planner.BisBuilds(classFile)
	local classData = Planner.bisLists[classFile] or noBuilds
	if dataByClass[classFile] == classData then return buildsByClass[classFile] end
	local guideByName = {}
	for _, data in ipairs(Planner.bisGuides[classFile] or noBuilds) do
		local guide = { updated = data[2], readAt = data[3] }
		guide.slots, guide.slotByName = readSlots(data[4], readRankedItem)
		guideByName[data[1]] = guide
	end
	local builds = {}
	for index, data in ipairs(classData) do
		local build = { name = data[1], simmedAt = data[2], dps = data[3], talents = data[4], guide = guideByName[data[1]] }
		build.slots, build.slotByName = readSlots(data[5], readSimmedItem)
		builds[index] = build
	end
	buildsByClass[classFile], dataByClass[classFile] = builds, classData
	return builds
end

-- Talents as wowsims writes them ("005320012-320002-0252") as three strings, and the tree with the most points.
local function talentTrees(text)
	local trees, mainTree, mostPoints = {}, 1, 0
	for tree in (text .. "-"):gmatch("([^%-]*)%-") do
		trees[#trees + 1] = tree
		local points = 0
		for rank in tree:gmatch("%d") do points = points + tonumber(rank) end
		if points > mostPoints then mainTree, mostPoints = #trees, points end
	end
	return trees, mainTree
end

-- How many talent points differ, and whether most of them are in another tree.
local function talentDistance(left, right)
	local leftTrees, leftMain = talentTrees(left)
	local rightTrees, rightMain = talentTrees(right)
	local distance = 0
	for tree = 1, 3 do
		local leftTree, rightTree = leftTrees[tree] or "", rightTrees[tree] or ""
		for position = 1, math.max(#leftTree, #rightTree) do
			distance = distance + math.abs((tonumber(leftTree:sub(position, position)) or 0) - (tonumber(rightTree:sub(position, position)) or 0))
		end
	end
	return distance, leftMain ~= rightMain
end

-- The build nearest to the character's talents. nil without one of the same main tree: wowsims has no BiS set for a Feral
-- druid, and a Balance one is no help. Also nil for a class plan, which has no talents.
function Planner.CharacterBisBuild(plan)
	local talents = not plan.isClassPlan and sim.planCharacter(plan).simTalents
	local best, bestDistance
	for _, build in ipairs(talents and Planner.BisBuilds(plan.classFile) or {}) do
		local distance, isOtherSpec = talentDistance(talents, build.talents)
		if not isOtherSpec and (not best or distance < bestDistance) then best, bestDistance = build, distance end
	end
	return best
end

-- The build the Best in Slot view shows: the picked one, else the character's, else the plan's spec, else the first. nil for a class
-- without one.
function Planner.ShownBisBuild(plan)
	local builds = Planner.BisBuilds(plan.classFile)
	local pickedName = (Planner.WindowState().bisBuildByClass or {})[plan.classFile]
	local ofSpec
	for _, build in ipairs(builds) do
		if build.name == pickedName then return build end
		if plan.specName and build.name:find(plan.specName, 1, true) then ofSpec = ofSpec or build end
	end
	return Planner.CharacterBisBuild(plan) or ofSpec or builds[1]
end

function Planner.PickBisBuild(classFile, name)
	local windowState = Planner.WindowState()
	windowState.bisBuildByClass = windowState.bisBuildByClass or {}
	windowState.bisBuildByClass[classFile] = name
end

-- The armor set of an item, by name: the raid's and the crafted version of a set share it.
local setNameByItem
function Planner.ArmorSetName(itemID)
	if not setNameByItem then
		setNameByItem = {}
		for _, armorSet in ipairs(Planner.armorSets) do
			for setItemID in armorSet[2]:gmatch("(%d+):") do setNameByItem[tonumber(setItemID)] = armorSet[1] end
		end
	end
	return setNameByItem[itemID]
end

-- The pieces of an armor set, every spec's and the crafted ones: slot index (1 head to 10 feet) to { item id, ... }.
function Planner.ArmorSetPieces(setName)
	local bySlot = {}
	for _, armorSet in ipairs(Planner.armorSets) do
		if armorSet[1] == setName then
			for itemID, slotIndex in armorSet[2]:gmatch("(%d+):(%d+)") do
				slotIndex = tonumber(slotIndex)
				bySlot[slotIndex] = bySlot[slotIndex] or {}
				table.insert(bySlot[slotIndex], tonumber(itemID))
			end
		end
	end
	return bySlot
end

-- The armor sets a build's BiS set has 2 pieces or more of: { [name] = count }.
local function bisSetCounts(build)
	if build.setCounts then return build.setCounts end
	local counts = {}
	for _, slot in ipairs(build.slots) do
		for _, item in ipairs(slot.items) do
			local setName = item.isBis and Planner.ArmorSetName(item.itemID)
			if setName then counts[setName] = (counts[setName] or 0) + 1 end
		end
	end
	for setName, count in pairs(counts) do
		if count < 2 then counts[setName] = nil end
	end
	build.setCounts = counts
	return counts
end
Planner.BisSetCounts = bisSetCounts

-- The list of a build or of its guide for the views: { slots = { { name, items = { { itemID, suffix, gain, rankText, rank, isBis, isOwned,
-- isWorn, source = { who, place, kind, chance } }, ... }, setName, bonusLostFrom (a build's BiS piece counts with its armor set's bonus,
-- and every item from this one on breaks it) }, ... }, slotByName }. nil without one. A class plan is nobody's gear: nothing is owned or worn.
local sourcesCache = {}
function Planner.BisList(plan, ownership, buildOrGuide)
	if not buildOrGuide then return nil end
	if sourcesCache.list ~= buildOrGuide then
		local items = {}
		for _, slot in ipairs(buildOrGuide.slots) do
			for _, item in ipairs(slot.items) do items[#items + 1] = item end
		end
		sourcesCache = { list = buildOrGuide, sources = sim.sourcesOf(items) }
	end
	local isWorn = {}
	if not plan.isClassPlan then
		for _, itemID in ipairs(sim.wornGear(plan)) do isWorn[itemID] = true end
	end
	local list = { slots = {}, slotByName = {} }
	for slotIndex, slot in ipairs(buildOrGuide.slots) do
		-- An item only another profession can wear is no choice; the set stays the source's own.
		local slotItems = {}
		for _, item in ipairs(slot.items) do
			if item.isBis or not ownership.otherProfessionGear[item.itemID] then slotItems[#slotItems + 1] = item end
		end
		local shown, itemCount = { name = slot.name, items = {} }, math.min(rankedCount, #slotItems)
		local setName
		for index, item in ipairs(slotItems) do
			if item.isBis then setName, itemCount = setName or Planner.ArmorSetName(item.itemID), math.max(itemCount, index) end
		end
		-- A guide's ranks per slot leave the set bonuses out.
		if setName and slotItems[1].gain and bisSetCounts(buildOrGuide)[setName] then
			-- After the set's last piece (also a crafted one), so nothing with the bonus stands under the line.
			for index = 1, itemCount do
				if Planner.ArmorSetName(slotItems[index].itemID) == setName then shown.bonusLostFrom = index + 1 end
			end
			-- An item that beats a set piece without the bonus: no line can part the two.
			for index = 1, shown.bonusLostFrom - 1 do
				if Planner.ArmorSetName(slotItems[index].itemID) ~= setName then shown.bonusLostFrom = nil break end
			end
			if shown.bonusLostFrom and shown.bonusLostFrom > itemCount then shown.bonusLostFrom = nil end
			shown.setName = shown.bonusLostFrom and setName or nil
		end
		for index = 1, itemCount do
			local item = slotItems[index]
			local above = shown.items[index - 1]
			local source = sim.bestSource(sourcesCache.sources[item.itemID])
			-- The chance and the copy you have can be of another suffix.
			if item.suffix then source.chance = nil end
			shown.items[index] = { itemID = item.itemID, suffix = item.suffix, gain = item.gain, rankText = item.rankText,
				rank = item.gain and above and above.gain == item.gain and above.rank or index,
				isBis = item.isBis, source = source, isWorn = not item.suffix and isWorn[item.itemID] == true,
				isOwned = not item.suffix and not plan.isClassPlan and Planner.IsGearOwned({ itemID = item.itemID }, ownership) }
		end
		list.slots[slotIndex], list.slotByName[slot.name] = shown, shown
	end
	return list
end
