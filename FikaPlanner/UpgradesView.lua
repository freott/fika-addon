-- The Gear tab's Upgrades view: what to buy for the level you are now. Left: a row per slot with its best buy, each with Buy.
-- Right: every piece for the picked slot that beats the worn one, for your level and the next five. No picks: the shopping
-- for later levels is the Leveling view's. The logic is GearUpgrades.lua.

local _, Planner = ...
local Style = Planner.Style
local gap = Style.gap
local panelWidth = 610
local headHeight, columnsHeight, padding = 48, 28, 14
local slotRowHeight, groupHeight, offerRowHeight, titleHeight, jumpHeight = 38, 28, 31, 29, 33
local buyWidth, priceWidth, gainWidth = 56, 64, 54
-- A row of the right list: the card less its edge and the scroll bar's room, which is most of the row's right margin.
local offerRowWidth = panelWidth - 2 - 14
-- The columns from the right edge of a row: Buy, the cost (a bar and the price), the upgrade (a bar and the percent).
-- The left list ends that much before the card's edge: its scroll bar stands there.
local slotsRight = 10
local slotColumns = { right = padding - slotsRight, costBar = 42, gainBar = 66, name = 152 }
local offerColumns = { right = 2, costBar = 58, gainBar = 84, name = 74 }
for _, columns in ipairs({ slotColumns, offerColumns }) do
	columns.cost = columns.right + buyWidth + 10
	columns.gain = columns.cost + columns.costBar + 8 + priceWidth + 12
	columns.nameEnd = columns.gain + columns.gainBar + 8 + gainWidth + 12
end
local slotLabels = { Finger = "Ring", Finger2 = "Ring", Trinket2 = "Trinket", MainHand = "Main Hand", OffHand = "Off Hand" }

function Planner.GearSlotLabel(rowKey, classFile)
	if rowKey == "Ranged" then return Planner.bowClasses[classFile] and "Ranged" or "Wand" end
	return slotLabels[rowKey] or rowKey
end

-- A piece's name in its quality color, its suffix always whole.
local measures = {}
local function createName(parent, size)
	local name = CreateFrame("Frame", nil, parent)
	name:SetHeight(20)
	name.base = Style.Text(name, size)
	name.base.mayShorten = true
	name.base:SetPoint("LEFT")
	name.suffix = Style.Text(name, size)
	name.suffix:SetPoint("LEFT", name.base, "RIGHT")
	-- One hidden text per size, so every row shares its kept widths.
	if not measures[size] then
		measures[size] = Style.Text(name, size)
		measures[size]:Hide()
	end
	local measure = measures[size]
	-- room: the width it may take. Returns the width it takes.
	function name:Fill(offer, room)
		local base, suffix, quality = Planner.GearOfferName(offer)
		local suffixWidth = suffix ~= "" and Style.StringWidth(measure, suffix) or 0
		local baseWidth = Style.StringWidth(measure, base)
		local fits = baseWidth + suffixWidth <= room
		if not fits then baseWidth = math.max(1, room - suffixWidth) end
		self.base:SetText(base)
		-- A width only when it is cut: the game cuts a text of exactly its own width too.
		self.base:SetWidth(fits and 0 or baseWidth)
		self.suffix:SetText(suffix)
		Style.SetQualityColor(self.base, quality)
		Style.SetQualityColor(self.suffix, quality)
		self:SetWidth(baseWidth + suffixWidth)
		return baseWidth + suffixWidth
	end
	return name
end

-- A click on Buy or Craft: Buy asks AH for the piece, Craft buys the next thing the craft still needs.
local function onBuyClick(button)
	local state = button.craftState
	if state then
		if state.mode == "ah" then
			Planner.StartPurchase(state.purchase)
		elseif state.mode == "vendor" then
			Planner.BuyFromMerchant(state.offers)
			-- Off until the bags show it, so a second click never buys it twice.
			button.craftState = nil
			button:SetEnabled(false)
		end
		Planner.RequestRefresh("buy")
	elseif button.offer.kind == "buy" then
		Planner.StartPurchase(button.request)
	end
end

-- New prices sort the lists again. While the mouse is on a Buy that can still be clicked they wait, so a click never lands on
-- another piece: the views skip that redraw, and the mouse leaving asks for it.
local hoveredBuy, isDrawSkipped = nil, false
function Planner.SkipsGearRedraw()
	if not (hoveredBuy and hoveredBuy:IsVisible() and hoveredBuy:IsEnabled()) or Planner.BuyBlocker()
		or hoveredBuy.waitingFor and Planner.IsBoughtSince(hoveredBuy.waitingFor) then return false end
	isDrawSkipped = true
	return true
end

function Planner.CreateGearBuyButton(parent, height)
	local button = Style.Button(parent, "Buy", "outline", onBuyClick, nil, height)
	button:SetWidth(buyWidth)
	Style.SetTooltip(button, function(self) return self.tooltipTitle, self.tooltipText end)
	button:HookScript("OnEnter", function(self) hoveredBuy = self end)
	button:HookScript("OnLeave", function(self)
		if hoveredBuy == self then hoveredBuy = nil end
		if isDrawSkipped then
			isDrawSkipped = false
			Planner.RequestRefresh("listings")
		end
	end)
	function button:Fill(offer, upgrades)
		self.offer, self.craftState, self.request, self.tooltipTitle, self.tooltipText = offer, nil, nil, nil, nil
		local blocker
		if offer.kind == "craft" then
			self.craftState = Planner.GearCraftBuyState(offer, upgrades)
			self.waitingFor = self.craftState and self.craftState.purchase
			blocker = not self.craftState and "You have all it takes" or not self.craftState.isEnabled and (self.craftState.blocker or self.craftState.title) or nil
			self.tooltipTitle = self.craftState and self.craftState.label or "Craft"
			self.tooltipText = blocker
			self:SetLabel("Craft")
			self:SetEnabled(self.craftState ~= nil and self.craftState.isEnabled)
		else
			self.request = Planner.GearOfferPurchase(offer, Planner.GearOfferFullName(offer))
			self.waitingFor = self.request
			blocker = Planner.BuyBlocker()
			self.tooltipTitle, self.tooltipText = blocker and "Buy" or nil, blocker
			self:SetLabel("Buy")
			self:SetEnabled(blocker == nil)
		end
		self:SetWidth(buyWidth)
	end
	return button
end

-- What both lists show of a piece: icon, name, a hammer on a craft, the upgrade, then the cost with Buy, or how it is had.
local function addOfferParts(row, columns, iconSize, nameSize)
	row.columns = columns
	-- A piece you got: a green fill and edge.
	row.got = CreateFrame("Frame", nil, row)
	row.got:SetAllPoints(row)
	row.got:SetFrameLevel(row:GetFrameLevel())
	Style.Fill(row.got, "BACKGROUND", "green", 0.13):SetAllPoints(row.got)
	Style.Border(row.got, "green", 0.55)
	row.line = Style.Hairline(row, 0.065)
	row.line:SetPoint("TOPLEFT")
	row.line:SetPoint("TOPRIGHT")
	row.icon = Style.Icon(row, iconSize)
	row.icon:SetPoint("LEFT", columns.name - iconSize - 10, 0)
	row.name = createName(row, nameSize)
	row.name:SetPoint("LEFT", columns.name, 0)
	row.hammer = Style.Glyph(row, "hammer", 14, "textDim")
	row.gainBar = Style.Bar(row, 8, "upgradeSmall")
	row.gainBar:SetWidth(columns.gainBar)
	row.gainBar:SetPoint("RIGHT", -(columns.gain + gainWidth + 8), 0)
	row.gain = Style.Text(row, Style.size.body, "upgradeSmall", true)
	row.gain:SetPoint("RIGHT", -columns.gain, 0)
	row.cost = Style.CostBar(row, columns.costBar, priceWidth)
	row.cost:SetPoint("RIGHT", -columns.cost, 0)
	row.buy = Planner.CreateGearBuyButton(row, 26)
	row.buy:SetPoint("RIGHT", -columns.right, 0)
	row.tail = Style.Text(row, nameSize, "textDim")
	row.tail:SetPoint("RIGHT", -columns.right, 0)
	row.offerParts = { row.icon, row.name, row.gainBar, row.gain }
	row:HookScript("OnEnter", function(self) if self.offer then Planner.ShowGearOfferTooltip(self, self.offer, self.tooltipAnchor) end end)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function hideOfferParts(row)
	row.offer = nil
	for _, part in ipairs(row.offerParts) do part:Hide() end
	for _, part in ipairs({ row.hammer, row.cost, row.buy, row.tail }) do part:Hide() end
	row.got:Hide()
end

-- nameRoom: the width for the name and what stands after it.
local function fillOfferParts(row, offer, upgrades, nameRoom)
	row.offer = offer
	for _, part in ipairs(row.offerParts) do part:Show() end
	row.icon:SetIcon(C_Item.GetItemIconByID(offer.itemID), (select(3, Planner.GearOfferName(offer))))
	local isCraft = offer.kind == "craft" and not offer.place
	local nameWidth = row.name:Fill(offer, nameRoom - (isCraft and 22 or 0))
	row.hammer:SetShown(isCraft)
	row.hammer:SetPoint("LEFT", row.columns.name + nameWidth + 8, 0)
	local gainColor = Planner.GearGainColor(offer.gain)
	row.gainBar:SetFillColor(gainColor)
	row.gainBar:SetProgress(math.max(0.04, math.min(1, offer.gain)))
	row.gain:SetText(Planner.GearGainText(offer.gain))
	Style.SetTextColor(row.gain, gainColor)
	row.got:SetShown(offer.place ~= nil)
	local isForSale = not offer.place and (offer.kind == "buy" or offer.kind == "craft")
	row.cost:SetShown(isForSale)
	row.buy:SetShown(isForSale)
	row.tail:SetShown(not isForSale)
	if isForSale then
		row.cost:Set(offer.price, GetMoney(), offer.price and Style.GoldText(offer.price) or Style.Colorize("amber", "No price yet"))
		row.buy:Fill(offer, upgrades)
	else
		row.tail:SetText(offer.place and Planner.GearPlaceText(offer.place) or Planner.GearSourceLabel(offer))
		Style.SetTextColor(row.tail, offer.place and "green" or "textDim")
	end
end

-- A column title of a card, x from its left edge.
local function columnHead(parent, text, x, colorName)
	local head = Style.Text(parent, Style.size.caption, colorName or "textDim")
	head:SetPoint("LEFT", parent, "TOPLEFT", x, -headHeight - columnsHeight / 2)
	head:SetText(text)
	return head
end

-- The sorts of the right list: a click on a head sorts by it, another click turns it around.
local sorts = {
	level = { startsUp = false, value = function(offer) return offer.start end },
	gain = { startsUp = false, value = function(offer) return math.floor(offer.gain * 100 + 0.5) end },
	cost = { startsUp = true, value = function(offer) return offer.price end },
}

-- Builds the view in parent; Check AH goes on the switch's line above it. Returns the view and draw(plan).
function Planner.BuildUpgradesView(parent)
	local view = CreateFrame("Frame", nil, parent)
	local slotsCard, offersCard = Style.Card(view), Style.Card(view)
	offersCard:SetPoint("TOPRIGHT")
	offersCard:SetPoint("BOTTOMRIGHT")
	offersCard:SetWidth(panelWidth)
	slotsCard:SetPoint("TOPLEFT")
	slotsCard:SetPoint("BOTTOMRIGHT", offersCard, "BOTTOMLEFT", -gap, 0)
	-- What lives for one visit: the picked slot, the folded titles, the sort, and the most a piece may cost.
	local state
	local function resetVisit() state = { folded = {}, sortKey = "gain", isSortedUp = false } end
	resetVisit()

	local check = Style.Button(view, "Check AH", "secondary", function(self) self.checkState.Start() end, "reset")
	check:SetPoint("BOTTOMRIGHT", view, "TOPRIGHT", 0, gap)
	Style.SetTooltip(check, function(self) return "Check AH", self.checkState and self.checkState.GetTooltip() end)

	----------------------------------------------------------------------------------------------------
	-- Left: a row per slot
	----------------------------------------------------------------------------------------------------
	local maxPerItem = Style.MaxPerItem(slotsCard, function() Planner.RefreshWindow() end)
	maxPerItem:SetPoint("TOPLEFT", padding, -8)
	local money = Style.Text(slotsCard, Style.size.body, "text", true)
	money:SetPoint("RIGHT", slotsCard, "TOPRIGHT", -padding, -headHeight / 2)
	local moneyLabel = Style.Text(slotsCard, Style.size.body, "textDim")
	moneyLabel:SetPoint("RIGHT", money, "LEFT", -8, 0)
	moneyLabel:SetText("Your gold")
	columnHead(slotsCard, "Slot", padding)
	columnHead(slotsCard, "Best buy", slotColumns.name - 38)
	-- The bars of the rows start under their titles; the card is as wide as the room beside the right one.
	local gainHead, costHead = columnHead(slotsCard, "Upgrade", 0, "title"), columnHead(slotsCard, "Cost", 0)
	local gainArrow = Style.Glyph(slotsCard, "chevron", 12, "title")
	gainArrow:SetPoint("LEFT", gainHead, "RIGHT", 5, 0)
	local function placeHeads(width)
		gainHead:SetPoint("LEFT", slotsCard, "TOPLEFT", width - slotColumns.gain - gainWidth - 8 - slotColumns.gainBar, -headHeight - columnsHeight / 2)
		costHead:SetPoint("LEFT", slotsCard, "TOPLEFT", width - slotColumns.cost - priceWidth - 8 - slotColumns.costBar, -headHeight - columnsHeight / 2)
	end
	local slotsArea = Style.ScrollArea(slotsCard)
	slotsArea:SetPoint("TOPLEFT", 0, -headHeight - columnsHeight)
	slotsArea:SetPoint("BOTTOMRIGHT", -slotsRight, 4)
	-- The first draw can come before the cards have their size.
	slotsCard:SetScript("OnSizeChanged", function() Planner.RequestRefresh("layout") end)
	local slotRows, groupTexts = {}, {}
	local function slotRowAt(index)
		local row = slotRows[index]
		if row then return row end
		row = CreateFrame("Button", nil, slotsArea.content)
		row.isUpgradeSlotRow, row.tooltipAnchor = true, "ANCHOR_RIGHT"
		row:SetHeight(slotRowHeight)
		row.selection = Style.Fill(row, "BACKGROUND", "white", 0.09)
		row.selection:SetAllPoints(row)
		Style.AddHighlight(row, 0.05)
		row.label = Style.Text(row, Style.size.body, "textDim")
		row.label:SetPoint("LEFT", padding, 0)
		row.arrow = Style.Glyph(row, "chevron", 12, "title")
		row.arrow:SetRotation(math.pi / 2)
		row.arrow:SetPoint("LEFT", slotColumns.name - 38 - 14, 0)
		addOfferParts(row, slotColumns, 28, Style.size.body)
		row.soon = Style.Text(row, Style.size.caption, "amber")
		row.soon:SetPoint("RIGHT", -slotColumns.nameEnd, 0)
		row.none = Style.Text(row, Style.size.body, "faint")
		row.none:SetPoint("LEFT", slotColumns.name - 38, 0)
		row.none:SetText("No upgrade")
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self, button)
			if self.offer and Planner.HandleGearOfferClick(self.offer, button) or button == "RightButton" then return end
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			state.isScrollToTop = state.rowKey ~= self.rowKey
			state.rowKey = self.rowKey
			Planner.RefreshWindow()
		end)
		slotRows[index] = row
		return row
	end
	local groupTitles = { { "best", "Best buys" }, { "soon", "Much better soon" }, { "small", "Small upgrades" }, { "none", "Nothing at AH" } }
	local function drawSlots(upgrades, groups, classFile)
		local width = slotsCard:GetWidth() - slotsRight
		placeHeads(width)
		local y, rowCount = 0, 0
		for index, title in ipairs(groupTitles) do
			local entries = groups[title[1]]
			local text = groupTexts[index]
			if not text then
				text = CreateFrame("Frame", nil, slotsArea.content)
				text:SetHeight(groupHeight)
				local line = Style.Hairline(text, 0.065)
				line:SetPoint("TOPLEFT")
				line:SetPoint("TOPRIGHT")
				text.label = Style.Text(text, Style.size.caption, "gold", true)
				text.label:SetPoint("LEFT", padding, 0)
				text.label:SetText(title[2])
				text.count = Style.Text(text, Style.size.caption, "faint")
				text.count:SetPoint("LEFT", text.label, "RIGHT", 8, 0)
				groupTexts[index] = text
			end
			text:SetShown(#entries > 0)
			if #entries > 0 then
				text:ClearAllPoints()
				text:SetPoint("TOPLEFT", 0, -y)
				text:SetWidth(width)
				text.count:SetText(tostring(#entries))
				y = y + groupHeight
			end
			for _, entry in ipairs(entries) do
				rowCount = rowCount + 1
				local row = slotRowAt(rowCount)
				local isPicked = entry.row.key == state.rowKey
				row.rowKey = entry.row.key
				row:Show()
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", 0, -y)
				row:SetWidth(width)
				row.label:SetText(Planner.GearSlotLabel(entry.row.key, classFile))
				row.label:SetFontObject(Style.FontObject(Style.size.body, isPicked))
				Style.SetTextColor(row.label, isPicked and "title" or "textDim")
				row.selection:SetShown(isPicked)
				row.arrow:SetShown(isPicked)
				row.none:SetShown(entry.offer == nil)
				local isSoon = entry.offer ~= nil and entry.offer.isNext
				row.soon:SetShown(isSoon)
				if isSoon then row.soon:SetText("level " .. entry.offer.start) end
				if entry.offer then
					fillOfferParts(row, entry.offer, upgrades, width - slotColumns.name - slotColumns.nameEnd - (isSoon and 64 or 0))
				else
					hideOfferParts(row)
				end
				y = y + slotRowHeight
			end
		end
		for index = rowCount + 1, #slotRows do slotRows[index]:Hide() end
		slotsArea:SetContentHeight(y)
	end

	----------------------------------------------------------------------------------------------------
	-- Right: every piece of the picked slot
	----------------------------------------------------------------------------------------------------
	local slotCaption = Style.Text(offersCard, Style.size.body, "gold", true)
	slotCaption:SetPoint("LEFT", offersCard, "TOPLEFT", padding, -headHeight / 2)
	local wornText = Style.Text(offersCard, Style.size.body, "textDim")
	wornText.mayShorten = true
	wornText:SetPoint("LEFT", slotCaption, "RIGHT", 14, 0)
	local sortHeads = {}
	local function sortHead(key, text, x)
		local head = CreateFrame("Button", nil, offersCard)
		head.sortKey = key
		head:SetHeight(columnsHeight)
		head.label = Style.Text(head, Style.size.caption, "textDim")
		head.label:SetPoint("LEFT")
		head.label:SetText(text)
		head.arrow = Style.Glyph(head, "chevron", 12, "title")
		head.arrow:SetPoint("LEFT", head.label, "RIGHT", 5, 0)
		-- Not sorted by it: a small arrow both ways.
		head.upArrow, head.downArrow = Style.Glyph(head, "chevron", 9, "faint"), Style.Glyph(head, "chevron", 9, "faint")
		head.upArrow:SetRotation(math.pi)
		head.upArrow:SetPoint("LEFT", head.label, "RIGHT", 6, 3)
		head.downArrow:SetPoint("LEFT", head.label, "RIGHT", 6, -3)
		head:SetWidth(math.ceil(head.label:GetStringWidth()) + 17)
		head:SetPoint("TOPLEFT", x, -headHeight)
		head:SetScript("OnEnter", function(self) Style.SetTextColor(self.label, "title") end)
		head:SetScript("OnLeave", function(self) Style.SetTextColor(self.label, state.sortKey == self.sortKey and "title" or "textDim") end)
		head:SetScript("OnClick", function()
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			if state.sortKey == key then state.isSortedUp = not state.isSortedUp else state.sortKey, state.isSortedUp = key, sorts[key].startsUp end
			state.isScrollToTop = true
			Planner.RefreshWindow()
		end)
		sortHeads[#sortHeads + 1] = head
	end
	sortHead("level", "Level", padding)
	sortHead("gain", "Upgrade", offerRowWidth - offerColumns.gain - gainWidth - 8 - offerColumns.gainBar)
	sortHead("cost", "Cost", offerRowWidth - offerColumns.cost - priceWidth - 8 - offerColumns.costBar)

	local listArea = CreateFrame("Frame", nil, offersCard)
	listArea:SetPoint("TOPLEFT", 0, -headHeight - columnsHeight)
	listArea:SetPoint("BOTTOMRIGHT", -2, 4)
	local shownUpgrades
	local function fillRow(row, data)
		if not row.columns then
			row.isUpgradeOfferRow, row.tooltipAnchor = true, "ANCHOR_LEFT"
			Style.AddHighlight(row, 0.05)
			addOfferParts(row, offerColumns, 24, Style.size.caption)
			row.level = Style.Text(row, Style.size.caption, "textDim")
			row.level:SetPoint("LEFT", padding, 0)
			row.fold = Style.Glyph(row, "chevron", 12, "gold")
			row.title = Style.Text(row, Style.size.caption, "gold", true)
			row.count = Style.Text(row, Style.size.caption, "faint")
			row.count:SetPoint("LEFT", row.title, "RIGHT", 8, 0)
			row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			row:SetScript("OnClick", function(self, button)
				if self.offer then Planner.HandleGearOfferClick(self.offer, button) return end
				if button ~= "LeftButton" then return end
				PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
				state.folded[self.foldKey] = not state.folded[self.foldKey] or nil
				Planner.RefreshWindow()
			end)
		end
		row.foldKey = data.foldKey
		local isTitle = data.offer == nil
		for _, part in ipairs({ row.fold, row.title, row.count }) do part:SetShown(isTitle) end
		row.level:SetShown(not isTitle)
		if isTitle then
			hideOfferParts(row)
			local left = data.isPart and 34 or padding
			local colorName = data.isPart and "textDim" or "gold"
			Style.SetGlyph(row.fold, "chevron", colorName)
			row.fold:SetRotation(state.folded[data.foldKey] and math.pi / 2 or 0)
			row.fold:SetPoint("LEFT", left, 0)
			row.title:SetPoint("LEFT", left + 20, 0)
			row.title:SetText(data.title)
			Style.SetTextColor(row.title, data.isPart and "text" or "gold")
			row.count:SetText(tostring(data.count))
		else
			row.level:SetText(tostring(data.offer.start))
			fillOfferParts(row, data.offer, shownUpgrades, offerRowWidth - offerColumns.name - offerColumns.nameEnd)
		end
	end
	local listView = CreateScrollBoxListLinearView()
	listView:SetElementExtentCalculator(function(_, data) return data.height end)
	listView:SetElementInitializer("Button", fillRow)
	local list = Style.ScrollList(listArea, listView, true)

	-- The next levels' title while it is below the view: at the bottom edge, a click jumps to it.
	local jump = CreateFrame("Button", nil, offersCard)
	jump:SetHeight(jumpHeight)
	jump:SetPoint("BOTTOMLEFT", 1, 1)
	jump:SetPoint("BOTTOMRIGHT", -1, 1)
	jump:SetFrameLevel(offersCard:GetFrameLevel() + 20)
	-- Round at the bottom like the card, square at the top.
	Style.RoundedFill(jump, Style.radius.card):SetColor("panel", 1)
	local jumpTop = Style.Fill(jump, "BACKGROUND", "panel", 1)
	jumpTop:SetPoint("TOPLEFT")
	jumpTop:SetPoint("BOTTOMRIGHT", 0, Style.radius.card)
	Style.AddHighlight(jump, 0.06)
	local jumpLine = Style.Hairline(jump, 0.16)
	jumpLine:SetPoint("TOPLEFT")
	jumpLine:SetPoint("TOPRIGHT")
	local jumpArrow = Style.Glyph(jump, "arrow", 14, "gold")
	jumpArrow:SetRotation(-math.pi / 2)
	jumpArrow:SetPoint("LEFT", padding, 0)
	jump.title = Style.Text(jump, Style.size.caption, "gold", true)
	jump.title:SetPoint("LEFT", padding + 20, 0)
	jump.count = Style.Text(jump, Style.size.caption, "faint")
	jump.count:SetPoint("LEFT", jump.title, "RIGHT", 8, 0)
	jump:Hide()
	local nextTitleTop
	local function placeJump()
		jump:SetShown(nextTitleTop ~= nil and nextTitleTop + titleHeight > (list:GetDerivedScrollOffset() or 0) + listArea:GetHeight())
	end
	jump:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		list:ScrollToElementDataByPredicate(function(data) return data.foldKey == "next" end, ScrollBoxConstants.AlignBegin, nil, ScrollBoxConstants.NoScrollInterpolation)
		placeJump()
	end)
	list:RegisterCallback("OnScroll", placeJump, jump)

	-- The pieces of the picked slot in the order of the sort, in four parts, made once per change of what they read.
	local partNames = { "nowBoe", "nowBop", "nextBoe", "nextBop" }
	local parts
	local function partsOf(upgrades, row)
		local key = table.concat({ row.key, state.sortKey, tostring(state.isSortedUp), tostring(maxPerItem.maxCopper) }, ":")
		if parts and parts.upgrades == upgrades and parts.key == key then return parts end
		parts = { upgrades = upgrades, key = key, nowBoe = {}, nowBop = {}, nextBoe = {}, nextBop = {} }
		for _, offer in ipairs(Planner.GearRowOffers(upgrades, row)) do
			if offer.place or not (maxPerItem.maxCopper and offer.price and offer.price > maxPerItem.maxCopper) then
				table.insert(parts[(offer.isNext and "next" or "now") .. (offer.isBoe and "Boe" or "Bop")], offer)
			end
		end
		local valueOf, isUp = sorts[state.sortKey].value, state.isSortedUp
		for _, name in ipairs(partNames) do
			for _, offer in ipairs(parts[name]) do offer.sortValue = valueOf(offer) end
		end
		local function isBefore(left, right)
			local leftValue, rightValue = left.sortValue, right.sortValue
			if leftValue ~= rightValue then
				-- What has no price goes last, whichever way the sort goes.
				if not leftValue or not rightValue then return leftValue ~= nil end
				if isUp then return leftValue < rightValue end
				return leftValue > rightValue
			end
			local leftGain, rightGain = sorts.gain.value(left), sorts.gain.value(right)
			if leftGain ~= rightGain then return leftGain > rightGain end
			if left.price ~= right.price then return (left.price or math.huge) < (right.price or math.huge) end
			return tostring(left.key) < tostring(right.key)
		end
		for _, name in ipairs(partNames) do table.sort(parts[name], isBefore) end
		return parts
	end
	local function drawOffers(upgrades, classFile)
		local row = upgrades.rowByKey[state.rowKey]
		for _, head in ipairs(sortHeads) do
			local isSorted = head.sortKey == state.sortKey
			Style.SetTextColor(head.label, isSorted and "title" or "textDim")
			head.arrow:SetShown(isSorted)
			head.upArrow:SetShown(not isSorted)
			head.downArrow:SetShown(not isSorted)
			head.arrow:SetRotation(state.isSortedUp and math.pi or 0)
		end
		slotCaption:SetShown(row ~= nil)
		wornText:SetShown(row ~= nil)
		if row then
			slotCaption:SetText(Planner.GearSlotLabel(row.key, classFile):upper())
			local wornLink = row.worn and row.worn.link
			local wornName = row.worn and (wornLink and wornLink:match("%[(.-)%]") or C_Item.GetItemInfo(row.worn.itemID))
			wornText:SetText(wornName and "You wear " .. wornName or "")
			wornText:SetWidth(panelWidth - 2 * padding - 14 - math.ceil(slotCaption:GetStringWidth()))
		end
		local rows, signature, y = {}, { state.rowKey or "", state.sortKey, tostring(state.isSortedUp) }, 0
		nextTitleTop = nil
		local function add(data)
			rows[#rows + 1] = data
			signature[#signature + 1] = data.foldKey and data.foldKey .. (state.folded[data.foldKey] and "-" or "+") or tostring(data.offer.key)
			y = y + data.height
		end
		local shown = row and partsOf(upgrades, row)
		local function addLevels(foldKey, title, boe, bop)
			if #boe + #bop == 0 then return end
			if foldKey == "next" then
				nextTitleTop = y
				jump.title:SetText(title)
				jump.count:SetText(tostring(#boe + #bop))
			end
			add({ foldKey = foldKey, title = title, count = #boe + #bop, height = titleHeight })
			if state.folded[foldKey] then return end
			for _, part in ipairs({ { "BoE", boe }, { "BoP", bop } }) do
				if #part[2] > 0 then
					local partKey = foldKey .. part[1]
					add({ foldKey = partKey, title = part[1], count = #part[2], height = groupHeight, isPart = true })
					for _, offer in ipairs(state.folded[partKey] and {} or part[2]) do add({ offer = offer, height = offerRowHeight }) end
				end
			end
		end
		if shown then
			addLevels("now", "Current level", shown.nowBoe, shown.nowBop)
			addLevels("next", upgrades.to > upgrades.level + 1 and ("Level " .. upgrades.level + 1 .. " to " .. upgrades.to) or ("Level " .. upgrades.to), shown.nextBoe, shown.nextBop)
		end
		shownUpgrades = upgrades
		Style.ShowListData(list, table.concat(signature, ","), rows, function() return CreateDataProvider(rows) end, fillRow)
		if state.isScrollToTop then list:ScrollToBegin(ScrollBoxConstants.NoScrollInterpolation) end
		state.isScrollToTop = nil
		placeJump()
	end

	view:HookScript("OnHide", function()
		resetVisit()
		maxPerItem:Reset()
	end)

	return view, function(plan)
		local planKey = tostring(Planner.GearPlanKey(plan)) .. ":" .. tostring(plan.classFile) .. ":" .. tostring(plan.specName)
		if state.isDrawn and state.planKey == planKey and Planner.SkipsGearRedraw() then return end
		local upgrades = Planner.GearUpgrades(plan)
		if state.planKey ~= planKey or not state.isDrawn then
			if state.isDrawn then maxPerItem:Reset() end
			resetVisit()
			state.planKey, state.isDrawn, state.isScrollToTop = planKey, true, true
			slotsArea:ScrollToTop()
		end
		money:SetText(Style.GoldText(GetMoney()))
		local groups = Planner.GearBestBuys(upgrades, maxPerItem.maxCopper)
		-- The first row, until the player picks one.
		if not upgrades.rowByKey[state.rowKey] then
			state.rowKey = nil
			for _, title in ipairs(groupTitles) do
				if not state.rowKey and groups[title[1]][1] then state.rowKey = groups[title[1]][1].row.key end
			end
		end
		drawSlots(upgrades, groups, plan.classFile)
		drawOffers(upgrades, plan.classFile)
		check.checkState = Planner.GearCheckState("upgrades", upgrades.isReady and function() return Planner.GearUpgradeRequests(upgrades) end or nil)
		check:SetLabel(check.checkState.label)
		check:SetEnabled(check.checkState.isEnabled)
	end
end
