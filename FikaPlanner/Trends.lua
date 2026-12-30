-- Price trends of the cooldown crafts: every AH price of their items is saved with its time, so the Trends tab can show
-- the price by day and which weekday and time of day is cheap to buy the reagents or good to sell the craft.

local _, Planner = ...

-- Reagents come from the recipe data by spellID; the Salt Shaker has no recipe.
Planner.trendCrafts = {
	{ name = "Arcanite Bar", itemID = 12360, spellID = 17187, profession = "Alchemy" },
	{ name = "Legionite Bar", itemID = 251290, spellID = 1317279, profession = "Alchemy" },
	{ name = "Mooncloth", itemID = 14342, spellID = 18560, profession = "Tailoring" },
	{ name = "Refined Deeprock Salt", itemID = 15409, reagents = { { itemID = 8150, name = "Deeprock Salt", count = 1 } } },
}

-- The essences Dedicated Study gives: items with no reagents, so only their price is shown.
for _, cooldown in ipairs(Planner.trackedCooldowns) do
	for _, item in ipairs(cooldown.key == "dedicatedStudy" and cooldown.yields.items or {}) do
		table.insert(Planner.trendCrafts, { name = item.name, itemID = item.itemID, reagents = {}, isItem = true })
	end
end

local keptDays = 180
-- Prices seen within this time of the last saved one are the same AH visit: the newer one replaces it.
local visitSeconds = 15 * 60
local blockHours = 4
-- Auctionator's day numbers (SCAN_DAY_0 in Source/Constants/Main.lua).
local scanDayZero = time({ year = 2020, month = 1, day = 1, hour = 0 })
local function dayOf(clockTime) return math.floor((clockTime - scanDayZero) / 86400) end
local function noonOf(day) return scanDayZero + day * 86400 + 12 * 3600 end
-- Times sent to friends count from New Year 2020 at 00:00 UTC: scanDayZero is local midnight, different in each time zone.
local wireZero = 1577836800

Planner.priceLogVersion = 0

local function craftReagents(craft)
	if not craft.reagents then
		for _, recipe in ipairs(Planner.recipes[craft.profession] or {}) do
			if recipe.spellID == craft.spellID then craft.reagents = recipe.reagents end
		end
		craft.reagents = craft.reagents or {}
	end
	return craft.reagents
end

----------------------------------------------------------------------------------------------------
-- AH favorites: the items starred in the game's AH frame, by each of your characters and by friends
----------------------------------------------------------------------------------------------------
-- FikaPlannerDB.ahFavorites[guid] = { market, items = itemID -> true }: each character's own stars, read when the AH
-- opens and kept up to date by a hook on C_AuctionHouse.SetFavoriteItem.
-- FikaPlannerDB.sharedFavorites[market][account] = { at, name, items = itemID -> true }: a friend's stars (all their
-- characters at this AH), with the name of the character that sent them.
Planner.favoritesVersion = 0
local trackedItemIDs, trackedKeys

local function favoritesChanged()
	Planner.favoritesVersion = Planner.favoritesVersion + 1
	trackedItemIDs, trackedKeys = nil, nil
	Planner.RequestRefresh("priceLog")
end

local function ownFavorites()
	FikaPlannerDB.ahFavorites = FikaPlannerDB.ahFavorites or {}
	local guid = UnitGUID("player")
	local own = FikaPlannerDB.ahFavorites[guid]
	if not own then
		own = { items = {} }
		FikaPlannerDB.ahFavorites[guid] = own
	end
	own.market = Planner.MarketKey()
	return own
end

-- A removed character's stars: they can no longer be taken back in game.
function Planner.ForgetFavorites(guid)
	if not (FikaPlannerDB.ahFavorites and FikaPlannerDB.ahFavorites[guid]) then return end
	FikaPlannerDB.ahFavorites[guid] = nil
	favoritesChanged()
end

local function sharedFavoritePeers()
	FikaPlannerDB.sharedFavorites = FikaPlannerDB.sharedFavorites or {}
	local market = Planner.MarketKey()
	FikaPlannerDB.sharedFavorites[market] = FikaPlannerDB.sharedFavorites[market] or {}
	return FikaPlannerDB.sharedFavorites[market]
end

-- The answer to the AH frame's own favorites search when it opens: every starred item of this character. A star the
-- answer left out but the game still has (no listing of it) stays.
function Planner.ReadFavorites(browseResults)
	local own, items = ownFavorites(), {}
	for _, result in ipairs(browseResults or {}) do
		if result.itemKey then
			items[result.itemKey.itemID] = true
			-- Its lowest price goes in the price log once the trends follow it.
			if (result.itemKey.itemSuffix or 0) == 0 then result.isPriced = true end
		end
	end
	for itemID in pairs(own.items) do
		if not items[itemID] and C_AuctionHouse.IsFavoriteItem(C_AuctionHouse.MakeItemKey(itemID)) then items[itemID] = true end
	end
	local isSame = true
	for itemID in pairs(items) do isSame = isSame and own.items[itemID] == true end
	for itemID in pairs(own.items) do isSame = isSame and items[itemID] == true end
	own.items = items
	if not isSame then favoritesChanged() end
	for _, result in ipairs(browseResults or {}) do
		if result.isPriced then Planner.RecordPrice(result.itemKey.itemID, result.minPrice) end
	end
end

-- Whether this character starred the item.
function Planner.IsFavorite(itemID)
	return ownFavorites().items[itemID] == true
end

-- The Favorite toggle on the Trends item page: the game's own star, and ours at once.
function Planner.ToggleFavorite(itemID)
	local isFavorite = not Planner.IsFavorite(itemID)
	if C_AuctionHouse and C_AuctionHouse.SetFavoriteItem and C_AuctionHouse.MakeItemKey then C_AuctionHouse.SetFavoriteItem(C_AuctionHouse.MakeItemKey(itemID), isFavorite) end
	Planner.NoteFavorite({ itemID = itemID }, isFavorite)
end

-- After the game's C_AuctionHouse.SetFavoriteItem: a star set or taken off.
function Planner.NoteFavorite(itemKey, isFavorite)
	if not (itemKey and itemKey.itemID) then return end
	local own = ownFavorites()
	if (own.items[itemKey.itemID] == true) == (isFavorite == true) then return end
	own.items[itemKey.itemID] = isFavorite and true or nil
	favoritesChanged()
end

-- Item id to the names of your characters at this AH who starred it.
local function ownFavoriteNames()
	local names, market = {}, Planner.MarketKey()
	for guid, record in pairs(FikaPlannerDB.ahFavorites or {}) do
		if record.market == market then
			local character = (FikaPlannerDB.characters or {})[guid]
			local name = character and Planner.CharacterName(character) or "?"
			for itemID in pairs(record.items) do
				names[itemID] = names[itemID] or {}
				table.insert(names[itemID], name)
			end
		end
	end
	return names
end

-- "F^1^account^market^name^itemID,itemID,...": the stars of all your characters at this AH, nil without any.
-- People.lua encodes the market and the name.
function Planner.FavoritesMessage(encode)
	local itemIDs = {}
	for itemID in pairs(ownFavoriteNames()) do itemIDs[#itemIDs + 1] = itemID end
	table.sort(itemIDs)
	while #itemIDs > 100 do table.remove(itemIDs) end
	return table.concat({ "F", "1", Planner.SharingAccount(), encode(Planner.MarketKey()), encode(Planner.PlayerFullName()), table.concat(itemIDs, ",") }, "^"),
		#itemIDs > 0
end

-- What we last sent to everyone: the AH closing sends again only when it changed.
local lastSentFavorites
function Planner.FavoritesChanged(message)
	if message == lastSentFavorites then return false end
	lastSentFavorites = message
	return true
end

-- A friend's stars (fields split on "^", market and name decoded). Our own coming back or another AH change nothing; an
-- empty list takes the friend's stars off.
function Planner.MergeFavorites(list, market, name)
	local account = list[3]
	if list[2] ~= "1" or not account or account == "" or #account > 20 or account == Planner.SharingAccount() or market ~= Planner.MarketKey() then return end
	local items, count = {}, 0
	for itemID in (list[6] or ""):gmatch("%d+") do
		count = count + 1
		if count > 100 then break end
		items[tonumber(itemID)] = true
	end
	local peers = sharedFavoritePeers()
	peers[account] = next(items) and { at = time(), name = name ~= "" and name:sub(1, 40) or "?", items = items } or nil
	favoritesChanged()
end

-- One row per starred item: { itemID, ownNames = list or nil, friendNames = list }, yours first, then by name.
function Planner.FavoriteItems()
	local byItem = {}
	for itemID, names in pairs(ownFavoriteNames()) do
		table.sort(names)
		byItem[itemID] = { itemID = itemID, ownNames = names, friendNames = {} }
	end
	for _, peer in pairs(sharedFavoritePeers()) do
		for itemID in pairs(peer.items) do
			byItem[itemID] = byItem[itemID] or { itemID = itemID, friendNames = {} }
			table.insert(byItem[itemID].friendNames, peer.name)
		end
	end
	local rows = {}
	for _, row in pairs(byItem) do
		table.sort(row.friendNames)
		row.name = (C_Item.GetItemInfo(row.itemID))
		if not row.name then Planner.RequestItemData(row.itemID) end
		rows[#rows + 1] = row
	end
	table.sort(rows, function(left, right)
		if (left.ownNames ~= nil) ~= (right.ownNames ~= nil) then return left.ownNames ~= nil end
		return (left.name or "") < (right.name or "")
	end)
	return rows
end

-- The trends and the price log follow every starred item too.
local function trackedItems()
	if not trackedItemIDs then
		trackedItemIDs, trackedKeys = {}, {}
		for _, craft in ipairs(Planner.trendCrafts) do
			trackedItemIDs[craft.itemID] = true
			for _, reagent in ipairs(craftReagents(craft)) do trackedItemIDs[reagent.itemID] = true end
		end
		for _, record in pairs(FikaPlannerDB.ahFavorites or {}) do
			for itemID in pairs(record.items) do trackedItemIDs[itemID] = true end
		end
		for _, peers in pairs(FikaPlannerDB.sharedFavorites or {}) do
			for _, peer in pairs(peers) do
				for itemID in pairs(peer.items) do trackedItemIDs[itemID] = true end
			end
		end
		-- Auctionator's key for a trade good is the item id as text.
		for itemID in pairs(trackedItemIDs) do trackedKeys[tostring(itemID)] = itemID end
	end
	return trackedItemIDs
end

-- Item id to a flat list: time, price, time, price, oldest first.
local function realmLog()
	local realm = GetRealmName()
	FikaPlannerDB.priceLog = FikaPlannerDB.priceLog or {}
	FikaPlannerDB.priceLog[realm] = FikaPlannerDB.priceLog[realm] or {}
	return FikaPlannerDB.priceLog[realm]
end

function Planner.RecordPrice(itemID, price)
	if not (price and price > 0 and trackedItems()[itemID]) then return end
	local log = realmLog()
	local samples = log[itemID]
	if not samples then
		samples = {}
		log[itemID] = samples
	end
	local now = time()
	local count = #samples
	if count >= 2 and now - samples[count - 1] < visitSeconds then
		samples[count - 1], samples[count] = now, price
	else
		samples[count + 1], samples[count + 2] = now, price
	end
	Planner.priceLogVersion = Planner.priceLogVersion + 1
end

local function dropOlderThan(log, oldest)
	for itemID, samples in pairs(log) do
		local first = 1
		while samples[first] and samples[first] < oldest do first = first + 2 end
		if first > 1 then
			local kept = {}
			for index = first, #samples do kept[#kept + 1] = samples[index] end
			log[itemID] = kept
		end
	end
end

-- At login: drops prices older than keptDays (friends' too, and friends not heard from since), then listens to
-- Auctionator. Auctionator saves every price it sees through Database:SetPrice; its key for a trade good is the item id
-- as text.
function Planner.StartPriceLog()
	local oldest = time() - keptDays * 86400
	for _, log in pairs(FikaPlannerDB.priceLog or {}) do dropOlderThan(log, oldest) end
	for _, peers in pairs(FikaPlannerDB.sharedPrices or {}) do
		for account, peer in pairs(peers) do
			if peer.at < oldest then peers[account] = nil else dropOlderThan(peer.items, oldest) end
		end
	end
	for _, peers in pairs(FikaPlannerDB.sharedFavorites or {}) do
		for account, peer in pairs(peers) do
			if peer.at < oldest then peers[account] = nil end
		end
	end
	local database = Auctionator and Auctionator.Database
	if not (database and database.SetPrice) then return end
	hooksecurefunc(database, "SetPrice", Planner.Measured("hook:auctionator set price", function(_, dbKey, buyoutPrice)
		if not trackedKeys then trackedItems() end
		local itemID = trackedKeys[dbKey]
		if itemID then Planner.RecordPrice(itemID, buyoutPrice) end
		-- Cheap at AH counts only prices seen this visit (CheapAtAuction.lua).
		local carryItemID = Planner.cheapSeenKeys[dbKey]
		if carryItemID then Planner.NoteCheapSeen(carryItemID) end
	end))
end

----------------------------------------------------------------------------------------------------
-- Shared prices: the scans of guild members and Battle.net friends with Fika Planner, from the same AH
----------------------------------------------------------------------------------------------------
-- FikaPlannerDB.sharedPrices[market][account] = { at (last heard), items = itemID -> flat list: time, price }.
-- Each account sends only its own scans, so nothing comes back twice through a third player.
local sharedDays, maxSharedSamples = 30, 60

local function sharedPeers()
	FikaPlannerDB.sharedPrices = FikaPlannerDB.sharedPrices or {}
	local market = Planner.MarketKey()
	FikaPlannerDB.sharedPrices[market] = FikaPlannerDB.sharedPrices[market] or {}
	return FikaPlannerDB.sharedPrices[market]
end

-- Flat lists by time to one list by time, where a price within visitSeconds of the last kept one is the same AH visit
-- and replaces it, as in RecordPrice.
local function mergeVisits(lists)
	local entries = {}
	for _, samples in ipairs(lists) do
		for index = 1, #samples, 2 do entries[#entries + 1] = { samples[index], samples[index + 1] } end
	end
	table.sort(entries, function(left, right) return left[1] < right[1] end)
	local merged = {}
	for _, entry in ipairs(entries) do
		local count = #merged
		if count >= 2 and entry[1] - merged[count - 1] < visitSeconds then count = count - 2 end
		merged[count + 1], merged[count + 2] = entry[1], entry[2]
	end
	return merged
end

-- Your prices and your friends' of one item, cached per log version.
local mergedCache = {}
local function samplesOf(itemID)
	if mergedCache.version ~= Planner.priceLogVersion then mergedCache = { version = Planner.priceLogVersion, items = {} } end
	local cached = mergedCache.items[itemID]
	if cached then return cached end
	local lists = { realmLog()[itemID] or {} }
	for _, peer in pairs(sharedPeers()) do
		if peer.items[itemID] then lists[#lists + 1] = peer.items[itemID] end
	end
	cached = lists[2] and mergeVisits(lists) or lists[1]
	mergedCache.items[itemID] = cached
	return cached
end

local digits = "0123456789abcdefghijklmnopqrstuvwxyz"
local function base36(number)
	local text = ""
	repeat
		local rest = number % 36
		text, number = digits:sub(rest + 1, rest + 1) .. text, (number - rest) / 36
	until number == 0
	return text
end

-- One message per item with your own prices of the last sharedDays days, at most maxSharedSamples (the newest):
-- "P^2^account^market^itemID^time:price,..." with the time in minutes since wireZero, both in base 36.
-- People.lua encodes the market and sends them.
function Planner.SharedPriceMessages(encode)
	local messages, oldest = {}, time() - sharedDays * 86400
	local head = table.concat({ "P", "2", Planner.SharingAccount(), encode(Planner.MarketKey()) }, "^")
	for itemID, samples in pairs(realmLog()) do
		local first = #samples + 1
		while first > 2 and samples[first - 2] >= oldest and (#samples - first + 1) / 2 < maxSharedSamples do first = first - 2 end
		if trackedItems()[itemID] and first <= #samples then
			local parts = {}
			for index = first, #samples, 2 do
				parts[#parts + 1] = base36(math.floor((samples[index] - wireZero) / 60)) .. ":" .. base36(math.floor(samples[index + 1]))
			end
			messages[#messages + 1] = head .. "^" .. itemID .. "^" .. table.concat(parts, ",")
		end
	end
	table.sort(messages)
	return messages
end

-- The messages that changed since they last went to everyone (the AH closing sends only those).
local lastSentPrices = {}
function Planner.ChangedSharedPrices(messages)
	local changed, sent = {}, {}
	for _, message in ipairs(messages) do
		sent[message] = true
		if not lastSentPrices[message] then changed[#changed + 1] = message end
	end
	lastSentPrices = sent
	return changed
end

-- A friend's prices of one item (fields split on "^", the market decoded). Our own coming back, another AH, an
-- untracked item or an older protocol change nothing.
function Planner.MergeSharedPrices(list, market)
	local account, itemID = list[3], tonumber(list[5])
	-- Version 1 counted from the sender's local midnight: right for a friend in your time zone.
	local zero = list[2] == "2" and wireZero or list[2] == "1" and scanDayZero
	if not zero or not account or account == "" or #account > 20 or account == Planner.SharingAccount() or market ~= Planner.MarketKey()
		or not (itemID and trackedItems()[itemID]) then return end
	local incoming, now = {}, time()
	for minutes, price in (list[6] or ""):gmatch("(%w+):(%w+)") do
		local at, copper = tonumber(minutes, 36), tonumber(price, 36)
		at = at and zero + at * 60
		if at and copper and copper > 0 and at <= now + 3600 and at > now - keptDays * 86400 and #incoming < maxSharedSamples * 2
			and (not incoming[1] or at > incoming[#incoming - 1]) then
			incoming[#incoming + 1], incoming[#incoming + 2] = at, copper
		end
	end
	if #incoming == 0 then return end
	local peers = sharedPeers()
	local peer = peers[account] or { items = {} }
	peers[account] = peer
	peer.at = now
	-- Both lists are by time: one walk merges them, the same AH visit kept once.
	local kept, merged, keptIndex, incomingIndex = peer.items[itemID] or {}, {}, 1, 1
	while kept[keptIndex] or incoming[incomingIndex] do
		local list, index
		if not incoming[incomingIndex] or (kept[keptIndex] and kept[keptIndex] <= incoming[incomingIndex]) then
			list, index, keptIndex = kept, keptIndex, keptIndex + 2
		else
			list, index, incomingIndex = incoming, incomingIndex, incomingIndex + 2
		end
		local count = #merged
		if count >= 2 and list[index] - merged[count - 1] < visitSeconds then count = count - 2 end
		merged[count + 1], merged[count + 2] = list[index], list[index + 1]
	end
	peer.items[itemID] = merged
	Planner.priceLogVersion = Planner.priceLogVersion + 1
	Planner.RequestRefresh("priceLog")
end

----------------------------------------------------------------------------------------------------
-- Day prices and the weekday grid
----------------------------------------------------------------------------------------------------
-- Day number to the lowest price seen that day: Auctionator's history (21 days by default, any item) and the saved
-- prices. Also day number to the highest, from Auctionator only.
local function dayLows(itemID)
	local lows, highs = {}, {}
	local database = Auctionator and Auctionator.Database
	if database and database.GetPriceHistory then
		local isRead, history = pcall(database.GetPriceHistory, database, tostring(itemID))
		for _, entry in ipairs(isRead and history or {}) do
			local day = tonumber(entry.rawDay)
			if day and entry.minSeen and entry.minSeen > 0 then lows[day], highs[day] = entry.minSeen, entry.maxSeen end
		end
	end
	local samples = samplesOf(itemID)
	for index = 1, #samples, 2 do
		local day = dayOf(samples[index])
		if not lows[day] or samples[index + 1] < lows[day] then lows[day] = samples[index + 1] end
	end
	-- A listing under what a vendor pays is gone at once: it never makes a day's price.
	local vendorSellPrice = Planner.VendorSellPrice(itemID)
	for day, low in pairs(lows) do lows[day] = math.max(low, vendorSellPrice) end
	return lows, highs
end

-- An item's AH lowest by day, for the Selling tab's PRICE chart: day lows and the time of a day's noon.
function Planner.ItemDayLows(itemID)
	return dayLows(itemID), noonOf, dayOf(time())
end

-- AH usual: the median of the day lows of the 3 days before and the 3 days after (and the day itself). A centered
-- window, so a price that rises or falls all month favors no weekday.
local function normalOn(lows, day)
	local values = {}
	for nearDay = day - 3, day + 3 do
		if lows[nearDay] then values[#values + 1] = lows[nearDay] end
	end
	if #values == 0 then return nil end
	table.sort(values)
	local middle = (#values + 1) / 2
	return (values[math.floor(middle)] + values[math.ceil(middle)]) / 2
end

-- Row 1 is Monday.
local function weekdayRow(clockTime)
	return (date("*t", clockTime).wday + 5) % 7 + 1
end

local function emptyGrid()
	local grid = { hours = {} }
	for block = 1, 24 / blockHours do grid.hours[block] = { sum = 0, weight = 0, scans = 0, dates = {} } end
	for row = 1, 7 do
		grid[row] = { day = { sum = 0, weight = 0, dates = {} } }
		for block = 1, 24 / blockHours do grid[row][block] = { sum = 0, weight = 0, scans = 0, dates = {} } end
	end
	return grid
end

-- Adds one item's distance from AH usual into the grid, weighted by its share of the cost. Today and the 2 days before
-- are left out until they have 3 days after them: their AH usual would lean on the days before only.
local function addToGrid(grid, itemID, lows, weight)
	local samples, lastDay = samplesOf(itemID), dayOf(time()) - 3
	for index = 1, #samples, 2 do
		local at, price = samples[index], samples[index + 1]
		local normal = dayOf(at) <= lastDay and normalOn(lows, dayOf(at))
		if normal then
			local block = math.floor(date("*t", at).hour / blockHours) + 1
			for _, cell in ipairs({ grid[weekdayRow(at)][block], grid.hours[block] }) do
				cell.sum, cell.weight, cell.scans = cell.sum + weight * (price / normal - 1), cell.weight + weight, cell.scans + 1
				cell.dates[dayOf(at)] = true
			end
		end
	end
	for day, low in pairs(lows) do
		if day <= lastDay then
			local normal = normalOn(lows, day)
			local cell = grid[weekdayRow(noonOf(day))].day
			cell.sum, cell.weight = cell.sum + weight * (low / normal - 1), cell.weight + weight
			cell.dates[day] = true
		end
	end
	return grid
end

-- A cell's change is its weighted distance from normal (-0.12 is 12% under), dateCount the days it has prices from.
-- grid.hours has the same cells for each 4 hours of any day.
local function finishGrid(grid)
	for _, cells in ipairs({ grid[1], grid[2], grid[3], grid[4], grid[5], grid[6], grid[7], grid.hours }) do
		for _, cell in pairs(cells) do
			cell.change = cell.weight > 0 and cell.sum / cell.weight or nil
			local dateCount = 0
			for _ in pairs(cell.dates) do dateCount = dateCount + 1 end
			cell.dateCount, cell.dates = dateCount, nil
		end
	end
	return grid
end

local function latestDay(lows)
	local latest
	for day in pairs(lows) do latest = math.max(latest or day, day) end
	return latest
end

-- The last scan when it is from the day of the last day low: a later scan that day is the price now, not the day's lowest.
local function currentPrice(itemID, lowDay, low)
	if not low then return nil end
	local samples = samplesOf(itemID)
	-- A friend's clock can run up to an hour ahead: skip a scan from a later day.
	for index = #samples - 1, 1, -2 do
		local day = dayOf(samples[index])
		if day == lowDay then return samples[index + 1] end
		if day < lowDay then break end
	end
	return low
end

local trendCache, gridCache = {}, {}
-- The weekday grids of a craft: { buyGrid, sellGrid, sellNormal, reagentNormal }. They use every saved day whatever the
-- range: they need all the scans they can get. Only the open craft needs them, so the list rows never build them.
function Planner.PriceGrids(craft)
	local today = dayOf(time())
	-- An essence transmute makes an essence that also has its own page: the spell keeps them apart.
	local key = craft.itemID .. ":" .. tostring(craft.spellID)
	local cached = gridCache[key]
	if cached and cached.priceVersion == Planner.priceVersion and cached.logVersion == Planner.priceLogVersion and cached.today == today
		and cached.gameReagentsVersion == Planner.gameReagentsVersion then
		return cached.grids
	end
	local sellLows = dayLows(craft.itemID)
	local grids = { sellGrid = finishGrid(addToGrid(emptyGrid(), craft.itemID, sellLows, 1)), sellNormal = normalOn(sellLows, latestDay(sellLows) or today) }
	-- Each reagent weighs its share of the cost; the normal cost needs a price for every reagent.
	local buyGrid, reagentNormal = emptyGrid(), 0
	for _, reagent in ipairs(craftReagents(craft)) do
		local lows = dayLows(reagent.itemID)
		local normal = normalOn(lows, latestDay(lows) or today)
		if normal then addToGrid(buyGrid, reagent.itemID, lows, normal * reagent.count) end
		reagentNormal = normal and reagentNormal and reagentNormal + normal * reagent.count or nil
	end
	grids.buyGrid, grids.reagentNormal = finishGrid(buyGrid), reagentNormal
	gridCache[key] = { priceVersion = Planner.priceVersion, logVersion = Planner.priceLogVersion, today = today, gameReagentsVersion = Planner.gameReagentsVersion, grids = grids }
	return grids
end

-- days: how many days the lines cover, nil for all. Returns { firstDay, today, dayZero (a day's time is dayZero + day *
-- 86400), reagentRows, sell = day -> price, high = day -> Auctionator's highest, reagents = day -> cost, reagentPrices =
-- day -> { price per reagent }, scans = day -> list of times, lastSell, lastSellDay, lastScanAt, sellSeenAt (the craft's own), seenAt (also its reagents'), lastReagentPrices, usual (AH usual around
-- the last day with a price, whatever the range), lastCost, lastProfit (one craft after the AH cut, at the last prices:
-- the last scan of a day, not its lowest) }.
function Planner.PriceTrend(craft, days)
	local today = dayOf(time())
	-- An essence transmute makes an essence that also has its own row: the spell keeps them apart.
	local key = craft.itemID .. ":" .. tostring(craft.spellID) .. ":" .. tostring(days)
	local cached = trendCache[key]
	if cached and cached.priceVersion == Planner.priceVersion and cached.logVersion == Planner.priceLogVersion and cached.today == today
		and cached.gameReagentsVersion == Planner.gameReagentsVersion then
		return cached.trend
	end
	local reagents = craftReagents(craft)
	local sellLows, sellHighs = dayLows(craft.itemID)
	local reagentLows = {}
	local firstDay = today
	for day in pairs(sellLows) do firstDay = math.min(firstDay, day) end
	for index, reagent in ipairs(reagents) do
		reagentLows[index] = dayLows(reagent.itemID)
		for day in pairs(reagentLows[index]) do firstDay = math.min(firstDay, day) end
	end
	if days then firstDay = math.max(firstDay, today - days + 1) end

	local trend = { firstDay = firstDay, today = today, dayZero = scanDayZero, reagentRows = reagents, sell = {}, high = {}, reagents = {}, reagentPrices = {},
		scans = {} }
	-- A reagent without a price that day keeps its last one, so the cost line has no holes.
	local lastPrices, lastDays = {}, {}
	for day = firstDay - 7, today do
		local isComplete, cost, prices = true, 0, {}
		for index, reagent in ipairs(reagents) do
			if reagentLows[index][day] then lastPrices[index], lastDays[index] = reagentLows[index][day], day end
			if not lastPrices[index] then isComplete = false else cost, prices[index] = cost + lastPrices[index] * reagent.count, lastPrices[index] end
		end
		if day >= firstDay then
			trend.sell[day] = sellLows[day]
			if sellLows[day] and sellHighs[day] and sellHighs[day] > sellLows[day] then trend.high[day] = sellHighs[day] end
			if isComplete and #reagents > 0 then trend.reagents[day], trend.reagentPrices[day] = cost, prices end
		end
	end
	for day = firstDay, today do
		if trend.sell[day] then trend.lastSell, trend.lastSellDay = trend.sell[day], day end
	end
	trend.lastSell = currentPrice(craft.itemID, trend.lastSellDay, trend.lastSell)
	trend.lastReagentPrices = {}
	if trend.reagents[today] then
		trend.lastCost = 0
		for index, reagent in ipairs(reagents) do
			trend.lastReagentPrices[index] = currentPrice(reagent.itemID, lastDays[index], lastPrices[index])
			trend.lastCost = trend.lastCost + trend.lastReagentPrices[index] * reagent.count
		end
	end
	local lastLowDay = latestDay(sellLows)
	trend.usual = lastLowDay and normalOn(sellLows, lastLowDay)
	trend.lastProfit = trend.lastSell and trend.lastCost and trend.lastSell * (1 - Planner.auctionCut) - trend.lastCost
	local samples = samplesOf(craft.itemID)
	for index = 1, #samples, 2 do
		local day = dayOf(samples[index])
		if day >= firstDay then
			trend.scans[day] = trend.scans[day] or {}
			table.insert(trend.scans[day], samples[index])
		end
		trend.lastScanAt = samples[index]
	end

	-- When its oldest price was seen: the craft or a reagent, each at its newest (the list's amber age).
	local function seenAt(itemID, lows)
		local itemSamples = samplesOf(itemID)
		local sampleAt, lowDay = itemSamples[#itemSamples - 1], latestDay(lows)
		-- Auctionator keeps only the day: its end, at the latest now.
		if lowDay and (not sampleAt or lowDay > dayOf(sampleAt)) then return math.min(time(), scanDayZero + (lowDay + 1) * 86400) end
		return sampleAt
	end
	trend.sellSeenAt = seenAt(craft.itemID, sellLows)
	trend.seenAt = trend.sellSeenAt
	for index, reagent in ipairs(trend.seenAt and reagents or {}) do
		local reagentAt = seenAt(reagent.itemID, reagentLows[index])
		if reagentAt and reagentAt < trend.seenAt then trend.seenAt = reagentAt end
	end

	trendCache[key] = { priceVersion = Planner.priceVersion, logVersion = Planner.priceLogVersion, today = today, gameReagentsVersion = Planner.gameReagentsVersion, trend = trend }
	return trend
end

-- An item's AH usual before its last day with a price: the middle day low of the 7 days before it. The last day
-- (today's prices) stays out, so a spike never lifts its own usual. Nil with under 3 such days, too few to call a price
-- unusual. Kept per item until the prices, the searches, the log or the day change.
local usualCache = {}
function Planner.ItemUsualPrice(itemID)
	if not itemID then return nil end
	local today = dayOf(time())
	if usualCache.priceVersion ~= Planner.priceVersion or usualCache.searchCount ~= Planner.priceSearchCount
		or usualCache.logVersion ~= Planner.priceLogVersion or usualCache.today ~= today then
		usualCache = { priceVersion = Planner.priceVersion, searchCount = Planner.priceSearchCount, logVersion = Planner.priceLogVersion, today = today,
			byItemID = {} }
	end
	local usual = usualCache.byItemID[itemID]
	if usual == nil then
		local lows = dayLows(itemID)
		local lastDay, values = latestDay(lows), {}
		for day = (lastDay or 0) - 7, (lastDay or 0) - 1 do
			if lows[day] then values[#values + 1] = lows[day] end
		end
		usual = false
		if #values >= 3 then
			table.sort(values)
			local middle = (#values + 1) / 2
			usual = (values[math.floor(middle)] + values[math.ceil(middle)]) / 2
		end
		usualCache.byItemID[itemID] = usual
	end
	return usual or nil
end

-- The item tooltip's AH usual line: { usual, now } (AH usual around the last day with a price, and the price now: the
-- planner's AH price, the one Auctionator's Auction line above shows, else the item page's), or false. Kept per item
-- until the prices, the searches, the log or the day change; the tooltip keeps its text in it.
local tooltipUsualCache = {}
function Planner.ItemUsualNow(itemID)
	local today = dayOf(time())
	if tooltipUsualCache.priceVersion ~= Planner.priceVersion or tooltipUsualCache.searchCount ~= Planner.priceSearchCount
		or tooltipUsualCache.logVersion ~= Planner.priceLogVersion or tooltipUsualCache.today ~= today then
		tooltipUsualCache = { priceVersion = Planner.priceVersion, searchCount = Planner.priceSearchCount, logVersion = Planner.priceLogVersion,
			today = today, byItemID = {} }
	end
	local entry = tooltipUsualCache.byItemID[itemID]
	if entry == nil then
		local lows = dayLows(itemID)
		local lastDay = latestDay(lows)
		local usual = lastDay and normalOn(lows, lastDay)
		entry = usual and { usual = usual, now = Planner.ItemAuctionPrice(itemID) or currentPrice(itemID, lastDay, lows[lastDay]) } or false
		tooltipUsualCache.byItemID[itemID] = entry
	end
	return entry
end

-- "-12%": a price against AH usual, green when 5% or more under it, else gray; "+1.2k%" from 1000%.
function Planner.UsualChangeText(price, usual)
	local change = math.floor((price / usual - 1) * 100 + 0.5)
	local text = change >= 1000 and string.format("+%.1fk%%", change / 1000) or ((change > 0 and "+" or "") .. change .. "%")
	return Planner.Style.Colorize(change <= -5 and "green" or "textDim", text)
end

-- The Selling tab's BEST DAY: per weekday (1 is Monday) its last 8 days with a price, newest first, each { at (its
-- noon), low, usual, change }, and their average change with 2 days or more. The last 3 days wait until they have 3 days after them, and a
-- day needs a price within the 3 days before and the 3 after: else its AH usual leans one way (a gap, the oldest day).
-- best: the weekday whose every day sold above AH usual, 2 days or more and 1% or more on average, the highest when
-- several do; shown: best, else the highest average with 2 days or more (for "No clear day"); today: today's weekday.
-- False without any weekday of 2 days. Kept per item until the prices, the searches, the log or the day change.
local maxBestDayWeeks = 8
local bestDayCache = {}
function Planner.ItemBestDay(itemID)
	local today = dayOf(time())
	if bestDayCache.priceVersion ~= Planner.priceVersion or bestDayCache.searchCount ~= Planner.priceSearchCount
		or bestDayCache.logVersion ~= Planner.priceLogVersion or bestDayCache.today ~= today then
		bestDayCache = { priceVersion = Planner.priceVersion, searchCount = Planner.priceSearchCount, logVersion = Planner.priceLogVersion, today = today,
			byItemID = {} }
	end
	local entry = bestDayCache.byItemID[itemID]
	if entry ~= nil then return entry end
	local lows = dayLows(itemID)
	local function hasPrice(fromDay, toDay)
		for day = fromDay, toDay do
			if lows[day] then return true end
		end
		return false
	end
	local weekdays = {}
	for row = 1, 7 do weekdays[row] = { days = {} } end
	for day, low in pairs(lows) do
		if day <= today - 3 and hasPrice(day - 3, day - 1) and hasPrice(day + 1, day + 3) then
			local usual = normalOn(lows, day)
			table.insert(weekdays[weekdayRow(noonOf(day))].days, { at = noonOf(day), low = low, usual = usual, change = low / usual - 1 })
		end
	end
	local best, shown
	for row, weekday in ipairs(weekdays) do
		table.sort(weekday.days, function(a, b) return a.at > b.at end)
		for index = #weekday.days, maxBestDayWeeks + 1, -1 do weekday.days[index] = nil end
		local sum, isAllUp = 0, true
		-- Higher: +1% or more once rounded, as the hover shows it.
		for _, day in ipairs(weekday.days) do sum, isAllUp = sum + day.change, isAllUp and day.change >= 0.005 end
		if #weekday.days >= 2 then
			weekday.change = sum / #weekday.days
			if not shown or weekday.change > weekdays[shown].change then shown = row end
			if isAllUp and weekday.change >= 0.01 and (not best or weekday.change > weekdays[best].change) then best = row end
		end
	end
	entry = shown and { weekdays = weekdays, best = best, shown = best or shown, today = weekdayRow(noonOf(today)) } or false
	bestDayCache.byItemID[itemID] = entry
	return entry
end

-- A price spike: 50% or more above AH usual. Returns the usual price, else nil. Cheap prices never count.
Planner.priceSpikeRatio = 1.5
function Planner.PriceSpikeUsual(itemID, price)
	local usual = price and Planner.ItemUsualPrice(itemID)
	if usual and usual > 0 and price >= usual * Planner.priceSpikeRatio then return usual end
end

-- "+85%", "+1.2k%" from 1000%, like the sell marks.
function Planner.SpikePercentText(now, usual)
	local percent = math.floor((now / usual - 1) * 100 + 0.5)
	if percent >= 1000 then return string.format("+%.1fk%%", percent / 1000) end
	return "+" .. percent .. "%"
end

-- What a price spike (Planner.PathPriceSpikes) is: "Pattern: Thorium Shells costs 4.98g at AH, usual 2.69g".
function Planner.PriceSpikeText(spike)
	return string.format("%s %s %s at AH, usual %s", Planner.ItemName(spike), spike.isSale and "sells for" or "costs",
		Planner.Style.GoldText(spike.price), Planner.Style.GoldText(spike.usual))
end

-- A starred item as a craft with no reagents, so PriceTrend and PriceGrids take it like an essence.
local favoriteCrafts = {}
function Planner.FavoriteCraft(itemID)
	local craft = favoriteCrafts[itemID] or { itemID = itemID, reagents = {}, isItem = true }
	favoriteCrafts[itemID] = craft
	craft.name = (C_Item.GetItemInfo(itemID)) or Planner.SearchItemName(itemID) or craft.name or ("Item " .. itemID)
	return craft
end

-- The page of an item on the Trends tab: its tracked entry (a craft or an essence), else the item alone.
function Planner.TrendItem(itemID)
	for _, craft in ipairs(Planner.trendCrafts) do
		if craft.itemID == itemID then return craft end
	end
	return Planner.FavoriteCraft(itemID)
end

-- Search on the Trends tab: every item Auctionator has a price for (its keys that are an item id; gear also has a
-- "g:" key per item level) and every item in the price log, by name.
-- The index: searchNames item id -> name in lower case, displayNames the name as the game writes it (a result row
-- shows it when the game's cache has dropped the item), namedIDs the ids with a name in the order read (a search reads
-- only those), Planner.searchWanted the known ids with no name yet. Ids only grow: a new Auctionator key or log item
-- is added, nothing is built again.
-- Reading: names in the game's cache are read a few ms per frame. The cache is small: a name asked for and read later
-- is often pushed out again by the next ones ("Cache that forgets"). So each name it does not have is loaded on its
-- own, at most 50 at a time, and read the moment any load event brings it (Planner.OnSearchItemLoaded), also a late
-- answer or a load another addon asked for.
local searchKnown, searchNames, displayNames, namedIDs, unloadedIDs = {}, {}, {}, {}, {}
local searchWanted = Planner.searchWanted
local readQueue, readAt, loadQueue, loadAt = {}, 1, {}, 1
-- searchLoading: item id -> the time its load was asked.
local searchLoading, loadingCount = {}, 0
local isStepDue, isCheckDue, isRetry = false, false, false
local sourceKey, nextRetryAt, searchTotal, checkedPending = nil, 0, 0, nil
local frameMs, maxLoading, loadSeconds, retrySeconds = 4, 50, 10, 30
local readsSearchNames = { searchNames = true }
-- Goes up when names were added, the count still to read changed, or reading ends or stops: the Trends list then
-- searches again, which also goes on with a stopped reading.
local indexVersion = 0
function Planner.SearchIndexVersion() return indexVersion end

local function pendingCount()
	return #readQueue - readAt + 1 + #loadQueue - loadAt + 1 + loadingCount
end
-- How many of the known items still wait for their name, and how many there are: the loader under the search field.
function Planner.SearchNamesPending() return pendingCount(), searchTotal end
-- The item's name as the search read it, for a row whose item the game's cache has dropped.
function Planner.SearchItemName(itemID) return displayNames[itemID] end

local function addSearchID(itemID)
	searchKnown[itemID], searchWanted[itemID] = true, true
	searchTotal = searchTotal + 1
	readQueue[#readQueue + 1] = itemID
	isRetry = false
end

-- Numeric keys for search, lowercase string keys for pattern reads. Fill both in the background.
function Planner.SearchItemID(name)
	return searchNames[name:lower()]
end

local function addName(itemID, name)
	searchWanted[itemID] = nil
	local lower = name:lower()
	searchNames[itemID], displayNames[itemID], searchNames[lower] = lower, name, itemID
	Planner.failedPatterns = nil
	if Planner.pendingCrafts and Planner.pendingCrafts[lower] then Planner.CraftNameLoaded(itemID, name) end
	namedIDs[#namedIDs + 1] = itemID
end

-- Adds the ids Auctionator or the price log got since the last call: a lookup per key, no new tables. Only on the
-- field's focus and a typed search, never on a redraw: at AH the prices move all the time.
local function addNewSearchIDs()
	local key = Planner.priceVersion .. ":" .. Planner.priceLogVersion
	if sourceKey == key then return end
	sourceKey = key
	local database = Auctionator and Auctionator.Database
	if database and type(database.db) == "table" then
		for dbKey in pairs(database.db) do
			local itemID = tonumber(dbKey)
			if itemID and not searchKnown[itemID] then addSearchID(itemID) end
		end
	end
	for itemID, samples in pairs(realmLog()) do
		if not searchKnown[itemID] and #samples > 0 then addSearchID(itemID) end
	end
end

-- A name only if the game has it now: never a load request (IsItemDataCachedByID asks nothing).
local function cachedName(itemID)
	if C_Item.IsItemDataCachedByID and not C_Item.IsItemDataCachedByID(itemID) then return nil end
	return C_Item.GetItemNameByID(itemID)
end

local function isPaused()
	return InCombatLockdown() or not Planner.ShownTabReads(readsSearchNames)
end

local step, check
local function scheduleStep()
	if isStepDue then return end
	isStepDue = true
	C_Timer.After(0, step)
end
local function scheduleCheck()
	if isCheckDue then return end
	isCheckDue = true
	C_Timer.After(0.5, check)
end

-- Every 0.5 s while names are read: the Trends list shows the names and the loader, and a load with no answer after
-- 10 s counts as not loaded (its answer is still read when it comes). Stops in combat and when the Trends tab does not
-- show, like the frames; the redraw after combat or on show goes on. When nothing waits any more the reading has ended.
check = Planner.Measured("timer:search names check", function()
	isCheckDue = false
	if isPaused() then
		indexVersion = indexVersion + 1
		return
	end
	local now = GetTime()
	for itemID, askedAt in pairs(searchLoading) do
		if now - askedAt >= loadSeconds then
			searchLoading[itemID] = nil
			loadingCount = loadingCount - 1
			unloadedIDs[#unloadedIDs + 1] = itemID
		end
	end
	local pending = pendingCount()
	if pending ~= checkedPending or pending == 0 then
		checkedPending = pending
		indexVersion = indexVersion + 1
		Planner.RequestRefresh("searchNames")
	end
	if pending == 0 then
		isRetry = false
		nextRetryAt = now + retrySeconds
		return
	end
	scheduleCheck()
	if loadingCount < maxLoading then scheduleStep() end
end)

-- One frame: names in the cache for at most 4 ms; once those are all read, loads for the others up to 50 at a time.
-- Stops in combat and when the Trends tab does not show: the redraw after combat, or when it shows again, searches
-- again and goes on.
step = Planner.Measured("timer:search names", function()
	isStepDue = false
	if isPaused() then
		indexVersion = indexVersion + 1
		return
	end
	local stopAt = debugprofilestop() + frameMs
	while readAt <= #readQueue do
		local itemID = readQueue[readAt]
		readAt = readAt + 1
		if searchWanted[itemID] then
			local name = cachedName(itemID)
			if name then addName(itemID, name) else loadQueue[#loadQueue + 1] = itemID end
		end
		if readAt % 10 == 0 and debugprofilestop() >= stopAt then break end
	end
	if readAt <= #readQueue then
		scheduleStep()
		scheduleCheck()
		return
	end
	readQueue, readAt = {}, 1
	-- A load can answer inside the request: the count of requests a frame sends is capped too.
	local now, sent = GetTime(), 0
	while loadingCount < maxLoading and sent < maxLoading and loadAt <= #loadQueue do
		local itemID = loadQueue[loadAt]
		loadAt = loadAt + 1
		if searchWanted[itemID] and not searchLoading[itemID] then
			searchLoading[itemID] = now
			loadingCount, sent = loadingCount + 1, sent + 1
			C_Item.RequestLoadItemDataByID(itemID)
		end
	end
	if loadAt > #loadQueue then loadQueue, loadAt = {}, 1 end
	scheduleCheck()
end)

-- From the item load events (FikaPlanner.lua), for a known item with no name yet: its name is read now, before the
-- next answers push it out of the cache. The next loads start on the next frame, once for a burst of answers.
function Planner.OnSearchItemLoaded(itemID, isLoaded)
	local wasLoading = searchLoading[itemID] ~= nil
	if wasLoading then
		searchLoading[itemID] = nil
		loadingCount = loadingCount - 1
	end
	local name = isLoaded and C_Item.GetItemNameByID(itemID)
	if name then
		addName(itemID, name)
	elseif wasLoading then
		unloadedIDs[#unloadedIDs + 1] = itemID
	end
	if wasLoading and #loadQueue >= loadAt and not isPaused() then scheduleStep() end
end

-- Goes on with the reading, and 30 s after one ended reads again the names the game could not load (from the cache
-- first). That retry does not count as reading: the list and the loader hold still.
local function readNames()
	if InCombatLockdown() then return end
	if pendingCount() == 0 and #unloadedIDs > 0 and GetTime() >= nextRetryAt then
		for _, itemID in ipairs(unloadedIDs) do
			if searchWanted[itemID] then readQueue[#readQueue + 1] = itemID end
		end
		unloadedIDs, isRetry = {}, true
	end
	if pendingCount() > 0 then scheduleStep() end
end

local function isReading()
	return pendingCount() > 0 and not isRetry
end

-- On the search field's focus and on each typed search: new items are added and their names read in the background.
Planner.PrepareAHItemSearch = Planner.Measured("search:new items", function()
	if InCombatLockdown() then return end
	addNewSearchIDs()
	readNames()
end)

-- Names that start with the text first, then by name, then by id (many items share a name).
local function isBefore(isStart, name, itemID, other)
	if isStart ~= other.isStart then return isStart end
	if name ~= other.name then return name < other.name end
	return itemID < other.itemID
end

-- The items whose name holds the text, among the names read so far: { itemIDs = the first maxItems, total = every
-- match, isReading = names are still being read }. It never asks the game itself.
-- lastSearch keeps every match in index order, so a longer text (the next letter) reads only those.
local lastSearch = {}
function Planner.SearchAHItems(text, maxItems)
	local needle = (text or ""):lower():match("^%s*(.-)%s*$")
	if needle == "" then return { itemIDs = {}, total = 0 } end
	readNames()
	-- Names are only added, so their count says whether the last matches still hold.
	local namedCount = #namedIDs
	local key = needle .. ":" .. maxItems .. ":" .. namedCount
	if lastSearch.key == key then
		lastSearch.result.isReading = isReading()
		return lastSearch.result
	end
	local isNarrowing = lastSearch.namedCount == namedCount and needle:find(lastSearch.needle, 1, true) ~= nil
	-- The best maxItems kept in order as they come, so thousands of matches are never sorted.
	local best, matches, total = {}, {}, 0
	for _, itemID in ipairs(isNarrowing and lastSearch.matches or namedIDs) do
		local name = searchNames[itemID]
		local at = name:find(needle, 1, true)
		if at then
			total = total + 1
			matches[total] = itemID
			local isStart = at == 1
			if #best < maxItems or isBefore(isStart, name, itemID, best[#best]) then
				local index = #best + 1
				while index > 1 and isBefore(isStart, name, itemID, best[index - 1]) do index = index - 1 end
				table.insert(best, index, { itemID = itemID, name = name, isStart = isStart })
				best[maxItems + 1] = nil
			end
		end
	end
	local itemIDs = {}
	for index, match in ipairs(best) do itemIDs[index] = match.itemID end
	lastSearch = { key = key, namedCount = namedCount, needle = needle, matches = matches,
		result = { itemIDs = itemIDs, total = total, isReading = isReading() } }
	return lastSearch.result
end

-- Deals: items Auctionator's last full scan saw at least 20% under their AH usual, an AH usual of 50s or more (so
-- cheap trash stays out), the best 10 by how far under. The database is read once per scan, never per AH event; new
-- prices only check the 30 found again. A scan older than a day shows none: deals sell fast.
local dealShare, dealMinUsual, maxDeals, maxDealChecks, dealHours = 0.8, 5000, 10, 30, 24
local scanCandidates, lastDeals = {}, {}

local function dayLowNumber(entry, dayKey)
	local low = type(entry.l) == "table" and entry.l[dayKey]
	if type(low) ~= "number" or low <= 0 then low = entry.h[dayKey] end
	return type(low) == "number" and low > 0 and low or nil
end

-- The middle of the day lows of the scan day and the 3 before; an item needs 2 of the days before. One table for every
-- item: thousands are read after a scan.
local usualValues = {}
local function scanDayUsual(entry, dayKeys)
	local count, before = 0, 0
	for offset = 0, 3 do
		local low = dayLowNumber(entry, dayKeys[offset])
		if low then
			if offset > 0 then before = before + 1 end
			-- Insertion sort into the first count slots.
			local index = count
			while index > 0 and usualValues[index] > low do
				usualValues[index + 1] = usualValues[index]
				index = index - 1
			end
			usualValues[index + 1] = low
			count = count + 1
		end
	end
	if before < 2 then return nil end
	local middle = (count + 1) / 2
	return (usualValues[math.floor(middle)] + usualValues[math.ceil(middle)]) / 2
end

-- The 30 items furthest under their AH usual in the scan: { itemID, share }, and how many items the scan saw, had
-- enough days to judge, had an AH usual of 50s or more and were 20% under it.
local function readScanCandidates(scanAt)
	local database = Auctionator.Database
	local scanDay = dayOf(scanAt)
	local dayKeys = {}
	for offset = 0, 3 do dayKeys[offset] = tostring(scanDay - offset) end
	local candidates, counts = {}, { seen = 0, judged = 0, worth = 0, under = 0 }
	for dbKey, entry in pairs(database.db) do
		if type(entry) == "table" and type(entry.s) == "number" and entry.s >= scanAt and type(entry.m) == "number" and entry.m > 0
			and type(entry.h) == "table" and tonumber(dbKey) then
			counts.seen = counts.seen + 1
			local usual = scanDayUsual(entry, dayKeys)
			if usual then
				counts.judged = counts.judged + 1
				if usual >= dealMinUsual then
					counts.worth = counts.worth + 1
					if entry.m <= usual * dealShare then
						counts.under = counts.under + 1
						candidates[#candidates + 1] = { itemID = tonumber(dbKey), share = entry.m / usual }
					end
				end
			end
		end
	end
	table.sort(candidates, function(left, right)
		if left.share ~= right.share then return left.share < right.share end
		return left.itemID < right.itemID
	end)
	for index = #candidates, maxDealChecks + 1, -1 do candidates[index] = nil end
	return candidates, counts
end

-- { scanAt, itemIDs, counts (nil for a scan older than a day) } or nil without a full scan.
function Planner.AHDeals()
	local scanAt = Planner.AuctionatorScanTime()
	local database = Auctionator and Auctionator.Database
	if not (scanAt and database and type(database.db) == "table") then return nil end
	if time() - scanAt > dealHours * 3600 then return { scanAt = scanAt, itemIDs = {} } end
	-- While a scan runs the database is half new: keep the last list.
	if Planner.IsAuctionatorScanning() then return lastDeals.result end
	local today = dayOf(time())
	if scanCandidates.scanAt ~= scanAt then
		local items, counts = readScanCandidates(scanAt)
		scanCandidates = { scanAt = scanAt, items = items, counts = counts }
	end
	if lastDeals.scanAt == scanAt and lastDeals.today == today and lastDeals.priceVersion == Planner.priceVersion
		and lastDeals.logVersion == Planner.priceLogVersion then
		return lastDeals.result
	end
	-- The row shows the item's own trend (the planner's scans count too), so a deal must still be one there.
	local confirmed = {}
	for _, candidate in ipairs(scanCandidates.items) do
		local trend = Planner.PriceTrend(Planner.TrendItem(candidate.itemID), 14)
		if trend.lastSell and trend.usual and trend.usual >= dealMinUsual and trend.lastSell <= trend.usual * dealShare then
			confirmed[#confirmed + 1] = { itemID = candidate.itemID, share = trend.lastSell / trend.usual }
		end
	end
	table.sort(confirmed, function(left, right)
		if left.share ~= right.share then return left.share < right.share end
		return left.itemID < right.itemID
	end)
	local itemIDs = {}
	for index = 1, math.min(#confirmed, maxDeals) do itemIDs[index] = confirmed[index].itemID end
	lastDeals = { scanAt = scanAt, today = today, priceVersion = Planner.priceVersion, logVersion = Planner.priceLogVersion,
		result = { scanAt = scanAt, itemIDs = itemIDs, counts = scanCandidates.counts } }
	return lastDeals.result
end


----------------------------------------------------------------------------------------------------
-- Scan cooldowns on Profit per day: the lowest price of every item its table reads
----------------------------------------------------------------------------------------------------
-- Each item once: the cooldown crafts with their reagents, and the essences (for the essence transmutes and Dedicated
-- Study).
function Planner.CooldownScanGroups()
	local isAdded, groups = {}, { crafts = {}, essences = {} }
	local function add(list, itemID)
		if isAdded[itemID] then return end
		isAdded[itemID], list[#list + 1] = true, itemID
	end
	for _, craft in ipairs(Planner.trendCrafts) do
		if craft.isItem then add(groups.essences, craft.itemID) end
	end
	for _, craft in ipairs(Planner.trendCrafts) do
		if not craft.isItem then
			add(groups.crafts, craft.itemID)
			for _, reagent in ipairs(craftReagents(craft)) do add(groups.crafts, reagent.itemID) end
		end
	end
	return groups
end

-- { itemIDs, isAsked, isAnswered, answered, startedAt, visit } while a scan waits for answers. Its own answers: another
-- search of the same item (the Selling checks) starts that item's answer over in Auction.lua, never the scan's count.
local cooldownScan

local function endCooldownScan(isSaved)
	if isSaved then
		FikaPlannerDB.cooldownScans = FikaPlannerDB.cooldownScans or {}
		FikaPlannerDB.cooldownScans[GetRealmName()] = cooldownScan.startedAt
	end
	cooldownScan = nil
	Planner.RequestRefresh("cooldownScan")
end

-- A scan belongs to its AH visit: one that outlived it (the AH closed while the tab was hidden) ends unsaved.
local function isScanVisitOver(scan)
	return not Planner.isAuctionHouseOpen or scan.visit ~= Planner.auctionVisit
end

-- Every lowest listing answer, and every search that counts as answered after 10 s (Auction.lua).
function Planner.NoteCooldownScanAnswer(itemID)
	local scan = cooldownScan
	if not (scan and scan.isAsked[itemID] and not scan.isAnswered[itemID]) then return end
	if isScanVisitOver(scan) then
		endCooldownScan(false)
		return
	end
	scan.isAnswered[itemID], scan.answered = true, scan.answered + 1
	if scan.answered >= #scan.itemIDs then endCooldownScan(true) else Planner.RequestRefresh("cooldownScan") end
end

-- Only at AH, never in combat. isQuiet: by itself (Planner.RefreshCooldownPrices), its searches give way to everything else.
function Planner.StartCooldownScan(isQuiet)
	if not Planner.isAuctionHouseOpen or InCombatLockdown() then return false end
	local groups, itemIDs, isAsked = Planner.CooldownScanGroups(), {}, {}
	for _, group in ipairs({ groups.crafts, groups.essences }) do
		for _, itemID in ipairs(group) do itemIDs[#itemIDs + 1], isAsked[itemID] = itemID, true end
	end
	local scan = { itemIDs = itemIDs, isAsked = isAsked, isAnswered = {}, answered = 0, startedAt = time(), visit = Planner.auctionVisit }
	cooldownScan = scan
	-- A search can wait for ever (an item key that never loads): the scan ends after 10 s plus 2 s an item, saved.
	C_Timer.After(10 + 2 * #itemIDs, function()
		-- Quiet searches can still wait then (Blizzard's sell view shows): without most answers the prices are not new.
		if cooldownScan == scan then endCooldownScan(not isScanVisitOver(scan) and (not isQuiet or scan.answered * 2 >= #itemIDs)) end
	end)
	-- What a craft buys needs its listings (how many at which price), so each reagent gets its own search. The rest need
	-- only their lowest price: one bulk search.
	local isReagent, reagentIDs, otherIDs = {}, {}, {}
	for _, craft in ipairs(Planner.trendCrafts) do
		for _, reagent in ipairs(craftReagents(craft)) do isReagent[reagent.itemID] = true end
	end
	-- An essence whose listings were read this visit was to buy (Planner.CheckListings): how many AH has must stay new.
	for _, itemID in ipairs(groups.essences) do isReagent[itemID] = isReagent[itemID] or Planner.ListedCount(itemID) ~= nil end
	for _, itemID in ipairs(itemIDs) do
		local list = isReagent[itemID] and reagentIDs or otherIDs
		list[#list + 1] = itemID
	end
	Planner.QueueLowestPrices(otherIDs, isQuiet)
	Planner.SearchLowestListings(reagentIDs, true, isQuiet)
	return true
end

-- When the prices of the cooldown crafts were last read: Scan cooldowns or Auctionator's full scan, the newer one.
function Planner.CooldownPricesAt()
	return Planner.CooldownScanAt() or Planner.AuctionatorScanTime()
end

-- The Cooldowns tab shows at AH: prices older than this are read again by itself.
local freshPriceSeconds = 5 * 60
-- One that got no answers (it ends after 42 s) is not tried again before this.
local retrySeconds, triedAt, triedVisit = 45, nil, nil
function Planner.RefreshCooldownPrices()
	if not Planner.isAuctionHouseOpen or InCombatLockdown() or Planner.IsAuctionBusy() or Planner.CooldownScanProgress() then return end
	if time() - (Planner.CooldownPricesAt() or 0) < freshPriceSeconds or triedVisit == Planner.auctionVisit and GetTime() - triedAt < retrySeconds then return end
	triedAt, triedVisit = GetTime(), Planner.auctionVisit
	Planner.StartCooldownScan(true)
end

-- Whether the prices that say which craft pays are new this AH visit: no Buy before that. Once true it stays so for the visit, so a
-- later read never takes a Buy away under the mouse. After holdSeconds the old prices do: AH can be busy, or not answer.
local holdSeconds, holdUntil, holdVisit, readVisit = 45, nil, nil, nil
function Planner.AreCooldownPricesRead()
	local visit = Planner.auctionVisit
	if readVisit == visit then return true end
	if time() - (Planner.CooldownPricesAt() or 0) < freshPriceSeconds or holdVisit == visit and GetTime() >= holdUntil then
		readVisit = visit
		return true
	end
	if holdVisit ~= visit then
		holdVisit, holdUntil = visit, GetTime() + holdSeconds
		C_Timer.After(holdSeconds, function()
			if Planner.isAuctionHouseOpen and Planner.auctionVisit == visit and readVisit ~= visit and not InCombatLockdown() then Planner.RequestRefresh("cooldownScan") end
		end)
	end
	return false
end

-- answered, total while a scan runs this AH visit, else nil.
function Planner.CooldownScanProgress()
	if not cooldownScan then return nil end
	if isScanVisitOver(cooldownScan) then
		cooldownScan = nil
		return nil
	end
	return cooldownScan.answered, #cooldownScan.itemIDs
end

-- When Scan cooldowns last ran at this realm; nil when Auctionator's full scan is newer: the title bar says that one.
function Planner.CooldownScanAt()
	local scanAt = (FikaPlannerDB.cooldownScans or {})[GetRealmName()]
	return scanAt and scanAt > (Planner.AuctionatorScanTime() or 0) and scanAt or nil
end

----------------------------------------------------------------------------------------------------
-- Profit per day of each cooldown
----------------------------------------------------------------------------------------------------
-- The chart line of each cooldown on the Trends tab's Profit per day view.
local compareColors = { [12360] = "xp", [251290] = "rested", [14342] = "trendSell", [15409] = "trendReagents", dedicatedStudy = "gold" }

-- The essence transmutes, one essence into one other, on the shared transmute cooldown. Listed here: the recipe data
-- misses Air to Fire and Earth to Water.
local essences = { air = { 7082, "Essence of Air" }, fire = { 7078, "Essence of Fire" }, earth = { 7076, "Essence of Earth" },
	water = { 7080, "Essence of Water" }, undeath = { 12808, "Essence of Undeath" }, life = { 12803, "Living Essence" } }
local function essenceTransmute(name, spellID, from, to, colorName)
	return { name = name, spellID = spellID, itemID = essences[to][1], colorName = colorName,
		reagents = { { itemID = essences[from][1], name = essences[from][2], count = 1 } } }
end
local essenceTransmutes = {
	essenceTransmute("Air to Fire", 17559, "air", "fire", "transmuteGray"),
	essenceTransmute("Fire to Earth", 17560, "fire", "earth", "transmuteLime"),
	essenceTransmute("Earth to Water", 17561, "earth", "water", "transmutePink"),
	essenceTransmute("Water to Air", 17562, "water", "air", "transmuteMint"),
	essenceTransmute("Undeath to Water", 17563, "undeath", "water", "transmuteSky"),
	essenceTransmute("Water to Undeath", 17564, "water", "undeath", "transmuteMagenta"),
	essenceTransmute("Life to Earth", 17565, "life", "earth", "transmuteYellow"),
	essenceTransmute("Earth to Life", 17566, "earth", "life", "transmuteRed"),
}

-- The essence's own entry, so its trend is the one the essence row already made.
local function essenceCraft(itemID)
	for _, craft in ipairs(Planner.trendCrafts) do
		if craft.itemID == itemID then return craft end
	end
end

local function cooldownOf(craft)
	if craft.isItem then return nil end
	for _, tracked in ipairs(Planner.trackedCooldowns) do
		if tracked.makes and tracked.makes.itemID == craft.itemID then return tracked, tracked.hours end
		for _, spellID in ipairs(tracked.spellIDs or {}) do
			if spellID == craft.spellID then return tracked, (tracked.hoursBySpellID or {})[spellID] or tracked.hours end
		end
	end
end

-- A craft's cooldown in hours, nil for an item.
function Planner.CraftCooldownHours(craft)
	return select(2, cooldownOf(craft))
end

-- days: as in PriceTrend. Returns { firstDay, today, dayZero, rows } with a row per cooldown, best first: { name, itemID
-- or spellID, colorName, hours, profit (one use after the AH cut, at the last prices), perDay, byDay = day -> per day,
-- and for a craft its trend, for Dedicated Study its essences = { { name, itemID, price } } and average count }.
-- Every transmute shares one cooldown, so they are one row: transmutes (all of them, best first), best (the first), and
-- byDay and bestByDay from the best transmute of each day. Its name, icon, hours and profit are the best one's.
function Planner.CooldownComparison(days)
	local cut = 1 - Planner.auctionCut
	local comparison = { rows = {}, dayZero = scanDayZero, today = dayOf(time()) }
	local firstDay = comparison.today
	local transmute = { name = "Transmute", transmutes = {}, byDay = {}, bestByDay = {} }
	local function craftRow(craft)
		local tracked, hours = cooldownOf(craft)
		local trend = Planner.PriceTrend(craft, days)
		local row = { craft = craft, name = craft.name, itemID = craft.itemID, spellID = craft.spellID, colorName = craft.colorName or compareColors[craft.itemID], hours = hours,
			cooldown = tracked, trend = trend, profit = trend.lastProfit, byDay = {} }
		for day = trend.firstDay, trend.today do
			if trend.sell[day] and trend.reagents[day] then row.byDay[day] = (trend.sell[day] * cut - trend.reagents[day]) / hours * 24 end
		end
		-- Today is the prices now, as in the table, not the day's lowest.
		if row.profit then row.byDay[trend.today] = row.profit / hours * 24 end
		firstDay = math.min(firstDay, trend.firstDay)
		local list = tracked.key == "transmute" and transmute.transmutes or comparison.rows
		list[#list + 1] = row
	end
	for _, craft in ipairs(Planner.trendCrafts) do
		if not craft.isItem then craftRow(craft) end
	end
	for _, craft in ipairs(essenceTransmutes) do craftRow(craft) end
	-- Dedicated Study: one of the essences, as many as the average count, at the average essence price that day. An
	-- essence without a price that day keeps its last one in the range.
	for _, tracked in ipairs(Planner.trackedCooldowns) do
		if tracked.yields then
			local count = (tracked.yields.min + tracked.yields.max) / 2
			local row = { name = tracked.name, spellID = tracked.spellIDs[1], colorName = compareColors.dedicatedStudy, hours = tracked.hours,
				cooldown = tracked, count = count, essences = {}, byDay = {} }
			local trends, studyFirstDay = {}, comparison.today
			for index, item in ipairs(tracked.yields.items) do
				trends[index] = Planner.PriceTrend(essenceCraft(item.itemID), days)
				row.essences[index] = { name = item.name, itemID = item.itemID, price = trends[index].lastSell }
				for day in pairs(trends[index].sell) do studyFirstDay = math.min(studyFirstDay, day) end
			end
			local lastPrices = {}
			for day = studyFirstDay, comparison.today do
				local sum, priced = 0, 0
				for index, trend in ipairs(trends) do
					lastPrices[index] = trend.sell[day] or lastPrices[index]
					if lastPrices[index] then sum, priced = sum + lastPrices[index], priced + 1 end
				end
				if priced > 0 then row.byDay[day] = sum / priced * count * cut / tracked.hours * 24 end
			end
			local sum, priced = 0, 0
			for _, essence in ipairs(row.essences) do
				if essence.price then sum, priced = sum + essence.price, priced + 1 end
			end
			row.profit = priced > 0 and sum / priced * count * cut or nil
			if row.profit then row.byDay[comparison.today] = row.profit / tracked.hours * 24 end
			firstDay = math.min(firstDay, studyFirstDay)
			comparison.rows[#comparison.rows + 1] = row
		end
	end
	-- Ties keep the listed order, so with no prices the Transmute row is Arcanite Bar.
	local function bestFirst(left, right)
		if (left.perDay or -math.huge) ~= (right.perDay or -math.huge) then return (left.perDay or -math.huge) > (right.perDay or -math.huge) end
		return left.order < right.order
	end
	for index, row in ipairs(transmute.transmutes) do row.order = index end
	for index, row in ipairs(comparison.rows) do row.order = index end
	transmute.order = #comparison.rows + 1
	for _, row in ipairs(transmute.transmutes) do row.perDay = row.profit and row.profit / row.hours * 24 end
	table.sort(transmute.transmutes, bestFirst)
	local best = transmute.transmutes[1]
	transmute.best, transmute.itemID, transmute.hours, transmute.profit = best, best.itemID, best.hours, best.profit
	transmute.colorName, transmute.cooldown, transmute.trend = best.colorName, best.cooldown, best.trend
	-- A transmute without prices that day keeps its last value, so a day with only cheap essences scanned does not drop.
	local lastValues = {}
	for day = firstDay, comparison.today do
		for index, row in ipairs(transmute.transmutes) do
			lastValues[index] = row.byDay[day] or lastValues[index]
			if lastValues[index] and (not transmute.byDay[day] or lastValues[index] > transmute.byDay[day]) then
				transmute.byDay[day], transmute.bestByDay[day] = lastValues[index], row
			end
		end
	end
	comparison.rows[#comparison.rows + 1] = transmute
	for _, row in ipairs(comparison.rows) do row.perDay = row.profit and row.profit / row.hours * 24 end
	table.sort(comparison.rows, bestFirst)
	comparison.firstDay = firstDay
	return comparison
end
