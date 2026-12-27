-- The BiS lists of wowsims' builds (Data/BisLists.lua, new every night): per slot the best item and the next best ones, the
-- same whatever you wear. The view is BisView.lua; UpgradeGroups.lua tries their pieces against a worn set bonus.

local _, Planner = ...
local sim = Planner.simParts

-- A build of the data, its string read once: { name, date, dps, talents, slots = { { name, items = { { itemID, behind
-- (DPS behind the best), suffix ("of the Tiger"), isBis (a piece of the BiS set) }, ... } }, ... }, slotByName }.
local buildsByClass, dataByClass, noBuilds = {}, {}, {}
local pairedSlots = { Ring = 2, Trinket = 2 }
-- The ranking's length. The data has the armor set's pieces from further down too, for the upgrade groups.
local rankedCount = 8
function Planner.BisBuilds(classFile)
	local classData = Planner.bisLists[classFile] or noBuilds
	if dataByClass[classFile] == classData then return buildsByClass[classFile] end
	local builds = {}
	for index, data in ipairs(classData) do
		local build = { name = data[1], date = data[2], dps = data[3], talents = data[4], slots = {}, slotByName = {} }
		for slotName, list in data[5]:gmatch("([^=;]+)=([^;]*)") do
			local slot = { name = slotName, items = {} }
			for itemID, behind, suffix in list:gmatch("(%d+):([%d%.]+):?([^,]*)") do
				local item = { itemID = tonumber(itemID), behind = tonumber(behind), suffix = suffix ~= "" and suffix or nil }
				item.isBis = #slot.items < (pairedSlots[slotName] or 1)
				slot.items[#slot.items + 1] = item
			end
			build.slots[#build.slots + 1], build.slotByName[slotName] = slot, slot
		end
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

-- The build the BiS view shows: the picked one, else the character's, else the plan's spec, else the first. nil for a class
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

-- A build's list for the views: { build, slots = { { name, items = { { itemID, suffix, behind, rank, isBis, isOwned, isWorn, source = { who,
-- place, kind, chance } }, ... }, setName, bonusLostFrom (the BiS piece counts with its armor set's bonus, and every item from
-- this one on breaks it) }, ... }, slotByName }. nil without a build. A class plan is nobody's gear: nothing is owned or worn.
local sourcesCache = {}
function Planner.BisList(plan, ownership, build)
	if not build then return nil end
	if sourcesCache.build ~= build then
		local items = {}
		for _, slot in ipairs(build.slots) do
			for _, item in ipairs(slot.items) do items[#items + 1] = item end
		end
		sourcesCache = { build = build, sources = sim.sourcesOf(items) }
	end
	local isWorn = {}
	if not plan.isClassPlan then
		for _, itemID in ipairs(sim.wornGear(plan)) do isWorn[itemID] = true end
	end
	local list = { build = build, slots = {}, slotByName = {} }
	for slotIndex, slot in ipairs(build.slots) do
		local shown, itemCount = { name = slot.name, items = {} }, math.min(rankedCount, #slot.items)
		local setName = Planner.ArmorSetName(slot.items[1].itemID)
		if setName and bisSetCounts(build)[setName] then
			-- After the set's last piece (also a crafted one), so nothing with the bonus stands under the line.
			for index = 1, itemCount do
				if Planner.ArmorSetName(slot.items[index].itemID) == setName then shown.bonusLostFrom = index + 1 end
			end
			-- An item that beats a set piece without the bonus: no line can part the two.
			for index = 1, shown.bonusLostFrom - 1 do
				if Planner.ArmorSetName(slot.items[index].itemID) ~= setName then shown.bonusLostFrom = nil break end
			end
			if shown.bonusLostFrom and shown.bonusLostFrom > itemCount then shown.bonusLostFrom = nil end
			shown.setName = shown.bonusLostFrom and setName or nil
		end
		for index = 1, itemCount do
			local item = slot.items[index]
			local above = shown.items[index - 1]
			local source = sim.bestSource(sourcesCache.sources[item.itemID])
			-- The chance and the copy you have can be of another suffix.
			if item.suffix then source.chance = nil end
			shown.items[index] = { itemID = item.itemID, suffix = item.suffix, behind = item.behind, rank = above and above.behind == item.behind and above.rank or index,
				isBis = item.isBis, source = source, isWorn = not item.suffix and isWorn[item.itemID] == true,
				isOwned = not item.suffix and not plan.isClassPlan and Planner.IsGearOwned({ itemID = item.itemID }, ownership) }
		end
		list.slots[slotIndex], list.slotByName[slot.name] = shown, shown
	end
	return list
end
