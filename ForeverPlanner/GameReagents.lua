-- Recipe reagents as the game shows them. Blizzard changes crafting costs by hotfix, so the reagents read in the
-- profession window win over the guide data: Planner.recipes and the route steps get the game's list.
-- Saved account wide in ForeverPlannerDB.gameReagents: spell id to "itemID:count,itemID:count", by item id.
local _, Planner = ...

-- Goes up when a read changes a recipe's reagents: caches that do not follow planVersion key on it.
Planner.gameReagentsVersion = 0

-- Each recipe the game's list replaced: its name and the guide's own list as text, for the export.
local guideBySpell = {}
-- Listed recipes that are not in the guide data, so later reads skip them without building the index.
local notInGuide = {}

-- By item id: the guide and the game list the same items in other orders.
local function sortedText(parts)
	table.sort(parts, function(left, right) return tonumber(left:match("^%d+")) < tonumber(right:match("^%d+")) end)
	return table.concat(parts, ",")
end
local function reagentText(reagents)
	local parts = {}
	for _, reagent in ipairs(reagents) do parts[#parts + 1] = reagent.itemID .. ":" .. reagent.count end
	return sortedText(parts)
end

-- Spell id to the recipes and route steps of it, and "itemID:count" and item id to a guide reagent table. Built for
-- one load or a read that changes something, and not kept: it would hold about 150 KB all session.
local function indexGuideData()
	local entriesBySpell, guideReagents = {}, {}
	local function add(entry)
		if not (entry.spellID and entry.reagents and #entry.reagents > 0) then return end
		local entries = entriesBySpell[entry.spellID]
		if not entries then
			entries = {}
			entriesBySpell[entry.spellID] = entries
		end
		entries[#entries + 1] = entry
		for _, reagent in ipairs(entry.reagents) do
			guideReagents[reagent.itemID] = guideReagents[reagent.itemID] or reagent
			guideReagents[reagent.itemID .. ":" .. reagent.count] = guideReagents[reagent.itemID .. ":" .. reagent.count] or reagent
		end
	end
	for _, recipes in pairs(Planner.recipes) do
		for _, recipe in ipairs(recipes) do add(recipe) end
	end
	for _, route in pairs(Planner.routes) do
		for _, step in ipairs(route.steps or {}) do add(step) end
	end
	return entriesBySpell, guideReagents
end

-- A reagent the guide never had: its name is read from the game each time, as item data may load later.
local unknownReagentMeta = { __index = function(reagent, key)
	if key == "name" then return C_Item.GetItemInfo(reagent.itemID) or ("Item " .. reagent.itemID) end
end }
-- Reagent tables the guide has no match for, by "itemID:count", shared like the guide's own.
local madeReagents = {}
-- A reagent the guide has with the same count is the guide's table. Another count keeps the guide's name and vendor
-- fields; an item the guide never had counts as an AH item. Nil for text that is not "itemID:count,...".
local function reagentsOf(text, guideReagents)
	local reagents = {}
	for key in text:gmatch("[^,]+") do
		local itemText, countText = key:match("^(%d+):(%d+)$")
		if not itemText then return nil end
		local itemID = tonumber(itemText)
		local reagent = guideReagents[key] or madeReagents[key]
		if not reagent then
			local guide = guideReagents[itemID]
			reagent = { itemID = itemID, count = tonumber(countText) }
			if guide then
				reagent.name, reagent.vendor, reagent.vendorPrice, reagent.isAuctionCheaper = guide.name, guide.vendor, guide.vendorPrice, guide.isAuctionCheaper
			else
				setmetatable(reagent, unknownReagentMeta)
			end
			madeReagents[key] = reagent
		end
		reagents[#reagents + 1] = reagent
	end
	return #reagents > 0 and reagents or nil
end

-- The first entry is a recipe (recipes are indexed before route steps): its list is the guide's. A list with the
-- same reagents stays. The list changes in place: Trends and the made log hold the recipe's list itself.
local function apply(entries, text, guideReagents)
	local reagents = reagentsOf(text, guideReagents)
	if not reagents then return false end
	local spellID, isChanged = entries[1].spellID, false
	for _, entry in ipairs(entries) do
		if reagentText(entry.reagents) ~= text then
			guideBySpell[spellID] = guideBySpell[spellID] or { name = entries[1].name or entries[1].recipe, text = reagentText(entries[1].reagents) }
			local list = entry.reagents
			for index = #list, 1, -1 do list[index] = nil end
			for index, reagent in ipairs(reagents) do list[index] = reagent end
			isChanged = true
		end
	end
	return isChanged
end

-- At load: every saved read goes into the data before anything reads it.
function Planner.ApplyGameReagents()
	if not next(ForeverPlannerDB.gameReagents) then return end
	local entriesBySpell, guideReagents = indexGuideData()
	for spellID, text in pairs(ForeverPlannerDB.gameReagents) do
		if entriesBySpell[spellID] then apply(entriesBySpell[spellID], text, guideReagents) end
	end
end

-- The required reagents of one recipe from the game, as saved text; nil when the game gives none or a required slot
-- has no item (data not loaded, a currency). Optional slots (finishing reagents) do not count.
local function readSchematic(recipeID)
	local isRead, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
	if not (isRead and type(schematic) == "table") then return nil end
	local parts = {}
	for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
		if slot.required then
			local reagent = slot.reagents and slot.reagents[1]
			if not (reagent and reagent.itemID and (slot.quantityRequired or 0) > 0) then return nil end
			parts[#parts + 1] = reagent.itemID .. ":" .. slot.quantityRequired
		end
	end
	return #parts > 0 and sortedText(parts) or nil, schematic.quantityMin
end

-- Called by Planner.CollectRecipes, out of combat while the profession window is open: listedIDs are the window's
-- recipes, learned or not. The open profession's guide recipes that the list lacks are tried too: the game may know
-- a pattern you have not learned. Only recipes in the guide data are saved. True when a recipe's list changed.
function Planner.ReadGameReagents(listedIDs, routeKey)
	if not C_TradeSkillUI.GetRecipeSchematic then return false end
	local saved, newTexts, isListed = ForeverPlannerDB.gameReagents, nil, {}
	local counts, newCounts = ForeverPlannerDB.gameCraftCounts, {}
	local function read(recipeID)
		if notInGuide[recipeID] then return end
		local text, made = readSchematic(recipeID)
		if made and made > 0 and made ~= counts[recipeID] then newCounts[recipeID] = made end
		if text and (saved[recipeID] ~= text or newCounts[recipeID]) then
			newTexts = newTexts or {}
			newTexts[recipeID] = text
		end
	end
	for _, recipeID in ipairs(listedIDs) do
		isListed[recipeID] = true
		read(recipeID)
	end
	for _, recipe in ipairs(routeKey and Planner.recipes[routeKey] or {}) do
		if recipe.spellID and not isListed[recipe.spellID] then read(recipe.spellID) end
	end
	if not newTexts then return false end
	local entriesBySpell, guideReagents = indexGuideData()
	local isChanged = false
	for recipeID, text in pairs(newTexts) do
		if entriesBySpell[recipeID] then
			if newCounts[recipeID] then
				-- A first explicit one overrides a character count, but leaves the guide's default unchanged.
				isChanged = isChanged or newCounts[recipeID] ~= (counts[recipeID] or 1)
				counts[recipeID] = newCounts[recipeID]
			end
			saved[recipeID] = text
			isChanged = apply(entriesBySpell[recipeID], text, guideReagents) or isChanged
		else
			notInGuide[recipeID] = true
		end
	end
	if isChanged then Planner.gameReagentsVersion = Planner.gameReagentsVersion + 1 end
	return isChanged
end

-- The reagents of a gear craft: the game's list when its recipe (in the guide data, by the made item) was read,
-- else the gear page's own list.
function Planner.GearCraftReagents(itemID, gearReagents)
	local recipe = itemID and Planner.RecipeOfItem(itemID)
	if recipe and ForeverPlannerDB.gameReagents[recipe.spellID] then return recipe.reagents end
	return gearReagents
end

-- For the /fe export: every read that differs from the guide, so a session can update the guide pages.
-- Spell id to { name, guide, game }, both as "itemID:count,...".
function Planner.GameReagentChanges()
	local changes = {}
	for spellID, text in pairs(ForeverPlannerDB.gameReagents) do
		local guide = guideBySpell[spellID]
		if guide and guide.text ~= text then
			changes[tostring(spellID)] = { name = guide.name, guide = guide.text, game = text }
		end
	end
	return changes
end
