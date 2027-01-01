-- The AH's full scan, read for gear: the lowest price of each named piece, and of each random suffix of the others. The
-- Gear tab offers them, also away from AH and after a reload. Two kinds of scan, whoever starts them: the replicate list
-- (C_AuctionHouse.ReplicateItems: the Scan button, OneForAll; once per 15 minutes for all addons) and a browse of
-- everything (Auctionator's own Full Scan). The game gives both to every addon, so reading them asks AH nothing.

local _, Planner = ...

-- One frame's share of the reading: a scan has about 300000 listings.
local frameMs, rowsPerCheck = 6, 50
-- Listings whose item is not loaded yet are read again this often, until this many tries in a row load nothing new.
local retrySeconds, retryLimit = 0.5, 10
-- The game allows one replicate scan per 15 minutes: the same number of listings before that is the same list.
local sameListSeconds = 14 * 60
-- Asked per pass over the listings not loaded yet: the game forgets items when thousands load at once.
local itemsPerPass = 200
-- Older prices say little about what is for sale now.
local keptSeconds = 3 * 86400

local reading
local lastTotal, lastReadAt = nil, -math.huge
-- An addon asked for a new replicate scan. Its event also comes for each item of an old list that loads.
local isScanAsked = false
if hooksecurefunc and C_AuctionHouse and C_AuctionHouse.ReplicateItems then
	hooksecurefunc(C_AuctionHouse, "ReplicateItems", function() isScanAsked = true end)
end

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

-- Shields and thrown weapons are in no gear plan, but a loot roll asks their price (RollPrice.lua).
local rollOnlyLocations = { INVTYPE_SHIELD = true, INVTYPE_THROWN = true }
local function isKeptGear(itemID)
	return Planner.GearSlotOf(itemID) ~= nil or rollOnlyLocations[select(4, C_Item.GetItemInfoInstant(itemID))] == true
end

-- The scan's key of a random-suffix copy: "item id:item level:suffix id", nil for a suffix the planner does not know.
local function suffixedKey(link, name, baseName, itemLevel, itemID)
	local suffixID = tonumber(link:match("item:%-?%d*:%-?%d*:%-?%d*:%-?%d*:%-?%d*:%-?%d*:(%-?%d+)"))
	if not Planner.randomSuffixes[suffixID] then suffixID = suffixIDOf(name, baseName, link, itemID) end
	return suffixID and itemID .. ":" .. itemLevel .. ":" .. suffixID
end

-- Reads one listing. False: its item is not loaded yet.
local function readListing(index)
	-- An item that is not loaded has quality -1 and no info.
	local _, _, _, quality, _, _, _, _, _, buyout, _, _, _, owner, _, _, itemID, hasAllInfo = C_AuctionHouse.GetReplicateItemInfo(index)
	if not itemID or not buyout or buyout <= 0 or owner == reading.playerName then return true end
	-- Quality first: isKeptGear costs an API call, and most listings are white goods.
	if (hasAllInfo and quality < 2) or not isKeptGear(itemID) then return true end
	local named, suffixed = reading.named, reading.suffixed
	if named[itemID] then
		if buyout < named[itemID] then named[itemID] = buyout end
		return true
	end
	local link = C_AuctionHouse.GetReplicateItemLink(index)
	local name = Planner.LinkName(link)
	local baseName, _, _, itemLevel, requiredLevel = C_Item.GetItemInfo(itemID)
	if not (hasAllInfo and name and baseName) then
		reading.unloadedIDs[itemID] = true
		return false
	end
	reading.levels[itemID] = requiredLevel
	if not Planner.IsSuffixLink(link, itemID) then
		named[itemID] = buyout
		return true
	end
	local key = suffixedKey(link, name, baseName, itemLevel, itemID)
	if key and buyout < (suffixed[key] or math.huge) then suffixed[key] = buyout end
	return true
end

-- One row of a browse of everything: an item key with its lowest price.
local function readBrowseRow(index)
	local result = reading.browseResults[index + 1]
	local itemKey, price = result.itemKey, result.minPrice
	if not price or price <= 0 or not isKeptGear(itemKey.itemID) then return true end
	if itemKey.itemSuffix == 0 then
		reading.named[itemKey.itemID] = math.min(price, reading.named[itemKey.itemID] or math.huge)
	elseif Planner.randomSuffixes[itemKey.itemSuffix] then
		reading.suffixed[itemKey.itemID .. ":" .. itemKey.itemLevel .. ":" .. itemKey.itemSuffix] = price
	end
	return true
end

local function finish()
	local scans = FikaPlannerDB.gearScans or {}
	FikaPlannerDB.gearScans = scans
	for market, scan in pairs(scans) do if time() - scan.time > keptSeconds then scans[market] = nil end end
	scans[Planner.MarketKey()] = { time = time(), named = reading.named, suffixed = reading.suffixed, levels = reading.levels }
	reading = nil
	Planner.ScanPricesChanged()
	Planner.ForgetVisitListings()
	Planner.scannedGearVersion = Planner.scannedGearVersion + 1
	Planner.RequestRefresh("listings")
	-- The mini planner counts the upgrades on its Gear switch.
	Planner.RequestRefresh("prices")
end

local function step()
	if not reading then return end
	-- The replicate list goes with the AH: what is read is kept once every listing was tried.
	if not reading.browseResults and (not Planner.isAuctionHouseOpen or Planner.auctionVisit ~= reading.visit) then
		if reading.isRetry then
			finish()
		else
			reading, lastTotal, isScanAsked = nil, nil, true
		end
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
	local asked = 0
	for itemID in pairs(reading.unloadedIDs) do
		if asked < itemsPerPass then C_Item.RequestLoadItemDataByID(itemID) end
		asked = asked + 1
	end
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
		-- The levels items need never change: the last scan's stay.
		levels = (Planner.GearScan() or {}).levels or {},
		playerName = UnitName("player") }
	C_Timer.After(0, step)
end

-- The replicate list is here (REPLICATE_ITEM_LIST_UPDATE).
function Planner.ReadGearScan()
	if reading or not isScanAsked then return end
	local total = C_AuctionHouse.GetNumReplicateItems()
	if total == lastTotal and GetTime() - lastReadAt < sameListSeconds then return end
	if total == 0 or not Planner.isAuctionHouseOpen then return end
	lastTotal, lastReadAt, isScanAsked = total, GetTime(), false
	start(total)
end

-- A browse of everything is done: the browse results hold it all.
function Planner.ReadBrowseScan()
	if reading then return end
	local browseResults = C_AuctionHouse.GetBrowseResults()
	start(#browseResults, browseResults)
end

-- This AH's last full scan, or nil without one of the last 3 days: { time, named (item id to price), suffixed ("item
-- id:item level:suffix id" to price), levels (item id to the level it needs, when known) }.
function Planner.GearScan()
	local scan = (FikaPlannerDB.gearScans or {})[Planner.MarketKey()]
	return scan and time() - scan.time <= keptSeconds and scan or nil
end

----------------------------------------------------------------------------------------------------
-- The item data of the listed gear: a scan leaves thousands, and hundreds asked in one frame freeze the game. So a few per
-- frame, each read soon after (Planner.ReadGearItem keeps it: the game forgets items when too many load), and one redraw at the end.
----------------------------------------------------------------------------------------------------
local itemsPerFrame, loadSeconds, loadTries = 5, 0.3, 5
local wantedIDs, triesByID, isAsking, unreadGroups = {}, {}, false, 0

local function isLoadingGear() return isAsking or unreadGroups > 0 end

local askNext
-- The items asked in one frame.
local function readGroup(group)
	unreadGroups = unreadGroups - 1
	local scan, isInCombat = Planner.GearScan(), InCombatLockdown()
	for _, itemID in ipairs(group) do
		local requiredLevel = not isInCombat and Planner.ReadGearItem(itemID)
		if requiredLevel then
			if scan and scan.levels then scan.levels[itemID] = requiredLevel end
		elseif isInCombat or triesByID[itemID] < loadTries then
			if not isInCombat then triesByID[itemID] = triesByID[itemID] + 1 end
			table.insert(wantedIDs, 1, itemID)
		else
			-- A late answer still redraws.
			Planner.RequestItemData(itemID)
		end
	end
	if wantedIDs[1] and not isAsking then
		isAsking = true
		C_Timer.After(0, askNext)
	elseif not isLoadingGear() then
		Planner.ScanPricesChanged()
		Planner.itemDataVersion = Planner.itemDataVersion + 1
		Planner.RequestRefresh("items")
	end
end
readGroup = Planner.Measured("timer:gear items", readGroup)

function askNext()
	if InCombatLockdown() then
		C_Timer.After(1, askNext)
		return
	end
	local group = {}
	while wantedIDs[1] and #group < itemsPerFrame do
		local itemID = table.remove(wantedIDs)
		group[#group + 1] = itemID
		C_Item.RequestLoadItemDataByID(itemID)
	end
	isAsking, unreadGroups = wantedIDs[1] ~= nil, unreadGroups + 1
	C_Timer.After(loadSeconds, function() readGroup(group) end)
	if isAsking then C_Timer.After(0, askNext) end
end

-- Loads an item of a gear listing. One the game does not answer is not asked again this session.
function Planner.WantGearItem(itemID)
	if triesByID[itemID] then return end
	triesByID[itemID] = 1
	wantedIDs[#wantedIDs + 1] = itemID
	if not isAsking then
		isAsking = true
		C_Timer.After(0, askNext)
	end
end

----------------------------------------------------------------------------------------------------
-- Every piece of the scan a class can wear, with its score, for the gear views (GearUpgrades.lua). A full AH has about 20000
-- kinds of gear for sale: a redraw never walks them, they are scored in the background, a few ms per frame.
----------------------------------------------------------------------------------------------------
local scoreMs = 4
-- Goes up when the scan's prices or the items' data change what can be scored.
local scanVersion = 0
Planner.scannedGearVersion = 0
-- The finished ones per plan (two plans shown in turn never undo each other's), and the one being worked out.
local finishedByPlan, job = setmetatable({}, { __mode = "k" }), nil
local noPieces = {}

function Planner.ScanPricesChanged()
	scanVersion = scanVersion + 1
end

-- A newer price of a scanned piece (key: the item id of a named one, else "item id:item level:suffix id"); nil: none left.
function Planner.NoteScannedPrice(key, price)
	local scan = Planner.GearScan()
	local prices = scan and (type(key) == "number" and scan.named or scan.suffixed)
	if not prices or prices[key] == nil or prices[key] == price then return end
	prices[key] = price
	Planner.gearListingsVersion = Planner.gearListingsVersion + 1
end

-- A named piece's price in the scan when nothing newer is known of it: Auctionator's scan or a search of the item.
function Planner.NewestScannedPrice(itemID)
	local scan = Planner.GearScan()
	local isNewest = scan and scan.time >= (Planner.CheckedPriceTime(itemID) or 0) and scan.time >= (Planner.AuctionatorScanTime() or 0)
	return isNewest and scan.named[itemID] or nil
end

function Planner.ScannedPrice(key)
	local scan = Planner.GearScan()
	return scan and (type(key) == "number" and scan.named or scan.suffixed)[key] or nil
end

-- A random-suffix copy's price in the scan, by its link. Nil also while its item is not loaded.
function Planner.ScannedSuffixPrice(link, itemID)
	local name, baseName, _, _, itemLevel = Planner.LinkName(link), C_Item.GetItemInfo(itemID)
	local key = name and baseName and suffixedKey(link, name, baseName, itemLevel, itemID)
	return key and Planner.ScannedPrice(key) or nil
end

-- One listing: its piece joins its slot, or is dropped. Item data still to load comes with the next round.
local function scoreListing(key)
	local itemID, suffixID = key, 0
	if type(key) ~= "number" then
		local id, suffix = key:match("^(%d+):%d+:(%d+)$")
		itemID, suffixID = tonumber(id), tonumber(suffix)
	end
	local requiredLevel = itemID and job.scan.levels and job.scan.levels[itemID]
	if not itemID or requiredLevel and requiredLevel > job.to then return end
	local slot, start, score, dps = Planner.GearListingPiece(itemID, suffixID, job.bands, job.extras, job.extras.level)
	if not slot or start > job.to or score <= 0 and not dps then return end
	local pieces = job.piecesBySlot[slot]
	if not pieces then
		pieces = {}
		job.piecesBySlot[slot] = pieces
	end
	-- Only what a comparison reads: thousands are kept.
	pieces[#pieces + 1] = { key = key, itemID = itemID, start = start, score = score, dps = dps, isTwoHand = Planner.IsTwoHander(itemID) }
end

local function stepScores()
	if not job then return end
	if InCombatLockdown() then
		C_Timer.After(1, stepScores)
		return
	end
	local stopAt = debugprofilestop() + scoreMs
	while job.at <= #job.keys do
		scoreListing(job.keys[job.at])
		job.at = job.at + 1
		if debugprofilestop() >= stopAt then
			C_Timer.After(0, stepScores)
			return
		end
	end
	-- The first one shows at once: a redraw for listings alone waits up to 2 s at AH.
	local last = finishedByPlan[job.bands]
	local reason = last and not last.isIncomplete and "listings" or "layout"
	job.isIncomplete = isLoadingGear()
	finishedByPlan[job.bands], job.keys, job = job, nil, nil
	-- The mini planner's count takes it at once (Planner.BigGearUpgradeCount).
	Planner.scannedGearVersion = Planner.scannedGearVersion + 1
	Planner.RequestRefresh(reason)
	Planner.RequestRefresh("prices")
end

local function isFor(other, scan, bands, extras, to)
	return other and other.scan == scan and other.bands == bands and other.extras.classFile == extras.classFile and other.extras.weights == extras.weights
		and other.extras.level == extras.level and other.to >= to
end

-- Every piece of the scan the class can wear up to a level, by slot: { key (its key in the scan), itemID, start, score (at the
-- level it is worn first, or yours), dps, isTwoHand }, maybe also pieces above that level. The last ones while new ones are
-- worked out; the second value is true before the first, and while items of them still load. A shown list asks, so nothing is worked out for a hidden window.
-- extras: { classFile, weights, level }.
function Planner.ScannedGear(bands, extras, to)
	local scan = Planner.GearScan()
	if not scan then return noPieces end
	local finished = finishedByPlan[bands]
	if not (isFor(finished, scan, bands, extras, to) and finished.scanVersion == scanVersion) and not (isFor(job, scan, bands, extras, to) and job.scanVersion == scanVersion) then
		local isRunning = job ~= nil
		job = { scan = scan, bands = bands, extras = extras, to = to, scanVersion = scanVersion, keys = {}, at = 1, piecesBySlot = {} }
		for itemID in pairs(scan.named) do job.keys[#job.keys + 1] = itemID end
		for key in pairs(scan.suffixed) do job.keys[#job.keys + 1] = key end
		if not isRunning then C_Timer.After(0, stepScores) end
	end
	if not isFor(finished, scan, bands, extras, to) then return noPieces, true end
	return finished.piecesBySlot, finished.isIncomplete
end
