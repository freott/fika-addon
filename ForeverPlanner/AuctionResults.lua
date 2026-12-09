-- Auction results: how often an item sold at AH and how often it came back unsold (expired or cancelled), counted
-- per auction. Your own results of the last 60 days are shared with guild members and Battle.net friends who have
-- Fika Planner (through People.lua's messages); the Professions tab shows the sum. The Selling tab shows your own of all
-- time. Rules: spec/auction-results.md.
-- Saved in ForeverPlannerDB.auctionResults: account (a random id, so a friend's alts count once), days (itemID to day
-- to { sold, expired, cancelled, earned, deposits lost, items sold }, kept for good; day 0 holds what Selling counted
-- before days had gold), open (your auctions by auction id: itemID, end time, character), ended (auction ids already
-- counted) and peers (account id to { at, items = itemID to { sold, expired, cancelled } }).
local _, Planner = ...

local keepSeconds = 60 * 86400
-- At most this many items go out in one message: it stays under 64 pieces.
local maxSharedItems = 400
local kindIndex = { sold = 1, expired = 2 }

-- Goes up when a count changes; the Professions tab's cache reads it.
Planner.auctionResultsVersion = 0

local function store()
	local data = ForeverPlannerDB.auctionResults
	if not data then
		data = { account = string.format("%x%x", math.random(0, 0xffffff), time() % 0xffffff), days = {}, open = {}, ended = {}, peers = {} }
		ForeverPlannerDB.auctionResults = data
	end
	-- Once: Selling's totals from before days had gold go to day 0, so all-time earned and deposits stay right.
	if not data.hasEarned then
		data.hasEarned = true
		local ledger = ForeverPlannerDB.selling and ForeverPlannerDB.selling.ledger or {}
		for itemID, entry in pairs(ledger) do
			if entry.copper > 0 or entry.deposits > 0 then
				data.days[itemID] = data.days[itemID] or {}
				data.days[itemID][0] = { 0, 0, 0, entry.copper, entry.deposits, entry.count }
			end
		end
	end
	-- Once: sales counted from an auction gone from the list had no gold, and were mostly expired auctions. Only the
	-- sales with gold stay.
	if not data.hasMailSales then
		-- Mail sent before this was maybe counted already, from its notice.
		data.hasMailSales, data.mailCountedFrom = true, time()
		for _, byDay in pairs(data.days) do
			for day, counts in pairs(byDay) do
				if day ~= 0 then counts[1] = math.min(counts[1], (counts[4] or 0) > 0 and (counts[6] or 0) or 0) end
			end
		end
	end
	return data
end

local function today()
	return math.floor(time() / 86400)
end

local function changed()
	Planner.auctionResultsVersion = Planner.auctionResultsVersion + 1
	Planner.RequestRefresh("auctionResults")
end

local function todayCounts(itemID)
	local data = store()
	local byDay = data.days[itemID] or {}
	data.days[itemID] = byDay
	local counts = byDay[today()] or { 0, 0, 0, 0, 0, 0 }
	byDay[today()] = counts
	for index = #counts + 1, 6 do counts[index] = 0 end
	return counts
end

-- A cancel sent: each auction id counts once.
function Planner.NoteAuctionCancel(auctionID, itemID)
	local data = store()
	if not (auctionID and itemID) or data.ended[auctionID] then return end
	data.ended[auctionID], data.open[auctionID] = time(), nil
	local counts = todayCounts(itemID)
	counts[3] = counts[3] + 1
	changed()
end

-- AH mail taken (History.lua): a sale's invoice with its gold after the cut and its item count, or an expired auction
-- back. Each mail is one auction. sentAt: when the mail was sent.
function Planner.NoteAuctionMail(itemID, kind, sentAt, earned, itemCount)
	if not (itemID and (kind == "sold" or kind == "expired")) or sentAt < (store().mailCountedFrom or 0) then return end
	local counts = todayCounts(itemID)
	counts[kindIndex[kind]] = counts[kindIndex[kind]] + 1
	if kind == "sold" then counts[4], counts[6] = counts[4] + earned, counts[6] + (itemCount or 1) end
	changed()
end

-- The deposit of an expired or cancelled auction, lost when its mail is taken (History.lua).
function Planner.NoteAuctionDeposit(itemID, copper)
	if not itemID or copper <= 0 then return end
	local counts = todayCounts(itemID)
	counts[5] = counts[5] + copper
	changed()
end

-- The item of an auction we saw listed: for a cancel.
function Planner.OpenAuctionItem(auctionID)
	local auction = auctionID and store().open[auctionID]
	return auction and auction[1]
end

-- Your auctions as listed now (OwnedAuctionInfo tables, Sold ones left out): kept so a cancel knows its item.
function Planner.ReadOwnedAuctionResults(listed)
	local data, now = store(), time()
	for _, info in ipairs(listed) do
		if not data.open[info.auctionID] and not data.ended[info.auctionID] then
			data.open[info.auctionID] = { info.itemKey.itemID, now + (info.timeLeftSeconds or 0), UnitGUID("player") }
		end
	end
	for auctionID, auction in pairs(data.open) do
		if now - auction[2] > keepSeconds then data.open[auctionID] = nil end
	end
end

local function dropOld()
	local data, now = store(), time()
	for auctionID, at in pairs(data.ended) do
		if now - at > keepSeconds then data.ended[auctionID] = nil end
	end
	for account, peer in pairs(data.peers) do
		if now - peer.at > keepSeconds then data.peers[account] = nil end
	end
end

-- Your own counts of the last 60 days: itemID to { sold, expired, cancelled }.
local function ownTotals()
	local totals = {}
	local firstDay = today() - keepSeconds / 86400
	for itemID, byDay in pairs(store().days) do
		local sum = { 0, 0, 0 }
		for day, counts in pairs(byDay) do
			if day >= firstDay then
				for index = 1, 3 do sum[index] = sum[index] + counts[index] end
			end
		end
		-- Only results of the last 60 days: an item with older ones only is not yours in "you and 2 friends".
		if sum[1] + sum[2] + sum[3] > 0 then totals[itemID] = sum end
	end
	return totals
end

-- itemID to { sold, expired, cancelled, players, hasOwn }: you and every friend who shared, cached per version and day.
local totalsCache = {}
local function allTotals()
	if totalsCache.version == Planner.auctionResultsVersion and totalsCache.day == today() then return totalsCache.items end
	dropOld()
	local items = {}
	local function add(itemID, counts, isOwn)
		local sum = items[itemID] or { 0, 0, 0, 0, false }
		items[itemID] = sum
		for index = 1, 3 do sum[index] = sum[index] + counts[index] end
		sum[4], sum[5] = sum[4] + 1, sum[5] or isOwn
	end
	for itemID, counts in pairs(ownTotals()) do add(itemID, counts, true) end
	for _, peer in pairs(store().peers) do
		for itemID, counts in pairs(peer.items) do add(itemID, counts, false) end
	end
	totalsCache = { version = Planner.auctionResultsVersion, day = today(), items = items }
	return items
end

-- Your own results of an item, the last 60 days: { sold, expired, cancelled }, or nil without any. Cached per version.
local ownCache = {}
function Planner.OwnAuctionResults(itemID)
	if ownCache.version ~= Planner.auctionResultsVersion or ownCache.day ~= today() then
		dropOld()
		ownCache = { version = Planner.auctionResultsVersion, day = today(), totals = ownTotals() }
	end
	local counts = ownCache.totals[itemID]
	if not counts or counts[1] + counts[2] + counts[3] == 0 then return nil end
	return { sold = counts[1], expired = counts[2], cancelled = counts[3] }
end

-- An item's results: { sold, expired, cancelled, players, hasOwn }, or nil without any.
function Planner.AuctionResults(itemID)
	local counts = itemID and allTotals()[itemID]
	if not counts or counts[1] + counts[2] + counts[3] == 0 then return nil end
	return { sold = counts[1], expired = counts[2], cancelled = counts[3], players = counts[4], hasOwn = counts[5] }
end

----------------------------------------------------------------------------------------------------
-- Your own results of all time, for the Selling tab
----------------------------------------------------------------------------------------------------
-- itemID to { itemID, sold, expired, cancelled, earned, deposits, items, days }: days newest first, each { day (0 for
-- before days had gold, else a day's time is day * 86400), sold, expired, cancelled, earned, deposits, items }.
local statsCache = {}
local function allStats()
	if statsCache.version == Planner.auctionResultsVersion then return statsCache.items end
	local items = {}
	for itemID, byDay in pairs(store().days) do
		local stats = { itemID = itemID, sold = 0, expired = 0, cancelled = 0, earned = 0, deposits = 0, items = 0, days = {} }
		for day, counts in pairs(byDay) do
			-- A day the one-time drop left empty shows no line.
			local isEmpty = counts[1] + counts[2] + counts[3] == 0 and (counts[4] or 0) == 0 and (counts[5] or 0) == 0
			local entry = not isEmpty and { day = day, sold = counts[1], expired = counts[2], cancelled = counts[3], earned = counts[4] or 0, deposits = counts[5] or 0,
				items = counts[6] or 0 }
			if entry then
				stats.days[#stats.days + 1] = entry
				for _, key in ipairs({ "sold", "expired", "cancelled", "earned", "deposits", "items" }) do stats[key] = stats[key] + entry[key] end
			end
		end
		table.sort(stats.days, function(first, second) return first.day > second.day end)
		if stats.sold + stats.expired + stats.cancelled > 0 or stats.earned > 0 or stats.deposits > 0 then items[itemID] = stats end
	end
	statsCache = { version = Planner.auctionResultsVersion, items = items }
	return items
end

-- One item's own results of all time (see allStats), or nil without any.
function Planner.AuctionStats(itemID)
	return allStats()[itemID]
end

-- Every item with own results: itemID to its stats.
function Planner.AllAuctionStats()
	return allStats()
end

----------------------------------------------------------------------------------------------------
-- Sharing: one row per account with its own totals; the newest row of an account replaces the old one
----------------------------------------------------------------------------------------------------
-- Only results from the same AH count: the same realm and faction. Shared prices (Trends.lua) use it too.
local function marketKey()
	return (GetRealmName() or "") .. "-" .. (UnitFactionGroup("player") or "")
end
Planner.MarketKey = marketKey

-- The random id of this account: a friend's alts share it. Shared prices use it too.
function Planner.SharingAccount()
	return store().account
end

-- "R^1^account^market^item:sold:expired:cancelled,...": nil without results. People.lua encodes the market.
function Planner.AuctionResultsMessage(encode)
	local parts = {}
	for itemID, counts in pairs(ownTotals()) do
		if counts[1] + counts[2] + counts[3] > 0 then parts[#parts + 1] = itemID .. ":" .. counts[1] .. ":" .. counts[2] .. ":" .. counts[3] end
	end
	if #parts == 0 then return nil end
	table.sort(parts)
	while #parts > maxSharedItems do table.remove(parts) end
	return table.concat({ "R", "1", store().account, encode(marketKey()), table.concat(parts, ",") }, "^")
end

-- A friend's row (fields split on "^", the market already decoded). Our own coming back, another AH or an older
-- protocol change nothing.
function Planner.MergeAuctionResults(list, market)
	local data = store()
	local account = list[3]
	if list[2] ~= "1" or not account or account == "" or #account > 20 or account == data.account or market ~= marketKey() then return end
	local items, count = {}, 0
	for itemID, sold, expired, cancelled in (list[5] or ""):gmatch("(%d+):(%d+):(%d+):(%d+)") do
		count = count + 1
		if count > maxSharedItems then break end
		items[tonumber(itemID)] = { tonumber(sold), tonumber(expired), tonumber(cancelled) }
	end
	data.peers[account] = { at = time(), items = items }
	changed()
end

-- What we last sent to everyone: the AH closing sends again only when it changed.
local lastSent
function Planner.AuctionResultsChanged(message)
	if message == lastSent then return false end
	lastSent = message
	return true
end
