-- Cheap at AH (spec/consumables.md, Cheap at AH): a notice at AH when an item of the logged-in character's carry list is
-- 20% or more under AH usual (a poison the rogue crafts: under its craft cost). Its rows buy like the shopping list's:
-- Buy takes what is missing (one carry count when nothing is), the arrow opens the listings. The Consumables tab marks the same buys (Planner.AuctionDeal).

local _, Planner = ...
local Style = Planner.Style

-- 20% or more under AH usual, and 0.10g or more saved in all: a few copper off a food is no news.
local dealRatio, savedFloor = 0.8, 1000
local cardTop, cardPadding = 48, 12
local rowIconSize, rowMinHeight, nameLineHeight, countLineHeight = 32, 56, 19, 18
local buyWidth, totalMinWidth, columnGap = 96, 60, 8
-- More rows would run off the screen after a full scan; the rest show as these are bought or closed.
local maxRows = 8
-- At AH new prices come every few seconds: a look at most every 2 s, like the window's redraws there.
local checkGapSeconds = 2

local notice
-- This AH visit (Planner.auctionVisit) and when it started: only prices seen since then count. The price each item was
-- closed at (it shows again only when cheaper), the order items first showed in (rows never jump while you buy), when
-- it last looked, and whether a look waits (for the 2 s, the mouse or a Buy).
local visit, visitStartedAt = nil, math.huge
local closedAt, shownOrder, shownCount, lastCheckAt, isCheckWaiting, isCheckScheduling = {}, {}, 0, -math.huge, false, false
-- Auctionator's saved prices of the carry items this visit (its scans and searches, through the price log's hook in
-- Trends.lua): its key (the item id as text) to the item, and the item to when.
Planner.cheapSeenKeys = {}
local seenAt = {}
function Planner.NoteCheapSeen(itemID)
	seenAt[itemID] = time()
	-- A search in Auctionator's own tabs moves no planner price: this asks for a look. A scan's end does that for all.
	if not Planner.IsAuctionatorScanning() then Planner.RequestRefresh("cheapSeen") end
end

-- The buy count of a carry row: what is missing, or one carry count when it is full, to stock up while it is cheap.
function Planner.CheapBuyCount(have, need)
	return have < need and need - have or need
end

-- AH usual reads the item's price history, so each item keeps it until its own price, the price log or the day changes:
-- at AH other items' prices change every few seconds.
local usualCache = {}
local function usualFor(itemID, price)
	local key = price .. ":" .. date("%Y%m%d") .. ":" .. (Planner.priceLogVersion or 0)
	local cached = usualCache[itemID]
	if not (cached and cached.key == key) then
		cached = { key = key, usual = Planner.WatchUsualPrice(itemID) or false }
		usualCache[itemID] = cached
	end
	return cached.usual or nil
end

-- What count items cost now: walking this visit's listings when the planner searched the item (so one cheap listing
-- is not a deal for 20), else the lowest price times count. More than is listed costs the last price.
local function buyCost(itemID, count, price)
	local entry = Planner.BuyListings(itemID)
	if not (entry and entry.listings[1]) then return price * count end
	local left, cost, lastPrice = count, 0, price
	for _, listing in ipairs(entry.listings) do
		if left <= 0 then break end
		local taken = math.min(left, listing.count)
		cost, left, lastPrice = cost + taken * listing.price, left - taken, listing.price
	end
	return cost + math.max(0, left) * lastPrice
end

-- An AH buy of count items now against AH usual (Planner.WatchUsualPrice, the shopping list's), or for a poison the
-- logged-in character crafts against its craft cost (Planner.PoisonCraftCostEach): { total, unitPrice, comparedPrice,
-- comparedName ("AH usual" or "crafting"), percent, saved, checkedAt (the planner's own check, else nil) }. Nil unless
-- 20% or more under and 0.10g saved; nil when the planner's search found none for sale, and when a vendor sells it for no more.
function Planner.AuctionDeal(itemID, count)
	if not (itemID and count > 0) then return nil end
	local price, _, checkedAt, isNoneNow = Planner.ItemAuctionPrice(itemID)
	if not price or isNoneNow then return nil end
	local comparedPrice, comparedName = Planner.PoisonCraftCostEach(itemID), "crafting"
	if not comparedPrice then comparedPrice, comparedName = usualFor(itemID, price), "AH usual" end
	if not comparedPrice or comparedPrice <= 0 or price > comparedPrice * dealRatio then return nil end
	local vendorPrice = Planner.VendorPrice(itemID)
	if vendorPrice and vendorPrice > 0 and vendorPrice <= price then return nil end
	local total, comparedTotal = buyCost(itemID, count, price), comparedPrice * count
	if total > comparedTotal * dealRatio or comparedTotal - total < savedFloor then return nil end
	return { total = total, unitPrice = price, comparedPrice = comparedPrice, comparedName = comparedName, checkedAt = checkedAt,
		percent = math.floor((1 - total / comparedTotal) * 100 + 0.5), saved = comparedTotal - total }
end

-- The logged-in character's carry items that can be bought: { itemID, name, have, need, buy, fillState }. Camps are
-- built, not bought, so they never count. Kept until the bags, the plan, the level or the visit change: prices alone
-- change often at AH and never change these.
local carryCache = {}
local function carryItems()
	local key = Planner.bagsVersion .. ":" .. Planner.planVersion .. ":" .. UnitLevel("player")
	if carryCache.key == key then return carryCache.items end
	local items, seenKeys = {}, {}
	for _, carryRow in ipairs(Planner.CarryRowsNow()) do
		if not carryRow.camp and not carryRow.isBlocked and carryRow.need > 0 then
			local itemID = carryRow.pick.itemIDs[1]
			items[#items + 1] = { itemID = itemID, name = carryRow.pick.name, have = carryRow.have, need = carryRow.need,
				buy = Planner.CheapBuyCount(carryRow.have, carryRow.need), fillState = Planner.FillState(carryRow) }
			seenKeys[tostring(itemID)] = itemID
		end
	end
	carryCache.key, carryCache.items = key, items
	Planner.cheapSeenKeys = seenKeys
	return items
end

-- Those cheap at AH now, as shopping rows for the Buy button: the carry item with total and deal. isSeenOnly: only
-- prices seen this visit (the notice); the Consumables tab shows any price it has.
function Planner.CheapAtAuctionRows(isSeenOnly)
	local rows = {}
	if not Planner.isAuctionHouseOpen then return rows end
	for _, item in ipairs(carryItems()) do
		local deal = Planner.AuctionDeal(item.itemID, item.buy)
		if deal and isSeenOnly and math.max(seenAt[item.itemID] or 0, deal.checkedAt or 0) < visitStartedAt then deal = nil end
		if deal then
			rows[#rows + 1] = { itemID = item.itemID, name = item.name, have = item.have, need = item.need, buy = item.buy, total = deal.total,
				deal = deal, fillState = item.fillState, bagsVersion = Planner.bagsVersion }
		end
	end
	return rows
end

-- The rows the notice shows: not closed at this price or higher, in the order they first showed (the first ones by
-- the most gold saved).
local function noticeRows()
	local rows = {}
	for _, row in ipairs(Planner.CheapAtAuctionRows(true)) do
		if not (closedAt[row.itemID] and row.deal.unitPrice >= closedAt[row.itemID]) then rows[#rows + 1] = row end
	end
	table.sort(rows, function(left, right)
		local leftOrder, rightOrder = shownOrder[left.itemID], shownOrder[right.itemID]
		if leftOrder and rightOrder then return leftOrder < rightOrder end
		if leftOrder or rightOrder then return leftOrder ~= nil end
		if left.deal.saved ~= right.deal.saved then return left.deal.saved > right.deal.saved end
		return left.itemID < right.itemID
	end)
	for index = #rows, maxRows + 1, -1 do rows[index] = nil end
	return rows
end

local function closeNotice()
	for _, row in ipairs(notice.shownRows or {}) do closedAt[row.itemID] = row.deal.unitPrice end
	notice:Hide()
	-- The shopping lists share the open row: they draw it closed too.
	if Planner.OpenBuyItemID() and closedAt[Planner.OpenBuyItemID()] then
		Planner.CloseBuyListings()
		Planner.RefreshWindow()
	end
end

local function showIconTooltip(icon)
	local row = icon:GetParent().shoppingRow
	if not row then return end
	GameTooltip:SetOwner(icon, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(row.itemID)
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("AH " .. Style.GoldText(row.deal.unitPrice) .. " each, " .. row.deal.comparedName .. " " .. Style.GoldText(row.deal.comparedPrice), 1, 1, 1)
	GameTooltip:Show()
end

local function createRow()
	local row = CreateFrame("Frame", nil, notice.card)
	row.line = Style.Hairline(row, 0.06)
	row.line:SetPoint("TOPLEFT")
	row.line:SetPoint("TOPRIGHT")
	row.icon = Style.Icon(row, rowIconSize)
	row.icon:EnableMouse(true)
	row.icon:SetScript("OnEnter", showIconTooltip)
	row.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Planner.SearchItemOnRightClick(row.icon)
	row.name = Style.Wrap(Style.Text(row, Style.size.caption, "text"))
	row.count = Style.Text(row, Style.size.caption, "faint")
	row.total = Style.Text(row, Style.size.body, "text")
	row.total:SetJustifyH("RIGHT")
	row.percent = Style.Text(row, Style.size.caption, "green", true)
	row.percent:SetJustifyH("RIGHT")
	row.rowBuy = Planner.CreateRowBuy(row, buyWidth)
	row.close = Style.GlyphButton(row, "chevron", function(self) Planner.ToggleBuyListings(self.itemID) end)
	row.close.glyph:SetRotation(math.pi)
	Style.Border(row.close, "white", 0.16)
	row.listings = Planner.CreateBuyListings(row)
	return row
end

-- Fills and places one row from the top of the card's content; returns its height.
local function placeRow(row, shoppingRow, y, width)
	row.shoppingRow = shoppingRow
	row.icon.itemID = shoppingRow.itemID
	row.line:SetShown(y > 0)
	local _, _, quality = C_Item.GetItemInfo(shoppingRow.itemID)
	row.icon:SetIcon(C_Item.GetItemIconByID(shoppingRow.itemID), quality)
	local totalRight = width - buyWidth - columnGap
	local nameLeft = rowIconSize + 10
	-- A total of 100g or more is wider than the column: the name gives way, the number is never cut.
	row.total:SetText(Style.GoldText(shoppingRow.total))
	local totalWidth = math.max(totalMinWidth, math.ceil(row.total:GetStringWidth()))
	local nameWidth = totalRight - totalWidth - columnGap - nameLeft
	local name = Planner.ItemName(shoppingRow)
	local lines = Style.LineCount(notice.measure, name, nameWidth)
	local topHeight = math.max(rowMinHeight, lines * nameLineHeight + countLineHeight + 16)
	local middle = topHeight / 2
	row.name:SetText(name)
	row.name:SetWidth(nameWidth)
	row.name:SetHeight(lines * nameLineHeight)
	row.name:ClearAllPoints()
	row.name:SetPoint("TOPLEFT", nameLeft, -(middle - (lines * nameLineHeight + countLineHeight) / 2))
	row.count:SetText(shoppingRow.have .. "/" .. shoppingRow.need)
	Style.SetTextColor(row.count, ({ full = "green", short = "amber", low = "redHi" })[shoppingRow.fillState])
	row.count:ClearAllPoints()
	row.count:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, 0)
	row.icon:ClearAllPoints()
	row.icon:SetPoint("TOPLEFT", 0, -(middle - rowIconSize / 2))
	local isOpen = Planner.OpenBuyItemID() == shoppingRow.itemID
	row.rowBuy:SetShown(not isOpen)
	row.close:SetShown(isOpen)
	row.listings:SetShown(isOpen)
	local height, percent = topHeight, shoppingRow.deal.percent
	if isOpen then
		row.close.itemID = shoppingRow.itemID
		row.close:ClearAllPoints()
		row.close:SetPoint("RIGHT", row, "TOPLEFT", width, -middle)
		row.listings:ClearAllPoints()
		row.listings:SetPoint("TOPLEFT", 0, -topHeight)
		height = height + row.listings:Fill(shoppingRow, { width = width, eachRight = totalRight - totalMinWidth - columnGap, eachWidth = totalMinWidth,
			totalRight = totalRight, buyWidth = buyWidth })
		-- The amount line has its cost: the row keeps only the % for that amount.
		local amount, cost = row.listings.amount, row.listings.totalCost
		percent = amount and cost and amount > 0 and math.floor((1 - cost / (shoppingRow.deal.comparedPrice * amount)) * 100 + 0.5)
	else
		row.rowBuy:Fill(shoppingRow, buyWidth, true, shoppingRow.have < shoppingRow.need)
		row.rowBuy:ClearAllPoints()
		row.rowBuy:SetPoint("RIGHT", row, "TOPLEFT", width, -middle)
	end
	row.total:SetShown(not isOpen)
	row.total:ClearAllPoints()
	row.total:SetPoint("BOTTOMRIGHT", row, "TOPLEFT", totalRight, -middle + 1)
	row.percent:SetShown(percent ~= nil and percent > 0)
	row.percent:SetText("-" .. (percent or 0) .. "%")
	row.percent:ClearAllPoints()
	if isOpen then row.percent:SetPoint("RIGHT", row, "TOPLEFT", totalRight, -middle) else row.percent:SetPoint("TOPRIGHT", row, "TOPLEFT", totalRight, -middle - 1) end
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", cardPadding, -y)
	row:SetSize(width, height)
	row:Show()
	return height
end

local function createNotice()
	notice = CreateFrame("Frame", "ForeverPlannerCheapNotice", UIParent)
	notice:SetFrameStrata("DIALOG")
	notice:SetWidth(Style.noticeWidth)
	-- Under another notice it moves on its own; alone it moves the notice spot.
	Style.MakeMovable(notice, function(self)
		if not notice.isStacked then Planner.SaveNoticeSpot(self) end
	end)
	notice:Hide()
	notice:SetScript("OnShow", function() Planner.SetCheapNoticeWatchesBuy(true) end)
	notice:SetScript("OnHide", function() Planner.SetCheapNoticeWatchesBuy(false) end)
	Style.Notice(notice)
	notice.card = Style.Card(notice)
	notice.card:SetPoint("TOPLEFT", 16, -cardTop)
	notice.card:SetPoint("TOPRIGHT", -16, -cardTop)
	notice.title = Style.Text(notice, Style.size.body, "title", true)
	notice.title:SetPoint("TOPLEFT", 16, -16)
	notice.title:SetText("Cheap at AH")
	local closeButton = Style.GlyphButton(notice, "close", closeNotice)
	closeButton:SetPoint("TOPRIGHT", -8, -8)
	notice.measure = Style.Text(notice, Style.size.caption, "text")
	notice.measure:Hide()
	notice.rows = {}
end

local function draw(rows)
	notice.shownRows = rows
	local width = Style.noticeWidth - 32 - 2 * cardPadding
	local y = 0
	for index, shoppingRow in ipairs(rows) do
		notice.rows[index] = notice.rows[index] or createRow()
		y = y + placeRow(notice.rows[index], shoppingRow, y, width)
	end
	for index = #rows + 1, #notice.rows do notice.rows[index]:Hide() end
	notice.card:SetHeight(y)
	notice:SetHeight(cardTop + y + 16)
end

-- Under the refill or ready notice when one shows, else at the notice spot.
local function place()
	local above
	for _, name in ipairs({ "ForeverPlannerRefillToast", "ForeverPlannerReadyToast" }) do
		local frame = _G[name]
		if not above and frame and frame:IsShown() then above = frame end
	end
	notice.isStacked = above ~= nil
	notice:ClearAllPoints()
	if above then
		notice:SetScale(Style.NoticeScale())
		notice:SetPoint("TOP", above, "BOTTOM", 0, -8)
	else
		Planner.PlaceAtNoticeSpot(notice)
	end
end

-- While the mouse is on the notice or a Buy runs, the rows hold still: they change once both are over.
local function isHeld()
	local purchase = Planner.Purchase()
	return notice and notice:IsShown() and (notice:IsMouseOver() or (purchase ~= nil and purchase.state ~= "failed"))
end

-- After a burst of new prices, bags or plan at AH (ForeverPlanner.lua). Away from AH the visit ends: the notice hides and
-- what was closed shows again next time.
function Planner.CheckCheapAtAuction()
	if not Planner.isAuctionHouseOpen then
		if notice then notice:Hide() end
		return
	end
	if InCombatLockdown() then return end
	if visit ~= Planner.auctionVisit then
		-- A new visit: what was closed shows again, the mail may have brought items, and older prices no longer count.
		visit, visitStartedAt = Planner.auctionVisit, time() - 1
		closedAt, shownOrder, shownCount, carryCache.key = {}, {}, 0, nil
	end
	local now = GetTime()
	local isHolding = isHeld()
	-- Held, the shown rows still take new prices and the open listings' answers, but none comes or goes.
	if isHolding then Planner.RefreshCheapNotice() end
	local waitSeconds = isHolding and 1 or lastCheckAt + checkGapSeconds - now
	if waitSeconds > 0 then
		-- A test stub runs a timer inside the call that starts it: that call returns (isCheckScheduling). A test clock
		-- that stands still ends the waiting.
		if isCheckWaiting or isCheckScheduling then return end
		isCheckWaiting, isCheckScheduling = true, true
		C_Timer.After(waitSeconds, function()
			isCheckWaiting = false
			if GetTime() > now then Planner.CheckCheapAtAuction() end
		end)
		isCheckScheduling = false
		return
	end
	lastCheckAt = now
	local rows = noticeRows()
	if #rows == 0 then
		if notice then notice:Hide() end
		return
	end
	if not notice then createNotice() end
	local isNew = false
	for _, row in ipairs(rows) do
		if not shownOrder[row.itemID] then
			shownCount = shownCount + 1
			shownOrder[row.itemID], isNew = shownCount, true
		end
	end
	draw(rows)
	if not notice:IsShown() then
		place()
		notice:Show()
	end
	if isNew then PlaySound(SOUNDKIT.MAP_PING or 3175) end
end

-- A click in a row (the arrow, the stepper, a listing) and the window's redraws: the shown rows with what they show
-- now, none added or taken away (Planner.CheckCheapAtAuction does that, when the notice is not held). A row no longer
-- cheap keeps its last numbers until then.
function Planner.RefreshCheapNotice()
	if not (notice and notice:IsShown() and notice.shownRows) then return end
	local now = {}
	for _, row in ipairs(Planner.CheapAtAuctionRows(true)) do now[row.itemID] = row end
	local rows = {}
	for index, shown in ipairs(notice.shownRows) do rows[index] = now[shown.itemID] or shown end
	draw(rows)
end

-- The refill notice showed after this one (a buy changed the bags): this one moves under it.
function Planner.RestackCheapNotice()
	if notice and notice:IsShown() then place() end
end
