-- The AH's full scan, read for gear: the lowest price of each named piece, and of each random suffix of the others. The
-- Gear tab offers them, also away from AH and after a reload. Two kinds of scan, whoever starts them: the replicate list
-- (C_AuctionHouse.ReplicateItems: the Scan button, OneForAll; once per 15 minutes for all addons) and Auctionator's own
-- Full Scan, a browse of everything. The game gives both to every addon, so reading them asks AH nothing.

local _, Planner = ...

-- One frame's share of the reading: a scan has about 300000 listings.
local frameMs, rowsPerCheck = 6, 50
-- Listings whose item is not loaded yet are read again this often, until this many tries in a row load nothing new.
local retrySeconds, retryLimit = 0.5, 10
-- The game allows one replicate scan per 15 minutes: the same number of listings before that is the same list.
local sameListSeconds = 14 * 60
-- Older prices say little about what is for sale now.
local keptSeconds = 3 * 86400

local reading
local lastTotal, lastReadAt = nil, -math.huge

-- The suffix id of a name ("Belt of the Tiger"). Three phrases have two ids with other amounts ("of Intellect"): the one
-- whose amount is closest to the link's own stats.
local suffixIDsByPhrase
local function suffixIDOf(name, baseName, link, itemID)
	if not suffixIDsByPhrase then
		suffixIDsByPhrase = {}
		for suffixID, suffix in pairs(Planner.randomSuffixes) do
			local ids = suffixIDsByPhrase[suffix.phrase] or {}
			suffixIDsByPhrase[suffix.phrase] = ids
			ids[#ids + 1] = suffixID
		end
		for _, ids in pairs(suffixIDsByPhrase) do table.sort(ids) end
	end
	local ids = name:sub(1, #baseName + 1) == baseName .. " " and suffixIDsByPhrase[name:sub(#baseName + 2)]
	if not ids or #ids == 1 then return ids and ids[1] end
	local stats, best, bestOff = C_Item.GetItemStats(link) or {}, ids[1], math.huge
	for _, suffixID in ipairs(ids) do
		local off = 0
		for stat, amount in pairs(Planner.SuffixStats(suffixID, itemID) or {}) do off = off + math.abs(amount - (stats[stat] or 0)) end
		if off < bestOff then best, bestOff = suffixID, off end
	end
	return best
end

-- Reads one listing. False: its item is not loaded yet.
local function readListing(index)
	-- An item that is not loaded has quality -1 and no info.
	local _, _, _, quality, _, _, _, _, _, buyout, _, _, _, owner, _, _, itemID, hasAllInfo = C_AuctionHouse.GetReplicateItemInfo(index)
	if not itemID or not buyout or buyout <= 0 or owner == reading.playerName or not Planner.GearSlotOf(itemID) then return true end
	if hasAllInfo and quality < 2 then return true end
	local named, suffixed = reading.named, reading.suffixed
	if named[itemID] then
		if buyout < named[itemID] then named[itemID] = buyout end
		return true
	end
	local link = C_AuctionHouse.GetReplicateItemLink(index)
	local name = Planner.LinkName(link)
	local baseName, _, _, itemLevel = C_Item.GetItemInfo(itemID)
	if not (hasAllInfo and name and baseName) then
		reading.unloadedIDs[itemID] = true
		return false
	end
	if not Planner.IsSuffixLink(link, itemID) then
		named[itemID] = buyout
		return true
	end
	local suffixID = tonumber(link:match("item:%-?%d*:%-?%d*:%-?%d*:%-?%d*:%-?%d*:%-?%d*:(%-?%d+)"))
	if not Planner.randomSuffixes[suffixID] then suffixID = suffixIDOf(name, baseName, link, itemID) end
	if suffixID then
		local key = itemID .. ":" .. itemLevel .. ":" .. suffixID
		if buyout < (suffixed[key] or math.huge) then suffixed[key] = buyout end
	end
	return true
end

-- One row of Auctionator's browse scan: an item key with its lowest price.
local function readBrowseRow(index)
	local result = reading.browseResults[index + 1]
	local itemKey, price = result.itemKey, result.minPrice
	if not price or price <= 0 or not Planner.GearSlotOf(itemKey.itemID) then return true end
	if itemKey.itemSuffix == 0 then
		reading.named[itemKey.itemID] = math.min(price, reading.named[itemKey.itemID] or math.huge)
	elseif Planner.randomSuffixes[itemKey.itemSuffix] then
		reading.suffixed[itemKey.itemID .. ":" .. itemKey.itemLevel .. ":" .. itemKey.itemSuffix] = price
	end
	return true
end

local function finish()
	local scans = ForeverPlannerDB.gearScans or {}
	ForeverPlannerDB.gearScans = scans
	for market, scan in pairs(scans) do if time() - scan.time > keptSeconds then scans[market] = nil end end
	scans[Planner.MarketKey()] = { time = time(), named = reading.named, suffixed = reading.suffixed }
	reading = nil
	Planner.UseGearScan()
	Planner.RequestRefresh("listings")
	-- The mini planner counts the upgrades on its Gear switch.
	Planner.RequestRefresh("prices")
end

local function step()
	if not reading then return end
	-- The replicate list goes with the AH: what is read is kept once every listing was tried.
	if not reading.browseResults and (not Planner.isAuctionHouseOpen or Planner.auctionVisit ~= reading.visit) then
		if reading.isRetry then finish() else reading = nil end
		return
	end
	if InCombatLockdown() then
		C_Timer.After(1, step)
		return
	end
	local stopAt = debugprofilestop() + frameMs
	while reading.at <= #reading.queue or (not reading.isRetry and reading.at <= reading.total) do
		local index = reading.isRetry and reading.queue[reading.at] or reading.at - 1
		if not (reading.browseResults and readBrowseRow or readListing)(index) then reading.unread[#reading.unread + 1] = index end
		reading.at = reading.at + 1
		if reading.at % rowsPerCheck == 0 and debugprofilestop() >= stopAt then
			C_Timer.After(0, step)
			return
		end
	end
	if reading.isRetry and #reading.unread < #reading.queue then reading.retries = 0 end
	if #reading.unread == 0 or reading.retries >= retryLimit then
		finish()
		return
	end
	for itemID in pairs(reading.unloadedIDs) do C_Item.RequestLoadItemDataByID(itemID) end
	reading.queue, reading.unread, reading.unloadedIDs, reading.at, reading.isRetry = reading.unread, {}, {}, 1, true
	reading.retries = reading.retries + 1
	C_Timer.After(retrySeconds, step)
end

function Planner.IsReadingGearScan()
	return reading ~= nil
end

local function start(total, browseResults)
	if total == 0 or not Planner.isAuctionHouseOpen then return end
	reading = { total = total, browseResults = browseResults, visit = Planner.auctionVisit, at = 1, queue = {}, unread = {}, unloadedIDs = {}, retries = 0, named = {}, suffixed = {},
		playerName = UnitName("player") }
	C_Timer.After(0, step)
end

-- The replicate list is here (REPLICATE_ITEM_LIST_UPDATE). The event comes again for each item of it that loads.
function Planner.ReadGearScan()
	if reading then return end
	local total = C_AuctionHouse.GetNumReplicateItems()
	if total == lastTotal and GetTime() - lastReadAt < sameListSeconds then return end
	if Planner.isAuctionHouseOpen then lastTotal, lastReadAt = total, GetTime() end
	start(total)
end

-- Auctionator's browse scan is done: the browse results hold everything.
function Planner.ReadBrowseScan()
	if reading then return end
	local browseResults = C_AuctionHouse.GetBrowseResults()
	start(#browseResults, browseResults)
end

-- This AH's last full scan, or nil without one of the last 3 days: { time, named (item id to price), suffixed ("item
-- id:item level:suffix id" to price) }.
function Planner.GearScan()
	local scan = (ForeverPlannerDB.gearScans or {})[Planner.MarketKey()]
	return scan and time() - scan.time <= keptSeconds and scan or nil
end

----------------------------------------------------------------------------------------------------
-- The item data of the listed gear: a scan leaves thousands, and the game forgets items when too many load. So a few at a
-- time, each read as soon as it is there (Planner.ReadGearItem keeps it), and one redraw at the end.
----------------------------------------------------------------------------------------------------
local itemsPerLoad, loadSeconds, loadTries = 100, 0.3, 3
local wantedIDs, triesByID, isLoading = {}, {}, false

local function loadNext()
	if InCombatLockdown() then
		C_Timer.After(1, loadNext)
		return
	end
	local asked = {}
	while wantedIDs[1] and #asked < itemsPerLoad do asked[#asked + 1] = table.remove(wantedIDs) end
	for _, itemID in ipairs(asked) do C_Item.RequestLoadItemDataByID(itemID) end
	C_Timer.After(loadSeconds, function()
		for _, itemID in ipairs(asked) do
			if not Planner.ReadGearItem(itemID) and triesByID[itemID] < loadTries then
				triesByID[itemID] = triesByID[itemID] + 1
				table.insert(wantedIDs, 1, itemID)
			end
		end
		if wantedIDs[1] then
			loadNext()
			return
		end
		isLoading = false
		Planner.itemDataVersion = Planner.itemDataVersion + 1
		Planner.RequestRefresh("items")
	end)
end

-- Loads an item of a gear listing. One the game does not answer is not asked again this session.
function Planner.WantGearItem(itemID)
	if triesByID[itemID] then return end
	triesByID[itemID] = 1
	wantedIDs[#wantedIDs + 1] = itemID
	if not isLoading then
		isLoading = true
		C_Timer.After(0, loadNext)
	end
end
