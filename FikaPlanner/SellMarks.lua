-- One tag per bag item, always shown: "AH", "AH?" (no price yet), "V" or "DE" for what goes, a flask (a consumable you
-- use), a hammer (a profession needs it) or a lock (Keep) for what stays, two letters ("Be") for an equipment manager set. In EllesmereUI Bags
-- (EUI_Bags.RegisterItemOverlayIcon) and Auctionator's Selling tab (AuctionatorGroupsViewItemMixin:SetItemInfo); either
-- addon may be missing. Selling and the vendor list read the same answers. Rules: spec/auction.md.

local _, Planner = ...
local Style = Planner.Style

local markColors = { ah = "sellAuction", noPrice = "sellAuction", vendor = "sellVendorMark", de = "sellDisenchant", use = "tagConsumable", profession = "tagProfession", keep = "tagKeep", set = "green" }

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

-- The AH must pay at least this much more than a vendor (or a disenchant) for every copy that is for sale, or posting it
-- is not worth it.
local minimumAuctionGain = 1000
local sellGroupName = "Sell at AH"

-- Kept until what they read changes (syncCaches, keyed on planVersion, bagsVersion and markVersion). When only some
-- prices changed, only those marks go, and repaintItemIDs keeps them for the next refresh (nil: repaint all).
local neededReasons, neededSlots, hiddenReasons, markByLink = nil, nil, nil, {}
-- Soulbound gear that can be disenchanted: its mark is not in markByLink, so a disenchant change repaints it by id.
local boundGearIDs = {}
local markVersion, hiddenVersion = 0, 0
-- Moves with every item kept, hidden or taken back, for the Selling rows.
Planner.keepVersion = 0
local cacheKeys = {}
local repaintItemIDs
-- "wellFed", "drink" or "food" by item id, false for anything else; from the use text, so it never changes.
local foodKinds = {}

-- How many copies of an item the plans keep (Planner.KeptCounts), read once per sync. isSyncHeld: a repaint of every slot
-- syncs once, before the first. waitingItemIDs: items without a tag because their data still loads.
local keptCounts, keptNames, keptPlanNames, keptForCooldowns
local isSyncHeld = false
local waitingItemIDs = {}

local saleCount, countKept
local function syncCaches()
	if isSyncHeld then return end
	-- auctionCountsVersion: the AH margin and the never-listed markup of the Professions settings.
	-- keepVersion: an unlock changes what the plans keep.
	local isPlanChanged = cacheKeys.planVersion ~= Planner.planVersion or cacheKeys.professionNeedsVersion ~= Planner.professionNeedsVersion
		or cacheKeys.keepVersion ~= Planner.keepVersion
		or cacheKeys.auctionCountsVersion ~= FikaPlannerDB.auctionCountsVersion
	-- A set change bumps bagsVersion too. listedVersion: your auctions, which count with the bags (saleCount).
	local isStockChanged = isPlanChanged or cacheKeys.bagsVersion ~= Planner.bagsVersion or cacheKeys.listedVersion ~= Planner.sellingListedVersion
	if isStockChanged then
		neededReasons, neededSlots = nil, nil
		keptCounts, keptNames = countKept()
		cacheKeys.planVersion, cacheKeys.bagsVersion, cacheKeys.professionNeedsVersion = Planner.planVersion, Planner.bagsVersion, Planner.professionNeedsVersion
		cacheKeys.keepVersion = Planner.keepVersion
		cacheKeys.auctionCountsVersion, cacheKeys.listedVersion = FikaPlannerDB.auctionCountsVersion, Planner.sellingListedVersion
		syncSetNames()
	end
	local isPriceChanged = cacheKeys.priceVersion ~= Planner.priceVersion or cacheKeys.priceSearchCount ~= Planner.priceSearchCount
	if isStockChanged or isPriceChanged or cacheKeys.hiddenVersion ~= hiddenVersion then
		local changedItems = not isPlanChanged and cacheKeys.hiddenVersion == hiddenVersion
			and (isPriceChanged and Planner.PriceChangedItems(cacheKeys.priceVersion, cacheKeys.priceSearchCount) or not isPriceChanged and {})
		if changedItems then
			-- New bags: a mark holds while its count for sale is the same; one without a price is looked at again (a vendor may
			-- have shown that he sells it).
			for link, mark in pairs(markByLink) do
				if changedItems[mark.itemID] or isStockChanged and (mark.way == "noPrice" or mark.count ~= saleCount(mark.itemID, mark.copyName)) then
					markByLink[link] = nil
				end
			end
			if isStockChanged then
				repaintItemIDs = nil
			elseif repaintItemIDs then
				for itemID in pairs(changedItems) do repaintItemIDs[itemID] = true end
			end
		else
			markByLink, repaintItemIDs = {}, nil
		end
		markVersion = markVersion + 1
		cacheKeys.priceVersion, cacheKeys.priceSearchCount, cacheKeys.hiddenVersion = Planner.priceVersion, Planner.priceSearchCount, hiddenVersion
	end
	-- Item data arrived: the slots that waited for it get their tag.
	if cacheKeys.itemDataVersion ~= Planner.itemDataVersion then
		cacheKeys.itemDataVersion = Planner.itemDataVersion
		if next(waitingItemIDs) then
			if repaintItemIDs then
				for itemID in pairs(waitingItemIDs) do repaintItemIDs[itemID] = true end
			end
			waitingItemIDs, markVersion = {}, markVersion + 1
		end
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

-- The consumables of your level range with what you carry of them: item id to its carry row. Read once per plan and bags.
local carryRows = {}
local function readCarryRows()
	local key = Planner.planVersion .. ":" .. Planner.bagsVersion
	if carryRows.key ~= key then
		carryRows = { key = key, rows = Planner.CarryRowsNow(), byItemID = {} }
		for _, row in ipairs(carryRows.rows) do
			for _, rowItemID in ipairs(row.pick and row.pick.itemIDs or { row.camp.itemID }) do carryRows.byItemID[rowItemID] = row end
		end
	end
	return carryRows
end
function Planner.CarryRowOf(itemID)
	return readCarryRows().byItemID[itemID]
end

-- Planner.CarryRowsNow, read once per plan and bags: the mini planner's Vendor view reads it on every redraw.
function Planner.CachedCarryRowsNow()
	return readCarryRows().rows
end

-- Why the logged-in character's plans keep an item, every copy of it: item id to { kind, text }. kind "use": a
-- consumable of its level range (Planner.KeptConsumableIDs); "profession": a reagent; "keep": random-suffix gear of its current and later bands,
-- and the reagents (or kits) of its Gear enchant choices and Enchants view picks. Other gear and what its professions need
-- are a count (Planner.KeptCounts), here only the reagents of a route the Professions tab has not worked out yet.
-- isUnlockable: Alt-click unlocks it (Planner.SetUnlocked).
-- label: the short word under its icon in the Bags view.
local useReason = { kind = "use", text = "in your consumables", label = "Consumables" }
local gearReason = { kind = "keep", text = "in your gear plan", label = "Gear plan", isUnlockable = true }
local enchantReason = { kind = "keep", text = "for your enchants", label = "Enchants", isUnlockable = true }
local neverSoldReason = { kind = "keep", text = "never for sale", label = "Not for sale", isUnlockable = true }
local reagentReason = { kind = "keep", text = "a class reagent", label = "Reagent", isUnlockable = true }
-- The items of the plan's current and later gear bands: named picks, each slot's chosen option and the piece that makes it
-- done, what the player picked or added, and the pieces of the upgrade groups. counts: item id to how many copies stay in the bags, two when a band wears
-- two, less the ones you wear. suffixIDs: items you have a random-suffix copy of; every copy stays, since the count cannot
-- tell which suffix the plan wants. The costly part, so it is kept while your gear is the same: most bag changes bring no
-- gear.
local gearPlanCache = {}
local noGearNeeds = { counts = {}, suffixIDs = {} }
local function gearPlanNeeds(plan, planSettings)
	local bands = Planner.GearBands(plan.classFile, plan.specName)
	local groupItemIDs, groupsSavedAt = Planner.SimGroupItemIDs(plan)
	if not bands and not next(groupItemIDs) then return noGearNeeds end
	local ownership = Planner.CollectOwnership(plan)
	local parts = { Planner.planVersion, Planner.itemDataVersion, UnitGUID("player"), groupsSavedAt }
	for _, piece in ipairs(ownership.pieces) do parts[#parts + 1] = piece.status .. (piece.link or piece.itemID) end
	local key = table.concat(parts, ";")
	if gearPlanCache.key == key then return gearPlanCache.needs end
	local wanted = {}
	for _, band in ipairs(bands or {}) do
		if band.maxLevel >= plan.level then
			local slots, bandCounts = Planner.BandSlots(band, ownership), {}
			for _, item in ipairs(band.items) do
				local slot, slotItemIDs = slots[item], {}
				if not Planner.IsSuffixPick(item) then slotItemIDs[item.itemID] = true end
				if slot.chosen.kind ~= "any" then slotItemIDs[slot.chosen.itemID] = true end
				if slot.isDone and slot.shown.kind ~= "any" then slotItemIDs[slot.shown.itemID] = true end
				for itemID in pairs(slotItemIDs) do bandCounts[itemID] = (bandCounts[itemID] or 0) + 1 end
			end
			for itemID, count in pairs(bandCounts) do wanted[itemID] = math.max(wanted[itemID] or 0, count) end
		end
	end
	-- The gear you picked or added, also bought ahead for a later level: its item, whatever its suffix, one per row
	-- (Finger and Finger2).
	local pickedRows, pickedCounts = {}, {}
	local function pickIn(rowKey, itemID)
		pickedRows[rowKey] = pickedRows[rowKey] or {}
		if not pickedRows[rowKey][itemID] then
			pickedRows[rowKey][itemID], pickedCounts[itemID] = true, (pickedCounts[itemID] or 0) + 1
		end
	end
	for rowKey, rowTicks in pairs(planSettings.gearTicks or {}) do
		for entryKey, isTicked in pairs(rowTicks) do
			local itemID = isTicked and tonumber(entryKey:match("^item:(%d+)$") or entryKey:match("^listing:(%d+):"))
			if itemID then pickIn(rowKey, itemID) end
		end
	end
	for rowKey, added in pairs(planSettings.gearAdded or {}) do
		for itemID in pairs(added) do pickIn(rowKey, itemID) end
	end
	for itemID, count in pairs(pickedCounts) do wanted[itemID] = math.max(wanted[itemID] or 0, count) end
	for itemID in pairs(groupItemIDs) do wanted[itemID] = math.max(wanted[itemID] or 0, 1) end
	local needs = { counts = {}, suffixIDs = {} }
	for _, piece in ipairs(ownership.pieces) do
		if wanted[piece.itemID] and piece.link and Planner.IsSuffixLink(piece.link, piece.itemID) then needs.suffixIDs[piece.itemID] = true end
	end
	for itemID, count in pairs(wanted) do
		local inBags = count - (ownership.equippedCounts[itemID] or 0)
		if inBags > 0 and not needs.suffixIDs[itemID] then needs.counts[itemID] = inBags end
	end
	gearPlanCache = { key = key, needs = needs }
	return needs
end

-- How many copies of an item the logged-in character's plans keep in the bags, and for what ("Cooking and Gear plan"):
-- what its professions still take (Planner.SellingProfessionNeeds), its gear plan's pieces and the reagents for the
-- account's cooldowns (CooldownSupply.lua). The rest is for sale.
function countKept()
	local plan = Planner.ResolvePlan(true)
	local gearCounts = gearPlanNeeds(plan, Planner.PlanSettings(plan.characterGUID)).counts
	local needs, needNames = Planner.SellingProfessionNeeds()
	local counts, names, unlocked = {}, {}, Planner.UnlockedIDs()
	for itemID, count in pairs(needs) do counts[itemID], names[itemID] = count, needNames[itemID] end
	for itemID, count in pairs(gearCounts) do
		if not unlocked[itemID] then
			counts[itemID] = (counts[itemID] or 0) + count
			names[itemID] = (names[itemID] and names[itemID] .. " and " or "") .. gearReason.label
		end
	end
	keptPlanNames = {}
	for itemID in pairs(counts) do
		local isGear = gearCounts[itemID] and not unlocked[itemID]
		keptPlanNames[itemID] = needs[itemID] and isGear and "Professions and gear plans" or isGear and "gear plan" or "Professions plan"
	end
	keptForCooldowns = {}
	for itemID, count in pairs(Planner.CooldownNeeds(UnitGUID("player"))) do
		if not unlocked[itemID] then
			counts[itemID], keptForCooldowns[itemID] = (counts[itemID] or 0) + count, true
			names[itemID] = names[itemID] or "Cooldowns"
			keptPlanNames[itemID] = keptPlanNames[itemID] and keptPlanNames[itemID] .. " and cooldowns" or "cooldowns"
		end
	end
	return counts, names
end
function Planner.KeptCounts()
	syncCaches()
	return keptCounts, keptNames
end
-- "Cooking needs 5", "6 for cooldowns", "Tailoring needs 11, also for cooldowns".
function Planner.KeptNeedText(itemID)
	syncCaches()
	local name = keptNames[itemID]
	if not name then return nil end
	if not keptForCooldowns[itemID] then return name .. " needs " .. keptCounts[itemID] end
	return keptPlanNames[itemID] == "cooldowns" and keptCounts[itemID] .. " for cooldowns" or name .. " needs " .. keptCounts[itemID] .. ", also for cooldowns"
end
-- "gear plan", "Professions plan and cooldowns"; "plans" for an item no plan keeps.
function Planner.KeptPlanName(itemID)
	syncCaches()
	return keptPlanNames[itemID] or "plans"
end

local buildNeededReasons = Planner.Measured("marks:needed-items", function()
	local needed = {}
	neededReasons = needed
	local plan = Planner.ResolvePlan(true)
	local needsByRoute = Planner.ProfessionNeeds(UnitGUID("player")).byRoute
	for _, profession in ipairs(plan.professions) do
		local route = profession.routeKey and Planner.routes[profession.routeKey]
		local stepIndex = route and not needsByRoute[route.name] and Planner.FindStepIndex(route, profession.rank)
		if stepIndex then
			local reason = { kind = "profession", text = profession.name .. " needs it", label = profession.name, isUnlockable = true }
			for index = stepIndex, #route.steps do
				for _, reagent in ipairs(route.steps[index].reagents) do needed[reagent.itemID] = reason end
			end
		end
	end
	-- A choice or listing the player made for the gear plan: its enchants first, then the pieces.
	local planSettings = Planner.PlanSettings(plan.characterGUID)
	-- A Gear enchant choice is a spell id, or "kit:<item id>" (the kit is what you buy).
	local chosenSpellIDs = {}
	for _, choice in pairs(planSettings.gearEnchants or {}) do
		local kitID = tonumber(tostring(choice):match("^kit:(%d+)$"))
		if kitID then needed[kitID] = enchantReason else chosenSpellIDs[choice] = true end
	end
	if next(chosenSpellIDs) then
		for _, enchant in pairs(Planner.gearEnchants or {}) do
			if chosenSpellIDs[enchant.spellID] then
				for _, reagent in ipairs(enchant.reagents) do needed[reagent.itemID] = enchantReason end
			end
		end
	end
	-- Only a character with picks builds the enchant entries.
	if planSettings.enchantShopPicks then
		for _, pick in ipairs(Planner.EnchantPicks(planSettings)) do
			for _, reagent in ipairs(pick.entry.option.reagents) do needed[reagent.itemID] = enchantReason end
		end
	end
	for itemID in pairs(gearPlanNeeds(plan, planSettings).suffixIDs) do needed[itemID] = gearReason end
	for itemID in pairs(Planner.neverSoldIDs) do needed[itemID] = neverSoldReason end
	local consumablePlan = Planner.ConsumablePlan(plan.classFile, plan.specName)
	if consumablePlan then
		local kept = Planner.KeptConsumableIDs(consumablePlan, plan.level, Planner.MainHandWeaponKind(plan), Planner.CarryChanges(plan.classFile),
			plan.character and plan.character.professions or Planner.ReadProfessions())
		for itemID in pairs(kept) do needed[itemID] = useReason end
	end
	-- A profession needs some of what an enchant or a class keeps: the hammer, and the hover names both.
	local professionNeeds, professionNames = Planner.SellingProfessionNeeds()
	for itemID, count in pairs(professionNeeds) do
		local isForEnchant = needed[itemID] == enchantReason
		if isForEnchant or not needed[itemID] and Planner.IsUnnamedReagent(itemID) then
			needed[itemID] = { kind = "profession", label = professionNames[itemID], isUnlockable = true,
				text = professionNames[itemID] .. " needs " .. count .. (isForEnchant and ", also for your enchants" or "") }
		end
	end
	for itemID in pairs(Planner.UnlockedIDs()) do
		if needed[itemID] and needed[itemID].isUnlockable then needed[itemID] = nil end
	end
end)

-- Items marked Keep are never sold on this character: item id to { kind, text, label, isOwn (Alt-click takes it back) }.
-- Auctionator's own Hide is no reason: it only tidies Auctionator's list.
local ownKeepReason = { kind = "keep", text = "marked by you", label = "By you", isOwn = true }
local function hiddenItemReasons()
	if hiddenReasons then return hiddenReasons end
	hiddenReasons = {}
	for itemID in pairs(Planner.NeverSellIDs()) do hiddenReasons[itemID] = ownKeepReason end
	return hiddenReasons
end

-- Why no copy of an item is for sale: { kind = "keep", "profession" or "use", text, isOwn }, or nil. A reason in a set names the set.
local setReasons = {}
local function keepReason(itemID)
	local own = hiddenItemReasons()[itemID]
	if own then return own end
	local setNames = setNamesByItemID[itemID]
	if setNames then
		local name = setNames[1]
		setReasons[name] = setReasons[name] or { kind = "keep", text = "in your " .. name .. " set", label = name }
		return setReasons[name]
	end
	if not neededReasons then buildNeededReasons() end
	return neededReasons[itemID] or Planner.IsUnnamedReagent(itemID) and not Planner.UnlockedIDs()[itemID] and reagentReason or nil
end
function Planner.KeepReason(itemID)
	syncCaches()
	return keepReason(itemID)
end

local function isCarried(bag) return bag >= 0 and bag <= NUM_BAG_SLOTS + 1 end

-- How much of this stack stays for a plan: "all", "part" (it holds more than what is still needed, the rest is for sale)
-- or nil. A soulbound copy stays first, then the smallest stacks, so of 6 and 20 with 6 needed the 20 goes. bag nil: the
-- item as a whole.
local function neededPart(itemID, bag, slot)
	local need = keptCounts[itemID]
	if not need then return nil end
	local count = Planner.CountBagItems()[itemID] or 0
	if bag and not isCarried(bag) then return need > count and "all" or nil end
	if need >= count then return "all" end
	if not bag then return "part" end
	if not neededSlots then
		neededSlots = {}
		local stacks, counts, needs = {}, Planner.CountBagItems(), keptCounts
		for bagIndex = 0, NUM_BAG_SLOTS + 1 do
			for slotIndex = 1, C_Container.GetContainerNumSlots(bagIndex) do
				local info = C_Container.GetContainerItemInfo(bagIndex, slotIndex)
				if info and needs[info.itemID] and needs[info.itemID] < (counts[info.itemID] or 0) then
					stacks[#stacks + 1] = { key = bagIndex * 1000 + slotIndex, itemID = info.itemID, count = info.stackCount, isBound = info.isBound == true }
				end
			end
		end
		table.sort(stacks, function(first, second)
			if first.isBound ~= second.isBound then return first.isBound end
			if first.count ~= second.count then return first.count < second.count end
			return first.key < second.key
		end)
		local left = {}
		for _, stack in ipairs(stacks) do
			local rest = left[stack.itemID] or needs[stack.itemID]
			if rest > 0 then neededSlots[stack.key] = stack.count <= rest and "all" or "part" end
			left[stack.itemID] = math.max(0, rest - stack.count)
		end
	end
	return neededSlots[bag * 1000 + slot]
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

-- Moves whenever any sell mark can have changed (prices, plan, bags, hidden and kept items).
function Planner.SellMarkVersion()
	syncCaches()
	return markVersion
end

-- How many copies the AH rule weighs: every copy in the bags that is for sale (not one stack), plus the ones you have at
-- AH, so a post changes no answer. With none for sale in the bags, the bank's.
function saleCount(itemID, copyName)
	local listed, count, boundCount = Planner.SellingListedCount(itemID, copyName), nil, nil
	if copyName then
		count, boundCount = Planner.BagCopyCounts(itemID, copyName)
		return math.max(1, count - boundCount + listed)
	end
	local need = keptCounts[itemID] or 0
	count, boundCount = Planner.CountBagItems()[itemID] or 0, Planner.CountBoundBagItems()[itemID] or 0
	-- Soulbound copies stay for a plan first.
	local free = count - math.max(need, boundCount)
	if free <= 0 then free = C_Item.GetItemCount(itemID, true) - math.max(need, boundCount) end
	return math.max(1, math.max(0, free) + listed)
end

-- The one rule for where a copy that is not soulbound sells, by its price: "ah", "noPrice" (AH, once it has a price),
-- "vendor", "de", or nil when nobody buys it. AH when it pays the margin over the rest way (Planner.SellWay) and
-- minimumAuctionGain more for all copies. Without a price: a gray item, food and what a vendor sells go to a vendor, gear
-- to disenchant when that is its rest way, all else to AH, so it gets checked. copyName: a random-suffix copy. Also the
-- AH price after the cut, the rest value and way, the count, and whether the price is a craft's never-listed guess.
function Planner.BagSellWay(itemID, copyName)
	syncCaches()
	local count = saleCount(itemID, copyName)
	local _, _, auctionNet, vendorPrice, isGuess, restValue, restWay = Planner.SaleValue(itemID, Planner.SellingCraftCost(itemID), nil, copyName)
	local way
	if vendorPrice and select(3, C_Item.GetItemInfo(itemID)) == 0 then
		way = "vendor"
	elseif restWay == "de" and (isGuess or not auctionNet) and not (copyName and not Planner.IsSuffixSearched(itemID)) then
		way = "de"
	elseif not auctionNet then
		local isVendorItem = restValue and restWay == "vendor" and (foodKind(itemID) or Planner.IsVendorSold(itemID))
		way = isVendorItem and "vendor" or restValue and "noPrice" or nil
	elseif Planner.SellWay(auctionNet, restValue, nil, restWay) == "ah" and (not restValue or (auctionNet - restValue) * count >= minimumAuctionGain) then
		way = "ah"
	else
		way = restWay
	end
	return way, auctionNet, restValue, restWay, count, isGuess
end

-- Where a bag copy sells: "ah", "noPrice" (AH, no price yet), "vendor" or "de"; nil for a quest item, one that stays
-- (Planner.KeepReason) and one nobody buys. Then the AH price, and what AH brings more than the rest way for all copies.
-- Your own pick in Selling comes before the rule; a soulbound copy always goes the rest way.
local function sellMark(itemLink, itemID, isBound)
	local known = not isBound and markByLink[itemLink]
	if known then return known.way or nil, known.auctionPrice, known.gain end
	local name, _, _, _, _, _, _, _, _, _, sellPrice, _, _, bindType = C_Item.GetItemInfo(itemLink)
	if not name then
		waitingItemIDs[itemID] = true
		Planner.RequestItemData(itemID)
		return nil
	end
	-- Bind type 1 binds on pickup, 4 is a quest item: the AH cannot sell either.
	local isSoulbound = isBound or bindType == 1 or bindType == 4
	if isSoulbound then
		local restValue, restWay, disenchantBand = Planner.RestWay(itemID, (sellPrice or 0) > 0 and sellPrice or nil, true)
		if disenchantBand then boundGearIDs[itemID] = true end
		return restValue and restWay or nil
	end
	local copyName = Planner.IsSuffixLink(itemLink, itemID) and Planner.LinkName(itemLink) or nil
	local way, auctionNet, restValue, _, count = Planner.BagSellWay(itemID, copyName)
	local ownWay = Planner.SellingOwnWay(itemID)
	if ownWay == "ah" then way = auctionNet and "ah" or "noPrice" elseif ownWay then way = ownWay end
	local mark = { way = way or false, auctionPrice = auctionNet and math.floor(auctionNet / (1 - Planner.auctionCut) + 0.5),
		gain = auctionNet and math.floor((auctionNet - (restValue or 0)) * count), itemID = itemID, count = count, copyName = copyName,
		isDisenchantable = select(2, Planner.DisenchantValue(itemID)) ~= nil }
	markByLink[itemLink] = mark
	return mark.way or nil, mark.auctionPrice, mark.gain
end
function Planner.SellMark(itemLink, isBound, isQuestItem)
	syncCaches()
	local itemID = tonumber(itemLink:match("item:(%d+)"))
	if isQuestItem or not itemID or keepReason(itemID) then return nil end
	return sellMark(itemLink, itemID, isBound)
end

-- The tag of a bag slot's copy: "ah", "noPrice", "vendor", "de", "use" (a consumable you use), "profession" (a
-- profession needs it), "keep", or nil, then SellMark's price and gain. A stack a plan needs only part of stays: sold by
-- hand it would all go. Without bag and slot, of the item as a whole.
local function countedTag(itemID)
	return Planner.SellingProfessionNeeds()[itemID] and "profession" or "keep"
end
local function tagOf(isSurplusForSale, itemLink, isBound, isQuestItem, bag, slot)
	local itemID = tonumber(itemLink:match("item:(%d+)"))
	if isQuestItem or not itemID then return nil end
	syncCaches()
	local reason = keepReason(itemID)
	if reason then return reason.kind end
	local part = neededPart(itemID, bag, slot)
	if part == "all" or part and not isSurplusForSale then return countedTag(itemID) end
	return sellMark(itemLink, itemID, isBound)
end
function Planner.BagTag(itemLink, isBound, isQuestItem, bag, slot)
	return tagOf(false, itemLink, isBound, isQuestItem, bag, slot)
end
-- The same, but a stack a plan needs part of has the tag of its surplus: for what sells by count (Selling, the vendor
-- window) and so leaves the needed copies.
function Planner.SurplusTag(itemLink, isBound, isQuestItem, bag, slot)
	return tagOf(true, itemLink, isBound, isQuestItem, bag, slot)
end

local tagLabels = { ah = "AH", noPrice = "AH?", vendor = "V", de = "DE" }
-- A tag's color name in Style.color, for its hover line.
function Planner.TagColorName(kind)
	return markColors[kind]
end
local tagGlyphs = { use = "flask", profession = "mallet", keep = "lock" }
-- The tags of what a plan or you keep: never for sale, and Alt-click unlocks it.
local keptKinds = { profession = true, keep = true }
function Planner.IsKeptTag(kind)
	return keptKinds[kind] == true
end
-- Why a copy stays, for its hover: "Tailoring needs 6", "Keep: for your enchants".
function Planner.KeptText(kind, text)
	return kind == "keep" and "Keep: " .. text or text
end

----------------------------------------------------------------------------------------------------
-- The marks. Painted buttons are kept with their item, so a refresh repaints only them, not the whole bag.
----------------------------------------------------------------------------------------------------
local marks, paintedItems = {}, {}
-- Buttons a refresh skipped while hidden: repainted when their host shows.
local staleButtons, hookedHosts = {}, {}
-- A slot was painted in a fight: the refresh when it ends paints it.
local isPaintDue = false

local function setMarkShown(mark, isShown)
	if mark.isShown == isShown then return end
	mark.isShown = isShown
	mark.outline:SetShown(isShown)
	mark.fill:SetShown(isShown)
	mark.label:SetShown(isShown and not tagGlyphs[mark.kind])
	if mark.glyph then mark.glyph:SetShown(isShown and tagGlyphs[mark.kind] ~= nil) end
	for _, side in ipairs(mark.frame) do side:SetShown(isShown and mark.kind == "vendor") end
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

-- Draws a tag (Planner.BagTag's kinds, "set" with its letters as setLabel, nil for none) on host, top right or bottom
-- right. The Selling tab's bag tray and rows keep theirs in their own store.
local trayMarks = {}
function Planner.DrawSellMark(button, host, kind, isBottomRight, isTray, setLabel)
	local store = isTray and trayMarks or marks
	if not kind then
		if store[button] then setMarkShown(store[button], false) end
		return
	end
	local mark = markFor(button, host, store)
	local label = setLabel or tagLabels[kind] or ""
	if mark.kind ~= kind or mark.text ~= label or mark.isBottomRight ~= isBottomRight then
		mark.text, mark.isBottomRight, mark.kind = label, isBottomRight, kind
		-- Every mark is 12 px high, 1 px in from the corner, so it covers little of the icon: 10 px bold text, or an 8 px
		-- glyph on a 14 px wide tag, so its color shows around the dark glyph also on a dark icon.
		mark.label:SetFontObject(Style.FontObject(10, true))
		mark.label:SetText(label)
		if tagGlyphs[kind] then
			if not mark.glyph then
				mark.glyph = Style.Glyph(host, tagGlyphs[kind], 8, "ink", "OVERLAY")
				mark.glyph:SetDrawLayer("OVERLAY", 7)
				mark.glyph:SetPoint("CENTER", mark.fill, "CENTER")
			end
			Style.SetGlyph(mark.glyph, tagGlyphs[kind], "ink")
		end
		local rgb = Style.color[markColors[kind]]
		mark.fill:SetColorTexture(rgb[1], rgb[2], rgb[3], 1)
		mark.outline:SetSize(tagGlyphs[kind] and 14 or math.max(12, math.ceil(mark.label:GetStringWidth()) + 4), 12)
		mark.outline:ClearAllPoints()
		local inset = 1
		if isBottomRight then
			mark.outline:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -inset, inset)
		else
			mark.outline:SetPoint("TOPRIGHT", host, "TOPRIGHT", -inset, -inset)
		end
		-- Drawn again below: another kind shows other parts.
		mark.isShown = nil
	end
	setMarkShown(mark, true)
end

-- Gear shows its item level top left and BoE bottom left in Bags, and never a stack count: its mark goes bottom right.
local function isGear(itemLink)
	local classID = select(6, C_Item.GetItemInfoInstant(tonumber(itemLink:match("item:(%d+)"))))
	return classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor
end

----------------------------------------------------------------------------------------------------
-- The light of the Enchants view's Bags button and of the list at a trade: a gold frame on the bag slots of the items, the other items dimmed.
----------------------------------------------------------------------------------------------------
local litItemIDs
local lightByButton = {}
local function createLight(host)
	local light = CreateFrame("Frame", nil, host)
	light:SetAllPoints(host)
	light:SetFrameLevel(host:GetFrameLevel() + 2)
	light.dim = Style.Fill(light, "OVERLAY", "ink", 0.7)
	light.dim:SetAllPoints(light)
	light.frame = {}
	for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
		local edge = Style.Fill(light, "OVERLAY", "gold", 1)
		local isLevel = side == "TOP" or side == "BOTTOM"
		edge:SetPoint(isLevel and side .. "LEFT" or "TOP" .. side)
		edge:SetPoint(isLevel and side .. "RIGHT" or "BOTTOM" .. side)
		if isLevel then edge:SetHeight(3) else edge:SetWidth(3) end
		light.frame[#light.frame + 1] = edge
	end
	return light
end
local function showLight(button, painted)
	local isItemInBags = litItemIDs ~= nil and painted.link ~= nil and painted.bag ~= nil and isCarried(painted.bag)
	local light = lightByButton[button]
	if not isItemInBags then
		if light then light:Hide() end
		return
	end
	if not light then
		light = createLight(painted.host)
		lightByButton[button] = light
	end
	local isLit = litItemIDs[tonumber(painted.link:match("item:(%d+)"))] == true
	light.isLit = isLit
	light.dim:SetShown(not isLit)
	for _, edge in ipairs(light.frame) do edge:SetShown(isLit) end
	light:Show()
end
function Planner.CanLightBagItems()
	return EUI_Bags ~= nil and EUI_Bags.RegisterItemOverlayIcon ~= nil
end
-- owner: "trade" (the list beside the trade window, which goes first) or "enchants" (the Enchants view). itemIDs: item id to
-- true; nil turns that owner's light off. Stays on for what the bags draw later.
local litItemIDsByOwner = {}
function Planner.LightBagItems(owner, itemIDs)
	litItemIDsByOwner[owner] = itemIDs
	local shownItemIDs = litItemIDsByOwner.trade or litItemIDsByOwner.enchants
	if shownItemIDs == litItemIDs then return end
	litItemIDs = shownItemIDs
	for button, painted in pairs(paintedItems) do showLight(button, painted) end
end

-- painted: { host, link, isBound, bag, slot, isQuestItem, isBottomRight }, one table per button; link nil for an empty
-- slot. A bag slot's quest flag and gear place are read once. An item in an equipment manager set shows its letters.
local clickHooked, onSlotClick = {}, nil
local function paint(button, painted)
	-- A bag slot takes the Alt-click. Here, not where the bags paint: that can be in a fight.
	if painted.bag and not clickHooked[button] and button.HookScript then
		clickHooked[button] = true
		button:HookScript("PostClick", onSlotClick)
	end
	local kind, setLabel
	if painted.link then
		if not painted.itemID then painted.itemID = tonumber(painted.link:match("item:(%d+)")) end
		if painted.isQuestItem == nil then
			painted.isQuestItem = painted.bag ~= nil and C_Container.GetContainerItemQuestInfo(painted.bag, painted.slot).isQuestItem or false
		end
		kind = Planner.BagTag(painted.link, painted.isBound, painted.isQuestItem, painted.bag, painted.slot)
		local setNames = hasSetItems and setNamesByItemID[painted.itemID]
		if setNames and not painted.isQuestItem then
			setNames.label = setNames.label or Planner.EquipmentSetLabel(setNames[1])
			if setNames.label then kind, setLabel = "set", setNames.label end
		end
	end
	if kind and painted.isBottomRight == nil then painted.isBottomRight = painted.bag ~= nil and isGear(painted.link) end
	painted.shownLink = painted.link
	Planner.DrawSellMark(button, painted.host, kind, painted.isBottomRight, false, setLabel)
	if litItemIDs or lightByButton[button] then showLight(button, painted) end
end

----------------------------------------------------------------------------------------------------
-- The bag slot's own hover line and its Alt-click.
----------------------------------------------------------------------------------------------------
-- What Alt-right-click does on a copy with this tag: "set" makes the item a vendor item (your own Vendor pick, as in
-- Selling), "undo" takes that pick back; nil when a vendor does not buy it, it is soulbound (it goes its rest way
-- anyway) or it stays.
local function vendorToggle(kind, itemID, itemLink, isBound)
	if kind ~= "ah" and kind ~= "noPrice" and kind ~= "de" and kind ~= "vendor" then return nil end
	local bindType = select(14, C_Item.GetItemInfo(itemLink))
	if isBound or bindType == 1 or bindType == 4 then return nil end
	if kind == "vendor" then return Planner.SellingOwnWay(itemID) == "vendor" and "undo" or nil end
	return (Planner.VendorSellPrice(itemID) or 0) > 0 and "set" or nil
end
local vendorHints = { set = "Alt-right-click: sell to a vendor", undo = "Alt-right-click: undo vendor" }

-- What a tag means for this copy, in a line, and what Alt-click and Alt-right-click do with it: "Cooking needs 3", "Consumable: 9 of
-- 10", "AH pays 0.33g for 7, a vendor 0.0007g". nil without a tag.
-- isSurplus: of the copies for sale (Planner.SurplusTag).
function Planner.TagTexts(itemLink, isBound, isQuestItem, bag, slot, isSurplus)
	local kind = tagOf(isSurplus, itemLink, isBound, isQuestItem, bag, slot)
	if not kind then return nil end
	local itemID = tonumber(itemLink:match("item:(%d+)"))
	local reason = Planner.KeepReason(itemID)
	if kind == "use" then
		local row = Planner.CarryRowOf(itemID)
		return kind, "Consumable: " .. (row and (row.have .. " of " .. row.need) or reason.text)
	end
	if reason then return kind, Planner.KeptText(kind, reason.text), (reason.isOwn or reason.isUnlockable) and "Alt-click: unlock" or nil end
	local needs, needText = Planner.KeptCounts(), Planner.KeptNeedText(itemID)
	if keptKinds[kind] then
		local spare = neededPart(itemID, bag, slot) == "part" and ". " .. (Planner.CountBagItems()[itemID] - needs[itemID]) .. " to spare" or ""
		return kind, Planner.KeptText(kind, needText .. spare), "Alt-click: unlock"
	end
	local copyName = Planner.IsSuffixLink(itemLink, itemID) and Planner.LinkName(itemLink) or nil
	local _, auctionNet, restValue, restWay, count = Planner.BagSellWay(itemID, copyName)
	local vendorPrice = Planner.VendorSellPrice(itemID)
	local bindType = select(14, C_Item.GetItemInfo(itemLink))
	local isSoulbound = isBound or bindType == 1 or bindType == 4
	local forCount = count > 1 and (" for " .. count) or ""
	local auctionText = auctionNet and not isSoulbound and Style.GoldText(auctionNet * count, "plain")
	local text
	if kind == "noPrice" then
		text = "AH: no price yet"
	elseif kind == "de" then
		text = "Disenchant: " .. Style.GoldText((Planner.DisenchantValue(itemID)) or 0, "plain") .. " each"
	elseif kind == "ah" then
		text = "AH pays " .. auctionText .. forCount .. (restValue and ((restWay == "de" and ", disenchant " or ", a vendor ") .. Style.GoldText(restValue * count, "plain")) or "")
	elseif isSoulbound then
		text = "Vendor pays " .. Style.GoldText(vendorPrice, "plain") .. " each"
	else
		text = "Vendor pays " .. Style.GoldText(vendorPrice * count, "plain") .. forCount .. (auctionText and (", AH " .. auctionText) or "")
	end
	if needText then text = text .. ". " .. needText end
	if Planner.UnlockedIDs()[itemID] then text = text .. ". Unlocked by you" end
	return kind, text, "Alt-click: keep", vendorHints[vendorToggle(kind, itemID, itemLink, isBound)]
end

local function addTagLine(tooltip)
	if tooltip ~= GameTooltip or InCombatLockdown() then return end
	local owner = tooltip:GetOwner()
	local painted = owner and paintedItems[owner]
	if not (painted and painted.link) then return end
	local kind, text, hint, vendorHint = Planner.TagTexts(painted.link, painted.isBound, painted.isQuestItem, painted.bag, painted.slot)
	if not kind then return end
	local rgb, dim = Style.color[markColors[kind]], Style.color.textDim
	tooltip:AddLine(text, rgb[1], rgb[2], rgb[3], true)
	-- Only a bag slot takes the Alt-clicks.
	if hint and painted.bag then tooltip:AddLine(hint, dim[1], dim[2], dim[3]) end
	if vendorHint and painted.bag then tooltip:AddLine(vendorHint, dim[1], dim[2], dim[3]) end
end

-- Alt-click on a bag slot: a lock or a hammer unlocks, a sell tag locks (Keep, or the plan's lock again on an unlocked item). A
-- consumable, an item in a set, a quest item and one with no tag do nothing. Alt-right-click
-- makes a sell tag V and back (vendorToggle). With Alt held the game's own right-click does nothing.
function onSlotClick(button, mouseButton)
	local isRight = mouseButton == "RightButton"
	if not (isRight or mouseButton == "LeftButton") or not IsAltKeyDown() or IsShiftKeyDown() or IsControlKeyDown() or InCombatLockdown()
		or CursorHasItem() then
		return
	end
	local painted = paintedItems[button]
	if not (painted and painted.link and painted.itemID) then return end
	local itemID = painted.itemID
	local kind = Planner.BagTag(painted.link, painted.isBound, painted.isQuestItem, painted.bag, painted.slot)
	if not kind then return end
	local reason = Planner.KeepReason(itemID)
	if isRight then
		local toggle = vendorToggle(kind, itemID, painted.link, painted.isBound)
		if not toggle then return end
		Planner.SetSellingWay(itemID, toggle == "set" and "vendor" or nil)
	elseif kind == "keep" and reason and reason.isOwn then
		Planner.SetKept(itemID, false)
	elseif keptKinds[kind] and (not reason or reason.isUnlockable) then
		Planner.SetUnlocked(itemID, true)
	elseif keptKinds[kind] or kind == "use" then
		return
	elseif Planner.UnlockedIDs()[itemID] then
		Planner.SetUnlocked(itemID, false)
		-- No plan keeps any copy any more: Keep it. By the item, not this slot: a spare stack of a profession's reagent is
		-- for sale while the plan still keeps the rest.
		if not Planner.KeepReason(itemID) and not Planner.KeptCounts()[itemID] then Planner.SetKept(itemID, true) end
	else
		Planner.SetKept(itemID, true)
	end
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	Planner.RefreshSellMarks()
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
	-- Nothing is worked out in a fight: a slot whose item changed shows no tag until it ends.
	if InCombatLockdown() then
		if painted.shownLink ~= painted.link then
			Planner.DrawSellMark(button, painted.host, nil)
			if lightByButton[button] then lightByButton[button]:Hide() end
		end
		staleButtons[button], isPaintDue = true, true
		Planner.RequestRefresh("marks")
		return
	end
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
-- Not an item a plan keeps some of (its tag is the plan's): Auctionator would post those copies too.
local function auctionGain(info)
	local kind, _, gain = Planner.BagTag(info.itemLink, false, false)
	if kind ~= "ah" then return nil end
	return kind, gain
end
local function isSameEntries(view, rawItems)
	if not (cachedEntries.rawItems == rawItems and cachedEntries.itemCount == #rawItems and cachedEntries.hiddenItems == view.hiddenItems) then
		return false
	end
	if cachedEntries.markVersion == markVersion then return true end
	if cachedEntries.planVersion ~= Planner.planVersion or cachedEntries.bagsVersion ~= Planner.bagsVersion
		or cachedEntries.needsVersion ~= Planner.professionNeedsVersion or cachedEntries.hiddenVersion ~= hiddenVersion or cachedEntries.disenchantVersion ~= Planner.DisenchantVersion() then
		return false
	end
	local changedItems = Planner.PriceChangedItems(cachedEntries.priceVersion, cachedEntries.priceSearchCount)
	if not changedItems then return false end
	for itemID in pairs(changedItems) do
		for _, info in ipairs(cachedEntries.infosByItemID[itemID] or {}) do
			local way, gain = auctionGain(info)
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
			local way, gain = auctionGain(info)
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
		planVersion = Planner.planVersion, needsVersion = Planner.professionNeedsVersion, bagsVersion = Planner.bagsVersion, hiddenVersion = hiddenVersion, priceVersion = Planner.priceVersion,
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

-- Auctionator hid or unhid an item in its Selling tab: only the Sell at AH group there follows it.
local function onHiddenChanged()
	cachedEntries = {}
	Planner.RequestRefresh("marks")
end

-- The player kept or hid an item, stopped keeping it, or picked its way: its mark changes at the next refresh.
function Planner.SellMarksKeepChanged()
	hiddenReasons, hiddenVersion = nil, hiddenVersion + 1
	Planner.keepVersion = Planner.keepVersion + 1
end

-- The bag stacks that go to a vendor (Planner.SurplusTag), gray ones too, one entry per item, a random-suffix copy its own: { key,
-- itemID, link, quality, count, copper, isGear (green or better armor or weapon), slots = { { bag, slot } } (soulbound
-- ones first, the stack to split last) }, most gold first. count leaves what a plan still needs: of a stack that holds more
-- than that only the surplus. Read once per mark version.
local vendorCache = {}
function Planner.VendorItems()
	syncCaches()
	if vendorCache.version == markVersion then return vendorCache.items end
	local byKey = {}
	for bag = 0, NUM_BAG_SLOTS + 1 do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.hyperlink
				and Planner.SurplusTag(info.hyperlink, info.isBound, C_Container.GetContainerItemQuestInfo(bag, slot).isQuestItem, bag, slot) == "vendor" then
				local isSuffix = Planner.IsSuffixLink(info.hyperlink, info.itemID)
				local key = isSuffix and (info.itemID .. ":" .. Planner.LinkName(info.hyperlink)) or info.itemID
				local item = byKey[key]
				if not item then
					local _, _, quality, _, _, _, _, _, _, _, sellPrice = C_Item.GetItemInfo(info.itemID)
					-- The game can drop a loaded item from its cache: ask again, the window shows it when it loads.
					if not sellPrice then
						waitingItemIDs[info.itemID] = true
						Planner.RequestItemData(info.itemID)
					end
					quality = quality or info.quality or 1
					item = { key = key, itemID = info.itemID, link = info.hyperlink, quality = quality, price = sellPrice or 0, count = 0, slots = {},
						isGear = quality >= 2 and isGear(info.hyperlink), isSuffix = isSuffix }
					byKey[key] = item
				end
				item.count = item.count + (info.stackCount or 1)
				item.slots[#item.slots + 1] = { bag = bag, slot = slot, isBound = info.isBound == true, isPart = neededPart(info.itemID, bag, slot) == "part" }
			end
		end
	end
	local result = {}
	for _, item in pairs(byKey) do
		if not item.isSuffix then item.count = math.min(item.count, (Planner.CountBagItems()[item.itemID] or 0) - (keptCounts[item.itemID] or 0)) end
		item.copper = item.count * item.price
		if item.count > 0 and item.price > 0 then
			table.sort(item.slots, function(first, second)
				-- The stack a plan needs part of is the one that is split: last.
				if first.isPart ~= second.isPart then return second.isPart end
				if first.isBound ~= second.isBound then return first.isBound end
				if first.bag ~= second.bag then return first.bag < second.bag end
				return first.slot < second.slot
			end)
			result[#result + 1] = item
		end
	end
	table.sort(result, function(first, second)
		if first.copper ~= second.copper then return first.copper > second.copper end
		return tostring(first.key) < tostring(second.key)
	end)
	vendorCache = { version = markVersion, items = result }
	return result
end

-- The Bags view: every bag item with a tag, grouped by it: { groups = { { key ("ah", "vendor", "de", "use", "keep"),
-- items, copper (the group's gold, when any; never for use and keep) } } }, only groups with items. Each item { key
-- (unique: its group and item), itemID, link, quality, count, tag, bag, slot (a stack of it with this tag), whyText (set
-- when no stack shows why: the kept part of a stack a plan needs part of), copper (all its copies: AH after the
-- cut, vendor, disenchant), label, labelColor }; a random-suffix copy is its own item. A stack a plan needs part of
-- sells its surplus and keeps the rest. Read once per mark version; the same view while nothing shown changed.
local bagsViewGroups = { "ah", "vendor", "de", "use", "keep" }
local bagsViewGroupOf = { ah = "ah", noPrice = "ah", vendor = "vendor", de = "de", use = "use", profession = "keep", keep = "keep" }
local bagsViewCache = {}
function Planner.BagsView()
	syncCaches()
	if bagsViewCache.version == markVersion then return bagsViewCache.view end
	local byGroup, counts = {}, Planner.CountBagItems()
	for bag = 0, NUM_BAG_SLOTS + 1 do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			local isQuestItem = info and C_Container.GetContainerItemQuestInfo(bag, slot).isQuestItem
			local tag = info and info.hyperlink and (Planner.SurplusTag(info.hyperlink, info.isBound, isQuestItem, bag, slot)
				-- Nobody buys the surplus: the whole stack stays.
				or Planner.BagTag(info.hyperlink, info.isBound, isQuestItem, bag, slot))
			local group = tag and bagsViewGroupOf[tag]
			if group then
				local isSuffix = Planner.IsSuffixLink(info.hyperlink, info.itemID)
				local itemKey = isSuffix and (info.itemID .. ":" .. Planner.LinkName(info.hyperlink)) or info.itemID
				byGroup[group] = byGroup[group] or {}
				local item = byGroup[group][itemKey]
				if not item then
					item = { key = group .. ":" .. itemKey, itemKey = itemKey, itemID = info.itemID, link = info.hyperlink, count = 0, tag = tag, isSuffix = isSuffix,
						isBound = info.isBound == true, bag = bag, slot = slot, quality = select(3, C_Item.GetItemInfo(info.itemID)) or info.quality or 1 }
					byGroup[group][itemKey] = item
				end
				item.count = item.count + (info.stackCount or 1)
			end
		end
	end
	-- A stack a plan needs part of: the need stays (KEEP), only the surplus sells. Collected first: no new key while
	-- the groups are walked.
	local splits = {}
	for group, items in pairs(byGroup) do
		if group ~= "keep" and group ~= "use" then
			for itemKey, item in pairs(items) do
				local need = not item.isSuffix and keptCounts[item.itemID] or 0
				if need > 0 then splits[#splits + 1] = { items = items, itemKey = itemKey, item = item, need = need } end
			end
		end
	end
	for _, split in ipairs(splits) do
		local item, total = split.item, counts[split.item.itemID] or 0
		item.count = math.min(item.count, total - split.need)
		if item.count <= 0 then split.items[split.itemKey] = nil end
		byGroup.keep = byGroup.keep or {}
		local kept = byGroup.keep[split.itemKey] or { key = "keep:" .. split.itemKey, itemKey = split.itemKey, itemID = item.itemID, link = item.link, quality = item.quality,
			tag = countedTag(item.itemID) }
		kept.count = math.min(split.need, total)
		kept.whyText = Planner.KeptText(kept.tag, Planner.KeptNeedText(item.itemID))
		byGroup.keep[split.itemKey] = kept
	end
	local view, parts = { groups = {} }, {}
	for _, group in ipairs(bagsViewGroups) do
		local list, total = {}, 0
		for _, item in pairs(byGroup[group] or {}) do
			item.name = Planner.LinkName(item.link) or ""
			if group == "ah" then
				local _, auctionPrice = Planner.SurplusTag(item.link, item.isBound, false)
				item.copper = auctionPrice and math.floor(auctionPrice * (1 - Planner.auctionCut) * item.count + 0.5)
			elseif group == "vendor" then
				local sellPrice = select(11, C_Item.GetItemInfo(item.itemID))
				-- The game can drop a loaded item from its cache: ask again, the view shows its gold when it loads.
				if not sellPrice then
					waitingItemIDs[item.itemID] = true
					Planner.RequestItemData(item.itemID)
				end
				item.copper = sellPrice and sellPrice * item.count
			elseif group == "de" then
				local worth = Planner.DisenchantValue(item.itemID)
				item.copper = worth and math.floor(worth * item.count + 0.5)
			elseif group == "use" then
				local row = Planner.CarryRowOf(item.itemID)
				if row then item.label, item.labelColor = row.have .. "/" .. row.need, row.have >= row.need and "green" or "amber" else item.label = useReason.label end
			else
				local reason = keepReason(item.itemID)
				item.label = reason and reason.label or keptNames[item.itemID] or "Keep"
			end
			if item.copper then
				total = total + item.copper
				item.label = Style.GoldText(item.copper, "plain")
			elseif group == "ah" then
				item.label, item.labelColor = "No price", "textDim"
			end
			list[#list + 1] = item
		end
		table.sort(list, function(first, second)
			if (first.copper or 0) ~= (second.copper or 0) then return (first.copper or 0) > (second.copper or 0) end
			if first.name ~= second.name then return first.name < second.name end
			return first.key < second.key
		end)
		if #list > 0 then
			view.groups[#view.groups + 1] = { key = group, items = list, copper = total > 0 and total or nil }
			parts[#parts + 1] = group .. total
			for _, item in ipairs(list) do parts[#parts + 1] = table.concat({ item.key, item.count, item.label or "", item.link, tostring(item.whyText) }, "/") end
		end
	end
	-- A price answer moves the mark version: the same items, counts and words keep the same view, so the tab holds still.
	local signature = table.concat(parts, ",")
	if bagsViewCache.signature ~= signature then bagsViewCache.view = view end
	bagsViewCache.version, bagsViewCache.signature = markVersion, signature
	return bagsViewCache.view
end

-- At login, when every addon has loaded.
function Planner.HookSellMarks()
	if EUI_Bags and EUI_Bags.RegisterItemOverlayIcon then EUI_Bags.RegisterItemOverlayIcon("ForeverPlanner", Planner.Measured("hook:bags-slot", paintBagSlot)) end
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType.Item then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, Planner.Measured("hook:tag tooltip", addTagLine))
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
		-- In a fight the refresh when it ends paints them.
		if InCombatLockdown() then
			isPaintDue = true
			Planner.RequestRefresh("marks")
			return
		end
		for staleButton in pairs(staleButtons) do
			local stalePainted = paintedItems[staleButton]
			if stalePainted and stalePainted.host == host then
				staleButtons[staleButton] = nil
				paint(staleButton, stalePainted)
			end
		end
	end)
end

-- After each burst of events (Planner.RequestRefresh): it repaints only when a mark can have changed, and only the
-- buttons that show.
local lastPaint = {}
local rebuildSellingView = Planner.Measured("marks:auctionator-rebuild", function(view) view:UpdateFromExisting() end)
function Planner.RefreshSellMarks()
	syncSetNames()
	syncCaches()
	if lastPaint.markVersion ~= markVersion or isPaintDue then
		local itemIDs = lastPaint.markVersion and not isPaintDue and repaintItemIDs
		lastPaint, isPaintDue = { markVersion = markVersion }, false
		isSyncHeld = true
		for button, painted in pairs(paintedItems) do
			if itemIDs and painted.link and not painted.itemID then painted.itemID = tonumber(painted.link:match("item:(%d+)")) end
			if not itemIDs or itemIDs[painted.itemID] then
				if painted.host:IsVisible() then paint(button, painted) else paintWhenShown(button, painted) end
			end
		end
		isSyncHeld = false
	end
	repaintItemIDs = {}
	if not (Planner.isAuctionHouseOpen and AuctionatorGroupsViewMixin and Auctionator and Auctionator.Groups and Auctionator.Groups.Constants) then return end
	hookSellingView()
	-- A rebuild releases every item button, so only a changed group rebuilds.
	local view = sellingView()
	local details = view and view.groupDetails and view.groupDetails[2]
	if details and details.name == sellGroupName and view:IsVisible() and select(3, sellGroupEntries(view)) ~= lastSellGroupKeys then
		rebuildSellingView(view)
	end
end
