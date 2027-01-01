-- The buy table of the Consumables tab (spec/consumables.md, Buy table): a click on "Buy 15 items" at AH scans every
-- short item in one bulk search, then this table stands in the icons' place and the same gold button buys one ticked row
-- per click. AH starts a purchase only inside a click. The purchase itself is in Auction.lua (isTicked).

local _, Planner = ...
local Style = Planner.Style

local scanSeconds, scanTickSeconds = 12, 0.25
-- A click this soon after the table or Done came up was meant for the button before it.
local readySeconds, doneReadySeconds = 0.5, 1
-- Time to read a price that changed at the buy.
local newPriceSeconds = 1
local maxWidth, rowHeight, groupHeight, headHeight = 760, 30, 32, 62
local countWidth, moneyWidth, gapWidth = 62, 94, 104
local boughtAlpha = 0.65

-- The groups top to bottom. Only "normal" starts ticked; "none" has nothing to tick.
local groupOrder = { "dear", "vendor", "unknown", "normal", "none" }
local groupTitles = { dear = "Over 20% above usual", vendor = "Cheaper at a vendor", unknown = "No usual price yet", normal = "To buy", none = "None at AH" }

-- { phase ("scan" or "buy"), rows (the table's, top to bottom), itemIDs, startedAt, listingsAt (when the listings were
-- asked), unread (items the scan still waits for), readyAt, shownItemID (the row the button names) }; nil while the tab
-- shows the icons.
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

-- The table's rows from the short shopping rows ({ itemID, name, buy }), with what AH asks now: { itemID, name, count
-- (no more than AH has), total, usualTotal, vendorTotal, kind, isTicked }, by group and then the highest total first.
function Planner.BuyTableRows(buyRows)
	local byKind, rows = {}, {}
	for _, buyRow in ipairs(buyRows) do
		if buyRow.buy > 0 then
			local itemID = buyRow.itemID
			local listed = Planner.ListedCount(itemID)
			local count = math.min(buyRow.buy, listed and listed > 0 and listed or buyRow.buy)
			local row = { itemID = itemID, name = buyRow.name, usualEach = Planner.WatchUsualPrice(itemID), vendorEach = Planner.VendorPrice(itemID) }
			setCount(row, count)
			-- 0 listed: only your own.
			row.total = listed ~= 0 and not Planner.IsSoldOutAtAuction(itemID) and Planner.AuctionCost(itemID, count) or nil
			row.kind = rowKind(row)
			row.isTicked = row.kind == "normal"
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
			if row.kind == "normal" then return row end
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
-- The scan: one bulk search, then the listings of what has another lowest price than the listings read before
----------------------------------------------------------------------------------------------------
local function unansweredCount(itemIDs, since)
	local count = 0
	for _, itemID in ipairs(itemIDs) do
		if not Planner.IsAnsweredSince(itemID, since) then count = count + 1 end
	end
	return count
end

local redraw
local function endScan()
	run.rows = Planner.BuyTableRows(run.buyRows)
	run.phase, run.readyAt = "buy", GetTime() + readySeconds
	redraw()
end

local function checkScan()
	local now, unreadBefore = GetTime(), run.unread
	if not run.listingsAt and unansweredCount(run.itemIDs, run.startedAt) == 0 then
		run.listingIDs, run.listingsAt = {}, now
		for _, itemID in ipairs(run.itemIDs) do
			if not Planner.HasListingsThisVisit(itemID) and not Planner.IsSoldOutAtAuction(itemID) then table.insert(run.listingIDs, itemID) end
		end
		-- Before the searches the tab queued for the icons.
		if run.listingIDs[1] then Planner.SearchLowestListings(run.listingIDs, true, false, true) end
	end
	run.unread = run.listingsAt and unansweredCount(run.listingIDs, run.listingsAt) or #run.itemIDs
	-- Without all answers the prices known do: AH's own total is checked at every buy.
	if run.unread == 0 or now - run.startedAt >= scanSeconds then endScan() elseif run.unread ~= unreadBefore then redraw() end
end

local function tickLater()
	local ticking = run
	C_Timer.After(scanTickSeconds, function()
		if run ~= ticking or run.phase ~= "scan" then return end
		-- A fight stops the searches: the redraw after it shows the icons.
		if InCombatLockdown() or not Planner.isAuctionHouseOpen then
			Planner.EndBuyTable()
			return
		end
		checkScan()
		if run == ticking and run.phase == "scan" then tickLater() end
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
	run.unread = #run.itemIDs
	Planner.QueueLowestPrices(run.itemIDs, false)
	tickLater()
end

function Planner.EndBuyTable()
	if not run then return end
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
		return { mode = "table", label = "Scanning " .. (#run.itemIDs - run.unread) .. " of " .. #run.itemIDs, isEnabled = false }
	end
	local bought, paid, left, leftTotal = 0, 0, 0, 0
	for _, row in ipairs(run.rows) do
		if row.paid then bought, paid = bought + 1, paid + row.paid
		elseif row.isTicked then left, leftTotal = left + 1, leftTotal + row.total end
	end
	local row = nextRow()
	if not row then
		return { mode = "table", label = "Done", isEnabled = true, leftText = bought > 0 and (bought .. " bought") or nil,
			rightText = Style.GoldText(paid) .. " paid" }
	end
	local blocker = Planner.BuyBlocker()
	run.shownItemID = row.itemID
	return { mode = "table", itemIndex = bought + 1, itemCount = bought + left, leftTotal = leftTotal, label = "Buy " .. row.count .. " " .. Planner.ItemName(row),
		price = row.total, shortLabel = "Buy " .. row.count, isEnabled = blocker == nil, blocker = blocker }
end

-- One click on the gold button, or one step of the mouse wheel over it (isWheel), which never closes the table.
function Planner.ClickBuyTable(isWheel)
	if not run or run.phase ~= "buy" or GetTime() < run.readyAt then return end
	local row = nextRow()
	if row then
		-- The button still names the row before it until the redraw.
		if row.itemID ~= run.shownItemID then return end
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
		-- AH had fewer than the row's count: what it asks is for those.
		if purchase.count < row.count then
			row.total = row.total * purchase.count / row.count
			setCount(row, purchase.count)
		end
		local isCheaper = purchase.totalPrice <= row.total
		row.total = purchase.totalPrice
		if isCheaper or row.kind == "normal" and rowKind(row) == "normal" then return end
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
	frame.usual = rightText(frame, "textDim", gapWidth)
	frame.total = rightText(frame, "text", gapWidth + moneyWidth)
	frame.count = rightText(frame, "text", gapWidth + 2 * moneyWidth)
	frame.name = Style.Text(frame, Style.size.body)
	frame.name:SetPoint("LEFT", 72, 0)
	frame.name:SetPoint("RIGHT", -(gapWidth + 2 * moneyWidth + countWidth), 0)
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
	frame.count:SetText(row.count)
	frame.total:SetText(row.total and Style.GoldText(row.total) or "")
	frame.usual:SetText(row.usualTotal and row.kind ~= "unknown" and Style.GoldText(row.usualTotal) or "–")
	frame.box:SetShown(not row.paid and row.kind ~= "none")
	frame.box:SetChecked(row.isTicked)
	frame.check:SetShown(row.paid ~= nil)
	local gap = row.total and row.kind ~= "unknown" and Planner.ShoppingGap({ itemID = row.itemID, buy = row.count, total = row.total })
	local gapText, gapKind = gap and gap.colorName and gap.percentText, gap and (gap.colorName == "green" and "green" or "red")
	if row.kind == "vendor" and not row.paid then gapText, gapKind = "+" .. Style.GoldText(row.total - row.vendorTotal), "red" end
	if row.problem then gapText, gapKind = "Not bought", "amber" end
	frame.gap:SetShown(gapText and true or false)
	if gapText then frame.gap:Set(gapKind, gapText) end
	local alpha = row.paid and boughtAlpha or 1
	for _, part in ipairs({ frame.icon, frame.name, frame.count, frame.total, frame.usual, frame.gap }) do part:SetAlpha(alpha) end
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
	for index, text in ipairs({ "AH usual", "Total", "Count" }) do
		local head = Style.Text(heads, Style.size.caption, "textDim")
		head:SetPoint("RIGHT", -(gapWidth + (index - 1) * moneyWidth), 0)
		head:SetText(text)
	end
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
		local y, rowCount, headCount, lastKind, nextTop = 0, 0, 0, nil, nil
		local next = run.phase == "buy" and nextRow() or nil
		for _, row in ipairs(run.rows) do
			if row.kind ~= lastKind then
				lastKind, headCount = row.kind, headCount + 1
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
				head.label:SetText(groupTitles[row.kind]:upper())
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
