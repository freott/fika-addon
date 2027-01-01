-- The buy table of the Consumables tab (spec/consumables.md, Buy table): a click on "Buy 15 items" at AH scans every
-- short item in one bulk search, then this table stands in the icons' place and the same gold button buys one ticked row
-- per click. What each count costs is read item by item while the player buys, the next row first. AH starts a purchase
-- only inside a click. The purchase itself is in Auction.lua (isTicked).

local _, Planner = ...
local Style = Planner.Style

-- readSeconds: for an item AH never answers.
local scanSeconds, readSeconds, scanTickSeconds = 12, 30, 0.25
-- A click this soon after the table or Done came up was meant for the button before it.
local readySeconds, doneReadySeconds = 0.5, 1
-- Time to read a price that changed at the buy.
local newPriceSeconds = 1
local maxWidth, rowHeight, groupHeight, headHeight = 760, 30, 32, 62
-- The right edge of each number column from the row's right, and of the name.
local usualRight, totalRight, countRight, haveRight, nameRight = 104, 198, 292, 354, 416
local boughtAlpha = 0.65

-- The groups top to bottom. Only "normal" starts ticked; "none" has nothing to tick.
local groupOrder = { "dear", "vendor", "unknown", "normal", "none" }
local groupTitles = { dear = "Over 20% above usual", vendor = "Cheaper at a vendor", unknown = "No usual price yet", normal = "To buy", none = "None at AH" }

-- { phase ("scan" or "buy"), rows (the table's, top to bottom), itemIDs, startedAt, readingSince (when the
-- listings were asked), isReading, unanswered (items the bulk search still waits for), readyAt, shownItemID (the row the button names) }; nil while
-- the tab shows the icons.
local run

-- What a row is: see groupOrder.
local function rowKind(row)
	if not row.total then return "none" end
	if row.vendorTotal and row.vendorTotal < row.total then return "vendor" end
	-- From 3 earlier days of prices: today's spike alone never counts as the usual.
	if not Planner.ItemUsualPrice(row.itemID) then return "unknown" end
	return Planner.UsualTotalJumped(row.itemID, row.count, row.total) and "dear" or "normal"
end

-- A row's count with what it costs at AH usual and at a vendor.
local function setCount(row, count)
	row.count, row.usualTotal, row.vendorTotal = count, row.usualEach and row.usualEach * count, row.vendorEach and row.vendorEach * count
end

-- Whether AH gave the item's listings this visit, or none is listed.
local function isRead(itemID)
	return Planner.HasListingsThisVisit(itemID) or Planner.IsSoldOutAtAuction(itemID)
end

-- What AH asks for the row's count now. Unread: the lowest price for each, so the real total is that or more.
local function setPrice(row)
	local itemID = row.itemID
	local listed = not row.isUnread and Planner.ListedCount(itemID) or nil
	if listed and listed > 0 and listed < row.count then setCount(row, listed) end
	-- 0 listed: only your own.
	if listed == 0 or Planner.IsSoldOutAtAuction(itemID) then
		row.total = nil
	elseif row.isUnread then
		local lowest = Planner.ItemAuctionPrice(itemID)
		row.total = lowest and lowest * row.count
	else
		row.total = Planner.AuctionCost(itemID, row.count)
	end
	row.kind = rowKind(row)
end

-- The table's rows from the short shopping rows ({ itemID, name, have, buy }), with what AH asks now: { itemID, name,
-- have, count (no more than AH has), total, usualTotal, vendorTotal, kind, group (the kind it is shown under: a row never
-- moves), isTicked, isUnread (its listings are not read yet), dearerAt (when a read under the
-- player's eyes raised its price or cut its count) }, by group and then the highest total first.
function Planner.BuyTableRows(buyRows)
	local byKind, rows = {}, {}
	for _, buyRow in ipairs(buyRows) do
		if buyRow.buy > 0 then
			local itemID = buyRow.itemID
			local row = { itemID = itemID, name = buyRow.name, have = buyRow.have, usualEach = Planner.WatchUsualPrice(itemID), vendorEach = Planner.VendorPrice(itemID),
				isUnread = not isRead(itemID) or nil }
			setCount(row, buyRow.buy)
			setPrice(row)
			row.group, row.isTicked = row.kind, row.kind == "normal"
			byKind[row.kind] = byKind[row.kind] or {}
			table.insert(byKind[row.kind], row)
		end
	end
	for _, kind in ipairs(groupOrder) do
		local group = byKind[kind] or {}
		table.sort(group, function(left, right)
			if (left.total or 0) ~= (right.total or 0) then return (left.total or 0) > (right.total or 0) end
			return left.itemID < right.itemID
		end)
		for _, row in ipairs(group) do rows[#rows + 1] = row end
	end
	return rows
end

-- The row the next click buys: what is ticked under To buy first, then the other ticked ones from the top.
local function nextRow()
	local other
	for _, row in ipairs(run.rows) do
		if row.isTicked and not row.paid then
			if row.group == "normal" then return row end
			other = other or row
		end
	end
	return other
end

local function rowOf(itemID)
	for _, row in ipairs(run and run.rows or {}) do
		if row.itemID == itemID then return row end
	end
end

function Planner.IsBuyTableShown()
	return run ~= nil
end

----------------------------------------------------------------------------------------------------
-- The scan: one bulk search. Then the listings of what has another lowest price than the listings read before, one item
-- after another: the table shows once the first row to buy is read, the rest comes while the player buys.
----------------------------------------------------------------------------------------------------
local function unansweredCount()
	local count = 0
	for _, itemID in ipairs(run.itemIDs) do
		if not Planner.IsAnsweredSince(itemID, run.startedAt) then count = count + 1 end
	end
	return count
end

local function unreadCount()
	local count = 0
	for _, row in ipairs(run.rows) do
		if row.isUnread then count = count + 1 end
	end
	return count
end

-- In the order the button buys, before the searches the tab queued for the icons.
local function askListings()
	local itemIDs = {}
	for _, isToBuy in ipairs({ true, false }) do
		for _, row in ipairs(run.rows) do
			if row.isUnread and row.isTicked == isToBuy then itemIDs[#itemIDs + 1] = row.itemID end
		end
	end
	if itemIDs[1] then Planner.SearchLowestListings(itemIDs, true, false, true) end
end

-- Whether the row keeps its tick at its new price: a dearer one only under To buy, while it is still worth it there. Each
-- is compared, not the totals: the count can be smaller now.
local function keepsTick(row, totalBefore, countBefore)
	if not row.total then return false, true end
	local isDearer = row.total * countBefore > (totalBefore or 0) * row.count
	return not isDearer or row.group == "normal" and row.kind == "normal", isDearer
end

-- The row's listings came. It stays in its place.
local function readRow(row)
	local totalBefore, countBefore = row.total, row.count
	row.isUnread = nil
	setPrice(row)
	local isKept, isDearer = keepsTick(row, totalBefore, countBefore)
	row.isTicked = row.isTicked and isKept
	if run.phase == "buy" and (isDearer or row.count < countBefore) then row.dearerAt = GetTime() end
end

local redraw
local function readAnswers()
	local purchase, nextBefore, isChanged = Planner.Purchase(), nextRow(), false
	for _, row in ipairs(run.rows) do
		-- The quote of a buy on its way is newer.
		local isBuying = purchase and purchase.isTicked and purchase.itemID == row.itemID
		if row.isUnread and not isBuying and isRead(row.itemID) then
			readRow(row)
			isChanged = true
		end
	end
	-- The button goes on to another row: the click on its way was for the one before.
	if nextRow() ~= nextBefore then run.shownItemID, run.readyAt = nil, GetTime() + newPriceSeconds end
	return isChanged
end

local function checkScan()
	local now, unansweredBefore = GetTime(), run.unanswered
	local isTimeUp = now - run.startedAt >= scanSeconds
	if run.readingSince then
		readAnswers()
	else
		run.unanswered = unansweredCount()
		if run.unanswered == 0 or isTimeUp then
			run.rows, run.readingSince = Planner.BuyTableRows(run.buyRows), now
			askListings()
		end
	end
	local row = nextRow()
	if isTimeUp or run.readingSince and not (row and row.isUnread) then
		run.phase, run.readyAt, run.isReading = "buy", now + readySeconds, unreadCount() > 0
		redraw()
	elseif run.unanswered ~= unansweredBefore then
		redraw()
	end
end

-- A row not read by then keeps the lowest price for each: AH's own total is checked at every buy. Its search goes on as a
-- quiet one, so a next table's bulk search does not wait for it.
local function endReading()
	run.isReading = false
	Planner.QuietSearches(run.itemIDs)
end

local function checkReading()
	local isChanged = readAnswers()
	if unreadCount() == 0 or GetTime() - run.readingSince >= readSeconds then endReading() end
	if isChanged or not run.isReading then redraw() end
end

local function tickLater()
	local ticking = run
	C_Timer.After(scanTickSeconds, function()
		if run ~= ticking then return end
		if InCombatLockdown() or not Planner.isAuctionHouseOpen then
			-- A fight stops the searches: the redraw after it shows the icons, or the table with the prices known.
			if run.phase == "scan" then Planner.EndBuyTable() else endReading() end
			return
		end
		if run.phase == "scan" then checkScan() else checkReading() end
		if run == ticking and (run.phase == "scan" or run.isReading) then tickLater() end
	end)
end

-- buyRows: the short rows AH can sell ({ itemID, name, buy }).
function Planner.StartBuyTable(buyRows)
	if run or Planner.BuyBlocker() then return end
	run = { phase = "scan", buyRows = {}, itemIDs = {}, rows = {}, startedAt = GetTime() }
	for _, buyRow in ipairs(buyRows) do
		if buyRow.buy > 0 then
			run.buyRows[#run.buyRows + 1], run.itemIDs[#run.itemIDs + 1] = buyRow, buyRow.itemID
		end
	end
	run.unanswered = #run.itemIDs
	Planner.QueueLowestPrices(run.itemIDs, false)
	tickLater()
end

function Planner.EndBuyTable()
	if not run then return end
	endReading()
	run = nil
	local purchase = Planner.Purchase()
	if purchase and purchase.isTicked then Planner.CancelPurchase() end
end

----------------------------------------------------------------------------------------------------
-- Buying, one row a click
----------------------------------------------------------------------------------------------------
-- The gold button's state (Planner.CreateActionFooter).
function Planner.BuyTableFooterState()
	if run.phase == "scan" then
		return { mode = "table", label = "Scanning " .. (#run.itemIDs - run.unanswered) .. " of " .. #run.itemIDs, isEnabled = false }
	end
	local bought, paid, left, leftTotal, isAnyUnread = 0, 0, 0, 0, false
	for _, row in ipairs(run.rows) do
		if row.paid then bought, paid = bought + 1, paid + row.paid
		elseif row.isTicked then left, leftTotal, isAnyUnread = left + 1, leftTotal + row.total, isAnyUnread or row.isUnread end
	end
	local row = nextRow()
	if not row then
		return { mode = "table", label = "Done", isEnabled = true, leftText = bought > 0 and (bought .. " bought") or nil,
			rightText = Style.GoldText(paid) .. " paid" }
	end
	local blocker = Planner.BuyBlocker()
	run.shownItemID = row.itemID
	return { mode = "table", itemIndex = bought + 1, itemCount = bought + left, leftTotal = leftTotal, isLeftTotalAbout = isAnyUnread, label = "Buy " .. row.count .. " " .. Planner.ItemName(row),
		price = not row.isUnread and row.total or nil, shortLabel = "Buy " .. row.count, isEnabled = blocker == nil, blocker = blocker }
end

-- One click on the gold button, or one step of the mouse wheel over it (isWheel), which never closes the table.
function Planner.ClickBuyTable(isWheel)
	if not run or run.phase ~= "buy" or GetTime() < run.readyAt then return end
	local row = nextRow()
	if row then
		-- The button still names the row before it until the redraw.
		if row.itemID ~= run.shownItemID or GetTime() - (row.dearerAt or -math.huge) < newPriceSeconds then return end
		-- What does not stack (an oil) is bought one a click, through the dialog.
		local count = Planner.IsCommodityItem(row.itemID) and row.count or 1
		Planner.StartPurchase({ itemID = row.itemID, name = Planner.ItemName(row), count = count, shownTotal = math.ceil(row.total * count / row.count),
			isOneClick = true, isTicked = true })
	elseif not isWheel then
		Planner.EndBuyTable()
	end
end

function Planner.ToggleBuyTableRow(itemID)
	local row, purchase = rowOf(itemID), Planner.Purchase()
	if not row or row.paid or row.kind == "none" or purchase and purchase.isTicked and purchase.itemID == itemID then return end
	row.isTicked, row.problem = not row.isTicked, nil
end

-- Auction.lua: a ticked purchase went through, or ended with nothing bought.
function Planner.BuyTableBought(purchase)
	local row = rowOf(purchase.itemID)
	if not row then return end
	row.problem = nil
	row.spent, row.boughtCount = (row.spent or 0) + purchase.totalPrice, (row.boughtCount or 0) + purchase.count
	if not purchase.isCommodity and row.count > 1 then
		row.total = row.total * (row.count - 1) / row.count
		setCount(row, row.count - 1)
		return
	end
	row.isUnread = nil
	setCount(row, row.boughtCount)
	row.paid, row.total = row.spent, row.spent
	if not nextRow() then run.readyAt = GetTime() + doneReadySeconds end
end

-- A new price: the row takes it. Only one still worth its tick under To buy keeps it, and only after a moment to read the
-- price. Anything else unticks the row and says why, so the button goes on with the next one.
function Planner.BuyTableFailed(purchase, message)
	local row = rowOf(purchase.itemID)
	if not row then return end
	-- The button names no row until the redraw, so a fast second click or wheel step buys nothing.
	run.shownItemID, run.readyAt = nil, GetTime() + newPriceSeconds
	if purchase.isCommodity and purchase.isPriceChanged then
		local totalBefore, countBefore = row.total, row.count
		row.isUnread, row.total = nil, purchase.totalPrice
		-- AH had fewer than the row's count: what it asks is for those.
		if purchase.count < row.count then setCount(row, purchase.count) end
		row.kind = rowKind(row)
		if keepsTick(row, totalBefore, countBefore) then return end
	elseif purchase.isCountShort and row.isUnread and run.isReading then
		-- The listings on their way say how many AH has.
		return
	end
	row.isTicked, row.problem = false, message
end

----------------------------------------------------------------------------------------------------
-- The table
----------------------------------------------------------------------------------------------------
local function showRowTooltip(frame)
	local row = frame.row
	GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(row.itemID)
	local lines = {}
	if row.total then lines[#lines + 1] = { row.paid and "Paid each" or "AH each", Style.GoldText(row.total / row.count) } end
	if row.usualTotal then lines[#lines + 1] = { row.kind == "unknown" and "AH usual each (under 3 earlier days)" or "AH usual each", Style.GoldText(row.usualTotal / row.count) } end
	if row.vendorTotal then lines[#lines + 1] = { "Vendor each", Style.GoldText(row.vendorTotal / row.count) } end
	if row.problem then lines[#lines + 1] = { row.problem, nil, "amber" } end
	Style.AddTooltipBlock(lines)
	Style.ShowTooltip()
end

local function rightText(parent, colorName, right)
	local text = Style.Text(parent, Style.size.body, colorName)
	text:SetJustifyH("RIGHT")
	text:SetPoint("RIGHT", -right, 0)
	return text
end

local function createRow(parent, onToggle)
	local frame = CreateFrame("Button", nil, parent)
	frame:SetHeight(rowHeight)
	Style.AddHighlight(frame, 0.05)
	frame.border = Style.RoundedBorder(frame, Style.radius.control)
	-- The box shows the tick; the whole row takes the click.
	frame.box = Style.Checkbox(frame, function() end)
	frame.box:EnableMouse(false)
	frame.box:SetPoint("LEFT", 8, 0)
	frame.check = Style.Glyph(frame, "check", 16, "green")
	frame.check:SetPoint("CENTER", frame.box)
	frame.icon = Style.Icon(frame, 24)
	frame.icon:SetPoint("LEFT", 38, 0)
	frame.gap = Style.Chip(frame, "neutral", 12)
	frame.gap:SetPoint("RIGHT", -8, 0)
	frame.usual = rightText(frame, "textDim", usualRight)
	frame.total = rightText(frame, "text", totalRight)
	frame.count = rightText(frame, "text", countRight)
	frame.have = rightText(frame, "textDim", haveRight)
	frame.name = Style.Text(frame, Style.size.body)
	frame.name:SetPoint("LEFT", 72, 0)
	frame.name:SetPoint("RIGHT", -nameRight, 0)
	frame.name:SetJustifyH("LEFT")
	frame:SetScript("OnClick", function(self)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		onToggle(self.row.itemID)
	end)
	Planner.SearchItemOnRightClick(frame, function(self) return self.row.itemID, self.row.name end)
	frame:HookScript("OnEnter", showRowTooltip)
	frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
	return frame
end

local function fillRow(frame, row, isNext)
	frame.row = row
	local name, _, quality = C_Item.GetItemInfo(row.itemID)
	if not name then Planner.RequestItemData(row.itemID) end
	frame.icon:SetIcon(C_Item.GetItemIconByID(row.itemID), quality)
	frame.name:SetText(name or row.name)
	-- Bought ones are in the mail, which counts as have.
	frame.have:SetText(row.have + (row.boughtCount or 0))
	frame.count:SetText(row.count)
	frame.total:SetText(row.total and (row.isUnread and "~" or "") .. Style.GoldText(row.total) or "")
	Style.SetTextColor(frame.total, row.isUnread and "textDim" or "text")
	frame.usual:SetText(row.usualTotal and row.kind ~= "unknown" and Style.GoldText(row.usualTotal) or "–")
	frame.box:SetShown(not row.paid and row.kind ~= "none")
	frame.box:SetChecked(row.isTicked)
	frame.check:SetShown(row.paid ~= nil)
	local gap = row.total and row.kind ~= "unknown" and Planner.ShoppingGap({ itemID = row.itemID, buy = row.count, total = row.total })
	local gapText, gapKind = gap and gap.colorName and gap.percentText, gap and (gap.colorName == "green" and "green" or "red")
	if row.kind == "vendor" and not row.paid then gapText, gapKind = "+" .. Style.GoldText(row.total - row.vendorTotal), "red" end
	-- Not read yet: the total can still grow, so one under To buy has no gap yet and a dear one's is gray.
	if row.isUnread and gapText then gapText, gapKind = row.kind ~= "normal" and gapText or nil, "neutral" end
	if row.problem then gapText, gapKind = "Not bought", "amber" end
	frame.gap:SetShown(gapText and true or false)
	if gapText then frame.gap:Set(gapKind, gapText) end
	local alpha = row.paid and boughtAlpha or 1
	for _, part in ipairs({ frame.icon, frame.name, frame.have, frame.count, frame.total, frame.usual, frame.gap }) do part:SetAlpha(alpha) end
	frame.border:SetColor(isNext and "gold" or "white", isNext and 1 or 0)
end

-- onChange: redraws the tab (a tick, the scan's end, Back).
function Planner.CreateBuyTable(parent, onChange)
	local buyTable = CreateFrame("Frame", nil, parent)
	buyTable:Hide()
	local back = Style.GlyphButton(buyTable, "chevron", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		Planner.EndBuyTable()
		onChange()
	end)
	back.glyph:SetRotation(-math.pi / 2)
	back:SetPoint("TOPLEFT", 0, 0)
	Style.SetTooltip(back, function() return "Back" end)
	local title = Style.Caption(buyTable, "Buy at AH")
	title:SetPoint("LEFT", back, "RIGHT", 6, 0)
	local heads = CreateFrame("Frame", nil, buyTable)
	heads:SetPoint("TOPLEFT", 0, -(headHeight - 26))
	heads:SetPoint("TOPRIGHT", 0, -(headHeight - 26))
	heads:SetHeight(20)
	for text, right in pairs({ ["AH usual"] = usualRight, Total = totalRight, Buy = countRight, Have = haveRight }) do
		local head = Style.Text(heads, Style.size.caption, "textDim")
		head:SetPoint("RIGHT", -right, 0)
		head:SetText(text)
	end
	local reading = Style.Text(buyTable, Style.size.caption, "textDim")
	reading:SetPoint("RIGHT", buyTable, "TOPRIGHT", -8, -14)
	local area = Style.ScrollArea(buyTable)
	area:SetPoint("TOPLEFT", 0, -headHeight)
	area:SetPoint("BOTTOMRIGHT")
	local rowFrames, groupHeads = {}, {}
	local function onToggle(itemID)
		Planner.ToggleBuyTableRow(itemID)
		onChange()
	end
	buyTable.rowFrames = rowFrames

	function buyTable:Fill(areaWidth)
		local width = math.min(maxWidth, areaWidth)
		self:SetWidth(width)
		area.content:SetWidth(width)
		heads:SetShown(run.phase == "buy")
		local unread = run.phase == "buy" and run.isReading and unreadCount() or 0
		reading:SetShown(unread > 0)
		reading:SetText("Reading prices " .. (#run.rows - unread) .. " / " .. #run.rows)
		local y, rowCount, headCount, lastGroup, nextTop = 0, 0, 0, nil, nil
		local next = run.phase == "buy" and nextRow() or nil
		for _, row in ipairs(run.phase == "buy" and run.rows or {}) do
			if row.group ~= lastGroup then
				lastGroup, headCount = row.group, headCount + 1
				local head = groupHeads[headCount]
				if not head then
					head = CreateFrame("Frame", nil, area.content)
					head:SetHeight(groupHeight)
					head.label = Style.Caption(head, "")
					head.label:SetPoint("BOTTOMLEFT", 8, 6)
					local line = Style.Hairline(head)
					line:SetPoint("BOTTOMLEFT")
					line:SetPoint("BOTTOMRIGHT")
					groupHeads[headCount] = head
				end
				head.label:SetText(groupTitles[row.group]:upper())
				head:SetPoint("TOPLEFT", 0, -y)
				head:SetWidth(width)
				head:Show()
				y = y + groupHeight + 2
			end
			rowCount = rowCount + 1
			rowFrames[rowCount] = rowFrames[rowCount] or createRow(area.content, onToggle)
			local frame = rowFrames[rowCount]
			fillRow(frame, row, row == next)
			frame:SetPoint("TOPLEFT", 0, -y)
			frame:SetWidth(width)
			frame:Show()
			if row == next then nextTop = y end
			y = y + rowHeight
		end
		for index = rowCount + 1, #rowFrames do rowFrames[index]:Hide() end
		for index = headCount + 1, #groupHeads do groupHeads[index]:Hide() end
		area:SetContentHeight(y)
		-- The list follows the next row, only when the button moved on: a scroll of the player's own stays.
		if next and next ~= self.followedRow then
			self.followedRow = next
			local viewTop, viewHeight = area:GetVerticalScroll(), area:GetHeight()
			if nextTop + rowHeight > viewTop + viewHeight then area:ScrollTo(nextTop + 2 * rowHeight - viewHeight)
			elseif nextTop < viewTop then area:ScrollTo(nextTop - rowHeight) end
		end
	end
	redraw = onChange
	return buyTable
end
