-- Sell marks ("+60%", "V" or "DE") and set marks ("Be", an equipment manager set) in EllesmereUI Bags
-- (EUI_Bags.RegisterItemOverlayIcon) and Auctionator's Selling tab (AuctionatorGroupsViewItemMixin:SetItemInfo). Either
-- addon may be missing.

local _, Planner = ...
local Style = Planner.Style

local markColors = { ah = "sellAuction", vendor = "sellVendorMark", de = "sellDisenchant", set = "green" }

-- Item id to the names of the equipment manager sets it is in, in the game's set order. Built again only after a set
-- changed (Planner.equipmentSetsVersion, EQUIPMENT_SETS_CHANGED).
local setNamesByItemID, setNamesVersion, hasSetItems = {}, nil, false
local function syncSetNames()
	if setNamesVersion ~= Planner.equipmentSetsVersion then
		setNamesByItemID, setNamesVersion, hasSetItems = {}, Planner.equipmentSetsVersion, false
		local api = C_EquipmentSet
		for _, setID in ipairs(api and api.GetEquipmentSetIDs and api.GetEquipmentSetIDs() or {}) do
			local name = api.GetEquipmentSetInfo(setID)
			-- Slot to item id; 0 or -1 for an empty or ignored slot.
			for _, setItemID in pairs(name and api.GetItemIDs(setID) or {}) do
				if type(setItemID) == "number" and setItemID > 0 then
					local names = setNamesByItemID[setItemID] or {}
					setNamesByItemID[setItemID], hasSetItems = names, true
					if names[#names] ~= name then names[#names + 1] = name end
				end
			end
		end
	end
end
function Planner.EquipmentSetNames(itemID)
	syncSetNames()
	return itemID and setNamesByItemID[itemID]
end

-- The first two letters of a set name ("bear" is "Be"), the first one upper case. UTF-8 safe.
function Planner.EquipmentSetLabel(name)
	local letters = {}
	for letter in name:gsub("^%s+", ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
		letters[#letters + 1] = letter
		if #letters == 2 then break end
	end
	if #letters == 0 then return nil end
	return letters[1]:upper() .. (letters[2] or "")
end

-- The AH must pay at least 5s more than a vendor for all you have of an item, or posting it is not worth it.
local minimumAuctionGain = 500
local sellGroupName = "Sell at AH"

-- Kept until what they read changes (syncCaches, keyed on planVersion, bagsVersion and markVersion). When only some
-- prices changed, only those marks go, and repaintItemIDs keeps them for the next refresh (nil: repaint all).
local neededIDs, keptFoodIDs, hiddenIDs, markByLink = nil, nil, nil, {}
-- Soulbound gear that can be disenchanted: its mark is not in markByLink, so a disenchant change repaints it by id.
local boundGearIDs = {}
local markVersion, hiddenVersion = 0, 0
local cacheKeys = {}
local repaintItemIDs
-- "wellFed", "drink" or "food" by item id, false for anything else; from the use text, so it never changes.
local foodKinds = {}

local function syncCaches()
	-- A set change bumps bagsVersion too.
	local isStockChanged = cacheKeys.planVersion ~= Planner.planVersion or cacheKeys.bagsVersion ~= Planner.bagsVersion
		or cacheKeys.professionNeedsVersion ~= Planner.professionNeedsVersion
	if isStockChanged then
		neededIDs, keptFoodIDs = nil, nil
		cacheKeys.planVersion, cacheKeys.bagsVersion, cacheKeys.professionNeedsVersion = Planner.planVersion, Planner.bagsVersion, Planner.professionNeedsVersion
		syncSetNames()
	end
	local isPriceChanged = cacheKeys.priceVersion ~= Planner.priceVersion or cacheKeys.priceSearchCount ~= Planner.priceSearchCount
	if isStockChanged or isPriceChanged or cacheKeys.hiddenVersion ~= hiddenVersion then
		local changedItems = not isStockChanged and cacheKeys.hiddenVersion == hiddenVersion
			and Planner.PriceChangedItems(cacheKeys.priceVersion, cacheKeys.priceSearchCount)
		if changedItems then
			for link, mark in pairs(markByLink) do
				if changedItems[mark.itemID] then markByLink[link] = nil end
			end
			if repaintItemIDs then
				for itemID in pairs(changedItems) do repaintItemIDs[itemID] = true end
			end
		else
			markByLink, repaintItemIDs = {}, nil
		end
		markVersion = markVersion + 1
		cacheKeys.priceVersion, cacheKeys.priceSearchCount, cacheKeys.hiddenVersion = Planner.priceVersion, Planner.priceSearchCount, hiddenVersion
	end
	-- A material price or the enchanter state changed: only the marks of gear that can be disenchanted go. It reads only
	-- prices and the plan (Count disenchanting bumps planVersion too).
	local disenchantVersion = (isStockChanged or isPriceChanged) and Planner.DisenchantVersion()
	if disenchantVersion and cacheKeys.disenchantVersion ~= disenchantVersion then
		for link, mark in pairs(markByLink) do
			if mark.isDisenchantable then
				markByLink[link] = nil
				if repaintItemIDs then repaintItemIDs[mark.itemID] = true end
			end
		end
		if repaintItemIDs then
			for itemID in pairs(boundGearIDs) do repaintItemIDs[itemID] = true end
		end
		markVersion = markVersion + 1
		cacheKeys.disenchantVersion = disenchantVersion
	end
end

-- Item ids the logged-in character's plans still need: reagents of route steps not done and what the Professions
-- plans take (Planner.SellingProfessionNeeds: the best path uses recipes outside the steps), kept consumables
-- (Planner.KeptConsumableIDs), gear of its current and later bands, and the reagents (or kits) of its Gear enchant
-- choices and Enchant shop picks.
local buildNeededItemIDs = Planner.Measured("marks:needed-items", function()
	neededIDs = {}
	local plan = Planner.ResolvePlan(true)
	for _, profession in ipairs(plan.professions) do
		local route = profession.routeKey and Planner.routes[profession.routeKey]
		local stepIndex = route and Planner.FindStepIndex(route, profession.rank)
		if stepIndex then
			for index = stepIndex, #route.steps do
				for _, reagent in ipairs(route.steps[index].reagents) do neededIDs[reagent.itemID] = true end
			end
		end
	end
	for itemID in pairs(Planner.SellingProfessionNeeds()) do neededIDs[itemID] = true end
	local consumablePlan = Planner.ConsumablePlan(plan.classFile, plan.specName)
	if consumablePlan then
		for itemID in pairs(Planner.KeptConsumableIDs(consumablePlan, plan.level, Planner.MainHandWeaponKind(plan), Planner.CarryChanges(plan.classFile),
			plan.character and plan.character.professions or Planner.ReadProfessions())) do
			neededIDs[itemID] = true
		end
	end
	local bands = Planner.GearBands(plan.classFile, plan.specName)
	if bands then
		local ownership = Planner.CollectOwnership(plan)
		for _, band in ipairs(bands) do
			if band.maxLevel >= plan.level then
				local slots = Planner.BandSlots(band, ownership)
				for _, item in ipairs(band.items) do
					if not Planner.IsSuffixPick(item) then neededIDs[item.itemID] = true end
					local slot = slots[item]
					if slot.chosen.kind ~= "any" then neededIDs[slot.chosen.itemID] = true end
					if slot.isDone and slot.shown.kind ~= "any" then neededIDs[slot.shown.itemID] = true end
				end
			end
		end
		-- The gear you picked or added, also bought ahead for a later level: its item, whatever its suffix.
		local settings = Planner.PlanSettings(plan.characterGUID)
		for _, rowTicks in pairs(settings.gearTicks or {}) do
			for entryKey, isTicked in pairs(rowTicks) do
				local itemID = isTicked and tonumber(entryKey:match("^item:(%d+)$") or entryKey:match("^listing:(%d+):"))
				if itemID then neededIDs[itemID] = true end
			end
		end
		for _, added in pairs(settings.gearAdded or {}) do
			for itemID in pairs(added) do neededIDs[itemID] = true end
		end
	end
	-- A Gear enchant choice is a spell id, or "kit:<item id>" (the kit is what you buy).
	local planSettings = Planner.PlanSettings(plan.characterGUID)
	local chosenSpellIDs = {}
	for _, choice in pairs(planSettings.gearEnchants or {}) do
		local kitID = tonumber(tostring(choice):match("^kit:(%d+)$"))
		if kitID then neededIDs[kitID] = true else chosenSpellIDs[choice] = true end
	end
	if next(chosenSpellIDs) then
		for _, enchant in pairs(Planner.gearEnchants or {}) do
			if chosenSpellIDs[enchant.spellID] then
				for _, reagent in ipairs(enchant.reagents) do neededIDs[reagent.itemID] = true end
			end
		end
	end
	-- Only a character with picks builds the shop's entries.
	if planSettings.enchantShopPicks then
		for _, pick in ipairs(Planner.EnchantShopPicks(planSettings)) do
			for _, reagent in ipairs(pick.entry.option.reagents) do neededIDs[reagent.itemID] = true end
		end
	end
end)
local function neededItemIDs()
	if not neededIDs then buildNeededItemIDs() end
	return neededIDs
end

local function foodKind(itemID)
	if foodKinds[itemID] == nil then
		local kind = false
		local isConsumable = select(6, C_Item.GetItemInfoInstant(itemID)) == Enum.ItemClass.Consumable
		-- Before the item's data loads its tooltip has no use text yet: read it again next time.
		if isConsumable and not C_Item.GetItemInfo(itemID) then return false end
		local tooltipData = isConsumable and C_TooltipInfo.GetItemByID(itemID)
		if isConsumable and not tooltipData then return false end
		for _, line in ipairs(tooltipData and tooltipData.lines or {}) do
			local text = (line.leftText or ""):lower()
			if text:find("well fed", 1, true) then kind = "wellFed" break end
			if text:find("while drinking", 1, true) then kind = "drink" end
			if text:find("while eating", 1, true) and not kind then kind = "food" end
		end
		foodKinds[itemID] = kind
	end
	return foodKinds[itemID]
end

-- Of the bag food and drink at most 10 levels below you, one per kind (plain, Well Fed, drink) is kept: the one the
-- plans need, else the one with the most in the bags. The rest gets a mark.
local function keptFood()
	if keptFoodIDs then return keptFoodIDs end
	local level = Planner.ResolvePlan(true).level
	local counts = {}
	for bag = 0, NUM_BAG_SLOTS + 1 do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and foodKind(info.itemID) then counts[info.itemID] = (counts[info.itemID] or 0) + info.stackCount end
		end
	end
	local bestByKind = {}
	for itemID, count in pairs(counts) do
		local requiredLevel = select(5, C_Item.GetItemInfo(itemID)) or 0
		if requiredLevel >= level - 10 and requiredLevel <= level then
			local score = neededItemIDs()[itemID] and math.huge or count
			local kind = foodKind(itemID)
			if not bestByKind[kind] or score > bestByKind[kind].score then bestByKind[kind] = { itemID = itemID, score = score } end
		end
	end
	keptFoodIDs = {}
	for _, best in pairs(bestByKind) do keptFoodIDs[best.itemID] = true end
	return keptFoodIDs
end

-- Items hidden in Auctionator's Selling tab (its right-click Hide) are never sold, on every character. By item id:
-- a link carries the level of the character that saw it.
local function hiddenItemIDs()
	if hiddenIDs then return hiddenIDs end
	hiddenIDs = {}
	local groups = Auctionator and Auctionator.Groups
	for _, link in ipairs(groups and groups.GetHiddenItemLinks and groups.GetHiddenItemLinks() or {}) do
		local itemID = tonumber(link:match("item:(%d+)"))
		if itemID then hiddenIDs[itemID] = true end
	end
	for itemID in pairs(Planner.NeverSellIDs()) do hiddenIDs[itemID] = true end
	return hiddenIDs
end

-- Moves whenever any sell mark can have changed (prices, plan, bags, hidden and kept items).
function Planner.SellMarkVersion()
	syncCaches()
	return markVersion
end

-- "ah", "vendor" or "de", the AH price, the AH gain in percent of the rest (the vendor price, or the disenchant worth when
-- it wins; nil when neither), and that gain in copper for all you have; "noPrice" when the AH could list it but has no
-- price; nil when it gets no mark. An item in an equipment manager set never gets one.
function Planner.SellMark(itemLink, isBound, isQuestItem)
	syncCaches()
	local itemID = tonumber(itemLink:match("item:(%d+)"))
	if isQuestItem or not itemID or setNamesByItemID[itemID] or neededItemIDs()[itemID] or Planner.neverSoldIDs[itemID] or hiddenItemIDs()[itemID] or keptFood()[itemID] then
		return nil
	end
	local name, _, _, _, _, _, _, _, _, _, sellPrice, _, _, bindType = C_Item.GetItemInfo(itemLink)
	if not name then return nil end
	local vendorSellPrice = (sellPrice or 0) > 0 and sellPrice or nil
	-- Bind type 1 binds on pickup, 4 is a quest item: the AH cannot sell either.
	local isSoulbound = isBound or bindType == 1 or bindType == 4
	local mark = not isSoulbound and markByLink[itemLink]
	if not mark then
		local restValue, restWay, disenchantBand = Planner.RestWay(itemID, vendorSellPrice, isSoulbound)
		if isSoulbound then
			if disenchantBand then boundGearIDs[itemID] = true end
			return restValue and restWay or nil
		end
		local auctionPrice = Planner.ItemLinkAuctionPrice(itemLink, itemID)
		local auctionNet = auctionPrice and auctionPrice * (1 - Planner.auctionCut)
		local way = auctionPrice and Planner.SellWay(auctionNet, restValue, nil, restWay) or restValue and (foodKind(itemID) and "vendor" or "noPrice")
		if way == "vendor" then way = restWay end
		local gainPercent = auctionPrice and restValue and math.floor((auctionNet / restValue - 1) * 100)
		local gain = auctionNet and math.floor((auctionNet - (restValue or 0)) * math.max(C_Item.GetItemCount(itemID, true), 1))
		if way == "ah" and restValue and gain < minimumAuctionGain then way = restWay end
		mark = { way = way or false, auctionPrice = auctionPrice, gainPercent = gainPercent, gain = gain, itemID = itemID,
			isDisenchantable = disenchantBand ~= nil }
		markByLink[itemLink] = mark
	end
	return mark.way or nil, mark.auctionPrice, mark.gainPercent, mark.gain
end

-- The mark: "V", "DE", "+60%" ("+1.2k%" and "+12k%" from 1000, to fit the slot), or "AH" when no vendor buys it; nil
-- for no mark.
function Planner.SellMarkLabel(way, gainPercent)
	if way == "vendor" then return "V" end
	if way == "de" then return "DE" end
	if way ~= "ah" then return nil end
	if not gainPercent then return "AH" end
	if gainPercent < 1000 then return "+" .. gainPercent .. "%" end
	if gainPercent < 10000 then return "+" .. (string.format("%.1f", math.floor(gainPercent / 100) / 10):gsub("%.0$", "")) .. "k%" end
	return "+" .. math.floor(gainPercent / 1000) .. "k%"
end

----------------------------------------------------------------------------------------------------
-- The marks. Painted buttons are kept with their item, so a refresh repaints only them, not the whole bag.
----------------------------------------------------------------------------------------------------
local marks, paintedItems = {}, {}
-- Buttons a refresh skipped while hidden: repainted when their host shows.
local staleButtons, hookedHosts = {}, {}

local function setMarkShown(mark, isShown)
	if mark.isShown == isShown then return end
	mark.isShown = isShown
	mark.outline:SetShown(isShown)
	mark.fill:SetShown(isShown)
	mark.label:SetShown(isShown)
	for _, side in ipairs(mark.frame) do side:SetShown(isShown and mark.kind == "vendor") end
end

local function areMarksShown()
	return Planner.isMerchantOpen or Planner.isAuctionHouseOpen or ForeverPlannerDB.settings.isSellMarksAlwaysShown
end

local function markFor(button, host, store)
	if store[button] then return store[button] end
	local mark = {}
	mark.outline = host:CreateTexture(nil, "OVERLAY", nil, 5)
	mark.outline:SetColorTexture(0, 0, 0, 1)
	mark.fill = host:CreateTexture(nil, "OVERLAY", nil, 6)
	mark.fill:SetPoint("TOPLEFT", mark.outline, "TOPLEFT", 1, -1)
	mark.fill:SetPoint("BOTTOMRIGHT", mark.outline, "BOTTOMRIGHT", -1, 1)
	mark.label = host:CreateFontString(nil, "OVERLAY")
	mark.label:SetDrawLayer("OVERLAY", 7)
	mark.label:SetFontObject(Style.FontObject(10, true))
	Style.SetTextColor(mark.label, "ink")
	mark.label:SetPoint("CENTER", mark.fill, "CENTER")
	-- A V slot also gets a 2 px frame in the mark's color.
	mark.frame = {}
	local rgb = Style.color[markColors.vendor]
	for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
		local texture = host:CreateTexture(nil, "OVERLAY", nil, 4)
		texture:SetColorTexture(rgb[1], rgb[2], rgb[3], 1)
		if side == "TOP" or side == "BOTTOM" then
			texture:SetPoint(side .. "LEFT")
			texture:SetPoint(side .. "RIGHT")
			texture:SetHeight(2)
		else
			texture:SetPoint("TOP" .. side)
			texture:SetPoint("BOTTOM" .. side)
			texture:SetWidth(2)
		end
		texture:Hide()
		mark.frame[#mark.frame + 1] = texture
	end
	store[button] = mark
	return mark
end

-- Draws the mark label ("V", "DE", "+60%", nil for none) on host, top right or bottom right; isSet: label is a set mark
-- ("Be"). The Selling tab's bag tray keeps its marks in its own store: marks turned off hide only the bags' sell marks.
local trayMarks = {}
function Planner.DrawSellMark(button, host, label, isBottomRight, isTray, isSet)
	local store = isTray and trayMarks or marks
	if not label then
		if store[button] then setMarkShown(store[button], false) end
		return
	end
	local mark = markFor(button, host, store)
	-- One kind field, not two flags: a mark table keeps at most 8 fields (500 marks at AH).
	local kind = isSet and "set" or label == "V" and "vendor" or "tag"
	if mark.text ~= label or mark.isBottomRight ~= isBottomRight or mark.kind ~= kind then
		mark.text, mark.isBottomRight, mark.kind = label, isBottomRight, kind
		local isVendor = kind == "vendor"
		-- Every mark: 10 px bold on a 12 px tag, 1 px in from the corner, so it covers little of the icon.
		mark.label:SetFontObject(Style.FontObject(10, true))
		mark.label:SetText(label)
		local rgb = Style.color[isSet and markColors.set or isVendor and markColors.vendor or label == "DE" and markColors.de or markColors.ah]
		mark.fill:SetColorTexture(rgb[1], rgb[2], rgb[3], 1)
		mark.outline:SetSize(math.max(12, math.ceil(mark.label:GetStringWidth()) + 4), 12)
		mark.outline:ClearAllPoints()
		local inset = 1
		if isBottomRight then
			mark.outline:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -inset, inset)
		else
			mark.outline:SetPoint("TOPRIGHT", host, "TOPRIGHT", -inset, -inset)
		end
		for _, side in ipairs(mark.frame) do side:SetShown(mark.isShown == true and isVendor) end
	end
	setMarkShown(mark, true)
end

-- Gear shows its item level top left and BoE bottom left in Bags, and never a stack count: its mark goes bottom right.
local function isGear(itemLink)
	local classID = select(6, C_Item.GetItemInfoInstant(tonumber(itemLink:match("item:(%d+)"))))
	return classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor
end

-- painted: { host, link, isBound, bag, slot, isQuestItem, isBottomRight }, one table per button; link nil for an empty
-- slot. A bag slot's quest flag and gear place are read only when a mark shows. An item in an equipment manager set gets
-- the set mark at all times, never a sell mark.
local function paint(button, painted)
	local label, isSet
	if hasSetItems and painted.link then
		if not painted.itemID then painted.itemID = tonumber(painted.link:match("item:(%d+)")) end
		local setNames = setNamesByItemID[painted.itemID]
		if setNames then
			setNames.label = setNames.label or Planner.EquipmentSetLabel(setNames[1])
			label, isSet = setNames.label, true
		end
	end
	if not isSet and painted.link and areMarksShown() then
		if painted.isQuestItem == nil then
			painted.isQuestItem = painted.bag ~= nil and C_Container.GetContainerItemQuestInfo(painted.bag, painted.slot).isQuestItem or false
		end
		local way, _, gainPercent = Planner.SellMark(painted.link, painted.isBound, painted.isQuestItem)
		label = Planner.SellMarkLabel(way, gainPercent)
	end
	if label and painted.isBottomRight == nil then painted.isBottomRight = painted.bag ~= nil and isGear(painted.link) end
	Planner.DrawSellMark(button, painted.host, label, painted.isBottomRight, false, isSet)
end

local function paintedFor(button, host)
	local painted = paintedItems[button]
	if not painted then
		painted = { host = host }
		paintedItems[button] = painted
	end
	return painted
end

-- EllesmereUI Bags' painter: data = { bag, slot, info, itemLink }, valid during the call only.
local function paintBagSlot(button, data)
	syncSetNames()
	local painted = paintedFor(button, button._textOverlay)
	local hasItem = data.itemLink and data.info and data.bag
	painted.link, painted.isBound, painted.itemID = hasItem and data.itemLink or nil, hasItem and data.info.isBound or nil, nil
	painted.bag, painted.slot, painted.isQuestItem, painted.isBottomRight = data.bag, data.slot, nil, nil
	staleButtons[button] = nil
	paint(button, painted)
end

-- Auctionator's item buttons, only in the Selling tab's bag list (its group editor uses the same template). The
-- list shows only items the AH takes; a favourite you have none of has no locations.
local function paintAuctionatorItem(button, info)
	local bagListing = AuctionatorSellingFrame and AuctionatorSellingFrame.BagListing
	if not (bagListing and button:GetParent() == bagListing.View.ScrollBox.ItemListingFrame) then return end
	syncSetNames()
	local painted = paintedFor(button, button)
	local hasItem = info and info.itemLink and #info.locations > 0
	painted.link, painted.isBound, painted.itemID = hasItem and info.itemLink or nil, hasItem and not info.auctionable or nil, nil
	painted.isQuestItem, painted.isBottomRight = false, false
	staleButtons[button] = nil
	paint(button, painted)
end

----------------------------------------------------------------------------------------------------
-- "Sell at the AH" in Auctionator's Selling tab. Auctionator has no API for groups, so this hooks its bag list: a List
-- group goes in second (Auctionator treats the first as Favourites), filled with copies of its own item infos.
----------------------------------------------------------------------------------------------------
local lastSellGroupKeys

local function sellingView()
	local bagListing = AuctionatorSellingFrame and AuctionatorSellingFrame.BagListing
	return bagListing and bagListing.View
end

-- { info, gain } per bag item to sell at the AH, most gold first, the total gain and the keys in order. Kept until the
-- marks or Auctionator's bag items change, or while changed prices still give the same gain.
local cachedEntries = {}
local function isSameEntries(view, rawItems)
	if not (cachedEntries.rawItems == rawItems and cachedEntries.itemCount == #rawItems and cachedEntries.hiddenItems == view.hiddenItems) then
		return false
	end
	if cachedEntries.markVersion == markVersion then return true end
	if cachedEntries.planVersion ~= Planner.planVersion or cachedEntries.bagsVersion ~= Planner.bagsVersion
		or cachedEntries.hiddenVersion ~= hiddenVersion or cachedEntries.disenchantVersion ~= Planner.DisenchantVersion() then
		return false
	end
	local changedItems = Planner.PriceChangedItems(cachedEntries.priceVersion, cachedEntries.priceSearchCount)
	if not changedItems then return false end
	for itemID in pairs(changedItems) do
		for _, info in ipairs(cachedEntries.infosByItemID[itemID] or {}) do
			local way, _, _, gain = Planner.SellMark(info.itemLink, false, false)
			if (way == "ah" and gain) ~= cachedEntries.gainByInfo[info] then return false end
		end
	end
	cachedEntries.markVersion, cachedEntries.priceVersion, cachedEntries.priceSearchCount = markVersion, Planner.priceVersion, Planner.priceSearchCount
	return true
end
local function sellGroupEntries(view)
	syncCaches()
	local rawItems = view.rawItems or {}
	if isSameEntries(view, rawItems) then return cachedEntries.entries, cachedEntries.totalGain, cachedEntries.keys end
	local entries, totalGain, infosByItemID, gainByInfo = {}, 0, {}, {}
	for _, info in ipairs(view.rawItems or {}) do
		if info.auctionable and #info.locations > 0 and not (view.hiddenItems and view.hiddenItems[info.sortKey]) then
			local way, _, _, gain = Planner.SellMark(info.itemLink, false, false)
			if way == "ah" then
				entries[#entries + 1] = { info = info, gain = gain }
				totalGain = totalGain + gain
			end
			if info.itemID then
				infosByItemID[info.itemID] = infosByItemID[info.itemID] or {}
				table.insert(infosByItemID[info.itemID], info)
			end
			gainByInfo[info] = way == "ah" and gain
		end
	end
	table.sort(entries, function(a, b)
		if a.gain ~= b.gain then return a.gain > b.gain end
		return a.info.sortKey < b.info.sortKey
	end)
	local keys = {}
	for index, entry in ipairs(entries) do keys[index] = entry.info.sortKey end
	cachedEntries = { markVersion = markVersion, rawItems = rawItems, itemCount = #rawItems, hiddenItems = view.hiddenItems,
		entries = entries, totalGain = totalGain, keys = table.concat(keys, ";"), infosByItemID = infosByItemID, gainByInfo = gainByInfo,
		planVersion = Planner.planVersion, bagsVersion = Planner.bagsVersion, hiddenVersion = hiddenVersion, priceVersion = Planner.priceVersion,
		priceSearchCount = Planner.priceSearchCount, disenchantVersion = Planner.DisenchantVersion() }
	return entries, totalGain, cachedEntries.keys
end

local function fillSellGroup(view)
	local details, group = view.groupDetails and view.groupDetails[2], view.groups and view.groups[2]
	if view ~= sellingView() or not (details and details.name == sellGroupName and group) then return end
	local entries, totalGain, keys = sellGroupEntries(view)
	lastSellGroupKeys = keys
	local keyName = "k_" .. sellGroupName
	view.itemMap[keyName] = view.itemMap[keyName] or {}
	local iconSize = Auctionator.Config.Get(Auctionator.Config.Options.SELLING_ICON_SIZE)
	local previousButton
	for _, entry in ipairs(entries) do
		-- A copy: Auctionator writes the group and selection into the info, and the item's own group shows it too.
		local info = {}
		for key, value in pairs(entry.info) do info[key] = value end
		info.group, info.isCustom = sellGroupName, false
		info.selected = view.selected and view.selected.keyName == keyName and info.sortKey == view.selected.sortKey
		local button = view.buttonPool:Acquire()
		button:SetClickEvent(view.clickEventName)
		button:SetSize(iconSize, iconSize)
		button:SetItemInfo(info)
		group:AddButton(button)
		button.key = { keyName = keyName, sortKey = info.sortKey }
		-- After a post Auctionator moves on to the next item: the next one here.
		button.prevItem, button.nextItem = previousButton and previousButton.key, nil
		if previousButton then previousButton.nextItem = button.key end
		view.itemMap[keyName][info.sortKey] = button
		previousButton = button
	end
	if group.GroupTitle then
		group.GroupTitle:SetText(#entries > 0 and (sellGroupName .. "  +" .. Style.GoldText(totalGain)) or sellGroupName)
	end
	-- Auctionator sized the groups already; only added buttons need it again.
	if #entries > 0 then view:UpdateGroupHeights() end
end

local measuredFillSellGroup = Planner.Measured("hook:auctionator-group", fillSellGroup)

local function addSellGroup(view)
	if view ~= sellingView() or not view.groupDetails or (view.groupDetails[2] and view.groupDetails[2].name == sellGroupName) then return end
	table.insert(view.groupDetails, 2, { name = sellGroupName, type = Auctionator.Groups.Constants.GroupType.List, list = {}, hidden = false })
	view:UpdateFromExisting()
end

-- The bag list may be built before the planner hooks the mixin: then its own copies of the methods get the hooks.
local hookedViews = {}
local function hookSellingView()
	local view = sellingView()
	if not view or hookedViews[view] then return end
	hookedViews[view] = true
	if view.UpdateFromExisting ~= AuctionatorGroupsViewMixin.UpdateFromExisting then
		hooksecurefunc(view, "UpdateCustomGroups", addSellGroup)
		hooksecurefunc(view, "UpdateFromExisting", measuredFillSellGroup)
	end
	addSellGroup(view)
end

----------------------------------------------------------------------------------------------------
-- The toggle in EllesmereUI Bags' header, placed again whenever Bags places its icons (EUI_Bags:SyncHeaderIcons).
----------------------------------------------------------------------------------------------------
local marksToggle

local function showToggleLook()
	local isOn = ForeverPlannerDB.settings.isSellMarksAlwaysShown
	local rgb = isOn and Style.color.sellAuction or Style.color.white
	marksToggle.icon:SetVertexColor(rgb[1], rgb[2], rgb[3])
	marksToggle.icon:SetDesaturated(not isOn)
end

local function showToggleTooltip(toggle)
	GameTooltip:SetOwner(toggle, "ANCHOR_BOTTOM")
	GameTooltip:SetText("Sell marks")
	local rgb = Style.color.textDim
	GameTooltip:AddLine(ForeverPlannerDB.settings.isSellMarksAlwaysShown and "Always shown" or "At a vendor or AH", rgb[1], rgb[2], rgb[3])
	Style.ShowTooltip()
end

local function placeMarksToggle()
	local bagsButton = EUI_Bags._bagsBtn
	if not bagsButton then return end
	if not marksToggle then
		marksToggle = CreateFrame("Button", nil, bagsButton:GetParent())
		marksToggle:SetSize(22, 22)
		marksToggle.icon = marksToggle:CreateTexture(nil, "OVERLAY")
		marksToggle.icon:SetSize(18, 18)
		marksToggle.icon:SetPoint("CENTER")
		marksToggle.icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")
		marksToggle.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		marksToggle:SetScript("OnClick", function(self)
			local settings = ForeverPlannerDB.settings
			settings.isSellMarksAlwaysShown = not settings.isSellMarksAlwaysShown
			showToggleLook()
			Planner.RefreshSellMarks()
			showToggleTooltip(self)
		end)
		marksToggle:SetScript("OnEnter", showToggleTooltip)
		marksToggle:SetScript("OnLeave", function() GameTooltip:Hide() end)
		showToggleLook()
	end
	local edge
	for _, iconKey in ipairs({ "_keyringBtn", "_sellJunkBtn", "_junkBtn", "_quickBtn", "_bagsBtn", "_sortBtn" }) do
		local icon = EUI_Bags[iconKey]
		if icon and icon:IsShown() then
			edge = icon
			break
		end
	end
	marksToggle:ClearAllPoints()
	marksToggle:SetPoint("RIGHT", edge or EUI_Bags._searchBox, "LEFT", -6, 0)
	-- The leftmost icon bounds the title (EllesmereUI's look) or the search box (WoW Forever's look).
	if EUI_Bags._hdrEdge then
		EUI_Bags._hdrEdge = marksToggle
		if EUI_Bags.FitHeaderText then EUI_Bags:FitHeaderText() end
	elseif EUI_Bags._searchBox then
		EUI_Bags._searchBox:SetPoint("RIGHT", marksToggle, "LEFT", -6, 0)
	end
end

-- Auctionator hid or unhid an item in its Selling tab.
local function onHiddenChanged()
	hiddenIDs, hiddenVersion = nil, hiddenVersion + 1
	Planner.RequestRefresh()
end

-- The player kept an item, or stopped keeping it (Planner.NeverSellIDs): its mark changes at the next refresh.
function Planner.SellMarksKeepChanged()
	hiddenIDs, hiddenVersion = nil, hiddenVersion + 1
end

-- The bag items with a V mark, and the kept ones a vendor buys: two lists of { itemID, link, count, copper }, most gold
-- first. Gray items are left out: they are Junk. Read once per mark version.
local markedCache = {}
function Planner.VendorMarkedItems()
	syncCaches()
	if markedCache.version == markVersion then return markedCache.marked, markedCache.kept end
	-- itemID to its list, or false. Its Sell button sells every copy, so a V item is listed only when every copy has a V
	-- (a soulbound copy beside a BoE one for AH, two random suffixes).
	local listOf, firstLinks, order, marked, kept = {}, {}, {}, {}, {}
	local neverSell = Planner.NeverSellIDs()
	for bag = 0, NUM_BAG_SLOTS + 1 do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			local itemID = info and info.hyperlink and info.quality ~= 0 and info.itemID
			if itemID and listOf[itemID] ~= false and not (neverSell[itemID] and listOf[itemID]) then
				local sellPrice = select(11, C_Item.GetItemInfo(itemID)) or 0
				local list
				if neverSell[itemID] then
					list = sellPrice > 0 and not C_Container.GetContainerItemQuestInfo(bag, slot).isQuestItem and kept or false
				elseif Planner.SellMark(info.hyperlink, info.isBound, C_Container.GetContainerItemQuestInfo(bag, slot).isQuestItem) == "vendor" then
					list = marked
				else
					list = false
				end
				if listOf[itemID] == nil then
					order[#order + 1] = itemID
					firstLinks[itemID] = info.hyperlink
				end
				listOf[itemID] = list
			end
		end
	end
	for _, itemID in ipairs(order) do
		local list = listOf[itemID]
		if list then
			local count = C_Item.GetItemCount(itemID)
			list[#list + 1] = { itemID = itemID, link = firstLinks[itemID], count = count, copper = count * (select(11, C_Item.GetItemInfo(itemID)) or 0) }
		end
	end
	for _, list in ipairs({ marked, kept }) do
		table.sort(list, function(first, second)
			if first.copper ~= second.copper then return first.copper > second.copper end
			return first.itemID < second.itemID
		end)
	end
	markedCache = { version = markVersion, marked = marked, kept = kept }
	return marked, kept
end

-- At login, when every addon has loaded.
function Planner.HookSellMarks()
	if EUI_Bags and EUI_Bags.RegisterItemOverlayIcon then EUI_Bags.RegisterItemOverlayIcon("ForeverPlanner", Planner.Measured("hook:bags-slot", paintBagSlot)) end
	if EUI_Bags and EUI_Bags.SyncHeaderIcons then
		hooksecurefunc(EUI_Bags, "SyncHeaderIcons", placeMarksToggle)
		placeMarksToggle()
	end
	if AuctionatorGroupsViewItemMixin then hooksecurefunc(AuctionatorGroupsViewItemMixin, "SetItemInfo", Planner.Measured("hook:auctionator-item", paintAuctionatorItem)) end
	if AuctionatorGroupsViewMixin and Auctionator and Auctionator.Groups and Auctionator.Groups.Constants then
		hooksecurefunc(AuctionatorGroupsViewMixin, "UpdateCustomGroups", addSellGroup)
		hooksecurefunc(AuctionatorGroupsViewMixin, "UpdateFromExisting", measuredFillSellGroup)
		for _, functionName in ipairs({ "HideItemLink", "UnhideItemLink", "UnhideAll" }) do
			if Auctionator.Groups[functionName] then hooksecurefunc(Auctionator.Groups, functionName, onHiddenChanged) end
		end
	end
end

-- A button a refresh skipped while its host was hidden is painted when the host shows.
local function paintWhenShown(button, painted)
	staleButtons[button] = true
	local host = painted.host
	if hookedHosts[host] or not host.HookScript then return end
	hookedHosts[host] = true
	host:HookScript("OnShow", function()
		for staleButton in pairs(staleButtons) do
			local stalePainted = paintedItems[staleButton]
			if stalePainted and stalePainted.host == host then
				staleButtons[staleButton] = nil
				paint(staleButton, stalePainted)
			end
		end
	end)
end

-- After each burst of events (Planner.RequestRefresh). Off, it repaints only when the marks were on or a set changed,
-- and then only the set marks stay; on, it repaints only when a mark can have changed, and only the buttons that show.
local lastPaint = {}
local rebuildSellingView = Planner.Measured("marks:auctionator-rebuild", function(view) view:UpdateFromExisting() end)
function Planner.RefreshSellMarks()
	syncSetNames()
	if not areMarksShown() then
		local setsVersion = Planner.equipmentSetsVersion
		if lastPaint.isOn ~= false or lastPaint.setsVersion ~= setsVersion then
			staleButtons, lastPaint = {}, { isOn = false, setsVersion = setsVersion }
			for button, painted in pairs(paintedItems) do
				if painted.host:IsVisible() then paint(button, painted) else paintWhenShown(button, painted) end
			end
		end
		return
	end
	syncCaches()
	local isMerchantOpen, isAuctionHouseOpen = Planner.isMerchantOpen, Planner.isAuctionHouseOpen
	if lastPaint.markVersion ~= markVersion or lastPaint.isMerchantOpen ~= isMerchantOpen or lastPaint.isAuctionHouseOpen ~= isAuctionHouseOpen then
		local itemIDs = lastPaint.isOn and lastPaint.isMerchantOpen == isMerchantOpen and lastPaint.isAuctionHouseOpen == isAuctionHouseOpen
			and repaintItemIDs
		lastPaint = { isOn = true, markVersion = markVersion, isMerchantOpen = isMerchantOpen, isAuctionHouseOpen = isAuctionHouseOpen }
		for button, painted in pairs(paintedItems) do
			if itemIDs and painted.link and not painted.itemID then painted.itemID = tonumber(painted.link:match("item:(%d+)")) end
			if not itemIDs or itemIDs[painted.itemID] then
				if painted.host:IsVisible() then paint(button, painted) else paintWhenShown(button, painted) end
			end
		end
	end
	repaintItemIDs = {}
	if not (isAuctionHouseOpen and AuctionatorGroupsViewMixin and Auctionator and Auctionator.Groups and Auctionator.Groups.Constants) then return end
	hookSellingView()
	-- A rebuild releases every item button, so only a changed group rebuilds.
	local view = sellingView()
	local details = view and view.groupDetails and view.groupDetails[2]
	if details and details.name == sellGroupName and view:IsVisible() and select(3, sellGroupEntries(view)) ~= lastSellGroupKeys then
		rebuildSellingView(view)
	end
end
