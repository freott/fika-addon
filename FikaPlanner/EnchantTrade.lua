-- The picked enchants (EnchantsView.lua) at a trade: a small list beside the game's trade window. Give puts the reagents of
-- one enchant in the trade. A pick loses one count when its enchant came onto one of your pieces, at a trade or by hand.

local _, Planner = ...
local Style = Planner.Style
local windowWidth, padding, headerHeight, windowGap = 330, 14, 44, 8
local stateWidth, reagentIconSize, reagentLineHeight = 70, 18, 22
local maxListHeight = 560

-- The open trade, nil without one: { hasReadyPick (the bags held a whole enchant), isClosed (the cross), givenKey (the pick
-- Give put in), isGiving, unfinishedKey (the pick Give could not put in whole), isCopyOpen }.
local trade
local window
local requestDraw

-- The reagents of an option that can go in a trade: one that binds on pickup is the enchanter's own.
local function tradableReagents(option)
	local reagents = {}
	for _, reagent in ipairs(option.reagents) do
		if not Planner.IsBindOnPickup(reagent.itemID) then reagents[#reagents + 1] = reagent end
	end
	return reagents
end

-- The picks an enchanter puts on: you use the armor kits yourself.
local function pickedEnchants()
	local picks = {}
	for _, pick in ipairs(Planner.EnchantPicks(Planner.PlanSettings())) do
		if not pick.entry.option.isKit then picks[#picks + 1] = pick end
	end
	return picks
end

----------------------------------------------------------------------------------------------------
-- A picked enchant that is on a piece leaves the picks
----------------------------------------------------------------------------------------------------
-- Your worn pieces and those in the bags that take an enchant: item GUID to { slot, enchantID }.
local function readPieces()
	local pieces = {}
	local function add(location, enchantSlot, link)
		pieces[C_Item.GetItemGUID(location)] = { slot = enchantSlot, enchantID = Planner.LinkEnchantID(link) }
	end
	for slot = 1, 19 do
		local itemID = GetInventoryItemID("player", slot)
		local enchantSlot = itemID and Planner.EnchantSlotOf(itemID)
		if enchantSlot then add(ItemLocation:CreateFromEquipmentSlot(slot), enchantSlot, GetInventoryItemLink("player", slot)) end
	end
	for bag = 0, NUM_BAG_SLOTS do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local itemID = C_Container.GetContainerItemID(bag, slot)
			local enchantSlot = itemID and Planner.EnchantSlotOf(itemID)
			if enchantSlot then
				add(ItemLocation:CreateFromBagAndSlot(bag, slot), enchantSlot, C_Container.GetContainerItemInfo(bag, slot).hyperlink)
			end
		end
	end
	return pieces
end

-- The pieces at the last read. Compared by GUID, so a piece that moved, or came with an enchant on it, counts nothing; a
-- cancelled trade puts no enchant on, so it needs no look at how the trade ended.
local lastPieces
function Planner.CheckAppliedEnchants()
	if InCombatLockdown() then return end
	if trade then requestDraw() end
	local planSettings = Planner.PlanSettings()
	if not planSettings.enchantShopPicks then
		lastPieces = nil
		return
	end
	local before = lastPieces
	lastPieces = readPieces()
	if not before then
		-- The first look, at login: loads the bind types the list at a trade reads.
		for _, pick in ipairs(pickedEnchants()) do tradableReagents(pick.entry.option) end
		return
	end
	local isTaken = false
	for guid, piece in pairs(lastPieces) do
		if before[guid] and piece.enchantID and piece.enchantID ~= before[guid].enchantID then
			local countByKey = {}
			for _, pick in ipairs(Planner.EnchantPicks(planSettings)) do countByKey[pick.entry.key] = pick.count end
			for _, entry in ipairs(Planner.EntriesOfEnchant(piece.slot, piece.enchantID)) do
				if countByKey[entry.key] then
					Planner.SetEnchantPickCount(planSettings, entry.key, countByKey[entry.key] - 1)
					isTaken = true
					break
				end
			end
		end
	end
	if not isTaken then return end
	Planner.planVersion = Planner.planVersion + 1
	Planner.RequestRefresh("plan")
end

----------------------------------------------------------------------------------------------------
-- The trade
----------------------------------------------------------------------------------------------------
-- What you put in the trade: item id to count, the first free slot, whether a piece lies in the slot for an enchant and
-- the text of the enchant put on it ("" without one).
local function readTrade()
	local counts, freeSlot = {}, nil
	for slot = 1, MAX_TRADABLE_ITEMS do
		local name, _, count, _, _, _, _, itemID = GetTradePlayerItemInfo(slot)
		if name then counts[itemID] = (counts[itemID] or 0) + count else freeSlot = freeSlot or slot end
	end
	local pieceName, _, _, _, enchantment = GetTradePlayerItemInfo(TRADE_ENCHANT_SLOT)
	return { counts = counts, freeSlot = freeSlot, hasPiece = pieceName ~= nil, enchantText = pieceName and enchantment or "" }
end

local function isInTrade(option, counts)
	local reagents = tradableReagents(option)
	for _, reagent in ipairs(reagents) do
		if (counts[reagent.itemID] or 0) < reagent.count then return false end
	end
	return #reagents > 0
end

-- Whether the enchant on the piece can be this entry's: the game's text shares an amount with it. A text or an entry without
-- one ("Crusader") passes: the game words its enchants differently.
local function isEnchantOn(entry, enchantText)
	if enchantText == "" then return false end
	if not entry.parts or not enchantText:find("%d") then return true end
	for amount in enchantText:gmatch("%d+") do
		for _, part in ipairs(entry.parts) do if tonumber(amount) == part.amount then return true end end
	end
	return false
end

-- The reagents the bags are short of, as { itemID, name, count }. usedCounts: what another enchant takes.
local function missingReagents(option, usedCounts)
	local missing, inBags, bound = {}, Planner.CountBagItems(), Planner.CountBoundBagItems()
	for _, reagent in ipairs(tradableReagents(option)) do
		local count = reagent.count - ((inBags[reagent.itemID] or 0) - (bound[reagent.itemID] or 0) - (usedCounts[reagent.itemID] or 0))
		if count > 0 then missing[#missing + 1] = { itemID = reagent.itemID, name = reagent.name, count = count } end
	end
	return missing
end

-- Puts the next stack of a pick's reagents in the trade, or splits one through an empty bag slot. Returns "over" with
-- nothing left to put in, "stuck" when it cannot go on, else isDone(), which says the game took it.
local function putNextStack(option)
	if InCombatLockdown() then return "stuck" end
	local inTrade = readTrade()
	for _, reagent in ipairs(tradableReagents(option)) do
		local count = reagent.count - (inTrade.counts[reagent.itemID] or 0)
		if count > 0 then
			local tradeSlot = inTrade.freeSlot
			local whole, toSplit = Planner.FindBagStack(reagent.itemID, count)
			if not tradeSlot or not (whole or toSplit) then return "stuck" end
			-- One trade slot per reagent when a stack holds enough: six slots take small leftover stacks only for a few reagents.
			local bag, slot = Planner.EmptyBagSlot()
			if whole and (whole.count == count or not (toSplit and bag)) then
				C_Container.PickupContainerItem(whole.bag, whole.slot)
				ClickTradeButton(tradeSlot)
				return function() return GetTradePlayerItemInfo(tradeSlot) ~= nil end
			end
			if not bag then return "stuck" end
			C_Container.SplitContainerItem(toSplit.bag, toSplit.slot, count)
			C_Container.PickupContainerItem(bag, slot)
			return function()
				local info = C_Container.GetContainerItemInfo(bag, slot)
				return info ~= nil and not info.isLocked
			end
		end
	end
	return "over"
end

-- One stack at a time, the next when the game took the last one, for at most maxWaits ticks each.
local tickSeconds, maxWaits = 0.15, 20
local function give(entry)
	if InCombatLockdown() or not trade or trade.isGiving or CursorHasItem() then return end
	local thisTrade, isDone, waits = trade, nil, 0
	trade.givenKey, trade.isGiving, trade.unfinishedKey = entry.key, true, nil
	local function step()
		-- The trade closed or a fight started: neither goes on by itself.
		if trade ~= thisTrade or not trade.isGiving then return end
		local result
		if isDone and not isDone() then
			waits = waits + 1
			result = waits > maxWaits and "stuck" or "wait"
		elseif CursorHasItem() then
			-- Yours: the piece on its way to the trade.
			waits, isDone = waits + 1, nil
			result = waits > maxWaits and "stuck" or "wait"
		else
			waits, result = 0, putNextStack(entry.option)
			if type(result) == "function" then isDone = result end
		end
		if result == "over" or result == "stuck" then
			trade.isGiving = nil
			if result == "stuck" then
				-- What the trade did not take goes back to its place in the bags; a piece you hold stays in your hand.
				if isDone then ClearCursor() end
				trade.givenKey, trade.unfinishedKey = nil, entry.key
				Planner.Print("Not every reagent went in the trade. Put the rest in from your bags.")
			end
			requestDraw()
			return
		end
		C_Timer.After(tickSeconds, step)
	end
	step()
end

-- The rows: each pick with its count; the one in the trade is a row of its own, before the rest of its count.
-- { entry, count, state = "giving", "inTrade", "done" or nil, missing (what the bags are short of) }, then the pick
-- in the trade, also when only a part of it is in: no other goes in with it.
local function tradeRows(picks, inTrade)
	local current
	for _, pick in ipairs(picks) do
		if pick.entry.key == trade.givenKey and (trade.isGiving or isInTrade(pick.entry.option, inTrade.counts)) then current = pick end
	end
	-- Put in by hand: the pick that explains the most of it (one can need a part of another's reagents).
	local mostItems = 0
	for _, pick in ipairs(current and {} or picks) do
		local itemCount = 0
		for _, reagent in ipairs(tradableReagents(pick.entry.option)) do itemCount = itemCount + reagent.count end
		if itemCount > mostItems and isInTrade(pick.entry.option, inTrade.counts) then current, mostItems = pick, itemCount end
	end
	local usedCounts, rows = {}, {}
	for _, reagent in ipairs(current and current.entry.option.reagents or {}) do usedCounts[reagent.itemID] = reagent.count end
	for _, pick in ipairs(picks) do
		local count = pick.count
		if pick == current then
			rows[#rows + 1] = { entry = pick.entry, count = 1, state = trade.isGiving and "giving" or isEnchantOn(pick.entry, inTrade.enchantText) and "done" or "inTrade" }
			count = count - 1
		end
		if count > 0 then rows[#rows + 1] = { entry = pick.entry, count = count, missing = missingReagents(pick.entry.option, usedCounts) } end
	end
	for _, pick in ipairs(picks) do
		if not current and pick.entry.key == trade.unfinishedKey then
			for _, reagent in ipairs(pick.entry.option.reagents) do
				if inTrade.counts[reagent.itemID] then return rows, nil, pick end
			end
		end
	end
	return rows, current, current
end

-- The bags light what Give could not put in, else what the next enchant needs once a piece lies in the trade.
local litKey
local function lightReagents(rows, current, inTrade)
	local litEntry
	for _, row in ipairs(rows) do
		local isUnfinished = row.entry.key == trade.unfinishedKey
		if not row.state and (isUnfinished or not litEntry and not trade.unfinishedKey and current and inTrade.hasPiece and #row.missing == 0) then
			litEntry = row.entry
		end
	end
	local key = litEntry and litEntry.key
	if key == litKey then return end
	litKey = key
	local itemIDs = litEntry and {}
	for _, reagent in ipairs(litEntry and tradableReagents(litEntry.option) or {}) do itemIDs[reagent.itemID] = true end
	Planner.LightBagItems("trade", itemIDs)
end

-- Ends a Give in the middle: what the trade did not take yet goes back to its place.
local function stopGiving()
	if trade.isGiving then ClearCursor() end
	trade.isGiving = nil
end

local function hideList()
	if window then window:Hide() end
	if litKey then
		litKey = nil
		Planner.LightBagItems("trade", nil)
	end
end

----------------------------------------------------------------------------------------------------
-- The list
----------------------------------------------------------------------------------------------------
local function buildWindow()
	window = CreateFrame("Frame", "ForeverPlannerEnchantTrade", UIParent)
	window:SetFrameStrata("HIGH")
	window:SetScale(Style.NoticeScale())
	window:SetWidth(windowWidth)
	window:SetClampedToScreen(true)
	window:EnableMouse(true)
	window:Hide()
	Style.Notice(window)
	Style.Caption(window, "Enchants"):SetPoint("LEFT", window, "TOPLEFT", padding, -headerHeight / 2)
	local close = Style.GlyphButton(window, "close", function()
		trade.isClosed = true
		stopGiving()
		hideList()
	end)
	close:SetPoint("RIGHT", window, "TOPRIGHT", -8, -headerHeight / 2)
	local list = Style.ScrollArea(window)
	local content = list.content
	local isCopyFocusAsked
	local copyButton = Style.Button(window, "Copy", "quiet", function()
		trade.isCopyOpen = not trade.isCopyOpen
		isCopyFocusAsked = trade.isCopyOpen
		window.Draw()
	end, "copy", 28)
	copyButton:SetPoint("RIGHT", close, "LEFT", -4, 0)
	Style.SetTooltip(copyButton, function() return "Copy", Planner.enchantCopyTooltip end)
	local drawCopy = Planner.BuildCopyBoxes(window, windowWidth - 2 * padding, function()
		trade.isCopyOpen = nil
		window.Draw()
	end)
	local measure, captionMeasure = Style.Text(window, Style.size.body), Style.Text(window, Style.size.caption)
	measure:Hide()
	captionMeasure:Hide()

	local rows = {}
	local function reagentAt(row, index)
		if row.reagents[index] then return row.reagents[index] end
		local reagent = CreateFrame("Button", nil, row)
		reagent:SetHeight(reagentIconSize)
		reagent.icon = Style.Icon(reagent, reagentIconSize)
		reagent.icon:SetPoint("LEFT")
		reagent.count = Style.Text(reagent, Style.size.caption, "textDim")
		reagent.count:SetPoint("LEFT", reagentIconSize + 4, 0)
		reagent:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetItemByID(self.itemID)
			GameTooltip:Show()
		end)
		reagent:SetScript("OnLeave", function() GameTooltip:Hide() end)
		Planner.SearchItemOnRightClick(reagent, function(self) return self.itemID end)
		row.reagents[index] = reagent
		return reagent
	end
	local function washOf(row, colorName, alpha, edgeAlpha)
		-- Inside the window's own edge.
		local washed = CreateFrame("Frame", nil, row)
		washed:SetPoint("TOPLEFT", 1, 0)
		washed:SetPoint("BOTTOMRIGHT", -1, 0)
		washed:SetFrameLevel(row:GetFrameLevel())
		local wash = Style.Fill(washed, "BACKGROUND", colorName, alpha)
		wash:SetAllPoints(washed)
		local edge = Style.Border(washed, colorName, edgeAlpha)
		return function(isShown)
			wash:SetShown(isShown)
			for _, side in ipairs(edge) do side:SetShown(isShown) end
		end
	end
	local function rowAt(index)
		if rows[index] then return rows[index] end
		local row = CreateFrame("Frame", nil, content)
		row.isTradeRow = true
		local line = Style.Hairline(row, 0.065)
		line:SetPoint("TOPLEFT")
		line:SetPoint("TOPRIGHT")
		row.showInTrade, row.showDone = washOf(row, "gold", 0.24, 1), washOf(row, "green", 0.13, 0.55)
		row.label = Style.Wrap(Style.Text(row, Style.size.body))
		row.label:SetPoint("TOPLEFT", padding, -6)
		row.status = Style.Text(row, Style.size.body)
		row.status:SetPoint("RIGHT", -padding, 0)
		row.give = Style.Button(row, "Give", "quiet", function()
			give(row.entry)
			window.Draw()
		end, nil, 28)
		row.give:SetPoint("RIGHT", -padding, 0)
		Style.SetTooltip(row.give, function() if row.blockedText then return "Give", row.blockedText end end)
		row:EnableMouse(true)
		row:SetScript("OnEnter", function(self)
			Planner.ShowEnchantTooltip(self, self.entry.option, Planner.CollectOwnership(Planner.ResolvePlan(true)))
		end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		row.reagents = {}
		rows[index] = row
		return row
	end

	-- Returns the row's height.
	local function fillRow(row, shown, width, heldPick)
		local option = shown.entry.option
		row.entry = shown.entry
		row.showInTrade(shown.state == "inTrade" or shown.state == "giving")
		row.showDone(shown.state == "done")
		row.status:SetShown(shown.state ~= nil)
		row.status:SetText(shown.state == "done" and "Done" or shown.state == "giving" and "Giving" or "In trade")
		Style.SetTextColor(row.status, shown.state == "done" and "green" or "textDim")
		row.give:SetShown(shown.state == nil)
		row.blockedText = nil
		local isMissing = {}
		for _, reagent in ipairs(shown.missing or {}) do isMissing[reagent.itemID] = true end
		if heldPick and (heldPick.entry ~= shown.entry or heldPick.entry.key ~= trade.unfinishedKey) then
			row.blockedText = "One enchant at a time: a trade enchants one piece."
		elseif shown.missing and #shown.missing > 0 then
			local names = {}
			for index, reagent in ipairs(shown.missing) do names[index] = reagent.count .. " " .. Planner.ItemName(reagent) end
			row.blockedText = "Not in your bags: " .. table.concat(names, ", ")
		end
		row.give:SetEnabled(row.blockedText == nil)

		local textWidth = width - 2 * padding - stateWidth
		local name = Planner.EnchantSlotLabel(shown.entry.slot) .. " " .. Planner.EnchantLabel(shown.entry)
		local countText = shown.count > 1 and "x" .. shown.count .. " " or ""
		row.label:SetText(shown.count > 1 and Style.Colorize("gold", countText) .. name or name)
		row.label:SetWidth(textWidth)
		local top = 6 + Style.LineCount(measure, countText .. name, textWidth) * 23
		local x, lines = 0, 1
		for index, reagentData in ipairs(option.reagents) do
			local reagent = reagentAt(row, index)
			-- One that binds on pickup never goes in: the row's tooltip says so.
			local isBound = Planner.IsBindOnPickup(reagentData.itemID)
			local reagentWidth = reagentIconSize + 4 + math.ceil(Style.StringWidth(captionMeasure, tostring(reagentData.count))) + (isBound and 20 or 0)
			if x > 0 and x + reagentWidth > textWidth then x, lines = 0, lines + 1 end
			reagent.itemID = reagentData.itemID
			reagent.icon:SetIcon(C_Item.GetItemIconByID(reagentData.itemID))
			reagent.count:SetText(reagentData.count .. (isBound and (" " .. Style.GlyphText("warning", "amber")) or ""))
			Style.SetTextColor(reagent.count, isMissing[reagentData.itemID] and "redHi" or "textDim")
			reagent:SetWidth(reagentWidth)
			reagent:ClearAllPoints()
			reagent:SetPoint("TOPLEFT", padding + x, -(top + (lines - 1) * reagentLineHeight))
			reagent:Show()
			x = x + reagentWidth + 8
		end
		for index = #option.reagents + 1, #row.reagents do row.reagents[index]:Hide() end
		return top + lines * reagentLineHeight + 4
	end

	-- Shows the trade as it is now.
	function window.Draw()
		local picks, inTrade = pickedEnchants(), readTrade()
		if #picks == 0 then
			hideList()
			return
		end
		local shownRows, current, heldPick = tradeRows(picks, inTrade)
		if current and current.entry.key == trade.unfinishedKey then trade.unfinishedKey = nil end
		copyButton:SetActive(trade.isCopyOpen == true)
		local listTop = drawCopy(trade.isCopyOpen and Planner.EnchantMessages(picks) or {}, headerHeight, isCopyFocusAsked)
		isCopyFocusAsked = nil
		local function drawRows(width)
			local y = 0
			for index, shown in ipairs(shownRows) do
				local row = rowAt(index)
				local height = fillRow(row, shown, width, heldPick)
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", 0, -y)
				row:SetPoint("TOPRIGHT", 0, -y)
				row:SetHeight(height)
				row:Show()
				y = y + height
			end
			return y
		end
		-- A list that scrolls leaves room for its bar.
		local width = windowWidth
		local rowsHeight = drawRows(width)
		if rowsHeight > maxListHeight then
			width = windowWidth - padding
			rowsHeight = drawRows(width)
		end
		for index = #shownRows + 1, #rows do rows[index]:Hide() end
		list:SetPoint("TOPLEFT", 0, -listTop)
		-- One more than the rows: the game rounds a height, and a hair less would show the bar.
		list:SetSize(width, math.min(rowsHeight + 1, maxListHeight))
		list:SetContentHeight(rowsHeight)
		window:SetHeight(listTop + math.min(rowsHeight, maxListHeight) + 10)
		lightReagents(shownRows, current, inTrade)
	end
end

-- Left of the trade window as long as it fits on the screen there, else right of it.
local function placeWindow()
	local scale = window:GetEffectiveScale()
	local roomLeft = (TradeFrame:GetLeft() or 0) * TradeFrame:GetEffectiveScale() / scale
	window:ClearAllPoints()
	if roomLeft >= windowWidth + windowGap then
		window:SetPoint("TOPRIGHT", TradeFrame, "TOPLEFT", -windowGap, 0)
	else
		window:SetPoint("TOPLEFT", TradeFrame, "TOPRIGHT", windowGap, 0)
	end
end

local isDrawPending = false
local draw = Planner.Measured("timer:enchant-trade", function()
	isDrawPending = false
	if InCombatLockdown() or not trade or trade.isClosed or not (TradeFrame and TradeFrame:IsShown()) then return end
	-- Looked at again while it is closed: the bind type of a reagent can still load.
	if not trade.hasReadyPick then
		for _, pick in ipairs(pickedEnchants()) do
			if #tradableReagents(pick.entry.option) > 0 and #missingReagents(pick.entry.option, {}) == 0 then trade.hasReadyPick = true end
		end
	end
	if not trade.hasReadyPick then return end
	if not window then buildWindow() end
	if not window:IsShown() then
		window:SetScale(Style.NoticeScale())
		placeWindow()
		window:Show()
	end
	window.Draw()
end)
requestDraw = function()
	if isDrawPending or InCombatLockdown() then return end
	isDrawPending = true
	C_Timer.After(0.1, draw)
end

-- Only while a trade is open.
local tradeEvents = { "TRADE_PLAYER_ITEM_CHANGED", "TRADE_UPDATE", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("TRADE_SHOW")
eventFrame:RegisterEvent("TRADE_CLOSED")
eventFrame:SetScript("OnEvent", Planner.MeasuredEvents(function(_, event)
	if event == "TRADE_CLOSED" then
		if not trade then return end
		stopGiving()
		trade = nil
		-- An enchant with the enchanter's own reagents changes no bag.
		if not InCombatLockdown() then Planner.RequestEnchantCheck() end
		for _, eventName in ipairs(tradeEvents) do eventFrame:UnregisterEvent(eventName) end
		hideList()
	elseif event == "PLAYER_REGEN_DISABLED" then
		-- Nothing of it stays in a fight; its end shows the list again.
		stopGiving()
		hideList()
	elseif event ~= "TRADE_SHOW" then
		requestDraw()
	elseif not trade and Planner.PlanSettings().enchantShopPicks then
		trade = {}
		for _, eventName in ipairs(tradeEvents) do eventFrame:RegisterEvent(eventName) end
		requestDraw()
	end
end))
