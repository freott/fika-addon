-- The Biomes list of Gear > Sims: per raid, each monster type of its bosses and each kind of zone where an item gains (left),
-- and the picked group's Owned and Missing pieces with folding alternatives and per-character blacklist (right).
-- The logic is BiomeSims.lua.

local _, Planner = ...
local Style = Planner.Style
local columnHead = Planner.SimColumnHead
local gainText = Planner.GainText

local bandHeight, groupHeight = 36, 36
local itemHeight, altHeight, blacklistRowHeight = 50, 44, 36
local rightHeaderHeight = 56
local ownedColumnWidth, totalColumnWidth = 60, 80
local gainColumnWidth, slotColumnWidth, blacklistButtonSpace = 64, 92, 32
local portraitMask = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

local placeChipInfo = {
	equipped = { "Equipped", "green" },
	bags = { "In bags", "neutral" },
	bank = { "In bank", "neutral" },
	mail = { "In mail", "neutral" },
	bought = { "Bought", "neutral" },
	carried = { "Carried", "neutral" },
}

local function sourceLineText(source)
	if not source then return "" end
	local text = Planner.ItemSourceText(source)
	local chance = Planner.DropChanceText(source)
	return chance ~= "" and (text .. " · " .. chance) or text
end

local function setBossPortrait(texture, portraitID)
	if SetPortraitTextureFromCreatureDisplayID then
		SetPortraitTextureFromCreatureDisplayID(texture, portraitID)
	end
end

local function createBossFace(parent, size, ownerRow)
	local face = CreateFrame("Button", nil, parent)
	face:SetSize(size, size)
	face.portrait = face:CreateTexture(nil, "ARTWORK")
	face.portrait:SetAllPoints(face)
	Style.SetTooltip(face, function()
		if not face.boss then return nil end
		return face.boss.name, table.concat(face.boss.types, ", ")
	end)
	if ownerRow then
		face:HookScript("OnEnter", function() ownerRow:LockHighlight() end)
		face:HookScript("OnLeave", function() ownerRow:UnlockHighlight() end)
		face:SetScript("OnClick", function() ownerRow:Click() end)
	end
	return face
end

local function showItemTooltip(owner, itemID)
	if not itemID then return end
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(itemID)
	GameTooltip:Show()
end

local function handleModifiedClick(itemID)
	if not (itemID and IsModifiedClick()) then return end
	local link = select(2, C_Item.GetItemInfo(itemID))
	if link then HandleModifiedItemClick(link) end
end

-- Builds the Biomes list inside parentLeft and the detail card inside parentRight.
-- Returns draw(plan, ownership): pass plan == nil to hide both panels.
function Planner.BuildBiomesView(parentLeft, parentRight, state)
	local left = CreateFrame("Frame", nil, parentLeft)
	left:SetAllPoints(parentLeft)
	left:Hide()
	local right = CreateFrame("Frame", nil, parentRight)
	right:SetAllPoints(parentRight)
	right:Hide()

	local openAlternatives = {}
	local isBlacklistOpen = true
	local activePlan, activeOwnership, activeGuid

	-- Reset folded alternatives when the view closes.
	left:HookScript("OnHide", function() openAlternatives = {} end)

	----------------------------------------------------------------------------------------------------
	-- Left panel: column heads, raid bands and monster-type / zone rows
	----------------------------------------------------------------------------------------------------
	local emptyText = Style.Text(left, Style.size.body, "textDim")
	emptyText:SetPoint("TOP", 0, -84)
	emptyText:SetText("No biome sims for this build yet")
	emptyText:Hide()

	local totalHead = columnHead(left, "Total DPS", 16, totalColumnWidth)
	local ownedHead = columnHead(left, "Owned", 16 + totalColumnWidth, ownedColumnWidth)
	local leftArea = Style.ScrollArea(left)
	leftArea:SetPoint("TOPLEFT", 8, -44)
	leftArea:SetPoint("BOTTOMRIGHT", -12, 12)

	local raidRows, groupRows = {}, {}
	local function raidRowAt(index)
		if raidRows[index] then return raidRows[index] end
		local row = CreateFrame("Frame", nil, leftArea.content)
		row.isBiomeRaidRow = true
		row:SetHeight(bandHeight)
		local fill = Style.Fill(row, "BACKGROUND", "ink", 0.35)
		fill:SetAllPoints(row)
		row.icon = Style.Icon(row, 22)
		row.icon:SetPoint("LEFT", 8, 0)
		row.title = Style.Text(row, Style.size.body, "title", true)
		row.title:SetPoint("LEFT", 38, 0)
		raidRows[index] = row
		return row
	end

	local function groupRowAt(index)
		if groupRows[index] then return groupRows[index] end
		local row = CreateFrame("Button", nil, leftArea.content)
		row.isBiomeGroupRow = true
		row:SetHeight(groupHeight)
		row.selection = Style.Selection(row, "white", 0.06)
		Style.AddHighlight(row, 0.05)
		row.name = Style.Text(row, Style.size.body)
		row.name:SetPoint("LEFT", 24, 0)
		row.zoneTag = Style.Text(row, Style.size.caption, "textDim")
		row.zoneTag:SetPoint("LEFT", 136, 0)
		row.zoneTag:SetText("All bosses")
		row.faces = {}
		row.count = Style.Text(row, Style.size.caption, "textDim")
		row.count:SetPoint("RIGHT", -(4 + totalColumnWidth), 0)
		row.gain = Style.Text(row, Style.size.body, "green", true)
		row.gain:SetPoint("RIGHT", -4, 0)
		row:SetScript("OnClick", function(self)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			Planner.WindowState().simBiome = self.group.key
			if state then state.isScrollToTop = true end
			Planner.RefreshWindow()
		end)
		groupRows[index] = row
		return row
	end

	----------------------------------------------------------------------------------------------------
	-- Right panel: group header, Owned / Missing bands, item rows, alternatives and Blacklist footer
	----------------------------------------------------------------------------------------------------
	local header = CreateFrame("Frame", nil, right)
	header:SetHeight(rightHeaderHeight)
	header:SetPoint("TOPLEFT")
	header:SetPoint("TOPRIGHT")
	local headerFaces = {}
	local headerZoneIcon = header:CreateTexture(nil, "ARTWORK")
	headerZoneIcon:SetSize(32, 32)
	headerZoneIcon:SetPoint("LEFT", 16, 0)
	headerZoneIcon:SetMask(portraitMask)
	local headerTitle = Style.Text(header, Style.size.title, "title", true)
	local headerSub = Style.Text(header, Style.size.caption, "textDim")
	local headerGain = Style.Text(header, Style.size.title, "green", true)
	headerGain:SetPoint("RIGHT", -16, 0)
	local headerTotalLabel = Style.Text(header, Style.size.caption, "faint")
	headerTotalLabel:SetPoint("RIGHT", headerGain, "LEFT", -8, 0)

	local rightArea = Style.ScrollArea(right)
	rightArea:SetPoint("TOPLEFT", 8, -rightHeaderHeight)
	rightArea:SetPoint("BOTTOMRIGHT", -12, 12)

	local draw

	local sectionBands = {}
	local function sectionBandAt(index)
		if sectionBands[index] then return sectionBands[index] end
		local band = CreateFrame("Frame", nil, rightArea.content)
		band.isBiomeSectionBand = true
		band:SetHeight(bandHeight)
		local fill = Style.Fill(band, "BACKGROUND", "ink", 0.35)
		fill:SetAllPoints(band)
		band.title = Style.Text(band, Style.size.body, "title", true)
		band.title:SetPoint("LEFT", 8, 0)
		band.gain = Style.Text(band, Style.size.body, "green", true)
		band.gain:SetPoint("RIGHT", -4, 0)
		sectionBands[index] = band
		return band
	end

	local function createBlacklistButton(row)
		local button = CreateFrame("Button", nil, row)
		button:SetSize(24, 24)
		button:SetPoint("RIGHT", -(4 + gainColumnWidth + slotColumnWidth + 8), 0)
		local fill = Style.RoundedFill(button, Style.radius.box)
		fill:SetColor("white", 0.08)
		button.glyph = Style.Glyph(button, "close", 12, "textDim")
		button.glyph:SetPoint("CENTER")
		Style.SetTooltip(button, function() return "Blacklist", "Exclude from biome totals. Can be restored below." end)
		button:HookScript("OnEnter", function()
			row:LockHighlight()
			Style.SetGlyph(button.glyph, "close", "text")
			button:Show()
		end)
		button:HookScript("OnLeave", function()
			row:UnlockHighlight()
			Style.SetGlyph(button.glyph, "close", "textDim")
			row:UpdateHover()
		end)
		button:SetScript("OnClick", function()
			if not (activePlan and row.itemID) then return end
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
			Planner.SetBiomeBlacklisted(activePlan, row.itemID, true)
			Planner.RefreshWindow()
		end)
		button:Hide()
		return button
	end

	local itemRows = {}
	local function itemRowAt(index)
		if itemRows[index] then return itemRows[index] end
		local row = CreateFrame("Button", nil, rightArea.content)
		row.isBiomeItemRow = true
		row:SetHeight(itemHeight)
		Style.AddHighlight(row, 0.05)
		row.icon = Planner.GearItemIcon(row, 36)
		row.icon:SetPoint("LEFT", 8, 0)
		row.name = Style.Text(row, Style.size.body)
		row.source = Style.Text(row, Style.size.caption, "textDim")
		row.source:SetPoint("TOPLEFT", 52, -27)
		row.source:SetPoint("RIGHT", -(4 + gainColumnWidth + slotColumnWidth + blacklistButtonSpace + 4), 0)
		row.placeChip = Style.Chip(row, "neutral", 16)
		row.altButton = CreateFrame("Button", nil, row)
		row.altButton:SetHeight(22)
		row.altButton.label = Style.Text(row.altButton, Style.size.caption, "textDim")
		row.altButton.label:SetPoint("LEFT")
		row.altButton.chevron = Style.Glyph(row.altButton, "chevron", 11, "textDim")
		row.altButton.chevron:SetPoint("LEFT", row.altButton.label, "RIGHT", 4, 0)
		row.slot = Style.Text(row, Style.size.caption, "textDim")
		row.slot:SetWidth(slotColumnWidth)
		row.slot:SetPoint("RIGHT", -(4 + gainColumnWidth), 0)
		row.gain = Style.Text(row, Style.size.body, "green", true)
		row.gain:SetPoint("RIGHT", -4, 0)
		row.blacklistButton = createBlacklistButton(row)

		function row:UpdateHover()
			local isOver = self:IsMouseOver() or self.blacklistButton:IsMouseOver()
				or self.icon:IsMouseOver() or (self.altButton:IsShown() and self.altButton:IsMouseOver())
			self.blacklistButton:SetShown(isOver)
		end
		row:HookScript("OnEnter", function(self)
			self.blacklistButton:Show()
			showItemTooltip(self, self.itemID)
		end)
		row:HookScript("OnLeave", function(self)
			GameTooltip:Hide()
			self:UpdateHover()
		end)
		row.icon:HookScript("OnEnter", function() row.blacklistButton:Show() end)
		row.icon:HookScript("OnLeave", function() row:UpdateHover() end)
		row.altButton:HookScript("OnEnter", function(self)
			row:LockHighlight()
			Style.SetTextColor(self.label, "text")
			Style.SetGlyph(self.chevron, "chevron", "text")
			row.blacklistButton:Show()
		end)
		row.altButton:HookScript("OnLeave", function(self)
			row:UnlockHighlight()
			Style.SetTextColor(self.label, "textDim")
			Style.SetGlyph(self.chevron, "chevron", "textDim")
			row:UpdateHover()
		end)
		row.altButton:SetScript("OnClick", function()
			if not row.altKey then return end
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			openAlternatives[row.altKey] = not openAlternatives[row.altKey] or nil
			draw(activePlan, activeOwnership)
		end)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		Planner.SearchItemOnRightClick(row)
		row:SetScript("OnClick", function(self, button)
			if button ~= "RightButton" then handleModifiedClick(self.itemID) end
		end)
		itemRows[index] = row
		return row
	end

	local altRows = {}
	local function altRowAt(index)
		if altRows[index] then return altRows[index] end
		local row = CreateFrame("Button", nil, rightArea.content)
		row.isBiomeAltRow = true
		row:SetHeight(altHeight)
		Style.AddHighlight(row, 0.05)
		row.icon = Planner.GearItemIcon(row, 28)
		row.icon:SetPoint("LEFT", 8, 0)
		row.icon:SetAlpha(0.65)
		row.name = Style.Text(row, Style.size.caption + 1, "textDim")
		row.name:SetPoint("TOPLEFT", 44, -4)
		row.source = Style.Text(row, Style.size.caption, "textDim")
		row.source:SetPoint("TOPLEFT", 44, -23)
		row.source:SetPoint("RIGHT", -(4 + gainColumnWidth + slotColumnWidth + blacklistButtonSpace + 4), 0)
		row.slot = Style.Text(row, Style.size.caption, "textDim")
		row.slot:SetWidth(slotColumnWidth)
		row.slot:SetPoint("RIGHT", -(4 + gainColumnWidth), 0)
		row.gain = Style.Text(row, Style.size.body, "textDim")
		row.gain:SetPoint("RIGHT", -4, 0)
		row.blacklistButton = createBlacklistButton(row)

		function row:UpdateHover()
			local isOver = self:IsMouseOver() or self.blacklistButton:IsMouseOver() or self.icon:IsMouseOver()
			self.blacklistButton:SetShown(isOver)
		end
		row:HookScript("OnEnter", function(self)
			self.blacklistButton:Show()
			showItemTooltip(self, self.itemID)
		end)
		row:HookScript("OnLeave", function(self)
			GameTooltip:Hide()
			self:UpdateHover()
		end)
		row.icon:HookScript("OnEnter", function() row.blacklistButton:Show() end)
		row.icon:HookScript("OnLeave", function() row:UpdateHover() end)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		Planner.SearchItemOnRightClick(row)
		row:SetScript("OnClick", function(self, button)
			if button ~= "RightButton" then handleModifiedClick(self.itemID) end
		end)
		altRows[index] = row
		return row
	end

	-- Blacklist footer at the bottom of the right card.
	local blacklistBox = CreateFrame("Frame", nil, right)
	blacklistBox:SetPoint("BOTTOMLEFT")
	blacklistBox:SetPoint("BOTTOMRIGHT")
	local blacklistFill = Style.Fill(blacklistBox, "BACKGROUND", "ink", 0.22)
	blacklistFill:SetAllPoints(blacklistBox)
	local blacklistLine = Style.Hairline(blacklistBox, 0.08)
	blacklistLine:SetPoint("TOPLEFT")
	blacklistLine:SetPoint("TOPRIGHT")
	local blacklistHeader = CreateFrame("Button", nil, blacklistBox)
	blacklistHeader:SetHeight(28)
	blacklistHeader:SetPoint("TOPLEFT", 12, -6)
	blacklistHeader:SetPoint("TOPRIGHT", -12, -6)
	Style.AddHighlight(blacklistHeader, 0.05)
	blacklistHeader.label = Style.Text(blacklistHeader, Style.size.caption, "textDim")
	blacklistHeader.label:SetPoint("LEFT", 4, 0)
	blacklistHeader.label:SetText("Blacklist")
	blacklistHeader.count = Style.Text(blacklistHeader, Style.size.caption, "faint")
	blacklistHeader.count:SetPoint("LEFT", blacklistHeader.label, "RIGHT", 6, 0)
	blacklistHeader.chevron = Style.Glyph(blacklistHeader, "chevron", 11, "faint")
	blacklistHeader.chevron:SetPoint("LEFT", blacklistHeader.count, "RIGHT", 6, 0)
	blacklistHeader:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		isBlacklistOpen = not isBlacklistOpen
		draw(activePlan, activeOwnership)
	end)
	local blacklistArea = Style.ScrollArea(blacklistBox)
	blacklistArea:SetPoint("TOPLEFT", 8, -36)
	blacklistArea:SetPoint("BOTTOMRIGHT", -12, 8)
	local blacklistRows = {}
	local function blacklistRowAt(index)
		if blacklistRows[index] then return blacklistRows[index] end
		local row = CreateFrame("Button", nil, blacklistArea.content)
		row.isBiomeBlacklistRow = true
		row:SetHeight(blacklistRowHeight)
		row:SetPoint("TOPLEFT", 0, -(index - 1) * blacklistRowHeight)
		row:SetPoint("TOPRIGHT", 0, -(index - 1) * blacklistRowHeight)
		Style.AddHighlight(row, 0.05)
		row.icon = Planner.GearItemIcon(row, 24)
		row.icon:SetPoint("LEFT", 8, 0)
		row.name = Style.Text(row, Style.size.caption, "textDim")
		row.name:SetPoint("LEFT", 40, 0)
		row.removeButton = Style.Button(row, "Remove", "quiet", function()
			if not (activePlan and row.itemID) then return end
			Planner.SetBiomeBlacklisted(activePlan, row.itemID, false)
			Planner.RefreshWindow()
		end, nil, 24)
		row.removeButton:SetPoint("RIGHT", -4, 0)
		row.slot = Style.Text(row, Style.size.caption, "faint")
		row.slot:SetWidth(slotColumnWidth)
		row.slot:SetPoint("RIGHT", row.removeButton, "LEFT", -12, 0)
		row:HookScript("OnEnter", function(self) showItemTooltip(self, self.itemID) end)
		row:HookScript("OnLeave", function() GameTooltip:Hide() end)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		Planner.SearchItemOnRightClick(row)
		row:SetScript("OnClick", function(self, button)
			if button ~= "RightButton" then handleModifiedClick(self.itemID) end
		end)
		blacklistRows[index] = row
		return row
	end

	----------------------------------------------------------------------------------------------------
	-- Rendering
	----------------------------------------------------------------------------------------------------
	local function drawLeft(model, pickedGroup)
		local y, raidCount, groupCount = 0, 0, 0
		for _, raid in ipairs(model.raids) do
			if #raid.groups > 0 then
				raidCount = raidCount + 1
				local raidRow = raidRowAt(raidCount)
				local placeIcon = Fika.biomePlaceIcons[raid.places[1]] or "INV_Misc_Map_01"
				raidRow.icon:SetIcon("Interface\\Icons\\" .. placeIcon)
				raidRow.title:SetText(raid.name)
				raidRow:ClearAllPoints()
				raidRow:SetPoint("TOPLEFT", 0, -y)
				raidRow:SetPoint("TOPRIGHT", 0, -y)
				raidRow:Show()
				y = y + bandHeight
				for _, group in ipairs(raid.groups) do
					groupCount = groupCount + 1
					local row = groupRowAt(groupCount)
					local isPicked = pickedGroup == group
					row.group = group
					row.name:SetText(group.type)
					Style.SetTextColor(row.name, isPicked and "gold" or "text")
					row.selection:SetShown(isPicked)
					row.zoneTag:SetShown(group.isZone)
					local bossCount = group.isZone and 0 or #group.bosses
					for bossIndex = 1, bossCount do
						local face = row.faces[bossIndex] or createBossFace(row, 28, row)
						row.faces[bossIndex] = face
						face.boss = group.bosses[bossIndex]
						setBossPortrait(face.portrait, face.boss.portraitID)
						face:ClearAllPoints()
						face:SetPoint("LEFT", 136 + (bossIndex - 1) * 32, 0)
						face:Show()
					end
					for bossIndex = bossCount + 1, #row.faces do row.faces[bossIndex]:Hide() end
					row.count:SetText(group.ownedCount .. "/" .. group.totalCount)
					Style.SetTextColor(row.count, group.ownedCount > 0 and "text" or "textDim")
					row.gain:SetText(group.totalGain > 0 and gainText(group.totalGain) or "0")
					Style.SetTextColor(row.gain, group.totalGain > 0 and "green" or "textDim")
					row:ClearAllPoints()
					row:SetPoint("TOPLEFT", 0, -y)
					row:SetPoint("TOPRIGHT", 0, -y)
					row:Show()
					y = y + groupHeight
				end
			end
		end
		for index = raidCount + 1, #raidRows do raidRows[index]:Hide() end
		for index = groupCount + 1, #groupRows do groupRows[index]:Hide() end
		leftArea:SetContentHeight(y)
	end

	local function drawRight(model, group)
		header:SetShown(group ~= nil)
		rightArea:SetShown(group ~= nil)
		local blacklisted = model.blacklisted
		local hasBlacklist = #blacklisted > 0
		blacklistBox:SetShown(hasBlacklist)
		local footerHeight = 0
		if hasBlacklist then
			blacklistHeader.count:SetText(tostring(#blacklisted))
			blacklistHeader.chevron:SetRotation(isBlacklistOpen and 0 or math.pi / 2)
			blacklistArea:SetShown(isBlacklistOpen)
			if isBlacklistOpen then
				local visibleRows = math.min(#blacklisted, 3)
				footerHeight = 44 + visibleRows * blacklistRowHeight
				for index, entry in ipairs(blacklisted) do
					local row = blacklistRowAt(index)
					row.itemID = entry.itemID
					row.icon:SetItem(entry.itemID)
					row.icon:SetOwned(false)
					row.name:SetText(entry.name ~= "" and entry.name or Planner.GearItemName(entry.itemID))
					row.slot:SetText(entry.slot)
					row:Show()
				end
				for index = #blacklisted + 1, #blacklistRows do blacklistRows[index]:Hide() end
				blacklistArea:SetContentHeight(#blacklisted * blacklistRowHeight)
			else
				footerHeight = 40
			end
			blacklistBox:SetHeight(footerHeight)
		end
		rightArea:ClearAllPoints()
		rightArea:SetPoint("TOPLEFT", 8, -rightHeaderHeight)
		rightArea:SetPoint("BOTTOMRIGHT", -12, hasBlacklist and (footerHeight + 4) or 12)

		if not group then return end

		-- Header
		local titleLeft
		if group.isZone then
			for _, face in ipairs(headerFaces) do face:Hide() end
			local placeIcon = Fika.biomePlaceIcons[group.type] or Fika.biomePlaceIcons[group.raid.places[1]] or "INV_Misc_Map_01"
			headerZoneIcon:SetTexture("Interface\\Icons\\" .. placeIcon)
			headerZoneIcon:Show()
			titleLeft = 16 + 32 + 12
		else
			headerZoneIcon:Hide()
			for index, boss in ipairs(group.bosses) do
				local face = headerFaces[index] or createBossFace(header, 32)
				headerFaces[index] = face
				face.boss = boss
				setBossPortrait(face.portrait, boss.portraitID)
				face:ClearAllPoints()
				face:SetPoint("LEFT", 16 + (index - 1) * 36, 0)
				face:Show()
			end
			for index = #group.bosses + 1, #headerFaces do headerFaces[index]:Hide() end
			titleLeft = 16 + (#group.bosses > 0 and (#group.bosses * 36 - 4 + 12) or 0)
		end
		headerTitle:ClearAllPoints()
		headerTitle:SetPoint("TOPLEFT", titleLeft, -8)
		headerTitle:SetText(group.type)
		headerSub:ClearAllPoints()
		headerSub:SetPoint("TOPLEFT", titleLeft, -31)
		headerSub:SetText(group.raid.name)
		headerTotalLabel:SetText("Total " .. model.metric)
		headerGain:SetText(group.totalGain > 0 and gainText(group.totalGain) or "0")
		Style.SetTextColor(headerGain, group.totalGain > 0 and "green" or "textDim")

		-- Owned and Missing sections
		local y, itemCount, altCount = 0, 0, 0
		local sections = {
			{ title = "Owned", gain = group.ownedGain, rows = group.owned, isOwned = true },
			{ title = "Missing", gain = group.missingGain, rows = group.missing, isOwned = false },
		}
		for sectionIndex, section in ipairs(sections) do
			local band = sectionBandAt(sectionIndex)
			band.title:SetText(section.title)
			band.gain:SetText(section.gain > 0 and gainText(section.gain) or "0")
			Style.SetTextColor(band.gain, section.gain > 0 and "green" or "textDim")
			band:ClearAllPoints()
			band:SetPoint("TOPLEFT", 0, -y)
			band:SetPoint("TOPRIGHT", 0, -y)
			band:Show()
			y = y + bandHeight

			for _, item in ipairs(section.rows) do
				itemCount = itemCount + 1
				local row = itemRowAt(itemCount)
				row.item, row.itemID = item, item.itemID
				row.icon:SetItem(item.itemID)
				row.icon:SetOwned(false)
				row.name:ClearAllPoints()
				if section.isOwned then
					row.name:SetPoint("LEFT", 52, 0)
				else
					row.name:SetPoint("TOPLEFT", 52, -5)
				end
				row.name:SetText(item.name)
				row.source:SetShown(not section.isOwned)
				if not section.isOwned then row.source:SetText(sourceLineText(item.source)) end
				local chipAnchor = row.name
				if section.isOwned and item.place then
					local info = placeChipInfo[item.place] or { item.place, "neutral" }
					row.placeChip:Set(info[2], info[1])
					row.placeChip:ClearAllPoints()
					row.placeChip:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
					row.placeChip:Show()
					chipAnchor = row.placeChip
				else
					row.placeChip:Hide()
				end
				local altTotal = #item.alternatives
				local altKey = group.key .. "|" .. item.itemID
				local isOpen = altTotal > 0 and openAlternatives[altKey] == true
				row.altKey = altTotal > 0 and altKey or nil
				row.altButton:SetShown(altTotal > 0)
				if altTotal > 0 then
					row.altButton.label:SetText(altTotal .. (altTotal == 1 and " alternative" or " alternatives"))
					row.altButton.chevron:SetRotation(isOpen and 0 or math.pi / 2)
					row.altButton:SetWidth(math.ceil(row.altButton.label:GetStringWidth()) + 16)
					row.altButton:ClearAllPoints()
					row.altButton:SetPoint("LEFT", chipAnchor, "RIGHT", 8, 0)
				end
				row.slot:SetText(item.slot)
				row.gain:SetText(gainText(item.gain))
				row.blacklistButton:Hide()
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", 0, -y)
				row:SetPoint("TOPRIGHT", 0, -y)
				row:Show()
				y = y + itemHeight

				if isOpen then
					for _, alt in ipairs(item.alternatives) do
						altCount = altCount + 1
						local altRow = altRowAt(altCount)
						altRow.item, altRow.itemID = alt, alt.itemID
						altRow.icon:SetItem(alt.itemID)
						altRow.icon:SetOwned(false)
						altRow.name:SetText(alt.name)
						altRow.source:SetText(sourceLineText(alt.source))
						altRow.slot:SetText(alt.slot)
						altRow.gain:SetText(gainText(alt.gain))
						altRow.blacklistButton:Hide()
						altRow:ClearAllPoints()
						altRow:SetPoint("TOPLEFT", 32, -y)
						altRow:SetPoint("TOPRIGHT", 0, -y)
						altRow:Show()
						y = y + altHeight
					end
				end
			end
		end
		for index = itemCount + 1, #itemRows do itemRows[index]:Hide() end
		for index = altCount + 1, #altRows do altRows[index]:Hide() end
		rightArea:SetContentHeight(y)
		if state and state.isScrollToTop then
			rightArea:ScrollToTop()
			state.isScrollToTop = nil
		end
	end

	draw = function(plan, ownership)
		if not plan then
			left:Hide()
			right:Hide()
			return
		end
		left:Show()
		right:Show()
		local guid = plan.isClassPlan and plan.classFile or plan.characterGUID or UnitGUID("player")
		if activeGuid ~= guid then
			openAlternatives = {}
			activeGuid = guid
		end
		activePlan, activeOwnership = plan, ownership
		local model = Planner.BiomeSims(plan, ownership)
		emptyText:SetShown(model == nil)
		totalHead:SetShown(model ~= nil)
		ownedHead:SetShown(model ~= nil)
		leftArea:SetShown(model ~= nil)
		if not model then
			header:Hide()
			rightArea:Hide()
			blacklistBox:Hide()
			return
		end
		totalHead.label:SetText("Total " .. model.metric)
		local windowState = Planner.WindowState()
		local pickedGroup = windowState.simBiome and model.groupByKey[windowState.simBiome]
		if not pickedGroup then
			for _, raid in ipairs(model.raids) do
				if raid.groups[1] then
					pickedGroup = raid.groups[1]
					-- Kept, so a new order of the rows does not pick another one.
					windowState.simBiome = pickedGroup.key
					break
				end
			end
		end
		drawLeft(model, pickedGroup)
		drawRight(model, pickedGroup)
	end

	return draw
end
