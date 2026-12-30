-- Selling: every bag item with an AH, AH? or DE tag (SellMarks.lua), every craft and catch of your characters, the
-- consumables your plan does not keep, and what you have at AH. Each item sells at AH, at a vendor, is disenchanted or is kept; at AH every copy you can post is To post, a
-- soulbound one goes the rest way: to a vendor, or disenchanted when that pays more. While the AH is open it
-- reads your auctions and searches the items in your bags or at AH about every 10 s; one button (and its key) posts or
-- cancels for the picked row, and on a character with Disenchant casts it on the next item to disenchant. At a vendor
-- one button sells the vendor counts. Rules: spec/selling.md.
-- Saved in FikaPlannerDB.selling: auctions (your active ones by auction id: item, price, count, end time, character GUID, so a sold
-- notice knows its item and price after a reload), sold (sales whose gold is still in the mail), noted (auction ids
-- already noted as sold), stocks (no longer read: an old save without it resets its ways
-- once), ways (AH, vendor or disenchant you set), perPost (how many one post takes, -1 for all, 0 for none;
-- none saved: 1 for an item that does not stack, else all),
-- and firstValues (each item's first AH price: the estimate at its first craft or catch, else its first post). Sold,
-- unsold, gold and deposits per item are in AuctionResults.lua.

local _, Planner = ...
local Style = Planner.Style

-- One search per item about every 10 s, at most 60 a minute (Planner.HasQuietSearchRoom).
local checkSeconds, minGapSeconds, pausedSeconds = 10, 0.6, 2
-- Listings read per answer: enough to find yours behind the cheapest ones.
local maxListings = 20
-- AH mail is kept 30 days.
local mailSeconds = 30 * 86400
-- A sale's gold comes by mail 60 min after the sale (basics/hotfixes.md); until then the inbox has no
-- invoice for it.
local mailDelaySeconds = 65 * 60
local soldStatus, soldNotice, expiredNotice = 1, 4, 5
-- The Disenchant spell: only a character that knows it gets the Disenchant button.
local disenchantSpellID = 13262

-- itemID to { listings = { { price, count, isOwn } } in the AH's order, at = time(), isCommodity }.
local checks = {}
-- Your active auctions from this visit's QueryOwnedAuctions: itemID to { { auctionID, price, count } }; nil until read.
local ownedByItem
-- Auction ids AH cancelled this visit: a list read right after the cancel can still hold one, and its row then kept
-- "Cancel 1" for good (the click found nothing to cancel).
local cancelledIDs = {}
-- itemID to { at = GetTime(), kind = "post" or "cancel", count, auctions (a post: how many auctions it makes), created
-- (how many AH made so far) } of a post or cancel sent: the row waits for the answer and the next check.
local pendingByItem = {}
-- itemID to the GetTime() of a post the AH turned down: the row says so for a while.
local failedByItem = {}
-- itemID to { at = GetTime(), count } of this visit's last post the AH took: its button says "Posted 8".
local postedByItem = {}
-- This AH visit's own picks, gone once posted: itemID to { price, copyName } you typed, and itemID to a count above the
-- free copies (it takes copies your plans keep).
local ownPrices, ownCounts = {}, {}
-- itemID to the GetTime() of the search your click asked for, until its answer.
local checkingAt = {}
-- How long "Posted 8" shows on a row that has more to post.
local postedSeconds = 3
-- The rows keep the order of the first view at AH until it closes, so nothing moves under the mouse: itemID to its
-- place, nil before.
local frozenOrder, frozenCount = nil, 0
-- At AH the group each row was last given: it holds until its answers are in and the mouse is off the table.
local frozenGroup = {}
local lastNeedsVersion
-- While the mouse is over the table no row moves (Planner.SetSellingListHeld): shownPlaces is the last view's itemID
-- to { index, group }; isHeldBehind is true when a held view kept rows from their new place or kept new rows back.
local isListHeld, isHeldBehind, shownPlaces = false, false, {}
-- The row's random-suffix copy (defined with the row state, read by the checks too).
local suffixCopy
-- Each item's state at its last check, for the notice while you craft.
local lastKinds = {}
local tracked = {}
local isLoopRunning = false
-- Goes up when the AH closes: a tick of the last visit's loop then does nothing, and the next visit starts its own.
local loopGeneration = 0
-- Goes up at each AH visit: an item not listed and not next to post is checked once a visit.
local visit = 0
-- postedVersion: the consumables you posted changed.
local version, postedVersion = 0, 0
-- Override post count (spec/selling.md): true while on, for this AH visit only. Its counts are in the settings.
local isPostOverride = false
-- This vendor visit's clicks: item ids turned from their default (skipped, or gear picked). Cleared at each vendor.
local vendorPicks, vendorPicksVersion = {}, 0
local viewCache = {}
-- "live" while the checks run, "paused" while you browse listings or fight, "off" when you turned them off; nil away
-- from AH.
Planner.sellingStatus = nil
-- The AH watch (spec/selling.md): the pass that runs { items (itemID to true), order (the items in search order),
-- sentAt (itemID to the GetTime() of its search), answered (itemID to true), total, done, startedAt }, and when the
-- next pass may start. answers counts every answer of a check, for the dot's pulse.
local pass, nextPassAt = nil, 0
Planner.sellingAnswers = 0
-- itemID to GetTime() of the last answer that changed its lowest price or your place: the row glows once for it.
Planner.sellingChangedAt = {}
-- A search with no answer counts as done after answerLimitSeconds, like Auction.lua's own.
local answerLimitSeconds = 10

-- An item's name and quality, kept for the session: an Auctionator full scan loads thousands of items and the game
-- drops older ones from its cache, so a row would lose its name. A name not loaded yet is asked for.
local knownNames = {}
local function nameAndQuality(itemID)
	local name, _, quality = C_Item.GetItemInfo(itemID)
	if name then
		knownNames[itemID] = { name, quality }
		return name, quality
	end
	Planner.RequestItemData(itemID)
	local known = knownNames[itemID]
	if known then return known[1], known[2] end
	return "", nil
end

local function saved()
	local data = FikaPlannerDB.selling
	if not data then
		-- The Unsold view's data: its open sales are settled at the next mailbox visit.
		data = FikaPlannerDB.unsold or { auctions = {}, sold = {} }
		FikaPlannerDB.unsold, data.settledAt = nil, nil
		data.noted = data.noted or {}
		FikaPlannerDB.selling = data
	end
	if not data.stocks then
		-- The old ways (AH, Split, Vendor) do not map to a stock: every item starts again at its default.
		data.stocks, data.ways = {}, nil
	end
	data.ways, data.perPost, data.firstValues = data.ways or {}, data.perPost or {}, data.firstValues or {}
	data.postedConsumables = data.postedConsumables or {}
	return data
end

-- The notice, open or small, follows the rows.
local refreshNotice
local function changed()
	version = version + 1
	Planner.RequestRefresh("selling")
	refreshNotice()
end

-- Your auctions changed: the bags' tags weigh them too (Planner.SellingListedCount).
Planner.sellingListedVersion = 0
local function listedChanged()
	Planner.sellingListedVersion = Planner.sellingListedVersion + 1
	changed()
	Planner.RequestRefresh("marks")
end

-- One item's row changed (a check answer, a post's wait ended): the next view builds only its row again.
local dirtyItems = {}
local function changedItem(itemID)
	dirtyItems[itemID] = true
	Planner.RequestRefresh("selling")
end

-- A click: the window draws it now, not after the 2 s the AH answers wait (spec/selling.md).
local function changedNow()
	version = version + 1
	Planner.RefreshWindow()
	refreshNotice()
	-- The cooldown pop-up posts by the same rows.
	if Planner.IsReadyToastFollowed() then Planner.RequestRefresh("readyPlace") end
end

-- An answer to your own post or cancel: drawn after the 0.2 s burst timer, without the 2 s price wait.
local function changedAction(itemID)
	dirtyItems[itemID] = true
	Planner.RequestRefresh("sellingAction")
end

-- AH takes a post only when its message system is ready (Blizzard_AuctionHouseSellFrame.lua CanPostItem).
local function isAuctionReady()
	local isReady = C_AuctionHouse.IsThrottledMessageSystemReady
	return isReady == nil or isReady()
end

-- Not GetItemKeyInfo: for an item not loaded it asks the AH, and one ask per row filled the AH on its first visit.
local function isCommodityItem(itemID)
	local check = checks[itemID]
	if check then return check.isCommodity end
	return (select(8, C_Item.GetItemInfo(itemID)) or 1) > 1
end

local function vendorSellPrice(itemID)
	local price = select(11, C_Item.GetItemInfo(itemID))
	return price and price > 0 and price or nil
end

-- Every item any own character crafted or caught (History.lua), and the consumables you posted: itemID to "craft",
-- "catch" or "consumable". costs: a craft's average cost each, for the never-listed guess.
local function trackedItems()
	local history = FikaPlannerDB.craftHistory
	if tracked.version == history.version and tracked.postedVersion == postedVersion then return tracked.items, tracked.costs end
	local items, costSums = {}, {}
	-- Consumables your plan did not keep that you posted: they stay until sold, also when none are left in the bags.
	for itemID in pairs(saved().postedConsumables) do items[itemID] = "consumable" end
	for _, text in ipairs(history.catches or {}) do
		-- A coin catch ("...:m<id>") holds copper where the item is.
		local itemID, tail = text:match("^%d+:%d+:(%d+):[^:]*:[^:]*(.*)$")
		if itemID and not tail:find("^:m") then items[tonumber(itemID)] = "catch" end
	end
	for _, text in ipairs(history.crafts) do
		local itemID, cost = text:match("^%d+:%d+:%d+:(%d+):%d+:%d+:(%d+)")
		itemID = tonumber(itemID)
		items[itemID] = "craft"
		local sum = costSums[itemID] or { 0, 0 }
		sum[1], sum[2] = sum[1] + tonumber(cost), sum[2] + 1
		costSums[itemID] = sum
	end
	local costs = {}
	for itemID, sum in pairs(costSums) do costs[itemID] = sum[1] / sum[2] end
	tracked = { version = history.version, postedVersion = postedVersion, items = items, costs = costs }
	return items, costs
end

-- The logged-in character's consumables: what its plan does not keep (Consumables.lua SellRows: itemID to its row) and
-- what it keeps, every copy (Planner.KeptConsumableIDs).
local consumableCache = {}
local function consumableState()
	-- keepVersion: an unlocked never-sold item or class reagent is for sale.
	local key = Planner.planVersion .. ":" .. Planner.bagsVersion .. ":" .. Planner.keepVersion
	if consumableCache.key == key then return consumableCache.sells, consumableCache.planned end
	local sells, planned = {}, {}
	local plan = Planner.ResolvePlan(true)
	local consumablePlan = Planner.ConsumablePlan(plan.classFile, plan.specName)
	if consumablePlan then
		local weaponKind, carryChanges, professions = Planner.MainHandWeaponKind(plan), Planner.CarryChanges(plan.classFile), Planner.ReadProfessions()
		planned = Planner.KeptConsumableIDs(consumablePlan, plan.level, weaponKind, carryChanges, professions)
		for _, row in ipairs(Planner.SellRows(consumablePlan, plan.level, Planner.CollectOwnership(plan), Planner.AuctionPrice, vendorSellPrice, weaponKind, carryChanges, professions)) do
			sells[row.itemID] = row
		end
	end
	consumableCache = { key = key, sells = sells, planned = planned }
	return sells, planned
end

-- Whether the item is followed when you hold it: a craft, a catch or a consumable your plan does not keep.
local function isSellingItem(itemID)
	return trackedItems()[itemID] ~= nil or consumableState()[itemID] ~= nil
end

-- An item a vendor sells: worth no more than the vendor's copper without an AH price.
function Planner.IsVendorSold(itemID)
	local row = consumableState()[itemID]
	return (Planner.VendorPrice(itemID) or 0) > 0 or row ~= nil and row.pick.source == "vendor"
end

-- A craft's average reagent cost, nil for anything else.
function Planner.SellingCraftCost(itemID)
	return (select(2, trackedItems()))[itemID]
end

-- The way you picked for an item in Selling: "ah", "vendor" or "de" (only while it can be disenchanted), or nil.
function Planner.SellingOwnWay(itemID)
	local way = saved().ways[itemID]
	if way == "de" and not Planner.CanDisenchant(itemID, false) then return nil end
	return way
end

-- An item that does not stack (gear, bags). Before its info loads, weapons, armor, bags and quivers count as not
-- stacking.
local function isSingleItem(itemID)
	local maxStack = select(8, C_Item.GetItemInfo(itemID))
	if maxStack then return maxStack <= 1 end
	local classID = select(6, C_Item.GetItemInfoInstant(itemID))
	return classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor or classID == Enum.ItemClass.Container
		or classID == Enum.ItemClass.Quiver
end

-- Override post count's count for an item: one that does not stack takes "each item", the rest "each stackable item".
local function overridePostOf(itemID)
	local settings = FikaPlannerDB.settings
	return isSingleItem(itemID) and settings.sellingOverrideEach or settings.sellingOverrideStackable
end

-- How many one post takes: nil for all of To post, 0 for none. Without your own count an item that does not stack
-- posts 1, a stackable one all.
local function perPostOf(itemID)
	local own = saved().perPost[itemID]
	if own == nil then return isSingleItem(itemID) and 1 or nil end
	return own >= 0 and own or nil
end

-- Soulbound items never sell at AH: binds on pickup, quest items, or every copy in the bags bound.
function Planner.SellingIsBound(itemID)
	local bindType = select(14, C_Item.GetItemInfo(itemID))
	if bindType == 1 or bindType == 4 then return true end
	local count = Planner.CountBagItems()[itemID] or 0
	return count > 0 and (Planner.CountBoundBagItems()[itemID] or 0) >= count
end

----------------------------------------------------------------------------------------------------
-- Sales: a sold notice or a sold auction adds one; the mailbox settles them.
----------------------------------------------------------------------------------------------------
-- A sale returns its deposit: only the AH cut is lost. A sold auction stays in your list for a while: noted keeps it
-- from being added again after its gold was taken.
-- name: the sold copy's own ("Merciless Greaves of the Bandit"), as the mail invoice names it.
local function noteSold(auctionID, itemID, gross, count, name)
	local data = saved()
	if data.noted[auctionID] then return end
	data.noted[auctionID] = time()
	local copper = math.floor(gross * (1 - Planner.auctionCut))
	data.sold[#data.sold + 1] = { at = time(), itemID = itemID, copper = copper, auctionID = auctionID, name = name }
	changed()
end

-- History.lua: an expired or cancelled auction taken from the mailbox; its deposit is lost.
function Planner.SellingNoteDeposit(itemID, copper)
	Planner.NoteAuctionDeposit(itemID, copper)
end

-- An item's first AH price, kept for good: what the Professions tab expects it to sell for at its first craft or catch
-- (History.lua), else the price of its first post.
local function noteFirstValue(itemID, copper, source)
	local values = saved().firstValues
	if values[itemID] or not copper or copper <= 0 then return end
	values[itemID] = { copper = math.floor(copper + 0.5), at = time(), source = source }
	changed()
end

-- costEach: the craft's reagents (nil for a catch), for the never-listed guess.
function Planner.SellingNoteMade(itemID, costEach)
	if saved().firstValues[itemID] then return end
	local _, _, auctionNet = Planner.SaleValue(itemID, costEach)
	if auctionNet then noteFirstValue(itemID, auctionNet / (1 - Planner.auctionCut), costEach and "craft" or "catch") end
end

-- History.lua: every post of a Selling item, by any addon. unitPrice: one item's buyout.
function Planner.SellingNotePost(itemID, unitPrice)
	if not Planner.SellingIsTracked(itemID) then return end
	local data = saved()
	if consumableState()[itemID] and not trackedItems()[itemID] then
		data.postedConsumables[itemID] = true
		postedVersion = postedVersion + 1
	end
	noteFirstValue(itemID, unitPrice, "post")
end

local function dropOld()
	local data, now = saved(), time()
	local kept = {}
	for _, sale in ipairs(data.sold) do
		if now - sale.at < mailSeconds then kept[#kept + 1] = sale end
	end
	data.sold = kept
	for auctionID, at in pairs(data.noted) do
		if now - at >= mailSeconds then data.noted[auctionID] = nil end
	end
end

-- With the mailbox open: a sale old enough to have its mail, with no invoice of its item left in the inbox, was
-- taken (by any addon or by hand). Each invoice keeps one sale, the newest first.
local isInboxReadPending = false
local function settleFromInbox()
	isInboxReadPending = false
	local data = saved()
	if #data.sold == 0 or not Planner.isMailboxOpen then return end
	local shown, total = GetInboxNumItems()
	-- Mail past the first 50 is not readable until the inbox shows it.
	if total and total > shown then return end
	local invoices = {}
	for index = 1, shown do
		local invoiceType, itemName = GetInboxInvoiceInfo(index)
		if invoiceType == "seller" and itemName then invoices[itemName] = (invoices[itemName] or 0) + 1 end
	end
	local kept, now, isChanged = {}, time(), false
	for index = #data.sold, 1, -1 do
		local sale = data.sold[index]
		local name = sale.name or C_Item.GetItemInfo(sale.itemID)
		if not name or now - sale.at < mailDelaySeconds then
			table.insert(kept, 1, sale)
		elseif (invoices[name] or 0) > 0 then
			invoices[name] = invoices[name] - 1
			table.insert(kept, 1, sale)
		else
			isChanged = true
		end
	end
	data.sold = kept
	if isChanged then changed() end
end

----------------------------------------------------------------------------------------------------
-- The checks while the AH is open
----------------------------------------------------------------------------------------------------
-- AH takes one message at a time, and a gear post of 5 is five of them: another post or a search in between stopped or
-- dropped posts. So while a post or cancel goes out, also from the Professions tab's dialog, nothing else does.
local function isSellSending()
	for _, pending in pairs(pendingByItem) do
		if not pending.isDone then return true end
	end
	return false
end
function Planner.IsSellSending()
	return isSellSending() or Planner.IsDialogPosting()
end

-- Sent when the AH takes a message and no search of its own frame waits (Auction.lua), else at the next ready. While a
-- buy or sell view shows only for the planner's own post or cancel: AH busy turns Create Auction off.
local isOwnedQueryDue = false
local function queryOwned()
	if not (Planner.isAuctionHouseOpen and C_AuctionHouse.QueryOwnedAuctions) then return end
	isOwnedQueryDue = Planner.IsBlizzardSearchPending() or Planner.IsSellSending() or not isAuctionReady() or Planner.IsAuctionBrowsing() and next(pendingByItem) == nil
	if not isOwnedQueryDue then pcall(C_AuctionHouse.QueryOwnedAuctions, {}) end
end

-- AH cancelled it, or says it cannot: the auction leaves your list now, not at the next list read.
local function dropCancelled(auctionID)
	cancelledIDs[auctionID] = true
	saved().auctions[auctionID] = nil
	for _, list in pairs(ownedByItem or {}) do
		for index = #list, 1, -1 do
			if list[index].auctionID == auctionID then table.remove(list, index) end
		end
	end
	listedChanged()
end

-- A search answer replaces the list Blizzard's buy and sell views show, so the checks wait while one shows.
local listingFrameNames = { "CommoditiesBuyFrame", "ItemBuyFrame", "CommoditiesSellList", "ItemSellList" }
local function isShownFrame(frame)
	return type(frame) == "table" and frame.IsVisible ~= nil and frame:IsVisible()
end
function Planner.IsAuctionBrowsing()
	local auctionFrame = AuctionHouseFrame
	for _, name in ipairs(listingFrameNames) do
		if auctionFrame and isShownFrame(auctionFrame[name]) then return true end
	end
	return isShownFrame(AuctionatorSellingFrame)
end

-- What waited for a buy or sell view goes when it hides: no AH event says so. One frame later, as the next view may show.
local resumeAfterBrowsing = Planner.Measured("timer:AH view hidden", function()
	Planner.isBrowsingEndHeld = Planner.isAuctionHouseOpen and InCombatLockdown() or nil
	if InCombatLockdown() or not Planner.isAuctionHouseOpen or Planner.IsAuctionBrowsing() then return end
	Planner.SellingAuctionReady()
	Planner.SendQueuedSearches()
	-- The read of the cooldown prices starts with a redraw.
	Planner.RequestRefresh("cooldownScan")
end)
Planner.ResumeAfterBrowsing = resumeAfterBrowsing
local isHideHooked = {}
function Planner.WatchAuctionViews()
	local views = { AuctionatorSellingFrame }
	for _, name in ipairs(listingFrameNames) do views[#views + 1] = AuctionHouseFrame and AuctionHouseFrame[name] end
	for _, view in pairs(views) do
		if type(view) == "table" and view.HookScript and not isHideHooked[view] then
			isHideHooked[view] = true
			view:HookScript("OnHide", function() C_Timer.After(0, resumeAfterBrowsing) end)
		end
	end
end

-- The AH watch control redraws on its own, at most once per burst of answers; the table waits for its own redraw.
local isWatchRedrawDue = false
local function watchChanged()
	-- Nothing for a hidden window or in combat: the next answer or status change after it redraws.
	if isWatchRedrawDue or InCombatLockdown() or not (Planner.IsWindowShown() or Planner.IsMiniShown()) then return end
	isWatchRedrawDue = true
	C_Timer.After(0.2, function()
		isWatchRedrawDue = false
		Planner.RefreshAuctionWatch()
	end)
end

local function setStatus(status)
	if Planner.sellingStatus == status then return end
	Planner.sellingStatus = status
	watchChanged()
	changed()
end

-- The watch's state for its control: status ("live", "paused", "off", nil away from AH), the running pass (done,
-- total; total 0 between passes), the seconds to the next pass, and the answers so far.
function Planner.AuctionWatchState()
	return { status = Planner.sellingStatus, done = pass and pass.done or 0, total = pass and pass.total or 0,
		nextIn = math.max(0, math.ceil(nextPassAt - GetTime())), answers = Planner.sellingAnswers }
end

-- A pass: every item due when it starts, searched one after another, each answered once. An item no longer due counts
-- as done, and so does a search with no answer after answerLimitSeconds.
local function startPass(due)
	pass = { items = {}, order = due, sentAt = {}, answered = {}, total = #due, done = 0, startedAt = GetTime() }
	for _, itemID in ipairs(due) do pass.items[itemID] = true end
	nextPassAt = GetTime() + checkSeconds
end

local function markAnswered(itemID)
	pass.answered[itemID], pass.done = true, pass.done + 1
end

-- due: the items due now; nil when only an answer came.
local function endPassWhenDone(due)
	if not pass then return end
	if due then
		local isDue, now = {}, GetTime()
		for _, itemID in ipairs(due) do isDue[itemID] = true end
		for _, itemID in ipairs(pass.order) do
			local sentAt = pass.sentAt[itemID]
			if not pass.answered[itemID] and (not isDue[itemID] or sentAt and now - sentAt > answerLimitSeconds) then markAnswered(itemID) end
		end
	end
	if pass.done < pass.total then return end
	pass = nil
	watchChanged()
end

-- An answer of the checks for an item: the dot pulses, the pass counts it, and a changed line makes its row glow.
-- isOwnKey: the answer is for the key the checks search (item level 0), so it counts for the pass.
local function noteAnswer(itemID, isChanged, isOwnKey)
	Planner.sellingAnswers = Planner.sellingAnswers + 1
	if isChanged then Planner.sellingChangedAt[itemID] = GetTime() end
	if pass and isOwnKey and pass.items[itemID] and not pass.answered[itemID] then
		markAnswered(itemID)
		endPassWhenDone(nil)
	end
	watchChanged()
end

-- Auction.lua, for each item its bulk search answered: it counts for the pass.
function Planner.NoteLowestPriceAnswer(itemID)
	noteAnswer(itemID, false, true)
end

-- Auction.lua: the bulk search got no answer, so the pass searches its items one by one.
function Planner.NoteLowestPricesUnanswered(itemIDs)
	if not pass then return end
	for _, itemID in ipairs(itemIDs) do
		if not pass.answered[itemID] then pass.sentAt[itemID] = nil end
	end
end

local tick
local function scheduleTick(seconds)
	local generation = loopGeneration
	C_Timer.After(seconds, function()
		if generation == loopGeneration then tick() end
	end)
end
-- A test stub runs a timer at once, inside the tick that starts it: that call returns.
local isTicking = false
-- The items due a check: the ones listed and the main button's next post every pass, the rest of Selling once a
-- visit, and the AH items of the shown shopping lists every pass.
-- Not checked yet first (no post before its price), then the ones with copies in the bags to post, then the rest.
local function dueItemIDs(view)
	local due, isDue, target = {}, {}, view.target and view.target.itemID
	local unchecked, toPost, others = {}, {}, {}
	for _, itemID in ipairs(view.searchedItemIDs) do
		local check = checks[itemID]
		-- A random-suffix row whose copy changed (one posted, the next suffix up) needs the line of its new copy.
		if not check or check.visit ~= visit or check.copyName ~= suffixCopy(itemID) then
			unchecked[#unchecked + 1] = itemID
		elseif itemID == target or view.isListed[itemID] then
			local group = view.hasCopiesToPost[itemID] and toPost or others
			group[#group + 1] = itemID
		end
	end
	for _, group in ipairs({ unchecked, toPost, others }) do
		for _, itemID in ipairs(group) do due[#due + 1], isDue[itemID] = itemID, true end
	end
	for _, itemID in ipairs(Planner.WatchedShoppingItemIDs()) do
		if not isDue[itemID] then due[#due + 1], isDue[itemID] = itemID, true end
	end
	return due
end

-- AH busy: Blizzard's buy or sell listings, Auctionator's Selling tab or its Shopping search, a scan, a purchase or Quick Buy.
local function isAuctionBusy()
	return Planner.IsAuctionBrowsing() or Planner.isAuctionatorSearching or Planner.IsAuctionatorScanning() or Planner.BuyBlocker() ~= nil
		or Planner.IsQuickBuyActive()
end

-- A search would take the message system a post needs.
local function isPostWaiting()
	for _, pending in pairs(pendingByItem) do
		if pending.kind == "post" then return true end
	end
	return false
end

-- An item tooltip's Shift refetch (Auction.lua) asks nothing then, like the checks.
function Planner.IsAuctionBusy()
	return isAuctionBusy() or isPostWaiting() or Planner.IsSellSending()
end

local function checkNext()
	-- The last view the window or the badge built: a new price does not change which items are checked.
	local view = viewCache.view or Planner.SellingRows()
	local isOff = FikaPlannerDB.settings.isAuctionChecksOff
	local isShownAtAuction = Planner.isAuctionHouseOpen and (Planner.IsWindowShown() or Planner.IsMiniShown())
	-- Off, or no window to show it: the loop ends, and the view's next draw starts it again.
	if isOff or not isShownAtAuction then
		isLoopRunning, pass = false, nil
		setStatus(Planner.isAuctionHouseOpen and isOff and "off" or nil)
		return
	end
	if InCombatLockdown() or isAuctionBusy() then
		setStatus("paused")
		scheduleTick(pausedSeconds)
		return
	end
	setStatus("live")
	-- The checks wait while a post waits for its answer, or a check you clicked: AH answers that one first.
	if next(checkingAt) or isPostWaiting() or Planner.IsSellSending() or not isAuctionReady() or Planner.IsBlizzardSearchPending() then
		scheduleTick(minGapSeconds)
		return
	end
	local due = dueItemIDs(view)
	endPassWhenDone(due)
	if not pass then
		local waitSeconds = nextPassAt - GetTime()
		if #due == 0 then
			-- Nothing to check: the loop ends; the next view or shopping list with items starts it again.
			isLoopRunning = false
			watchChanged()
			return
		end
		if waitSeconds > 0 then
			scheduleTick(waitSeconds)
			return
		end
		startPass(due)
		watchChanged()
	end
	if not Planner.HasQuietSearchRoom() then
		scheduleTick(1)
		return
	end
	-- The shopping items need only their lowest price: one bulk search asks for all of them (Auction.lua). The Selling
	-- items, the open Buy's item (its listings), gear (its item level) and an item whose listings were not read this visit
	-- (what a buyer pays) get their own search.
	-- Picked once a pass, when AH takes it; an item whose key info is not loaded waits for it in its own search.
	if not pass.isBulkPicked and Planner.CanSearchLowestPrices() then
		pass.isBulkPicked = true
		local isSellingItem, openItemID, bulkItemIDs = {}, Planner.OpenBuyItemID(), {}
		for _, itemID in ipairs(view.searchedItemIDs) do isSellingItem[itemID] = true end
		for _, itemID in ipairs(pass.order) do
			local classID = select(6, C_Item.GetItemInfoInstant(itemID))
			local isOwnSearch = isSellingItem[itemID] or itemID == openItemID or classID == 2 or classID == 4 or not Planner.HasListingsThisVisit(itemID)
			if not (pass.sentAt[itemID] or pass.answered[itemID] or isOwnSearch) and Planner.IsItemKeyLoaded(itemID) then
				bulkItemIDs[#bulkItemIDs + 1] = itemID
			end
		end
		if bulkItemIDs[1] then
			for _, itemID in ipairs(bulkItemIDs) do pass.sentAt[itemID] = GetTime() end
			Planner.SearchLowestPrices(bulkItemIDs)
			scheduleTick(minGapSeconds)
			return
		end
	end
	-- The next item of the pass not searched yet; all sent: wait for their answers.
	for _, itemID in ipairs(pass.order) do
		if not pass.sentAt[itemID] and not pass.answered[itemID] then
			pass.sentAt[itemID] = GetTime()
			Planner.SearchLowestListings({ itemID }, true, true)
			scheduleTick(minGapSeconds)
			return
		end
	end
	scheduleTick(1)
end
tick = Planner.Measured("timer:selling check", function()
	if isTicking then return end
	isTicking = true
	checkNext()
	isTicking = false
end)

local function startLoop()
	if isLoopRunning or not Planner.isAuctionHouseOpen or Planner.IsBlizzardSearchPending() then return end
	isLoopRunning = true
	scheduleTick(0)
end
-- A shopping list with new AH items (AuctionWatch.lua) starts the loop when it had ended.
Planner.StartAuctionWatchLoop = startLoop

-- Auction.lua starts them once the AH's own opening search answered.
function Planner.StartSellingChecks()
	queryOwned()
	startLoop()
end

-- The AH watch switch: turns the checks off, another click on.
function Planner.ToggleAuctionChecks()
	local settings = FikaPlannerDB.settings
	settings.isAuctionChecksOff = not settings.isAuctionChecksOff
	pass, nextPassAt = nil, 0
	Planner.ResetAuctionWatch()
	if settings.isAuctionChecksOff then
		-- Its waiting tick does nothing; turned on again, a new loop starts at once.
		isLoopRunning, loopGeneration = false, loopGeneration + 1
		setStatus(Planner.isAuctionHouseOpen and "off" or nil)
	else
		if Planner.isAuctionHouseOpen then setStatus("live") end
		startLoop()
	end
	-- A click: the controls and the shopping lists show it now.
	Planner.RefreshAuctionWatch()
	Planner.RefreshWindow()
	Planner.RefreshMini()
end

----------------------------------------------------------------------------------------------------
-- The state of each row
----------------------------------------------------------------------------------------------------
-- Your auctions of the item: this visit's list, else the saved one of the logged-in character, read once per change.
local savedByItem = {}
local function ownAuctions(itemID)
	if ownedByItem then return ownedByItem[itemID] end
	local guid = UnitGUID("player")
	if savedByItem.version ~= Planner.sellingListedVersion or savedByItem.guid ~= guid or savedByItem.source ~= saved().auctions then
		local byItem = {}
		for auctionID, auction in pairs(saved().auctions) do
			if auction[5] == guid then
				byItem[auction[1]] = byItem[auction[1]] or {}
				table.insert(byItem[auction[1]], { auctionID = auctionID, price = auction[2], count = auction[3], endsAt = auction[4], name = auction[6], link = auction[7] })
			end
		end
		for _, auctions in pairs(byItem) do table.sort(auctions, function(first, second) return first.price < second.price end) end
		savedByItem = { version = Planner.sellingListedVersion, guid = guid, source = saved().auctions, byItem = byItem }
	end
	return savedByItem.byItem[itemID]
end

-- How many of an item (of this suffix copy) you have at AH. An auction past its end came back or sold while you were
-- away.
function Planner.SellingListedCount(itemID, copyName)
	local count = 0
	for _, auction in ipairs(ownAuctions(itemID) or {}) do
		local isEnded = not ownedByItem and auction.endsAt and auction.endsAt < time()
		if not isEnded and (not copyName or auction.name == nil or auction.name == copyName) then count = count + auction.count end
	end
	return count
end

-- The link of your listed copy (the one suffixCopy names), nil when none is listed.
function Planner.OwnAuctionLink(itemID)
	local auctions = ownAuctions(itemID)
	return auctions and auctions[1] and auctions[1].link
end

-- The name of the row's own copy when it has a random suffix ("Merciless Greaves of the Bandit"), else nil: the bag
-- copy a post takes (Planner.BagItemLink, the same first copy as Planner.ItemBagLocation), else your listed one. Its
-- listings and prices are that suffix's alone.
function suffixCopy(itemID)
	local link = Planner.BagItemLink(itemID)
	if link then
		if Planner.IsSuffixLink(link, itemID) then return Planner.LinkName(link) end
		return nil
	end
	local auctions = ownAuctions(itemID)
	local auction = auctions and auctions[1]
	if not (auction and auction.name) then return nil end
	-- An auction saved by an older version has its name only.
	local baseName = C_Item.GetItemInfo(itemID)
	if (auction.link and Planner.IsSuffixLink(auction.link, itemID)) or (baseName and auction.name ~= baseName) then return auction.name end
	return nil
end

-- 1st, 2nd, 3rd, 4th, 11th, 12th, 21st.
local function ordinal(place)
	local lastTwo, last = place % 100, place % 10
	local suffix = (lastTwo >= 11 and lastTwo <= 13) and "th" or last == 1 and "st" or last == 2 and "nd" or last == 3 and "rd" or "th"
	return place .. suffix
end

-- Your place at AH, as the status under the name, the chip of the notice and the mini planner: kind and text.
local function chipFor(row)
	if row.pending then
		return "neutral", row.pending.kind == "post" and ("Posting " .. row.pending.count) or "Cancelling"
	end
	if row.isFailed then return "red", "Not posted" end
	if row.kind == "disenchant" or row.nextKind == "disenchant" then return "disenchant", "To disenchant" end
	if row.kind == "first" then return "green", "1st" end
	if row.kind == "ahead" then return row.isAheadCancel and "neutral" or "amber", ordinal(row.ahead + 1) end
	if row.kind == "undercut" then return "amber", "Undercut by " .. Style.GoldText(row.undercutBy, "plain") end
	if row.kind == "vendor" then return "vendor", "To vendor" end
	if row.kind == "kept" then return "neutral", "Kept" end
	if row.kind == "notListed" or (row.kind == nil and row.ahCount == 0) then return "neutral", "Not at AH" end
end

-- The way the rule picks (Planner.BagSellWay, the same as the bags' tag). An item with no AH price yet goes to AH, so it
-- gets checked. Returns the way, the never-listed guess (the craft's cost plus the markup, before the cut) when the AH
-- has no price for it, the rest way ("vendor" or "de": where a soulbound copy goes) and whether it has no price.
local function ruleWay(itemID, copyName)
	local way, auctionNet, _, restWay, _, isGuess = Planner.BagSellWay(itemID, copyName)
	local guess = isGuess and math.floor(auctionNet / (1 - Planner.auctionCut) + 0.5) or nil
	return (way == nil or way == "noPrice") and "ah" or way, guess, restWay, auctionNet == nil
end

-- Whether AH is worth it, from your own ended auctions of all time (Planner.AuctionStats). A post is every auction of
-- the item that ended on one day: 5 posted at once and back unsold count once. nil under minWorthPosts posts.
-- What one item brings each way: vendor (its sell price), disenchant (its materials after the cut, when it can be
-- disenchanted here) and ah: posting it once more. That sells with the chance of a post (each post's share of auctions
-- sold, averaged, so a post weighs the same however many it held), and else comes back and goes the rest way, less its
-- lost deposit. best is the way that brings the most ("ah", "de" or "vendor"; a tie goes to the vendor, then disenchant).
-- { posts, soldPosts, ended (auctions), chance (0 to 1), net (the price after the cut), depositEach (lost per unsold
-- item), fallback, fallbackWay, ah, vendor, disenchant, best, bestGain (best over ah), isLoss (another way pays more
-- than AH) }.
local minWorthPosts = 3
local function auctionWorth(itemID, price, vendor, disenchant, restWay)
	local stats = Planner.AuctionStats(itemID)
	-- Day 0 holds old totals without their auction counts.
	local posts, soldPosts, shareSum, sold, unsold, deposits, items = 0, 0, 0, 0, 0, 0, 0
	for _, day in ipairs(stats and stats.days or {}) do
		local ended = day.sold + day.expired + day.cancelled
		if day.day > 0 and ended > 0 then
			posts, shareSum = posts + 1, shareSum + day.sold / ended
			if day.sold > 0 then soldPosts = soldPosts + 1 end
			sold, unsold = sold + day.sold, unsold + day.expired + day.cancelled
			deposits, items = deposits + day.deposits, items + day.items
		end
	end
	if posts < minWorthPosts then return nil end
	local worth = { posts = posts, soldPosts = soldPosts, ended = sold + unsold, chance = shareSum / posts,
		vendor = vendor and math.floor(vendor + 0.5), disenchant = disenchant and math.floor(disenchant + 0.5) }
	worth.net = price and math.floor(price * (1 - Planner.auctionCut) + 0.5)
	-- An auction holds as many items as a sold one did on average (gear: one).
	local itemsPerAuction = sold > 0 and math.max(1, items / sold) or 1
	worth.depositEach = unsold > 0 and math.floor(deposits / unsold / itemsPerAuction + 0.5) or 0
	-- Not sold, it goes the rest way.
	if restWay == "de" and worth.disenchant then
		worth.fallback, worth.fallbackWay = worth.disenchant, "de"
	elseif worth.vendor then
		worth.fallback, worth.fallbackWay = worth.vendor, "vendor"
	end
	if worth.net then
		worth.ah = math.floor(worth.chance * worth.net + (1 - worth.chance) * ((worth.fallback or 0) - worth.depositEach) + 0.5)
	end
	-- Without an AH price there is nothing to weigh.
	if not worth.ah then
		worth.best = "ah"
		return worth
	end
	local bestValue
	local values = { vendor = worth.vendor, de = worth.disenchant, ah = worth.ah }
	for _, way in ipairs({ "vendor", "de", "ah" }) do
		local value = values[way]
		if value and (not bestValue or value > bestValue) then worth.best, bestValue = way, value end
	end
	worth.bestGain = worth.best ~= "ah" and bestValue - worth.ah or nil
	-- With nothing else to do with it, posting again still loses when its deposits cost more than its sales bring.
	worth.isLoss = worth.best ~= "ah" or worth.ah < 0
	return worth
end

-- kind: "first", "ahead", "undercut", "notListed", "vendor" (all of it goes to a vendor), "disenchant" (to disenchant),
-- "kept" or nil (not checked). nextKind: "post", "cancel", "disenchant" (only on a character that knows Disenchant) or
-- nil. way: "ah", "vendor", "de" or "keep". At AH every copy that can be posted is the AH share; a soulbound one goes
-- the rest way (to a vendor, or disenchanted). What the carry plan needs stays in the bags.
-- source: { kind = "craft", "catch", "bag" (a bag item with a sell tag) or "consumable", consumable (its Consumables sell row), isPlanned,
-- planNeed (how many the plans and the cooldowns keep, Planner.KeptCounts), planName ("gear plan") }.
local function rowState(itemID, bags, boundCount, source)
	-- While a post or cancel waits, the row shows what it showed at the click: the bags, your auctions and the line
	-- come in one by one, and the row changes once, when all are in (finishPending).
	local pending = pendingByItem[itemID]
	if pending and pending.row then
		local frozen = {}
		for key, value in pairs(pending.row) do frozen[key] = value end
		frozen.pending, frozen.isPending, frozen.isFailed, frozen.posted = pending, true, false, nil
		frozen.nextKind, frozen.rowAction, frozen.isPicked, frozen.actionIndex = nil, nil, false, nil
		frozen.chipKind, frozen.chipText = chipFor(frozen)
		-- AH took it: the button says Posted at once, the rest of the row still waits for your list and the line.
		if pending.isDone and pending.kind == "post" then
			frozen.pending, frozen.posted = nil, { at = GetTime(), count = pending.created >= pending.auctions and pending.count or pending.created }
		end
		return frozen
	end
	local data = saved()
	local check, auctions = checks[itemID], ownAuctions(itemID)
	-- At AH only this visit's line counts: an older one would post at an old price.
	if check and Planner.isAuctionHouseOpen and check.visit ~= visit then check = nil end
	-- A random-suffix copy counts only its own suffix: a line read for another copy (one now posted) is not its line,
	-- and the other suffixes' copies and auctions wait in the bags until they are the row's copy (none is sold or posted
	-- at this one's price). An auction saved without its name counts.
	local copyName = suffixCopy(itemID)
	if check and check.copyName ~= copyName then check = nil end
	if copyName then
		bags, boundCount = Planner.BagCopyCounts(itemID, copyName)
		local ownCopies = {}
		for _, auction in ipairs(auctions or {}) do
			if auction.name == nil or auction.name == copyName then ownCopies[#ownCopies + 1] = auction end
		end
		auctions = ownCopies[1] and ownCopies or nil
	end
	-- With no line of its own: Auctionator's price; a random-suffix copy has none (Planner.SuffixAuctionPrice).
	local function auctionatorPrice()
		if copyName then return nil end
		return Planner.AuctionPrice(itemID)
	end
	local ahCount, ownLowest, highest, endsAt = 0, nil, nil, nil
	for _, auction in ipairs(auctions or {}) do
		ahCount = ahCount + auction.count
		if not ownLowest or auction.price < ownLowest then ownLowest = auction.price end
		if not highest or auction.price > highest.price then highest = auction end
		if auction.endsAt and (not endsAt or auction.endsAt < endsAt) then endsAt = auction.endsAt end
	end
	local canVendor = vendorSellPrice(itemID) ~= nil
	local defaultWay, guessPrice, restWay, isUnpriced = ruleWay(itemID, copyName)
	local isOverridden = isPostOverride and Planner.isAuctionHouseOpen
	local ownWay = Planner.NeverSellIDs()[itemID] and "keep" or Planner.SellingOwnWay(itemID)
	-- A set, an enchant or the gear plan (random-suffix gear) keeps it, before your own way: the bags' tag says why. A consumable keeps every copy
	-- below (planned).
	local reason = Planner.KeepReason(itemID)
	local planReason = reason and Planner.IsKeptTag(reason.kind) and not reason.isOwn and Planner.KeptText(reason.kind, reason.text) or nil
	-- Every copy soulbound and none listed: AH cannot take it, so the rest way (your AH does not hold).
	local isAllBound = bags > 0 and boundCount >= bags and ahCount == 0
	if isAllBound and ownWay == "ah" then ownWay = nil end
	if isAllBound and defaultWay == "ah" then defaultWay = restWay end
	local way = planReason and "keep" or ownWay or defaultWay
	-- A consumable of your level range stays, every copy; the Professions and gear plans keep their count, soulbound copies first:
	-- they can be used, never posted.
	local carryKeep = (way == "keep" or source.isPlanned) and bags or 0
	local planKeep = way == "keep" and 0 or math.min(bags - carryKeep, source.planNeed or 0)
	local free = bags - carryKeep - planKeep
	local freeBound = math.max(0, boundCount - carryKeep - planKeep)
	local freeShare = way == "ah" and free - freeBound or 0
	-- Every copy AH takes, also the ones the plans keep: a count above the free ones takes those, the counted plans' first.
	local postable = way == "ah" and math.max(0, bags - boundCount) or 0
	local takenCount = not isOverridden and math.max(0, math.min(postable, ownCounts[itemID] or 0) - freeShare) or 0
	local takenPlan = math.min(takenCount, planKeep)
	local takenCarry = takenCount - takenPlan
	carryKeep, planKeep, free = carryKeep - takenCarry, planKeep - takenPlan, free + takenCount
	local ahShare = freeShare + takenCount
	-- The rest is disenchanted when that is the way (or AH's rest way); a soulbound copy only on a character that can
	-- disenchant it (Planner.CanDisenchant), else it goes to a vendor.
	local restCount = way == "keep" and 0 or (free - ahShare)
	local disenchantCount = 0
	if way == "de" or (way == "ah" and restWay == "de") then
		local restBound = math.min(freeBound, restCount)
		disenchantCount = restCount - restBound + (Planner.CanDisenchant(itemID, true) and restBound or 0)
	end
	local vendorCount = canVendor and (restCount - disenchantCount) or 0
	-- Without a vendor the rest stays in the bags.
	local keepCount = bags - ahShare - vendorCount - disenchantCount
	local disenchantWorth, disenchantBand = Planner.DisenchantValue(itemID)
	local isCommodity = isCommodityItem(itemID)
	local row = { itemID = itemID, copyName = copyName, bags = bags, boundCount = boundCount, ahCount = ahCount, ownLowest = ownLowest, isCommodity = isCommodity, check = check,
		isOverridden = isOverridden, canVendor = canVendor, vendorCount = vendorCount, keepCount = keepCount, ahShare = ahShare,
		freeShare = freeShare, postable = postable, takenCarry = takenCarry, takenPlan = takenPlan,
		disenchantCount = disenchantCount, disenchantWorth = disenchantWorth, isDisenchantable = disenchantBand ~= nil, restWay = restWay,
		carryKeep = way == "keep" and 0 or carryKeep, planKeep = planKeep, planName = source.planName, source = source.kind, consumable = source.consumable,
		way = way, defaultWay = defaultWay, isOwnWay = ownWay ~= nil and not planReason, planReason = planReason, isAllBound = isAllBound, perPost = perPostOf(itemID), endsAt = endsAt, auctions = auctions,
		firstValue = not copyName and data.firstValues[itemID] or nil }
	row.isSearched = ahShare > 0 or ahCount > 0
	local lowest = check and check.listings[1] and check.listings[1].price
	row.lowest = lowest
	if copyName then row.valueNow = lowest or Planner.SuffixAuctionPrice(itemID, copyName) else row.valueNow = lowest or Planner.ItemAuctionPrice(itemID) end
	if way == "keep" and ahCount == 0 then
		row.kind = "kept"
	elseif not row.isSearched then
		if disenchantCount > 0 then row.kind = "disenchant"
		elseif vendorCount > 0 then row.kind = "vendor"
		elseif carryKeep + planKeep > 0 then row.kind = "kept" end
	elseif check then
		local firstOwn
		for index, listing in ipairs(check.listings) do
			if listing.isOwn then
				firstOwn = index
				break
			end
		end
		local ownPrice = firstOwn and check.listings[firstOwn].price or (ahCount > 0 and ownLowest) or nil
		row.firstOwn = firstOwn
		if firstOwn == 1 or (isCommodity and ownPrice and ownPrice == lowest) then
			row.kind = "first"
		elseif ownPrice and lowest and ownPrice > lowest then
			row.kind, row.undercutBy = "undercut", ownPrice - lowest
		elseif firstOwn then
			row.kind, row.ahead = "ahead", firstOwn - 1
		elseif ahShare > 0 and ahCount == 0 then
			row.kind = "notListed"
		end
	elseif ownedByItem and ahCount == 0 and ahShare > 0 then
		row.kind = "notListed"
	end
	-- Any row with an AH share in the bags can post (also a first one: more at the same price); the rows that are not
	-- first need it (nextKind). The price you typed, else the lowest, else Auctionator's price, else a craft's
	-- never-listed guess. While the checks run, a price of the addon's own waits for this visit's check: your list alone
	-- would post at an old price. A row with no check gets a Check, one AH has no price for a Set price.
	local isCheckDue = not FikaPlannerDB.settings.isAuctionChecksOff
	local own = ownPrices[itemID]
	local ownPrice = own and own.copyName == copyName and own.price or nil
	local isPriceKnown = check or (ownedByItem and ahCount == 0 and not isCheckDue)
	local priceNow = postable > 0 and (ownPrice or (isPriceKnown and (lowest or auctionatorPrice() or guessPrice))) or nil
	if priceNow then priceNow = Planner.PostablePrice(priceNow, isCommodity) end
	local postPrice = ahShare > 0 and priceNow or nil
	row.priceNow, row.isOwnPrice, row.isChecking = priceNow, ownPrice ~= nil, checkingAt[itemID] ~= nil
	local ownPostCount = takenCount > 0 and ahShare or math.min(ahShare, row.perPost or ahShare)
	-- The override's count per click, whatever the item's Per post (also None). A first row with that many at AH needs no
	-- post: it goes to ON AH, and its own button still posts more.
	local overrideCount = isOverridden and overridePostOf(itemID)
	row.isOverrideListed = overrideCount and row.kind == "first" and ahCount >= overrideCount or false
	row.postCount = overrideCount and math.min(ahShare, overrideCount) or ownPostCount
	if postPrice then
		row.postPrice = postPrice
		-- With the override: what the item's own Per post would post, for the row's "Post 1 -> 2".
		if isOverridden then row.ownPostCount = ownPostCount end
		row.isGuessPrice = not ownPrice and not lowest and not auctionatorPrice()
		local vendorPrice = vendorSellPrice(itemID)
		row.isUnderVendor = vendorPrice ~= nil and postPrice * (1 - Planner.auctionCut) < vendorPrice
		row.rowAction = "post"
	elseif ahShare > 0 and Planner.isAuctionHouseOpen then
		row.rowAction = check and "price" or "check"
	elseif ownedByItem and highest and row.kind ~= "first" and (check or not isCheckDue) then
		row.cancelAuction, row.rowAction = highest, "cancel"
	end
	-- Disenchant counts when a copy in the bags can be disenchanted here: all soulbound only on an enchanter.
	local isBagsAllBound = bags > 0 and boundCount >= bags
	-- Every copy soulbound: AH is no way, so no AH OR VENDOR either.
	if not isAllBound then
		row.worth = auctionWorth(itemID, postPrice or row.valueNow, canVendor and vendorSellPrice(itemID) or nil,
			Planner.CanDisenchant(itemID, isBagsAllBound) and disenchantWorth or nil, restWay)
	end
	-- The icon's tag, like the bags'; none on a kept row and on a consumable you use.
	row.mark = way ~= "keep" and row.kind ~= "kept" and not source.isPlanned and (way == "ah" and isUnpriced and row.valueNow == nil and "noPrice" or way) or nil
	-- A post count of None: the row waits for you, nothing to do now (also no cancel: it would lose the deposit).
	local isNoneToPost = row.perPost == 0 and not isOverridden
	-- Ahead with only a cancel: it buys a place in the line for a deposit, so it needs nothing; its Action button still does it.
	row.isAheadCancel = row.kind == "ahead" and row.rowAction == "cancel"
	if row.kind and row.kind ~= "first" and row.kind ~= "vendor" and row.kind ~= "disenchant" and row.kind ~= "kept" and not isNoneToPost and not row.isAheadCancel
		and (row.rowAction == "post" or row.rowAction == "cancel") then
		row.nextKind = row.rowAction
	end
	-- First with more in the bags: every copy AH takes is To post, at your own price.
	if row.kind == "first" and not isNoneToPost and not row.isOverrideListed and row.rowAction == "post" and row.postCount > 0 then row.nextKind = "post" end
	-- Your own price or count is a post you want, also on a first row or one not checked yet.
	if (ownPrice or takenCount > 0) and row.rowAction == "post" and row.postCount > 0 then row.nextKind = "post" end
	-- Disenchanting comes after a post or cancel, and only where this character knows the spell.
	row.canCastDisenchant = disenchantCount > 0 and IsPlayerSpell(disenchantSpellID) and Planner.HasDisenchantSkill(itemID)
	if not row.nextKind and row.canCastDisenchant then row.nextKind = "disenchant" end
	row.posted = postedByItem[itemID]
	row.pending = pendingByItem[itemID]
	row.isFailed = failedByItem[itemID] ~= nil
	row.isPending = row.pending ~= nil
	row.chipKind, row.chipText = chipFor(row)
	if row.isPending then row.nextKind, row.rowAction = nil, nil end
	return row
end

-- What the logged-in character's Professions plans still take from the bags, bank and mail: item id to count, and to the
-- names of the professions ("Cooking and First Aid"). Only
-- professions it has below 300: the Professions tab saves no needs at 300 (Gold making), so a maxed or dropped
-- profession keeps its last ones. Read once per needs version, plan version and character.
local professionNeedsCache = {}
function Planner.SellingProfessionNeeds()
	local cache, guid = professionNeedsCache, UnitGUID("player")
	if cache.needsVersion == Planner.professionNeedsVersion and cache.planVersion == Planner.planVersion and cache.keepVersion == Planner.keepVersion
		and cache.guid == guid then
		return cache.total, cache.names
	end
	local total, names, byRoute, unlocked = {}, {}, Planner.ProfessionNeeds(guid).byRoute, Planner.UnlockedIDs()
	for _, profession in ipairs(Planner.ResolvePlan(true).professions) do
		local route = profession.routeKey and Planner.routes[profession.routeKey]
		local needs = route and profession.rank < 300 and byRoute[route.name] or profession.isPoisons and byRoute[profession.name]
		for itemID, count in pairs(needs or {}) do
			if not unlocked[itemID] then
				total[itemID] = (total[itemID] or 0) + count
				names[itemID] = (names[itemID] and names[itemID] .. " and " or "") .. profession.name
			end
		end
	end
	professionNeedsCache = { needsVersion = Planner.professionNeedsVersion, planVersion = Planner.planVersion, keepVersion = Planner.keepVersion, guid = guid,
		total = total, names = names }
	return total, names
end

-- What rowState needs to know of an item: where it comes from, its consumables row, whether your consumables keep it,
-- and what the plans and the account's cooldowns keep of it.
local function sourceOf(itemID, kind)
	local consumableSells, planned = consumableState()
	return { kind = kind or trackedItems()[itemID] or "consumable", consumable = consumableSells[itemID], isPlanned = planned[itemID] == true,
		planNeed = Planner.KeptCounts()[itemID], planName = Planner.KeptPlanName(itemID) }
end

-- What a row is worth: its copies to post at their price, else what it has at AH, else its disenchant.
local function rowGold(row)
	if row.ahShare > 0 then return row.ahShare * (row.postPrice or row.valueNow or 0) end
	if row.ahCount > 0 then return row.ahCount * (row.ownLowest or 0) end
	return row.disenchantCount * (row.disenchantWorth or 0)
end

local kindOrder = { post = 1, cancel = 2, disenchant = 3 }
local behindKinds = { undercut = true }
-- Posts first, then cancels, then disenchants, then undercut ones, then the rest, kept items last; each most gold first.
local function byAction(first, second)
	local function orderOf(row) return kindOrder[row.nextKind] or (behindKinds[row.kind] and 4) or (row.way == "keep" and 6 or 5) end
	local firstOrder, secondOrder = orderOf(first), orderOf(second)
	if firstOrder ~= secondOrder then return firstOrder < secondOrder end
	local firstGold, secondGold = rowGold(first), rowGold(second)
	if firstGold ~= secondGold then return firstGold > secondGold end
	return first.name < second.name
end

-- The button's text for a row: "Post 1 Blue Suede Belt at" with the price after it, "Cancel 1 Blue Suede Bracers" or
-- "Disenchant Blue Suede Belt".
local function actionLabel(row)
	if row.nextKind == "disenchant" then return "Disenchant " .. row.name, "Disenchant" end
	if row.rowAction == "post" then return "Post " .. row.postCount .. " " .. row.name .. " at", "Post " .. row.postCount end
	return "Cancel " .. row.cancelAuction.count .. " " .. row.name, "Cancel " .. row.cancelAuction.count
end

-- The bag items whose tag sends them to AH (AH, AH?) or to disenchant: they have a row by themselves. A set of item
-- ids.
local bagSellCache, bagSellVersion = {}, 0
-- The quest items in the bags (they have no tag), one bag scan per bags version.
local questItems = {}
local function isQuestItem(itemID)
	if questItems.bagsVersion ~= Planner.bagsVersion then
		questItems = { bagsVersion = Planner.bagsVersion, ids = {} }
		for bag = 0, NUM_BAG_SLOTS + 1 do
			for slot = 1, C_Container.GetContainerNumSlots(bag) do
				local itemID = C_Container.GetContainerItemID(bag, slot)
				if itemID and C_Container.GetContainerItemQuestInfo(bag, slot).isQuestItem then questItems.ids[itemID] = true end
			end
		end
	end
	return questItems.ids[itemID] == true
end
local function isBagSellItem(itemID)
	local link = Planner.BagItemLink(itemID)
	local tag = link and Planner.SurplusTag(link, Planner.SellingIsBound(itemID), isQuestItem(itemID))
	return tag == "ah" or tag == "noPrice" or tag == "de"
end
-- Sets an item in or out of the set; a change moves bagSellVersion, so a kept view is built again.
local function setBagSellItem(items, itemID, isIn)
	if (items[itemID] == true) ~= isIn then
		items[itemID], bagSellVersion = isIn or nil, bagSellVersion + 1
	end
end
-- New prices look again only at the items they name, and at gear that can be disenchanted when its materials moved.
local function bagSellItems()
	local cache, bagCounts = bagSellCache, Planner.CountBagItems()
	local stockKey = table.concat({ Planner.bagsVersion, Planner.planVersion, Planner.keepVersion, Planner.professionNeedsVersion, Planner.sellingListedVersion,
		FikaPlannerDB.auctionCountsVersion or 0, Planner.itemDataVersion or 0 }, ":")
	local isSamePrices = cache.priceVersion == Planner.priceVersion and cache.searchCount == Planner.priceSearchCount
	if cache.stockKey == stockKey and isSamePrices then return cache.items end
	local changedItems = cache.stockKey == stockKey and Planner.PriceChangedItems(cache.priceVersion, cache.searchCount)
	local items, disenchantVersion = cache.items, Planner.DisenchantVersion()
	if changedItems then
		for itemID in pairs(changedItems) do
			if bagCounts[itemID] then setBagSellItem(items, itemID, isBagSellItem(itemID)) end
		end
		if disenchantVersion ~= cache.disenchantVersion then
			for itemID in pairs(bagCounts) do
				if select(2, Planner.DisenchantValue(itemID)) then setBagSellItem(items, itemID, isBagSellItem(itemID)) end
			end
		end
	else
		items, bagSellVersion = {}, bagSellVersion + 1
		for itemID in pairs(bagCounts) do
			if isBagSellItem(itemID) then items[itemID] = true end
		end
	end
	bagSellCache = { stockKey = stockKey, priceVersion = Planner.priceVersion, searchCount = Planner.priceSearchCount, disenchantVersion = disenchantVersion, items = items }
	return items
end

-- The Selling view: { rows (actions first, or in their frozen order), counts = { first, notFirst, notListed },
-- soldInMail (the gold of open sales), picked, target (the row the button acts on), actionRows, actionCount, button,
-- searchedItemIDs (the items the checks search) }.
function Planner.SellingRows()
	local windowState = Planner.WindowState()
	local pickedItemID = windowState.sellingPick
	local rowsKey = table.concat({ version, FikaPlannerDB.craftHistory.version, Planner.bagsVersion, Planner.planVersion,
		tostring(Planner.isAuctionHouseOpen), tostring(Planner.isMerchantOpen), tostring(isPostOverride), FikaPlannerDB.auctionCountsVersion or 0, Planner.itemDataVersion or 0, visit, Planner.auctionResultsVersion, Planner.professionNeedsVersion, Planner.keepVersion }, ":")
	-- New Professions needs can move a row out of TO POST: the rows take their group again once.
	if lastNeedsVersion ~= Planner.professionNeedsVersion then
		if lastNeedsVersion then frozenOrder, frozenGroup = nil, {} end
		lastNeedsVersion = Planner.professionNeedsVersion
	end
	local cacheKey = rowsKey .. ":" .. tostring(pickedItemID)
	-- A row reads only its own item's prices: an AH answer about another item keeps the view, and a view built again
	-- keeps every row whose item did not change (rowCache).
	local changedItems
	local isSamePrices = viewCache.priceVersion == Planner.priceVersion and viewCache.searchCount == Planner.priceSearchCount
	if viewCache.rowsKey == rowsKey then
		changedItems = isSamePrices and {} or Planner.PriceChangedItems(viewCache.priceVersion, viewCache.searchCount)
	end
	-- New material prices or enchanter state: every row that can be disenchanted is built again. Without a price change
	-- it cannot have moved: the enchanter state moves the plan version, which is in the key.
	local disenchantVersion = viewCache.disenchantVersion
	if not (isSamePrices and viewCache.rowsKey == rowsKey) then disenchantVersion = Planner.DisenchantVersion() end
	if changedItems and viewCache.disenchantVersion ~= disenchantVersion then
		local withGear = {}
		for itemID in pairs(changedItems) do withGear[itemID] = true end
		for itemID, row in pairs(viewCache.rowCache) do
			if row.isDisenchantable then withGear[itemID] = true end
		end
		changedItems = withGear
	end
	local bagCounts, boundCounts = Planner.CountBagItems(), Planner.CountBoundBagItems()
	if viewCache.key == cacheKey and changedItems and not next(dirtyItems) then
		local isKept = true
		-- A new price can give a bag item the AH or DE tag, and so a row (bagSellItems looks at the items it can move).
		bagSellItems()
		if viewCache.bagSellVersion ~= bagSellVersion then isKept = false end
		for itemID in pairs(changedItems) do
			if viewCache.rowItems[itemID] then isKept = false end
		end
		if isKept then
			viewCache.priceVersion, viewCache.searchCount, viewCache.disenchantVersion = Planner.priceVersion, Planner.priceSearchCount, disenchantVersion
			return viewCache.view
		end
	end
	local keptRows = changedItems and viewCache.rowCache or {}
	local rowCache = {}
	dropOld()
	local data = saved()
	local items = trackedItems()
	local consumableSells = consumableState()
	local rows, actionRows, counts, searchedItemIDs = {}, {}, { first = 0, notFirst = 0, notListed = 0 }, {}
	local soldInMail = 0
	for _, sale in ipairs(data.sold) do soldInMail = soldInMail + sale.copper end
	local rowItems, isListed = {}, {}
	for itemID, kind in pairs(items) do rowItems[itemID] = kind end
	for itemID in pairs(consumableSells) do rowItems[itemID] = rowItems[itemID] or "consumable" end
	-- Every bag item the tags send to AH or to disenchant, and everything you have at AH.
	for itemID in pairs(bagSellItems()) do rowItems[itemID] = rowItems[itemID] or "bag" end
	-- Saved auctions past their end came back or sold while you were away (as Planner.SellingListedCount).
	if not ownedByItem then ownAuctions(0) end
	for itemID, auctions in pairs(ownedByItem or savedByItem.byItem) do
		for _, auction in ipairs(auctions) do
			if ownedByItem or not (auction.endsAt and auction.endsAt < time()) then rowItems[itemID] = rowItems[itemID] or "bag" end
		end
	end
	-- A row that waits for its post or shows Posted holds still, also when its last copy left the bags.
	for _, byItem in ipairs({ pendingByItem, postedByItem, failedByItem }) do
		for itemID in pairs(byItem) do rowItems[itemID] = rowItems[itemID] or "bag" end
	end
	for itemID, kind in pairs(rowItems) do
		local row = keptRows[itemID]
		if row and not dirtyItems[itemID] and not changedItems[itemID] then
			row.isPicked, row.actionIndex = false, nil
		else
			row = rowState(itemID, bagCounts[itemID] or 0, boundCounts[itemID] or 0, sourceOf(itemID, kind))
		end
		rowCache[itemID] = row
		-- Only what goes to AH, is at AH or is disenchanted here has a row: the vendor, your consumables, the Professions
		-- plan and Keep take the rest (the Bags view). Items on other characters, in the bank or the mail, or sold and
		-- gone, have nothing to do here.
		-- Soulbound items never sell at AH (bind on pickup, quest items, every copy bound).
		if row.ahCount > 0 or (row.ahShare > 0 and not Planner.SellingIsBound(itemID)) or row.nextKind == "disenchant" or row.isPending or row.posted then
			row.name, row.quality = nameAndQuality(itemID)
			row.name = row.copyName or row.name
			row.chipKind, row.chipText = chipFor(row)
			rows[#rows + 1] = row
			if row.kind == "first" then counts.first = counts.first + 1
			elseif row.kind == "ahead" or row.kind == "undercut" then counts.notFirst = counts.notFirst + 1
			elseif row.kind == "notListed" then counts.notListed = counts.notListed + 1 end
		end
	end
	-- Groups: TO POST (every copy AH takes from the bags), TO DISENCHANT, ON AH (at AH: a cancel, or nothing to do). At AH
	-- a row that gets a post later (undercut, more in the bags) goes last in TO POST, so the footer's next row stays put,
	-- and one with nothing left to post goes to ON AH. No row changes group while the mouse holds the list, or before its
	-- answers are in.
	local groupRank = { post = 1, disenchant = 2, onAuction = 3 }
	local movedUp = {}
	for _, row in ipairs(rows) do
		local group = "onAuction"
		if row.nextKind == "post" or row.nextKind == "disenchant" then
			group = row.nextKind
		elseif row.nextKind ~= "cancel" and not row.isOverrideListed and (row.ahCount == 0 or row.ahShare > 0) then
			-- Copies to post that wait: not checked yet (away from AH, or before its answer), no price yet, or None.
			group = "post"
		end
		-- A row's group holds once its first check of the visit is in (or it is not checked, or already has its Next):
		-- before that it has no post or cancel yet, so it can move once, when its answer comes.
		local isSettled = not row.isSearched or row.check ~= nil or row.nextKind ~= nil
		local frozen = frozenGroup[row.itemID]
		if Planner.isAuctionHouseOpen and isSettled and not row.isPending then
			if isListHeld then
				-- Nothing moves while the mouse holds the list: the move waits for its release, with the row's state then.
				if frozen and frozen ~= group then isHeldBehind = true end
			else
				if frozen and frozen ~= "post" and group == "post" then movedUp[#movedUp + 1] = row end
				frozen = group
				frozenGroup[row.itemID] = frozen
			end
		end
		group = frozen or group
		row.group = group
	end
	-- Rows that moved up together go last in TO POST in action order, so the footer walks them the same way each time.
	if frozenOrder and #movedUp > 0 then
		table.sort(movedUp, byAction)
		for _, row in ipairs(movedUp) do
			frozenCount = frozenCount + 1
			frozenOrder[row.itemID] = frozenCount
		end
	end
	if frozenOrder then
		local newRows = {}
		for _, row in ipairs(rows) do
			if not frozenOrder[row.itemID] then newRows[#newRows + 1] = row end
		end
		if #newRows > 1 then table.sort(newRows, byAction) end
		for _, row in ipairs(newRows) do
			frozenCount = frozenCount + 1
			frozenOrder[row.itemID] = frozenCount
		end
		-- ON AH: undercut ones first (their cancel), each in its place of the visit.
		local function behindRank(row) return row.group == "onAuction" and (row.nextKind == "cancel" or behindKinds[row.kind]) and 0 or 1 end
		table.sort(rows, function(first, second)
			if first.group ~= second.group then return groupRank[first.group] < groupRank[second.group] end
			local firstBehind, secondBehind = behindRank(first), behindRank(second)
			if firstBehind ~= secondBehind then return firstBehind < secondBehind end
			return frozenOrder[first.itemID] < frozenOrder[second.itemID]
		end)
	else
		table.sort(rows, function(first, second)
			if first.group ~= second.group then return groupRank[first.group] < groupRank[second.group] end
			return byAction(first, second)
		end)
		if Planner.isAuctionHouseOpen then
			frozenOrder, frozenCount = {}, #rows
			for index, row in ipairs(rows) do frozenOrder[row.itemID] = index end
		end
	end
	-- Held: every row shown keeps its place and group, new rows wait (still checked). Rows still change in place.
	local allRows = rows
	if isListHeld then
		local heldRows = {}
		for index, row in ipairs(rows) do
			local place = shownPlaces[row.itemID]
			if place then
				if place.index ~= index or place.group ~= row.group then isHeldBehind = true end
				row.group = place.group
				heldRows[#heldRows + 1] = row
			else
				isHeldBehind = true
			end
		end
		table.sort(heldRows, function(first, second) return shownPlaces[first.itemID].index < shownPlaces[second.itemID].index end)
		rows = heldRows
	else
		shownPlaces = {}
		for index, row in ipairs(rows) do shownPlaces[row.itemID] = { index = index, group = row.group } end
	end
	local picked
	-- The footer button, the key and the badge go through posts and disenchants: a cancel loses its deposit, so only its
	-- own row button does it.
	for _, row in ipairs(rows) do
		if row.nextKind == "post" or row.nextKind == "disenchant" then
			actionRows[#actionRows + 1] = row
			row.actionIndex = #actionRows
		end
		if row.itemID == pickedItemID then picked = row end
	end
	local hasCopiesToPost = {}
	for _, row in ipairs(allRows) do
		if row.isSearched then searchedItemIDs[#searchedItemIDs + 1] = row.itemID end
		if row.ahCount > 0 then isListed[row.itemID] = true end
		if row.ahShare > 0 then hasCopiesToPost[row.itemID] = true end
	end
	-- The button does the picked row's Next, else the first row's that has one. Away from AH only a disenchant can go:
	-- the picked row when it is one, else the first.
	local target = picked and picked.actionIndex and picked or actionRows[1]
	if not Planner.isAuctionHouseOpen and target and target.nextKind ~= "disenchant" then
		for _, row in ipairs(actionRows) do
			if row.nextKind == "disenchant" and target.nextKind ~= "disenchant" then target = row end
		end
	end
	picked = picked or target or rows[1]
	if picked then picked.isPicked = true end
	local button
	if target then
		local label, shortLabel = actionLabel(target)
		local isDisenchant = target.nextKind == "disenchant"
		local blocker = Planner.SellingActionBlocker(target)
		button = { label = label, shortLabel = shortLabel, price = not isDisenchant and target.rowAction == "post" and target.postPrice or nil,
			isEnabled = blocker == nil, blocker = blocker, index = target.actionIndex, count = #actionRows, row = target, isDisenchant = isDisenchant }
	end
	local view = { rows = rows, actionRows = actionRows, counts = counts, soldInMail = soldInMail, picked = picked, target = target,
		actionCount = #actionRows, button = button, searchedItemIDs = searchedItemIDs, isListed = isListed, hasCopiesToPost = hasCopiesToPost }
	viewCache = { key = cacheKey, rowsKey = rowsKey, view = view, rowItems = rowItems, rowCache = rowCache, bagSellVersion = bagSellVersion, priceVersion = Planner.priceVersion,
		searchCount = Planner.priceSearchCount, disenchantVersion = disenchantVersion }
	dirtyItems = {}
	startLoop()
	return view
end

----------------------------------------------------------------------------------------------------
-- Your picks: each item's way
----------------------------------------------------------------------------------------------------
-- The player's own change to a row (its way, kept or unlocked): it takes its group again, last in it.
local function regroup(itemID)
	frozenGroup[itemID], ownPrices[itemID], ownCounts[itemID] = nil, nil, nil
	if frozenOrder then frozenOrder[itemID] = nil end
end

-- way: "ah", "vendor", "de" or "keep" (never sold, also no sell mark: Planner.NeverSellIDs), nil for the rule's.
-- Keep is this character's, the other ways the account's: Keep and its reset leave the saved way as it is.
function Planner.SetSellingWay(itemID, way)
	local keptItemIDs = Planner.NeverSellIDs()
	local isOnlyKeepReset = way == nil and keptItemIDs[itemID]
	if way ~= "keep" and not isOnlyKeepReset then saved().ways[itemID] = way end
	keptItemIDs[itemID] = way == "keep" or nil
	Planner.SellMarksKeepChanged()
	regroup(itemID)
	changed()
	Planner.RequestRefresh("all")
end

-- Keep, from a bag slot's Alt-click: the item is never for sale.
function Planner.SetKept(itemID, isKept)
	Planner.SetSellingWay(itemID, isKept and "keep" or nil)
end

-- Unlock, from a bag slot's Alt-click: what a plan keeps (gear, enchants, a profession's reagents) is for sale after all.
-- The profession needs and the keep reasons leave unlocked items out, read again on the new keepVersion.
function Planner.SetUnlocked(itemID, isUnlocked)
	Planner.UnlockedIDs()[itemID] = isUnlocked or nil
	Planner.SellMarksKeepChanged()
	regroup(itemID)
	changed()
	Planner.RequestRefresh("all")
end

-- count: how many one post takes, -1 for all of To post, 0 for none, nil for the default. Drawn now: it is a click or a wheel step.
function Planner.SetSellingPerPost(itemID, count)
	saved().perPost[itemID], ownCounts[itemID] = count, nil
	changedNow()
end

-- How many the next post takes, set by hand: up to the free copies it is the item's Per post; above them it takes copies
-- your plans keep, for this post only.
function Planner.SetSellingPostCount(row, count)
	local itemID, isTaking = row.itemID, ownCounts[row.itemID] ~= nil
	count = math.max(0, math.min(Planner.isAuctionHouseOpen and row.postable or row.freeShare, math.floor(count)))
	if count > row.freeShare then
		ownCounts[itemID] = count
		changedNow()
	elseif row.freeShare == 0 or (isTaking and count == math.min(row.freeShare, row.perPost or row.freeShare)) then
		-- Stepped back from the plan's copies: the saved Per post (All too) stays as it was.
		ownCounts[itemID] = nil
		changedNow()
	else
		Planner.SetSellingPerPost(itemID, count)
	end
end

-- "1.46", "1,46g" or "1g 46s" to copper; nil for anything else. A number alone is gold, as every price on the tab.
function Planner.ReadGold(text)
	local number = (text or ""):lower():gsub("%s+", ""):gsub(",", "."):gsub("g$", "")
	local gold = number:match("^%d*%.?%d*$") and tonumber(number)
	if not gold then return Planner.ReadCoins(text) end
	local copper = math.floor(gold * 10000 + 0.5)
	return copper > 0 and gold < 1000000 and copper or nil
end

-- Your own price for the item's next post; nil for AH's.
function Planner.SetSellingPrice(row, copper)
	local supportsCopper = C_AuctionHouse.SupportsCopperValues
	-- Whole silver where this AH takes no copper.
	if copper and supportsCopper and not supportsCopper() then copper = math.max(100, math.floor(copper / 100) * 100) end
	ownPrices[row.itemID] = copper and { price = copper, copyName = row.copyName } or nil
	changedNow()
end

-- At an open vendor: every bag item with a V (Planner.VendorItems), split in toVendor and gear (green and better armor
-- and weapons). An item sells unless you skipped it on this visit; gear only once you clicked it. { toVendor, gear (each
-- item with isSold), count (items that sell), copper, items (the ones that sell, for Planner.SellToVendor) }. Read once
-- per sell mark version and click.
local vendorSale = {}
function Planner.VendorSale()
	if not Planner.isMerchantOpen and next(vendorPicks) then vendorPicks, vendorPicksVersion = {}, vendorPicksVersion + 1 end
	local key = Planner.SellMarkVersion() .. ":" .. vendorPicksVersion
	if vendorSale.key == key then return vendorSale.sale end
	local sale = { toVendor = {}, gear = {}, count = 0, copper = 0, items = {} }
	for _, item in ipairs(Planner.VendorItems()) do
		local entry = setmetatable({ isSold = (not item.isGear) ~= (vendorPicks[item.key] == true) }, { __index = item })
		table.insert(item.isGear and sale.gear or sale.toVendor, entry)
		if entry.isSold then
			sale.count, sale.copper = sale.count + 1, sale.copper + item.copper
			sale.items[#sale.items + 1] = item
		end
	end
	vendorSale = { key = key, sale = sale }
	return sale
end

-- A click on a vendor icon: skip the item on this visit, or sell it after all (gear: sell it, or not). key: the
-- entry's (Planner.VendorItems), an item id or a random-suffix copy.
function Planner.ToggleVendorItem(key)
	vendorPicks[key] = not vendorPicks[key] or nil
	vendorPicksVersion = vendorPicksVersion + 1
	Planner.RefreshWindow()
end

-- A new vendor visit starts from the defaults.
function Planner.ResetVendorPicks()
	if not next(vendorPicks) then return end
	vendorPicks, vendorPicksVersion = {}, vendorPicksVersion + 1
end

-- The Sell button at a vendor, here and in the mini planner: every item that sells (Planner.VendorSale).
function Planner.SellVendorItems()
	if InCombatLockdown() then return end
	Planner.SellToVendor(Planner.VendorSale().items)
end

----------------------------------------------------------------------------------------------------
-- The button: one post or cancel per click (each needs the click), then the next row that needs one
----------------------------------------------------------------------------------------------------
local function pickRow(itemID)
	Planner.WindowState().sellingPick = itemID
end

-- A post or cancel AH took shows its result once your auctions and the item's line are both read again (or at the
-- 10 s limit): the row changes once to its new status.
-- What waited for the post or cancel goes now: a waiting Buy, your auctions, then the searches.
local function sellEnded()
	Planner.SendWaitingBuySearch()
	if isOwnedQueryDue then queryOwned() end
	Planner.SendQueuedSearches()
	refreshNotice()
end
-- Auction.lua: the Professions tab's Sell dialog ended its post.
Planner.SellEnded = sellEnded

local function finishPending(itemID)
	local pending = pendingByItem[itemID]
	pendingByItem[itemID] = nil
	if not pending.isDone then
		-- It stopped after some auctions with no answer: the price and count you set were for this post.
		if pending.created > 0 then ownPrices[itemID], ownCounts[itemID] = nil, nil end
		sellEnded()
	end
	-- A gear post of 5 makes 5 auctions: one that stopped after 2 says Posted 2.
	if pending.kind == "post" and pending.created > 0 then
		local posted = { at = GetTime(), count = pending.created >= pending.auctions and pending.count or pending.created }
		postedByItem[itemID] = posted
		C_Timer.After(postedSeconds, function() if postedByItem[itemID] == posted then changedAction(itemID) end end)
	end
	changedAction(itemID)
end

local function settlePending(itemID)
	local pending = pendingByItem[itemID]
	if pending and pending.isDone and not pending.needsOwned and not pending.needsListing then finishPending(itemID) end
end

-- No answer in 10 s frees the row; each auction of a gear post that AH makes gives it 10 s more.
local function armTimeout(itemID, pending)
	pending.waits = (pending.waits or 0) + 1
	local wait = pending.waits
	C_Timer.After(10, function()
		if pendingByItem[itemID] == pending and pending.waits == wait then finishPending(itemID) end
	end)
end

-- row: the row as it showed at the click; it stays so until the answer. auctions: how many auctions a post makes (gear:
-- one per item, a commodity: one).
-- isQueued: AH was busy at the click, so the game holds the message until it is ready.
local pendingCount = 0
local function markPending(itemID, kind, count, row, isQueued, auctionID, auctions)
	-- A cancel of an item whose last post still waits for your list: that post is done.
	if pendingByItem[itemID] then finishPending(itemID) end
	pendingCount = pendingCount + 1
	local pending = { at = GetTime(), order = pendingCount, kind = kind, count = count, row = row, isQueued = isQueued, auctionID = auctionID, auctions = auctions or 1, created = 0 }
	pendingByItem[itemID] = pending
	failedByItem[itemID] = nil
	armTimeout(itemID, pending)
	refreshNotice()
end

-- The oldest post AH has not finished: AH makes the auctions in the order they were sent.
local function waitingPost()
	local oldestID, oldest
	for itemID, pending in pairs(pendingByItem) do
		if pending.kind == "post" and not pending.isDone and (not oldest or pending.order < oldest.order) then oldestID, oldest = itemID, pending end
	end
	return oldestID, oldest
end

-- AH answered the item's post or cancel: the row waits for your list and the item's line (settlePending), read before
-- any other search. The price and count you set were for this post.
local function markDone(itemID, pending)
	pending.isDone, pending.needsOwned, pending.needsListing = true, C_AuctionHouse.QueryOwnedAuctions ~= nil, true
	if pending.kind == "post" then ownPrices[itemID], ownCounts[itemID] = nil, nil end
	queryOwned()
	Planner.SearchLowestListings({ itemID }, true, true, true)
	changedAction(itemID)
	refreshNotice()
end

-- The row says NOT POSTED for 10 s.
local function markFailed(itemID)
	local failedAt = GetTime()
	failedByItem[itemID] = failedAt
	C_Timer.After(10, function()
		if failedByItem[itemID] ~= failedAt then return end
		failedByItem[itemID] = nil
		changed()
	end)
end

-- AUCTION_HOUSE_THROTTLED_MESSAGE_SENT: the post or cancel the game held is out, a later drop is another message's.
function Planner.NoteSellSent()
	for _, pending in pairs(pendingByItem) do pending.isQueued = nil end
end

-- AH has not answered a Check you clicked yet, for at most answerLimitSeconds.
function Planner.IsSellingCheckWaiting() return next(checkingAt) ~= nil end

-- Searches the item now, before the rest of the pass: a click on Check, or a pick of a row not checked yet.
function Planner.CheckSellingItem(itemID)
	if checkingAt[itemID] then return end
	local startedAt = GetTime()
	checkingAt[itemID] = startedAt
	if pass and pass.items[itemID] then pass.sentAt[itemID] = startedAt end
	Planner.SearchLowestListings({ itemID }, true, true, true)
	-- No answer: the row offers Check again.
	C_Timer.After(answerLimitSeconds, function()
		if checkingAt[itemID] ~= startedAt then return end
		checkingAt[itemID] = nil
		changedAction(itemID)
		-- What waited behind it.
		if not InCombatLockdown() then Planner.SendQueuedSearches() end
	end)
	dirtyItems[itemID] = true
end

-- The next row after this one that needs a post or cancel, from the top again; nil when it is the only one.
local function nextActionRow(view, row)
	local actionRows = view.actionRows
	local nextRow = actionRows[(row.actionIndex or 0) + 1] or actionRows[1]
	if nextRow == row then return nil end
	return nextRow
end

-- itemID: a row's Action button (a post or a cancel, also a post on a first row); nil: the main button's row. shown: what
-- the row showed at the click ({ action, price, count, cancelled auction id }); a row that changed since does nothing
-- and redraws.
function Planner.DoSellingNext(itemID, shown)
	if Planner.SellingBlocker() then return end
	local view = Planner.SellingRows()
	local row = view.target
	if itemID then
		row = nil
		for _, candidate in ipairs(view.rows) do
			if candidate.itemID == itemID and candidate.rowAction then row = candidate end
		end
	end
	if row and row.rowAction == "check" then
		Planner.CheckSellingItem(row.itemID)
		changedNow()
		return
	end
	-- A disenchant is the secure button's own click (Planner.CreateDisenchantButton), never this one. Set price is the
	-- tab's: it opens the price field.
	if not row or row.rowAction == "price" or (not itemID and row.nextKind == "disenchant") or (row.rowAction == "post" and row.postCount == 0) then return end
	if shown and (shown[1] ~= row.rowAction or (row.rowAction == "post" and (shown[2] ~= row.postPrice or shown[3] ~= row.postCount))
		or (row.rowAction == "cancel" and shown[4] ~= row.cancelAuction.auctionID)) then
		changedNow()
		return
	end
	if row.rowAction == "post" then
		local location = Planner.ItemBagLocation(row.itemID, row.copyName)
		if not location then return end
		local duration, count, isQueued = FikaPlannerDB.settings.sellingPostDuration, row.postCount, not isAuctionReady()
		-- Before the call: AH can turn it down inside it.
		local needsConfirmation
		if not row.isCommodity then
			-- Gear: a count above 1 makes that many auctions, at most what the AH says it can take from the bags.
			local isRead, available = pcall(C_AuctionHouse.GetAvailablePostCount, location)
			if isRead and type(available) == "number" and available > 0 then count = math.min(count, available) end
		end
		markPending(row.itemID, "post", count, row, isQueued, nil, row.isCommodity and 1 or count)
		if row.isCommodity then
			needsConfirmation = C_AuctionHouse.PostCommodity(location, duration, count, row.postPrice)
		else
			needsConfirmation = C_AuctionHouse.PostItem(location, duration, count, nil, row.postPrice)
		end
		-- The game posts nothing until its own warning is confirmed.
		if needsConfirmation and pendingByItem[row.itemID] then
			pendingByItem[row.itemID] = nil
			markFailed(row.itemID)
			sellEnded()
			changedNow()
			return
		end
	else
		local auctionID = row.cancelAuction.auctionID
		if C_AuctionHouse.CanCancelAuction and not C_AuctionHouse.CanCancelAuction(auctionID) then
			dropCancelled(auctionID)
			queryOwned()
			changedNow()
			return
		end
		markPending(row.itemID, "cancel", row.cancelAuction.count, row, not isAuctionReady(), auctionID)
		C_AuctionHouse.CancelAuction(auctionID)
	end
	-- The main button goes on with the next row that needs one; a row's own button leaves the pick.
	if not itemID then
		local nextRow = nextActionRow(view, row)
		pickRow(nextRow and nextRow.itemID or nil)
	end
	changedNow()
end

-- The Skip button: the main button moves on to the next row that needs one, nothing is sent.
function Planner.SellingSkip()
	local view = Planner.SellingRows()
	if not view.target then return end
	local nextRow = nextActionRow(view, view.target)
	if nextRow then pickRow(nextRow.itemID) end
	changedNow()
end

-- A cancel of one of your auctions from the picked item's list.
function Planner.SellingCancelAuction(itemID, auctionID)
	if Planner.SellingBlocker() then return end
	if C_AuctionHouse.CanCancelAuction and not C_AuctionHouse.CanCancelAuction(auctionID) then
		dropCancelled(auctionID)
		queryOwned()
		changedNow()
		return
	end
	local view = Planner.SellingRows()
	local count, itemRow = 1, nil
	for _, row in ipairs(view.rows) do
		if row.itemID == itemID then itemRow = row end
		for _, auction in ipairs(row.itemID == itemID and row.auctions or {}) do
			if auction.auctionID == auctionID then count = auction.count end
		end
	end
	markPending(itemID, "cancel", count, itemRow, not isAuctionReady(), auctionID)
	C_AuctionHouse.CancelAuction(auctionID)
	changedNow()
end

-- AUCTION_HOUSE_THROTTLED_SYSTEM_READY: a list read that waited for AH goes now.
function Planner.SellingAuctionReady()
	if isOwnedQueryDue then queryOwned() end
end
-- Why a post or cancel cannot go now, nil when it can. AH busy with a search is no reason: the game holds the post
-- until AH is ready, so the buttons do not blink with every search. It holds only one: the next waits for AH's answer.
function Planner.SellingBlocker()
	return Planner.PostBlocker()
end

-- Why the button cannot do a row's Next now: a disenchant only waits for combat to end, anywhere; a post or cancel
-- needs AH (Planner.SellingBlocker).
function Planner.SellingActionBlocker(row)
	if row.nextKind == "disenchant" then return InCombatLockdown() and "Not in combat" or nil end
	return Planner.SellingBlocker()
end

----------------------------------------------------------------------------------------------------
-- The Disenchant button: a secure spell button over a footer button
----------------------------------------------------------------------------------------------------
-- Disenchant is protected: a secure button (type spell, Disenchant, the item's bag and slot) lies over the footer's
-- button and passes it the hover and press. One item per click. Before the click it checks the slot still holds the
-- item; else the click does nothing. Never in combat: combat start moves it away (FikaPlanner.lua).
function Planner.CreateDisenchantButton(overButton)
	local secure = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
	secure:RegisterForClicks("AnyUp", "AnyDown")
	secure:Hide()
	Planner.secureButtons[secure] = overButton
	for _, scriptName in ipairs({ "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp" }) do
		secure:SetScript(scriptName, function()
			local script = overButton:GetScript(scriptName)
			if script then script(overButton) end
		end)
	end
	secure:SetScript("PreClick", function(self)
		if InCombatLockdown() then return end
		local bag, slot = self:GetAttribute("target-bag"), self:GetAttribute("target-slot")
		if not (bag and slot and self.itemID and C_Container.GetContainerItemID(bag, slot) == self.itemID) then self:SetAttribute("type", nil) end
	end)
	return secure
end

-- Aims the button at the row's item in the bags (row nil: no disenchant, the button hides). Out of combat only; the
-- footers call it on every draw, so a new bags version moves it to the item's new slot.
function Planner.SetDisenchantTarget(secure, row)
	if InCombatLockdown() then return end
	local bag, slot
	if row then bag, slot = Planner.ItemBagSlot(row.itemID) end
	local itemID = bag and row.itemID or nil
	-- Aimed already (a click's slot check may have cleared its type since).
	if secure.itemID == itemID and secure:GetAttribute("type") == (bag and "spell" or nil) and secure:GetAttribute("target-bag") == bag
		and secure:GetAttribute("target-slot") == slot and secure:IsShown() == (bag ~= nil) then
		return
	end
	secure.itemID = itemID
	secure:SetAttribute("type", bag and "spell" or nil)
	secure:SetAttribute("spell", bag and disenchantSpellID or nil)
	secure:SetAttribute("target-bag", bag)
	secure:SetAttribute("target-slot", slot)
	secure:ClearAllPoints()
	secure:SetParent(bag and Planner.secureButtons[secure] or UIParent)
	if bag then secure:SetAllPoints() end
	secure:SetShown(bag ~= nil)
end

-- A row click picks it: the button acts on it next. One not checked this visit is searched now, so it never waits for
-- the pass. The caller redraws the view at once.
function Planner.SellingPick(itemID)
	pickRow(itemID)
	if not Planner.isAuctionHouseOpen or InCombatLockdown() or Planner.IsAuctionBusy() then return end
	for _, row in ipairs(Planner.SellingRows().rows) do
		if row.itemID == itemID and not row.isPending and not row.check and (row.postable > 0 or row.ahCount > 0) then
			Planner.CheckSellingItem(itemID)
		end
	end
end

-- Whether the item has a row now: a craft your Professions plan keeps whole is tracked but has none.
function Planner.SellingHasRow(itemID)
	for _, row in ipairs(Planner.SellingRows().rows) do
		if row.itemID == itemID then return true end
	end
	return false
end

-- Why AH loses money on an item (row.worth with isLoss): "Disenchant pays 0.17g more each than posting again" (red),
-- or "Posting again loses 0.05g each in deposits" when nothing else takes it, then "Sold in 0 of 3 posts".
local wayNames = { ah = "AH", de = "Disenchant", vendor = "Vendor" }
function Planner.SellingWorthLines(worth)
	local lines = {}
	if worth.bestGain then
		lines[1] = Style.Colorize("redHi", wayNames[worth.best] .. " pays " .. Style.GoldText(worth.bestGain, "plain") .. " more each than posting again")
	elseif worth.ah and worth.ah < 0 then
		lines[1] = Style.Colorize("redHi", "Posting again loses " .. Style.GoldText(-worth.ah, "plain") .. " each in deposits")
	end
	lines[#lines + 1] = "Sold in " .. worth.soldPosts .. " of " .. worth.posts .. " posts"
	return lines
end

-- A post's receipt for its button's hover: what you get after the cut, the deposit, and a warning when a vendor pays
-- more or the price is the never-listed guess.
-- What a post of the row brings after the AH cut, and its deposit (nil away from AH or without an answer). The deposit
-- is kept on the row per duration and count: the table reads it on every draw.
function Planner.SellingPostMoney(row)
	if not row.postPrice or row.postCount == 0 then return nil, nil end
	local net = math.floor(row.postPrice * row.postCount * (1 - Planner.auctionCut))
	local duration = FikaPlannerDB.settings.sellingPostDuration
	local depositKey = duration .. ":" .. row.postCount
	if row.depositKey ~= depositKey then
		local deposit
		if Planner.isAuctionHouseOpen and row.isCommodity and C_AuctionHouse.CalculateCommodityDeposit then
			deposit = C_AuctionHouse.CalculateCommodityDeposit(row.itemID, duration, row.postCount)
		elseif Planner.isAuctionHouseOpen and C_AuctionHouse.CalculateItemDeposit then
			local location = Planner.ItemBagLocation(row.itemID, row.copyName)
			deposit = location and C_AuctionHouse.CalculateItemDeposit(location, duration, row.postCount)
		end
		-- No answer (a locked bag slot): asked again next draw.
		row.depositKey, row.deposit = deposit and depositKey or nil, deposit
	end
	return net, row.deposit
end

function Planner.SellingPostReceipt(row)
	local lines = {}
	local net, deposit = Planner.SellingPostMoney(row)
	lines[#lines + 1] = "You get " .. Style.GoldText(net, "plain") .. " after the 5% cut"
	if deposit and deposit > 0 then lines[#lines + 1] = "Deposit " .. Style.GoldText(deposit, "plain") .. ", back when it sells" end
	if row.worth and row.worth.isLoss then
		for _, line in ipairs(Planner.SellingWorthLines(row.worth)) do lines[#lines + 1] = line end
	elseif row.isUnderVendor then
		lines[#lines + 1] = Style.Colorize("redHi", "A vendor pays more: " .. Style.GoldText(vendorSellPrice(row.itemID) * row.postCount, "plain"))
	end
	if row.isGuessPrice then lines[#lines + 1] = Style.Colorize("amber", "No AH price yet: its cost plus half") end
	if row.kind == "first" and row.postPrice <= (row.lowest or row.postPrice) then lines[#lines + 1] = "Yours stays first." end
	return table.concat(lines, "\n")
end



----------------------------------------------------------------------------------------------------
-- The notice while you craft: an item is not first any more
----------------------------------------------------------------------------------------------------
-- One slim line: the item's icon, name, chip and its row's button. Items that stop being first while it shows join it
-- (their icons stack, "+2"); the button acts on the first, then the next. After a while it gets small, until every item is
-- first again. The sound plays at most once a minute.
local noticeSeconds, noticeSoundGapSeconds, noticeIconSize = 10, 60, 28
local noticeSound = "Interface\\AddOns\\FikaPlanner\\media\\sell-notice.ogg"
local notice
local noticeItemIDs, lastNoticeSoundAt = {}, nil

local function leaveNotice()
	noticeItemIDs = {}
	if notice then notice:Dismiss() end
end

-- The row of each item in the notice, from the view; items done or first again leave it.
local function noticeRows()
	local byItem = {}
	for _, row in ipairs(Planner.SellingRows().rows) do byItem[row.itemID] = row end
	local rows, kept = {}, {}
	for _, itemID in ipairs(noticeItemIDs) do
		local row = byItem[itemID]
		if row and row.kind ~= "first" and (row.nextKind == "post" or row.nextKind == "cancel") then
			rows[#rows + 1] = row
			kept[#kept + 1] = itemID
		end
	end
	noticeItemIDs = kept
	return rows
end

-- One retry timer while the first item's name is not loaded yet, at most 5 tries.
local isNameRetryPending, nameTries = false, 0

-- Fills the notice; false when there is nothing to show yet.
local fillNotice, presentNotice, showBriefly
local function retryWhenNamed(itemID)
	Planner.RequestItemData(itemID)
	notice:Hide()
	if isNameRetryPending or nameTries >= 5 then return end
	isNameRetryPending, nameTries = true, nameTries + 1
	C_Timer.After(1, function()
		isNameRetryPending = false
		if #noticeItemIDs > 0 and not InCombatLockdown() and fillNotice() and not notice.isSmall then presentNotice() end
	end)
end

function fillNotice()
	local rows = noticeRows()
	local row = rows[1]
	if not row then
		leaveNotice()
		return false
	end
	notice:SetBarPicture(C_Item.GetItemIconByID(row.itemID))
	local name = row.copyName or C_Item.GetItemInfo(row.itemID) or row.name
	if not name or name == "" then
		retryWhenNamed(row.itemID)
		return false
	end
	nameTries = 0
	local x = 10
	for index, icon in ipairs(notice.icons) do
		local item = rows[index]
		icon:SetShown(item ~= nil and index <= 3)
		if item and index <= 3 then
			icon:ClearAllPoints()
			icon:SetPoint("LEFT", notice, "LEFT", x, 0)
			icon:SetFrameLevel(notice:GetFrameLevel() + 5 - index)
			icon:SetIcon(C_Item.GetItemIconByID(item.itemID), item.quality)
			x = x + (index == math.min(#rows, 3) and noticeIconSize or 14)
		end
	end
	x = x + 10
	notice.name:SetText(name)
	local qualityColor = row.quality and ITEM_QUALITY_COLORS[row.quality]
	if qualityColor then notice.name:SetTextColor(qualityColor.r, qualityColor.g, qualityColor.b) else Style.SetTextColor(notice.name, "text") end
	notice.name:ClearAllPoints()
	notice.name:SetPoint("LEFT", notice, "LEFT", x, 0)
	x = x + notice.name:GetStringWidth() + 8
	notice.more:SetShown(#rows > 1)
	if #rows > 1 then
		notice.more:SetText("+" .. (#rows - 1))
		notice.more:ClearAllPoints()
		notice.more:SetPoint("LEFT", notice, "LEFT", x, 0)
		x = x + notice.more:GetStringWidth() + 8
	end
	notice.chip:Set(row.chipKind, row.chipText)
	notice.chip:ClearAllPoints()
	notice.chip:SetPoint("LEFT", notice, "LEFT", x, 0)
	x = x + notice.chip:GetWidth() + 8
	if row.rowAction == "post" then notice.action:SetLabel("Post " .. row.postCount, Style.GoldText(row.postPrice)) else notice.action:SetLabel("Cancel") end
	-- The click does what the button shows, or nothing: the row can change under it (Override post count, a new price).
	notice.action.shown = { row.rowAction, row.postPrice, row.postCount, row.cancelAuction and row.cancelAuction.auctionID }
	notice.action.itemID = row.itemID
	notice.action:SetEnabled(not InCombatLockdown() and Planner.SellingBlocker() == nil)
	notice.action:ClearAllPoints()
	notice.action:SetPoint("LEFT", notice, "LEFT", x, 0)
	notice:SetWidth(x + notice.action:GetWidth() + 16 + notice.minus:GetWidth() + 4 + notice.close:GetWidth() + 8)
	return Style.HasText(notice.name)
end

local function createNotice()
	notice = CreateFrame("Button", "ForeverPlannerSellingNotice", UIParent)
	notice:SetFrameStrata("DIALOG")
	notice:SetHeight(44)
	notice:Hide()
	Fika.AddNotice(notice)
	Fika.AddToBar(notice, "Selling", function() if fillNotice() then showBriefly() end end, function() noticeItemIDs = {} end)
	notice.close:ClearAllPoints()
	notice.close:SetPoint("RIGHT", -8, 0)
	Style.Notice(notice)
	notice.icons = {}
	for index = 1, 3 do notice.icons[index] = Style.Icon(notice, noticeIconSize) end
	notice.name = Style.Text(notice, Style.size.body, "text")
	notice.more = Style.Text(notice, Style.size.body, "textDim")
	notice.chip = Style.Chip(notice)
	notice.action = Style.Button(notice, "", "secondary", function(self)
		-- The click itself can fill the notice with the next item already.
		local itemID = self.itemID
		Planner.DoSellingNext(itemID, self.shown)
		for index, waitingID in ipairs(noticeItemIDs) do
			if waitingID == itemID then table.remove(noticeItemIDs, index) break end
		end
		fillNotice()
	end, nil, 28)
	Style.SetTooltip(notice.action, function(self)
		local blocker = InCombatLockdown() and "Not in combat" or Planner.SellingBlocker()
		if blocker then return Style.ButtonText(self), blocker end
	end)
	notice:SetScript("OnClick", function(self) self:MakeSmall() end)
	notice:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		Planner.SetItemTooltip(self.action.itemID)
		GameTooltip:Show()
	end)
	notice:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Planner.SearchItemOnRightClick(notice, function(self) return self.action.itemID end)
end

-- A post or cancel ended: the button of the next item is on again. Small, it goes with its last item.
function refreshNotice()
	if notice and (notice:IsShown() or notice.isSmall) and not InCombatLockdown() then fillNotice() end
end

local function showNotice(row)
	if not notice then createNotice() end
	for _, itemID in ipairs(noticeItemIDs) do
		if itemID == row.itemID then return end
	end
	noticeItemIDs[#noticeItemIDs + 1] = row.itemID
	nameTries = 0
	if fillNotice() then presentNotice() end
end

-- Open until 10 s after the last item joined or the click on its button in the bar.
function showBriefly()
	notice:Show()
	local shownAt = GetTime()
	notice.shownAt = shownAt
	C_Timer.After(noticeSeconds, function()
		if notice.shownAt == shownAt and notice:IsShown() then notice:MakeSmall() end
	end)
end

function presentNotice()
	showBriefly()
	local shownAt = notice.shownAt
	if not lastNoticeSoundAt or shownAt - lastNoticeSoundAt >= noticeSoundGapSeconds then
		lastNoticeSoundAt = shownAt
		PlaySoundFile(noticeSound, "SFX")
	end
end

----------------------------------------------------------------------------------------------------
-- Events
----------------------------------------------------------------------------------------------------
-- A search answer for a tracked item: its listings in the AH's order.
local function readListings(itemID, itemKey)
	local isOwnKey = itemKey == nil or (itemKey.itemLevel or 0) == 0
	local isCommodity = itemKey == nil
	local listings, copyName = {}, suffixCopy(itemID)
	if isCommodity then
		local isCounted, count = pcall(C_AuctionHouse.GetNumCommoditySearchResults, itemID)
		for index = 1, math.min(isCounted and count or 0, maxListings) do
			local result = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, index)
			if result then listings[#listings + 1] = { price = result.unitPrice, count = result.quantity, isOwn = result.containsOwnerItem } end
		end
	else
		-- Gear's answer holds every random suffix: a suffix copy reads only listings of its own name.
		local isCounted, count = pcall(C_AuctionHouse.GetNumItemSearchResults, itemKey)
		for index = 1, isCounted and count or 0 do
			local result = C_AuctionHouse.GetItemSearchResultInfo(itemKey, index)
			-- Bid-only auctions have no buyout; they are not in line.
			if result and result.buyoutAmount and (not copyName or Planner.LinkName(result.itemLink) == copyName) then
				listings[#listings + 1] = { price = result.buyoutAmount, count = result.quantity, isOwn = result.containsOwnerItem, place = index }
			end
		end
		-- With every listing here the order they came in does not matter: thrown away, the row would stay on Check.
		if C_AuctionHouse.HasFullItemSearchResults(itemKey) then
			table.sort(listings, function(left, right)
				if left.price ~= right.price then return left.price < right.price end
				return left.place < right.place
			end)
		end
	end
	-- Another search (Blizzard's list sorted by highest buyout) answers in its own order: only a line cheapest first is
	-- read, else the lowest and your place would be wrong. The checks' own search comes soon.
	for index = 2, #listings do
		if listings[index].price < listings[index - 1].price then return end
	end
	for index = #listings, maxListings + 1, -1 do listings[index] = nil end
	-- A click asked for it: drawn now, without the 2 s price wait.
	if checkingAt[itemID] then
		checkingAt[itemID] = nil
		changedAction(itemID)
	end
	-- The same line as last time in this visit: only its age changes, and nothing is redrawn for it.
	local signatureParts = {}
	for _, listing in ipairs(listings) do signatureParts[#signatureParts + 1] = listing.price .. "x" .. listing.count .. (listing.isOwn and "y" or "") end
	local signature, previous = table.concat(signatureParts, ","), checks[itemID]
	if previous and previous.signature == signature and previous.visit == visit and previous.copyName == copyName and not pendingByItem[itemID] then
		previous.at, previous.visit = time(), visit
		noteAnswer(itemID, false, isOwnKey)
		return
	end
	-- The row's price or status changed: the lowest price or where your first listing is. Not for your own post or
	-- cancel: its row shows Posted.
	local ownPlace, ownPrice = 0, 0
	for index, listing in ipairs(listings) do
		if listing.isOwn then
			ownPlace, ownPrice = index, listing.price
			break
		end
	end
	-- A commodity has no place in line, only the lowest price and yours.
	local lineKey = (listings[1] and listings[1].price or 0) .. ":" .. ownPrice .. ":" .. (isCommodity and 0 or ownPlace)
	local isChanged = previous ~= nil and previous.visit == visit and previous.lineKey ~= lineKey and not pendingByItem[itemID]
	checks[itemID] = { listings = listings, at = time(), isCommodity = isCommodity, signature = signature, visit = visit, lineKey = lineKey, copyName = copyName }
	noteAnswer(itemID, isChanged, isOwnKey)
	local pending = pendingByItem[itemID]
	if pending and pending.isDone then
		pending.needsListing = false
		settlePending(itemID)
	end
	-- Yours first is the first listing (a commodity's lowest price holds yours); the whole row only when that ends.
	local wasFirst, isFirst = lastKinds[itemID] == "first", listings[1] ~= nil and listings[1].isOwn
	lastKinds[itemID] = isFirst and "first" or "other"
	-- First: the notice reads the new view.
	changedItem(itemID)
	if tContains(noticeItemIDs, itemID) then refreshNotice() end
	if wasFirst and not isFirst and Planner.OpenProfessionSkillLine() and not InCombatLockdown() then
		local row = rowState(itemID, Planner.CountBagItems()[itemID] or 0, Planner.CountBoundBagItems()[itemID] or 0, sourceOf(itemID))
		if row.kind and row.kind ~= "first" and not row.isAheadCancel then showNotice(row) end
	end
end

-- An empty answer while there are listings: Auction.lua searches again, so it is not read.
local function isMissingAnswer(itemKey, isCommodity)
	local auctionHouse = C_AuctionHouse
	if not auctionHouse.HasSearchResults(itemKey) then return true end
	if isCommodity then
		return not auctionHouse.HasFullCommoditySearchResults(itemKey.itemID) and auctionHouse.GetCommoditySearchResultsQuantity(itemKey.itemID) == 0
	end
	return not auctionHouse.HasFullItemSearchResults(itemKey) and auctionHouse.GetItemSearchResultsQuantity(itemKey) == 0
end

-- An answer for a Selling item is read, also when another search (Auctionator's) asked for it.
-- A craft, a catch, a consumable your plan does not keep, or any item of the last Selling view (a bag item with a sell
-- tag, one at AH). History.lua notes the deposit of every post of one.
local function isTracked(itemID)
	return viewCache.rowItems ~= nil and viewCache.rowItems[itemID] ~= nil or isSellingItem(itemID)
end
Planner.SellingIsTracked = isTracked

-- A removed character's auctions.
function Planner.ForgetAuctions(guid)
	for auctionID, auction in pairs(saved().auctions) do
		if auction[5] == guid then saved().auctions[auctionID] = nil end
	end
	for auctionID, auction in pairs(FikaPlannerDB.auctionResults and FikaPlannerDB.auctionResults.open or {}) do
		if auction[3] == guid then FikaPlannerDB.auctionResults.open[auctionID] = nil end
	end
end

local function readOwned()
	local byItem, auctions, listed, guid = {}, {}, {}, UnitGUID("player")
	-- The saved list holds every character's auctions: only this one's are read again.
	for auctionID, auction in pairs(saved().auctions) do
		if auction[5] and auction[5] ~= guid then auctions[auctionID] = auction end
	end
	for index = 1, C_AuctionHouse.GetNumOwnedAuctions() do
		local info = C_AuctionHouse.GetOwnedAuctionInfo(index)
		local itemID = info and info.itemKey and info.itemKey.itemID
		if cancelledIDs[info.auctionID] then
			itemID = nil
		elseif itemID and info.status == soldStatus then
			noteSold(info.auctionID, itemID, (info.buyoutAmount or info.bidAmount or 0) * info.quantity, info.quantity, Planner.LinkName(info.itemLink))
		elseif itemID and (info.buyoutAmount or info.bidAmount) then
			-- A bid-only auction (posted in Blizzard's frame) is listed too: its price is its bid.
			local price = info.buyoutAmount or info.bidAmount
			local endsAt = info.timeLeftSeconds and (time() + info.timeLeftSeconds) or nil
			byItem[itemID] = byItem[itemID] or {}
			local name = Planner.LinkName(info.itemLink)
			table.insert(byItem[itemID], { auctionID = info.auctionID, price = price, count = info.quantity, endsAt = endsAt, timeLeft = info.timeLeft, name = name, link = info.itemLink })
			auctions[info.auctionID] = { itemID, price, info.quantity, endsAt, guid, name, info.itemLink }
		end
		if itemID and info.status ~= soldStatus then listed[#listed + 1] = info end
	end
	Planner.ReadOwnedAuctionResults(listed)
	for _, list in pairs(byItem) do table.sort(list, function(first, second) return first.price < second.price end) end
	ownedByItem = byItem
	saved().auctions = auctions
	for itemID, pending in pairs(pendingByItem) do
		if pending.isDone then
			pending.needsOwned = false
			settlePending(itemID)
		end
	end
	listedChanged()
end

-- Override post count: every item posts the same count per click until AH closes (overridePostOf).
function Planner.SellingPostOverride()
	local settings = FikaPlannerDB.settings
	return isPostOverride and Planner.isAuctionHouseOpen, settings.sellingOverrideEach, settings.sellingOverrideStackable
end

-- A row the override gives a post (or takes it from) changes group once, at the player's own click.
local function overrideChanged()
	frozenOrder, frozenGroup = nil, {}
	changedNow()
end

function Planner.SetSellingPostOverride(isOn)
	isPostOverride = isOn and Planner.isAuctionHouseOpen or false
	overrideChanged()
end

-- The table holds its rows while the mouse is over it; let go, it takes the new order once.
function Planner.SetSellingListHeld(isHeld)
	if isHeld == isListHeld then return end
	isListHeld = isHeld
	if not isHeld and isHeldBehind then
		isHeldBehind = false
		changed()
	end
end

-- kind: "each" or "stackable"; count from 1 to 9999.
function Planner.SetSellingOverrideCount(kind, count)
	FikaPlannerDB.settings[kind == "each" and "sellingOverrideEach" or "sellingOverrideStackable"] = math.max(1, math.min(9999, math.floor(count)))
	overrideChanged()
end

-- From the main event frame (FikaPlanner.lua): the AH opening, search answers, your auctions, posts and cancels,
-- the sold and expired notices, and the inbox.
function Planner.HandleSellingEvent(event, ...)
	if event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
		-- After the main frame set Planner.isAuctionHouseOpen.
		if ... == Enum.PlayerInteractionType.Auctioneer then
			frozenOrder, frozenGroup, visit, isPostOverride = nil, {}, visit + 1, false
			ownPrices, ownCounts, checkingAt = {}, {}, {}
		end
	elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
		if ... == Enum.PlayerInteractionType.Auctioneer then isPostOverride = false end
	elseif event == "AUCTION_HOUSE_CLOSED" then
		leaveNotice()
		ownedByItem, pendingByItem, failedByItem, postedByItem, frozenOrder, isOwnedQueryDue = nil, {}, {}, {}, nil, false
		cancelledIDs, ownPrices, ownCounts, checkingAt = {}, {}, {}, {}
		isPostOverride, isListHeld, isHeldBehind = false, false, false
		frozenGroup = {}
		isLoopRunning, loopGeneration = false, loopGeneration + 1
		pass, nextPassAt, Planner.sellingChangedAt, Planner.isAuctionatorSearching = nil, 0, {}, nil
		Planner.ResetAuctionWatch()
		setStatus(nil)
		Planner.ShareAuctionResults()
		Planner.SharePrices()
		Planner.ShareFavorites()
	elseif event == "MAIL_INBOX_UPDATE" then
		-- A burst of updates while mail is taken: one read after it.
		if not isInboxReadPending and #saved().sold > 0 then
			isInboxReadPending = true
			C_Timer.After(0.5, settleFromInbox)
		end
	elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
		local itemID = ...
		local isWatched = itemID and pass and pass.items[itemID]
		if itemID and (isTracked(itemID) or isWatched) and not isMissingAnswer(C_AuctionHouse.MakeItemKey(itemID), true) then
			-- A shopping list item only counts for the pass: Auction.lua reads its price.
			if isTracked(itemID) then readListings(itemID, nil) else noteAnswer(itemID, false, true) end
		end
	elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
		local itemKey = ...
		local isWatched = itemKey and pass and pass.items[itemKey.itemID]
		if itemKey and (itemKey.itemSuffix or 0) == 0 and (isTracked(itemKey.itemID) or isWatched) and not isMissingAnswer(itemKey, false) then
			if isTracked(itemKey.itemID) then readListings(itemKey.itemID, itemKey) else noteAnswer(itemKey.itemID, false, true) end
		end
	elseif event == "OWNED_AUCTIONS_UPDATED" then
		if Planner.isAuctionHouseOpen then readOwned() end
	elseif event == "AUCTION_HOUSE_AUCTION_CREATED" or event == "AUCTION_CANCELED" then
		if event == "AUCTION_CANCELED" then
			local auctionID = ...
			local auction = auctionID and saved().auctions[auctionID]
			Planner.NoteAuctionCancel(auctionID, auction and auction[1] or Planner.OpenAuctionItem(auctionID))
		end
		-- AH took it: the button says Posted, the row changes when your list and the item's line are read again (settlePending).
		-- A cancel is matched by its auction: one cancelled in Blizzard's own list frees no row here. A post is the
		-- oldest one waiting; a gear post of several counts its auctions by AUCTION_MULTISELL_UPDATE.
		if event == "AUCTION_CANCELED" then
			local cancelledID, isOwnCancel = ..., false
			for itemID, pending in pairs(pendingByItem) do
				if pending.kind == "cancel" and not pending.isDone and pending.auctionID == cancelledID then
					isOwnCancel = true
					markDone(itemID, pending)
				end
			end
			if cancelledID then dropCancelled(cancelledID) end
			if not isOwnCancel then queryOwned() end
		else
			local itemID, pending = waitingPost()
			if pending and not pending.isMultisell then
				pending.created = pending.created + 1
				if pending.created >= pending.auctions then markDone(itemID, pending) else armTimeout(itemID, pending) end
			end
			-- Our own post reads the list when it is done (markDone).
			if next(pendingByItem) == nil then queryOwned() end
		end
	elseif event == "AUCTION_MULTISELL_START" or event == "AUCTION_MULTISELL_UPDATE" then
		local itemID, pending = waitingPost()
		if pending then
			pending.isMultisell = true
			if event == "AUCTION_MULTISELL_UPDATE" then
				pending.created = math.max(pending.created, (...))
				if pending.created >= pending.auctions then markDone(itemID, pending) else armTimeout(itemID, pending) end
			end
		end
	elseif (event == "AUCTION_HOUSE_POST_ERROR" or event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" or event == "AUCTION_MULTISELL_FAILURE"
		or event == "AUCTION_HOUSE_SHOW_ERROR" and not Planner.IsPurchaseActive()) and isSellSending() then
		-- Never silent: the row whose post was turned down, or dropped while the game held it, says so for 10 s. A gear post
		-- that stopped after some auctions says how many went (Posted 2). A cancel turned down can be clicked again.
		for itemID, pending in pairs(pendingByItem) do
			-- A dropped message is a search's when the post went out already.
			local isEnded = not pending.isDone and (event ~= "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" or pending.isQueued)
			if isEnded and pending.created > 0 then
				markDone(itemID, pending)
			elseif isEnded and (pending.kind == "post" or event ~= "AUCTION_MULTISELL_FAILURE") then
				pendingByItem[itemID] = nil
				if pending.kind == "post" then markFailed(itemID) end
				sellEnded()
			end
		end
		-- Drawn now, without the 2 s price wait.
		version = version + 1
		Planner.RequestRefresh("sellingAction")
	elseif event == "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" then
		local kind, _, auctionID = ...
		local auctions = saved().auctions
		local auction = auctionID and auctions[auctionID]
		if auction and (kind == soldNotice or kind == expiredNotice) then
			if kind == soldNotice then noteSold(auctionID, auction[1], auction[2] * auction[3], auction[3], auction[6]) end
			auctions[auctionID] = nil
			if ownedByItem then queryOwned() end
			listedChanged()
		end
	end
end
