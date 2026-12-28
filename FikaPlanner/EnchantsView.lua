-- The Gear tab's Enchants view: enchants and armor kits picked with a count, apart from the gear plan. Left: the slots with
-- the enchant of the piece worn now. Middle: every enchant and kit of the slot by what it gives, or what a search finds.
-- Right: the picks (copy them for an enchanter, light their reagents in the bags) and what to buy for them. The picks
-- are kept per planned character until Clear.

local _, Planner = ...
local Style = Planner.Style
local gap = Style.gap
local slotsWidth, picksWidth, cardPadding = 244, 384, 14
local headerHeight, columnHeadHeight, sectionHeight, slotHeight, secondPieceHeight = 48, 28, 28, 52, 34
local actionWidth, costBarWidth, costPriceWidth, skillWidth, reagentsWidth, columnGap = 88, 50, 68, 78, 140, 10
local reagentIconSize, reagentLineHeight, minRowHeight = 22, 28, 36
local buyIconSize, buyRowHeight, pickRowHeight = 28, 42, 42

local slotLabel = Planner.EnchantSlotLabel
-- The game's own empty slots of the character window.
local emptySlotIcons = { Neck = "Neck", Back = "Chest", Chest = "Chest", Wrist = "Wrists", Hands = "Hands", Legs = "Legs", Feet = "Feet",
	MainHand = "MainHand", TwoHand = "MainHand", OffHand = "SecondaryHand" }

local function showOptionTooltip(owner, option, ownership)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	if option.isKit then GameTooltip:SetItemByID(option.itemID) else GameTooltip:SetSpellByID(option.spellID) end
	Style.AddTooltipBlock(Planner.EnchantTooltipLines(option, Planner.GearEnchantCost(option, ownership), Planner.Enchanters()))
	GameTooltip:Show()
end
-- A modified click links the kit or the spell; a kit whose item is not loaded yet has no link.
local function linkOption(option)
	local link
	if option.isKit then link = select(2, C_Item.GetItemInfo(option.itemID)) else link = C_Spell.GetSpellLink(option.spellID) end
	if link then HandleModifiedItemClick(link) end
end
-- A click on a row picks nothing (its button does), so a second click after "-" does not add it again. Right-click searches
-- a kit at AH.
local function clickOption(row, button)
	local option = row.entry.option
	if button == "RightButton" then
		if option.isKit then Planner.SearchItemAtAuction(option.itemID) end
	elseif IsModifiedClick() then
		linkOption(option)
	end
end
-- The row stays lit while the mouse is on a part of it. Style.AddHighlight shows its highlight only at the row's own hover.
local function lightRow(row)
	row.highlight:SetShown(true)
	row:LockHighlight()
end
local function hideTooltip() GameTooltip:Hide() end
local function clickSound() PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end

-- Places a frame over its scroll content's full width and returns its bottom.
local function place(frame, y, height)
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", 0, -y)
	frame:SetPoint("TOPRIGHT", 0, -y)
	frame:SetHeight(height)
	frame:Show()
	return y + height
end
local function hideFrom(frames, index)
	for hidden = index, #frames do frames[hidden]:Hide() end
end
local function topLine(row)
	local line = Style.Hairline(row, 0.065)
	line:SetPoint("TOPLEFT")
	line:SetPoint("TOPRIGHT")
	return line
end

----------------------------------------------------------------------------------------------------
-- Left: the slots with what the worn piece has
----------------------------------------------------------------------------------------------------
-- Returns draw(slots, selectedSlot, piecesBySlot, pickCountBySlot, isClassPlan). onSelect(slot).
local function buildSlots(card, onSelect)
	local measure = Style.Text(card, Style.size.caption)
	measure:Hide()
	local head = Style.Text(card, Style.size.caption, "textDim")
	head:SetPoint("LEFT", card, "TOPLEFT", cardPadding, -headerHeight / 2)
	local rows = {}
	local function pieceAt(row, index)
		if row.pieces[index] then return row.pieces[index] end
		local piece = CreateFrame("Button", nil, row)
		piece:SetSize(30, 30)
		piece.icon = Style.Icon(piece, 30)
		piece.icon:SetPoint("CENTER")
		piece.enchant = Style.Wrap(Style.Text(row, Style.size.caption))
		piece:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		piece:SetScript("OnClick", function(self, button)
			if button ~= "LeftButton" then return end
			if self.link and IsModifiedClick() then HandleModifiedItemClick(self.link) return end
			clickSound()
			onSelect(row.slot)
		end)
		piece:SetScript("OnEnter", function(self)
			lightRow(row)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if self.link then
				GameTooltip:SetHyperlink(self.link)
				GameTooltip:Show()
			else
				GameTooltip:SetText(slotLabel(row.slot), 1, 1, 1)
				Style.ShowTooltip()
			end
		end)
		piece:SetScript("OnLeave", function()
			row:UnlockHighlight()
			GameTooltip:Hide()
		end)
		Planner.SearchItemOnRightClick(piece, function(self) return self.itemID end)
		row.pieces[index] = piece
		return piece
	end
	local function rowAt(index)
		if rows[index] then return rows[index] end
		local row = CreateFrame("Button", nil, card)
		row.isEnchantSlot = true
		topLine(row)
		row.selection = Style.Fill(row, "BACKGROUND", "white", 0.09)
		row.selection:SetAllPoints(row)
		Style.AddHighlight(row, 0.05)
		row.label = Style.Text(row, Style.size.body)
		row.label:SetPoint("TOPLEFT", cardPadding + 40, -6)
		row.badge = CreateFrame("Frame", nil, row)
		row.badge:SetHeight(22)
		row.badge:SetPoint("RIGHT", -cardPadding, 0)
		Style.Pill(row.badge, 22, "gold", 1)
		row.badge.label = Style.Text(row.badge, Style.size.caption, "ink", true)
		row.badge.label:SetPoint("CENTER")
		row.pieces = {}
		row:SetScript("OnClick", function(self)
			clickSound()
			onSelect(self.slot)
		end)
		rows[index] = row
		return row
	end
	return function(slots, selectedSlot, piecesBySlot, pickCountBySlot, isClassPlan)
		-- A class plan is nobody's gear.
		head:SetText(isClassPlan and "Slots" or "Worn now")
		local y = headerHeight
		for index, slot in ipairs(slots) do
			local row = rowAt(index)
			row.slot = slot
			row.label:SetText(slotLabel(slot))
			Style.SetTextColor(row.label, slot == selectedSlot and "title" or "text")
			row.selection:SetShown(slot == selectedSlot)
			local count = pickCountBySlot[slot] or 0
			row.badge:SetShown(count > 0)
			row.badge.label:SetText(count)
			local badgeWidth = math.max(22, math.ceil(row.badge.label:GetStringWidth()) + 12)
			row.badge:SetWidth(badgeWidth)
			local worn, height = piecesBySlot[slot] or { {} }, slotHeight - secondPieceHeight
			for pieceIndex, wornPiece in ipairs(worn) do
				local piece = pieceAt(row, pieceIndex)
				piece.itemID, piece.link = wornPiece.itemID, wornPiece.link
				piece:ClearAllPoints()
				piece:SetPoint("TOPLEFT", cardPadding, -(pieceIndex == 1 and 11 or height))
				piece.icon:SetIcon(wornPiece.itemID and C_Item.GetItemIconByID(wornPiece.itemID) or "Interface\\PaperDoll\\UI-PaperDoll-Slot-" .. emptySlotIcons[slot],
					wornPiece.itemID and select(3, C_Item.GetItemInfo(wornPiece.link or wornPiece.itemID)))
				piece.icon:SetAlpha(wornPiece.itemID and 1 or 0.5)
				-- An enchant the data does not know: the piece's tooltip names it.
				local enchantText = isClassPlan and "" or not wornPiece.itemID and "Nothing on" or wornPiece.label
					or wornPiece.isEnchanted and "Enchanted" or "No enchant"
				local enchantWidth = slotsWidth - 2 * cardPadding - 40 - (count > 0 and badgeWidth + 8 or 0)
				piece.enchant:SetText(enchantText)
				Style.SetTextColor(piece.enchant, wornPiece.isEnchanted and "green" or "faint")
				piece.enchant:ClearAllPoints()
				piece.enchant:SetPoint("TOPLEFT", cardPadding + 40, -(pieceIndex == 1 and 27 or height + 6))
				piece.enchant:SetWidth(enchantWidth)
				height = height + secondPieceHeight + (Style.LineCount(measure, enchantText, enchantWidth) - 1) * 18
				piece:Show()
				piece.enchant:Show()
			end
			for pieceIndex = #worn + 1, #row.pieces do
				row.pieces[pieceIndex]:Hide()
				row.pieces[pieceIndex].enchant:Hide()
			end
			y = place(row, y, #worn > 1 and height + 6 or height)
		end
		hideFrom(rows, #slots + 1)
	end
end

----------------------------------------------------------------------------------------------------
-- The view
----------------------------------------------------------------------------------------------------
-- Builds the view in parent; Check AH goes on the view switch's line, right above it. Returns the view frame and draw(plan, plannedGUID).
function Planner.BuildEnchantsView(parent)
	local view = CreateFrame("Frame", nil, parent)
	local buyBar = Planner.CreateBuyBar(view)
	local slotsCard, listCard, picksCard = Style.Card(view), Style.Card(view), Style.Card(view)
	slotsCard:SetPoint("TOPLEFT")
	slotsCard:SetPoint("BOTTOMLEFT", buyBar, "TOPLEFT", 0, 12)
	slotsCard:SetWidth(slotsWidth)
	picksCard:SetPoint("TOPRIGHT")
	picksCard:SetPoint("BOTTOMRIGHT", buyBar, "TOPRIGHT", 0, 12)
	picksCard:SetWidth(picksWidth)
	listCard:SetPoint("TOPLEFT", slotsCard, "TOPRIGHT", gap, 0)
	listCard:SetPoint("BOTTOMRIGHT", picksCard, "BOTTOMLEFT", -gap, 0)
	local measure, captionMeasure = Style.Text(view, Style.size.body), Style.Text(view, Style.size.caption)
	measure:Hide()
	captionMeasure:Hide()
	local function widthOf(fontMeasure, text)
		return math.ceil(Style.StringWidth(fontMeasure, (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))))
	end

	-- Lives for one visit of the tab. shownKeys: the rows shown since the slot, the search or the max changed: a new price
	-- hides none of them under the mouse. litKey: the pick the Bags button lights.
	local state = { shownKeys = {} }
	local maxPerItem
	local function redraw() Planner.RefreshWindow() end
	local function newList()
		state.shownKeys, state.listNumber, state.isScrollToTop = {}, (state.listNumber or 0) + 1, true
	end
	-- The picks are plan settings: the sell marks keep their reagents (planVersion).
	local function setCount(key, count)
		Planner.SetEnchantPickCount(Planner.PlanSettings(state.plannedGUID), key, math.max(0, math.min(9999, count)))
		Planner.planVersion = Planner.planVersion + 1
		redraw()
	end

	local title = Style.Caption(listCard, "")
	title:SetPoint("LEFT", listCard, "TOPLEFT", cardPadding, -headerHeight / 2)
	maxPerItem = Style.MaxPerItem(listCard, function()
		newList()
		redraw()
	end)
	maxPerItem:SetPoint("RIGHT", listCard, "TOPRIGHT", -cardPadding, -headerHeight / 2)
	local search = Style.EditBox(listCard, "Search all enchants")
	search:SetPoint("LEFT", listCard, "TOPLEFT", cardPadding + 84, -headerHeight / 2)
	search:SetPoint("RIGHT", maxPerItem, "LEFT", -16, 0)
	search:SetTextInsets(34, 10, 0, 0)
	search.hint:SetPoint("LEFT", 34, 0)
	Style.Glyph(search, "search", 16, "faint"):SetPoint("LEFT", 10, 0)
	search:HookScript("OnTextChanged", function(_, isUserInput)
		if not isUserInput then return end
		newList()
		redraw()
	end)
	local function isSearch() return strtrim(search:GetText()) ~= "" end
	local function showSlot(slot)
		Planner.WindowState().enchantShopSlot = slot
		search:SetText("")
		search:ClearFocus()
		newList()
		redraw()
	end
	local drawSlots = buildSlots(slotsCard, showSlot)

	-- The columns from the row's right edge.
	local costRight = 6 + actionWidth + columnGap
	local skillRight = costRight + costBarWidth + 8 + costPriceWidth + columnGap
	local reagentsRight = skillRight + skillWidth + columnGap
	local list = Style.ScrollArea(listCard)
	list:SetPoint("TOPLEFT", 0, -(headerHeight + columnHeadHeight))
	list:SetPoint("BOTTOMRIGHT", -cardPadding, 1)
	for _, columnHead in ipairs({ { "Enchant" }, { "Reagents", reagentsRight + reagentsWidth }, { "Enchanting", skillRight + skillWidth },
		{ "Cost", costRight + costBarWidth + 8 + costPriceWidth } }) do
		local label = Style.Text(listCard, Style.size.caption, "textDim")
		label:SetText(columnHead[1])
		label:SetPoint("LEFT", listCard, columnHead[2] and "TOPRIGHT" or "TOPLEFT", columnHead[2] and -(columnHead[2] + cardPadding) or cardPadding,
			-(headerHeight + columnHeadHeight / 2))
	end
	local headLine = Style.Hairline(listCard, Style.tableLine.head)
	headLine:SetPoint("TOPLEFT", 0, -(headerHeight + columnHeadHeight))
	headLine:SetPoint("TOPRIGHT", 0, -(headerHeight + columnHeadHeight))
	-- The first show lays out before the list has its width: lay out again once it has it.
	list:HookScript("OnSizeChanged", function(self, width)
		if view:IsVisible() and width ~= self.drawnWidth then Planner.RequestRefresh("layout") end
	end)
	local emptyText = Style.Text(listCard, Style.size.body, "textDim")
	emptyText:SetPoint("TOPLEFT", list, "TOPLEFT", cardPadding, -12)

	local headers, rows = {}, {}
	local function headerAt(index)
		if headers[index] then return headers[index] end
		local header = CreateFrame("Frame", nil, list.content)
		topLine(header)
		header.label = Style.Text(header, Style.size.caption, "gold", true)
		header.label:SetPoint("LEFT", cardPadding, 0)
		headers[index] = header
		return header
	end
	local function leaveRow(row)
		GameTooltip:Hide()
		if not row:IsMouseOver() then row:UnlockHighlight() end
	end
	local function reagentAt(row, index)
		if row.reagents[index] then return row.reagents[index] end
		local reagent = CreateFrame("Button", nil, row)
		reagent:SetHeight(reagentIconSize)
		reagent.icon = Style.Icon(reagent, reagentIconSize)
		reagent.icon:SetPoint("LEFT")
		reagent.count = Style.Text(reagent, Style.size.caption)
		reagent.count:SetPoint("LEFT", reagentIconSize + 4, 0)
		reagent:SetScript("OnEnter", function(self)
			lightRow(row)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetItemByID(self.itemID)
			GameTooltip:Show()
		end)
		reagent:SetScript("OnLeave", function() leaveRow(row) end)
		Planner.SearchItemOnRightClick(reagent, function(self) return self.itemID end)
		row.reagents[index] = reagent
		return reagent
	end
	local function rowAt(index)
		if rows[index] then return rows[index] end
		local row = CreateFrame("Button", nil, list.content)
		row.isEnchantRow = true
		topLine(row)
		row.wash = Style.Fill(row, "BACKGROUND", "gold", 0.24)
		row.wash:SetAllPoints(row)
		row.edge = Style.Border(row, "gold", 1)
		Style.AddHighlight(row, 0.04)
		row.label = Style.Wrap(Style.Text(row, Style.size.body))
		-- Under the label: what an enchant without a stat does, and "On now".
		row.effect = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"))
		row.onNow = Style.Text(row, Style.size.caption, "green")
		row.onNow:SetText("On now")
		row.skill = Style.Text(row, Style.size.body, "textDim")
		row.skill:SetPoint("LEFT", row, "RIGHT", -(skillRight + skillWidth), 0)
		row.cost = Style.CostBar(row, costBarWidth, costPriceWidth)
		row.cost:SetPoint("RIGHT", -costRight, 0)
		row.add = Style.Button(row, "Add", "quiet", function() setCount(row.entry.key, row.count + 1) end, nil, 28)
		row.add:SetPoint("RIGHT", -6, 0)
		row.stepper = Style.Stepper(row, 28, 32, function(delta) setCount(row.entry.key, row.count + delta) end,
			function(value) setCount(row.entry.key, value) end)
		row.stepper:SetPoint("RIGHT", -6, 0)
		row.reagents = {}
		row.count = 0
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", clickOption)
		for _, part in ipairs({ row, row.add, row.stepper.less, row.stepper.more, row.stepper.value }) do
			part:HookScript("OnEnter", function()
				lightRow(row)
				showOptionTooltip(row, row.entry.option, state.ownership)
			end)
			part:HookScript("OnLeave", function() leaveRow(row) end)
		end
		rows[index] = row
		return row
	end
	-- A count typed on a row is dropped when the row goes or shows another enchant.
	local function dropTypedCount(row)
		if not row.stepper.value:HasFocus() then return end
		row.stepper.value:SetText(row.stepper.text or "")
		row.stepper.value:ClearFocus()
	end

	-- The price of one: an enchant's reagents, or the kit, at their price (owned ones too, so the bags do not count), kept
	-- until prices move or item data comes in (a reagent's bind type).
	local costs, costsKey = {}, nil
	local function pricesKey()
		return table.concat({ tostring(Planner.priceVersion), tostring(Planner.priceSearchCount), Planner.itemDataVersion, tostring(state.plannedGUID) }, ":")
	end
	local function costOf(option)
		local key = pricesKey()
		if key ~= costsKey then costs, costsKey = {}, key end
		costs[option] = costs[option] or Planner.GearEnchantCost(option, state.ownership)
		return costs[option]
	end

	local function fillRow(row, entry, width, count, isOnNow)
		-- Also before the count hides at 0: losing the focus would set the typed count again.
		if row.entry ~= entry or count == 0 then dropTypedCount(row) end
		row.entry, row.count = entry, count
		local option = entry.option
		local isPicked = count > 0
		row.wash:SetShown(isPicked)
		for _, side in ipairs(row.edge) do side:SetShown(isPicked) end
		-- Over the row's own click, one of them stays shown: Add at 0, the count from 1.
		row.add:SetShown(not isPicked)
		row.stepper:SetShown(isPicked)
		row.stepper:Set(count, true, count < 9999)
		row.skill:SetText(option.isKit and "Kit" or option.skill)
		local cost = costOf(option)
		row.cost:Set(cost.total, GetMoney(), cost.total and Style.GoldText(cost.total) or Style.Colorize("amber", "No price yet"))

		local isBound = {}
		for _, boundRow in ipairs(cost.boundRows) do isBound[boundRow.itemID] = true end
		local x, reagentLines = 0, 1
		for index, reagentData in ipairs(option.reagents) do
			local reagent = reagentAt(row, index)
			-- A reagent that binds on pickup is never at AH: the price leaves it out, the row's tooltip says so.
			local countText = reagentData.count .. (isBound[reagentData.itemID] and (" " .. Style.GlyphText("warning", "amber")) or "")
			local reagentWidth = reagentIconSize + 4 + widthOf(captionMeasure, tostring(reagentData.count)) + (isBound[reagentData.itemID] and 20 or 0)
			if x + reagentWidth > reagentsWidth then x, reagentLines = 0, reagentLines + 1 end
			reagent.itemID, reagent.line, reagent.x = reagentData.itemID, reagentLines, x
			reagent.icon:SetIcon(C_Item.GetItemIconByID(reagentData.itemID))
			reagent.count:SetText(countText)
			reagent:SetWidth(reagentWidth)
			reagent:Show()
			x = x + reagentWidth + 8
		end
		hideFrom(row.reagents, #option.reagents + 1)

		local textWidth = width - cardPadding - reagentsRight - reagentsWidth - columnGap
		local label, effect = Planner.EnchantLabel(entry), not entry.parts and option.effect or nil
		row.label:SetText(label)
		row.label:SetWidth(textWidth)
		local labelHeight = Style.LineCount(measure, label, textWidth) * 20
		row.effect:SetShown(effect ~= nil)
		row.effect:SetText(effect or "")
		row.effect:SetWidth(textWidth)
		local effectHeight = effect and Style.LineCount(captionMeasure, effect, textWidth) * 18 or 0
		row.onNow:SetShown(isOnNow)
		local textHeight = labelHeight + effectHeight + (isOnNow and 18 or 0)
		local height = math.max(minRowHeight, textHeight + 12, reagentLines * reagentLineHeight + 8)
		local y = (height - textHeight) / 2
		row.label:SetPoint("TOPLEFT", cardPadding, -y)
		row.effect:SetPoint("TOPLEFT", cardPadding, -(y + labelHeight))
		row.onNow:SetPoint("TOPLEFT", cardPadding, -(y + labelHeight + effectHeight))
		local reagentTop = (height - reagentLines * reagentLineHeight) / 2 + (reagentLineHeight - reagentIconSize) / 2
		for index = 1, #option.reagents do
			local reagent = row.reagents[index]
			reagent:ClearAllPoints()
			reagent:SetPoint("TOPLEFT", row, "TOPRIGHT", -(reagentsRight + reagentsWidth) + reagent.x, -(reagentTop + (reagent.line - 1) * reagentLineHeight))
		end
		return height
	end

	-- Laid out again only when what it shows can change; a redraw for anything else (the bags at AH) leaves it.
	local lastListKey
	local function scrollToTopIfAsked()
		if not state.isScrollToTop then return end
		list:ScrollToTop()
		state.isScrollToTop = nil
	end
	local function drawList(slot, pickCounts, piecesBySlot)
		local searchText, isSearching = strtrim(search:GetText()), isSearch()
		local ownership = state.ownership
		local onNow, keyParts = {}, {}
		for _, pieces in pairs(piecesBySlot) do
			for _, piece in ipairs(pieces) do if piece.key then onNow[piece.key] = true end end
		end
		for key, count in pairs(pickCounts) do keyParts[#keyParts + 1] = key .. "=" .. count end
		for key in pairs(onNow) do keyParts[#keyParts + 1] = "on " .. key end
		table.sort(keyParts)
		local listKey = table.concat({ slot, searchText, tostring(state.listNumber), pricesKey(), tostring(ownership.weights), tostring(ownership.classFile),
			tostring(list:GetWidth()), GetMoney(), table.concat(keyParts, ",") }, "|")
		if listKey == lastListKey then
			scrollToTopIfAsked()
			return
		end
		lastListKey = listKey
		list.drawnWidth = list:GetWidth()
		title:SetText((isSearching and "All slots" or slotLabel(slot)):upper())
		local width, maxCopper = list:GetWidth(), maxPerItem.maxCopper
		local y, headerCount, rowCount, isOverMax = 0, 0, 0, false
		for _, section in ipairs(Planner.EnchantSections(not isSearching and slot or nil, ownership.weights, searchText, ownership.classFile)) do
			local shown = {}
			for _, entry in ipairs(section.entries) do
				local total = costOf(entry.option).total
				if state.shownKeys[entry.key] or (pickCounts[entry.key] or 0) > 0 or not (maxCopper and total and total > maxCopper) then
					state.shownKeys[entry.key] = true
					shown[#shown + 1] = entry
				else
					isOverMax = true
				end
			end
			if #shown > 0 then
				headerCount = headerCount + 1
				local header = headerAt(headerCount)
				header.label:SetText(section.title)
				y = place(header, y, sectionHeight)
			end
			for _, entry in ipairs(shown) do
				rowCount = rowCount + 1
				local row = rowAt(rowCount)
				y = place(row, y, fillRow(row, entry, width, pickCounts[entry.key] or 0, onNow[entry.key] == true))
			end
		end
		for index = rowCount + 1, #rows do dropTypedCount(rows[index]) end
		hideFrom(headers, headerCount + 1)
		hideFrom(rows, rowCount + 1)
		emptyText:SetShown(rowCount == 0)
		emptyText:SetText(isOverMax and "Nothing under your max" or "Nothing found")
		list:SetContentHeight(y)
		scrollToTopIfAsked()
	end

	-- The picks' header: Copy opens the text for an enchanter, Clear empties the picks.
	local picksTitle = Style.Caption(picksCard, "Picked")
	picksTitle:SetPoint("LEFT", picksCard, "TOPLEFT", cardPadding, -headerHeight / 2)
	local clearButton = Style.Button(picksCard, "Clear", "quiet", function()
		Planner.PlanSettings(state.plannedGUID).enchantShopPicks = nil
		Planner.planVersion = Planner.planVersion + 1
		redraw()
	end, nil, 28)
	clearButton:SetPoint("RIGHT", picksCard, "TOPRIGHT", -cardPadding, -headerHeight / 2)
	local copyButton = Style.Button(picksCard, "Copy", "quiet", function()
		state.isCopyOpen = not state.isCopyOpen
		state.isCopyFocusAsked = state.isCopyOpen
		redraw()
		-- The text stands over the picks.
		if state.isCopyOpen then state.picksArea:ScrollToTop() end
	end, "copy", 28)
	copyButton:SetPoint("RIGHT", clearButton, "LEFT", -8, 0)
	Style.SetTooltip(copyButton, function() if copyButton.hasKits then return "Copy", "Without the armor kits: you put those on yourself." end end)

	-- The picks on top, under them what to buy; each scrolls by itself, so many picks never push the Buy rows out of view.
	local picks, toBuy = Style.ScrollArea(picksCard), Style.ScrollArea(picksCard)
	picks:SetPoint("TOPLEFT", 0, -headerHeight)
	picks:SetPoint("TOPRIGHT", -cardPadding, -headerHeight)
	toBuy:SetPoint("BOTTOMRIGHT", -cardPadding, 1)
	state.picksArea = picks
	local picksInner = picksWidth - 2 * cardPadding
	local content = picks.content

	-- The text to copy: a box per chat message, its text marked for Ctrl+C. The game cannot write to the clipboard.
	local copyBoxes = {}
	local function copyBoxAt(index)
		if copyBoxes[index] then return copyBoxes[index] end
		local box = Style.EditBox(content, "")
		box.isCopyBox = true
		box:SetMultiLine(true)
		box:SetTextInsets(10, 10, 8, 8)
		box:SetSpacing(Style.lineSpacing)
		box:SetWidth(picksInner)
		box:SetScript("OnEnterPressed", nil)
		box:SetScript("OnEscapePressed", function()
			state.isCopyOpen = nil
			redraw()
		end)
		box:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
		-- Only for copying: a typed key puts the text back.
		box:HookScript("OnTextChanged", function(self, isUserInput)
			if not isUserInput then return end
			self:SetText(self.message)
			self:HighlightText()
		end)
		box.hint:SetText("")
		box.key = Style.Text(content, Style.size.body, "textDim")
		box.key:SetText("Ctrl+C copies it")
		box.key:SetPoint("LEFT", box, "BOTTOMLEFT", 0, -24)
		box.toChat = Style.Button(content, "Put in chat", "quiet", function()
			if InCombatLockdown() then return end
			-- A line you are writing gets the text at its cursor, else the chat line opens with it.
			local chatLine = ChatFrameUtil.GetActiveWindow()
			if chatLine then
				chatLine:Insert(box.message)
				chatLine:SetFocus()
			else
				ChatFrameUtil.OpenChat(box.message)
			end
		end, nil, 28)
		box.toChat:SetPoint("RIGHT", box, "BOTTOMRIGHT", 0, -24)
		copyBoxes[index] = box
		return box
	end
	local function drawCopy(messages, y)
		for index, message in ipairs(messages) do
			local box = copyBoxAt(index)
			if box.message ~= message then
				box.message = message
				box:SetText(message)
				if box:HasFocus() then box:HighlightText() end
			end
			local height = Style.LineCount(measure, message, picksInner - 24) * 23 + 16
			box:ClearAllPoints()
			box:SetPoint("TOPLEFT", cardPadding, -y)
			box:SetHeight(height)
			box:Show()
			box.key:Show()
			box.toChat:Show()
			y = y + height + 24 + 14 + 14
		end
		for index = #messages + 1, #copyBoxes do
			copyBoxes[index]:Hide()
			copyBoxes[index].key:Hide()
			copyBoxes[index].toChat:Hide()
		end
		if state.isCopyFocusAsked and copyBoxes[1] then
			state.isCopyFocusAsked = nil
			copyBoxes[1]:SetFocus()
			copyBoxes[1]:HighlightText()
		end
		return y
	end

	-- The picks: the count above 1, the slot, what it gives, the price of all, Bags and a cross.
	local pickRows, bagsWidth = {}, 62
	local function pickRowAt(index)
		if pickRows[index] then return pickRows[index] end
		local row = CreateFrame("Button", nil, content)
		row.isPickRow = true
		topLine(row)
		Style.AddHighlight(row, 0.04)
		row.count = Style.Text(row, Style.size.body, "gold")
		row.count:SetPoint("LEFT", cardPadding, 0)
		row.slotText = Style.Text(row, Style.size.body, "textDim")
		row.label = Style.Wrap(Style.Text(row, Style.size.body))
		row.total = Style.Text(row, Style.size.body)
		row.total:SetJustifyH("RIGHT")
		row.remove = Style.GlyphButton(row, "close", function()
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
			setCount(row.entry.key, 0)
		end)
		row.remove:SetSize(24, 24)
		row.remove.glyph:SetSize(12, 12)
		row.remove:SetPoint("RIGHT", 0, 0)
		Style.SetTooltip(row.remove, function() return "Remove" end)
		row.bags = Style.Button(row, "Bags", "quiet", function()
			if InCombatLockdown() then return end
			state.litKey = state.litKey ~= row.entry.key and row.entry.key or nil
			if state.litKey then OpenAllBags() end
			redraw()
		end, nil, 28)
		row.bags:SetWidth(bagsWidth)
		row.bags:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
		Style.SetTooltip(row.bags, function() return "Bags", "Lights its reagents in your bags." end)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		-- A click shows the pick's slot in the list.
		row:SetScript("OnClick", function(self, button)
			clickOption(self, button)
			if button == "RightButton" or IsModifiedClick() then return end
			for _, slot in ipairs(Planner.EnchantSlots(state.ownership.classFile)) do
				if slot == self.entry.slot then
					clickSound()
					showSlot(slot)
				end
			end
		end)
		row:HookScript("OnEnter", function(self) showOptionTooltip(self, self.entry.option, state.ownership) end)
		row:SetScript("OnLeave", hideTooltip)
		pickRows[index] = row
		return row
	end
	local crossRoom, bagsRoom, minPickLabelWidth = 24 + 10, 24 + 4 + bagsWidth + 10, 110
	-- Whether the bags hold one of an option's reagents.
	local function isInBags(option)
		for _, reagent in ipairs(option.reagents) do
			if (Planner.CountBagItems()[reagent.itemID] or 0) > 0 then return true end
		end
		return false
	end
	local function drawPicks(pickList, y)
		local countWidth, slotWidth, totalWidth = 0, 0, 0
		for _, pick in ipairs(pickList) do
			if pick.count > 1 then countWidth = math.max(countWidth, widthOf(measure, "x" .. pick.count) + 6) end
			slotWidth = math.max(slotWidth, widthOf(measure, slotLabel(pick.entry.slot)) + 8)
			-- A warning sign before the price when it leaves out a reagent that binds on pickup.
			local cost = costOf(pick.entry.option)
			totalWidth = math.max(totalWidth, widthOf(measure, cost.total and Style.GoldText(cost.total * pick.count) or "No price yet")
				+ (cost.total and #cost.boundRows > 0 and 22 or 0))
		end
		-- The slot stands before what it gives, or over it when that leaves too little room for its words.
		local totalRight = hasBags and bagsRoom or crossRoom
		local textWidth = picksWidth - 2 * cardPadding - countWidth - totalRight - totalWidth - 8
		local isStacked = textWidth - slotWidth < minPickLabelWidth
		local labelLeft = cardPadding + countWidth + (isStacked and 0 or slotWidth)
		local labelWidth = textWidth - (isStacked and 0 or slotWidth)
		local litOption
		-- Bags shows on the picks the bags hold something for; its room is kept in every row once one has it.
		local isInBagsByKey, hasBags = {}, false
		if Planner.CanLightBagItems() then
			for _, pick in ipairs(pickList) do
				isInBagsByKey[pick.entry.key] = isInBags(pick.entry.option)
				hasBags = hasBags or isInBagsByKey[pick.entry.key]
			end
		end
		for index, pick in ipairs(pickList) do
			local row, option = pickRowAt(index), pick.entry.option
			row.entry = pick.entry
			row.count:SetText(pick.count > 1 and ("x" .. pick.count) or "")
			row.slotText:SetText(slotLabel(pick.entry.slot))
			row.total:SetText(Planner.GearEnchantCostText(costOf(option), pick.count))
			local isHeld = isInBagsByKey[pick.entry.key] or false
			row.bags:SetShown(isHeld)
			row.total:SetPoint("RIGHT", -totalRight, 0)
			local isLit = isHeld and state.litKey == pick.entry.key
			row.bags:SetActive(isLit)
			if isLit then litOption = option end
			local label = Planner.EnchantLabel(pick.entry)
			row.label:SetText(label)
			row.label:SetWidth(labelWidth)
			row.slotText:ClearAllPoints()
			row.label:ClearAllPoints()
			if isStacked then
				row.slotText:SetPoint("TOPLEFT", labelLeft, -7)
				row.label:SetPoint("TOPLEFT", labelLeft, -27)
			else
				row.slotText:SetPoint("LEFT", cardPadding + countWidth, 0)
				row.label:SetPoint("LEFT", labelLeft, 0)
			end
			y = place(row, y, math.max(pickRowHeight, Style.LineCount(measure, label, labelWidth) * 20 + (isStacked and 34 or 14)))
		end
		hideFrom(pickRows, #pickList + 1)
		-- A pick that went, or whose reagents left the bags, takes its light along.
		if not litOption then state.litKey = nil end
		if state.shownLitKey ~= state.litKey then
			state.shownLitKey = state.litKey
			local itemIDs = litOption and {}
			for _, reagent in ipairs(litOption and litOption.reagents or {}) do itemIDs[reagent.itemID] = true end
			Planner.LightBagItems(itemIDs)
		end
		return y
	end

	-- To buy: every reagent and kit of the picks, less what bags, bank and mail hold.
	local buyHead = CreateFrame("Frame", nil, picksCard)
	topLine(buyHead)
	Style.Caption(buyHead, "To buy"):SetPoint("LEFT", cardPadding, 0)
	buyHead:EnableMouse(true)
	Style.SetTooltip(buyHead, function() return "The reagents of your picks", buyHead.tooltip end)
	-- At AH the watch over the rows' prices, with its switch: a dip rings and lights its row.
	local watch = Planner.CreateAuctionWatch(buyHead)
	watch:SetPoint("RIGHT", -cardPadding, 0)
	local buyRows = {}
	local function buyRowAt(index)
		if buyRows[index] then return buyRows[index] end
		local row = CreateFrame("Button", nil, toBuy.content)
		row.isBuyRow = true
		topLine(row)
		Style.AddHighlight(row, 0.04)
		row.icon = Style.Icon(row, buyIconSize)
		row.icon:SetPoint("LEFT", cardPadding, 0)
		row.name = Style.Wrap(Style.Text(row, Style.size.caption))
		row.name:SetPoint("LEFT", cardPadding + buyIconSize + 8, 0)
		row.count = Style.Text(row, Style.size.body, "textDim")
		row.count:SetJustifyH("RIGHT")
		row.total = Style.Text(row, Style.size.body)
		row.total:SetJustifyH("RIGHT")
		row.have = Style.Text(row, Style.size.caption, "green")
		row.have:SetPoint("RIGHT", 0, 0)
		row.check = Style.Glyph(row, "check", 14, "green")
		row.check:SetPoint("RIGHT", row.have, "LEFT", -6, 0)
		row.buy = Style.Button(row, "Buy", "outline", function(self) Planner.StartPurchase(self.request) end, nil, 28)
		row.buy:SetPoint("RIGHT", 0, 0)
		-- A reagent that binds on pickup is never at AH.
		row.bound = Style.Text(row, Style.size.caption, "amber")
		row.bound:SetText("Binds on pickup")
		row.bound:SetPoint("RIGHT", 0, 0)
		Style.SetTooltip(row.buy, function(self) if self.blocker then return "Buy " .. self.request.count, self.blocker end end)
		Planner.HoldWhileHovered(row.buy)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self)
			local link = IsModifiedClick() and select(2, C_Item.GetItemInfo(self.itemID))
			if link then HandleModifiedItemClick(link) end
		end)
		Planner.SearchItemOnRightClick(row, function(self) return self.itemID end)
		row:HookScript("OnEnter", function(self)
			local shoppingRow = self.shoppingRow
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetItemByID(self.itemID)
			local lines = {}
			for _, use in ipairs(shoppingRow.enchantUses) do lines[#lines + 1] = { use.name, tostring(use.count), "textDim" } end
			for _, stock in ipairs({ { "In your bags", shoppingRow.bags }, { "In the bank", shoppingRow.bank }, { "In the mail", shoppingRow.inMail } }) do
				if stock[2] > 0 then lines[#lines + 1] = { stock[1], tostring(stock[2]), "green" } end
			end
			Style.AddTooltipBlock(lines)
		end)
		row:SetScript("OnLeave", hideTooltip)
		buyRows[index] = row
		return row
	end
	-- What is still to buy first, what you have after it. While AH is open and the picks stay the same a bought row keeps its
	-- place, so the next Buy does not move under the mouse.
	local buyOrder, buyWidth = {}, 56
	local function orderBuyRows(shoppingRows, picksKey)
		local orderKey = picksKey .. "|" .. tostring(Planner.isAuctionHouseOpen and Planner.auctionVisit)
		if buyOrder.key ~= orderKey or not Planner.isAuctionHouseOpen then
			buyOrder = { key = orderKey, place = {}, countWidth = 0, totalWidth = 0 }
			local position = 0
			for _, isToBuy in ipairs({ true, false }) do
				for _, shoppingRow in ipairs(shoppingRows) do
					if (shoppingRow.buy > 0) == isToBuy then
						position = position + 1
						buyOrder.place[shoppingRow.itemID] = position
					end
				end
			end
		end
		local ordered = {}
		for index, shoppingRow in ipairs(shoppingRows) do ordered[index] = shoppingRow end
		table.sort(ordered, function(left, right) return buyOrder.place[left.itemID] < buyOrder.place[right.itemID] end)
		return ordered
	end
	local function drawToBuy(shoppingRows)
		local y = 0
		-- Room for "Binds on pickup" too, over the price and Buy. At AH the columns only widen, so a new price moves no Buy.
		local countWidth, totalWidth = buyOrder.countWidth, math.max(buyOrder.totalWidth, widthOf(captionMeasure, "Binds on pickup") - buyWidth - 10)
		for _, shoppingRow in ipairs(shoppingRows) do
			countWidth = math.max(countWidth, widthOf(measure, (shoppingRow.buy > 0 and shoppingRow.buy or shoppingRow.need) .. "x"))
			totalWidth = math.max(totalWidth, widthOf(measure, shoppingRow.total and Style.GoldText(shoppingRow.total) or "No price yet"))
		end
		buyOrder.countWidth, buyOrder.totalWidth = countWidth, totalWidth
		local blocker = Planner.BuyBlocker()
		for index, shoppingRow in ipairs(shoppingRows) do
			local row = buyRowAt(index)
			row.shoppingRow, row.itemID = shoppingRow, shoppingRow.itemID
			local itemName, _, quality = C_Item.GetItemInfo(shoppingRow.itemID)
			if not itemName then Planner.RequestItemData(shoppingRow.itemID) end
			local name = Planner.ItemName(shoppingRow)
			row.icon:SetIcon(C_Item.GetItemIconByID(shoppingRow.itemID), quality)
			row.name:SetText(name)
			Style.SetQualityColor(row.name, quality)
			local isMissing, isBound = shoppingRow.buy > 0, Planner.IsBindOnPickup(shoppingRow.itemID)
			local isToBuy = isMissing and not isBound
			row.bound:SetShown(isMissing and isBound)
			Planner.FlashOnDip(row, isToBuy and shoppingRow.itemID or nil)
			row.count:SetText((isMissing and shoppingRow.buy or shoppingRow.need) .. "x")
			row.total:SetText(shoppingRow.total and Style.GoldText(shoppingRow.total) or Style.Colorize("amber", "No price yet"))
			row.total:SetShown(isToBuy)
			row.buy:SetShown(isToBuy)
			row.have:SetShown(not isMissing)
			row.check:SetShown(not isMissing)
			row.have:SetText(shoppingRow.inMail > 0 and "In the mail" or shoppingRow.bags > 0 and "In your bags" or "In the bank")
			row.buy:SetWidth(buyWidth)
			if isToBuy then
				if not (row.buy.request and row.buy.request.itemID == shoppingRow.itemID and Planner.IsBuyHeld(row.buy.request)) then
					row.buy.request = Planner.RowPurchase(shoppingRow)
				end
				row.buy.blocker = blocker
				row.buy:SetEnabled(blocker == nil)
			end
			local totalRight = buyWidth + 10
			row.total:SetPoint("RIGHT", -totalRight, 0)
			row.count:SetPoint("RIGHT", -(totalRight + totalWidth + 10), 0)
			local nameWidth = picksWidth - 2 * cardPadding - buyIconSize - 8 - totalRight - totalWidth - 10 - countWidth - 8
			row.name:SetWidth(nameWidth)
			y = place(row, y, math.max(buyRowHeight, Style.LineCount(captionMeasure, name, nameWidth) * 18 + 10))
		end
		hideFrom(buyRows, #shoppingRows + 1)
		return y
	end

	-- The reagents and kits of the picks and of the list, searched at AH on a click.
	-- The picks first; the list, so its missing prices come in too.
	local noRange = { isRange = true, entries = {} }
	local function checkRequests()
		local checkedRows = Planner.EnchantPickRows(state.pickList)
		for _, section in ipairs(Planner.EnchantSections(not isSearch() and state.slot or nil, state.ownership.weights, search:GetText(), state.ownership.classFile)) do
			for _, entry in ipairs(section.entries) do checkedRows[#checkedRows + 1] = { option = entry.option, count = 1 } end
		end
		return Planner.GearCheckRequests(noRange, state.ownership, checkedRows)
	end
	local checkButton = Style.Button(view, "Check AH", "secondary", function()
		if Planner.StartGearCheck(checkRequests(), "enchants") then redraw() end
	end, "auction")
	checkButton:SetPoint("RIGHT", view, "TOPRIGHT", 0, gap + 16)
	Style.SetTooltip(checkButton, function()
		return "Check AH", not Planner.isAuctionHouseOpen and "Open the Auction House"
			or string.format("Searches %d items: your picks and this list.", #checkRequests().itemIDs)
	end)

	-- The visit ends when the tab hides.
	view:HookScript("OnHide", function()
		state.litKey, state.shownLitKey, state.isCopyOpen = nil, nil, nil
		Planner.LightBagItems(nil)
		search:SetText("")
		search:ClearFocus()
		maxPerItem:Reset()
		newList()
	end)

	local function draw(plan, plannedGUID)
		-- Another planned character: a new visit with its own picks.
		if plannedGUID ~= state.plannedGUID or plan.classFile ~= state.classFile then
			state.plannedGUID, state.classFile, state.litKey, state.isCopyOpen = plannedGUID, plan.classFile, nil, nil
			newList()
		end
		local ownership = Planner.CollectOwnership(plan)
		state.ownership = ownership
		local pickList = Planner.EnchantPicks(Planner.PlanSettings(plannedGUID))
		local pickCounts, pickCountBySlot, enchantCount, kitCount, keyParts = {}, {}, 0, 0, {}
		for index, pick in ipairs(pickList) do
			pickCounts[pick.entry.key] = pick.count
			if pick.entry.option.isKit then kitCount = kitCount + pick.count else enchantCount = enchantCount + pick.count end
			pickCountBySlot[pick.entry.slot] = (pickCountBySlot[pick.entry.slot] or 0) + pick.count
			keyParts[index] = pick.entry.key .. "=" .. pick.count
		end
		local slots = Planner.EnchantSlots(ownership.classFile)
		local slot = slots[1]
		for _, candidate in ipairs(slots) do if candidate == Planner.WindowState().enchantShopSlot then slot = candidate end end
		local piecesBySlot = Planner.WornEnchantPieces(ownership)
		drawSlots(slots, not isSearch() and slot or nil, piecesBySlot, pickCountBySlot, ownership.isClassPlan)
		drawList(slot, pickCounts, piecesBySlot)

		state.pickList, state.slot = pickList, slot
		local enchantRows = Planner.EnchantPickRows(pickList)
		local shoppingRows = orderBuyRows(Planner.GearShoppingRows(noRange, ownership, nil, enchantRows), table.concat(keyParts, ","))
		local messages = Planner.EnchantMessages(pickList)
		clearButton:SetShown(#pickList > 0)
		copyButton:SetShown(#pickList > 0)
		copyButton.hasKits = kitCount > 0
		copyButton:SetEnabled(#messages > 0)
		if #messages == 0 then state.isCopyOpen = nil end
		copyButton:SetActive(state.isCopyOpen == true)
		local y = drawCopy(state.isCopyOpen and messages or {}, 0)
		y = drawPicks(pickList, y)
		local toBuyHeight = drawToBuy(shoppingRows)
		-- The room is shared by what each needs; when both are too long each gets at least half.
		local room = picksCard:GetHeight() - 2 * headerHeight - 1
		local picksHeight = math.max(1, math.min(y, math.max(room / 2, room - toBuyHeight)))
		picks:SetHeight(picksHeight)
		toBuy:SetShown(#shoppingRows > 0)
		if #shoppingRows > 0 then place(buyHead, headerHeight + picksHeight, headerHeight) else buyHead:Hide() end
		toBuy:SetPoint("TOPLEFT", 0, -(2 * headerHeight + picksHeight))
		picks:SetContentHeight(y)
		toBuy:SetContentHeight(toBuyHeight)
		local watchedItemIDs, buyableRows = {}, {}
		for _, shoppingRow in ipairs(shoppingRows) do
			if not Planner.IsBindOnPickup(shoppingRow.itemID) then
				buyableRows[#buyableRows + 1] = shoppingRow
				if shoppingRow.buy > 0 then watchedItemIDs[#watchedItemIDs + 1] = shoppingRow.itemID end
			end
		end
		watch:SetShown(Planner.isAuctionHouseOpen)
		if Planner.isAuctionHouseOpen then watch:Fill(picksWidth - 2 * cardPadding - 80) end
		buyHead.tooltip = "Less what your bags, bank and mail hold." .. (ownership.bankSavedAt and "" or "\nBank not seen yet: open your bank once.")
		Planner.SetWatchedShoppingItems(picksCard, watchedItemIDs)
		local pickedParts = {}
		if enchantCount > 0 then pickedParts[1] = enchantCount .. (enchantCount == 1 and " enchant" or " enchants") end
		if kitCount > 0 then pickedParts[#pickedParts + 1] = kitCount .. (kitCount == 1 and " kit" or " kits") end
		buyBar.Refresh(#pickList == 0 and "Nothing picked" or table.concat(pickedParts, ", ") .. " picked",
			#pickList > 0 and buyableRows or nil)

		-- Only this view's own check: the other views' have their own owner.
		local answered, total = Planner.GearCheckProgress("enchants")
		local isChecking = answered ~= nil and answered < total
		checkButton:SetLabel(isChecking and ("Checking " .. answered .. " / " .. total) or "Check AH")
		checkButton:SetEnabled(Planner.isAuctionHouseOpen and not isChecking)
	end
	return view, draw
end
