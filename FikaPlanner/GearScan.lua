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
	local suffixID = tonumber(link:match("item:%-?%d*:%-?%d*:%-?%d*:%-?%d*:%-?%d*:%-?%d*:(%-?%d+)"))
	if not Planner.randomSuffixes[suffixID] then suffixID = suffixIDOf(name, baseName, link, itemID) end
	if suffixID then
		local key = itemID .. ":" .. itemLevel .. ":" .. suffixID
		if buyout < (suffixed[key] or math.huge) then suffixed[key] = buyout end
	end
	return true
end

-- One row of a browse of everything: an item key with its lowest price.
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
	local function readAsked()
		if InCombatLockdown() then
			C_Timer.After(1, readAsked)
			return
		end
		local scan = Planner.GearScan()
		for _, itemID in ipairs(asked) do
			local requiredLevel = Planner.ReadGearItem(itemID)
			if requiredLevel then
				if scan and scan.levels then scan.levels[itemID] = requiredLevel end
			elseif triesByID[itemID] < loadTries then
				triesByID[itemID] = triesByID[itemID] + 1
				table.insert(wantedIDs, 1, itemID)
			end
		end
		if wantedIDs[1] then
			loadNext()
			return
		end
		isLoading = false
		Planner.ScanPricesChanged()
		Planner.itemDataVersion = Planner.itemDataVersion + 1
		Planner.RequestRefresh("items")
	end
	C_Timer.After(loadSeconds, readAsked)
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

----------------------------------------------------------------------------------------------------
-- What of the scan a gear plan lists. A full AH has about 20000 kinds of gear for sale: a redraw never walks them. In the
-- background, a few ms per frame, every piece the class can wear is scored (piecesBySlot, for GearUpgrades.lua), and of the
-- levels around yours the best deals are listed for the timeline.
----------------------------------------------------------------------------------------------------
local offerMs, levelsBelow, levelsAbove = 4, 10, 12
-- Goes up when the scan's prices or the items' data change what is a good deal.
local scanVersion = 0
Planner.scannedGearVersion = 0
-- The finished ones per plan (two plans shown in turn never undo each other's), and the one being worked out.
local offersByPlan, offersJob = setmetatable({}, { __mode = "k" }), nil
local noOffers = {}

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

-- Only what a comparison reads: thousands are kept.
local function addPiece(job, slot, piece)
	local pieces = job.piecesBySlot[slot]
	if not pieces then
		pieces = {}
		job.piecesBySlot[slot] = pieces
	end
	pieces[#pieces + 1] = piece
end

-- One listing: its candidate joins its slot, or is dropped. Item data still to load comes with the next round.
local function scoreOffer(job, key)
	local itemID, itemLevel, suffixID = key, 0, 0
	if type(key) ~= "number" then
		local id, level, suffix = key:match("^(%d+):(%d+):(%d+)$")
		itemID, itemLevel, suffixID = tonumber(id), tonumber(level), tonumber(suffix)
	end
	local requiredLevel = itemID and job.scan.levels and job.scan.levels[itemID]
	if not itemID or requiredLevel and requiredLevel > job.to then return end
	-- Far below your level a piece is only compared with the worn one: its score there is enough.
	if requiredLevel and requiredLevel < job.from then
		local slot, score, dps = Planner.GearListingScore(itemID, suffixID, job.bands[Planner.CurrentBandIndex(job.bands, job.level)], job.extras)
		if slot and (score > 0 or dps) then
			addPiece(job, slot, { key = key, itemID = itemID, start = math.max(job.bands[1].minLevel, requiredLevel), dps = dps, isTwoHand = Planner.IsTwoHander(itemID), score = score })
		end
		return
	end
	local listing = { key = type(key) == "number" and "item:" .. key or key, scanKey = key,
		itemKey = { itemID = itemID, itemLevel = itemLevel, itemSuffix = suffixID, battlePetSpeciesID = 0 }, price = job.scan[suffixID == 0 and "named" or "suffixed"][key] }
	local slot, candidate = Planner.GearListingCandidate(listing, job.bands, job.extras)
	if not listing.price or not candidate or candidate.start > job.to
		or candidate.bestScore <= 0 and not candidate.option.dps then return end
	addPiece(job, slot, { key = key, itemID = itemID, start = candidate.start, dps = candidate.option.dps, isTwoHand = candidate.isTwoHand,
		score = candidate.scores[Planner.CurrentBandIndex(job.bands, math.max(job.level, candidate.start))] or candidate.bestScore })
	if candidate.start < job.from then return end
	listing.candidate, candidate.listing = candidate, listing
	local list = job.bySlot[slot]
	if not list then
		list = { kept = {}, isPaired = slot == "Finger" or slot == "Trinket" }
		job.bySlot[slot], job.slots[#job.slots + 1] = list, list
	end
	list[#list + 1] = candidate
end

local function byPrice(left, right)
	if left.listing.price ~= right.listing.price then return left.listing.price < right.listing.price end
	return left.listing.key < right.listing.key
end

local function stepOffers()
	local job = offersJob
	if not job then return end
	if InCombatLockdown() then
		C_Timer.After(1, stepOffers)
		return
	end
	local stopAt = debugprofilestop() + offerMs
	while job.slots[job.slotAt] or job.at <= #job.keys do
		if job.at <= #job.keys then
			scoreOffer(job, job.keys[job.at])
			job.at = job.at + 1
		else
			local list = job.slots[job.slotAt]
			if list.at == nil then
				table.sort(list, byPrice)
				list.at = 1
			end
			local candidate = list[list.at]
			-- One more good deal than the lists show, so one that sells has its next one here.
			if candidate and not Planner.IsGearListingBeaten(candidate, list.kept, list.isPaired, 1) then
				list.kept[#list.kept + 1], job.list[#job.list + 1] = candidate, candidate.listing
			end
			list.at = list.at + 1
			if list.at > #list then job.slotAt = job.slotAt + 1 end
		end
		job.steps = job.steps + 1
		if job.steps % 10 == 0 and debugprofilestop() >= stopAt then
			C_Timer.After(0, stepOffers)
			return
		end
	end
	offersByPlan[job.bands], offersJob = job, nil
	job.keys, job.bySlot, job.slots, job.extras = nil, nil, nil, nil
	Planner.gearListingsVersion = Planner.gearListingsVersion + 1
	-- The mini planner's count takes it at once (Planner.BigGearUpgradeCount).
	Planner.scannedGearVersion = Planner.scannedGearVersion + 1
	Planner.RequestRefresh("listings")
	Planner.RequestRefresh("prices")
end

-- The levels around yours, and up (or down) to the one picked on the timeline.
local function levelRange(level)
	local picked = Planner.WindowState().gearLevel or level
	return math.min(level, picked) - levelsBelow, math.max(level + levelsAbove, picked)
end

local function isFor(job, scan, bands, extras, from, to)
	return job and job.scan == scan and job.bands == bands and job.classFile == extras.classFile and job.weights == extras.weights
		and job.from == from and job.to == to and job.level == extras.level
end

-- The scan's good deals for a plan ({ key, scanKey, itemKey, candidate }), and every piece of it the class can wear by slot
-- ({ key (its key in the scan), itemID, start, score (at the level it is worn first, or yours), dps, isTwoHand }): the last ones
-- while new ones are worked out; isPending before the first. A shown list asks, so nothing is worked out for a hidden window.
function Planner.ScannedGear(bands, extras)
	local scan = Planner.GearScan()
	if not scan or not extras.level then return noOffers, noOffers end
	local from, to = levelRange(extras.level)
	local offers = offersByPlan[bands]
	local isCurrent = isFor(offers, scan, bands, extras, from, to)
	if not (isCurrent and offers.scanVersion == scanVersion) and not (isFor(offersJob, scan, bands, extras, from, to) and offersJob.scanVersion == scanVersion) then
		local isRunning = offersJob ~= nil
		offersJob = { scan = scan, bands = bands, classFile = extras.classFile, weights = extras.weights, from = from, to = to, scanVersion = scanVersion, level = extras.level,
			extras = { classFile = extras.classFile, weights = extras.weights }, keys = {}, at = 1, bySlot = {}, slots = {}, slotAt = 1, steps = 0, list = {},
			piecesBySlot = {} }
		for itemID in pairs(scan.named) do offersJob.keys[#offersJob.keys + 1] = itemID end
		for key in pairs(scan.suffixed) do offersJob.keys[#offersJob.keys + 1] = key end
		if not isRunning then C_Timer.After(0, stepOffers) end
	end
	offers = offersByPlan[bands]
	if not isFor(offers, scan, bands, extras, from, to) then return noOffers, noOffers, true end
	return offers.list, offers.piecesBySlot
end
