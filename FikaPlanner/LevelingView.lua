-- The Gear tab's Leveling view: the plan for the levels to come. Left: a timeline with a row per slot, what you wear, what you picked and the
-- good buys as blocks as long as you wear them, and a gold handle for the level to shop up to. A click on a row opens its list on the
-- right: every piece AH sells for it up to that level. The bar at the bottom buys the picks one after another and
-- opens the shopping list over the timeline. The logic is GearLeveling.lua.

local _, Planner = ...
local Style = Planner.Style
local gap = Style.gap
local panelWidth, shoppingWidth, shoppingMaxHeight = 486, 690, 640
local headHeight, axisHeight, columnsHeight, padding = 48, 31, 28, 14
local labelWidth, plotMargin = 122, 12
local maxRowHeight, offerRowHeight, foldHeight, shoppingRowHeight = 41, 31, 29, 36
-- The timeline opens with this many levels after yours, and always some after the last one to shop for.
local shownLevels, levelsAfterShop = 18, 4
-- Dragged to the last level shown, one more comes this often.
local moreLevelSeconds = 0.12
-- Narrower than this for two digits, only every second or fifth level has its number.
local numberWidth = 28

-- A list row: the card less its edge and the scroll bar's room.
local offerRowWidth, shoppingRowWidth = panelWidth - 2 - 14, shoppingWidth - 2 - 14
local offerColumns = { right = 8, cost = 8, costBar = 48, priceWidth = 60, gain = 134, gainBar = 64, gainWidth = 54, name = 78, nameEnd = 270, isNarrow = true }
local shoppingColumns = { right = 30, cost = 96, costBar = 62, priceWidth = 64, name = 82, nameEnd = 344, slot = 246, slotWidth = 84, hasBuy = true }

local blockLooks = { worn = { "ink", 0.3, "white", 0 }, buy = { "white", 0.05, "white", 0.3 }, picked = { "gold", 0.16, "gold", 1 }, got = { "green", 0.14, "green", 1 } }

local function clickSound() PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end

-- A card's head over a column.
local function columnHead(parent, text, x, y)
	local head = Style.Text(parent, Style.size.caption, "textDim")
	head:SetPoint("LEFT", parent, "TOPLEFT", x, y)
	head:SetText(text)
	return head
end

----------------------------------------------------------------------------------------------------
-- The timeline
----------------------------------------------------------------------------------------------------
-- handlers: PickLevel(level), ShowMoreLevels(), EndDrag(), OpenRow(rowKey).
local function buildTimeline(card, handlers)
	local timeline = { rows = {}, blocks = {}, levels = {} }
	local measure = Style.Text(card, Style.size.caption)
	measure:Hide()
	-- The levels to shop for: a gold pill on their numbers, its end a handle to drag.
	local range = CreateFrame("Frame", nil, card)
	range:SetHeight(26)
	Style.RoundedFill(range, Style.radius.card):SetColor("gold", 0.2)
	Style.RoundedBorder(range, Style.radius.card, "gold", 1)
	local handle = CreateFrame("Button", nil, card)
	handle.isShopHandle = true
	-- Wider than it looks, so it is easy to catch.
	handle:SetSize(22, axisHeight)
	handle:SetFrameLevel(card:GetFrameLevel() + 8)
	local grip = CreateFrame("Frame", nil, handle)
	grip:SetSize(8, 24)
	grip:SetPoint("CENTER")
	Style.RoundedFill(grip, Style.radius.box):SetColor("gold", 1)
	Style.SetTooltip(handle, function()
		return "Shop levels " .. timeline.level .. " to " .. timeline.shopTo, "Drag to change. Click a level to shop up to it."
	end)
	local function cursorX() return GetCursorPosition() / card:GetEffectiveScale() - (card:GetLeft() or 0) end
	-- How far the press was from the handle's middle, so the press itself moves nothing.
	local dragShift, nextMoreAt = 0, 0
	local function endDrag()
		if not timeline.isDragged then return end
		handle:SetScript("OnUpdate", nil)
		timeline.isDragged = false
		handlers.EndDrag()
	end
	local function followCursor()
		-- A fight ends the drag where it is.
		if InCombatLockdown() then endDrag() return end
		local level = timeline.level + math.floor((cursorX() - dragShift - labelWidth) / timeline.levelWidth + 0.5) - 1
		level = math.max(timeline.level, math.min(timeline.to, level))
		if level == timeline.to and timeline.to < timeline.last and GetTime() >= nextMoreAt then
			nextMoreAt = GetTime() + moreLevelSeconds
			handlers.ShowMoreLevels()
		elseif level ~= timeline.shopTo then
			handlers.PickLevel(level)
		end
	end
	handle:SetScript("OnMouseDown", function(self)
		if InCombatLockdown() or not timeline.levelWidth then return end
		GameTooltip:Hide()
		dragShift = cursorX() - (labelWidth + (timeline.shopTo - timeline.level + 1) * timeline.levelWidth)
		timeline.isDragged = true
		self:SetScript("OnUpdate", followCursor)
	end)
	handle:SetScript("OnMouseUp", endDrag)
	handle:SetScript("OnHide", endDrag)

	local function levelAt(index)
		local button = timeline.levels[index]
		if button then return button end
		button = CreateFrame("Button", nil, card)
		button.isShopLevel = true
		button:SetHeight(axisHeight)
		button:SetFrameLevel(card:GetFrameLevel() + 4)
		button.label = Style.Text(button, Style.size.body, "textDim")
		button.label:SetPoint("CENTER")
		button:SetScript("OnEnter", function(self) if self.level > timeline.shopTo then Style.SetTextColor(self.label, "text") end end)
		button:SetScript("OnLeave", function(self) Style.SetTextColor(self.label, self.level <= timeline.shopTo and "gold" or "textDim") end)
		button:SetScript("OnClick", function(self)
			clickSound()
			handlers.PickLevel(self.level)
		end)
		timeline.levels[index] = button
		return button
	end
	local function rowAt(index)
		local row = timeline.rows[index]
		if row then return row end
		row = CreateFrame("Button", nil, card)
		row.isTimelineRow = true
		row:SetFrameLevel(card:GetFrameLevel() + 1)
		row.line = Style.Hairline(row, 0.065)
		row.line:SetPoint("TOPLEFT")
		row.line:SetPoint("TOPRIGHT")
		-- The open one is lit from end to end.
		row.selection = CreateFrame("Frame", nil, row)
		row.selection:SetAllPoints(row)
		row.selection:SetFrameLevel(row:GetFrameLevel())
		Style.Fill(row.selection, "BACKGROUND", "white", 0.18):SetAllPoints(row.selection)
		Style.Border(row.selection, "white", 0.7)
		Style.AddHighlight(row, 0.05)
		row.label = Style.Text(row, Style.size.body, "textDim")
		row.label:SetPoint("LEFT", padding, 0)
		row.arrow = Style.Glyph(row, "chevron", 12, "title")
		row.arrow:SetRotation(math.pi / 2)
		row.arrow:SetPoint("LEFT", labelWidth - 17, 0)
		row.nothing = Style.Text(row, Style.size.caption, "faint")
		row.nothing:SetPoint("LEFT", labelWidth + 7, 0)
		row.nothing:SetText("Nothing at AH")
		row:SetScript("OnClick", function(self)
			clickSound()
			handlers.OpenRow(self.rowKey)
		end)
		timeline.rows[index] = row
		return row
	end
	local function blockAt(index)
		local block = timeline.blocks[index]
		if block then return block end
		block = CreateFrame("Button", nil, card)
		block.isTimelineBlock = true
		block:SetFrameLevel(card:GetFrameLevel() + 4)
		-- Its own ground, so the light of the open row does not wash it out.
		Style.RoundedFill(block, Style.radius.control):SetColor("panel2", 1)
		block.fill = Style.RoundedFill(block, Style.radius.control, "BORDER")
		block.border = Style.RoundedBorder(block, Style.radius.control, "white", 0)
		Style.AddHighlight(block, 0.06)
		block.icon = Style.Icon(block, 28)
		block.name = Style.Text(block, Style.size.caption)
		block.gain = Style.Text(block, Style.size.caption, "upgradeSmall", true)
		block.cost = Style.Text(block, Style.size.caption)
		block.hammer = Style.Glyph(block, "hammer", 13, "textDim")
		block.hammer:SetPoint("LEFT", block.cost, "RIGHT", 5, 0)
		block:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		block:SetScript("OnClick", function(self, button)
			if self.offer then
				if Planner.HandleGearOfferClick(self.offer, button) then return end
			elseif button == "RightButton" then
				Planner.SearchItemAtAuction(self.worn.itemID)
				return
			elseif IsModifiedClick() then
				local link = self.worn.link or select(2, C_Item.GetItemInfo(self.worn.itemID))
				if link then HandleModifiedItemClick(link) end
				return
			end
			clickSound()
			-- Its list goes up to the level to shop for: one after it moves the handle there.
			if self.offer and self.from > timeline.shopTo then handlers.PickLevel(self.from) end
			handlers.OpenRow(self.rowKey)
		end)
		block:HookScript("OnEnter", function(self)
			if self.offer then
				Planner.ShowGearOfferTooltip(self, self.offer, "ANCHOR_RIGHT")
			else
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				Planner.SetPieceTooltip(self.worn)
			end
			Style.AddTooltipBlock({ { self.to > self.from and ("Level " .. self.from .. " to " .. self.to) or ("Level " .. self.from), nil, "textDim" } })
		end)
		block:SetScript("OnLeave", function() GameTooltip:Hide() end)
		timeline.blocks[index] = block
		return block
	end

	-- What a block shows of its piece: the name over the upgrade and the cost where both lines fit, else the numbers over each other, else the icon.
	-- isAfterShop: after the level to shop for, so not what the buttons pick and buy: a fainter ground and edge.
	local function fillBlock(block, step, offer, width, height, isAfterShop)
		local look, share = blockLooks[step.state], isAfterShop and 0.4 or 1
		block.fill:SetColor(look[1], look[2] * share)
		block.border:SetColor(look[3], look[4] * share)
		local iconSize = math.max(1, math.min(28, height - 8, width - 4))
		block.icon:SetSize(iconSize, iconSize)
		local nameText, quality
		if offer then
			nameText, quality = Planner.GearOfferFullName(offer), (select(3, Planner.GearOfferName(offer)))
		else
			local worn = step.piece
			local name, _, itemQuality = C_Item.GetItemInfo(worn.link or worn.itemID)
			if not name then Planner.RequestItemData(worn.itemID) end
			nameText, quality = worn.link and worn.link:match("%[(.-)%]") or name or "", itemQuality
		end
		block.icon:SetIcon(C_Item.GetItemIconByID(step.piece.itemID), quality)
		local textLeft = 7 + iconSize + 8
		local room = width - textLeft - 7
		local isNameShown = Style.StringWidth(measure, nameText) <= room
		local gainWidth, costWidth = 0, 0
		if offer then
			local isCraft = offer.kind == "craft" and not offer.place
			local costText, costColor = nil, "text"
			if offer.place then costText, costColor = Planner.GearPlaceText(offer.place), "green"
			elseif offer.price then costText, costColor = Style.GoldText(offer.price), offer.price > GetMoney() and "redHi" or "text"
			else costText, costColor = Planner.GearSourceLabel(offer) or isCraft and "No price yet" or "None at AH", Planner.GearSourceLabel(offer) and "textDim" or "amber" end
			block.gain:SetText(Planner.GearGainText(offer.gain))
			Style.SetTextColor(block.gain, Planner.GearGainColor(offer.gain))
			block.cost:SetText(costText)
			Style.SetTextColor(block.cost, costColor)
			gainWidth, costWidth = math.ceil(block.gain:GetStringWidth()), math.ceil(block.cost:GetStringWidth()) + (isCraft and 18 or 0)
			block.hammer:SetShown(isCraft)
		end
		-- Two lines, the upgrade beside the cost; or the upgrade over the cost.
		local isTwoLines = isNameShown and offer ~= nil and gainWidth + 10 + costWidth <= room
		local isStacked = offer ~= nil and not isTwoLines and math.max(gainWidth, costWidth) <= room
		local hasText = isTwoLines or isStacked or offer == nil and isNameShown
		block.icon:ClearAllPoints()
		if hasText or not offer and width >= iconSize + 14 then block.icon:SetPoint("LEFT", 7, 0) else block.icon:SetPoint("CENTER") end
		block.icon:SetShown(iconSize >= 10)
		block.name:SetShown(isTwoLines or offer == nil and isNameShown)
		block.name:SetText(nameText)
		if offer then Style.SetQualityColor(block.name, quality) else Style.SetTextColor(block.name, "faint") end
		block.name:ClearAllPoints()
		block.name:SetPoint("LEFT", textLeft, offer and 8 or 0)
		block.gain:SetShown(isTwoLines or isStacked)
		block.cost:SetShown(isTwoLines or isStacked)
		if not (isTwoLines or isStacked) then block.hammer:Hide() end
		block.gain:ClearAllPoints()
		block.cost:ClearAllPoints()
		block.gain:SetPoint("LEFT", textLeft, isTwoLines and -8 or 8)
		if isTwoLines then block.cost:SetPoint("LEFT", textLeft + gainWidth + 10, -8) else block.cost:SetPoint("LEFT", textLeft, -8) end
	end

	-- A redraw with the same plan, levels and size changes nothing.
	local drawn = {}
	function timeline.Draw(leveling, level, last, to, shopTo, rowKey, classFile)
		local width, height = card:GetWidth(), card:GetHeight()
		if drawn.leveling == leveling and drawn.to == to and drawn.shopTo == shopTo and drawn.rowKey == rowKey and drawn.width == width and drawn.height == height
			and drawn.itemDataVersion == Planner.itemDataVersion then return end
		drawn = { leveling = leveling, to = to, shopTo = shopTo, rowKey = rowKey, width = width, height = height, itemDataVersion = Planner.itemDataVersion }
		timeline.level, timeline.last, timeline.to, timeline.shopTo = level, last, to, shopTo
		local levelWidth = math.max(1, width - labelWidth - plotMargin) / (to - level + 1)
		timeline.levelWidth = levelWidth
		local function levelX(at) return labelWidth + (at - level) * levelWidth end
		range:SetPoint("TOPLEFT", card, "TOPLEFT", levelX(level) - 3, -headHeight - 2)
		range:SetWidth(math.max(18, levelX(shopTo + 1) - levelX(level) + 2))
		handle:SetPoint("CENTER", card, "TOPLEFT", levelX(shopTo + 1) - 1, -headHeight - axisHeight / 2 + 0.5)
		local every = levelWidth >= numberWidth and 1 or levelWidth * 2 >= numberWidth and 2 or 5
		for index = 1, to - level + 1 do
			local button, at = levelAt(index), level + index - 1
			button.level = at
			button:Show()
			button:SetPoint("TOPLEFT", card, "TOPLEFT", levelX(at), -headHeight)
			button:SetWidth(levelWidth)
			-- The last level to shop for always has its number, its neighbours give way.
			local isNumbered = at == shopTo or (at - level) % every == 0 and math.abs(at - shopTo) >= every
			button.label:SetText(isNumbered and tostring(at) or "")
			-- Clear of the handle at a narrow level's end.
			button.label:SetPoint("CENTER", at == shopTo and every > 1 and -4 or 0, 0)
			button.label:SetFontObject(Style.FontObject(every > 1 and Style.size.caption or Style.size.body, at <= shopTo))
			Style.SetTextColor(button.label, at <= shopTo and "gold" or "textDim")
		end
		for index = to - level + 2, #timeline.levels do timeline.levels[index]:Hide() end
		local rows = {}
		for _, row in ipairs(leveling.upgrades.rows) do
			if not leveling.isReady or Planner.IsGearRowShown(leveling, row) then rows[#rows + 1] = row end
		end
		local rowHeight = math.min(maxRowHeight, math.floor((height - headHeight - axisHeight - 2) / math.max(1, #rows)))
		local blockCount = 0
		for index, row in ipairs(rows) do
			local button, y = rowAt(index), headHeight + axisHeight + (index - 1) * rowHeight
			local isOpen = row.key == rowKey
			button.rowKey = row.key
			button:Show()
			button:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -y)
			button:SetPoint("TOPRIGHT", card, "TOPRIGHT", -1, -y)
			button:SetHeight(rowHeight)
			button.label:SetText(Planner.GearSlotLabel(row.key, classFile))
			button.label:SetFontObject(Style.FontObject(Style.size.body, isOpen))
			Style.SetTextColor(button.label, isOpen and "text" or "textDim")
			button.selection:SetShown(isOpen)
			button.arrow:SetShown(isOpen)
			button.nothing:SetShown(leveling.isReady and #leveling.stepsByRow[row.key] == 0 and next(row.piecesByLevel) == nil)
			-- No good buy for the last levels shown: there is no room to show it.
			local function isShown(step) return step.from <= to and not (step.state == "buy" and step.from > to - levelsAfterShop + 1 and to < last) end
			local steps = leveling.isReady and leveling.stepsByRow[row.key] or {}
			for stepIndex, step in ipairs(steps) do
				if isShown(step) then
					blockCount = blockCount + 1
					local block = blockAt(blockCount)
					local offer = Planner.GearStepOffer(leveling, row, step)
					-- Up to the next one that shows.
					local finish, nextIndex = math.min(step.to, to), stepIndex + 1
					while steps[nextIndex] and not isShown(steps[nextIndex]) do
						finish, nextIndex = math.min(steps[nextIndex].to, to), nextIndex + 1
					end
					block.rowKey, block.offer, block.worn, block.from, block.to, block.state = row.key, offer, step.piece, step.from, step.to, step.state
					block:Show()
					block:SetPoint("TOPLEFT", card, "TOPLEFT", levelX(step.from) + 1, -y - 2)
					local blockWidth = levelX(finish + 1) - levelX(step.from) - 3
					block:SetSize(blockWidth, rowHeight - 4)
					fillBlock(block, step, offer, blockWidth, rowHeight - 4, step.from > shopTo)
				end
			end
		end
		for index = #rows + 1, #timeline.rows do timeline.rows[index]:Hide() end
		for index = blockCount + 1, #timeline.blocks do timeline.blocks[index]:Hide() end
	end
	return timeline
end

----------------------------------------------------------------------------------------------------
-- The list of a slot
----------------------------------------------------------------------------------------------------
-- handlers: Close(), Toggle(offer), Sort(sort), ToggleWeaker(). Returns draw(leveling, row, to, state, classFile).
local function buildOffers(card, handlers)
	local caption = Style.Text(card, Style.size.body, "gold", true)
	caption:SetPoint("LEFT", card, "TOPLEFT", padding, -headHeight / 2)
	local count = Style.Text(card, Style.size.body, "textDim")
	count:SetPoint("LEFT", caption, "RIGHT", 12, 0)
	local close = Style.GlyphButton(card, "close", function() handlers.Close() end)
	close:SetPoint("RIGHT", card, "TOPRIGHT", -8, -headHeight / 2)
	local heads = Planner.CreateGearSortHeads(card, -headHeight, columnsHeight, { { "level", "Level", padding, true },
		{ "gain", "Upgrade", offerRowWidth - offerColumns.gain - offerColumns.gainWidth - 8 - offerColumns.gainBar, false },
		{ "cost", "Cost", offerRowWidth - offerColumns.cost - offerColumns.priceWidth - 8 - offerColumns.costBar, true } }, handlers.Sort)
	local area = CreateFrame("Frame", nil, card)
	area:SetPoint("TOPLEFT", 0, -headHeight - columnsHeight)
	area:SetPoint("BOTTOMRIGHT", -2, 4)
	local shownUpgrades, isWeakerOpen
	local function fillRow(row, data)
		if not row.columns then
			row.isLevelingOfferRow, row.tooltipAnchor = true, "ANCHOR_LEFT"
			Style.AddHighlight(row, 0.05)
			Planner.AddGearOfferParts(row, offerColumns, 24, Style.size.caption)
			row.level = Style.Text(row, Style.size.caption, "textDim")
			row.level:SetPoint("LEFT", padding, 0)
			row.fold = Style.Glyph(row, "chevron", 12, "gold")
			row.fold:SetPoint("LEFT", padding, 0)
			row.title = Style.Text(row, Style.size.caption, "gold", true)
			row.title:SetPoint("LEFT", padding + 20, 0)
			row.count = Style.Text(row, Style.size.caption, "faint")
			row.count:SetPoint("LEFT", row.title, "RIGHT", 8, 0)
			row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			row:SetScript("OnClick", function(self, button)
				if self.offer then
					if Planner.HandleGearOfferClick(self.offer, button) or self.offer.place then return end
					clickSound()
					handlers.Toggle(self.offer)
				elseif button == "LeftButton" then
					clickSound()
					handlers.ToggleWeaker()
				end
			end)
		end
		local isFold = data.offer == nil
		for _, part in ipairs({ row.fold, row.title, row.count }) do part:SetShown(isFold) end
		row.level:SetShown(not isFold)
		if isFold then
			row:HideOffer()
			row.fold:SetRotation(isWeakerOpen and 0 or math.pi / 2)
			row.title:SetText("Weaker than your plan")
			row.count:SetText(tostring(data.count))
		else
			row.level:SetText(tostring(data.offer.start))
			row:FillOffer(data.offer, shownUpgrades, offerRowWidth - offerColumns.name - offerColumns.nameEnd)
		end
	end
	local listView = CreateScrollBoxListLinearView()
	listView:SetElementExtentCalculator(function(_, data) return data.height end)
	listView:SetElementInitializer("Button", fillRow)
	local list = Style.ScrollList(area, listView, true)

	return function(leveling, row, to, state, classFile)
		local offers = Planner.GearLevelingOffers(leveling, row, to)
		local sortKey = state.sort.key .. tostring(state.sort.isUp)
		if offers.sortKey ~= sortKey then
			offers.sortKey = sortKey
			Planner.SortGearOffers(offers.better, state.sort)
			if offers.weakerOffers then Planner.SortGearOffers(offers.weakerOffers, state.sort) end
		end
		caption:SetText(Planner.GearSlotLabel(row.key, classFile):upper())
		count:SetText(#offers.better == 0 and "No upgrades" or #offers.better == 1 and "1 upgrade" or #offers.better .. " upgrades")
		heads.Show(state.sort)
		local rows, signature = {}, { row.key, sortKey }
		local function add(offer)
			rows[#rows + 1] = { offer = offer, height = offerRowHeight }
			signature[#signature + 1] = tostring(offer.key)
		end
		for _, offer in ipairs(offers.better) do add(offer) end
		if #offers.weaker > 0 then
			rows[#rows + 1] = { count = #offers.weaker, height = foldHeight }
			signature[#signature + 1] = state.isWeakerOpen and "-" or "+"
			if state.isWeakerOpen then
				if not offers.weakerOffers then Planner.SortGearOffers(Planner.GearWeakerOffers(leveling, row, offers), state.sort) end
				for _, offer in ipairs(offers.weakerOffers) do add(offer) end
			end
		end
		shownUpgrades, isWeakerOpen = leveling.upgrades, state.isWeakerOpen
		Style.ShowListData(list, table.concat(signature, ","), rows, function() return CreateDataProvider(rows) end, fillRow)
		if state.isScrollToTop then list:ScrollToBegin(ScrollBoxConstants.NoScrollInterpolation) end
		state.isScrollToTop = nil
	end
end

----------------------------------------------------------------------------------------------------
-- The shopping list over the timeline
----------------------------------------------------------------------------------------------------
-- onRemove(offer): the cross. Returns the popover and draw(leveling, shopping, room, classFile).
local function buildShoppingList(view, onRemove)
	local popover = CreateFrame("Frame", nil, view)
	popover:SetFrameLevel(view:GetFrameLevel() + 60)
	popover:SetWidth(shoppingWidth)
	popover:EnableMouse(true)
	Style.Popover(popover)
	Style.Border(popover, "white", 0.12)
	popover:Hide()
	local levelHead, levelArrow = columnHead(popover, "Level", padding, -columnsHeight / 2 - 2), Style.Glyph(popover, "chevron", 12, "textDim")
	levelArrow:SetRotation(math.pi)
	levelArrow:SetPoint("LEFT", levelHead, "RIGHT", 5, 0)
	columnHead(popover, "Slot", 1 + shoppingRowWidth - shoppingColumns.slot - shoppingColumns.slotWidth, -columnsHeight / 2 - 2)
	columnHead(popover, "Cost", 1 + shoppingRowWidth - shoppingColumns.cost - shoppingColumns.priceWidth - 8 - shoppingColumns.costBar, -columnsHeight / 2 - 2)
	local area = CreateFrame("Frame", nil, popover)
	area:SetPoint("TOPLEFT", 1, -columnsHeight - 2)
	area:SetPoint("BOTTOMRIGHT", -1, 6)
	local shownUpgrades, shownClass
	local function fillRow(row, offer)
		offer = offer.offer
		if not row.columns then
			row.isShoppingPickRow, row.tooltipAnchor = true, "ANCHOR_RIGHT"
			Style.AddHighlight(row, 0.05)
			Planner.AddGearOfferParts(row, shoppingColumns, 26, Style.size.body)
			row.level = Style.Text(row, Style.size.caption, "textDim")
			row.level:SetPoint("LEFT", padding, 0)
			row.slot = Style.Text(row, Style.size.body, "textDim")
			row.slot:SetPoint("LEFT", row, "RIGHT", -shoppingColumns.slot - shoppingColumns.slotWidth, 0)
			row.remove = Style.GlyphButton(row, "close", function() onRemove(row.offer) end)
			row.remove:SetSize(24, 24)
			row.remove:SetPoint("RIGHT", 0, 0)
			Style.SetTooltip(row.remove, function() return "Take it off the plan" end)
			row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			row:SetScript("OnClick", function(self, button) Planner.HandleGearOfferClick(self.offer, button) end)
		end
		row.level:SetText(tostring(offer.start))
		row.slot:SetText(Planner.GearSlotLabel(offer.rowKey, shownClass))
		row:FillOffer(offer, shownUpgrades, shoppingRowWidth - shoppingColumns.name - shoppingColumns.nameEnd)
		-- Every row here is picked: gold says nothing.
		row.picked:Hide()
		row.remove:SetShown(offer.place == nil)
	end
	local listView = CreateScrollBoxListLinearView()
	listView:SetElementExtentCalculator(function() return shoppingRowHeight end)
	listView:SetElementInitializer("Button", fillRow)
	local list = Style.ScrollList(area, listView, true)
	return popover, function(leveling, shopping, room, classFile)
		shownUpgrades, shownClass = leveling.upgrades, classFile
		local rows, signature = {}, {}
		for index, offer in ipairs(shopping.offers) do rows[index], signature[index] = { offer = offer }, offer.rowKey .. ":" .. tostring(offer.key) end
		popover:SetHeight(math.min(shoppingMaxHeight, room, columnsHeight + 8 + #rows * shoppingRowHeight))
		Style.ShowListData(list, table.concat(signature, ","), rows, function() return CreateDataProvider(rows) end, fillRow)
	end
end

----------------------------------------------------------------------------------------------------
-- The view
----------------------------------------------------------------------------------------------------
-- Builds the view in parent; Check AH goes on the switch's line above it. Returns the view and draw(plan).
function Planner.BuildLevelingView(parent)
	local view = CreateFrame("Frame", nil, parent)
	local bar = Planner.CreateBuyBar(view)
	local timelineCard, offersCard = Style.Card(view), Style.Card(view)
	timelineCard:SetPoint("TOPLEFT")
	offersCard:SetPoint("TOPRIGHT")
	offersCard:SetPoint("BOTTOMRIGHT", bar, "TOPRIGHT", 0, 0)
	offersCard:SetWidth(panelWidth)
	-- What lives for one visit: the open slot, its sort and fold, the last level shown, whether the shopping list is open, and the
	-- most a piece may cost.
	local state
	local function resetVisit() state = { sort = { key = "level", isUp = true } } end
	resetVisit()
	local shown

	local check = Style.Button(view, "Check AH", "secondary", function(self) self.checkState.Start() end, "reset")
	check:SetPoint("BOTTOMRIGHT", view, "TOPRIGHT", 0, gap)
	Style.SetTooltip(check, function(self) return "Check AH", self.checkState and self.checkState.GetTooltip() end)

	local maxPerItem = Style.MaxPerItem(timelineCard, function() Planner.RefreshWindow() end)
	maxPerItem:SetPoint("TOPLEFT", padding, -8)
	-- With nothing picked: all good buys at once. With picks: Clear.
	local pickedAllAt = 0
	local pickAll = Style.Button(timelineCard, "Pick", "primary", function()
		if not (shown and shown.isReady) then return end
		pickedAllAt = GetTime()
		Planner.PickGoodGearBuys(shown, Planner.GearShopLevel(shown.plan))
		Planner.RefreshWindow()
	end)
	pickAll:SetPoint("TOPRIGHT", -padding, -8)
	local clear = Style.Button(timelineCard, "Clear", "secondary", function()
		-- It stands where Pick was: the second half of a double click clears nothing.
		if not (shown and shown.isReady) or GetTime() - pickedAllAt < 0.6 then return end
		Planner.ClearGearPicks(shown)
		Planner.RefreshWindow()
	end)
	clear:SetPoint("TOPRIGHT", -padding, -8)

	local timelineHandlers = {}
	function timelineHandlers.PickLevel(level)
		Planner.WindowState().gearLevel = level
		Planner.RefreshWindow()
	end
	function timelineHandlers.ShowMoreLevels()
		state.to = state.to + 1
		timelineHandlers.PickLevel(state.to)
	end
	function timelineHandlers.EndDrag() if view:IsVisible() then Planner.RefreshWindow() end end
	function timelineHandlers.OpenRow(rowKey)
		state.isScrollToTop = state.rowKey ~= rowKey
		if state.isScrollToTop then state.isWeakerOpen = nil end
		state.rowKey = rowKey
		Planner.RefreshWindow()
	end
	local timeline = buildTimeline(timelineCard, timelineHandlers)

	local function togglePick(offer)
		Planner.ToggleGearPick(shown, offer)
		Planner.RefreshWindow()
	end
	local drawOffers = buildOffers(offersCard, {
		Close = function()
			state.rowKey = nil
			Planner.RefreshWindow()
		end,
		Toggle = togglePick,
		Sort = function(sort)
			state.sort, state.isScrollToTop = sort, true
			Planner.RefreshWindow()
		end,
		ToggleWeaker = function()
			state.isWeakerOpen = not state.isWeakerOpen or nil
			Planner.RefreshWindow()
		end,
	})
	local shoppingList, drawShoppingList = buildShoppingList(view, togglePick)
	shoppingList:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, -6)
	local listButton = Style.Button(bar, "Shopping list", "secondary", function()
		state.isListOpen = not state.isListOpen or nil
		Planner.RefreshWindow()
	end, nil, 36)
	listButton:SetPoint("LEFT", bar, "BOTTOMLEFT", 0, 20)
	listButton.arrow = Style.Glyph(listButton, "chevron", 12, "text")
	listButton.arrow:SetPoint("RIGHT", -14, 0)
	local function labelListButton(shopping)
		local detail = nil
		if shopping.offers[1] then detail = shopping.toBuy .. " to buy" .. (shopping.got > 0 and ", " .. shopping.got .. " bought" or "") end
		listButton:SetLabel("Shopping list", detail)
		-- Room for the arrow.
		listButton:SetWidth(listButton:GetWidth() + 24)
		local detailWidth = detail and 6 + math.ceil(listButton.detail:GetStringWidth()) or 0
		listButton.label:SetPoint("CENTER", -detailWidth / 2 - 12, 0)
		listButton:SetEnabled(shopping.offers[1] ~= nil)
		Style.SetGlyph(listButton.arrow, "chevron", shopping.offers[1] and "text" or "faint")
		listButton.arrow:SetRotation(state.isListOpen and 0 or math.pi)
	end
	-- The first draw can come before the cards have their size.
	timelineCard:SetScript("OnSizeChanged", function() Planner.RequestRefresh("layout") end)

	view:HookScript("OnHide", function()
		resetVisit()
		maxPerItem:Reset()
	end)

	return view, function(plan)
		local planKey = tostring(Planner.GearPlanKey(plan)) .. ":" .. tostring(plan.classFile) .. ":" .. tostring(plan.specName)
		if state.planKey == planKey and Planner.SkipsGearRedraw() then return end
		if state.planKey ~= planKey then
			if state.planKey then maxPerItem:Reset() end
			resetVisit()
			state.planKey = planKey
		end
		local last, level, shopTo = Planner.lastGearLevel, plan.level, Planner.GearShopLevel(plan)
		-- Under a drag the levels stay where they are, or the handle would run from the mouse.
		if not timeline.isDragged then state.to = math.min(last, math.max(state.to or level + shownLevels, shopTo + levelsAfterShop)) end
		local leveling = Planner.GearLeveling(plan, maxPerItem.maxCopper, state.to)
		shown = leveling
		local row = leveling.isReady and state.rowKey and leveling.upgrades.rowByKey[state.rowKey]
		offersCard:SetShown(row ~= nil and row ~= false)
		if row then
			timelineCard:SetPoint("BOTTOMRIGHT", offersCard, "BOTTOMLEFT", -gap, 0)
			drawOffers(leveling, row, shopTo, state, plan.classFile)
		else
			timelineCard:SetPoint("BOTTOMRIGHT", bar, "TOPRIGHT", 0, 0)
		end
		timeline.Draw(leveling, level, last, state.to, shopTo, row and state.rowKey or nil, plan.classFile)
		local shopping = leveling.isReady and Planner.GearLevelingShopping(leveling, shopTo) or { offers = {}, toBuy = 0, got = 0 }
		local goodBuys, hasPicks = leveling.isReady and #Planner.GearGoodBuys(leveling, shopTo) or 0, false
		for _, picks in pairs(leveling.picksByRow or {}) do for _, pick in ipairs(picks) do hasPicks = hasPicks or pick.place == nil end end
		clear:SetShown(hasPicks)
		pickAll:SetShown(not hasPicks and goodBuys > 0)
		if goodBuys > 0 then pickAll:SetLabel("Pick " .. goodBuys .. (goodBuys == 1 and " good buy" or " good buys")) end
		labelListButton(shopping)
		if not shopping.offers[1] then state.isListOpen = nil end
		shoppingList:SetShown(state.isListOpen == true)
		if state.isListOpen then drawShoppingList(leveling, shopping, view:GetHeight() - bar:GetHeight() - 8, plan.classFile) end
		bar.Refresh("", shopping.rows)
		check.checkState = Planner.GearCheckState("leveling", leveling.isReady and function() return Planner.GearLevelingRequests(leveling, shopTo) end or nil)
		check:SetLabel(check.checkState.label)
		check:SetEnabled(check.checkState.isEnabled)
	end
end
