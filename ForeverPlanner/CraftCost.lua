-- One craft, regardless of stock, learned recipes or the character's professions.
local _, Planner = ...
local Style = Planner.Style
local cache, nonCraft = {}, {}
local patterns, products, alternatives, characterCrafts, characterCounts, recipeNames

-- A pattern always names one recipe. Only the made item compares alternatives.
local function addProduct(recipe)
	local id = recipe.itemID
	if not id then return end
	if products[id] then
		alternatives[id] = alternatives[id] or {}
		table.insert(alternatives[id], recipe)
	else
		products[id] = recipe
	end
	cache[id], nonCraft[id] = nil, nil
end

-- Use the priced guide entry when the same material also occurs without a price.
local guideReagents = {}
local function indexGuide(recipe)
	if recipe.itemID and recipe.name then recipeNames[recipe.name:lower()] = recipe.itemID end
	for _, reagent in ipairs(recipe.reagents or {}) do
		local id, name = reagent.itemID, rawget(reagent, "name")
		if name then recipeNames[name:lower()] = id end
		if not guideReagents[id] or reagent.vendorPrice then guideReagents[id] = reagent end
	end
end

local function applyVendor(reagents, copy)
	local result = copy and {} or reagents
	for i, reagent in ipairs(reagents) do
		local guide = guideReagents[reagent.itemID]
		if guide then
			if copy then reagent = { itemID = reagent.itemID, count = reagent.count, name = reagent.name } end
			reagent.vendor, reagent.vendorPrice, reagent.isAuctionCheaper = guide.vendor, guide.vendorPrice, guide.isAuctionCheaper
		end
		result[i] = reagent
	end
	return result
end

local function resolve(name)
	return C_Item.GetItemInfoInstant(name) or Planner.SearchItemID(name) or recipeNames[name:lower()]
end

local function indexPattern(id, recipe)
	if recipe.outputName then
		recipe.itemID = resolve(recipe.outputName)
		if not recipe.itemID then
			local key = recipe.outputName:lower()
			local pending = Planner.pendingCrafts or {}
			Planner.pendingCrafts = pending
			pending[key] = pending[key] or {}
			pending[key][id] = recipe
			return
		end
		recipe.outputName = nil
	end
	addProduct(recipe)
end

-- Match just the arriving name, even if the player never opens the pattern again.
function Planner.CraftNameLoaded(itemID, name)
	if InCombatLockdown() then
		Planner.heldCraftLoads = Planner.heldCraftLoads or {}
		Planner.heldCraftLoads[itemID] = name or true
		return
	end
	name = name or C_Item.GetItemNameByID(itemID)
	local pending = Planner.pendingCrafts
	local key = name and name:lower()
	if not (pending and pending[key]) then return end
	for id, recipe in pairs(pending[key]) do
		recipe.itemID, recipe.outputName = itemID, nil
		cache[id] = nil
		addProduct(recipe)
	end
	pending[key] = nil
	if not next(pending) then Planner.pendingCrafts = nil end
end

function Planner.IndexCraftRecipes()
	patterns, products, alternatives, recipeNames = {}, {}, {}, {}
	for _, route in pairs(Planner.routes) do
		for _, step in ipairs(route.steps or {}) do indexGuide(step) end
	end
	for _, enchant in pairs(Planner.gearEnchants) do indexGuide(enchant) end
	for _, recipe in ipairs(Planner.poisons.recipes) do indexGuide(recipe) end
	for _, recipes in pairs(Planner.recipes) do
		for _, recipe in ipairs(recipes) do
			indexGuide(recipe)
			if recipe.patternItemID then patterns[recipe.patternItemID] = recipe end
			addProduct(recipe)
		end
	end
	for id, recipe in pairs(ForeverPlannerDB.tooltipRecipes) do
		if not patterns[id] then
			applyVendor(recipe.reagents)
			indexPattern(id, recipe)
		end
	end
	for _, recipe in ipairs(Planner.poisons.recipes) do
		if not products[recipe.itemID] then addProduct(recipe) end
	end
end

-- CollectRecipes replaces the saved schematics in place. They also supply counts for guide recipes.
function Planner.ResetCharacterCrafts()
	characterCrafts, cache = nil, {}
end

local function indexCharacters()
	characterCrafts, characterCounts = {}, {}
	for _, record in pairs(ForeverPlannerDB.characters) do
		for id, craft in pairs(record.craftRecipes or {}) do
			if craft.made then characterCounts[id] = math.max(characterCounts[id] or 1, craft.made) end
			if not products[id] and craft.reagents and #craft.reagents > 0 then
				local recipe = { itemID = id, made = craft.made, reagents = applyVendor(craft.reagents, true) }
				local first = characterCrafts[id]
				if first then
					first.alternatives = first.alternatives or {}
					table.insert(first.alternatives, recipe)
				else
					characterCrafts[id] = recipe
				end
				nonCraft[id] = nil
			end
		end
	end
end

local function lineText(prefix, index)
	local line = _G[prefix .. index]
	local text = line and line:GetText()
	if text then return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]+:", ""):gsub("|r", "")) end
end

local professions = { Alchemy = true, Blacksmithing = true, Cooking = true, Enchanting = true, Engineering = true,
	["First Aid"] = true, Fishing = true, Herbalism = true, Leatherworking = true, Mining = true, Skinning = true, Tailoring = true }

-- A separate tooltip line continues the list only across a comma.
local function reagentLine(tooltip, prefix)
	for i = tooltip:NumLines(), 3, -1 do
		local line = lineText(prefix, i)
		if line and professions[line:match("^Requires (.-) %(%d+%)%s*$")] then
			local text = lineText(prefix, i - 1)
			for j = i - 2, 2, -1 do
				local previous = lineText(prefix, j)
				if not (previous and text and (previous:find(",%s*$") or text:find("^%s*,"))) then break end
				text = previous .. " " .. text
			end
			return text
		end
	end
end

local function parseReagents(text)
	text = text:gsub("^Requires ", "")
	local reagents = {}
	for part in (text .. ","):gmatch("(.-),") do
		local name, count = part:match("^%s*(.-)%s+%((%d+)%)%s*$")
		if not name then name, count = part:match("^%s*(.-)%s*$"), 1 end
		if name == "" or tonumber(count) == 0 then return end
		local id = resolve(name)
		if not id then return end
		reagents[#reagents + 1] = { itemID = id, count = tonumber(count), name = name, vendor = true }
	end
	applyVendor(reagents)
	return reagents
end

local function readPattern(tooltip, itemID, subclass, saved)
	local prefix = tooltip == GameTooltip and "GameTooltipTextLeft" or "ItemRefTooltipTextLeft"
	local title = tooltip:NumLines() > 0 and lineText(prefix, 1)
	local name = title and title:match("^.-: (.+)$")
	if not name then return saved end
	if subclass == (Enum.ItemRecipeSubclass and Enum.ItemRecipeSubclass.Enchanting or 8) and name:find("^Enchant ") then
		if name == "Enchant Off-Hand - Wisdom" then name = "Enchant Shield - Wisdom" end
		name = name:gsub("^Enchant Necklace %- ", "Enchant Neck - ")
		return Planner.gearEnchants[name]
	end
	local text = reagentLine(tooltip, prefix)
	if not text then return end
	if saved and saved.line == text then return saved end
	local reagents = parseReagents(text)
	if not reagents then
		-- An early hook without the skill line must leave the complete read free to run.
		if saved then return saved end
		Planner.failedPatterns = Planner.failedPatterns or {}
		Planner.failedPatterns[itemID] = true
		return
	end
	local recipe = saved or { outputName = name }
	recipe.reagents, recipe.line = reagents, text
	cache[itemID] = nil
	if saved then
		if saved.itemID then cache[saved.itemID] = nil end
	else
		ForeverPlannerDB.tooltipRecipes[itemID] = recipe
		indexPattern(itemID, recipe)
	end
	return recipe
end

local function recipeFor(tooltip, itemID)
	if products[itemID] then return products[itemID], alternatives[itemID] end
	local craft = characterCrafts[itemID]
	if craft then return craft, craft.alternatives end
	local class, subclass = select(6, C_Item.GetItemInfoInstant(itemID))
	if class and class ~= Enum.ItemClass.Recipe then
		nonCraft[itemID] = true
		return
	end
	if class then return readPattern(tooltip, itemID, subclass) end
end

local function madeCount(recipe)
	return ForeverPlannerDB.gameCraftCounts[recipe.spellID] or recipe.made or characterCounts[recipe.itemID] or 1
end

local function costOf(recipe)
	local total, costs = 0, {}
	for index, reagent in ipairs(recipe.reagents) do
		local price = Planner.BuyPrice(reagent.itemID, reagent.vendor, reagent.vendorPrice)
		costs[index] = price and price * reagent.count
		total = total and costs[index] and total + costs[index]
	end
	return total, costs
end

local function craftTexts(recipe, alternatives, money)
	local total, costs = costOf(recipe)
	if alternatives then
		for _, other in ipairs(alternatives) do
			local cost, parts = costOf(other)
			if cost and (not total or cost / madeCount(other) < total / madeCount(recipe)) then
				recipe, total, costs = other, cost, parts
			end
		end
	end
	local texts = { cost = total and money(total) or "No price", costs = costs, reagents = recipe.reagents }
	local sale = recipe.itemID and Planner.ItemAuctionPrice(recipe.itemID)
	if sale then
		texts.profit = "No price"
		if total then
			local made = madeCount(recipe)
			local profit = math.floor(sale * made * (1 - Planner.auctionCut)) - total
			texts.profit = Style.Colorize(profit >= 0 and "green" or "redHi", (profit >= 0 and "+" or "-") .. money(math.abs(profit)))
		end
	end
	return texts
end

-- Only Shift needs item data. Keep the totals while a reagent's name or quality loads.
local function addReagents(tooltip, texts, money)
	local dim = Style.color.textDim
	texts.lines = texts.lines or {}
	for index, reagent in ipairs(texts.reagents) do
		local line = texts.lines[index]
		if not line then
			local id = reagent.itemID
			local name, _, quality = C_Item.GetItemInfo(id)
			local icon = C_Item.GetItemIconByID(id)
			local color = quality and ITEM_QUALITY_COLORS[quality]
			local label = name or reagent.name or Planner.SearchItemName(id) or ("Item " .. id)
			if color then label = string.format("|cff%02x%02x%02x%s|r", color.r * 255 + 0.5, color.g * 255 + 0.5, color.b * 255 + 0.5, label) end
			line = { (icon and ("|T" .. icon .. ":0|t ") or "") .. reagent.count .. " " .. label,
				texts.costs[index] and money(texts.costs[index]) or "No price" }
			if name and quality and icon then texts.lines[index] = line else Planner.RequestItemData(id) end
		end
		tooltip:AddDoubleLine(line[1], line[2], dim[1], dim[2], dim[3], 1, 1, 1)
	end
end

-- Called inside the guarded item hook, between AH usual and Disenchant.
function Planner.AddCraftLines(tooltip, itemID, money)
	if not patterns then Planner.IndexCraftRecipes() end
	if not characterCrafts then indexCharacters() end
	if nonCraft[itemID] or tooltip.fikaCraftLines or (Planner.failedPatterns and Planner.failedPatterns[itemID]) then return end
	if cache.version ~= Planner.priceVersion or cache.search ~= Planner.priceSearchCount or cache.game ~= Planner.gameReagentsVersion then
		cache = { version = Planner.priceVersion, search = Planner.priceSearchCount, game = Planner.gameReagentsVersion }
	end
	local saved = ForeverPlannerDB.tooltipRecipes[itemID]
	-- A saved pattern also waits for its own skill line before committing the tooltip.
	if saved and not patterns[itemID] and not readPattern(tooltip, itemID, nil, saved) then return end
	local texts = cache[itemID]
	if not texts then
		local recipe, alternatives = patterns[itemID] or saved
		if not recipe then recipe, alternatives = recipeFor(tooltip, itemID) end
		if not recipe then return end
		texts = craftTexts(recipe, alternatives, money)
		cache[itemID] = texts
	end
	tooltip.fikaCraftLines = true
	local gold = Style.color.gold
	tooltip:AddDoubleLine("Craft cost", texts.cost, gold[1], gold[2], gold[3], 1, 1, 1)
	if texts.profit then tooltip:AddDoubleLine("Craft profit", texts.profit, gold[1], gold[2], gold[3], 1, 1, 1) end
	if IsShiftKeyDown() then
		addReagents(tooltip, texts, money)
	else
		tooltip.fikaCraftShift, tooltip.fikaCraftMoney = texts, money
	end
end

-- A Shift press on a shown tooltip (Planner.AddShiftLines in Disenchant.lua).
function Planner.AddCraftReagentLines(tooltip, texts, money)
	addReagents(tooltip, texts, money)
end
