-- Disenchant value: what the materials of one disenchant are worth at today's AH prices (Planner.disenchant, from
-- basics/disenchanting.md), whether it counts in the decisions, and the item tooltip line.

local _, Planner = ...
local Style = Planner.Style

local enchantingSkillLine = 333

-- The band row of an item, kept for good; false when it cannot be disenchanted. An item whose data still loads is
-- not kept, so it never counts as "not disenchantable".
local bandByItemID = {}
local function bandOf(itemID)
	local band = bandByItemID[itemID]
	if band ~= nil then return band end
	local classID = select(6, C_Item.GetItemInfoInstant(itemID))
	local className = classID == Enum.ItemClass.Armor and "armor" or classID == Enum.ItemClass.Weapon and "weapon" or nil
	if not className then
		bandByItemID[itemID] = false
		return false
	end
	local _, _, quality, itemLevel = C_Item.GetItemInfo(itemID)
	if not (quality and itemLevel) then return nil end
	band = false
	if not Planner.disenchant.noDisenchantIDs:find("," .. itemID .. ",", 1, true) then
		for _, row in ipairs(Planner.disenchant.bands[className][quality] or {}) do
			if itemLevel >= row[1] and itemLevel <= row[2] then
				band = row
				break
			end
		end
	end
	bandByItemID[itemID] = band
	return band
end

local materialIDs, lesserOfGreater = {}, {}
for _, byQuality in pairs(Planner.disenchant.bands) do
	for _, rows in pairs(byQuality) do
		for _, row in ipairs(rows) do
			for index = 7, #row, 4 do materialIDs[row[index]] = true end
		end
	end
end
for lesserID, greaterID in pairs(Planner.disenchant.greaterOfLesser) do lesserOfGreater[greaterID] = lesserID end

-- The logged-in character's Enchanting: its skill, true when it is only planned (any skill), false without it.
local enchanting = {}
local function ownEnchanting()
	if enchanting.planVersion ~= Planner.planVersion then
		local skill = false
		for _, profession in ipairs(Planner.ReadProfessions()) do
			if profession.skillLine == enchantingSkillLine then skill = profession.rank end
		end
		if not skill then
			for routeKey, isPlanned in pairs(Planner.PlanSettings().plannedRoutes) do
				local route = Planner.routes[routeKey]
				if isPlanned and route and route.skillLine == enchantingSkillLine then skill = true end
			end
		end
		enchanting.planVersion, enchanting.skill = Planner.planVersion, skill
	end
	return enchanting.skill
end

-- Count disenchanting (the Professions settings), per character by GUID in ForeverPlannerDB.countDisenchanting: the
-- character's own choice, else on when it has or plans Enchanting. Kept until planVersion changes (a choice bumps it).
local counted = {}
function Planner.IsDisenchantCounted()
	if counted.planVersion ~= Planner.planVersion then
		local choices = ForeverPlannerDB.countDisenchanting
		local choice = choices and choices[UnitGUID("player")]
		if choice == nil then choice = ownEnchanting() ~= false end
		counted.planVersion, counted.isCounted = Planner.planVersion, choice
	end
	return counted.isCounted
end

-- Without a choice: on when the character has or plans Enchanting. The Settings panel's reset compares with it.
function Planner.IsDisenchantCountedByDefault()
	return ownEnchanting() ~= false
end

-- isCounted nil drops the character's choice (the Settings panel's reset).
function Planner.SetDisenchantCounted(isCounted)
	ForeverPlannerDB.countDisenchanting = ForeverPlannerDB.countDisenchanting or {}
	ForeverPlannerDB.countDisenchanting[UnitGUID("player")] = isCounted
	Planner.planVersion = Planner.planVersion + 1
	Planner.RequestRefresh("plan")
end

-- Goes up when a material price or the enchanter state (Count disenchanting, this character's Enchanting) may have
-- changed. Band worths, tooltip texts and the sell marks of gear drop then.
local versionState = { version = 0 }
function Planner.DisenchantVersion()
	local isIgnored = not Planner.IsDisenchantCounted()
	if versionState.priceVersion == Planner.priceVersion and versionState.searchCount == Planner.priceSearchCount
		and versionState.planVersion == Planner.planVersion and versionState.isIgnored == isIgnored then
		return versionState.version
	end
	if versionState.priceVersion ~= Planner.priceVersion or versionState.searchCount ~= Planner.priceSearchCount then
		local changedItems = Planner.PriceChangedItems(versionState.priceVersion, versionState.searchCount)
		local isChanged = changedItems == nil
		for itemID in pairs(changedItems or {}) do
			if materialIDs[itemID] then isChanged = true end
		end
		if isChanged then versionState.version = versionState.version + 1 end
		versionState.priceVersion, versionState.searchCount = Planner.priceVersion, Planner.priceSearchCount
	end
	local skill = ownEnchanting()
	if versionState.isIgnored ~= isIgnored or versionState.skill ~= skill then
		versionState.version, versionState.isIgnored, versionState.skill = versionState.version + 1, isIgnored, skill
	end
	versionState.planVersion = Planner.planVersion
	return versionState.version
end

-- What CanDisenchant reads besides the item, for the path signature: "off" without Count disenchanting, else this
-- character's Enchanting (its skill, true when only planned, false without it). Material prices are in priceVersion.
function Planner.DisenchantState()
	if not Planner.IsDisenchantCounted() then return "off" end
	return ownEnchanting()
end

-- Gear that is not soulbound counts: an alt or a friend can disenchant it. Soulbound gear cannot be mailed, so it
-- counts only when this character has Enchanting at the band's skill, or plans it.
function Planner.CanDisenchant(itemID, isBound)
	if not Planner.IsDisenchantCounted() then return false end
	local band = bandOf(itemID)
	if not band then return false end
	if not isBound then return true end
	local skill = ownEnchanting()
	return skill == true or (skill and skill >= band[3]) or false
end

-- Whether the logged-in character's Enchanting can disenchant the item now (a plan is not enough to cast).
function Planner.HasDisenchantSkill(itemID)
	local band, skill = bandOf(itemID), ownEnchanting()
	-- bandOf is false for an item that cannot be disenchanted.
	return band and type(skill) == "number" and skill >= band[3] or false
end

-- The rest way of an item, when the AH does not pay enough: disenchanting when it counts (Planner.CanDisenchant) and
-- its worth is at least the AH margin (15%) over the vendor sell price, or no vendor buys the item: casting it is work
-- too. Else the vendor. Returns the rest value (nil without either), "de" or "vendor", and the band row (nil for an item
-- that cannot be disenchanted).
function Planner.RestWay(itemID, vendorSellPrice, isBound)
	local worth, band = Planner.DisenchantValue(itemID)
	if worth and Planner.CanDisenchant(itemID, isBound)
		and (not vendorSellPrice or worth >= vendorSellPrice * (1 + ForeverPlannerDB.settings.auctionMarginOverVendor)) then
		return worth, "de", band
	end
	return vendorSellPrice, "vendor", band
end

-- What one material sells for: its AH price after the cut. Every material sells to a vendor for 1c, so no AH price is
-- no price.
local function materialNet(itemID)
	local price = Planner.ItemAuctionPrice(itemID)
	return price and price * (1 - Planner.auctionCut)
end

-- An essence is worth at least its other form: a lesser a third of a greater, a greater three lesser.
local function essenceNet(itemID)
	local net = materialNet(itemID)
	local greaterID, lesserID = Planner.disenchant.greaterOfLesser[itemID], lesserOfGreater[itemID]
	local otherNet = greaterID and materialNet(greaterID)
	if otherNet and not (net and net >= otherNet / 3) then net = otherNet / 3 end
	otherNet = lesserID and materialNet(lesserID)
	if otherNet and not (net and net >= otherNet * 3) then net = otherNet * 3 end
	return net
end

-- Worth after the cut (nil when the main material, the first, has no price; a minor one counts 0), the band row, and
-- per material { itemID, chance, minCount, maxCount, worth }. Nil when it cannot be disenchanted or still loads.
local valueByBand = {}
function Planner.DisenchantValue(itemID)
	local band = bandOf(itemID)
	if not band then return nil end
	local version = Planner.DisenchantVersion()
	if valueByBand.version ~= version then valueByBand = { version = version } end
	local value = valueByBand[band]
	if not value then
		value = { worth = 0, materials = {} }
		for index = 4, #band, 4 do
			local material = { itemID = band[index + 3], chance = band[index], minCount = band[index + 1], maxCount = band[index + 2] }
			local net = essenceNet(material.itemID)
			material.worth = net and material.chance / 100 * (material.minCount + material.maxCount) / 2 * net
			if index == 4 and not net then value.worth = nil end
			if value.worth then value.worth = value.worth + (material.worth or 0) end
			value.materials[#value.materials + 1] = material
		end
		valueByBand[band] = value
	end
	return value.worth, band, value.materials
end

----------------------------------------------------------------------------------------------------
-- The item tooltip lines: "AH usual" and "Disenchant" with their coins like Auctionator's Vendor and Auction lines,
-- right under Auction; with Shift a line per material.
----------------------------------------------------------------------------------------------------
local coinIcons = { "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:0:0|t", "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:0:0|t",
	"|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:0:0|t" }
-- Auctionator's own money text, so the Disenchant line lines up with its Vendor and Auction lines.
local function coinText(copper)
	copper = math.floor(copper + 0.5)
	local utilities = Auctionator and Auctionator.Utilities
	if utilities and utilities.CreatePaddedMoneyString then return utilities.CreatePaddedMoneyString(copper) end
	local amounts = { math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100 }
	local parts, isShown = {}, false
	for index, amount in ipairs(amounts) do
		isShown = isShown or amount > 0 or index == 3
		if isShown then parts[#parts + 1] = string.format(#parts > 0 and "%02d" or "%d", amount) .. " " .. coinIcons[index] end
	end
	return table.concat(parts, " ")
end

-- Texts per money look ("coins" for the item tooltip, "gold" for the Sell card) and band, kept until the disenchant
-- version changes; not kept while a material name still loads.
local textsByBand = {}
local function tooltipTexts(worth, band, materials, look)
	local version = Planner.DisenchantVersion()
	if textsByBand.version ~= version then textsByBand = { version = version, coins = {}, gold = {} } end
	local texts = textsByBand[look][band]
	if texts then return texts end
	local money = look == "coins" and coinText or Style.GoldText
	texts = { worth = worth and money(worth) or "No price", materials = {} }
	local isNameLoading = false
	for _, material in ipairs(materials) do
		local name = C_Item.GetItemInfo(material.itemID)
		if not name then
			isNameLoading = true
			Planner.RequestItemData(material.itemID)
		end
		local count = material.minCount == material.maxCount and tostring(material.minCount) or (material.minCount .. "-" .. material.maxCount)
		texts.materials[#texts.materials + 1] = {
			"|T" .. C_Item.GetItemIconByID(material.itemID) .. ":0|t " .. material.chance .. "%  " .. count .. " " .. (name or ""),
			material.worth and money(material.worth) or "No price",
		}
	end
	if not isNameLoading then textsByBand[look][band] = texts end
	return texts
end

-- A line per material, as the item tooltip shows them with Shift: "75%  1-2 Illusion Dust" and its share of the worth.
local function addMaterialLines(tooltip, texts)
	local text, textDim = Style.color.text, Style.color.textDim
	for _, line in ipairs(texts.materials) do
		tooltip:AddDoubleLine(line[1], line[2], textDim[1], textDim[2], textDim[3], text[1], text[2], text[3])
	end
end
-- The Professions Sell card's Disenchant row shows the same on hover, in the planner's gold.
function Planner.AddDisenchantLines(tooltip, itemID)
	local worth, band, materials = Planner.DisenchantValue(itemID)
	if band then addMaterialLines(tooltip, tooltipTexts(worth, band, materials, "gold")) end
end

-- "AH usual" and the price now against it ("-12%  36 10"), first: right under Auctionator's Auction line. The text is
-- kept in the item's entry, so it is built again only when the prices, the log or the day change. None for a
-- random-suffix copy: the price log is the item id's, the cheapest of every suffix. None for an item that binds on pickup:
-- its history is from before it did.
local function addUsualLine(tooltip, itemID, itemLink)
	if itemLink and Planner.IsSuffixLink(itemLink, itemID) then return end
	local entry = Planner.ItemUsualNow(itemID)
	if not entry or Planner.IsBindOnPickup(itemID) then return end
	if not entry.text then
		entry.text = Planner.UsualChangeText(entry.now, entry.usual) .. "  " .. coinText(entry.usual)
	end
	local gold = Style.color.gold
	tooltip:AddDoubleLine("AH usual", entry.text, gold[1], gold[2], gold[3], 1, 1, 1)
end

-- countString: Auctionator's " x1" on its own lines, so the labels match.
local function addTooltipLine(tooltip, itemID, countString, itemLink)
	if InCombatLockdown() or not ForeverPlannerDB.settings.showDisenchantInTooltips then return end
	if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
	if not itemID then return end
	addUsualLine(tooltip, itemID, itemLink or select(2, tooltip:GetItem()))
	tooltip.fikaShiftItemID = itemID
	Planner.AddCraftLines(tooltip, itemID, coinText)
	if bandByItemID[itemID] == false then return end
	local worth, band, materials = Planner.DisenchantValue(itemID)
	if not band then return end
	local texts = tooltipTexts(worth, band, materials, "coins")
	-- Auctionator's look with the label in the planner's gold, the money white.
	local gold = Style.color.gold
	tooltip:AddDoubleLine("Disenchant" .. (countString or ""), texts.worth, gold[1], gold[2], gold[3], 1, 1, 1)
	if Planner.IsTooltipShiftOn(tooltip, itemID) then addMaterialLines(tooltip, texts) else tooltip.fikaDisenchantShift = texts end
end

-- After Auctionator's Auction line (it runs even when that line is off or the item is soulbound).
function Planner.AddDisenchantAfterAuction(tooltip, _, countString)
	if InCombatLockdown() then return end
	local _, link, itemID = tooltip:GetItem()
	addTooltipLine(tooltip, itemID or (link and C_Item.GetItemInfoInstant(link)), countString, link)
end

-- With Auctionator the line follows its Auction line; without it, at the end of the item tooltip. A hook cannot be
-- removed: turned off, it returns at once, and after a /reload it is not added at all.
local function clearCraftLines(tooltip)
	tooltip.fikaCraftLines, tooltip.fikaCraftShift, tooltip.fikaCraftMoney, tooltip.fikaDisenchantShift = nil, nil, nil, nil
	tooltip.fikaShiftItemID = nil
	Planner.ClearCraftRows(tooltip)
end

-- A Shift press turns the Shift lines on for the tooltip's owner and item until the tooltip hides. A tooltip the game
-- rebuilds (bags, AH rows) may hide and show again in one frame, so only a hide in an earlier frame turns it off.
function Planner.IsTooltipShiftOn(tooltip, itemID)
	local shiftOn = tooltip.fikaShiftOn
	if not shiftOn then return false end
	if shiftOn.owner ~= tooltip:GetOwner() or shiftOn.itemID ~= itemID or (shiftOn.hiddenAt and shiftOn.hiddenAt ~= GetTime()) then
		tooltip.fikaShiftOn = nil
		return false
	end
	shiftOn.hiddenAt = nil
	return true
end

local function noteTooltipHidden(tooltip)
	if tooltip.fikaShiftOn then tooltip.fikaShiftOn.hiddenAt = GetTime() end
end

-- A shown tooltip is never built again by the game unless its owner has UpdateTooltip (bags, Blizzard AH rows), so
-- a Shift press adds only the planner's own Shift lines to it. Running the owner's OnEnter instead tainted action
-- buttons, closed chat link tooltips and lost lines its owner's children had added.
local function addShiftLines(tooltip)
	if tooltip:IsForbidden() or not tooltip:IsShown() then return end
	local craftTexts, materialTexts = tooltip.fikaCraftShift, tooltip.fikaDisenchantShift
	if not (craftTexts or materialTexts) then return end
	local owner = tooltip == GameTooltip and tooltip:GetOwner()
	if owner and not owner:IsForbidden() and rawget(owner, "UpdateTooltip") then return end
	tooltip.fikaCraftShift, tooltip.fikaDisenchantShift = nil, nil
	-- At the end, other addons' lines can sit between them and Craft cost, so they get their own head.
	if craftTexts then
		local gold = Style.color.gold
		tooltip:AddLine("Reagents", gold[1], gold[2], gold[3])
		Planner.AddCraftReagentLines(tooltip, craftTexts, tooltip.fikaCraftMoney)
	end
	if materialTexts then
		if craftTexts then
			local gold = Style.color.gold
			tooltip:AddLine("Disenchant", gold[1], gold[2], gold[3])
		end
		addMaterialLines(tooltip, materialTexts)
	end
	-- Style.ShowTooltip lays a planner tooltip's tables out again at the new width.
	if tooltip == GameTooltip then Style.ShowTooltip() else tooltip:Show() end
end

-- Off again: a tooltip the game rebuilds drops the lines on its next rebuild, a chat link is set again (it holds only
-- item lines). Any other GameTooltip keeps the added lines until it hides. True when the tooltip had an item.
local function toggleShiftLines(tooltip)
	if tooltip:IsForbidden() or not tooltip:IsShown() or not tooltip.fikaShiftItemID then return false end
	if Planner.IsTooltipShiftOn(tooltip, tooltip.fikaShiftItemID) then
		tooltip.fikaShiftOn = nil
		local link = tooltip == ItemRefTooltip and select(2, tooltip:GetItem())
		if link then tooltip:SetHyperlink(link) end
		return true
	end
	tooltip.fikaShiftOn = { owner = tooltip:GetOwner(), itemID = tooltip.fikaShiftItemID }
	addShiftLines(tooltip)
	return true
end

-- A hovered item wins over an open chat link, so one press changes one tooltip.
function Planner.ToggleShiftLines(key, isDown)
	if isDown ~= 1 or (key ~= "LSHIFT" and key ~= "RSHIFT") or InCombatLockdown() then return end
	if not ForeverPlannerDB.settings.showDisenchantInTooltips then return end
	if not toggleShiftLines(GameTooltip) then toggleShiftLines(ItemRefTooltip) end
end

local isTooltipHooked = false
function Planner.HookDisenchantTooltip()
	if isTooltipHooked or not ForeverPlannerDB.settings.showDisenchantInTooltips then return end
	local auctionatorTooltip = Auctionator and Auctionator.Tooltip
	if auctionatorTooltip and auctionatorTooltip.AddAuctionTip and hooksecurefunc then
		hooksecurefunc(auctionatorTooltip, "AddAuctionTip", Planner.Measured("hook:disenchant tooltip", Planner.AddDisenchantAfterAuction))
		isTooltipHooked = true
	elseif TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType.Item then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, Planner.Measured("hook:disenchant tooltip",
			function(tooltip, data) addTooltipLine(tooltip, data and data.id) end))
		isTooltipHooked = true
	end
	if isTooltipHooked then
		GameTooltip:HookScript("OnTooltipCleared", clearCraftLines)
		ItemRefTooltip:HookScript("OnTooltipCleared", clearCraftLines)
		GameTooltip:HookScript("OnHide", noteTooltipHidden)
		ItemRefTooltip:HookScript("OnHide", noteTooltipHidden)
		local shiftFrame = CreateFrame("Frame")
		shiftFrame:RegisterEvent("MODIFIER_STATE_CHANGED")
		shiftFrame:SetScript("OnEvent", Planner.Measured("event:MODIFIER_STATE_CHANGED",
			function(_, _, key, isDown) Planner.ToggleShiftLines(key, isDown) end))
	end
end
