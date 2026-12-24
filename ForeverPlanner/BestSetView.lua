-- The best full set in the Upgrades view (BestSet.lua): two rows on top of the slots (the best set of all pieces, and with
-- what you have), the pieces of the picked one on the right, and the steps of Find best set.

local _, Planner = ...
local Style = Planner.Style
local rowHeight, iconSize = 44, 28
local iconsLeft, buttonRoom = 176, 36
local pieceHeight = 60
local rowNames = { all = "Best set", owned = "With what you have" }

local function gainText(gain) return string.format("%+.1f", gain) end

-- An item icon with its game tooltip; right-click searches it at AH, another click is the parent's.
local function itemIcon(parent, size)
	local icon = Style.Icon(parent, size)
	icon:EnableMouse(true)
	icon:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		-- The worn copy: its enchant and random suffix.
		if self.link then GameTooltip:SetHyperlink(self.link) else GameTooltip:SetItemByID(self.itemID) end
		GameTooltip:Show()
	end)
	icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
	icon:SetScript("OnMouseUp", function(self, button)
		if button == "RightButton" then Planner.SearchItemAtAuction(self.itemID) elseif parent.Click then parent:Click() end
	end)
	icon.check = Style.Glyph(icon, "check", math.floor(size * 0.6), "green", "OVERLAY")
	icon.check:SetPoint("CENTER")
	-- The check on the corner of a full icon, for a piece you have that is not done yet.
	function icon:SetCornerCheck(isOwned)
		self.check:ClearAllPoints()
		self.check:SetPoint("CENTER", self, "BOTTOMRIGHT", -4, 4)
		self.check:SetShown(isOwned == true)
	end
	function icon:SetItem(itemID, isOwned, link)
		self.itemID, self.link = itemID, link
		Planner.SetGearIcon(self, itemID)
		self:SetDone(isOwned == true)
		self.check:SetShown(isOwned == true)
		self:Show()
	end
	return icon
end

-- The two rows in parent, from its top. onPick(rowKey) on a click of one with sets, onFind(rowKey) on its button. Returns
-- draw(best, pickedKey), which gives the height they take.
function Planner.BuildBestSetRows(parent, onPick, onFind)
	local rows = {}
	for index, rowKey in ipairs({ "all", "owned" }) do
		local row = CreateFrame("Button", nil, parent)
		row.bestSetKey = rowKey
		row:SetHeight(rowHeight)
		row:SetPoint("TOPLEFT", 0, -(index - 1) * rowHeight)
		row:SetPoint("TOPRIGHT", 0, -(index - 1) * rowHeight)
		row.selection = Style.Selection(row, "white", 0.06)
		Style.AddHighlight(row, 0.05)
		row:HookScript("OnEnter", function(self) self.highlight:SetShown(self.canPick) end)
		row.name = Style.Text(row, Style.size.body)
		row.name:SetPoint("LEFT", 8, 0)
		row.name:SetText(rowNames[rowKey])
		row.icons = {}
		row.check = Style.Glyph(row, "check", 16, "green")
		row.check:SetPoint("LEFT", iconsLeft + 6, 0)
		row.keep = Style.Text(row, Style.size.body)
		row.keep:SetPoint("LEFT", iconsLeft + iconSize + 8, 0)
		row.keep:SetPoint("RIGHT", -buttonRoom, 0)
		row.gain = Style.Text(row, Style.size.body, "green", true)
		row.gain:SetPoint("RIGHT", -(buttonRoom + 8), 0)
		row.owned = Style.Text(row, Style.size.caption, "textDim")
		row.owned:SetPoint("RIGHT", row.gain, "LEFT", -12, 0)
		local function find()
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			onFind(rowKey)
		end
		row.findButton = Style.Button(row, "Find", "quiet", find, nil, 28)
		row.findButton:SetPoint("RIGHT", -4, 0)
		row.againButton = Style.GlyphButton(row, "reset", find)
		row.againButton:SetPoint("RIGHT", -4, 0)
		row.oldGlyph = Style.Glyph(row.againButton, "reset", 16, "amber", "OVERLAY")
		row.oldGlyph:SetPoint("CENTER")
		Style.SetTooltip(row.againButton, function()
			return "Find again", row.isOld and "Your gear or talents changed since this sim." or "Simmed " .. date("%d %b", row.savedAt):gsub("^0", "")
		end)
		Style.SetTooltip(row, function()
			if rowKey == "all" then
				return "Best set", "The full set that beats your set bonus. It counts with all its pieces: one of them alone can be worse than what you wear."
			end
			return "With what you have", "If a mix of the gear in your bags and bank beats your set bonus now."
		end)
		row:SetScript("OnClick", function(self)
			if not self.canPick then return end
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			onPick(rowKey)
		end)
		rows[index] = row
	end
	local line = Style.Hairline(parent)
	line:SetPoint("TOPLEFT", 8, -(2 * rowHeight + 5))
	line:SetPoint("TOPRIGHT", -4, -(2 * rowHeight + 5))

	return function(best, pickedKey)
		for _, row in ipairs(rows) do
			row:SetShown(best ~= nil)
			if best then
				local shown = best[row.bestSetKey]
				local set = shown.sets[1]
				row.canPick, row.isOld, row.savedAt = set ~= nil, shown.isOld, shown.savedAt
				local isPicked = pickedKey == row.bestSetKey
				Style.SetTextColor(row.name, isPicked and "gold" or "text")
				row.selection:SetShown(isPicked)
				local pieces = set and set.pieces or {}
				-- Eight pieces still end left of the count.
				local step = #pieces > 7 and 26 or #pieces > 6 and 30 or iconSize + 4
				for index, piece in ipairs(pieces) do
					row.icons[index] = row.icons[index] or itemIcon(row, iconSize)
					row.icons[index]:SetSize(math.min(iconSize, step - 2), math.min(iconSize, step - 2))
					row.icons[index]:ClearAllPoints()
					row.icons[index]:SetPoint("LEFT", iconsLeft + (index - 1) * step, 0)
					-- With what you have every piece is owned: no check on them.
					row.icons[index]:SetItem(piece.itemID, piece.isOwned and row.bestSetKey == "all")
				end
				for index = #pieces + 1, #row.icons do row.icons[index]:Hide() end
				row.check:SetShown(shown.state == "keep")
				row.keep:SetShown(shown.state == "keep")
				row.keep:SetText("Keep " .. best.setName)
				row.gain:SetShown(set ~= nil)
				row.gain:SetText(set and gainText(set.gain) or "")
				row.owned:SetShown(set ~= nil and row.bestSetKey == "all")
				row.owned:SetText(set and (set.ownedCount .. "/" .. #pieces .. " owned") or "")
				row.findButton:SetShown(shown.state == "none")
				row.againButton:SetShown(shown.state ~= "none" and not shown.isCertain)
				row.againButton.glyph:SetShown(not shown.isOld)
				row.oldGlyph:SetShown(shown.isOld == true)
				for _, part in ipairs({ row.check, row.keep, row.gain, row.owned }) do part:SetAlpha(shown.isOld and 0.75 or 1) end
			end
		end
		line:SetShown(best ~= nil)
		return best and 2 * rowHeight + 10 or 0
	end
end

-- The pieces of the picked row on the right card: the numbers of its sets on top switch between them. Returns draw(shown,
-- metric, rowKey): shown nil hides it.
function Planner.BuildBestSetPanel(card)
	local panel = CreateFrame("Frame", nil, card)
	panel:SetAllPoints(card)
	panel:Hide()
	local caption = Style.Caption(panel, rowNames.all)
	caption:SetPoint("TOPLEFT", 16, -18)
	local note = Style.Text(panel, Style.size.caption, "textDim")
	-- One set has nothing to switch: its number is plain text.
	local onlyGain = Style.Text(panel, Style.size.body, "green", true)
	onlyGain:SetPoint("LEFT", caption, "RIGHT", 12, 0)
	local dropHead = Style.Text(panel, Style.size.caption, "faint")
	dropHead:SetPoint("TOPRIGHT", -16, -18)
	dropHead:SetText("Drop")
	local area = Style.ScrollArea(panel)
	area:SetPoint("TOPLEFT", 8, -52)
	area:SetPoint("BOTTOMRIGHT", -12, 12)
	local pickedIndex, shownNow, metricNow, keyNow = 1, nil, nil, nil
	-- A segment has fixed labels: one per list of numbers, kept while they stay the same.
	local segment, segmentKey
	local rows = {}
	local function rowAt(index)
		if rows[index] then return rows[index] end
		local row = CreateFrame("Frame", nil, area.content)
		row.isBestSetPiece = true
		row:SetHeight(pieceHeight)
		row:SetPoint("TOPLEFT", 0, -(index - 1) * pieceHeight)
		row:SetPoint("TOPRIGHT", 0, -(index - 1) * pieceHeight)
		row.slot = Style.Text(row, Style.size.body, "textDim")
		row.slot:SetPoint("LEFT", 8, 0)
		row.worn = itemIcon(row, iconSize)
		row.worn:SetPoint("LEFT", 108, 0)
		row.worn:SetAlpha(0.6)
		local arrow = Style.Glyph(row, "chevron", 12, "faint")
		arrow:SetRotation(math.pi / 2)
		arrow:SetPoint("LEFT", 144, 0)
		row.icon = itemIcon(row, 36)
		row.icon:SetPoint("LEFT", 166, 0)
		row.name = Style.Text(row, Style.size.body)
		row.name:SetPoint("TOPLEFT", 214, -9)
		row.detail = Style.Text(row, Style.size.caption, "textDim")
		row.detail:SetPoint("TOPLEFT", 214, -33)
		row.chance = Style.Text(row, Style.size.body, "textDim")
		row.chance:SetPoint("RIGHT", -4, 0)
		rows[index] = row
		return row
	end
	local function draw(shown, metric, rowKey)
		if shown ~= shownNow and not (shown and shownNow and shown.savedAt == shownNow.savedAt) then pickedIndex = 1 end
		shownNow, metricNow, keyNow = shown, metric, rowKey
		panel:SetShown(shown ~= nil)
		if not shown then return end
		local isOwnedRow = rowKey == "owned"
		caption:SetText(rowNames[rowKey]:upper())
		dropHead:SetShown(not isOwnedRow)
		pickedIndex = math.min(pickedIndex, #shown.sets)
		local labels = {}
		for index, set in ipairs(shown.sets) do labels[index] = gainText(set.gain) end
		local key = table.concat(labels, " ")
		if key ~= segmentKey then
			if segment then segment:Hide() end
			segment, segmentKey = Style.Segment(panel, labels, function(index)
				pickedIndex = index
				draw(shownNow, metricNow, keyNow)
			end), key
			segment:SetPoint("TOPLEFT", caption, "TOPRIGHT", 12, 8)
			local isOnly = #labels == 1
			segment:SetShown(not isOnly)
			onlyGain:SetShown(isOnly)
			onlyGain:SetText(labels[1])
			note:ClearAllPoints()
			note:SetPoint("LEFT", isOnly and onlyGain or segment, "RIGHT", isOnly and 6 or 12, 0)
		end
		segment:Select(pickedIndex)
		local pieces = shown.sets[pickedIndex].pieces
		note:SetText(metric .. " with all " .. #pieces)
		for index, piece in ipairs(pieces) do
			local row = rowAt(index)
			row.slot:SetText(piece.slot)
			row.worn:SetItem(piece.wornID, false, piece.wornLink)
			row.icon:SetItem(piece.itemID, piece.isOwned and not isOwnedRow)
			row.name:SetText(piece.name)
			row.detail:SetText(isOwnedRow and (piece.status == "bank" and "Bank" or "Bags") or piece.who ~= "" and (piece.who .. " · " .. piece.place) or piece.place)
			local isDrop = piece.kind == "raid" or piece.kind == "dungeon" or piece.kind == "world"
			row.chance:SetText(isOwnedRow and "" or piece.chance and string.format("%.1f%%", piece.chance) or isDrop and "?" or "")
			row:Show()
		end
		for index = #pieces + 1, #rows do rows[index]:Hide() end
		area:SetContentHeight(#pieces * pieceHeight)
	end
	return draw
end

-- The steps of Find best set. onResults(text, isOwnedOnly) takes the paste: it returns what is wrong, or nil. steps.Open(plan,
-- ownership, rowKey) shows them; steps.Update(plan, ownership) brings the pieces up to date while they are open.
function Planner.BuildBestSetSteps(parent, onResults)
	local steps = Planner.CreateSimSteps(parent, "Find best set")
	local rowKeys = { "all", "owned" }
	local shownPlan, shownOwnership
	local selectedKey = "all"
	local head = CreateFrame("Frame", nil, steps)
	head:SetHeight(32)
	local count = Style.Text(head, Style.size.caption, "textDim")
	local choice = Style.Segment(head, { rowNames.all, rowNames.owned }, function(index)
		selectedKey = rowKeys[index]
		steps.Update(shownPlan, shownOwnership, true)
	end)
	choice:SetPoint("LEFT")
	count:SetPoint("LEFT", choice, "RIGHT", 12, 0)
	-- The pieces it tries, by slot; a green check on the ones you have.
	local pieces = CreateFrame("Frame", nil, steps)
	pieces:SetHeight(54)
	local labels, icons = {}, {}
	local none = Style.Wrap(Style.Text(pieces, Style.size.body, "textDim"), 2)
	none:SetPoint("TOPLEFT", 0, -4)
	none:SetPoint("TOPRIGHT", 0, -4)
	local textBox = steps.CopyBox()
	local results = steps.PasteBox(function(text)
		local problem = onResults(text, selectedKey == "owned")
		steps.SetMessage(problem or "")
		if not problem then steps.Close() end
	end, function()
		-- A Drops result, megabytes of it, is the wrong file: enough read to say so.
		return function(text) return Planner.HasAllUpgrades(text) end
	end)
	steps.AddStep("Copy the pieces to try", { head, pieces, textBox })
	-- The site keeps the pieces of the last run, so they are cleared first.
	steps.AddStep("Sim them on wowsims", { steps.Path({ "Upgrades", "Combinations", "Clear Items" }), steps.Path({ "Import From Bags", "Paste", "Find best combination" }) })
	steps.AddStep("Paste the result here", { steps.Path({ "Results", "Export CSV", "Open in Notepad", "Copy all" }), results })
	steps.Finish()

	-- isNew: opened or switched, so the line under the box starts over; a redraw keeps what is wrong with the last paste.
	function steps.Update(plan, ownership, isNew)
		shownPlan, shownOwnership = plan, ownership
		local found = Planner.BestSetPieces(plan, ownership, selectedKey == "owned")
		if not found then
			steps.Close(true)
			return
		end
		choice:Select(selectedKey == "owned" and 2 or 1)
		local left, iconCount = 0, 0
		for index, slot in ipairs(found.slots) do
			labels[index] = labels[index] or Style.Text(pieces, Style.size.caption, "faint")
			labels[index]:SetText(slot.name)
			labels[index]:ClearAllPoints()
			labels[index]:SetPoint("TOPLEFT", left, 0)
			labels[index]:Show()
			for itemIndex, item in ipairs(slot.items) do
				iconCount = iconCount + 1
				icons[iconCount] = icons[iconCount] or itemIcon(pieces, 30)
				icons[iconCount]:ClearAllPoints()
				icons[iconCount]:SetPoint("TOPLEFT", left + (itemIndex - 1) * 34, -22)
				icons[iconCount]:SetItem(item.itemID)
				icons[iconCount]:SetCornerCheck(item.isOwned)
			end
			left = left + math.max(#slot.items * 34, math.ceil(labels[index]:GetStringWidth()) + 4) + 10
		end
		for index = #found.slots + 1, #labels do labels[index]:Hide() end
		for index = iconCount + 1, #icons do icons[index]:Hide() end
		local reason = selectedKey == "owned" and #found.slots == 0 and "Your bags and bank hold no other piece for these slots."
			or found.isIncomplete and "Some slots have no pieces yet: paste your last Run sims result once more, or run it again with every tab but World drops." or nil
		none:SetShown(reason ~= nil and #found.slots == 0)
		none:SetText(reason or "")
		if isNew then steps.SetMessage(found.isIncomplete and #found.slots > 0 and reason or "") end
		local combinations = BreakUpLargeNumbers and BreakUpLargeNumbers(found.combinations) or found.combinations
		count:SetText(#found.slots > 0 and (combinations .. " full sets") or "")
		textBox:UpdateCopyText(#found.slots > 0 and found.text or "")
	end
	function steps.Open(plan, ownership, rowKey)
		selectedKey = rowKey
		steps.Update(plan, ownership, true)
		steps.ShowCard(true)
		textBox:SetFocus()
	end
	return steps
end
