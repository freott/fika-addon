-- The Consumables tab: the level bands of the consumables plan (left) with the next switch, and what to carry for the
-- picked band, as tiles on one shared column grid. One add field in the header. What the plan does not keep is sold
-- in the Selling tab. The tab stands alone.

local _, Planner = ...
local Style = Planner.Style
local leftWidth, gap = 256, Style.gap
-- The grid: as many columns as fit at this width, so every group's tiles line up across the lines.
local minColumnWidth = 76
-- A tile: the icon (room above it for the x on its corner), the count, an optional vendor line and buttons.
local iconSize, iconTop, countTop, textHeight, buttonHeight = 46, 10, 60, 18, 22
local afterCount = countTop + textHeight + 2
local badgeHeight = 18
-- A price is as wide as its column less this on each side, so it starts under the group's title.
local columnPadding = 6
local swapChipHeight = 22
-- The chip's parts left to right: pad, icon, gap, then the label and the right pad. Tight, so "-0.12g" fits one column.
local chipPad, chipIcon, chipIconGap, chipEndPad = 4, 16, 3, 5
-- Under the price: the gap to the chip or the tile's end, and the room a chip takes with the gap below it.
local priceGap = 4
-- A skipped tile, as dim as a skipped item in Selling's vendor window.
local skippedAlpha = 0.4
local chipRoom = swapChipHeight + priceGap
local groupTitleHeight, linePadding = 22, 12
-- Elixirs and scrolls: a stat label over the first tile of each run.
local runLabelHeight = 22
-- The add field's dropdown.
local dropdownWidth, dropdownHeight, groupListWidth = 780, 446, 196
local sectionHeight, choiceHeight, moreHeight, shownPerSection = 30, 48, 28, 3
local choicePriceWidth = 110
-- The AH watch: its room without the bar, and the row it takes under the buttons in a narrow window.
-- progressWidth: the most "14 low 16 of 19 stocked" takes, so the row never changes with the counts.
local watchMinWidth, watchRowHeight, progressWidth = 220, 12, 240

-- The picked band (by its first level) is in Planner.WindowState().
local selectedBandIndex, shownBands
local lastOpenCount = 0
local isDoneBandsShown = false

local fillColors = { full = "green", short = "amber", low = "redHi" }
-- An icon per group for the dropdown's group list: an item of that kind.
local groupIconItemIDs = { food = 4592, elixir = 3390, flask = 13510, potion = 929, weapon = 2863, ammo = 2512, quest = 8412, reagent = 17030, camp = 279981, bandage = 1251 }

local function bandName(band)
	if band.minLevel == band.maxLevel then return "Level " .. band.minLevel end
	return "Level " .. band.minLevel .. "–" .. band.maxLevel
end

local function vendorSellPrice(itemID)
	return select(11, C_Item.GetItemInfo(itemID))
end

local function itemNameOrRequest(itemID)
	local name = C_Item.GetItemInfo(itemID)
	if not name then Planner.RequestItemData(itemID) end
	return name
end

-- Whether to buy an item at a vendor: a vendor item, unless the AH sells it for less (not just one of it).
local function isVendorItemBuy(itemID, isVendorItem)
	if not isVendorItem then return false end
	local vendorPrice, auctionPrice = Planner.VendorPrice(itemID), Planner.AuctionPlanPrice(itemID)
	return not (vendorPrice and auctionPrice and auctionPrice < vendorPrice)
end

local function isVendorBuy(pick)
	return isVendorItemBuy(pick.itemIDs[1], pick.source == "vendor")
end

----------------------------------------------------------------------------------------------------
-- Left: level bands and the next switch
----------------------------------------------------------------------------------------------------
local function createBandRow(parent, onClick)
	local row = CreateFrame("Button", nil, parent)
	row:SetHeight(Style.rowHeight.band)
	row.selection = Style.Selection(row)
	Style.AddHighlight(row, 0.04)
	row.name = Style.Text(row, Style.size.body)
	row.name:SetPoint("LEFT", 12, 0)
	row.check = Style.Glyph(row, "check", 14, "faint")
	row.check:SetPoint("RIGHT", -12, 0)
	row.count = Style.Text(row, Style.size.body)
	row.count:SetJustifyH("RIGHT")
	row.nowChip = Style.Chip(row, "gold")
	row.nowChip:Set("gold", "Now")
	row.nowChip:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
	row:SetScript("OnClick", function(self)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		onClick(self.bandIndex)
	end)
	return row
end

----------------------------------------------------------------------------------------------------
-- Tiles
----------------------------------------------------------------------------------------------------
-- A small pill under a tile: gold with a price, or outlined (an AH buy of a vendor item, a vendor sale). Off, it stays
-- visible in faint text; why it is off is in the tooltip.
local function createTileButton(tile, isOutlined)
	local button = CreateFrame("Button", nil, tile)
	button:SetHeight(buttonHeight)
	button.pill = Style.Pill(button, buttonHeight, isOutlined and "white" or "gold", isOutlined and 0.08 or 1)
	button.label = Style.Text(button, Style.size.caption, isOutlined and "text" or "ink")
	button.label:SetFontObject(Style.FontObject(Style.size.caption, not isOutlined))
	button.label:SetPoint("CENTER")
	local isHovered = false
	local function paint()
		if not button:IsEnabled() then
			button.pill:SetColor("white", 0.04)
			Style.SetTextColor(button.label, "faint")
		elseif isOutlined then
			button.pill:SetColor("white", isHovered and 0.14 or 0.08)
			Style.SetTextColor(button.label, "text")
		else
			button.pill:SetColor(isHovered and "goldHover" or "gold", 1)
			Style.SetTextColor(button.label, "ink")
		end
	end
	button:SetScript("OnEnable", paint)
	button:SetScript("OnDisable", paint)
	button:HookScript("OnEnter", function() isHovered = true paint() end)
	button:HookScript("OnLeave", function() isHovered = false paint() end)
	function button:SetLabel(text)
		self.label:SetText(text)
	end
	paint()
	return button
end

-- The x on the icon's top-left corner: removes the tile's row, no confirm.
local function createRemoveButton(tile)
	local button = CreateFrame("Button", nil, tile)
	button:SetSize(20, 20)
	button:SetPoint("CENTER", tile.iconBox, "TOPLEFT", 1, -1)
	button:SetFrameLevel(tile.iconBox:GetFrameLevel() + 5)
	Style.Pill(button, 20, "panel2", 1)
	local fill = CreateFrame("Frame", nil, button)
	fill:SetSize(16, 16)
	fill:SetPoint("CENTER")
	Style.Pill(fill, 16, "redHi", 1)
	local glyph = Style.Glyph(fill, "close", 10, "ink")
	glyph:SetPoint("CENTER")
	return button
end

-- One tile frame for both views. setHover shows the stepper and the x on a carry tile while the mouse is on any part
-- of it, never from a redraw.
local function createTile(parent, owner)
	local tile = CreateFrame("Button", nil, parent)
	tile:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	tile.iconBox = CreateFrame("Frame", nil, tile)
	tile.iconBox:SetSize(iconSize, iconSize)
	tile.iconBox:SetPoint("TOP", 0, -iconTop)
	-- The 2 px status frame: a fill behind the icon, which sits 2 px inside it.
	tile.edge = Style.Fill(tile.iconBox, "BACKGROUND", "green")
	tile.edge:SetAllPoints(tile.iconBox)
	tile.icon = tile.iconBox:CreateTexture(nil, "ARTWORK")
	tile.icon:SetPoint("TOPLEFT", 2, -2)
	tile.icon:SetPoint("BOTTOMRIGHT", -2, 2)
	tile.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	-- Some in the mail: a small gold dot with a ring in the card's color.
	tile.dot = CreateFrame("Frame", nil, tile.iconBox)
	tile.dot:SetSize(12, 12)
	tile.dot:SetPoint("CENTER", tile.iconBox, "TOPRIGHT", -1, -1)
	Style.Pill(tile.dot, 12, "panel2", 1)
	local dotFill = CreateFrame("Frame", nil, tile.dot)
	dotFill:SetSize(8, 8)
	dotFill:SetPoint("CENTER")
	Style.Pill(dotFill, 8, "gold", 1, "ARTWORK")
	tile.count = Style.Text(tile, Style.size.caption)
	tile.count:SetPoint("TOP", 0, -countTop)
	-- The vendor line: the vendor glyph and the price, centered together.
	tile.vendorText = Style.Text(tile, Style.size.caption, "textDim")
	tile.vendorText:SetPoint("CENTER", tile, "TOP", 9, -(afterCount + buttonHeight / 2))
	tile.vendorGlyph = Style.Glyph(tile, "vendor", 14, "textDim")
	tile.vendorGlyph:SetPoint("RIGHT", tile.vendorText, "LEFT", -4, 0)
	tile.mainButton = createTileButton(tile, false)
	tile.mainButton:SetPoint("TOP", 0, -afterCount)
	tile.outlinedButton = createTileButton(tile, true)
	tile.outlinedButton:SetPoint("TOP", 0, -afterCount)
	-- A badge on the icon's bottom, solid under its tint: red with what the AH costs more than the vendor, green with how
	-- far under AH usual the buy is (Cheap at AH). On the icon it takes no room, so no count or price moves for it.
	tile.extraBadge = CreateFrame("Frame", nil, tile)
	tile.extraBadge:SetHeight(badgeHeight)
	tile.extraBadge:SetFrameLevel(tile.iconBox:GetFrameLevel() + 2)
	tile.extraBadge:SetPoint("BOTTOM", tile.iconBox, "BOTTOM", 0, 0)
	Style.Pill(tile.extraBadge, 18, "panel2", 1)
	tile.extraBadge.tint = Style.Pill(tile.extraBadge, 18, "redHi", 0.2, "BORDER")
	tile.extraBadge.label = Style.Text(tile.extraBadge, Style.size.caption, "redHi", true)
	tile.extraBadge.label:SetPoint("CENTER")
	tile.extraBadge:Hide()
	-- "- 5 +" in place of the count while the mouse is on a carry tile.
	tile.stepper = Style.Stepper(tile, textHeight + 2, 34, function(step) owner.ChangeCount(tile, tile.data.need + step) end, function(value)
		if value ~= tile.data.need then owner.ChangeCount(tile, value) end
	end)
	tile.stepper:SetPoint("TOP", 0, -(countTop - 1))
	-- Four digits: ammo is carried by the thousand.
	tile.stepper.value:SetMaxLetters(4)
	tile.stepper.value:HookScript("OnEditFocusLost", function() tile.SetHover(tile:IsMouseOver()) end)
	tile.stepper:Hide()
	tile.removeButton = createRemoveButton(tile)
	tile.removeButton:SetScript("OnClick", function() owner.Remove(tile) end)
	tile.removeButton:Hide()
	tile.mainButton:SetScript("OnClick", function(self)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		owner.ButtonClick(tile, self)
	end)
	tile.outlinedButton:SetScript("OnClick", function(self)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		owner.ButtonClick(tile, self)
	end)

	-- colorName, alpha: the status frame's color; the mouse on the tile makes it gold.
	function tile.SetEdge(colorName, alpha)
		tile.edgeColor = { colorName, alpha }
		local shownColor = tile.isHovered and Style.color.gold or Style.color[colorName]
		tile.edge:SetColorTexture(shownColor[1], shownColor[2], shownColor[3], tile.isHovered and 1 or alpha)
	end
	function tile.SetHover(isHovered)
		tile.isHovered = isHovered
		if tile.edgeColor then tile.SetEdge(tile.edgeColor[1], tile.edgeColor[2]) end
		-- Typing keeps the stepper when the mouse leaves.
		local isEditing = isHovered or tile.stepper.value:HasFocus()
		tile.stepper:SetShown(isEditing)
		tile.count:SetShown(not isEditing)
		tile.removeButton:SetShown(isEditing)
	end
	local function leave()
		GameTooltip:Hide()
		if not tile:IsMouseOver() then tile.SetHover(false) end
		-- The price that came while the mouse held the button shows now.
		if tile.isHeldBehind then
			tile.isHeldBehind = false
			Planner.RequestRefresh()
		end
	end
	for _, part in ipairs({ tile, tile.mainButton, tile.outlinedButton, tile.stepper.less, tile.stepper.more, tile.stepper.value, tile.removeButton }) do
		part:HookScript("OnEnter", function(self)
			tile.SetHover(true)
			if self == tile.removeButton then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText("Remove", 1, 1, 1)
				Style.ShowTooltip()
			else
				owner.ShowTooltip(tile, self.blocker)
			end
		end)
		part:HookScript("OnLeave", leave)
	end
	tile.owner = owner
	tile:SetScript("OnClick", function(self, mouseButton)
		local itemID = self.itemID
		if IsModifiedClick() then
			HandleModifiedItemClick(select(2, C_Item.GetItemInfo(itemID)))
		elseif mouseButton == "RightButton" then
			Planner.SearchItemAtAuction(itemID, (self.data.pick or self.data.camp).name)
		else
			owner.TileClick(self)
		end
	end)
	return tile
end

-- The swap chip under a tile's buttons: the cheaper item with the same effect and what it saves on the missing ones. Made
-- on first use: most tiles never need one, and its pills made every tile's first draw slower.
local function createSwapChip(tile)
	local owner = tile.owner
	local chip = CreateFrame("Button", nil, tile)
	chip:SetHeight(swapChipHeight)
	chip:SetPoint("TOP", 0, -(afterCount + buttonHeight + priceGap))
	-- A 1 px green ring (full green on hover) around the card's color under a light green tint.
	chip.ring = Style.Pill(chip, swapChipHeight, "green", 0.5)
	local inside = CreateFrame("Frame", nil, chip)
	inside:SetPoint("TOPLEFT", 1, -1)
	inside:SetPoint("BOTTOMRIGHT", -1, 1)
	Style.Pill(inside, swapChipHeight - 2, "panel2", 1)
	chip.fill = Style.Pill(inside, swapChipHeight - 2, "green", 0.12, "BORDER")
	chip.icon = inside:CreateTexture(nil, "ARTWORK")
	chip.icon:SetSize(chipIcon, chipIcon)
	chip.icon:SetPoint("LEFT", chip, "LEFT", chipPad, 0)
	chip.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	chip.label = Style.Text(inside, Style.size.caption, "green", true)
	chip.label:SetPoint("LEFT", chip.icon, "RIGHT", chipIconGap, 0)
	chip:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		owner.Swap(tile)
	end)
	-- The mouse on the chip: the tile's gold edge only, no count stepper or x.
	chip:SetScript("OnEnter", function()
		local gold = Style.color.gold
		tile.edge:SetColorTexture(gold[1], gold[2], gold[3], 1)
		chip.ring:SetColor("green", 1)
		chip.fill:SetColor("green", 0.24)
		owner.ShowSwapTooltip(tile)
	end)
	chip:SetScript("OnLeave", function()
		chip.ring:SetColor("green", 0.5)
		chip.fill:SetColor("green", 0.12)
		GameTooltip:Hide()
		if tile.edgeColor then tile.SetEdge(tile.edgeColor[1], tile.edgeColor[2]) end
	end)
	-- With the name: the search works before the client knows the item.
	Planner.SearchItemOnRightClick(chip, function()
		local cheaper = tile.data.cheaper
		if cheaper then return cheaper.item.itemID, cheaper.item.name end
	end)
	return chip
end

-- The tile's price: a vendor line, or a button { text, isOutlined, blocker, action (the purchase request), vendorOffer (a
-- buy at the open vendor), extra (the badge's text), extraColor (its color, red when nil), isExtraSolid (dark on the full
-- color) }, or neither. isPlainText: the
-- line is not a vendor price ("Craft 16", "Turn in"), so it has no vendor glyph.
local function fillTilePrice(tile, vendorText, spec, isPlainText)
	tile.vendorText:SetShown(vendorText ~= nil)
	tile.vendorGlyph:SetShown(vendorText ~= nil and not isPlainText)
	if vendorText then
		tile.vendorText:SetText(vendorText)
		tile.vendorText:SetPoint("CENTER", tile, "TOP", isPlainText and 0 or 9, -(afterCount + buttonHeight / 2))
	end
	tile.shownButton = spec and (spec.isOutlined and tile.outlinedButton or tile.mainButton)
	tile.mainButton:SetShown(tile.shownButton == tile.mainButton)
	tile.outlinedButton:SetShown(tile.shownButton == tile.outlinedButton)
	local isBadgeShown = tile.extraBadge:IsShown()
	tile.extraBadge:SetShown(spec and spec.extra and true or false)
	if spec then
		local button = tile.shownButton
		-- The AH watch's new price never changes a buy under the mouse.
		local held = button:IsVisible() and button:IsMouseOver() and button.action
		local isHeld = held and spec.action and held.itemID == spec.action.itemID and held.count == spec.action.count and not Planner.IsBoughtSince(held)
		button:SetEnabled(spec.blocker == nil)
		button.blocker = spec.blocker
		tile.isHeldBehind = isHeld and held.shownTotal ~= spec.action.shownTotal
		if isHeld then
			tile.extraBadge:SetShown(isBadgeShown)
			return
		end
		button:SetLabel(spec.text)
		button.action = spec.action
		button.vendorOffer = spec.vendorOffer
		if spec.extra then
			tile.extraBadge.label:SetText(spec.extra)
			Style.SetTextColor(tile.extraBadge.label, spec.isExtraSolid and "ink" or spec.extraColor or "redHi")
			tile.extraBadge.tint:SetColor(spec.extraColor or "redHi", spec.isExtraSolid and 1 or 0.2)
			tile.extraBadge:SetWidth(tile.extraBadge.label:GetStringWidth() + 12)
		end
	end
end

-- A tile's height: always with room for a price, so a line does not move when an item runs short.
local function tileHeight(isChipLine)
	return afterCount + buttonHeight + priceGap + (isChipLine and chipRoom or 0)
end

----------------------------------------------------------------------------------------------------
-- The grid: groups packed on one column grid, each at least 2 columns wide; a group that does not fit starts a new
-- line. A hairline left of each group after the first in a line, and one on top of every line. Frames are reused.
----------------------------------------------------------------------------------------------------
local function createGrid(area, owner)
	local grid = { tiles = {}, titles = {}, details = {}, actions = {}, groupLines = {}, lineLines = {} }
	grid.scroll = Style.ScrollArea(area)
	grid.scroll:SetAllPoints(area)
	local content = grid.scroll.content

	local function titleAt(index)
		if not grid.titles[index] then
			local title = CreateFrame("Button", nil, content)
			title:SetHeight(20)
			title.label = Style.Caption(title, "")
			title.label:SetPoint("LEFT")
			title:SetScript("OnClick", function(self)
				PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
				owner.TitleClick(self.groupKey)
			end)
			title:SetScript("OnEnter", function(self) if owner.TitleClick then Style.SetTextColor(self.label, "goldHover") end end)
			title:SetScript("OnLeave", function(self) Style.SetTextColor(self.label, "gold") end)
			title:EnableMouse(owner.TitleClick ~= nil)
			grid.titles[index] = title
			grid.details[index] = Style.Text(content, Style.size.caption, "textDim")
			grid.actions[index] = Style.Button(content, "", "buy", function(self) self.onClick() end, nil, 24)
			Style.SetTooltip(grid.actions[index], function(self) return self.tooltip end)
		end
		return grid.titles[index], grid.details[index], grid.actions[index]
	end
	local function lineAt(lines, index, isVertical)
		if not lines[index] then
			lines[index] = Style.Fill(content, "BORDER", "white", 0.07)
			if isVertical then lines[index]:SetWidth(Style.PixelSize()) else lines[index]:SetHeight(Style.PixelSize()) end
		end
		return lines[index]
	end

	-- groups: { key, title, detail, action = { label, isEnabled, tooltip, onClick }, items }. Returns the content height.
	function grid:Layout(groups, areaWidth)
		local columns = math.max(2, math.floor(areaWidth / minColumnWidth))
		local columnWidth = areaWidth / columns
		local tileIndex = 0
		for groupIndex, group in ipairs(groups) do
			local title, detail, action = titleAt(groupIndex)
			title.groupKey = group.key
			title.label:SetText(group.title:upper())
			title:SetWidth(math.ceil(title.label:GetStringWidth()))
			detail:SetText(group.detail or "")
			action:SetShown(group.action ~= nil)
			local headerWidth = 20 + title:GetWidth() + (group.detail and (8 + detail:GetStringWidth()) or 0)
			if group.action then
				action:SetLabel(group.action.label)
				action:SetEnabled(group.action.isEnabled)
				action.tooltip, action.onClick = group.action.tooltip, group.action.onClick
				headerWidth = headerWidth + 12 + action:GetWidth()
			end
			group.tiles, group.hasRuns, group.hasChipRoom = {}, false, false
			local spanSum = 0
			for _, data in ipairs(group.items) do
				tileIndex = tileIndex + 1
				local tile = grid.tiles[tileIndex] or createTile(content, owner)
				grid.tiles[tileIndex] = tile
				owner.FillTile(tile, data)
				if data.runTitle then
					if not tile.runLabel then
						tile.runLabel = Style.Text(tile, Style.size.caption, "textDim")
						tile.runLabel:SetPoint("BOTTOMLEFT", tile, "TOPLEFT", columnPadding, 4)
						tile.runLine = Style.Fill(tile, "BORDER", "white", 0.07)
						tile.runLine:SetWidth(Style.PixelSize())
						tile.runLine:SetPoint("TOPLEFT", 0, runLabelHeight)
						tile.runLine:SetPoint("BOTTOMLEFT", 0, -4)
					end
					tile.runLabel:SetText(data.runTitle)
				end
				if tile.runLabel then tile.runLabel:SetShown(data.runTitle ~= nil) end
				group.hasRuns = group.hasRuns or data.runTitle ~= nil
				group.hasChipRoom = group.hasChipRoom or tile.hasChipRoom
				-- The columns to the next tile: one, more at the end of a run with a wide label. The tile itself is always one.
				tile.span = 1
				spanSum = spanSum + tile.span
				group.tiles[#group.tiles + 1] = tile
			end
			-- A run label wider than its run leaves empty columns after the run's last tile, never in a wider run.
			local runFirst
			for position, tile in ipairs(group.tiles) do
				if tile.runLabel and tile.runLabel:IsShown() then runFirst = position end
				local nextTile = group.tiles[position + 1]
				local isRunEnd = runFirst and (not nextTile or (nextTile.runLabel and nextTile.runLabel:IsShown()))
				if isRunEnd then
					local runSpan = 0
					for index = runFirst, position do runSpan = runSpan + group.tiles[index].span end
					local needed = math.ceil((group.tiles[runFirst].runLabel:GetStringWidth() + 20) / columnWidth)
					if needed > runSpan then
						tile.span = math.min(columns, tile.span + needed - runSpan)
						spanSum = spanSum + needed - runSpan
					end
					runFirst = nil
				end
			end
			group.span = math.min(columns, math.max(2, spanSum, math.ceil(headerWidth / columnWidth)))
		end
		local spans, lines = {}, {}
		for index, group in ipairs(groups) do spans[index] = group.span end
		for index, placed in ipairs(Planner.PackGroups(spans, columns)) do
			local group = groups[index]
			group.column, group.span = placed.column, placed.span
			lines[placed.line] = lines[placed.line] or { groups = {} }
			table.insert(lines[placed.line].groups, group)
		end
		local y, verticalIndex = 0, 0
		for lineIndex, packed in ipairs(lines) do
			-- One height for every group in the line, so icons, counts and prices each sit on one row: with a stat label
			-- anywhere in it, all make room for it.
			local lineHeight, hasRuns, isChipLine = 0, false, false
			for _, group in ipairs(packed.groups) do
				hasRuns = hasRuns or group.hasRuns
				isChipLine = isChipLine or group.hasChipRoom
			end
			local runTop, lineTileHeight = hasRuns and runLabelHeight or 0, tileHeight(isChipLine)
			local rowHeight = runTop + lineTileHeight
			for _, group in ipairs(packed.groups) do
				-- The tiles wrap inside a group wider than the grid.
				local column, row = 0, 0
				for _, tile in ipairs(group.tiles) do
					if column > 0 and column + tile.span > group.span then column, row = 0, row + 1 end
					tile.gridColumn, tile.gridRow = column, row
					column = column + tile.span
				end
				lineHeight = math.max(lineHeight, groupTitleHeight + (row + 1) * rowHeight)
			end
			lineHeight = lineHeight + 2 * linePadding
			local topLine = lineAt(grid.lineLines, lineIndex)
			topLine:ClearAllPoints()
			topLine:SetPoint("TOPLEFT", 0, -y)
			topLine:SetPoint("TOPRIGHT", 0, -y)
			topLine:Show()
			for groupIndexInLine, group in ipairs(packed.groups) do
				local groupIndex
				for index, candidate in ipairs(groups) do if candidate == group then groupIndex = index end end
				local left, right = group.column * columnWidth, (group.column + group.span) * columnWidth
				local title, detail, action = titleAt(groupIndex)
				title:ClearAllPoints()
				title:SetPoint("TOPLEFT", left + columnPadding, -(y + linePadding))
				title:Show()
				detail:ClearAllPoints()
				detail:SetPoint("LEFT", title, "RIGHT", 8, 0)
				detail:SetShown(group.detail ~= nil)
				action:ClearAllPoints()
				action:SetPoint("TOPRIGHT", content, "TOPLEFT", right - 10, -(y + linePadding - 2))
				for _, tile in ipairs(group.tiles) do
					tile:ClearAllPoints()
					tile:SetPoint("TOPLEFT", left + tile.gridColumn * columnWidth, -(y + linePadding + groupTitleHeight + runTop + tile.gridRow * rowHeight))
					tile:SetSize(columnWidth, lineTileHeight)
					tile:SetHeight(lineTileHeight)
					local button = tile.shownButton
					if button then button:SetWidth(math.min(columnWidth - 4, math.max(columnWidth - 2 * columnPadding, button.label:GetStringWidth() + 10))) end
					-- A hairline between runs, not before the first tile of a line.
					if tile.runLine then tile.runLine:SetShown(tile.runLabel:IsShown() and tile.gridColumn > 0) end
					tile:Show()
				end
				if groupIndexInLine > 1 then
					verticalIndex = verticalIndex + 1
					local groupLine = lineAt(grid.groupLines, verticalIndex, true)
					groupLine:ClearAllPoints()
					groupLine:SetPoint("TOPLEFT", left, -(y + 8))
					groupLine:SetHeight(lineHeight - 16)
					groupLine:Show()
				end
			end
			y = y + lineHeight
		end
		for index = #groups + 1, #grid.titles do
			grid.titles[index]:Hide()
			grid.details[index]:Hide()
			grid.actions[index]:Hide()
		end
		for index = tileIndex + 1, #grid.tiles do grid.tiles[index]:Hide() end
		for index = #lines + 1, #grid.lineLines do grid.lineLines[index]:Hide() end
		for index = verticalIndex + 1, #grid.groupLines do grid.groupLines[index]:Hide() end
		grid.scroll:SetContentHeight(y)
		return y
	end
	return grid
end

----------------------------------------------------------------------------------------------------
-- Carry: tiles, their tooltip and their edits
----------------------------------------------------------------------------------------------------
-- "Crafting saves 1s 29c each", or "AH 44c each, crafting 48c" when buying is cheaper. buyName: "AH" or "Vendor".
local function craftOrBuyText(craftEach, buyEach, buyName)
	if not (craftEach and buyEach) then return nil end
	craftEach = math.floor(craftEach + 0.5)
	if craftEach < buyEach then return "Crafting saves " .. Style.GoldText(buyEach - craftEach) .. " each" end
	return buyName .. " " .. Style.GoldText(buyEach) .. " each, crafting " .. Style.GoldText(craftEach)
end

local function addLine(text, colorName)
	local rgb = Style.color[colorName or "textDim"]
	GameTooltip:AddLine(text, rgb[1], rgb[2], rgb[3], true)
end

-- The game's own item tooltip, then a gap before the planner's lines.
local function setItemTooltip(owner, itemID)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(itemID)
	GameTooltip:AddLine(" ")
end

-- "Scorpok Pincer   1 / 3", red while short.
local function addReagentLine(part)
	local rgb = Style.color[part.have >= part.need and "green" or "redHi"]
	local dim = Style.color.textDim
	GameTooltip:AddDoubleLine(itemNameOrRequest(part.reagent.itemID) or part.reagent.name, part.have .. " / " .. part.need,
		dim[1], dim[2], dim[3], rgb[1], rgb[2], rgb[3])
end

-- What is short against AH usual (Planner.ShoppingGap), nil with nothing to buy at AH. Away from AH
-- also the lowest price it compares.
local function auctionGap(data, itemID)
	local short = data.need - data.have
	if short <= 0 or data.isSkipped then return nil end
	if Planner.isAuctionHouseOpen then return Planner.ShoppingGap({ itemID = itemID, buy = short, total = Planner.AuctionCost(itemID, short) }) end
	-- Away: the last scan's lowest price, since AH usual is made of lowest prices; the tile's price is what to plan with.
	local lowest, ageDays = Planner.ItemAuctionPrice(itemID, true)
	if not lowest or (ageDays or 0) > 1 then return nil end
	return Planner.ShoppingGap({ itemID = itemID, buy = short, total = lowest * short }), lowest
end

-- With the AH watch its prices and chart, else AH usual, and what the missing ones cost less or more than usual.
local function addUsualLines(data, itemID)
	local short = data.need - data.have
	if short <= 0 or data.isSkipped or Planner.IsBindOnPickup(itemID) then return end
	local lines = Planner.AuctionWatchLines(itemID)
	local usual = Planner.WatchUsualPrice(itemID)
	if #lines == 0 and usual then lines[1] = { "AH usual", Style.GoldText(usual) } end
	local gap, lastLowest = auctionGap(data, itemID)
	if gap and lastLowest then
		lines[#lines + 1] = { "Lowest at last scan", Style.GoldText(lastLowest) .. " (" .. gap.percentText .. ")", gap.colorName }
	elseif gap then
		lines[#lines + 1] = { "Buying " .. short, gap.goldText .. " (" .. gap.percentText .. ")",
			gap.colorName }
	end
	if #lines > 0 then Style.AddTooltipBlock(lines) end
	Planner.AddWatchChart(itemID)
end

local function showCarryTooltip(tile, blocker)
	local data = tile.data
	setItemTooltip(tile, tile.itemID)
	if data.camp then
		local camp = data.camp
		local toMake = math.max(0, data.need - data.kits)
		if toMake > 0 then
			addLine("Craft " .. toMake .. " with " .. camp.profession .. " " .. camp.skill, "text")
			for _, part in ipairs(data.reagents) do
				if part.need > 0 then addReagentLine(part) end
			end
		else
			addLine(data.kits .. " made, nothing to craft")
		end
		local craftEach, buyEach = Planner.CraftCostEach(camp.reagents, 1), Planner.AuctionPlanPrice(camp.itemID)
		local priceText = craftOrBuyText(craftEach, buyEach, "AH")
		-- Green only when crafting saves; "AH 0.40g each, crafting 0.55g" stays dim like on item tiles.
		if priceText then addLine(priceText, math.floor(craftEach + 0.5) < buyEach and "green" or nil) end
	else
		local pick = data.pick
		local itemID = pick.itemIDs[1]
		local quest = Planner.questConsumables[itemID]
		if quest then
			addLine("Quest: " .. quest.turnIn, "text")
			for _, part in ipairs(data.reagents) do
				if part.need > 0 then addReagentLine(part) end
			end
		end
		for _, needed in ipairs(data.neededFor or {}) do addLine(needed.count .. " for " .. needed.name) end
		-- The item's own tooltip names its effect.
		if data.weapon then addLine("For " .. data.weapon .. " weapons") end
		if data.addedItem and data.addedItem.itemID ~= itemID then addLine("Stronger than your " .. data.addedItem.name) end
		if data.strongerRow then
			if data.strongerAmount > data.runAmount then
				addLine("Only the strongest " .. data.runName .. " counts. " .. data.strongerRow.pick.name .. " gives +" .. data.strongerAmount .. ".")
			else
				addLine("Only one " .. data.runName .. " counts. " .. data.strongerRow.pick.name .. " gives the same +" .. data.strongerAmount .. ".")
			end
		end
		if data.critRow then addLine("Only one 2% crit counts: " .. data.critRow.pick.name .. "'s.") end
		if (data.inMail or 0) > 0 then addLine(data.inMail .. " in your mail") end
		if data.mailCount and data.mailCount > 0 then addLine(data.mailCount .. " in your bags, to mail") end
		if #pick.itemIDs > 1 then
			local others = {}
			for index = 2, #pick.itemIDs do others[#others + 1] = Planner.ConsumableName(pick.itemIDs[index], pick) end
			addLine("Also counts: " .. table.concat(others, ", "))
		end
		if data.need ~= data.defaultNeed then addLine("Plan: " .. data.defaultNeed) end
		local vendorPrice, auctionPrice = Planner.VendorPrice(itemID), Planner.AuctionPlanPrice(itemID)
		local atVendor = isVendorBuy(pick)
		local priceText
		if pick.source == "vendor" and vendorPrice and auctionPrice then
			priceText = atVendor and ("Vendor " .. Style.GoldText(vendorPrice) .. " each, AH " .. Style.GoldText(auctionPrice))
				or ("AH " .. Style.GoldText(auctionPrice) .. " each, vendor " .. Style.GoldText(vendorPrice))
		elseif atVendor and vendorPrice then
			priceText = "Vendor " .. Style.GoldText(vendorPrice) .. " each"
		elseif not atVendor and auctionPrice then
			priceText = "AH " .. Style.GoldText(auctionPrice) .. " each"
		end
		local recipe = data.craftRecipe
		local buyEach = atVendor and vendorPrice or auctionPrice
		-- A poison costs what Cheap at AH compares it with (Reagent Economy, Bartering), so the lines agree.
		local craftEach = Planner.PoisonCraftCostEach(itemID) or recipe and Planner.CraftCostEach(recipe.reagents, recipe.made)
		local craftText = craftOrBuyText(craftEach, buyEach, atVendor and "Vendor" or "AH")
		-- AH never sells it: the craft cost alone, dim (green means crafting saves).
		if not buyEach and craftEach and Planner.IsBindOnPickup(itemID) then priceText = "Crafting " .. Style.GoldText(math.floor(craftEach + 0.5)) .. " each" end
		local isCraftPriceShown = craftText ~= nil
		-- When buying is cheaper the craft line names the price already.
		if craftText and buyEach and math.floor(craftEach + 0.5) >= buyEach then priceText, craftText = craftText, nil end
		if priceText then addLine(priceText) end
		local short = data.need - data.have
		local deal = Planner.isAuctionHouseOpen and not (data.isBlocked or data.isSkipped) and Planner.AuctionDeal(itemID, Planner.CheapBuyCount(data.have, data.need))
		-- Against crafting, the craft line already names the price.
		-- With something short the lines under it compare with AH usual.
		if deal and (short <= 0 or deal.comparedName == "crafting") then addLine(deal.percent .. "% under " .. deal.comparedName .. (isCraftPriceShown and deal.comparedName == "crafting" and ""
			or " " .. Style.GoldText(deal.comparedPrice)), "green") end
		if Planner.isAuctionHouseOpen and not data.isSkipped and atVendor and vendorPrice and auctionPrice and short > 0 and Planner.AuctionCost(itemID, short) > vendorPrice * short then
			addLine(Style.GoldText(Planner.AuctionCost(itemID, short) - vendorPrice * short) .. " more than the vendor for " .. short, "redHi")
		end
		if craftText then addLine(craftText, "green") end
	end
	addUsualLines(data, tile.itemID)
	if blocker then addLine(blocker, "amber") end
	-- What a skipped quest takes follows its quest consumable.
	if not data.isSkippedByQuest then addLine(data.isSkipped and "Click the icon: buy it again" or "Click the icon: skip when buying") end
	Style.ShowTooltip()
end

-- The swap chip's tooltip: the cheaper item's own tooltip, both prices and what a click does.
local function showSwapTooltip(tile)
	local data = tile.data
	local cheaper = data.cheaper
	setItemTooltip(tile.swapChip, cheaper.item.itemID)
	local where = cheaper.item.source == "vendor" and "Vendor " or "AH "
	addLine(where .. Style.GoldText(cheaper.item.each) .. " each, " .. (C_Item.GetItemInfo(data.pick.itemIDs[1]) or data.pick.name) .. " " .. Style.GoldText(cheaper.ownEach))
	addLine("Click to swap", "green")
	GameTooltip:Show()
end

-- Fills a carry or camp tile.
local function fillCarryTile(tile, data)
	tile.data, tile.isCarry = data, true
	local itemID = data.camp and data.camp.itemID or data.pick.itemIDs[1]
	tile.itemID = itemID
	if not data.camp then itemNameOrRequest(itemID) end
	tile.icon:SetTexture(C_Item.GetItemIconByID(itemID) or 134400)
	local colorName = fillColors[Planner.FillState(data)]
	-- The main button acts on it: a gold frame, like the shopping list's tiles.
	tile.SetEdge(data.isActionTarget and "gold" or colorName, 1)
	tile.count:SetText(data.have .. "/" .. data.need)
	Style.SetTextColor(tile.count, colorName)
	tile.stepper:Set(data.need, data.need > 0, true)
	tile.dot:SetShown((data.inMail or 0) > 0)
	tile.SetHover(tile.isHovered or false)
	local short = data.need - data.have
	local blocker = Planner.BuyBlocker()
	local vendorText, button, isPlainText
	-- Cheap at AH (CheapAtAuction.lua): the green % on the AH buy. A full tile gets the buy too, for one carry count more.
	local deal = Planner.isAuctionHouseOpen and not data.camp and not (data.isBlocked or data.isSkipped) and Planner.AuctionDeal(itemID, Planner.CheapBuyCount(data.have, data.need))
	local dealExtra = deal and ("-" .. deal.percent .. "%")
	-- Against crafting the deal's own %, else the gap to AH usual.
	local extra, extraColor, isExtraSolid
	if deal and deal.comparedName == "crafting" then
		extra, extraColor = dealExtra, "green"
	else
		local gap = auctionGap(data, itemID)
		if gap and gap.colorName then extra, extraColor, isExtraSolid = gap.percentText, gap.colorName, gap.isAtLow end
	end
	if data.isSkipped then
		vendorText = nil
	elseif short > 0 and data.camp then
		local kitTotal = Planner.AuctionCost(itemID, short)
		button = { text = kitTotal and Style.GoldText(kitTotal, "plain") or ("Buy " .. short), blocker = blocker,
			extra = extra, extraColor = extraColor, isExtraSolid = isExtraSolid,
			action = { itemID = itemID, name = C_Item.GetItemInfo(itemID) or (data.camp.name .. " Kit"), count = short, shownTotal = kitTotal,
				bagsVersion = Planner.bagsVersion } }
	elseif short > 0 and data.vendorOffer then
		-- The open vendor sells it: buy there, also when the AH is cheaper.
		button = { text = Style.GoldText(data.vendorOffer.total, "plain"), blocker = InCombatLockdown() and "Not in combat" or nil,
			vendorOffer = data.vendorOffer }
	elseif short > 0 and Planner.IsBindOnPickup(itemID) and not isVendorBuy(data.pick) then
		-- AH never sells it: craft it when a recipe makes it, or do its quest, else no buy.
		if Planner.PoisonRecipe(itemID) or data.craftRecipe then vendorText, isPlainText = "Craft " .. short, true
		elseif Planner.questConsumables[itemID] then vendorText, isPlainText = data.canTurnIn and "Turn in" or "Quest", true end
	elseif short > 0 then
		local pick = data.pick
		local name = C_Item.GetItemInfo(itemID) or pick.name
		local auctionTotal = Planner.AuctionCost(itemID, short)
		local request = { itemID = itemID, name = name, count = short, shownTotal = auctionTotal,
			bagsVersion = Planner.bagsVersion }
		if isVendorBuy(pick) then
			local vendorPrice = Planner.VendorPrice(itemID)
			request.vendorTotal = vendorPrice and vendorPrice * short
			-- One line, like the other tiles: at the AH the gold AH buy with what it costs more than the vendor, else the
			-- vendor price. Both prices are in the tooltip.
			if Planner.isAuctionHouseOpen and not Planner.IsBindOnPickup(itemID) then
				local vendorExtra = auctionTotal and vendorPrice and auctionTotal > vendorPrice * short and auctionTotal - vendorPrice * short
				button = { text = auctionTotal and Style.GoldText(auctionTotal, "plain") or ("Buy " .. short), blocker = blocker, action = request,
					extra = vendorExtra and ("+" .. Style.GoldText(vendorExtra)) or extra, extraColor = not vendorExtra and extraColor or nil,
					isExtraSolid = not vendorExtra and isExtraSolid }
			else
				vendorText = vendorPrice and Style.GoldText(vendorPrice * short) or ""
			end
		else
			button = { text = auctionTotal and Style.GoldText(auctionTotal, "plain") or ("Buy " .. short), blocker = blocker, action = request,
				extra = extra, extraColor = extraColor, isExtraSolid = isExtraSolid }
		end
	elseif short <= 0 and deal then
		-- Gold means you are short: the stock-up buy of a full tile is the quiet one.
		button = { text = Style.GoldText(deal.total, "plain"), isOutlined = true, blocker = blocker, extra = dealExtra, extraColor = "green",
			action = { itemID = itemID, name = C_Item.GetItemInfo(itemID) or data.pick.name, count = data.need, shownTotal = deal.total,
				bagsVersion = Planner.bagsVersion } }
	end
	fillTilePrice(tile, vendorText, button, isPlainText)
	if vendorText then Style.SetTextColor(tile.vendorText, data.canTurnIn and "green" or "textDim") end
	local shownAlpha = data.isSkipped and skippedAlpha or 1
	tile.iconBox:SetAlpha(shownAlpha)
	tile.count:SetAlpha(shownAlpha)
	Planner.FlashOnDip(tile, short > 0 and not data.isSkipped and itemID or nil)
	if data.cheaper and not tile.swapChip then tile.swapChip = createSwapChip(tile) end
	local chip = tile.swapChip
	if chip then chip:SetShown(data.cheaper ~= nil) end
	if data.cheaper then
		chip.icon:SetTexture(C_Item.GetItemIconByID(data.cheaper.item.itemID) or 134400)
		-- From 10g in whole gold, so the chip fits one column.
		local saving = data.cheaper.saving
		chip.label:SetText("-" .. (saving >= 100000 and math.floor(saving / 10000) .. "g" or Style.GoldText(saving, "plain")))
		chip:SetWidth(chipPad + chipIcon + chipIconGap + math.ceil(chip.label:GetStringWidth()) + chipEndPad)
	end
	-- A group that showed a chip this AH visit keeps its room, so the lines do not move with each new price.
	tile.hasChipRoom = data.cheaper ~= nil or data.isChipRoomKept == true
	tile:Show()
end

----------------------------------------------------------------------------------------------------
-- The add field's dropdown: the groups on the left, the items in sections (Planner.AddChoices) on the right. A click
-- adds or removes the item and the list stays open. A section shows 3 items and "Show N more".
----------------------------------------------------------------------------------------------------
local function createDropdown(mainCard, field, onToggle)
	local dropdown = CreateFrame("Frame", nil, mainCard)
	dropdown:SetFrameLevel(mainCard:GetFrameLevel() + 50)
	dropdown:EnableMouse(true)
	dropdown:SetSize(dropdownWidth, dropdownHeight)
	dropdown:SetPoint("TOPRIGHT", field, "BOTTOMRIGHT", 0, -6)
	Style.Popover(dropdown)
	dropdown:Hide()
	local divider = Style.Fill(dropdown, "BORDER", "white", 0.07)
	divider:SetWidth(Style.PixelSize())
	divider:SetPoint("TOPLEFT", groupListWidth, -8)
	divider:SetPoint("BOTTOMLEFT", groupListWidth, 8)
	-- expanded: the section keys opened with "Show N more", and "folded" for the folded sections.
	dropdown.groupKey, dropdown.sections, dropdown.expanded = nil, {}, {}

	local groupKeys = { false }
	for _, group in ipairs(Planner.consumableGroups) do groupKeys[#groupKeys + 1] = group.key end
	dropdown.groupRows = {}
	for index, groupKey in ipairs(groupKeys) do
		local row = CreateFrame("Button", nil, dropdown)
		row:SetHeight(32)
		row:SetPoint("TOPLEFT", 8, -8 - (index - 1) * 32)
		row:SetPoint("TOPRIGHT", dropdown, "TOPLEFT", groupListWidth - 8, -8 - (index - 1) * 32)
		row.selection = Style.Selection(row, "gold", 0.12)
		Style.AddHighlight(row, 0.05)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(20, 20)
		row.icon:SetPoint("LEFT", 8, 0)
		row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		row.icon:SetTexture(groupKey and C_Item.GetItemIconByID(groupIconItemIDs[groupKey]) or "Interface\\Icons\\INV_Misc_Bag_08")
		row.label = Style.Text(row, Style.size.body)
		row.label:SetPoint("LEFT", 36, 0)
		for _, group in ipairs(Planner.consumableGroups) do
			if group.key == groupKey then row.label:SetText(group.name) end
		end
		if not groupKey then row.label:SetText("All") end
		row.groupKey = groupKey or nil
		row:SetScript("OnClick", function(self)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			dropdown.groupKey, dropdown.expanded = self.groupKey, {}
			dropdown.list:ScrollToTop()
			dropdown.Redraw()
		end)
		dropdown.groupRows[index] = row
	end

	dropdown.list = Style.ScrollArea(dropdown)
	dropdown.list:SetPoint("TOPLEFT", groupListWidth + 8, -8)
	dropdown.list:SetPoint("BOTTOMRIGHT", -16, 8)
	local content = dropdown.list.content
	dropdown.headers, dropdown.choiceRows, dropdown.moreLinks = {}, {}, {}
	local function headerAt(index)
		if not dropdown.headers[index] then
			local header = CreateFrame("Frame", nil, content)
			header:SetHeight(sectionHeight)
			header.line = Style.Hairline(header)
			header.line:SetPoint("TOPLEFT")
			header.line:SetPoint("TOPRIGHT")
			header.label = Style.Caption(header, "")
			header.label:SetPoint("BOTTOMLEFT", 8, 4)
			dropdown.headers[index] = header
		end
		return dropdown.headers[index]
	end
	local function choiceRowAt(index)
		if not dropdown.choiceRows[index] then
			local row = CreateFrame("Button", nil, content)
			Style.AddHighlight(row, 0.05)
			row.box = CreateFrame("Frame", nil, row)
			row.box:SetSize(18, 18)
			row.box:SetPoint("LEFT", 8, 0)
			row.boxBorder = Style.Border(row.box, "white", 0.3)
			row.boxFill = Style.Fill(row.box, "BACKGROUND", "gold")
			row.boxFill:SetAllPoints(row.box)
			row.boxCheck = Style.Glyph(row.box, "check", 12, "ink")
			row.boxCheck:SetPoint("CENTER")
			row.icon = Style.Icon(row, 32)
			row.icon:SetPoint("LEFT", 38, 0)
			-- Right: the price with where it comes from, always centered, so all prices line up.
			row.price = Style.Text(row, Style.size.body)
			row.price:SetJustifyH("RIGHT")
			row.price:SetPoint("RIGHT", -10, 0)
			row.source = Style.Glyph(row, "vendor", 14, "textDim")
			row.source:SetPoint("RIGHT", row.price, "LEFT", -6, 0)
			row.level = Style.Text(row, Style.size.caption, "amber")
			row.level:SetPoint("TOPLEFT", 82, -26)
			row.name = Style.Text(row, Style.size.body)
			row.effect = Style.Text(row, Style.size.caption, "textDim")
			local function clickRow()
				PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
				onToggle(row.choice)
			end
			row:SetScript("OnClick", clickRow)
			Planner.SearchItemOnRightClick(row, function(self) return self.choice.itemID end)
			row:HookScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetItemByID(self.choice.itemID)
				GameTooltip:Show()
			end)
			row:SetScript("OnLeave", function() GameTooltip:Hide() end)
			-- The price glyph's tooltip says where the price is from; the row stays lit and a click still toggles it.
			row.sourceHover = CreateFrame("Frame", nil, row)
			row.sourceHover:SetAllPoints(row.source)
			Style.SetTooltip(row.sourceHover, function(self) return self.tooltip end)
			row.sourceHover:HookScript("OnEnter", function()
				row.highlight:SetShown(true)
				row:LockHighlight()
			end)
			row.sourceHover:HookScript("OnLeave", function() row:UnlockHighlight() end)
			row.sourceHover:SetScript("OnMouseUp", function(self, mouseButton)
				if mouseButton == "LeftButton" and self:IsMouseOver() then clickRow() end
			end)
			dropdown.choiceRows[index] = row
		end
		return dropdown.choiceRows[index]
	end
	local function moreLinkAt(index)
		if not dropdown.moreLinks[index] then
			local link = CreateFrame("Button", nil, content)
			link:SetHeight(moreHeight)
			link.label = Style.Wrap(Style.Text(link, Style.size.caption, "gold"))
			link.label:SetPoint("LEFT", 82, 0)
			link.label:SetPoint("RIGHT", -10, 0)
			link:SetScript("OnClick", function(self)
				PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
				dropdown.expanded[self.sectionKey] = true
				dropdown.Redraw()
			end)
			link:SetScript("OnEnter", function(self) Style.SetTextColor(self.label, "goldHover") end)
			link:SetScript("OnLeave", function(self) Style.SetTextColor(self.label, "gold") end)
			dropdown.moreLinks[index] = link
		end
		return dropdown.moreLinks[index]
	end
	dropdown.emptyText = Style.Text(dropdown, Style.size.body, "textDim")
	dropdown.emptyText:SetPoint("TOPLEFT", groupListWidth + 16, -20)

	local function place(frame, y, height)
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", 0, -y)
		frame:SetPoint("TOPRIGHT", 0, -y)
		frame:SetHeight(height)
		frame:Show()
		return y + height
	end
	local function fillChoiceRow(row, choice, isEffectShown, characterLevel)
		row.choice = choice
		local name, _, quality = C_Item.GetItemInfo(choice.itemID)
		if not name then Planner.RequestItemData(choice.itemID) end
		row.icon:SetIcon(C_Item.GetItemIconByID(choice.itemID), quality)
		row.name:SetText(name or choice.name)
		row.boxFill:SetShown(choice.isCarried)
		row.boxCheck:SetShown(choice.isCarried)
		Style.SetBorderColor(row.boxBorder, choice.isCarried and "gold" or "white", choice.isCarried and 1 or 0.3)
		local effect = isEffectShown and choice.effect or nil
		row.effect:SetShown(effect ~= nil)
		row.effect:SetText(effect or "")
		row.price:SetText(choice.price and Style.GoldText(choice.price) or "")
		row.source:SetShown(choice.price ~= nil)
		row.sourceHover:SetShown(choice.price ~= nil)
		if choice.price then
			Style.SetGlyph(row.source, choice.priceSource == "vendor" and "vendor" or "auction", "textDim")
			row.sourceHover.tooltip = choice.priceSource == "vendor" and "Vendor price" or "AH price"
		end
		local isLater = (choice.level or 0) > characterLevel
		row.level:SetShown(isLater or choice.missingSkill ~= nil)
		row.level:SetText(choice.missingSkill or isLater and ("Level " .. choice.level) or "")
		-- The second line: "Level 38" or "Skill 140" in amber, then the effect. Without one the name is centered.
		row.effect:ClearAllPoints()
		row.effect:SetPoint("TOPLEFT", 82 + (row.level:IsShown() and math.ceil(row.level:GetStringWidth()) + 8 or 0), -26)
		row.effect:SetPoint("TOPRIGHT", -(10 + choicePriceWidth), -26)
		local hasSecondLine = effect ~= nil or row.level:IsShown()
		row.name:ClearAllPoints()
		row.name:SetPoint(hasSecondLine and "TOPLEFT" or "LEFT", 82, hasSecondLine and -5 or 0)
		row.name:SetPoint(hasSecondLine and "TOPRIGHT" or "RIGHT", -(10 + choicePriceWidth), hasSecondLine and -5 or 0)
		return choiceHeight
	end

	function dropdown.Redraw()
		local context = dropdown.context
		if not context then return end
		for _, row in ipairs(dropdown.groupRows) do
			row:SetShown(row.groupKey ~= "bandage" or not context.isBandageHidden)
			row.selection:SetShown(row.groupKey == dropdown.groupKey)
			Style.SetTextColor(row.label, row.groupKey == dropdown.groupKey and "gold" or "text")
		end
		dropdown.sections = Planner.AddChoices(context, dropdown.groupKey, field:GetText())
		local y, headerCount, rowCount, linkCount, choiceCount = 0, 0, 0, 0, 0
		local foldedTitles, foldedCount, isFoldedTitle = {}, 0, {}
		for _, section in ipairs(dropdown.sections) do
			choiceCount = choiceCount + #section.choices
			if section.isFolded and not dropdown.expanded.folded then
				foldedCount = foldedCount + #section.choices
				if not isFoldedTitle[section.foldedTitle] then
					isFoldedTitle[section.foldedTitle] = true
					foldedTitles[#foldedTitles + 1] = section.foldedTitle
				end
			else
				if section.title then
					headerCount = headerCount + 1
					local header = headerAt(headerCount)
					header.label:SetText(section.title:upper())
					header.line:SetShown(y > 0)
					y = place(header, y, sectionHeight)
				end
				local isOpen = section.kind == "search" or section.kind == "camp" or dropdown.expanded[section.key]
				local hiddenCount = 0
				for index, choice in ipairs(section.choices) do
					if isOpen or index <= shownPerSection or choice.isCarried then
						rowCount = rowCount + 1
						local row = choiceRowAt(rowCount)
						y = place(row, y, fillChoiceRow(row, choice, section.kind ~= "restore", context.characterLevel))
					else
						hiddenCount = hiddenCount + 1
					end
				end
				if hiddenCount > 0 then
					linkCount = linkCount + 1
					local link = moreLinkAt(linkCount)
					link.sectionKey = section.key
					link.label:SetText("Show " .. hiddenCount .. " more")
					y = place(link, y, moreHeight)
				end
			end
		end
		if foldedCount > 0 then
			linkCount = linkCount + 1
			local link = moreLinkAt(linkCount)
			link.sectionKey = "folded"
			link.label:SetText("Show " .. foldedCount .. " more: " .. table.concat(foldedTitles, ", "))
			-- Many folded stats wrap to a second line: measured once the link has its width.
			place(link, y, moreHeight)
			local linkHeight = math.max(moreHeight, link.label:GetStringHeight() + 10)
			link:SetHeight(linkHeight)
			y = y + linkHeight
		end
		for index = headerCount + 1, #dropdown.headers do dropdown.headers[index]:Hide() end
		for index = rowCount + 1, #dropdown.choiceRows do dropdown.choiceRows[index]:Hide() end
		for index = linkCount + 1, #dropdown.moreLinks do dropdown.moreLinks[index]:Hide() end
		dropdown.list:SetContentHeight(y)
		dropdown.emptyText:SetShown(choiceCount == 0)
		dropdown.emptyText:SetText(field:GetText() == "" and "Nothing here for this level" or "Nothing found")
	end

	dropdown:SetScript("OnShow", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
	dropdown:SetScript("OnHide", function(self) self:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
	Style.MakeMovable(dropdown)
	dropdown:SetScript("OnEvent", function(self)
		if not self:IsMouseOver() and not field:IsMouseOver() then
			self:Hide()
			field:ClearFocus()
		end
	end)
	mainCard:HookScript("OnHide", function() dropdown:Hide() end)
	return dropdown
end

----------------------------------------------------------------------------------------------------
-- The tab
----------------------------------------------------------------------------------------------------
function Planner.BuildConsumablesTab(panel)
	local leftCard, mainCard = Style.Card(panel), Style.Card(panel)
	leftCard:SetPoint("TOPLEFT")
	leftCard:SetPoint("BOTTOMLEFT")
	leftCard:SetWidth(leftWidth)
	mainCard:SetPoint("TOPLEFT", leftCard, "TOPRIGHT", gap, 0)
	mainCard:SetPoint("BOTTOMRIGHT")

	Style.Caption(leftCard, "Level bands"):SetPoint("TOPLEFT", 16, -16)
	local doneLink = Style.Link(leftCard, "", nil, function()
		isDoneBandsShown = not isDoneBandsShown
		Planner.RefreshWindow()
	end)
	doneLink:SetPoint("TOPLEFT", 16, -40)
	local bandRows = {}
	local switchBlock = CreateFrame("Frame", nil, leftCard)
	local switchLine = Style.Hairline(switchBlock)
	switchLine:SetPoint("TOPLEFT")
	switchLine:SetPoint("TOPRIGHT")
	Style.Caption(switchBlock, "Next switch"):SetPoint("TOPLEFT", 0, -16)
	local switchLevel = Style.Text(switchBlock, Style.size.body, "text", true)
	switchLevel:SetPoint("TOPLEFT", 0, -42)
	-- One line per switch, two for a long name ("Mana regen: Greater Mageblood Elixir"), as many as fit under the
	-- bands; the rest is counted on the last line.
	local switchLines = {}
	local switchMeasure = Style.Text(switchBlock, Style.size.body)
	switchMeasure:Hide()
	local function switchLineAt(index, y)
		if not switchLines[index] then switchLines[index] = Style.Wrap(Style.Text(switchBlock, Style.size.body, "textDim")) end
		switchLines[index]:ClearAllPoints()
		switchLines[index]:SetPoint("TOPLEFT", 0, -y)
		switchLines[index]:SetPoint("TOPRIGHT", 0, -y)
		return switchLines[index]
	end

	local function selectBand(bandIndex)
		local windowState = Planner.WindowState()
		windowState.consumablesBandMinLevel = shownBands[bandIndex].minLevel
		Planner.RefreshWindow()
	end

	local caption = Style.Caption(mainCard, "")
	caption:SetPoint("TOPLEFT", 16, -16)
	-- Under the caption: the red "2 low" (under half) and "16 of 19 stocked"; what they count is in the tooltip.
	local progress = CreateFrame("Frame", nil, mainCard)
	progress:SetPoint("TOPLEFT", 16, -36)
	progress:SetSize(1, 24)
	progress:EnableMouse(true)
	local lowChip = Style.Chip(progress, "red")
	lowChip:SetPoint("LEFT")
	local summary = Style.Text(progress, Style.size.body, "textDim")
	Style.SetTooltip(progress, function() return progress.tooltipTitle, progress.tooltip end)
	local addField = Style.EditBox(mainCard, "Add an item")
	addField:SetWidth(260)
	addField:SetPoint("TOPRIGHT", -16, -12)

	-- The main button at the bottom, the same footer as the shopping lists: buys the short tiles at AH item by item or at
	-- the open vendor, else off with where to buy.
	local measures = {}
	for name, spec in pairs({ body = { Style.size.body }, bodySemibold = { Style.size.body, true }, caption = { Style.size.caption } }) do
		measures[name] = Style.Text(panel, spec[1], "text", spec[2])
		measures[name]:Hide()
	end
	local barState
	-- Buys without the dialog at the price shown. A known vendor price goes along, so a dearer AH asks first.
	local function buyAtOnce(request)
		local vendorPrice = Planner.VendorPrice(request.itemID)
		request.isOneClick = true
		request.vendorTotal = request.vendorTotal or vendorPrice and vendorPrice * request.count or nil
		Planner.StartPurchase(request)
	end
	local actions = {}
	function actions.ActionClick(state)
		state = state or barState
		if not state or not state.isEnabled then return end
		if state.mode == "ah" then buyAtOnce(state.purchase)
		elseif state.mode == "vendor" then Planner.BuyFromMerchant(state.offers)
		elseif state.mode == "table" then
			if state.buyRows then Planner.StartBuyTable(state.buyRows) else Planner.ClickBuyTable() end
			Planner.RefreshWindow()
			return
		end
		Planner.RequestRefresh()
	end
	function actions.SecondClick()
		if barState and barState.second then actions.ActionClick(barState.second) end
	end
	local footer = Planner.CreateActionFooter(mainCard, actions, measures)
	footer:Hide()
	-- After the price in the button: its gap to AH usual, like on the tile.
	local footerGap = CreateFrame("Frame", nil, footer.button)
	footerGap:SetHeight(20)
	footerGap:SetPoint("LEFT", footer.button.detail, "RIGHT", 8, 0)
	Style.Pill(footerGap, 20, "panel2", 1)
	footerGap.label = Style.Text(footerGap, Style.size.caption, "green", true)
	footerGap.label:SetPoint("CENTER")

	-- The AH watch, left of the buttons; under them in a narrow window.
	local watch = Planner.CreateAuctionWatch(mainCard)
	watch:Hide()

	-- At AH a click on "Buy 15 items" puts the buy table in the icons' place, until Back, Done or AH closing.
	local buyTable = Planner.CreateBuyTable(mainCard, function() Planner.RefreshWindow() end)
	mainCard:HookScript("OnHide", function() Planner.EndBuyTable() end)
	footer.button:EnableMouseWheel(true)
	footer.button:SetScript("OnMouseWheel", function()
		if not Planner.IsBuyTableShown() then return end
		Planner.ClickBuyTable(true)
		Planner.RequestRefresh("buy")
	end)

	local gridArea = CreateFrame("Frame", nil, mainCard)
	gridArea:SetPoint("TOPLEFT", 16, -76)
	gridArea:SetPoint("BOTTOMRIGHT", -16, 16)
	-- A wider or narrower window changes the number of columns.
	gridArea:SetScript("OnSizeChanged", function(self, width)
		if self:IsShown() and self.filledWidth and self.filledWidth ~= width then Planner.RequestRefresh() end
	end)
	local function gridWidth()
		gridArea.filledWidth = gridArea:GetWidth()
		-- Before the first layout the area has no width yet.
		return gridArea:GetWidth() > 0 and gridArea:GetWidth() or (minColumnWidth * 8)
	end
	local carryArea = CreateFrame("Frame", nil, gridArea)
	carryArea:SetAllPoints(gridArea)

	local function afterEdit()
		Planner.RefreshWindow()
		-- The sell marks keep what the list keeps.
		Planner.RequestRefresh("plan")
		Planner.RequestRefillCheck()
		Planner.CheckCheapAtAuction()
	end
	local dropdown
	-- Only while something is changed. The second click restores; leaving the button takes the question back.
	local restoreButton
	local isRestoreAsked = false
	local function askRestore(isAsked)
		isRestoreAsked = isAsked
		restoreButton:SetKind(isAsked and "warning" or "quiet")
		restoreButton:SetLabel(isAsked and "Restore defaults?" or "Restore defaults")
	end
	restoreButton = Style.Button(mainCard, "Restore defaults", "quiet", function()
		local isConfirmed = isRestoreAsked
		askRestore(not isConfirmed)
		if not isConfirmed then return end
		GameTooltip:Hide()
		Planner.RestoreCarryDefaults(mainCard.addContext.classFile, mainCard.addContext.characterGUID)
		afterEdit()
	end, "reset")
	restoreButton:SetPoint("RIGHT", addField, "LEFT", -8, 0)
	Style.SetTooltip(restoreButton, function() return "Restore defaults", "Every level band gets the planner's own items and counts. Your added items, removals, swaps and skips go." end)
	for _, scriptName in ipairs({ "OnLeave", "OnHide" }) do
		restoreButton:HookScript(scriptName, function() if isRestoreAsked then askRestore(false) end end)
	end
	local carryOwner = { FillTile = fillCarryTile, ShowTooltip = showCarryTooltip, ShowSwapTooltip = showSwapTooltip }
	function carryOwner.ChangeCount(tile, count)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		Planner.SetCarryCount(tile.data.classFile, tile.data.countKey, count, tile.data.defaultNeed, tile.data.characterGUID)
		afterEdit()
	end
	function carryOwner.Remove(tile)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		GameTooltip:Hide()
		tile.SetHover(false)
		Planner.RemoveCarryRow(tile.data.classFile, tile.data, tile.data.characterGUID)
		afterEdit()
	end
	function carryOwner.Swap(tile)
		GameTooltip:Hide()
		tile.SetHover(false)
		Planner.SwapCarryRow(tile.data.classFile, tile.data, tile.data.cheaper.item, tile.data.addLevel, tile.data.characterGUID)
		afterEdit()
	end
	function carryOwner.ButtonClick(_, button)
		if button.vendorOffer then
			Planner.BuyFromMerchant({ button.vendorOffer })
		else
			buyAtOnce(button.action)
			Planner.RequestRefresh()
		end
	end
	-- Only the icon: a second click on a price or chip that just went must not skip the item.
	function carryOwner.TileClick(tile)
		if not tile.iconBox:IsMouseOver() or tile.data.isSkippedByQuest then return end
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		Planner.ToggleCarrySkip(tile.data.classFile, tile.data, tile.data.characterGUID)
		afterEdit()
		showCarryTooltip(tile)
	end
	function carryOwner.TitleClick(groupKey)
		if not dropdown then return end
		dropdown.groupKey, dropdown.expanded = groupKey, {}
		addField:SetText("")
		dropdown.isOpenedByTitle = true
		addField:SetFocus()
		dropdown.isOpenedByTitle = false
		dropdown.Redraw()
		dropdown:Show()
	end
	local carryGrid = createGrid(carryArea, carryOwner)

	-- The add field: a dropped or Shift-clicked item goes in it, like a search for that item. A check box in its list
	-- adds or removes the item and keeps the list open.
	local function toggleChoice(choice)
		local classFile, characterGUID = mainCard.addContext.classFile, mainCard.addContext.characterGUID
		if choice.isCarried then
			Planner.RemoveCarryRow(classFile, choice.carriedRow, characterGUID)
		else
			Planner.AddCarryItem(classFile, { itemID = choice.itemID, name = choice.name, effect = choice.effect, count = choice.count,
				removedKey = choice.removedKey, defaultCount = choice.defaultCount, addedLevel = mainCard.addContext.level }, characterGUID)
		end
		afterEdit()
	end
	local function addChoice(choice)
		Planner.AddCarryItem(mainCard.addContext.classFile, { itemID = choice.itemID, name = choice.name, effect = choice.effect, count = choice.count,
			removedKey = choice.removedKey, defaultCount = choice.defaultCount, addedLevel = mainCard.addContext.level }, mainCard.addContext.characterGUID)
		dropdown:Hide()
		addField:SetText("")
		addField:ClearFocus()
		afterEdit()
	end
	dropdown = createDropdown(mainCard, addField, toggleChoice)
	-- Effects come from spell descriptions that load on request (the add list's sections, the swap chips): while the tab
	-- shows, an answer GameEffect asked for redraws it, one throttled redraw for a burst.
	local effectAnswers = CreateFrame("Frame", nil, mainCard)
	mainCard.effectAnswers = effectAnswers
	mainCard:HookScript("OnShow", function() effectAnswers:RegisterEvent("SPELL_DATA_LOAD_RESULT") end)
	mainCard:HookScript("OnHide", function() effectAnswers:UnregisterEvent("SPELL_DATA_LOAD_RESULT") end)
	effectAnswers:SetScript("OnEvent", function(_, _, spellID, isLoaded)
		-- In combat the redraw when it ends covers it.
		if Planner.TakeEffectSpellAnswer(spellID) and isLoaded and not InCombatLockdown() then Planner.RequestRefresh("items") end
	end)
	addField:HookScript("OnEditFocusGained", function()
		if not dropdown.isOpenedByTitle and not dropdown:IsShown() then dropdown.groupKey, dropdown.expanded = nil, {} end
		dropdown.Redraw()
		dropdown:Show()
	end)
	addField:HookScript("OnTextChanged", function(self, isUserInput)
		if isUserInput or self:GetText():find("item[:=]%d") then
			dropdown.list:ScrollToTop()
			dropdown.Redraw()
			dropdown:Show()
		end
	end)
	addField:HookScript("OnEscapePressed", function() dropdown:Hide() end)
	local function takeCursorItem()
		local cursorType, itemID = GetCursorInfo()
		if cursorType ~= "item" then return end
		ClearCursor()
		addField:SetText("item:" .. itemID)
	end
	addField:SetScript("OnReceiveDrag", takeCursorItem)
	addField:HookScript("OnMouseDown", takeCursorItem)
	-- Shift-click on an item while the field has focus puts its link there, like in chat. Newer clients moved
	-- ChatEdit_InsertLink to ChatFrameUtil.InsertLink; either may be there.
	local function takeLink(link)
		if addField:HasFocus() and type(link) == "string" and link:find("item:%d") then addField:SetText(link) end
	end
	if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", takeLink) end
	if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", takeLink) end

	-- Drop anywhere on the Carry view, like a file on a web page: while an item is on the cursor the grid shows what a
	-- drop does. The zone takes the mouse only then, so the tiles stay clickable.
	local dropZone = CreateFrame("Button", nil, gridArea)
	dropZone:SetAllPoints(gridArea)
	dropZone:SetFrameLevel(gridArea:GetFrameLevel() + 40)
	Style.RoundedFill(dropZone, Style.radius.card):SetColor("panel2", 0.92)
	local dropText = Style.Text(dropZone, Style.size.body, "gold", true)
	dropZone.text = dropText
	dropText:SetPoint("CENTER")
	dropZone:Hide()
	-- The add choice for the item on the cursor, false when it is not a consumable, nil without an item.
	local function cursorChoice()
		local cursorType, itemID = GetCursorInfo()
		if cursorType ~= "item" or not mainCard.addContext then return nil end
		for _, choice in ipairs(Planner.AddChoices(mainCard.addContext, nil, "item:" .. itemID)[1].choices) do
			if choice.itemID == itemID then return choice end
		end
		return false
	end
	local function updateDropZone()
		local isOn = not InCombatLockdown() and carryArea:IsVisible() and GetCursorInfo() == "item"
		dropZone:SetShown(isOn)
		if not isOn then return end
		local choice = cursorChoice()
		if not choice then
			dropText:SetText("Not a consumable")
			Style.SetTextColor(dropText, "textDim")
		elseif choice.isCarried then
			dropText:SetText("Already on your list")
			Style.SetTextColor(dropText, "textDim")
		else
			local groupName = Planner.ItemGroup(choice.itemID)
			for _, group in ipairs(Planner.consumableGroups) do
				if group.key == groupName then groupName = group.name end
			end
			dropText:SetText("Drop to add " .. (C_Item.GetItemInfo(choice.itemID) or choice.name) .. " to " .. groupName)
			Style.SetTextColor(dropText, "gold")
		end
	end
	-- The cursor is watched only while the Carry view is on screen.
	carryArea:HookScript("OnShow", function() dropZone:RegisterEvent("CURSOR_CHANGED") end)
	carryArea:HookScript("OnHide", function()
		dropZone:UnregisterEvent("CURSOR_CHANGED")
		dropZone:Hide()
	end)
	if carryArea:IsVisible() then dropZone:RegisterEvent("CURSOR_CHANGED") end
	dropZone:SetScript("OnEvent", updateDropZone)
	local function dropCursorItem()
		local choice = cursorChoice()
		ClearCursor()
		dropZone:Hide()
		if choice and not choice.isCarried then addChoice(choice) end
	end
	dropZone:SetScript("OnReceiveDrag", dropCursorItem)
	dropZone:SetScript("OnMouseUp", dropCursorItem)

	-- A class without a consumables plan: one line and the classes that have one.
	local empty = CreateFrame("Frame", nil, mainCard)
	empty:SetAllPoints(mainCard)
	local emptyText = Style.Wrap(Style.Text(empty, Style.size.body, "textDim"))
	emptyText:SetJustifyH("CENTER")
	emptyText:SetPoint("LEFT", 48, 24)
	emptyText:SetPoint("RIGHT", -48, 24)
	local emptyButtons = {}

	local function showEmptyState(plan)
		for _, region in ipairs({ caption, progress, addField, restoreButton, watch, gridArea, switchBlock, doneLink, footer }) do region:Hide() end
		for _, row in ipairs(bandRows) do row:Hide() end
		local classFiles = {}
		for classFile in pairs(Planner.consumablePlans) do classFiles[#classFiles + 1] = classFile end
		table.sort(classFiles)
		emptyText:SetText("No consumables plan for " .. Planner.ClassName(plan.classFile) .. " yet")
		-- The buttons go in centered rows that fit the card, so more class plans never run off its edge.
		local buttonGap, rowHeight = 8, 0
		local maxWidth = empty:GetWidth() - 96
		local rows, row, rowWidth = {}, {}, 0
		for index, classFile in ipairs(classFiles) do
			local button = emptyButtons[index] or Style.Button(empty, "", "quiet", function(self) Planner.SelectPlan(nil, self.classFile) end)
			emptyButtons[index] = button
			button.classFile = classFile
			button:SetLabel("Plan as " .. Planner.ClassName(classFile))
			button:Show()
			rowHeight = math.max(rowHeight, button:GetHeight())
			local width = button:GetWidth()
			if #row > 0 and maxWidth > 0 and rowWidth + buttonGap + width > maxWidth then
				rows[#rows + 1] = { buttons = row, width = rowWidth }
				row, rowWidth = {}, 0
			end
			rowWidth = rowWidth + (#row > 0 and buttonGap or 0) + width
			row[#row + 1] = button
		end
		if #row > 0 then rows[#rows + 1] = { buttons = row, width = rowWidth } end
		for rowIndex, buttonRow in ipairs(rows) do
			local x = -buttonRow.width / 2
			for _, button in ipairs(buttonRow.buttons) do
				button:ClearAllPoints()
				button:SetPoint("TOPLEFT", emptyText, "BOTTOM", x, -16 - (rowIndex - 1) * (rowHeight + buttonGap))
				x = x + button:GetWidth() + buttonGap
			end
		end
		for index = #classFiles + 1, #emptyButtons do emptyButtons[index]:Hide() end
		empty:Show()
	end

	-- "2 low" and the text after it.
	local function setProgress(lowCount, text)
		lowChip:SetShown(lowCount > 0)
		lowChip:Set("red", lowCount .. " low")
		summary:SetText(text)
		summary:ClearAllPoints()
		summary:SetPoint("LEFT", lowCount > 0 and (lowChip:GetWidth() + 10) or 0, 0)
		progress:SetWidth((lowCount > 0 and (lowChip:GetWidth() + 10) or 0) + math.ceil(summary:GetStringWidth()))
	end

	-- The groups that showed a swap chip this AH visit (group key to true): they keep its room until the AH closes.
	local chipRoomGroups = {}
	-- The head's right side: the watch beside the buttons, or under them when it does not fit beside "2 low 16 of 19 stocked".
	local function placeWatch()
		watch:SetShown(Planner.isAuctionHouseOpen)
		if not Planner.isAuctionHouseOpen then return false end
		local leftButton = restoreButton:IsShown() and restoreButton or addField
		-- As if Restore defaults always shows: a click that brings it must not move the grid.
		local taken = 16 + addField:GetWidth() + 8 + restoreButton:GetWidth() + 24
		local free = mainCard:GetWidth() - taken - (16 + progressWidth + 24)
		local isBelow = free < watchMinWidth
		watch:ClearAllPoints()
		if isBelow then watch:SetPoint("TOPRIGHT", -16, -54) else watch:SetPoint("RIGHT", leftButton, "LEFT", -24, 0) end
		watch:Fill(isBelow and mainCard:GetWidth() - 32 or free)
		return isBelow
	end
	local function refreshBuyTable()
		for _, region in ipairs({ caption, progress, addField, restoreButton, watch, gridArea, footerGap }) do region:Hide() end
		dropdown:Hide()
		local width = gridWidth()
		barState = Planner.BuyTableFooterState()
		footer.Refresh(barState, width)
		buyTable:ClearAllPoints()
		buyTable:SetPoint("TOP", 0, -12)
		buyTable:SetPoint("BOTTOM", mainCard, "BOTTOM", 0, 16 + footer:GetHeight() + 8)
		buyTable:Fill(width - 16)
		buyTable:Show()
	end
	local function refreshCarry(plan, consumablePlan, band, ownership, professions, weaponKind)
		local rows, campRows, removedRows, removedCampRows = Planner.BandRows(plan, consumablePlan, band, ownership, professions, weaponKind)
		local allRows = {}
		for _, row in ipairs(rows) do allRows[#allRows + 1] = row end
		for _, row in ipairs(campRows) do allRows[#allRows + 1] = row end
		for _, row in ipairs(allRows) do row.classFile, row.characterGUID = plan.classFile, plan.characterGUID end
		-- A short tile whose item has a cheaper twin with the same effect gets the swap chip, when buying the missing ones
		-- saves at least 0.01g.
		-- Only items the character can use now, also on a later band. What a swap replaced may come back: only the
		-- shown items count as on the list.
		local viewLevel = Planner.BandViewLevel(band, plan.level)
		local swapLevel, shownIDs = math.min(viewLevel, plan.level), {}
		for _, row in ipairs(rows) do shownIDs[row.pick.itemIDs[1]] = true end
		for _, row in ipairs(rows) do
			local short = row.need - row.have
			local cheaper, ownEach
			if short > 0 and not (row.isBlocked or row.isSkipped) then cheaper, ownEach = Planner.CheaperSameEffect(row, swapLevel, plan.classFile, shownIDs) end
			local saving = cheaper and (ownEach - cheaper.each) * short
			row.cheaper = saving and saving >= 100 and { item = cheaper, ownEach = ownEach, saving = saving } or nil
			-- An added item swapped keeps the band level, like one added in the add field.
			row.addLevel = viewLevel
			if row.cheaper and Planner.isAuctionHouseOpen then chipRoomGroups[row.group] = true end
		end
		if not Planner.isAuctionHouseOpen then chipRoomGroups = {} end
		for _, row in ipairs(rows) do
			row.isChipRoomKept = Planner.isAuctionHouseOpen and chipRoomGroups[row.group] or nil
		end
		-- What the open vendor sells of the missing items.
		local offerByItemID = {}
		if Planner.isMerchantOpen then
			local wanted = {}
			for _, row in ipairs(rows) do
				if not (row.isBlocked or row.isSkipped) then
					wanted[#wanted + 1] = { section = "vendor", buy = row.need - row.have, itemID = row.pick.itemIDs[1], name = row.pick.name }
				end
			end
			for _, offer in ipairs(Planner.MerchantOffers(wanted)) do offerByItemID[offer.itemID] = offer end
		end
		for _, row in ipairs(rows) do row.vendorOffer = offerByItemID[row.pick.itemIDs[1]] end
		-- The main button: the short rows as shopping rows, at the vendor or AH like their tiles, kits at AH. Bought ones
		-- in the mail stay, so "Item 2 of 5" counts on.
		local buyRows, rowByItemID = {}, {}
		for _, row in ipairs(allRows) do
			local itemID = row.camp and row.camp.itemID or row.pick.itemIDs[1]
			local short = math.max(0, row.need - row.have)
			-- At a vendor that sells it, like its tile. A bind on pickup item only a vendor sells: else it is crafted.
			local isVendor = not row.camp and (row.vendorOffer ~= nil or isVendorBuy(row.pick))
			if not (row.isBlocked or row.isSkipped) and (short > 0 or (row.inMail or 0) > 0) and (isVendor or not Planner.IsBindOnPickup(itemID)) then
				local unitPrice = isVendor and Planner.VendorPrice(itemID) or not isVendor and Planner.ItemAuctionPrice(itemID) or nil
				local auctionTotal = Planner.AuctionCost(itemID, short)
				-- Far over AH usual: the main button turns amber, and its Buy asks first.
				local isSpike = not isVendor and short > 0 and auctionTotal and Planner.UsualTotalJumped(itemID, short, auctionTotal) ~= nil
				if isSpike then unitPrice = math.ceil(auctionTotal / short) end
				buyRows[#buyRows + 1] = { itemID = itemID, name = row.camp and (row.camp.name .. " Kit") or row.pick.name, need = row.need,
					have = row.have, buy = short, inMail = row.inMail or 0, section = isVendor and "vendor" or "ah", unitPrice = unitPrice,
					total = isVendor and unitPrice and unitPrice * short or not isVendor and auctionTotal or nil,
					auctionTotal = isVendor and auctionTotal or nil, spikeUsual = isSpike and Planner.WatchUsualPrice(itemID) or nil }
				rowByItemID[itemID] = row
			end
			row.isActionTarget = false
		end
		-- The AH watch keeps the prices of what is still to buy at AH new.
		local watchedItemIDs = {}
		for _, buyRow in ipairs(buyRows) do
			if buyRow.section == "ah" and buyRow.buy > 0 then watchedItemIDs[#watchedItemIDs + 1] = buyRow.itemID end
		end
		Planner.SetWatchedShoppingItems(gridArea, watchedItemIDs)
		local newState = Planner.BuyActionBarState(buyRows)
		-- At AH with more than one to buy: the scan and the buy table first.
		if newState and newState.mode == "ah" then
			local shortRows, total = {}, 0
			for _, buyRow in ipairs(buyRows) do
				local rowTotal = buyRow.section == "vendor" and buyRow.auctionTotal or buyRow.total
				if buyRow.buy > 0 and not Planner.IsBindOnPickup(buyRow.itemID) then
					shortRows[#shortRows + 1] = buyRow
					total = total and rowTotal and total + rowTotal
				end
			end
			if #shortRows > 1 then
				newState = { mode = "table", buyRows = shortRows, label = "Buy " .. #shortRows .. " items", price = total or nil, shortLabel = "Buy " .. #shortRows .. " items",
					isEnabled = Planner.BuyBlocker() == nil, blocker = Planner.BuyBlocker() }
			end
		end
		barState = Planner.HoldBuyTarget(mainCard, newState)
		local targets = barState and (barState.mode == "ah" and barState.purchase and { barState.purchase } or barState.mode == "vendor" and barState.offers) or {}
		for _, target in ipairs(targets) do
			if rowByItemID[target.itemID] then rowByItemID[target.itemID].isActionTarget = true end
		end
		footer.Refresh(barState, gridWidth())
		local target = barState and barState.mode == "ah" and barState.purchase
		-- A vendor item: the line above has the vendor's price to compare.
		local targetGap = target and target.shownTotal and not barState.vendorTotal and Planner.ShoppingGap({ itemID = target.itemID, buy = target.count, total = target.shownTotal })
		footerGap:SetShown(targetGap and targetGap.colorName ~= nil or false)
		footerGap:SetAlpha(barState and barState.isEnabled and 1 or 0.4)
		if footerGap:IsShown() then
			footerGap.label:SetText(targetGap.percentText)
			Style.SetTextColor(footerGap.label, targetGap.colorName)
			footerGap:SetWidth(math.ceil(footerGap.label:GetStringWidth()) + 16)
		end
		gridArea:SetPoint("BOTTOMRIGHT", mainCard, "BOTTOMRIGHT", -16, footer:IsShown() and (16 + footer:GetHeight() + 8) or 16)
		local stockedCount, plannedCount = Planner.CarryProgress(allRows)
		caption:SetText(bandName(band):upper())
		setProgress(#Planner.RefillRows(allRows), stockedCount .. " of " .. plannedCount .. " stocked")
		progress.tooltipTitle = plan.character and ("Counts " .. Planner.CharacterName(plan.character) .. "'s bags and bank, yours, and mail")
			or "Counts bags, bank and mail"
		progress.tooltip = "Low: under half of your count"
		local allRemovedRows = {}
		for _, row in ipairs(removedRows) do allRemovedRows[#allRemovedRows + 1] = row end
		for _, row in ipairs(removedCampRows) do allRemovedRows[#allRemovedRows + 1] = row end
		-- Bandages hide until First Aid is learned.
		local isBandageHidden = Planner.KnowsProfession(professions, "First Aid") == false
		mainCard.addContext = {
			consumablePlan = consumablePlan, band = band, level = Planner.BandViewLevel(band, plan.level), classFile = plan.classFile,
			characterGUID = plan.characterGUID,
			characterLevel = plan.level, shownRows = allRows, removedRows = allRemovedRows, isBandageHidden = isBandageHidden,
			weights = Planner.ConsumableWeights(plan), craftRecipes = ownership.craftRecipes, isFiltered = Planner.IsAuctionatorReady(),
			professions = professions,
		}
		dropdown.context = mainCard.addContext
		restoreButton:SetShown(Planner.HasCarryEdits(plan.classFile, plan.characterGUID))
		gridArea:SetPoint("TOPLEFT", 16, placeWatch() and -(76 + watchRowHeight) or -76)
		if dropdown:IsShown() then dropdown.Redraw() end
		local groups = {}
		for _, group in ipairs(Planner.consumableGroups) do
			local items = {}
			for _, row in ipairs(allRows) do
				if row.group == group.key and not row.isBlocked then items[#items + 1] = row end
			end
			if group.key == "elixir" then
				local weights = mainCard.addContext.weights
				items = Planner.BuffRuns(items, function(row)
					return row.pick.effect ~= "" and row.pick.effect or Planner.ConsumableEffect(row.pick.itemIDs[1])
				end, weights)
			end
			if #items > 0 and not (group.key == "bandage" and isBandageHidden) then
				groups[#groups + 1] = { key = group.key, title = group.name, items = items }
			end
		end
		-- The lowest listings at the AH: the carried items but those that bind on pickup (vendor items too: the AH may sell them for less), the kits
		-- and the camps' materials for craft or kit.
		if Planner.isAuctionHouseOpen then
			local itemIDs = {}
			for _, row in ipairs(rows) do
				itemIDs[#itemIDs + 1] = row.pick.itemIDs[1]
				-- A chip's item too, so its price is today's listing, not an old one.
				if row.cheaper then itemIDs[#itemIDs + 1] = row.cheaper.item.itemID end
			end
			for _, row in ipairs(campRows) do
				itemIDs[#itemIDs + 1] = row.camp.itemID
				for _, part in ipairs(row.reagents) do itemIDs[#itemIDs + 1] = part.reagent.itemID end
			end
			Planner.SearchLowestListings(itemIDs, false, true)
		end
		carryGrid:Layout(groups, gridWidth())
		if band.minLevel ~= carryGrid.bandMinLevel then carryGrid.scroll:ScrollToTop() end
		carryGrid.bandMinLevel = band.minLevel
	end

	return function(plan)
		local isOpening = lastOpenCount ~= Planner.windowOpenCount
		lastOpenCount = Planner.windowOpenCount
		local windowState = Planner.WindowState()
		local consumablePlan = Planner.ConsumablePlan(plan.classFile, plan.specName)
		if not consumablePlan then
			Planner.EndBuyTable()
			buyTable:Hide()
			showEmptyState(plan)
			return
		end
		empty:Hide()
		for _, region in ipairs({ caption, progress, addField, gridArea }) do region:Show() end
		local bands = consumablePlan.bands
		local ownership = Planner.CollectOwnership(plan)
		local professions = plan.character and plan.character.professions or Planner.ReadProfessions()
		local weaponKind = Planner.MainHandWeaponKind(plan)
		local currentIndex
		for index, band in ipairs(bands) do
			if band.minLevel <= plan.level then currentIndex = index end
		end
		-- On the last band, or with one band, there is nothing to pick: the band card hides and the grid takes its room.
		local isBandListShown = #bands > 1 and currentIndex ~= #bands
		-- The picked band, unless it is gone from the plan or you outleveled it since the window was open last.
		shownBands, selectedBandIndex = bands, nil
		for index, band in ipairs(bands) do
			if band.minLevel == windowState.consumablesBandMinLevel then selectedBandIndex = index end
		end
		if not selectedBandIndex or not isBandListShown or (isOpening and bands[selectedBandIndex].maxLevel < plan.level) then
			windowState.consumablesBandMinLevel = nil
			selectedBandIndex = currentIndex or 1
		end

		-- Left: the done bands folded behind a link, the current band and later ones, then the next switch.
		local doneCount = 0
		for _, band in ipairs(bands) do
			if band.maxLevel < plan.level then doneCount = doneCount + 1 end
		end
		doneLink:SetShown(doneCount > 0)
		doneLink:SetLabel(isDoneBandsShown and "Hide done bands" or ("Show " .. doneCount .. (doneCount == 1 and " done band" or " done bands")))
		local bandY, rowIndex = doneCount > 0 and 70 or 42, 0
		-- Each band's stocked and planned count, kept on the ownership (a new table once bags, mail or the plan change)
		-- until the level, the weapon or a profession changes.
		local progressKey = plan.level .. ":" .. tostring(weaponKind)
		for _, profession in ipairs(professions or {}) do progressKey = progressKey .. ":" .. tostring(profession.skillLine) .. "=" .. (profession.rank or 0) end
		if ownership.carryProgressKey ~= progressKey then ownership.carryProgressKey, ownership.carryProgressByBand = progressKey, {} end
		for index, band in ipairs(bands) do
			local isDone = band.maxLevel < plan.level
			if not isDone or isDoneBandsShown then
				rowIndex = rowIndex + 1
				local row = bandRows[rowIndex]
				if not row then
					row = createBandRow(leftCard, selectBand)
					bandRows[rowIndex] = row
				end
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", 12, -bandY)
				row:SetPoint("TOPRIGHT", -12, -bandY)
				bandY = bandY + Style.rowHeight.band + 2
				row.bandIndex = index
				row:Show()
				row.selection:SetShown(index == selectedBandIndex)
				row.name:SetText(bandName(band))
				local isCurrent = index == currentIndex and not isDone
				local carryProgress = ownership.carryProgressByBand[band]
				if not carryProgress then
					local rowsOfBand, campRows = Planner.BandRows(plan, consumablePlan, band, ownership, professions, weaponKind)
					for _, campRow in ipairs(campRows) do rowsOfBand[#rowsOfBand + 1] = campRow end
					local stocked, planned = Planner.CarryProgress(rowsOfBand)
					carryProgress = { stocked = stocked, planned = planned }
					ownership.carryProgressByBand[band] = carryProgress
				end
				local stockedCount, plannedCount = carryProgress.stocked, carryProgress.planned
				row.nowChip:SetShown(isCurrent)
				row.check:SetShown(isDone)
				row.count:ClearAllPoints()
				row.count:SetPoint("RIGHT", isDone and -32 or -12, 0)
				row.count:SetText(isDone and "done" or isCurrent and (stockedCount .. " / " .. plannedCount) or (plannedCount .. " items"))
				Style.SetTextColor(row.name, isDone and "faint" or "text")
				Style.SetTextColor(row.count, isDone and "faint" or "textDim")
			end
		end
		for index = rowIndex + 1, #bandRows do bandRows[index]:Hide() end
		local band = bands[selectedBandIndex]
		-- The next change after the level the band is shown at, wherever it is in the plan.
		local nextLevel, switches = Planner.NextSwitch(consumablePlan, Planner.BandViewLevel(band, plan.level), weaponKind)
		switchBlock:SetShown(nextLevel ~= nil)
		leftCard:SetShown(isBandListShown)
		mainCard:ClearAllPoints()
		mainCard:SetPoint("TOPLEFT", isBandListShown and leftCard or panel, isBandListShown and "TOPRIGHT" or "TOPLEFT", isBandListShown and gap or 0, 0)
		mainCard:SetPoint("BOTTOMRIGHT")
		for _, line in ipairs(switchLines) do line:Hide() end
		if nextLevel then
			local switchY = bandY + 12
			switchBlock:ClearAllPoints()
			switchBlock:SetPoint("TOPLEFT", 16, -switchY)
			switchBlock:SetPoint("BOTTOMRIGHT", -16, 16)
			switchLevel:SetText("Level " .. nextLevel)
			local cardHeight = leftCard:GetHeight()
			local bottom = cardHeight > 0 and (cardHeight - switchY - 16) or math.huge
			local y = 66
			for index, switch in ipairs(switches) do
				-- "Strength buff" reads as "Strength", "Weapon stone" as "Stone".
				local shortName = switch.category.name:gsub(" buff$", ""):gsub(" elixir$", ""):gsub(" potion$", ""):gsub("^Weapon stone$", "Stone")
				local label = shortName .. (weaponKind == nil and switch.pick.weapon and (", " .. switch.pick.weapon) or "")
				local text = label .. ": " .. Style.Colorize("text", Planner.ConsumableName(switch.pick.itemIDs[1], switch.pick))
				local height = Style.StringWidth(switchMeasure, text) > leftWidth - 32 and 42 or 22
				-- The last line that fits counts the rest, unless this switch is the last one.
				if index > 1 and y + height + (index < #switches and 22 or 0) > bottom then
					local line = switchLineAt(index, y)
					line:SetText("+" .. (#switches - index + 1) .. " more")
					line:Show()
					break
				end
				local line = switchLineAt(index, y)
				line:SetText(text)
				line:Show()
				y = y + height
			end
		end

		-- The table is for one list: another character, plan or band ends it (AH closing: Auction.lua).
		local listKey = table.concat({ plan.classFile, tostring(plan.characterGUID), tostring(plan.specName), tostring(plan.isClassPlan), band.minLevel }, ":")
		if buyTable.listKey ~= listKey then Planner.EndBuyTable() end
		buyTable.listKey = listKey
		if Planner.IsBuyTableShown() then
			refreshBuyTable()
			return
		end
		buyTable:Hide()
		refreshCarry(plan, consumablePlan, band, ownership, professions, weaponKind)
	end
end
