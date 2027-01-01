-- The Auction House through Auctionator's public API: its prices, and its Shopping tab for buy lists.
-- MultiSearchAdvanced keeps one temporary list per addon and replaces it on the next search, so no lists pile up.

local _, Planner = ...

local function auctionatorApi()
	return Auctionator and Auctionator.API and Auctionator.API.v1
end

----------------------------------------------------------------------------------------------------
-- Auctionator's AH scan. The replicate scan (C_AuctionHouse.ReplicateItems) gets every listing in one request, at most
-- once per 15 minutes; Auctionator's own Full Scan button runs the slower browse scan unless its option is on.
----------------------------------------------------------------------------------------------------
local replicateCooldown = 15 * 60
local scanListener

-- Either scan counts.
function Planner.AuctionatorScanTime()
	local state = Auctionator and Auctionator.SavedState
	if not state then return nil end
	local replicate, browse = state.TimeOfLastReplicateScan, state.TimeOfLastBrowseScan
	if replicate and browse then return math.max(replicate, browse) end
	return replicate or browse
end

function Planner.ScanWait()
	local state = Auctionator and Auctionator.SavedState
	local last = state and state.TimeOfLastReplicateScan
	return last and math.max(0, replicateCooldown - (time() - last)) or 0
end

-- Listens from login, so a scan started from Auctionator's own button shows its progress too. While a scan runs,
-- Auctionator's DB updates are left out (Planner.IsAuctionatorScanning): its end redraws for all prices once.
function Planner.ListenToAuctionatorScans()
	if scanListener or not (Auctionator and Auctionator.EventBus and Auctionator.FullScan and Auctionator.IncrementalScan) then return end
	scanListener = {}
	function scanListener:ReceiveEvent(eventName, progress)
		local full, incremental = Auctionator.FullScan.Events, Auctionator.IncrementalScan.Events
		if eventName == full.ScanProgress or eventName == incremental.ScanProgress then
			Planner.scanProgress = progress
		else
			Planner.scanProgress = nil
			Planner.priceVersion = Planner.priceVersion + 1
			Planner.SendQueuedSearches()
			Planner.RequestRefresh("prices")
		end
		Planner.RequestRefresh("scan")
	end
	local full, incremental = Auctionator.FullScan.Events, Auctionator.IncrementalScan.Events
	pcall(Auctionator.EventBus.Register, Auctionator.EventBus, scanListener, { full.ScanProgress, full.ScanComplete, full.ScanFailed,
		incremental.ScanProgress, incremental.ScanComplete, incremental.ScanFailed })
end

-- Auctionator's Shopping search: the AH watch pauses while it runs (Selling.lua). Its end clears it, and so does the
-- AH closing (Selling.lua).
local shoppingSearchListener
function Planner.ListenToAuctionatorSearches()
	local events = Auctionator and Auctionator.EventBus and Auctionator.Shopping and Auctionator.Shopping.Tab and Auctionator.Shopping.Tab.Events
	if shoppingSearchListener or not (events and events.SearchStart and events.SearchEnd) then return end
	shoppingSearchListener = {}
	function shoppingSearchListener:ReceiveEvent(eventName)
		Planner.isAuctionatorSearching = eventName == events.SearchStart or nil
		if Planner.isAuctionatorSearching then return end
		Planner.SendQueuedSearches()
		-- The read of the cooldown prices starts with a redraw.
		Planner.RequestRefresh("cooldownScan")
	end
	pcall(Auctionator.EventBus.Register, Auctionator.EventBus, shoppingSearchListener, { events.SearchStart, events.SearchEnd })
end

function Planner.IsAuctionatorScanning()
	return Planner.scanProgress ~= nil
end

-- Uses the browse scan where this client has no ReplicateItems. Progress (0 to 1) is in Planner.scanProgress.
function Planner.StartAuctionatorScan()
	local state = Auctionator and Auctionator.State
	local hasReplicate = C_AuctionHouse and C_AuctionHouse.ReplicateItems
	local frame = state and (hasReplicate and state.FullScanFrameRef or state.IncrementalScanFrameRef)
	if not (frame and frame.InitiateScan) then return end
	Planner.ListenToAuctionatorScans()
	Planner.scanProgress = 0
	pcall(frame.InitiateScan, frame)
	Planner.RequestRefresh("scan")
end

function Planner.IsAuctionatorReady()
	local api = auctionatorApi()
	return api and api.MultiSearchAdvanced and true or false
end

-- Auctionator decodes a CBOR string on every price and age read, so each is cached until a price can change: a new
-- Planner.priceVersion, or an AH search answer (its Selling tab saves a price without a DB update). false: no price.
Planner.priceSearchCount = 0

-- The one item each recent price change was about. An AH search answer changes only that item's price, so caches keep
-- the others. A change without an entry (a DB update, a vendor, the AH closing) can be about any item.
local changedItemByVersion, changedItemBySearch = {}, {}
local keptChanges = 128
local function notePriceChange(itemID)
	Planner.priceVersion = Planner.priceVersion + 1
	changedItemByVersion[Planner.priceVersion], changedItemByVersion[Planner.priceVersion - keptChanges] = itemID, nil
end
local function noteSearchAnswer(itemID)
	Planner.priceSearchCount = Planner.priceSearchCount + 1
	changedItemBySearch[Planner.priceSearchCount], changedItemBySearch[Planner.priceSearchCount - keptChanges] = itemID, nil
end
-- A set, or nil when any item's price may have changed.
function Planner.PriceChangedItems(priceVersion, searchCount)
	if not (priceVersion and searchCount) then return nil end
	local items = {}
	for version = priceVersion + 1, Planner.priceVersion do
		local itemID = changedItemByVersion[version]
		if not itemID then return nil end
		items[itemID] = true
	end
	for count = searchCount + 1, Planner.priceSearchCount do
		local itemID = changedItemBySearch[count]
		if not itemID then return nil end
		items[itemID] = true
	end
	return items
end

local priceCache = { byItemID = {}, ageByItemID = {}, bindUnknownVersion = {} }
local function currentPriceCache()
	if priceCache.priceVersion ~= Planner.priceVersion or priceCache.searchCount ~= Planner.priceSearchCount then
		local changedItems = Planner.PriceChangedItems(priceCache.priceVersion, priceCache.searchCount)
		if changedItems then
			for itemID in pairs(changedItems) do
				priceCache.byItemID[itemID], priceCache.ageByItemID[itemID], priceCache.bindUnknownVersion[itemID] = nil, nil, nil
			end
			priceCache.priceVersion, priceCache.searchCount = Planner.priceVersion, Planner.priceSearchCount
		else
			priceCache = { priceVersion = Planner.priceVersion, searchCount = Planner.priceSearchCount, byItemID = {},
				ageByItemID = {}, bindUnknownVersion = {} }
		end
	end
	return priceCache
end
-- Auctionator counts ages in its own days (SCAN_DAY_0), so a new day reads them again.
local scanDayZero = time({ year = 2020, month = 1, day = 1, hour = 0 })

-- Bind type 1 binds on pickup: AH never sells it. Unknown (false) until the client has loaded the item; the last answer
-- stays when a full scan pushes the item out of the client's cache.
local isBoundByItemID = {}
function Planner.IsBindOnPickup(itemID)
	local bindType = select(14, C_Item.GetItemInfo(itemID))
	if bindType then isBoundByItemID[itemID] = bindType == 1 end
	-- A quest consumable is known to bind before the client has loaded it.
	return isBoundByItemID[itemID] or Planner.questConsumables[itemID] ~= nil
end

-- In copper, or nil when Auctionator has none, is not there, or the item binds on pickup (Auctionator keeps a price from
-- before an item turned bind on pickup, like the poisons).
function Planner.AuctionPrice(itemID)
	local cache = currentPriceCache()
	local price = cache.byItemID[itemID]
	if price == nil then
		local api = auctionatorApi()
		if not (api and api.GetAuctionPriceByItemID) then return nil end
		local isRead, readPrice = pcall(api.GetAuctionPriceByItemID, Planner.addonName, itemID)
		price = isRead and readPrice or false
		if price then
			local bindType = Planner.ItemBindType(itemID)
			if bindType == 1 then price = false end
			-- Not loaded yet: read again after new item data.
			if bindType == nil then cache.bindUnknownVersion[itemID] = Planner.itemDataVersion end
		end
		cache.byItemID[itemID] = price
	elseif price then
		local unknownSince = cache.bindUnknownVersion[itemID]
		if unknownSince and unknownSince ~= Planner.itemDataVersion then
			local bindType = Planner.ItemBindType(itemID)
			if bindType == 1 then price, cache.byItemID[itemID] = false, false end
			cache.bindUnknownVersion[itemID] = bindType == nil and Planner.itemDataVersion or nil
		end
	end
	return price or nil
end

function Planner.AuctionPriceAge(itemID)
	local cache = currentPriceCache()
	local scanDay = math.floor((time() - scanDayZero) / 86400)
	if cache.ageDay ~= scanDay then cache.ageDay, cache.ageByItemID = scanDay, {} end
	local days = cache.ageByItemID[itemID]
	if days == nil then
		local api = auctionatorApi()
		if not (api and api.GetAuctionAgeByItemID) then return nil end
		local isRead, readDays = pcall(api.GetAuctionAgeByItemID, Planner.addonName, itemID)
		days = isRead and readDays or false
		cache.ageByItemID[itemID] = days
	end
	return days or nil
end

-- "never" after a full AH scan when Auctionator never saw the item listed. "gone" (listed before) or "never" when the
-- planner's own search answered none after the last full scan. An old Auctionator price alone says nothing: its full
-- scan drops the listings whose item data does not load in time, often gear. Else nil, also when the AH cannot sell it.
function Planner.AuctionListingState(itemID)
	-- Bind type 1 binds on pickup, 4 is a quest item.
	local bindType = select(14, C_Item.GetItemInfo(itemID))
	if bindType == 1 or bindType == 4 then return nil end
	local _, _, _, isNoneNow = Planner.ItemAuctionPrice(itemID)
	local price = Planner.AuctionPrice(itemID)
	if isNoneNow then return price and "gone" or "never" end
	if not price and Planner.AuctionatorScanTime() then return "never" end
	return nil
end

-- nothingReason is the view's own words for an empty list.
function Planner.SearchBlocker(buyList, nothingReason)
	if not Planner.IsAuctionatorReady() then return "Needs Auctionator" end
	if #buyList == 0 then return nothingReason end
	if not Planner.isAuctionHouseOpen then return "Open the Auction House" end
	return nil
end

-- "14 Wild Steelbloom, 14 Stranglekelp". An alternative to the entry before it reads "or Rough Weightstone".
local function buyText(buyList)
	local text = ""
	for index, entry in ipairs(buyList) do
		if entry.isAlternative then
			text = text .. " or " .. entry.name
		else
			text = text .. (index > 1 and ", " or "") .. (entry.count and (entry.count .. " ") or "") .. entry.name
		end
	end
	return text
end

function Planner.SearchTooltip(blocker, buyList)
	if blocker == "Needs Auctionator" then
		return "Needs the addon Auctionator. Get it from CurseForge or Wago, then restart the game."
	elseif blocker == "Open the Auction House" then
		return "Searches for: " .. buyText(buyList)
	elseif blocker then
		return blocker .. "."
	end
	return "Opens in Auctionator: " .. buyText(buyList)
end

-- The count goes in the term's quantity field (shown as "x14"). An alternative item is searched without an amount, so
-- the list does not ask for 20 of each. isExact false finds every item with the name in it.
function Planner.BuySearchEntries(buyList, isExact)
	local entries = {}
	for _, entry in ipairs(buyList) do
		entries[#entries + 1] = { label = entry.name, term = {
			searchString = entry.name, isExact = isExact ~= false, categoryKey = "", quantity = not entry.isAlternative and entry.count or nil,
		} }
	end
	return entries
end

function Planner.SearchAuctionHouse(buyList, isExact)
	return Planner.SearchAuctionHouseAdvanced(Planner.BuySearchEntries(buyList, isExact))
end

-- A right-click on any item the planner shows: at the open AH its name, not exact, so its pattern is listed too.
-- name: the guide's name while the item is not cached. Returns true when it searched.
function Planner.SearchItemAtAuction(itemID, name)
	if not Planner.isAuctionHouseOpen then return false end
	local searchName = itemID and Planner.ItemName({ itemID = itemID, name = name }) or name
	if not searchName then return false end
	Planner.SearchAuctionHouse({ { name = searchName } }, false)
	return true
end

-- For the items on Fika HUD's pages.
Fika.SearchItemAtAuction = Planner.SearchItemAtAuction

-- For an item frame with no right-click of its own. getItemID(frame): the item it shows now, as frames are reused;
-- without it the frame's own itemID.
local function searchOwnItem(self, button)
	if button == "RightButton" then Planner.SearchItemAtAuction(self.itemID) end
end
function Planner.SearchItemOnRightClick(frame, getItemID)
	if not getItemID then
		frame:HookScript("OnMouseUp", searchOwnItem)
		return
	end
	frame:HookScript("OnMouseUp", function(self, button)
		if button == "RightButton" then Planner.SearchItemAtAuction(getItemID(self)) end
	end)
end

-- The deepest AH category (AuctionCategories, built by Blizzard_AuctionHouseUI) whose filter fits the item's class,
-- subclass and slot. Nil before the AH has been opened.
local function categoryFor(classID, subClassID, inventoryType)
	if type(AuctionCategories) ~= "table" then return nil end
	local function fits(category)
		for _, filter in ipairs(category.filters or {}) do
			if filter.classID == classID and (filter.subClassID == nil or filter.subClassID == subClassID)
				and (filter.inventoryType == nil or filter.inventoryType == inventoryType) then
				return true
			end
		end
		return false
	end
	local function deepest(categories, prefix)
		for _, category in ipairs(categories or {}) do
			if category.name and fits(category) then
				local path = prefix .. category.name
				local deeper, deeperPath = deepest(category.subCategories, path .. "/")
				if deeper then return deeper, deeperPath end
				return category, path
			end
		end
	end
	return deepest(AuctionCategories, "")
end

-- For a browse that ignores armor type: the slot's filters of each armor subclass. A slot no armor type has (a neck,
-- a ring) keeps the item's own category. Nil before the AH has been opened.
function Planner.AuctionSlotFilters(itemID, armorSubClassIDs)
	local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
	local inventoryType = C_Item.GetItemInventoryTypeByID and C_Item.GetItemInventoryTypeByID(itemID)
	local filters, seen = {}, {}
	local function addFilters(category)
		if not category or seen[category] then return end
		seen[category] = true
		for _, filter in ipairs(category.filters or {}) do filters[#filters + 1] = filter end
	end
	for _, armorSubClassID in ipairs(armorSubClassIDs) do
		local category, key = categoryFor(classID, armorSubClassID, inventoryType)
		-- A parent category ("Armor") also fits; only a category down to the slot counts.
		if key and key:find("/.+/") then addFilters(category) end
	end
	if #filters == 0 then addFilters((categoryFor(classID, subClassID, inventoryType))) end
	return #filters > 0 and filters or nil
end

-- Each distinct term once: the same term twice would buy both quantities.
function Planner.SearchAuctionHouseAdvanced(entries)
	local api = auctionatorApi()
	if not (api and api.MultiSearchAdvanced) then
		Planner.Print("this Auctionator has no advanced search. Update Auctionator.")
		return false
	end
	local terms, termByKey = {}, {}
	for _, entry in ipairs(entries) do
		local term = entry.term
		local key = table.concat({ term.searchString, tostring(term.isExact), term.categoryKey, tostring(term.minLevel), tostring(term.maxLevel) }, "|")
		local known = termByKey[key]
		if not known then
			known = {}
			for field, value in pairs(term) do known[field] = value end
			termByKey[key] = known
			terms[#terms + 1] = known
		elseif term.quantity then
			known.quantity = (known.quantity or 0) + term.quantity
		end
	end
	if #terms == 0 then return false end
	local isSearched, errorText = pcall(api.MultiSearchAdvanced, Planner.addonName, terms)
	if not isSearched then Planner.Print("Auctionator could not search: " .. tostring(errorText)) end
	return isSearched
end

----------------------------------------------------------------------------------------------------
-- Prices for selling at the AH. Forever has the modern AH (C_AuctionHouse), and consumables are commodities.
-- One commodity search per item gives the lowest listing for this visit.
----------------------------------------------------------------------------------------------------
local lowestListings, searchedItemIDs, searchQueue, quietItemIDs = {}, {}, {}, {}
-- A search a click waits for (Check, a post's new line): first in the queue, also past the quiet searches' share.
local urgentItemIDs = {}
-- Gear's lowest listing per name from its last search: itemID to { ["Merciless Greaves of the Bandit"] = copper }. A gear
-- search answers with every random suffix, so lowestListings holds the cheapest of any suffix. Auctionator keeps one
-- price per gear item id, so this is the only price of a suffix: kept after the AH closes, until a reload.
local lowestByLinkName = {}
-- A shopping row's open Buy (ShoppingList.lua): the listings of its last search this visit, cheapest first, without
-- your own. { listings = { price (each), count } }. A commodity's are the ones StartCommoditiesPurchase takes in order.
local buyListings, maxBuyListings = {}, 30
-- What a buyer pays (Planner.AuctionBuyCost): a commodity's listings (as in buyListings) from its last own search or
-- quote, kept after the AH closes, until a reload; listed: all units on AH but yours. The count each item's cost was
-- last asked for, the most a list needed of it (NotePlanCount), the visit its listings were last read in, and whether a
-- bulk search saw another lowest price since.
local costListings, costCounts, planCounts, listingsVisit, isListingsOld = {}, {}, {}, {}, {}
-- How often CheckListings asked for an item this visit: some searches never get an answer, so at most twice.
local listingAsks, maxListingAsks = {}, 2
-- The plan price (Planner.AuctionPlanPrice): the share of all units that sells before you buy, how many units it averages
-- without a count, how many price tiers it reads, and how close tiers past the first 30 are taken as one.
local soonSoldShare, planUnits, maxCostTiers, tierStep = 0.1, 100, 300, 1.03
local savedPlanPriceDays = 3
-- The Gear tab's Check AH: one browse per random-suffix slot, one at a time, after the item searches.
local browseQueue, pendingBrowse, answeredBrowses, gearCheck = {}, nil, {}, nil
-- The Gear tab works out its slots again when this goes up. The second one goes up only for a piece this visit had not seen.
Planner.gearListingsVersion, Planner.seenGearVersion = 0, 0
-- The AH's own frame sends its searches without waiting for a free message, and the AH drops a message sent while it
-- is busy: its list then says "Searching..." for good. So the planner sends nothing while one of them waits for its
-- answer (at most 5 s), and sends a dropped one again. At open the frame searches your favorites.
local isOpeningSearchPending, openingCount = false, 0
-- The last search of the AH's frame (QueryItem) not answered yet: { searchContext, itemKey, byItemID, isDropped }.
local blizzardSearch, isQueryItemHooked = nil, false
function Planner.IsBlizzardSearchPending()
	return isOpeningSearchPending or blizzardSearch ~= nil
end
-- Kept after the AH closes, until a reload, so the Professions tab can say "checked 3 min ago". false: none listed.
local checkedPrices, checkedAt, answeredItemIDs = {}, {}, {}
-- GetTime() of each item's last answer this AH visit, for the tooltip refetch.
local answeredAt = {}

-- The lowest price of named gear this AH visit has seen, by item id: from a browse or a later search of the item. Nil
-- once a search finds none or you buy it.
local browsedPrices = {}
function Planner.BrowsedGearPrice(itemID)
	return browsedPrices[itemID]
end

-- True when the lowest listing changed, or none is listed for the first time.
local function rememberChecked(itemID, lowest)
	local isNoneNew = lowest == nil and not select(4, Planner.ItemAuctionPrice(itemID))
	-- A scan since the last check may have shown another price.
	local isChanged = lowest ~= lowestListings[itemID] or lowest ~= nil and lowest ~= Planner.ItemAuctionPrice(itemID)
	if isChanged then notePriceChange(itemID) end
	Planner.RecordPrice(itemID, lowest)
	-- A new step of the AH watch's line redraws too, also when the price was read before.
	local isWatchChanged = Planner.NoteWatchPrice(itemID, lowest)
	Planner.NoteScannedPrice(itemID, lowest)
	if browsedPrices[itemID] and browsedPrices[itemID] ~= lowest then
		browsedPrices[itemID] = lowest
		Planner.gearListingsVersion = Planner.gearListingsVersion + 1
	end
	lowestListings[itemID] = lowest
	checkedPrices[itemID], checkedAt[itemID], answeredItemIDs[itemID], answeredAt[itemID] = lowest or false, time(), true, GetTime()
	Planner.NoteCooldownScanAnswer(itemID)
	return isChanged or isWatchChanged or isNoneNew
end

-- The AH sometimes answers with no results while there are listings; Auctionator then searches again too.
local function isMissingAnswer(itemKey, isCommodity)
	local auctionHouse = C_AuctionHouse
	if not auctionHouse.HasSearchResults(itemKey) then return true end
	if isCommodity then
		return not auctionHouse.HasFullCommoditySearchResults(itemKey.itemID) and auctionHouse.GetCommoditySearchResultsQuantity(itemKey.itemID) == 0
	end
	return not auctionHouse.HasFullItemSearchResults(itemKey) and auctionHouse.GetItemSearchResultsQuantity(itemKey) == 0
end

-- The game takes at most 100 searches a minute, all addons together (its note on SendSellSearchQuery). The searches that
-- run by themselves stop at 60, so a click and a post still go.
local searchTimes, quietSearchesPerMinute = {}, 60
function Planner.HasQuietSearchRoom()
	local now = GetTime()
	while searchTimes[1] and now - searchTimes[1] >= 60 do table.remove(searchTimes, 1) end
	return #searchTimes < quietSearchesPerMinute
end

-- /fp ah: the last messages to AH with the addon that sent each, and AH's answers, to see what keeps it busy.
local auctionLog, maxLogLines = {}, 200
function Planner.LogAuction(text)
	auctionLog[#auctionLog + 1] = string.format("%.2f %s", GetTime(), text)
	if #auctionLog > maxLogLines then table.remove(auctionLog, 1) end
end
function Planner.AuctionLogReport()
	Planner.HasQuietSearchRoom()
	return { report = "Fika Planner AH messages", version = Planner.addonVersion, now = GetTime(), isAuctionHouseOpen = Planner.isAuctionHouseOpen,
		searches = #searchTimes, lines = auctionLog }
end
if hooksecurefunc and C_AuctionHouse then
	-- The addon that sent it: the first other one in the stack, else this one (its hook and this function are on top).
	local function senderName()
		local sender = "?"
		for name in (debugstack and debugstack(1, 20, 0) or ""):gmatch("AddOns[/\\]([^/\\]+)") do
			if name ~= Planner.addonName then return name end
			sender = name
		end
		return sender
	end
	-- true: it counts as a search.
	for functionName, isSearch in pairs({ SendSearchQuery = true, SendSellSearchQuery = true, SendBrowseQuery = true, SearchForItemKeys = true,
		SearchForFavorites = true, RequestMoreBrowseResults = true, QueryOwnedAuctions = false, ReplicateItems = false, PostItem = false,
		PostCommodity = false, CancelAuction = false }) do
		if C_AuctionHouse[functionName] then
			hooksecurefunc(C_AuctionHouse, functionName, function()
				if isSearch then
					Planner.HasQuietSearchRoom()
					searchTimes[#searchTimes + 1] = GetTime()
				end
				Planner.LogAuction(functionName .. " by " .. senderName())
			end)
		end
	end
end

-- A search for an item whose key info is not loaded yet is often ignored, so that item waits for
-- ITEM_KEY_ITEM_INFO_RECEIVED.
local answerBrowse, askNextBrowsePage
-- The AH watch's bulk search (Planner.SearchLowestPrices): { itemIDs (in order), isAsked (itemID to true) } until its
-- browse answer comes or 10 s pass. It shares the browse results with the gear browses, so one waits for the other.
local pendingBulk
-- A cooldown scan's bulk search (Planner.QueueLowestPrices) until it goes: { itemIDs, isQuiet, keysUntil }. keysUntil:
-- the GetTime() until which it waits for key infos not loaded yet.
local waitingBulk
local keyWaitSeconds = 2
-- A visit whose bulk search got no answer: the watch searches one by one until AH opens again.
local unansweredBulkVisit
local isRoomTimerSet = false
local sendQueuedSearches
-- Quiet searches over the 60 a minute go when the oldest one of the minute is over.
local function waitForRoom()
	if isRoomTimerSet then return end
	isRoomTimerSet = true
	local setAt = GetTime()
	C_Timer.After(math.max(1, 60.1 - (setAt - searchTimes[1])), function()
		isRoomTimerSet = false
		-- A test stub runs a timer at once, which would start the next one for ever. After a fight the main event frame sends.
		if GetTime() > setAt and not InCombatLockdown() then sendQueuedSearches() end
	end)
end
-- Blizzard's browse list takes the results of any browse. It does not hear the bulk's: it keeps your favorites or search
-- on screen until the next browse (the hook on SendBrowseQuery below) or until AH closes. AH's answer to an item search
-- gives it the last browse's results again, so it stays so after the bulk's answer too.
local function setBlizzardListHears(isHearing)
	local browseList = AuctionHouseFrame and AuctionHouseFrame.BrowseResultsFrame
	if type(browseList) ~= "table" or not browseList.RegisterEvent then return end
	for _, event in ipairs({ "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_FAILURE" }) do
		if isHearing then browseList:RegisterEvent(event) else browseList:UnregisterEvent(event) end
	end
end

-- isBrowseListed: a browse's results (the player's search, the favorites) are the last ones, or on their way. browseSentAt:
-- when one went that has no answer yet; some never get one. isBrowseAnswering: its answer came in this frame, and
-- Blizzard's list may read it after the planner: a bulk search sent now would take the results away from it.
local isBrowseListed, isBrowseAnswering, browseSentAt = false, false, nil
local browseWaitSeconds = 5
local function isBrowseWaiting()
	return isBrowseAnswering or browseSentAt ~= nil and GetTime() - browseSentAt < browseWaitSeconds
end
local function noteBrowseAnswer()
	if not browseSentAt then return end
	browseSentAt, isBrowseAnswering = nil, true
	C_Timer.After(0, function()
		isBrowseAnswering = false
		if waitingBulk and not InCombatLockdown() then sendQueuedSearches() end
	end)
end
-- A shown list with more pages to load as you scroll: after a bulk search AH has no more of them.
local function isPagedListShown()
	local browseList = AuctionHouseFrame and AuctionHouseFrame.BrowseResultsFrame
	return isBrowseListed and type(browseList) == "table" and browseList.IsVisible ~= nil and browseList:IsVisible()
		and C_AuctionHouse.HasFullBrowseResults ~= nil and not C_AuctionHouse.HasFullBrowseResults()
end

-- Returns whether it went. It waits for what ends by itself; in a visit or a view that takes no bulk search its items
-- are searched one by one.
local function sendWaitingBulk(isQuietHeld)
	local bulk = waitingBulk
	-- A bulk search with no answer ends in a fight too: the next one goes after it.
	if InCombatLockdown() or pendingBulk or pendingBrowse or not C_AuctionHouse.IsThrottledMessageSystemReady() then return false end
	if isBrowseWaiting() then
		if browseSentAt and bulk.browseSentAt ~= browseSentAt then
			bulk.browseSentAt = browseSentAt
			C_Timer.After(browseSentAt + browseWaitSeconds + 0.1 - GetTime(), function()
				if waitingBulk == bulk and not InCombatLockdown() then sendQueuedSearches() end
			end)
		end
		return false
	end
	if bulk.isQuiet and (isQuietHeld or Planner.IsSellingCheckWaiting()) then return false end
	if bulk.isQuiet and not Planner.HasQuietSearchRoom() then
		waitForRoom()
		return false
	end
	if not C_AuctionHouse.SearchForItemKeys or unansweredBulkVisit == Planner.auctionVisit or isPagedListShown() then
		waitingBulk = nil
		Planner.SearchLowestListings(bulk.itemIDs, true, bulk.isQuiet)
		return true
	end
	local loaded, notLoaded = {}, {}
	for _, itemID in ipairs(bulk.itemIDs) do
		local group = Planner.IsItemKeyLoaded(itemID) and loaded or notLoaded
		group[#group + 1] = itemID
	end
	-- The first look asks AH for the key infos, so their time starts there.
	if notLoaded[1] and not bulk.keysUntil then
		bulk.keysUntil = GetTime() + keyWaitSeconds
		C_Timer.After(keyWaitSeconds + 0.1, function()
			if waitingBulk == bulk and not InCombatLockdown() then sendQueuedSearches() end
		end)
	end
	if notLoaded[1] and GetTime() < bulk.keysUntil then return false end
	waitingBulk = nil
	if loaded[1] then
		Planner.SearchLowestPrices(loaded, function(missing)
			-- In a fight its answer was not read: it asks again after it.
			if InCombatLockdown() then
				waitingBulk = { itemIDs = missing, isQuiet = bulk.isQuiet }
			else
				Planner.SearchLowestListings(missing, true, bulk.isQuiet)
			end
		end, not bulk.isQuiet)
	end
	if notLoaded[1] then Planner.SearchLowestListings(notLoaded, true, bulk.isQuiet) end
	return true
end

function sendQueuedSearches()
	local auctionHouse = C_AuctionHouse
	if not (auctionHouse and auctionHouse.SendSearchQuery and Planner.isAuctionHouseOpen) or isOpeningSearchPending or Planner.IsSellSending() or Planner.IsTickedPurchaseActive() then return end
	if blizzardSearch then
		if blizzardSearch.isDropped and auctionHouse.IsThrottledMessageSystemReady() and AuctionHouseFrame:IsShown() then
			AuctionHouseFrame:QueryItem(blizzardSearch.searchContext, blizzardSearch.itemKey, blizzardSearch.byItemID)
		end
		return
	end
	if pendingBrowse and pendingBrowse.isPageWaiting and not next(urgentItemIDs) and auctionHouse.IsThrottledMessageSystemReady() then
		pendingBrowse.isPageWaiting = nil
		if not askNextBrowsePage() then
			answerBrowse()
			return
		end
	end
	local priceSort = { { sortOrder = Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0, reverseSort = false } }
	-- An item's listings by buyout, then bid, like Blizzard's item list: with bids on AH, by price alone they do not come in
	-- the order of their buyouts.
	local itemSort = { { sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false }, { sortOrder = Enum.AuctionHouseSortOrder.Bid, reverseSort = false } }
	local index = 1
	local isQuietHeld = Planner.IsAuctionBrowsing() or Planner.IsAuctionatorScanning() or Planner.isAuctionatorSearching
	local hasRoom = not isQuietHeld and Planner.HasQuietSearchRoom()
	if waitingBulk and not next(urgentItemIDs) and sendWaitingBulk(isQuietHeld) then return end
	while index <= #searchQueue and auctionHouse.IsThrottledMessageSystemReady() do
		-- A quiet search waits while a buy or sell view shows: its answer would replace the list there, and AH busy turns
		-- Create Auction off. GetItemKeyInfo asks AH too for an item not loaded, so it waits as well.
		local queuedID = searchQueue[index]
		-- Behind a Check you clicked too, also while that one waits for its key info.
		local isBehindCheck = Planner.IsSellingCheckWaiting()
		local isWaiting = quietItemIDs[queuedID] and not urgentItemIDs[queuedID] and (isQuietHeld or not hasRoom or isBehindCheck)
		if isWaiting and not (isQuietHeld or isBehindCheck) then waitForRoom() end
		local keyInfo = not isWaiting and auctionHouse.GetItemKeyInfo(auctionHouse.MakeItemKey(searchQueue[index]))
		if not keyInfo then
			index = index + 1
		else
			local itemID = table.remove(searchQueue, index)
			-- Gear gets the sell search with item level and suffix cleared, like a purchase.
			if keyInfo.isEquipment then
				pcall(auctionHouse.SendSellSearchQuery, { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, itemSort, false)
			else
				pcall(auctionHouse.SendSearchQuery, auctionHouse.MakeItemKey(itemID), keyInfo.isCommodity and priceSort or itemSort, false)
			end
			-- Some searches never get an answer, so after 10 seconds one counts as done. Only this search: the same item
			-- searched again on the next AH visit waits for its own answer.
			local searched = { isUrgent = urgentItemIDs[itemID] }
			urgentItemIDs[itemID] = nil
			searchedItemIDs[itemID] = searched
			hasRoom = hasRoom and Planner.HasQuietSearchRoom()
			C_Timer.After(10, function()
				if searchedItemIDs[itemID] == searched and not answeredItemIDs[itemID] then
					answeredItemIDs[itemID], answeredAt[itemID] = true, GetTime()
					if checkedPrices[itemID] == nil then checkedPrices[itemID] = false end
					Planner.NoteCooldownScanAnswer(itemID)
					Planner.RequestRefresh("prices")
				end
			end)
		end
	end
	-- Browses go one at a time: each answer replaces the AH's browse results.
	if not pendingBrowse and not pendingBulk and browseQueue[1] and index > #searchQueue and auctionHouse.SendBrowseQuery and auctionHouse.IsThrottledMessageSystemReady() then
		local browse = table.remove(browseQueue, 1)
		pendingBrowse = browse
		pcall(auctionHouse.SendBrowseQuery, { searchString = browse.phrase, minLevel = browse.minLevel, maxLevel = browse.maxLevel, filters = browse.filters or {},
			itemClassFilters = browse.itemClassFilters or Planner.AuctionSlotFilters(browse.itemID, browse.armorSubClassIDs) or {}, sorts = priceSort })
		C_Timer.After(10, function()
			if pendingBrowse == browse then answerBrowse() end
		end)
	end
end

Planner.SendQueuedSearches = sendQueuedSearches

-- A browse with more pages (pages: how many more it may read) asks for the next one while the AH has more; its
-- answer is then the page's BROWSE_RESULTS_ADDED, or 10 s.
function askNextBrowsePage()
	local browse, auctionHouse = pendingBrowse, C_AuctionHouse
	if not (browse and (browse.pages or 0) > 0 and auctionHouse.RequestMoreBrowseResults and auctionHouse.HasFullBrowseResults
		and not auctionHouse.HasFullBrowseResults()) then return false end
	-- Not into a post or before a search a click waits for: the next free moment asks (sendQueuedSearches).
	if Planner.IsSellSending() or Planner.IsTickedPurchaseActive() or next(urgentItemIDs) or not auctionHouse.IsThrottledMessageSystemReady() then
		browse.isPageWaiting = true
		return true
	end
	browse.pages = browse.pages - 1
	pcall(auctionHouse.RequestMoreBrowseResults)
	C_Timer.After(10, function()
		if pendingBrowse == browse and browse.pages == browse.pagesAtAsk then answerBrowse() end
	end)
	browse.pagesAtAsk = browse.pages
	return true
end

answerBrowse = function()
	answeredBrowses[pendingBrowse.key] = true
	pendingBrowse = nil
	Planner.gearListingsVersion = Planner.gearListingsVersion + 1
	sendQueuedSearches()
	Planner.RequestRefresh("listings")
end

-- Urgent ones first, in the order they were asked; an item is queued once.
local function queueSearch(itemID, isUrgent)
	local urgentCount = 0
	for index = #searchQueue, 1, -1 do
		if searchQueue[index] == itemID then
			table.remove(searchQueue, index)
			isUrgent = isUrgent or urgentItemIDs[itemID]
		elseif urgentItemIDs[searchQueue[index]] then
			urgentCount = urgentCount + 1
		end
	end
	-- true, or "retry": an empty answer is asked first once more, then like any other.
	urgentItemIDs[itemID] = isUrgent or nil
	table.insert(searchQueue, isUrgent and urgentCount + 1 or #searchQueue + 1, itemID)
end

local function searchAgain(itemID)
	if answeredItemIDs[itemID] then return end
	for _, queuedItemID in ipairs(searchQueue) do
		if queuedItemID == itemID then return end
	end
	local searched = searchedItemIDs[itemID]
	queueSearch(itemID, type(searched) == "table" and searched.isUrgent == true and "retry")
	sendQueuedSearches()
end

-- The AH watch (Selling.lua) asks for the lowest price of its shopping items in one message: a browse answer has each
-- item's lowest buyout, not its listings.
function Planner.CanSearchLowestPrices()
	local auctionHouse = C_AuctionHouse
	return auctionHouse ~= nil and auctionHouse.SearchForItemKeys ~= nil and Planner.isAuctionHouseOpen and not isOpeningSearchPending
		and not Planner.IsSellSending() and not blizzardSearch and not pendingBulk and not pendingBrowse and not browseQueue[1] and unansweredBulkVisit ~= Planner.auctionVisit
		and auctionHouse.IsThrottledMessageSystemReady()
		and not isBrowseWaiting() and not isPagedListShown()
end

-- The AH often ignores a search for an item whose key info is not loaded: such an item gets its own search, which
-- waits for it.
function Planner.IsItemKeyLoaded(itemID)
	return C_AuctionHouse.GetItemKeyInfo(C_AuctionHouse.MakeItemKey(itemID)) ~= nil
end

-- Shift on an item tooltip at AH (Planner.RefetchPrices): itemID to the GetTime() its price was asked again. The
-- tooltip shows a loader until an answer newer than that (answeredAt), or for refetchWaitSeconds: one answer time
-- (10 s) and a little more.
local refetchedAt = {}
local refetchFreshSeconds, refetchWaitSeconds = 30, 11

function Planner.IsPriceRefetching(itemID)
	local askedAt = refetchedAt[itemID]
	return askedAt ~= nil and Planner.isAuctionHouseOpen and (answeredAt[itemID] or -math.huge) < askedAt and GetTime() - askedAt < refetchWaitSeconds
end

local function isOwnSearchWaiting(itemID)
	return searchedItemIDs[itemID] ~= nil and not answeredItemIDs[itemID]
end

-- Items a refetch bulk search did not answer get their own search, unless one already waits.
local function refetchOneByOne(itemIDs)
	if InCombatLockdown() then return end
	local missing, now = {}, GetTime()
	for _, itemID in ipairs(itemIDs) do
		if Planner.IsPriceRefetching(itemID) and not isOwnSearchWaiting(itemID) then
			missing[#missing + 1], refetchedAt[itemID] = itemID, now
		end
	end
	if missing[1] then Planner.SearchLowestListings(missing, true) end
end

-- Without its answer the pass searches its items one by one (Selling.lua). isTimedOut: none came in 10 s, so this visit
-- sends no more. Another browse replaced the results: a gear browse waiting goes at the next ready.
local function endBulk(isTimedOut)
	local bulk = pendingBulk
	pendingBulk = nil
	-- A refetch asks for a few items that may all be unlisted, so its empty answer leaves bulk searches on. In a fight
	-- the answer came but was not read.
	if isTimedOut and bulk.searchMissing ~= refetchOneByOne and not InCombatLockdown() then unansweredBulkVisit = Planner.auctionVisit end
	if bulk.searchMissing then
		bulk.searchMissing(bulk.itemIDs)
		return
	end
	Planner.NoteLowestPricesUnanswered(bulk.itemIDs)
end

-- searchMissing: gets the items without an answer (a refetch, a cooldown scan); nil: the AH watch's pass, which searches
-- them itself. isForClick: an item whose own search is queued but not sent takes this answer too.
function Planner.SearchLowestPrices(itemIDs, searchMissing, isForClick)
	local auctionHouse, itemKeys, isAsked = C_AuctionHouse, {}, {}
	for _, itemID in ipairs(itemIDs) do
		itemKeys[#itemKeys + 1], isAsked[itemID] = auctionHouse.MakeItemKey(itemID), true
	end
	local bulk = { itemIDs = itemIDs, isAsked = isAsked, searchMissing = searchMissing, isForClick = isForClick }
	pendingBulk = bulk
	setBlizzardListHears(false)
	pcall(auctionHouse.SearchForItemKeys, itemKeys, { { sortOrder = Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0, reverseSort = false } })
	C_Timer.After(10, function()
		if pendingBulk ~= bulk then return end
		endBulk(true)
		sendQueuedSearches()
	end)
end

-- One bulk search for the items as soon as AH takes it (a cooldown scan, the buy table).
function Planner.QueueLowestPrices(itemIDs, isQuiet)
	-- One of another view that still waits (a cooldown scan, the buy table) goes along in the same search.
	local allIDs, isAdded = {}, {}
	for _, asked in ipairs({ itemIDs, waitingBulk and waitingBulk.itemIDs or {} }) do
		for _, itemID in ipairs(asked) do
			if not isAdded[itemID] then allIDs[#allIDs + 1], isAdded[itemID] = itemID, true end
		end
	end
	waitingBulk = { itemIDs = allIDs, isQuiet = isQuiet and (not waitingBulk or waitingBulk.isQuiet) }
	-- An item whose own quiet search still waits takes that answer: a click does not wait for quiet ones.
	if not isQuiet then
		for _, itemID in ipairs(itemIDs) do quietItemIDs[itemID] = nil end
	end
	sendQueuedSearches()
end

-- The browse answer: each item's lowest price; true when it was the bulk's. An answer with another item in it is
-- someone else's browse, and an empty one is the AH's missing answer: both wait for ours. An item missing from a full
-- answer has none listed. An item whose own search waits (its open listings) takes that answer. In combat the answer
-- waits, and without it the pass searches one by one.
local function answerBulk()
	local auctionHouse, bulk, lowestByItem = C_AuctionHouse, pendingBulk, {}
	if InCombatLockdown() then return false end
	local results = auctionHouse.GetBrowseResults()
	if not results[1] then return false end
	for _, result in ipairs(results) do
		local itemKey = result.itemKey
		if not (itemKey and bulk.isAsked[itemKey.itemID]) then return false end
		local price = result.minPrice
		if (itemKey.itemSuffix or 0) == 0 and price and price > 0 and price < (lowestByItem[itemKey.itemID] or math.huge) then lowestByItem[itemKey.itemID] = price end
	end
	pendingBulk, isBrowseListed = nil, false
	local isFull = auctionHouse.HasFullBrowseResults == nil or auctionHouse.HasFullBrowseResults()
	local isChanged, missing = false, {}
	for _, itemID in ipairs(bulk.itemIDs) do
		local lowest = lowestByItem[itemID]
		if isOwnSearchWaiting(itemID) and not (bulk.isForClick and searchedItemIDs[itemID] == true) then
			-- Its own answer comes.
		elseif not (lowest or isFull) then
			missing[#missing + 1] = itemID
		else
			noteSearchAnswer(itemID)
			if lowest ~= lowestListings[itemID] then isListingsOld[itemID], listingAsks[itemID] = true, nil end
			-- Bought out before, and listed again.
			if lowest and costListings[itemID] and costListings[itemID].isBoughtOut then
				costListings[itemID].isBoughtOut, isListingsOld[itemID], listingAsks[itemID] = nil, true, nil
			end
			isChanged = rememberChecked(itemID, lowest) or isChanged
			if not bulk.searchMissing then Planner.NoteLowestPriceAnswer(itemID) end
		end
	end
	if missing[1] and bulk.searchMissing then bulk.searchMissing(missing) end
	sendQueuedSearches()
	if isChanged then Planner.RequestRefresh("prices") end
	return true
end

-- Shift on an item tooltip at AH (CraftCost.lua): the reagents and the product, one bulk search when AH takes it, else
-- one by one. A price checked in the last 30 s or already asked is not asked again. Gear and items whose key info is
-- not loaded get their own search.
function Planner.RefetchPrices(itemIDs)
	if not Planner.isAuctionHouseOpen or InCombatLockdown() or Planner.IsAuctionBusy() then return end
	local now, openItemID, bulkItemIDs, ownItemIDs = GetTime(), Planner.OpenBuyItemID(), {}, {}
	for _, itemID in ipairs(itemIDs) do
		local isFresh = answeredAt[itemID] and now - answeredAt[itemID] < refetchFreshSeconds
		if Planner.IsPriceRefetching(itemID) then
			-- Asked already.
		elseif isOwnSearchWaiting(itemID) then
			-- Its own search (the AH watch, a Buy row, Check AH) answers for the loader too.
			refetchedAt[itemID] = now
		elseif not isFresh then
			refetchedAt[itemID] = now
			local classID = select(6, C_Item.GetItemInfoInstant(itemID))
			-- The open Buy row needs its listings, gear its item level: like the AH watch's bulk (Selling.lua).
			local isOwnSearch = classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor or itemID == openItemID
				or not Planner.IsItemKeyLoaded(itemID)
			if isOwnSearch then ownItemIDs[#ownItemIDs + 1] = itemID else bulkItemIDs[#bulkItemIDs + 1] = itemID end
		end
	end
	if bulkItemIDs[1] and Planner.CanSearchLowestPrices() then
		Planner.SearchLowestPrices(bulkItemIDs, refetchOneByOne)
	else
		for _, itemID in ipairs(bulkItemIDs) do ownItemIDs[#ownItemIDs + 1] = itemID end
	end
	if ownItemIDs[1] then Planner.SearchLowestListings(ownItemIDs, true) end
end

-- Whether AH answered a search for the item, or left one without an answer for 10 s, after a GetTime(). An answer never
-- comes in the frame that asked, so the same time is an older one.
function Planner.IsAnsweredSince(itemID, since)
	return (answeredAt[itemID] or -math.huge) > since
end

function Planner.ListingSearchProgress(itemIDs)
	local answered, searched = 0, 0
	for _, itemID in ipairs(itemIDs) do
		if searchedItemIDs[itemID] then searched = searched + 1 end
		if answeredItemIDs[itemID] then answered = answered + 1 end
	end
	return answered, searched
end

function Planner.BuyListings(itemID)
	return buyListings[itemID]
end

-- True when the item's listings changed.
local function rememberBuyListings(itemID, listings)
	local previous = buyListings[itemID]
	local isSame = previous ~= nil and #previous.listings == #listings
	for index = 1, isSame and #listings or 0 do
		local before, now = previous.listings[index], listings[index]
		isSame = isSame and before.price == now.price and before.count == now.count
	end
	if not isSame then buyListings[itemID] = { listings = listings } end
	return not isSame
end

-- True when a price the planner shows changed: the one to plan with, or the cost of the count last asked for.
local function rememberCostListings(itemID, listings, listed)
	local count, wasKnown = costCounts[itemID] or 1, Planner.IsBuyCostKnown(itemID)
	local planBefore, costBefore = Planner.AuctionPlanPrice(itemID), Planner.AuctionBuyCost(itemID, count)
	costListings[itemID] = listings[1] and listings or nil
	listings.listed = listed
	listingsVisit[itemID], isListingsOld[itemID] = Planner.auctionVisit, nil
	local planPrice = Planner.AuctionPlanPrice(itemID)
	if listings[1] and planPrice then Planner.SavePlanPrice(itemID, planPrice) end
	local isPlanChanged = planPrice ~= planBefore
	if isPlanChanged then notePriceChange(itemID) end
	-- A row that showed the plan price shows the cost now from here on.
	return isPlanChanged or Planner.IsBuyCostKnown(itemID) ~= wasKnown or Planner.AuctionBuyCost(itemID, count) ~= costBefore
end

function Planner.HasListingsThisVisit(itemID)
	return listingsVisit[itemID] == Planner.auctionVisit and not isListingsOld[itemID]
end

-- True when a bulk search saw another lowest price than the listings read last: a cooldown craft counts with it.
function Planner.IsLowestPriceNewer(itemID)
	return isListingsOld[itemID] == true
end

-- True when the cost of an item now is known: at AH, with listings read this visit.
function Planner.IsBuyCostKnown(itemID)
	return Planner.isAuctionHouseOpen == true and costListings[itemID] ~= nil and listingsVisit[itemID] == Planner.auctionVisit
end

-- What a shown list buys: each item's listings once an AH visit, again when a bulk search saw another lowest price. Also
-- with the AH watch off: one cheap listing would price the whole list.
function Planner.CheckListings(itemIDs)
	if not Planner.isAuctionHouseOpen or InCombatLockdown() or not (Planner.IsWindowShown() or Planner.IsMiniShown() or Planner.isReadyToastShown) or Planner.IsAuctionBusy() then return end
	local missing = {}
	for _, itemID in ipairs(itemIDs) do
		local asks = listingAsks[itemID] or 0
		if not Planner.HasListingsThisVisit(itemID) and asks < maxListingAsks and (asks == 0 or answeredItemIDs[itemID]) then
			missing[#missing + 1], listingAsks[itemID] = itemID, asks + 1
		end
	end
	if missing[1] then
		Planner.SearchLowestListings(missing, true, true)
	elseif searchQueue[1] then
		-- Some waited while Blizzard's view showed.
		sendQueuedSearches()
	end
end

-- Returns whether the listings changed, and whether what a buyer pays did.
local function readCommodityListings(itemID)
	-- costs: listings, plus the tiers past the first 30, so many small ones on top never hide the rest.
	local listings, costs, listed, own = {}, nil, 0, 0
	local isCounted, count = pcall(C_AuctionHouse.GetNumCommoditySearchResults, itemID)
	for index = 1, math.min(isCounted and count or 0, maxCostTiers) do
		local isRead, result = pcall(C_AuctionHouse.GetCommoditySearchResultInfo, itemID, index)
		-- A price tier with your own units counts only the others'.
		local ownCount = isRead and result and result.containsOwnerItem and (result.numOwnerItems or result.quantity) or 0
		local count = isRead and result and result.unitPrice and result.quantity - ownCount
		own = own + ownCount
		if count and count > 0 then
			listed = listed + count
			if index <= maxBuyListings then
				listings[#listings + 1] = { price = result.unitPrice, count = count }
			else
				costs = costs or { unpack(listings) }
				local last = costs[#costs]
				if #costs > #listings and result.unitPrice < last.price * tierStep then
					last.count = last.count + count
				else
					costs[#costs + 1] = { price = result.unitPrice, count = count }
				end
			end
		end
	end
	local isTotalRead, total = pcall(C_AuctionHouse.GetCommoditySearchResultsQuantity, itemID)
	local isCostChanged = rememberCostListings(itemID, costs or listings, math.max(listed, (isTotalRead and total or 0) - own))
	return rememberBuyListings(itemID, listings), isCostChanged
end

-- isQuiet: the Selling checks and the prices of a shown list or tab. It waits while a buy or sell view shows, and its
-- answer redraws only a changed price. It never makes a clicked search that still waits quiet. isUrgent: before all others.
function Planner.SearchLowestListings(itemIDs, isAgain, isQuiet, isUrgent)
	for _, itemID in ipairs(itemIDs) do
		-- An urgent one is asked again also while an older search waits: its answer can be from before the post.
		if isAgain and (answeredItemIDs[itemID] or isUrgent and type(searchedItemIDs[itemID]) == "table") then searchedItemIDs[itemID], answeredItemIDs[itemID] = nil, nil end
		if not isQuiet then quietItemIDs[itemID] = nil elseif not searchedItemIDs[itemID] then quietItemIDs[itemID] = true end
		if not searchedItemIDs[itemID] then
			searchedItemIDs[itemID] = true
			-- Without the look for a second entry: a Gear check queues hundreds.
			if isUrgent then queueSearch(itemID, true) else searchQueue[#searchQueue + 1] = itemID end
		elseif isUrgent and searchedItemIDs[itemID] == true then
			queueSearch(itemID, true)
		end
	end
	sendQueuedSearches()
end

-- The searches still queued for a view that closed go on as quiet ones.
function Planner.QuietSearches(itemIDs)
	for _, itemID in ipairs(itemIDs) do
		if searchedItemIDs[itemID] == true then urgentItemIDs[itemID], quietItemIDs[itemID] = nil, true end
	end
end

-- Only at the AH, from a click. owner: the view that started it ("gear:<levels>", "enchants"); each shows only its own.
function Planner.StartGearCheck(requests, owner)
	if not Planner.isAuctionHouseOpen then return false end
	local browseKeys = {}
	for _, browse in ipairs(requests.browses) do
		browseKeys[#browseKeys + 1] = browse.key
		answeredBrowses[browse.key] = nil
		local isQueued = pendingBrowse ~= nil and pendingBrowse.key == browse.key
		for _, queued in ipairs(browseQueue) do isQueued = isQueued or queued.key == browse.key end
		if not isQueued then browseQueue[#browseQueue + 1] = browse end
	end
	gearCheck = { itemIDs = requests.itemIDs, browseKeys = browseKeys, owner = owner }
	Planner.gearListingsVersion = Planner.gearListingsVersion + 1
	Planner.SearchLowestListings(requests.itemIDs, true)
	sendQueuedSearches()
	return true
end

function Planner.GearCheckProgress(owner)
	if not gearCheck or gearCheck.owner ~= owner then return nil end
	local answered = Planner.ListingSearchProgress(gearCheck.itemIDs)
	for _, key in ipairs(gearCheck.browseKeys) do
		if answeredBrowses[key] then answered = answered + 1 end
	end
	return answered, #gearCheck.itemIDs + #gearCheck.browseKeys
end

function Planner.IsGearBrowseAnswered(key)
	return answeredBrowses[key] == true
end

-- The lowest listing minus 1 copper (down to a whole silver where this AH takes no copper), else Auctionator's price.
-- The second value says which: "listing" or "auctionator".
function Planner.SellPrice(itemID)
	local lowest = lowestListings[itemID]
	if lowest then
		local auctionHouse = C_AuctionHouse
		local step = auctionHouse and auctionHouse.SupportsCopperValues and not auctionHouse.SupportsCopperValues() and 100 or 1
		return math.floor((lowest - 1) / step) * step, "listing"
	end
	local price = Planner.AuctionPrice(itemID)
	return price, price and "auctionator" or nil
end

local function isSamePrices(before, now)
	for name, price in pairs(before) do
		if now[name] ~= price then return false end
	end
	for name in pairs(now) do
		if before[name] == nil then return false end
	end
	return true
end

-- Auctionator saves the price of an item its own search found, so an item the planner read since the last price
-- change may have changed.
local function isPriceRead(itemID)
	return priceCache.byItemID[itemID] ~= nil
end

function Planner.HandleSellEvent(event, ...)
	if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
		noteSearchAnswer((...))
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
		local itemKey = ...
		noteSearchAnswer(itemKey and itemKey.itemID)
	elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
		Planner.priceSearchCount = Planner.priceSearchCount + 1
	end
	if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
		local itemID = ...
		if searchedItemIDs[itemID] and isMissingAnswer(C_AuctionHouse.MakeItemKey(itemID), true) then
			searchAgain(itemID)
		elseif searchedItemIDs[itemID] then
			local isRead, result = pcall(C_AuctionHouse.GetCommoditySearchResultInfo, itemID, 1)
			-- Only the open row shows the listings, so only its change redraws.
			local isLowestChanged = rememberChecked(itemID, isRead and result and result.unitPrice or nil)
			local isListingChanged, isCostChanged = readCommodityListings(itemID)
			isListingChanged = isListingChanged and Planner.OpenBuyItemID() == itemID
			Planner.NoteQuickBuyAnswer(itemID)
			return isLowestChanged or isListingChanged or isCostChanged or not quietItemIDs[itemID]
		end
		return isPriceRead(itemID)
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
		-- Patterns are items, not commodities: the lowest buyout of their listings.
		local itemKey = ...
		if itemKey and searchedItemIDs[itemKey.itemID] and (itemKey.itemSuffix or 0) == 0 and isMissingAnswer(itemKey, false) then
			searchAgain(itemKey.itemID)
		elseif itemKey and searchedItemIDs[itemKey.itemID] and (itemKey.itemSuffix or 0) == 0 then
			local lowest, listings, lowestOfName = nil, {}, {}
			local isCounted, count = pcall(C_AuctionHouse.GetNumItemSearchResults, itemKey)
			for index = 1, isCounted and count or 0 do
				local isRead, result = pcall(C_AuctionHouse.GetItemSearchResultInfo, itemKey, index)
				local buyout = isRead and result and result.buyoutAmount
				if buyout and buyout > 0 and (not lowest or buyout < lowest) then lowest = buyout end
				local name = buyout and buyout > 0 and Planner.LinkName(result.itemLink)
				if name and buyout < (lowestOfName[name] or math.huge) then lowestOfName[name] = buyout end
				if buyout and buyout > 0 and not result.containsOwnerItem then listings[#listings + 1] = { price = buyout, count = result.quantity or 1 } end
			end
			listingsVisit[itemKey.itemID] = Planner.auctionVisit
			-- Another search may answer in its own order: sorted before the cut.
			table.sort(listings, function(a, b) return a.price < b.price end)
			local listed = 0
			for index = #listings, 1, -1 do
				listed = listed + listings[index].count
				if index > maxBuyListings then listings[index] = nil end
			end
			local isListingChanged = rememberBuyListings(itemKey.itemID, listings) and Planner.OpenBuyItemID() == itemKey.itemID
			local isNameChanged = not isSamePrices(lowestByLinkName[itemKey.itemID] or {}, lowestOfName)
			lowestByLinkName[itemKey.itemID] = lowestOfName
			if isNameChanged then notePriceChange(itemKey.itemID) end
			local isLowestChanged = rememberChecked(itemKey.itemID, lowest)
			-- Crates are bought several at a time; gear is one, and its listings mix the suffixes.
			local classID = select(6, C_Item.GetItemInfoInstant(itemKey.itemID))
			local isGear = classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor
			local isCostChanged = not isGear and rememberCostListings(itemKey.itemID, listings, listed)
			return isLowestChanged or isCostChanged or isListingChanged or isNameChanged or not quietItemIDs[itemKey.itemID]
		end
		return itemKey ~= nil and isPriceRead(itemKey.itemID)
	elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
		return true
	elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" or event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
		sendQueuedSearches()
	elseif event == "AUCTION_HOUSE_CLOSED" then
		lowestListings, searchedItemIDs, searchQueue, answeredItemIDs, quietItemIDs, buyListings, refetchedAt, answeredAt = {}, {}, {}, {}, {}, {}, {}, {}
		listingAsks, urgentItemIDs = {}, {}
		Planner.CloseBuyListings()
		Planner.EndBuyTable()
		Planner.QuickBuyAuctionChanged()
		browseQueue, pendingBrowse, answeredBrowses, gearCheck, pendingBulk, waitingBulk, isBrowseListed, browseSentAt = {}, nil, {}, nil, nil, nil, false, nil
		setBlizzardListHears(true)
		Planner.priceVersion = Planner.priceVersion + 1
		return true
	end
	return false
end

----------------------------------------------------------------------------------------------------
-- Gear listings from the AH's browse results, named pieces (browsedPrices) and ones with a random suffix. The game fires
-- the results of any browse (also Auctionator's) for every addon, so reading them sends no query. Listings add up until
-- the AH closes; the last full scan (GearScan.lua) keeps their prices.
----------------------------------------------------------------------------------------------------
local gearListings = {}

local function listingKey(itemKey)
	return itemKey.itemID .. ":" .. itemKey.itemLevel .. ":" .. itemKey.itemSuffix
end

local function isGear(itemID)
	local classID = select(6, C_Item.GetItemInfoInstant(itemID))
	return classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor
end

-- The listings of this visit are walked at each redraw, so a browse adds at most this many rows to them. A browse of
-- everything (Auctionator's Full Scan) has about 20000: those only go into the scan (Planner.ReadBrowseScan).
local maxRowsPerBrowse = 500
local browsedRows, isBrowseOfAll = 0, false

-- A browse with no name, level or category. Six qualities are all of them.
local function isQueryOfAll(query)
	return type(query) == "table" and (query.searchString or "") == "" and (query.minLevel or 0) == 0 and (query.maxLevel or 0) == 0
		and not next(query.itemClassFilters or {}) and (not next(query.filters or {}) or #query.filters >= 6)
end

-- The rows a browse answered. False: too many to list, nothing to redraw.
local function noteBrowsedRows(count)
	browsedRows = browsedRows + count
	if isBrowseOfAll and count > 0 and C_AuctionHouse.HasFullBrowseResults and C_AuctionHouse.HasFullBrowseResults() then
		isBrowseOfAll = false
		Planner.ReadBrowseScan()
	end
	return browsedRows <= maxRowsPerBrowse
end

-- The full scan is newer than what this visit has seen.
function Planner.ForgetVisitListings()
	gearListings, browsedPrices = {}, {}
	Planner.gearListingsVersion = Planner.gearListingsVersion + 1
end

-- AUCTION_HOUSE_BROWSE_RESULTS_UPDATED has no payload, so all results are read again, like Blizzard's own frame does.
local function rememberListings(browseResults)
	local scan = Planner.GearScan()
	local now, listings, scannedNamed, scanned, isChanged = GetTime(), gearListings, scan and scan.named, scan and scan.suffixed, false
	for _, result in ipairs(browseResults or {}) do
		local itemKey, price = result.itemKey, result.minPrice
		if itemKey and price and price > 0 then
			if itemKey.itemSuffix == 0 then
				if browsedPrices[itemKey.itemID] ~= price and isGear(itemKey.itemID) then
					if not browsedPrices[itemKey.itemID] then Planner.seenGearVersion = Planner.seenGearVersion + 1 end
					browsedPrices[itemKey.itemID], isChanged = price, true
					if scannedNamed then scannedNamed[itemKey.itemID] = price end
				end
			else
				-- Written out: a page has 50 results.
				local key = itemKey.itemID .. ":" .. itemKey.itemLevel .. ":" .. itemKey.itemSuffix
				local listing = listings[key]
				if not listing then
					listings[key], isChanged = { itemKey = itemKey, price = price, seenAt = now }, true
					Planner.seenGearVersion = Planner.seenGearVersion + 1
				else
					isChanged = isChanged or listing.price ~= price
					listing.itemKey, listing.price, listing.seenAt = itemKey, price, now
				end
				if scanned and Planner.randomSuffixes[itemKey.itemSuffix] then scanned[key] = price end
			end
		end
	end
	-- The same prices again (the AH watch asks every few seconds) change no list.
	if isChanged then Planner.gearListingsVersion = Planner.gearListingsVersion + 1 end
end

-- A search of a suffix piece answered: its price now, or nil for none.
local function noteSuffixPrice(itemKey, price)
	local key = listingKey(itemKey)
	Planner.NoteScannedPrice(key, price)
	if gearListings[key] then
		if price then gearListings[key].price = price else gearListings[key] = nil end
		Planner.gearListingsVersion = Planner.gearListingsVersion + 1
	end
end

-- The lowest price of each named piece this visit has seen, by item id.
function Planner.NamedGearPrices()
	return browsedPrices
end

-- { itemKey, price (the lowest buyout), seenAt (GetTime) } by item key.
function Planner.GearListings()
	return gearListings
end

-- A browse's first answer is read once: its next pages come with BROWSE_RESULTS_ADDED. During Auctionator's browse
-- scan BROWSE_RESULTS_UPDATED fires again and again, and a read of every result took up to 86 ms each time.
local isBrowseRead = false
if hooksecurefunc and C_AuctionHouse then
	for _, functionName in ipairs({ "SendBrowseQuery", "SearchForFavorites" }) do
		-- A later browse replaces the bulk search's results too.
		if C_AuctionHouse[functionName] then
			hooksecurefunc(C_AuctionHouse, functionName, function(query)
				isBrowseRead, browsedRows, isBrowseListed, browseSentAt = false, 0, true, GetTime()
				setBlizzardListHears(true)
				isBrowseOfAll = functionName == "SendBrowseQuery" and isQueryOfAll(query)
				if pendingBulk then endBulk(false) end
			end)
		end
	end
end

local function endBlizzardSearch()
	blizzardSearch = nil
	Planner.SendWaitingBuySearch()
	Planner.SellingAuctionReady()
	sendQueuedSearches()
end

local function noteBlizzardSearch(_, searchContext, itemKey, byItemID)
	local search = { searchContext = searchContext, itemKey = itemKey, byItemID = byItemID }
	blizzardSearch = search
	C_Timer.After(5, function()
		if blizzardSearch == search then endBlizzardSearch() end
	end)
end

local function endOpeningSearch()
	isOpeningSearchPending = false
	Planner.SendWaitingBuySearch()
	if not isQueryItemHooked and AuctionHouseFrame and AuctionHouseFrame.QueryItem then
		isQueryItemHooked = true
		hooksecurefunc(AuctionHouseFrame, "QueryItem", Planner.Measured("hook:AH frame search", noteBlizzardSearch))
	end
	Planner.WatchAuctionViews()
	Planner.StartSellingChecks()
	-- Read at each AH visit, whatever the planner shows, for an account with cooldowns.
	if Planner.AccountCooldowns(time())[1] then Planner.RefreshCooldownPrices() end
	sendQueuedSearches()
end

function Planner.HandleListingEvent(event, ...)
	if event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
		local opening = openingCount + 1
		openingCount = opening
		Planner.LogAuction("AH opened")
		isOpeningSearchPending = C_AuctionHouse.HasFavorites() and true or false
		if not isOpeningSearchPending then
			Planner.ReadFavorites({})
			C_Timer.After(0, endOpeningSearch)
		else
			C_Timer.After(5, function()
				if openingCount == opening and isOpeningSearchPending then endOpeningSearch() end
			end)
		end
	elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
		noteBrowseAnswer()
		if not isBrowseRead then
			local browseResults = C_AuctionHouse.GetBrowseResults()
			isBrowseRead = browseResults[1] ~= nil
			isBrowseListed = isBrowseListed and isBrowseRead
			if noteBrowsedRows(#browseResults) then rememberListings(browseResults) end
		end
		if isOpeningSearchPending then
			Planner.ReadFavorites(C_AuctionHouse.GetBrowseResults())
			endOpeningSearch()
		elseif pendingBrowse then
			if not askNextBrowsePage() then answerBrowse() end
		elseif pendingBulk then
			return answerBulk()
		end
	elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
		local added = ...
		local isListed = noteBrowsedRows(#(added or {}))
		if isListed then rememberListings(added) end
		if pendingBrowse and pendingBrowse.pagesAtAsk and not askNextBrowsePage() then answerBrowse() end
		return not isListed
	elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_UPDATED" then
		local answer = ...
		local answerItemID = type(answer) == "table" and answer.itemID or answer
		if blizzardSearch and blizzardSearch.itemKey.itemID == answerItemID then endBlizzardSearch() end
	elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
		if blizzardSearch then blizzardSearch.isDropped = true end
	elseif event == "AUCTION_HOUSE_CLOSED" then
		isOpeningSearchPending, isBrowseRead, blizzardSearch = false, false, nil
		-- A scan stops with the AH, also when Auctionator sends no end: DB updates count again.
		Planner.scanProgress = nil
		browsedRows, isBrowseOfAll = 0, false
		if next(gearListings) or next(browsedPrices) then Planner.ScanPricesChanged() end
		Planner.ForgetVisitListings()
	end
end

----------------------------------------------------------------------------------------------------
-- Prices for the planner's rows: this visit's lowest listing, else Auctionator's. Auctionator saves a price from every
-- AH browse and a vendor's price when its window opens (unlimited stock only).
----------------------------------------------------------------------------------------------------
function Planner.CheckedPriceTime(itemID)
	return checkedAt[itemID]
end

-- The third value is when (time()) for the planner's own check. The fourth is true when that check found none for sale;
-- the price is then Auctionator's older one. The age is read only with isAgeRead.
function Planner.ItemAuctionPrice(itemID, isAgeRead)
	local isNewer = (checkedAt[itemID] or 0) > (Planner.AuctionatorScanTime() or 0)
	if lowestListings[itemID] and isNewer then return lowestListings[itemID], 0, checkedAt[itemID] end
	if checkedPrices[itemID] and isNewer then return checkedPrices[itemID], 0, checkedAt[itemID] end
	local price = Planner.AuctionPrice(itemID)
	return price, price and isAgeRead and Planner.AuctionPriceAge(itemID) or nil, nil, checkedPrices[itemID] == false and isNewer
end

-- What a vendor pays for the item: 0 when none does or it is not loaded.
function Planner.VendorSellPrice(itemID)
	return select(11, C_Item.GetItemInfo(itemID)) or 0
end

-- What count items cost at AH now: the known listings, cheapest first, none under today's lowest price. More than is
-- listed costs the last price, and at least what a vendor pays: a listing under that is gone at once. Nil without a price.
function Planner.AuctionBuyCost(itemID, count)
	local lowest = Planner.ItemAuctionPrice(itemID)
	if not lowest then return nil end
	if count > 0 then costCounts[itemID] = count end
	local left, cost, lastPrice = count, 0, lowest
	for _, listing in ipairs(costListings[itemID] or {}) do
		if left <= 0 then break end
		local taken = math.min(left, listing.count)
		lastPrice = math.max(listing.price, lowest)
		cost, left = cost + taken * lastPrice, left - taken
	end
	if left > 0 then cost = cost + left * math.max(lastPrice, Planner.VendorSellPrice(itemID)) end
	return cost
end

-- The last plan price of each item at this AH, so it holds after a reload: { price, time() } by item id.
local function savedPlanPrices()
	local markets, market = FikaPlannerDB.planPrices or {}, Planner.MarketKey()
	FikaPlannerDB.planPrices = markets
	markets[market] = markets[market] or {}
	return markets[market]
end

function Planner.SavePlanPrice(itemID, price)
	local saved = savedPlanPrices()
	local entry = saved[itemID]
	if entry then entry[1], entry[2] = price, time() else saved[itemID] = { price, time() } end
end

-- The price each to plan with, for when you buy later: the cheapest tenth of all units listed is sold by then, so it
-- counts the units after them. A few cheap ones on top of a big stock never set it. Without a count: the next 100, or as
-- many as a list needed, never past the middle of what is listed. Without known listings the last plan price saved, never under the lowest price.
-- Also returns the cost of count.
function Planner.AuctionPlanPrice(itemID, count)
	local lowest = Planner.ItemAuctionPrice(itemID)
	if not lowest then return nil end
	local listings, each = costListings[itemID], nil
	if listings then
		local skip = math.floor(listings.listed * soonSoldShare)
		local units = count and math.max(1, count) or math.max(1, math.min(math.max(planUnits, planCounts[itemID] or 0), math.ceil(listings.listed / 2) - skip))
		local left, cost, lastPrice = units, 0, lowest
		for _, listing in ipairs(listings) do
			local skipped = math.min(skip, listing.count)
			local taken = math.min(left, listing.count - skipped)
			skip, lastPrice = skip - skipped, math.max(listing.price, lowest)
			cost, left = cost + taken * lastPrice, left - taken
			if left <= 0 then break end
		end
		each = math.ceil((cost + left * lastPrice) / units)
	else
		local saved = savedPlanPrices()[itemID]
		each = saved and time() - saved[2] < savedPlanPriceDays * 86400 and math.max(saved[1], lowest) or lowest
	end
	each = math.max(each, Planner.VendorSellPrice(itemID))
	return each, count and each * count
end

-- What a list needs of an item in all: the path, which has no count, prices that many. Only ever more, so the path and
-- the list never take turns.
function Planner.NotePlanCount(itemID, count)
	if count <= planUnits or count <= (planCounts[itemID] or 0) * 1.2 then return end
	local before = Planner.AuctionPlanPrice(itemID)
	planCounts[itemID] = count
	if Planner.AuctionPlanPrice(itemID) == before then return end
	notePriceChange(itemID)
	Planner.RequestRefresh("prices")
end

-- How many of an item AH has now, without your own; nil until its listings are read this visit.
function Planner.ListedCount(itemID)
	if not Planner.isAuctionHouseOpen or listingsVisit[itemID] ~= Planner.auctionVisit then return nil end
	if Planner.IsSoldOutAtAuction(itemID) or not costListings[itemID] then return 0 end
	return costListings[itemID].listed
end

-- What count of an item cost: now at AH once its listings are read, else when you get there.
function Planner.AuctionCost(itemID, count)
	if Planner.IsBuyCostKnown(itemID) then return Planner.AuctionBuyCost(itemID, count) end
	return (select(2, Planner.AuctionPlanPrice(itemID, count)))
end

-- The name in an item link, with its random suffix: "Merciless Greaves of the Bandit".
function Planner.LinkName(itemLink)
	local name = itemLink and itemLink:match("%[(.-)%]")
	return name ~= "" and name or nil
end

-- True when the link is a random-suffix copy: a suffix id in the link (item:id:enchant:gems x4:suffix), or a name that
-- is not the base item's. Such a copy is priced by its own name, never by its item id (the cheapest of every suffix).
function Planner.IsSuffixLink(itemLink, itemID)
	local suffixID = tonumber(itemLink:match("item:%-?%d*:%-?%d*:%-?%d*:%-?%d*:%-?%d*:%-?%d*:(%-?%d+)"))
	if suffixID and suffixID ~= 0 then return true end
	local name, baseName = Planner.LinkName(itemLink), C_Item.GetItemInfo(itemID)
	return name ~= nil and baseName ~= nil and name ~= baseName
end

-- A random-suffix copy's price: the lowest listing of its name in the item's last search, else none. Never Auctionator's:
-- it keeps one price per gear item id, the cheapest of every suffix.
function Planner.SuffixAuctionPrice(itemID, name)
	return (lowestByLinkName[itemID] or {})[name]
end

-- True once a gear search of the item answered this session: a suffix it did not list is then not for sale.
function Planner.IsSuffixSearched(itemID)
	return lowestByLinkName[itemID] ~= nil
end

function Planner.VendorPrice(itemID)
	local api = auctionatorApi()
	if not (api and api.GetVendorPriceByItemID) then return nil end
	local isRead, price = pcall(api.GetVendorPriceByItemID, Planner.addonName, itemID)
	return isRead and price or nil
end

-- The age (nil for a vendor price) only with isAgeRead. The AH price counts when the AH is cheaper, or no vendor
-- price is saved yet.
function Planner.ReagentPrice(reagent, isAgeRead)
	local auctionPrice, age = Planner.AuctionPlanPrice(reagent.itemID), nil
	if isAgeRead then age = select(2, Planner.ItemAuctionPrice(reagent.itemID, true)) end
	local vendorPrice = reagent.vendor and Planner.VendorPrice(reagent.itemID)
	if vendorPrice and not (reagent.isAuctionCheaper and auctionPrice and auctionPrice < vendorPrice) then return vendorPrice, nil end
	return auctionPrice, auctionPrice and age
end

function Planner.IsBoughtAtAuction(row)
	return not row.vendor or row.isAuctionCheaper == true
end

-- Reagents you have count too (you could sell them).
function Planner.CraftCost(rows)
	local cost = { craft = 0, toBuy = 0, maxAge = 0 }
	for _, row in ipairs(rows) do
		local price, age = Planner.ReagentPrice(row, true)
		if price then
			cost.craft = cost.craft + price * row.need
			cost.toBuy = cost.toBuy + price * row.buy
			cost.maxAge = math.max(cost.maxAge, age or 0)
		elseif not cost.unpriced then
			cost.unpriced = row
		end
	end
	return cost
end

-- A craft's AH sales must earn this much more than the vendor in all, or a few copper each is not worth posting.
local minAuctionGain = 4000

-- "ah" when the AH price after the 5% cut is at least the margin (15% by default) above the vendor sell price, to pay
-- for the deposit and the effort; above a disenchant's worth (restWay "de") any amount will do, since its materials
-- sell at AH too. With auctionCount (the crafts sold at AH, not All) they must also earn 40s more in all. Else
-- "vendor": the rest way.
function Planner.SellWay(auctionNet, restValue, auctionCount, restWay)
	if not auctionNet then return restValue and "vendor" or nil end
	if not restValue then return "ah" end
	local isOverMargin
	if restWay == "de" then
		isOverMargin = auctionNet > restValue
	else
		isOverMargin = auctionNet >= restValue * (1 + FikaPlannerDB.settings.auctionMarginOverVendor)
	end
	local isWorthPosting = not (auctionCount and auctionCount < math.huge) or (auctionNet - restValue) * auctionCount >= minAuctionGain
	return isOverMargin and isWorthPosting and "ah" or "vendor"
end

-- A craft never listed at AH is guessed to earn its reagents plus the markup (half by default), after the cut.
-- Like Auctionator's "Profit", with the rest way added. Returns the value (nil without any price), "ah", "vendor" or
-- "de", the AH price after the cut, the vendor's sell price, whether the AH price is the never-listed guess (only with
-- reagentCost, the craft's reagents in copper), the rest value and the rest way ("vendor" or "de"). The rest way reads
-- the item's bind type: a bind on pickup item counts as soulbound (a craft needs the crafter's own Enchanting).
-- auctionCount: the crafts sold at AH, for SellWay.
-- suffixName: a random-suffix copy to sell (Planner.SuffixAuctionPrice), priced as itself.
function Planner.SaleValue(itemID, reagentCost, auctionCount, suffixName)
	local auctionPrice
	if suffixName then auctionPrice = Planner.SuffixAuctionPrice(itemID, suffixName) else auctionPrice = Planner.ItemAuctionPrice(itemID) end
	local isGuess = not auctionPrice and reagentCost ~= nil and Planner.AuctionListingState(itemID) == "never"
	if isGuess then auctionPrice = reagentCost * (1 + FikaPlannerDB.settings.neverListedMarkup) / (1 - Planner.auctionCut) end
	local vendorSellPrice, _, _, bindType = select(11, C_Item.GetItemInfo(itemID))
	vendorSellPrice = vendorSellPrice and vendorSellPrice > 0 and vendorSellPrice or nil
	local restValue, restWay = Planner.RestWay(itemID, vendorSellPrice, bindType == 1)
	local auctionNet = auctionPrice and auctionPrice * (1 - Planner.auctionCut)
	local sellsTo = Planner.SellWay(auctionNet, restValue, auctionCount, restWay)
	-- A never-listed guess never beats a known disenchant worth.
	if sellsTo == "vendor" or (isGuess and restWay == "de") then sellsTo = restWay end
	return sellsTo == "ah" and auctionNet or restValue, sellsTo, auctionNet, vendorSellPrice, isGuess, restValue, restWay
end

-- A catch you open (Planner.catchContents): what one is worth on average, each content item's chance times its average
-- count at today's SaleValue, plus average coins; items: { { itemID, chance, worth } }. nil for any other item.
local containerValues = {}
function Planner.ContainerValue(itemID)
	local contents = Planner.catchContents and Planner.catchContents[itemID]
	if not contents then return nil end
	-- A content's value can be a disenchant's worth: the disenchant version is part of the key.
	local disenchantVersion = Planner.DisenchantVersion()
	if containerValues.version ~= Planner.priceVersion or containerValues.disenchantVersion ~= disenchantVersion then
		containerValues = { version = Planner.priceVersion, disenchantVersion = disenchantVersion }
	end
	local cached = containerValues[itemID]
	if cached then return cached end
	cached = { average = (contents.coinsMin + contents.coinsMax) / 2, items = {} }
	local items = contents.items
	for index = 1, #items, 4 do
		local contentID, chance, countMin, countMax = items[index], items[index + 1], items[index + 2], items[index + 3]
		local value = Planner.SaleValue(contentID)
		local worth = value and value * chance / 100 * (countMin + countMax) / 2
		cached.average = cached.average + (worth or 0)
		cached.items[#cached.items + 1] = { itemID = contentID, chance = chance, worth = worth }
	end
	containerValues[itemID] = cached
	return cached
end

-- What a catch is worth: a container's average contents, else its SaleValue.
function Planner.CatchValue(itemID)
	local container = Planner.ContainerValue(itemID)
	if container then return container.average > 0 and container.average or nil end
	return (Planner.SaleValue(itemID))
end

-- A vendor (Auctionator's saved price, else the data's) unless the AH sells it for less. Returns the price and the place.
function Planner.BuyPrice(itemID, isVendorItem, dataVendorPrice)
	local auctionPrice = Planner.AuctionPlanPrice(itemID)
	local vendorPrice = isVendorItem and (Planner.VendorPrice(itemID) or dataVendorPrice) or nil
	if vendorPrice and not (auctionPrice and auctionPrice < vendorPrice) then return vendorPrice, "vendor" end
	if auctionPrice then return auctionPrice, "ah" end
end

function Planner.PriceAgeText(days)
	if days and days >= 2 then return "AH prices up to " .. days .. " days old" end
end

-- Like "388 at the AH · 6s 93c each". Also the line total in copper and whether to buy at the AH. A vendor reagent the
-- AH sells for less counts as an AH one. "4 bought, in your mail" when the mail covers the rest; nil when you have enough.
function Planner.ReagentBuyText(row)
	if row.buy == 0 then
		if (row.inMail or 0) > 0 then return row.inMail .. " bought, in your mail", nil, false end
		return nil
	end
	local price, age = Planner.ReagentPrice(row, true)
	local isAtAuction = Planner.IsBoughtAtAuction(row) and not (row.vendor and price and age == nil)
	local total = price and (isAtAuction and Planner.AuctionCost(row.itemID, row.buy) or price * row.buy)
	local priceText = total and (Planner.Style.GoldText(math.ceil(total / row.buy)) .. " each") or "no price yet"
	return row.buy .. (isAtAuction and " at AH · " or " from a vendor · ") .. priceText, total, isAtAuction
end

----------------------------------------------------------------------------------------------------
-- Buying from a planner row, like Blizzard_AuctionHouseBuyDialog.lua. Both purchase calls need a hardware event, so they
-- run only in a click, never in combat. ItemsInMail counts bought items until taken, so a row does not offer it again.
----------------------------------------------------------------------------------------------------
local purchase, isStartingOwnPurchase
-- The API docs mark only the start of a commodity purchase as needing a click, so Quick Buy and a one-click Buy confirm
-- when the price comes. True once such a confirm got no answer: from then on (until a reload) Quick Buy's next press or
-- the dialog's Buy confirms.
local isConfirmByPress = false
-- A one-click Buy this soon after the last one was meant for the item before it: the button just moved on.
local oneClickGapSeconds = 0.5
local lastBoughtAt = -math.huge
-- A real total this much above what the row showed gets a warning in the dialog.
local priceWarningRatio = 1.2
local answerSeconds = 10

-- state: "quoting", "searching", "confirm", "buying" or "failed". itemKey: a listing with its suffix from the Gear panel.
function Planner.Purchase()
	return purchase
end

local function isActive()
	return purchase ~= nil and purchase.state ~= "failed"
end

function Planner.IsPurchaseActive()
	return isActive()
end

-- A row of the buy table on its way: no search goes before its confirm (sendQueuedSearches).
function Planner.IsTickedPurchaseActive()
	return isActive() and purchase.isTicked == true and purchase.isCommodity
end

-- The searches a ticked purchase held go once it ended; after a fight the main event frame sends them.
local function sendHeldSearches()
	if not InCombatLockdown() then sendQueuedSearches() end
end

function Planner.BuyBlocker()
	if not Planner.isAuctionHouseOpen then return "Open the Auction House" end
	if InCombatLockdown() then return "Not in combat" end
	if isActive() then return "Finish the other purchase first" end
end

function Planner.IsPriceJump(shownTotal, totalPrice)
	return shownTotal ~= nil and shownTotal > 0 and totalPrice > shownTotal * priceWarningRatio
end

local function isCommodity(itemID)
	local info = C_AuctionHouse.GetItemKeyInfo(C_AuctionHouse.MakeItemKey(itemID))
	if info then return info.isCommodity end
	-- Not loaded yet: commodities are the items that stack.
	return (select(8, C_Item.GetItemInfo(itemID)) or 1) > 1
end

function Planner.IsCommodityItem(itemID)
	return C_AuctionHouse ~= nil and isCommodity(itemID)
end

-- The Buy buttons a redraw grayed during the purchase come back with the next one.
local function fail(message)
	if purchase.isQuick then
		purchase = nil
		Planner.QuickBuyEnded(message)
		Planner.RequestRefresh("buy")
		return
	end
	-- The buy table says it on the row. A confirm without an answer still waits in the dialog: AH may sell it late.
	if purchase.isTicked then
		local ended = purchase
		-- What does not stack goes through the dialog, which then says why.
		if ended.isCommodity and not ended.isAnswerLate then purchase = nil end
		Planner.BuyTableFailed(ended, message)
		if not purchase then
			sendHeldSearches()
			Planner.ShowBuyDialog()
			Planner.RequestRefresh("buy")
			return
		end
	end
	purchase.state, purchase.message = "failed", message
	if purchase.isTicked then sendHeldSearches() end
	Planner.ShowBuyDialog()
	Planner.RequestRefresh("buy")
end

local function failUnlessAnswered(state, message)
	local waiting = purchase
	waiting.requestNumber = (waiting.requestNumber or 0) + 1
	local requestNumber = waiting.requestNumber
	C_Timer.After(answerSeconds, function()
		if purchase == waiting and waiting.state == state and waiting.requestNumber == requestNumber then
			if state == "buying" and (waiting.isQuick or waiting.isOneClick and not waiting.isAsked) then isConfirmByPress = true end
			-- AH may still sell it after this: a late answer counts it as bought (HandleBuyEvent).
			waiting.isAnswerLate = state == "buying"
			fail(waiting.errorMessage or message)
		end
	end)
end

-- Each entry keeps the bag count it last saw: what the bags gain came from the mail. Runs on every bag update, so a
-- closed window misses nothing.
function Planner.ItemsInMail()
	local planSettings = Planner.PlanSettings()
	local bought = planSettings.boughtInMail or {}
	local counts = {}
	if next(bought) == nil then return counts end
	local bagCounts = Planner.CountBagItems()
	for itemID, entry in pairs(bought) do
		local bags = bagCounts[itemID] or 0
		entry.count = entry.count - math.max(0, bags - entry.bagCount)
		entry.bagCount = bags
		if entry.count > 0 then counts[itemID] = entry.count else bought[itemID] = nil end
	end
	return counts
end

-- A letter to a saved character counts as that character's until its mailbox shows it: a list of { time, items = item id to
-- count } per GUID. MAIL_SEND_SUCCESS keeps the noted attachments, MAIL_FAILED drops them.
local pendingSentMail
-- Longer on its way than this and not in the inbox: it was taken or sent back without the addon.
local maxDeliverySeconds = 2 * 3600

-- Item id to count of the letters still on their way, or nil.
function Planner.SentMailCounts(guid)
	local letters = FikaPlannerDB.sentMail and FikaPlannerDB.sentMail[guid]
	if not letters then return nil end
	local counts = {}
	for _, letter in ipairs(letters) do
		for itemID, count in pairs(letter.items) do counts[itemID] = (counts[itemID] or 0) + count end
	end
	return counts
end

-- Whether a mail is from one of your characters, and whose GUID that is: by full name, with or without a realm after it, or by
-- first name alone (no GUID when two share it).
function Planner.SenderCharacter(sender)
	local function normalized(text) return ((text or ""):lower():gsub("[%s%-]", "")) end
	local wanted, withoutRealm = normalized(sender), normalized((sender or ""):match("^(.*)%-[^%-]*$"))
	if wanted == "" then return false end
	local byFirstName, firstNameCount = nil, 0
	for guid, character in pairs(FikaPlannerDB.characters) do
		local fullName = normalized(character.fullName)
		if fullName ~= "" and (wanted == fullName or withoutRealm == fullName) then return true, guid end
		if wanted == normalized(character.name) then byFirstName, firstNameCount = guid, firstNameCount + 1 end
	end
	return firstNameCount > 0, firstNameCount == 1 and byFirstName or nil
end

-- The logged-in character's inbox was read: a letter that shows in it is no longer on its way. A late one stays, so nobody
-- buys the same again. inbox: { sender, sentAt, counts } per mail. isWhole: the game shows 50 mails at most.
function Planner.SettleSentMail(inbox, isWhole)
	local guid, clockNow = UnitGUID("player"), time()
	local letters = FikaPlannerDB.sentMail and FikaPlannerDB.sentMail[guid]
	if not letters then return end
	local function isSame(counts, items)
		for itemID, count in pairs(counts) do if items[itemID] ~= count then return false end end
		for itemID in pairs(items) do if not counts[itemID] then return false end end
		return true
	end
	local onTheirWay, matched = {}, {}
	for _, letter in ipairs(letters) do
		-- Of equal mails the oldest one that is not older than the letter: the inbox has the newest first. A minute of room:
		-- the mail's age comes in fractions of a day.
		local found
		for index, mail in ipairs(inbox) do
			if not matched[index] and mail.sentAt >= letter.time - 60 and (not found or mail.sentAt < inbox[found].sentAt) and isSame(mail.counts, letter.items)
				and Planner.SenderCharacter(mail.sender) then
				found = index
			end
		end
		if found then matched[found] = true end
		if not found and not (isWhole and clockNow - letter.time > maxDeliverySeconds) then onTheirWay[#onTheirWay + 1] = letter end
	end
	if #onTheirWay == #letters then return end
	FikaPlannerDB.sentMail[guid] = onTheirWay[1] and onTheirWay or nil
	Planner.bagsVersion = Planner.bagsVersion + 1
end

-- The full name (with or without the realm), else a first name only one saved character has. Nil for anyone else.
function Planner.SavedCharacterGUID(recipientName)
	if not recipientName or recipientName == "" then return nil end
	local function normalized(text) return (text:lower():gsub("[%s%-]", "")) end
	local wanted = normalized(recipientName)
	local byFirstName, firstNameCount = nil, 0
	local ownGUID = UnitGUID("player")
	for guid, character in pairs(FikaPlannerDB.characters) do
		if guid ~= ownGUID then
			local fullName = character.fullName or character.name
			if fullName and (normalized(fullName) == wanted or (character.realm and normalized(fullName .. character.realm) == wanted)) then return guid end
			if character.name and normalized(character.name) == wanted then byFirstName, firstNameCount = guid, firstNameCount + 1 end
		end
	end
	return firstNameCount == 1 and byFirstName or nil
end

local function noteSentMail(recipientName)
	pendingSentMail = nil
	local guid = Planner.SavedCharacterGUID(recipientName)
	if not guid then return end
	local items = {}
	for index = 1, ATTACHMENTS_MAX_SEND or 12 do
		local _, itemID, _, count = GetSendMailItem(index)
		if itemID then items[itemID] = (items[itemID] or 0) + (count or 1) end
	end
	if next(items) then pendingSentMail = { guid = guid, items = items } end
end

-- Only a click sends mail, so the hook runs after the game's SendMail.
function Planner.HookSendMail()
	if SendMail and hooksecurefunc then hooksecurefunc("SendMail", Planner.Measured("hook:send mail", noteSentMail)) end
end

function Planner.HandleMailEvent(event)
	local sent = pendingSentMail
	pendingSentMail = nil
	Planner.CooldownMailAnswered(event == "MAIL_SEND_SUCCESS")
	if event ~= "MAIL_SEND_SUCCESS" or not sent then return end
	FikaPlannerDB.sentMail = FikaPlannerDB.sentMail or {}
	FikaPlannerDB.sentMail[sent.guid] = FikaPlannerDB.sentMail[sent.guid] or {}
	table.insert(FikaPlannerDB.sentMail[sent.guid], { time = time(), items = sent.items })
	Planner.bagsVersion = Planner.bagsVersion + 1
	-- The reagents left your bags for the crafter's mail.
	if not InCombatLockdown() then Planner.CooldownSupply(time()) end
	Planner.RequestRefresh("mail")
end

-- itemID to the bagsVersion of its last buy. A Buy's request has the bagsVersion its count was worked out at.
local boughtAtVersion = {}

-- True when the item was bought after the button worked out what to buy: it is stale until the next redraw, and a click
-- on it would buy the same again.
function Planner.IsBoughtSince(request)
	return request.bagsVersion ~= nil and (boughtAtVersion[request.itemID] or 0) > request.bagsVersion
end

-- Whether the pieces of an item bought and still in the mail include one with this random suffix. One bought before the
-- suffix was noted counts as any.
function Planner.IsSuffixInMail(itemID, suffixID)
	local entry = (Planner.PlanSettings().boughtInMail or {})[itemID]
	return not (entry and entry.suffixIDs) or entry.suffixIDs[suffixID] ~= nil
end
-- The random suffixes of an item bought and still in the mail: suffix id to item level.
function Planner.SuffixesInMail(itemID)
	local entry = (Planner.PlanSettings().boughtInMail or {})[itemID]
	return entry and entry.suffixIDs or {}
end

local function recordBought(itemID, count, itemKey)
	Planner.ItemsInMail()
	local planSettings = Planner.PlanSettings()
	planSettings.boughtInMail = planSettings.boughtInMail or {}
	local entry = planSettings.boughtInMail[itemID] or { count = 0, bagCount = Planner.CountBagItems()[itemID] or 0 }
	if itemKey and (entry.count == 0 or entry.suffixIDs) then
		entry.suffixIDs = entry.suffixIDs or {}
		entry.suffixIDs[itemKey.itemSuffix] = itemKey.itemLevel
	end
	entry.count = entry.count + count
	planSettings.boughtInMail[itemID] = entry
	Planner.bagsVersion = Planner.bagsVersion + 1
	boughtAtVersion[itemID] = Planner.bagsVersion
end

-- The listings without their count cheapest units.
local function withoutCheapest(listings, count)
	local rest = {}
	for _, listing in ipairs(listings) do
		local taken = math.min(count, listing.count)
		count = count - taken
		if listing.count > taken then rest[#rest + 1] = { price = listing.price, count = listing.count - taken } end
	end
	return rest
end

-- The bought units leave the known listings, so the rest is priced without them. All bought: the next cost at least the
-- last price.
local function takeBoughtListings(itemID, count)
	local listings = costListings[itemID]
	if not listings then return end
	local rest = withoutCheapest(listings, count)
	if not rest[1] then rest[1] = { price = listings[#listings].price, count = 1 } end
	rest.listed = math.max(1, listings.listed - count)
	rest.isBoughtOut = listings.listed <= count
	costListings[itemID] = rest
	notePriceChange(itemID)
end

-- None at AH now: the last search found none, or you bought them all since. The old price stays for the path.
function Planner.IsSoldOutAtAuction(itemID)
	local _, _, _, isNoneNow = Planner.ItemAuctionPrice(itemID)
	return isNoneNow or costListings[itemID] ~= nil and costListings[itemID].isBoughtOut == true
end

-- The server's total is what they really cost, so the list shows it too, also after Cancel: as two prices a copper apart
-- that add up to it, before the known listings past that count. Without known listings it says nothing of the rest.
local function noteQuote(itemID, count, total)
	local known = costListings[itemID]
	if not known or Planner.AuctionBuyCost(itemID, count) == total then return end
	local each, dearer = math.floor(total / count), total % count
	local listings = { { price = each, count = count - dearer }, listed = math.max(count, known.listed) }
	if dearer > 0 then listings[2] = { price = each + 1, count = dearer } end
	for _, listing in ipairs(withoutCheapest(known, count)) do
		-- One cheaper than the quote is sold: the quote would have taken it.
		if listing.price >= each then listings[#listings + 1] = listing end
	end
	costListings[itemID] = listings
	-- A lowest price above the quote is an old one.
	if each < (Planner.ItemAuctionPrice(itemID) or math.huge) then rememberChecked(itemID, each) end
	notePriceChange(itemID)
end

local function succeed()
	recordBought(purchase.itemID, purchase.count, purchase.itemKey)
	if not purchase.itemKey then Planner.NoteScannedPrice(purchase.itemID, nil) end
	if browsedPrices[purchase.itemID] then
		browsedPrices[purchase.itemID] = nil
		Planner.gearListingsVersion = Planner.gearListingsVersion + 1
	end
	if purchase.isCommodity then takeBoughtListings(purchase.itemID, purchase.count) end
	-- The bought listings are gone: an open row searches its item again.
	buyListings[purchase.itemID] = nil
	if Planner.OpenBuyItemID() == purchase.itemID then Planner.SearchLowestListings({ purchase.itemID }, true) end
	-- The listing's price was this auction's; the next one costs more, so the panel drops it until a new search.
	if purchase.itemKey then
		noteSuffixPrice(purchase.itemKey, nil)
	end
	Planner.Print(string.format("bought %s for %s. In your mail.",
		purchase.count > 1 and (purchase.count .. " " .. purchase.name) or purchase.name, Planner.Style.GoldText(purchase.totalPrice)))
	PlaySound(SOUNDKIT.LOOT_WINDOW_COIN_SOUND)
	local bought = purchase
	purchase, lastBoughtAt = nil, GetTime()
	if bought.isQuick then Planner.QuickBuyBought(bought) end
	if bought.isTicked then
		Planner.BuyTableBought(bought)
		sendHeldSearches()
	end
	Planner.ShowBuyDialog()
	Planner.RequestRefresh("buy")
	Planner.RequestRefresh("bags")
	-- It is in the mail: no bag event tells the refill notice.
	Planner.RequestRefillCheck()
end

-- Gear gets the sell search with item level and suffix cleared. Patterns search their own item key: a sell search with
-- the item level MakeItemKey fills in gets an empty answer. Waits while the AH is busy or the key info is not loaded.
local function sendItemSearch()
	local auctionHouse = C_AuctionHouse
	local searchKey = purchase.itemKey or auctionHouse.MakeItemKey(purchase.itemID)
	local keyInfo = auctionHouse.GetItemKeyInfo(searchKey)
	-- A search of the AH's own frame goes first: a message sent before its answer leaves it on "Searching...".
	purchase.isSearchWaiting = not (auctionHouse.IsThrottledMessageSystemReady() and keyInfo) or Planner.IsBlizzardSearchPending() or Planner.IsSellSending()
	if purchase.isSearchWaiting then return end
	local sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false } }
	if not purchase.itemKey and keyInfo.isEquipment then
		auctionHouse.SendSellSearchQuery({ itemID = purchase.itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, sorts, true)
	else
		auctionHouse.SendSearchQuery(searchKey, sorts, true)
	end
end

-- A Buy search that waited for the AH's own search goes now.
function Planner.SendWaitingBuySearch()
	if purchase and purchase.state == "searching" and purchase.isSearchWaiting then sendItemSearch() end
end

-- shownTotal: the total the row showed, or nil. bagsVersion: see Planner.IsBoughtSince. itemKey: buy that listing's item and suffix only. isQuick: Quick Buy,
-- no dialog, bought at once when the server's total is at most maxTotal. isOneClick: no dialog unless isOneClickPrice says to ask.
-- isTicked: a row of the buy table, which shows AH usual and the vendor's price and never asks.
function Planner.StartPurchase(request)
	if Planner.BuyBlocker() or Planner.IsBoughtSince(request) then return false end
	-- A dialog still showing a failed purchase closes first: closing it later would cancel this one.
	if request.isOneClick and GetTime() - lastBoughtAt < oneClickGapSeconds then return false end
	if request.isQuick or request.isOneClick then Planner.CancelPurchase() end
	purchase = { itemID = request.itemID, itemKey = request.itemKey, name = request.name, count = request.count, shownTotal = request.shownTotal,
		vendorTotal = request.vendorTotal, isQuick = request.isQuick, isOneClick = request.isOneClick, isTicked = request.isTicked, maxTotal = request.maxTotal, isCommodity = not request.itemKey and isCommodity(request.itemID) }
	if purchase.isCommodity then
		purchase.state = "quoting"
		isStartingOwnPurchase = true
		C_AuctionHouse.StartCommoditiesPurchase(request.itemID, request.count)
		isStartingOwnPurchase = false
		failUnlessAnswered("quoting", "The Auction House did not answer. Try again.")
	else
		purchase.state, purchase.count = "searching", 1
		sendItemSearch()
		failUnlessAnswered("searching", "The Auction House did not answer. Try again.")
	end
	Planner.ShowBuyDialog()
	return true
end

-- COMMODITY_PRICE_UPDATED does not say which item. When Auctionator or the AH's own frame starts a quote, it is no
-- longer ours, so a Buy would confirm the wrong price.
if hooksecurefunc and C_AuctionHouse and C_AuctionHouse.SetFavoriteItem then
	hooksecurefunc(C_AuctionHouse, "SetFavoriteItem", Planner.Measured("hook:favorite item", function(itemKey, isFavorite)
		Planner.NoteFavorite(itemKey, isFavorite)
	end))
end
if hooksecurefunc and C_AuctionHouse and C_AuctionHouse.StartCommoditiesPurchase then
	hooksecurefunc(C_AuctionHouse, "StartCommoditiesPurchase", function()
		if isStartingOwnPurchase or not (purchase and purchase.isCommodity) then return end
		if purchase.state == "quoting" or purchase.state == "confirm" then
			fail("Another purchase started at the Auction House. Nothing was bought.")
		end
	end)
end

function Planner.ConfirmPurchase()
	if not (purchase and purchase.state == "confirm") or InCombatLockdown() or purchase.totalPrice > GetMoney() then return end
	purchase.state = "buying"
	if purchase.isCommodity then
		C_AuctionHouse.ConfirmCommoditiesPurchase(purchase.itemID, purchase.count)
	else
		C_AuctionHouse.PlaceBid(purchase.auctionID, purchase.totalPrice)
	end
	failUnlessAnswered("buying", "No answer from the Auction House. Look in your mail before you buy again.")
	Planner.ShowBuyDialog()
end

-- A purchase already sent keeps waiting for its answer, so it is still counted.
function Planner.CancelPurchase()
	if not purchase or purchase.state == "buying" then return end
	if purchase.isCommodity and (purchase.state == "quoting" or purchase.state == "confirm") then C_AuctionHouse.CancelCommoditiesPurchase() end
	local isQuick, isTicked = purchase.isQuick, purchase.isTicked
	purchase = nil
	if isQuick then Planner.QuickBuyEnded() end
	if isTicked then sendHeldSearches() end
	Planner.ShowBuyDialog()
	Planner.RequestRefresh("buy")
end

-- What the total is over AH usual for the count: AH usual's total when it is a price jump over it, else nil.
function Planner.UsualTotalJumped(itemID, count, total)
	local usual = Planner.WatchUsualPrice(itemID)
	return usual and Planner.IsPriceJump(usual * count, total) and usual * count or nil
end

-- A one-click Buy confirms by itself: the total is what the button showed or less, your gold pays it, no vendor sells it
-- for less, AH usual is known from 3 earlier days or more and it is not far over it. Anything else asks in the dialog.
local function isOneClickPrice()
	if not (purchase.isOneClick and not isConfirmByPress and purchase.shownTotal ~= nil and purchase.totalPrice <= purchase.shownTotal
		and purchase.totalPrice <= GetMoney()) then return false end
	return purchase.isTicked or not Planner.IsVendorCheaper(purchase) and Planner.ItemUsualPrice(purchase.itemID) ~= nil
		and not Planner.UsualTotalJumped(purchase.itemID, purchase.count, purchase.totalPrice)
end

local function cheapestListing(itemKey)
	local cheapest
	for index = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) do
		local result = C_AuctionHouse.GetItemSearchResultInfo(itemKey, index)
		if result and result.buyoutAmount and not result.containsOwnerItem and (not cheapest or result.buyoutAmount < cheapest.buyoutAmount) then
			cheapest = result
		end
	end
	return cheapest
end

function Planner.HandleBuyEvent(event, ...)
	if event == "BAG_UPDATE_DELAYED" then
		Planner.ItemsInMail()
		return
	end
	if not purchase then return end
	local state = purchase.state
	if event == "AUCTION_HOUSE_CLOSED" or event == "PLAYER_REGEN_DISABLED" then
		if state == "buying" then return end
		Planner.CancelPurchase()
	elseif (event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" or event == "ITEM_KEY_ITEM_INFO_RECEIVED") and state == "searching" and purchase.isSearchWaiting then
		sendItemSearch()
	elseif event == "COMMODITY_PRICE_UPDATED" and purchase.isCommodity and (state == "quoting" or state == "confirm" or state == "buying") then
		purchase.unitPrice, purchase.totalPrice = ...
		noteQuote(purchase.itemID, purchase.count, purchase.totalPrice)
		-- Quick Buy never pays more than its search showed, and a price that changed after its confirm bought nothing.
		if purchase.isQuick and (state == "buying" or purchase.totalPrice > purchase.maxTotal) then
			C_AuctionHouse.CancelCommoditiesPurchase()
			fail("Someone was faster. Nothing was bought.")
			return
		end
		if purchase.isTicked and not isConfirmByPress and (state ~= "quoting" or not isOneClickPrice()) then
			C_AuctionHouse.CancelCommoditiesPurchase()
			purchase.isPriceChanged = purchase.totalPrice <= GetMoney()
			fail(purchase.isPriceChanged and "The price went up." or "Not enough gold.")
			return
		end
		-- After Buy the server answers a changed price this way and buys nothing, so the user confirms again.
		if state == "buying" then purchase.isPriceChanged = true end
		purchase.state = "confirm"
		-- The server holds the price a short time; a Buy after that would fail. A new price starts a new time.
		purchase.quoteNumber = (purchase.quoteNumber or 0) + 1
		local quoted, quoteNumber, seconds = purchase, purchase.quoteNumber, C_AuctionHouse.GetQuoteDurationRemaining()
		if seconds > 0 then
			C_Timer.After(seconds, function()
				if purchase == quoted and quoted.state == "confirm" and quoted.quoteNumber == quoteNumber then
					C_AuctionHouse.CancelCommoditiesPurchase()
					fail("The price ran out. Click Buy again for a new one.")
				end
			end)
		end
		if purchase.isQuick and not isConfirmByPress or state == "quoting" and isOneClickPrice() then
			Planner.ConfirmPurchase()
			return
		end
		Planner.ShowBuyDialog()
	elseif event == "COMMODITY_PRICE_UNAVAILABLE" and purchase.isCommodity and (state == "quoting" or state == "confirm" or state == "buying") then
		if purchase.isQuick then
			fail("Someone was faster. Nothing was bought.")
			return
		end
		-- Fewer listed than the path needs: quote what is listed, once.
		local isRead, listed = pcall(C_AuctionHouse.GetCommoditySearchResultsQuantity, purchase.itemID)
		if state == "quoting" and not purchase.isReduced and isRead and listed and listed > 0 and listed < purchase.count then
			local share = listed / purchase.count
			purchase.count, purchase.isReduced = listed, true
			purchase.shownTotal = purchase.shownTotal and math.floor(purchase.shownTotal * share + 0.5)
			purchase.vendorTotal = purchase.vendorTotal and math.floor(purchase.vendorTotal * share + 0.5)
			isStartingOwnPurchase = true
			C_AuctionHouse.StartCommoditiesPurchase(purchase.itemID, listed)
			isStartingOwnPurchase = false
			failUnlessAnswered("quoting", "The Auction House did not answer. Try again.")
			Planner.ShowBuyDialog()
			return
		end
		purchase.isCountShort = true
		fail("Not that many for sale now. Nothing was bought.")
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" and state == "searching" then
		local itemKey = ...
		-- A listing is its full item key: another item level of the same item and suffix is another listing.
		if itemKey.itemID ~= purchase.itemID or (purchase.itemKey and (itemKey.itemSuffix ~= purchase.itemKey.itemSuffix
			or itemKey.itemLevel ~= purchase.itemKey.itemLevel)) then return end
		if isMissingAnswer(itemKey, false) then
			sendItemSearch()
			return
		end
		local cheapest = cheapestListing(itemKey)
		if purchase.itemKey then noteSuffixPrice(purchase.itemKey, cheapest and cheapest.buyoutAmount)
		else rememberChecked(purchase.itemID, cheapest and cheapest.buyoutAmount) end
		if not cheapest then
			fail("No listing with a buyout from another player now.")
			return
		end
		purchase.auctionID, purchase.totalPrice, purchase.unitPrice = cheapest.auctionID, cheapest.buyoutAmount, cheapest.buyoutAmount
		purchase.state = "confirm"
		Planner.ShowBuyDialog()
	elseif event == "COMMODITY_PURCHASE_SUCCEEDED" and (state == "buying" or purchase.isAnswerLate) and purchase.isCommodity then
		succeed()
	elseif event == "COMMODITY_PURCHASE_FAILED" and (state == "buying" or state == "confirm") and purchase.isCommodity then
		fail("The purchase failed. Nothing was bought.")
	elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" and (state == "buying" or purchase.isAnswerLate) and ... == purchase.auctionID then
		succeed()
	elseif event == "AUCTION_HOUSE_SHOW_ERROR" and state == "buying" and not purchase.isCommodity then
		-- The AH can show its error and still sell, so keep waiting for the purchase.
		purchase.errorMessage = "The Auction House showed an error. It may still have sold: look in your mail before you buy again."
	end
end

----------------------------------------------------------------------------------------------------
-- Posting from the Sell view, at the tile's price, for the shortest duration. PostCommodity and PostItem need a hardware event, so
-- they run only in the click, never in combat. AH close or combat cancels a post not sent yet.
----------------------------------------------------------------------------------------------------
local post
-- The shortest duration (AUCTION_DURATION_ONE): the smallest deposit.
local postDuration = 1

-- state: "confirm", "posting" or "failed".
function Planner.Post()
	return post
end

function Planner.PostBlocker()
	if not Planner.isAuctionHouseOpen then return "Open the Auction House" end
	if InCombatLockdown() then return "Not in combat" end
	if Planner.IsSellSending() then return "Waits for the last post or cancel" end
end
function Planner.IsDialogPosting()
	return post ~= nil and post.state == "posting"
end

-- An item (not a commodity) posted under 1 silver kept AH busy until a relog (spec/selling.md, "What runs by itself").
function Planner.PostablePrice(price, isCommodityPost)
	return isCommodityPost and price or math.max(100, price)
end

local function failPost(message)
	local wasPosting = post.state == "posting"
	post.state, post.message = "failed", message
	Planner.ShowPostDialog()
	if wasPosting then Planner.SellEnded() end
end
-- Each auction AH makes gives the post answerSeconds more.
local function armPostTimeout(posting)
	posting.waits = (posting.waits or 0) + 1
	local wait = posting.waits
	C_Timer.After(answerSeconds, function()
		if post == posting and posting.state == "posting" and posting.waits == wait then failPost("No answer from the Auction House. Look at your auctions before you post again.") end
	end)
end

function Planner.StartPost(request)
	if Planner.PostBlocker() then return false end
	post = { itemID = request.itemID, name = request.name, count = request.count, unitPrice = Planner.PostablePrice(request.unitPrice, isCommodity(request.itemID)), state = "confirm" }
	Planner.ShowPostDialog()
	return true
end

function Planner.ConfirmPost()
	if not (post and post.state == "confirm") or Planner.PostBlocker() then return end
	local itemLocation = Planner.ItemBagLocation(post.itemID)
	if not itemLocation then
		failPost("No " .. post.name .. " in your bags now. Nothing was posted.")
		return
	end
	-- An item post makes one auction each.
	local isCommodityPost, needsConfirmation = isCommodity(post.itemID), nil
	post.state, post.created, post.auctions, post.isQueued = "posting", 0, isCommodityPost and 1 or post.count, not C_AuctionHouse.IsThrottledMessageSystemReady()
	armPostTimeout(post)
	if isCommodityPost then
		needsConfirmation = C_AuctionHouse.PostCommodity(itemLocation, postDuration, post.count, post.unitPrice)
	else
		needsConfirmation = C_AuctionHouse.PostItem(itemLocation, postDuration, post.count, nil, post.unitPrice)
	end
	if needsConfirmation and post.state == "posting" then
		failPost("The game has a warning about this price. Nothing was posted.")
		return
	end
	Planner.ShowPostDialog()
end

-- A post already sent keeps waiting for its answer.
function Planner.CancelPost()
	if not post or post.state == "posting" then return end
	post = nil
	Planner.ShowPostDialog()
end

local function endDialogPost()
	Planner.Print(string.format("posted %d %s at %s each.", post.auctions == 1 and post.count or post.created, post.name, Planner.Style.GoldText(post.unitPrice)))
	post = nil
	Planner.ShowPostDialog()
	Planner.SellEnded()
	Planner.RequestRefresh("buy")
end

function Planner.HandlePostEvent(event)
	if not post then return end
	if event == "AUCTION_HOUSE_CLOSED" or event == "PLAYER_REGEN_DISABLED" then
		Planner.CancelPost()
		return
	end
	if post.state ~= "posting" then return end
	if event == "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT" then
		post.isQueued = nil
	elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
		post.created = post.created + 1
		if post.created >= post.auctions then endDialogPost() else armPostTimeout(post) end
	elseif event == "AUCTION_HOUSE_POST_ERROR" or event == "AUCTION_MULTISELL_FAILURE" or event == "AUCTION_HOUSE_SHOW_ERROR" and not Planner.IsPurchaseActive()
		or event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" and post.isQueued then
		-- A gear post that stopped after some auctions says how many went.
		if post.created > 0 then endDialogPost() else failPost("The Auction House said no. Nothing was posted.") end
	end
end
