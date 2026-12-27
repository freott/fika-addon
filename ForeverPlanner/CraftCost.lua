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

-- The price now, as Trends shows. Planner.BuyPrice is dearer: it plans for buying many later.
local function reagentPriceNow(reagent)
	local auctionPrice = Planner.ItemAuctionPrice(reagent.itemID)
	local vendorPrice = reagent.vendor and (Planner.VendorPrice(reagent.itemID) or reagent.vendorPrice)
	if auctionPrice and vendorPrice then return math.min(auctionPrice, vendorPrice) end
	return auctionPrice or vendorPrice
end

local function costOf(recipe)
	local total, costs = 0, {}
	for index, reagent in ipairs(recipe.reagents) do
		local price = reagentPriceNow(reagent)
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
	local texts = { cost = total and money(total) or "No price", costs = costs, reagents = recipe.reagents, productID = recipe.itemID,
		chosenRecipe = recipe }
	local sale = recipe.itemID and Planner.ItemAuctionPrice(recipe.itemID)
	if sale then
		texts.saving, texts.profit = "No price", "No price"
		if total then
			local function signed(copper)
				return Style.Colorize(copper >= 0 and "green" or "redHi", (copper >= 0 and "+" or "-") .. money(math.abs(copper)))
			end
			local made = madeCount(recipe)
			-- Saving: crafting instead of buying at AH, for your own use. Profit: selling at AH, after the cut.
			texts.saving = signed(math.floor(sale * made) - total)
			texts.profit = signed(math.floor(sale * made * (1 - Planner.auctionCut)) - total)
		end
	end
	return texts
end

-- Shift at AH asks the reagents and the product again (Planner.RefetchPrices). While one waits, its line shows a
-- turning loader in place of its icon and its old price at half alpha, and the totals wait for all.
local spinnerPath, spinnerFrames, spinnerFrame = "Interface\\AddOns\\ForeverPlanner\\media\\glyphs\\spinner-frames", 8, 0
local waitingAlpha, spinnerStepSeconds = 0.45, 0.12
local function spinnerText()
	local left, amber = spinnerFrame * 32, Style.color.amber
	return string.format("|T%s:0:0:0:0:256:32:%d:%d:0:32:%d:%d:%d|t ", spinnerPath, left, left + 32,
		amber[1] * 255 + 0.5, amber[2] * 255 + 0.5, amber[3] * 255 + 0.5)
end

local function lineFont(tooltip, side, index)
	return _G[(tooltip == ItemRefTooltip and "ItemRefTooltipText" or "GameTooltipText") .. side .. index]
end

-- Only Shift needs item data. Keep the totals while a reagent's name or quality loads.
local function reagentParts(texts, index, money)
	texts.lines = texts.lines or {}
	local parts = texts.lines[index]
	if parts then return parts end
	local reagent = texts.reagents[index]
	local id = reagent.itemID
	local name, _, quality = C_Item.GetItemInfo(id)
	local icon = C_Item.GetItemIconByID(id)
	local color = quality and ITEM_QUALITY_COLORS[quality]
	local label = name or reagent.name or Planner.SearchItemName(id) or ("Item " .. id)
	if color then label = string.format("|cff%02x%02x%02x%s|r", color.r * 255 + 0.5, color.g * 255 + 0.5, color.b * 255 + 0.5, label) end
	parts = { icon = icon and ("|T" .. icon .. ":0|t ") or "", label = reagent.count .. " " .. label,
		cost = texts.costs[index] and money(texts.costs[index]) or "No price" }
	if name and quality and icon then texts.lines[index] = parts else Planner.RequestItemData(id) end
	return parts
end

local function isTotalWaiting(texts)
	for _, reagent in ipairs(texts.reagents) do
		if Planner.IsPriceRefetching(reagent.itemID) then return true end
	end
	return false
end

local driver
local tooltipsWithLoaders = {}
-- The lines keep the recipe they show, also when a new price makes another recipe of the product cheaper.
local function rowsTexts(rows)
	local versions = rows.versions
	if not (versions and versions[1] == Planner.priceVersion and versions[2] == Planner.priceSearchCount and versions[3] == Planner.gameReagentsVersion) then
		rows.texts = craftTexts(rows.chosenRecipe, nil, rows.money)
		rows.versions = { Planner.priceVersion, Planner.priceSearchCount, Planner.gameReagentsVersion }
	end
	return rows.texts
end

-- Writes the craft lines of a tooltip again from the current prices. True while one still waits. isEnding (a fight):
-- every line shows its price without a loader. isAdding: the lines were just added, before the game shows the tooltip.
local function paintLoaders(tooltip, isEnding, isAdding)
	local rows = tooltip.fikaCraftRows
	if not (rows and (isAdding or tooltip:IsShown())) then return false end
	local texts = rowsTexts(rows)
	local isCostWaiting = not isEnding and isTotalWaiting(texts)
	local isProfitWaiting = isCostWaiting or (not isEnding and texts.productID ~= nil and Planner.IsPriceRefetching(texts.productID))
	local isWidthChanged = false
	local function paint(index, left, right, isWaiting)
		local leftFont, rightFont = lineFont(tooltip, "Left", index), lineFont(tooltip, "Right", index)
		if not (leftFont and rightFont) then return end
		if left and leftFont:GetText() ~= left then leftFont:SetText(left) end
		if rightFont:GetText() ~= right then
			rightFont:SetText(right)
			isWidthChanged = true
		end
		rightFont:SetAlpha(isWaiting and waitingAlpha or 1)
	end
	paint(rows.costLine, nil, texts.cost, isCostWaiting)
	if rows.savingLine then paint(rows.savingLine, nil, texts.saving or "No price", isProfitWaiting) end
	if rows.profitLine then paint(rows.profitLine, nil, texts.profit or "No price", isProfitWaiting) end
	for index, lineIndex in pairs(rows.reagentLines) do
		local parts = reagentParts(texts, index, rows.money)
		local isWaiting = not isEnding and Planner.IsPriceRefetching(texts.reagents[index].itemID)
		paint(lineIndex, (isWaiting and spinnerText() or parts.icon) .. parts.label, parts.cost, isWaiting)
	end
	if isWidthChanged and not isAdding then
		if tooltip == GameTooltip then Style.ShowTooltip() else tooltip:Show() end
	end
	return isProfitWaiting
end

local function stepLoaders(_, elapsed)
	driver.elapsed = driver.elapsed + elapsed
	if driver.elapsed < spinnerStepSeconds then return end
	driver.elapsed = 0
	spinnerFrame = (spinnerFrame + 1) % spinnerFrames
	local isAnyWaiting = false
	local isInCombat = InCombatLockdown()
	for tooltip in pairs(tooltipsWithLoaders) do
		if paintLoaders(tooltip, isInCombat) then isAnyWaiting = true else tooltipsWithLoaders[tooltip] = nil end
	end
	if not isAnyWaiting then driver:SetScript("OnUpdate", nil) end
end

local function watchLoaders(tooltip)
	tooltipsWithLoaders[tooltip] = true
	driver = driver or CreateFrame("Frame")
	if not driver:GetScript("OnUpdate") then
		driver.elapsed = 0
		driver:SetScript("OnUpdate", stepLoaders)
	end
end

local function addReagents(tooltip, texts, money)
	local dim = Style.color.textDim
	local rows = tooltip.fikaCraftRows
	if Planner.isAuctionHouseOpen then
		local itemIDs = {}
		for _, reagent in ipairs(texts.reagents) do itemIDs[#itemIDs + 1] = reagent.itemID end
		if texts.productID then itemIDs[#itemIDs + 1] = texts.productID end
		Planner.RefetchPrices(itemIDs)
	end
	local isAnyWaiting = false
	for index, reagent in ipairs(texts.reagents) do
		local parts = reagentParts(texts, index, money)
		local isWaiting = Planner.IsPriceRefetching(reagent.itemID)
		isAnyWaiting = isAnyWaiting or isWaiting
		tooltip:AddDoubleLine((isWaiting and spinnerText() or parts.icon) .. parts.label, parts.cost, dim[1], dim[2], dim[3], 1, 1, 1)
		if rows then rows.reagentLines[index] = tooltip:NumLines() end
	end
	isAnyWaiting = isAnyWaiting or (texts.productID ~= nil and Planner.IsPriceRefetching(texts.productID))
	if rows and isAnyWaiting then
		paintLoaders(tooltip, false, true)
		watchLoaders(tooltip)
	end
end

-- OnTooltipCleared (Disenchant.lua): the game reuses the line font strings, so a dimmed price gets its alpha back.
function Planner.ClearCraftRows(tooltip)
	local rows = tooltip.fikaCraftRows
	if not rows then return end
	tooltip.fikaCraftRows, tooltipsWithLoaders[tooltip] = nil, nil
	local function restore(index)
		local rightFont = index and lineFont(tooltip, "Right", index)
		if rightFont then rightFont:SetAlpha(1) end
	end
	restore(rows.costLine)
	restore(rows.savingLine)
	restore(rows.profitLine)
	for _, lineIndex in pairs(rows.reagentLines) do restore(lineIndex) end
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
		local recipe, recipeAlternatives = patterns[itemID] or saved
		if not recipe then recipe, recipeAlternatives = recipeFor(tooltip, itemID) end
		if not recipe then return end
		texts = craftTexts(recipe, recipeAlternatives, money)
		cache[itemID] = texts
	end
	tooltip.fikaCraftLines = true
	local gold = Style.color.gold
	tooltip:AddDoubleLine("Craft cost", texts.cost, gold[1], gold[2], gold[3], 1, 1, 1)
	local rows = { chosenRecipe = texts.chosenRecipe, money = money, costLine = tooltip:NumLines(), reagentLines = {} }
	if texts.profit then
		tooltip:AddDoubleLine("Craft saving", texts.saving, gold[1], gold[2], gold[3], 1, 1, 1)
		rows.savingLine = tooltip:NumLines()
		tooltip:AddDoubleLine("Craft profit", texts.profit, gold[1], gold[2], gold[3], 1, 1, 1)
		rows.profitLine = tooltip:NumLines()
	end
	tooltip.fikaCraftRows = rows
	if Planner.IsTooltipShiftOn(tooltip, itemID) then
		addReagents(tooltip, texts, money)
	else
		tooltip.fikaCraftShift, tooltip.fikaCraftMoney = texts, money
	end
end

-- A Shift press on a shown tooltip (Planner.ToggleShiftLines in Disenchant.lua).
function Planner.AddCraftReagentLines(tooltip, texts, money)
	addReagents(tooltip, texts, money)
end
