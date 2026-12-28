-- The upgrade groups in the Upgrades view (UpgradeGroups.lua): the rows on top of the slots, one per count of pieces still to get,
-- the pieces of the picked one on the right, and the steps to find them.

local _, Planner = ...
local Style = Planner.Style
local headHeight, rowHeight, iconSize = 38, 44, 28
local iconsLeft = 96
local pieceHeight = 60

local gainText = Planner.GainText

-- The rows in parent, from its top: a head with the worn set and its button, then the groups. onPick(missing count) on a click
-- of a row, onFind() on the button. Returns draw(shown, pickedCount), which gives the height they take.
function Planner.BuildUpgradeGroupRows(parent, onPick, onFind)
	local head = CreateFrame("Frame", nil, parent)
	head:SetHeight(headHeight)
	head:SetPoint("TOPLEFT")
	head:SetPoint("TOPRIGHT")
	head:EnableMouse(true)
	head.name = Style.Text(head, Style.size.body)
	head.name:SetPoint("LEFT", 8, 0)
	head.check = Style.Glyph(head, "check", 16, "green")
	head.check:SetPoint("LEFT", 8, 0)
	Style.SetTooltip(head, function()
		return head.setName, head.isCompleting and "Its bonus comes with more pieces: a group of them can win where each alone does not."
			or "Its bonus beats every single piece. A group of pieces can beat it together."
	end)
	local function find()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		onFind()
	end
	head.findButton = Style.Button(head, "Find", "quiet", find, nil, 28)
	head.findButton:SetPoint("RIGHT", -4, 0)
	head.againButton = Style.GlyphButton(head, "reset", find)
	head.againButton:SetPoint("RIGHT", -4, 0)
	head.oldGlyph = Style.Glyph(head.againButton, "reset", 16, "amber", "OVERLAY")
	head.oldGlyph:SetPoint("CENTER")
	Style.SetTooltip(head.againButton, function()
		return "Find again", head.isOld and "Your gear or talents changed since this sim." or "Simmed " .. date("%d %b", head.savedAt):gsub("^0", "")
	end)
	local rows = {}
	local function rowAt(index)
		if rows[index] then return rows[index] end
		local row = CreateFrame("Button", nil, parent)
		row.isGroupRow = true
		row:SetHeight(rowHeight)
		row:SetPoint("TOPLEFT", 0, -(headHeight + (index - 1) * rowHeight))
		row:SetPoint("TOPRIGHT", 0, -(headHeight + (index - 1) * rowHeight))
		row.selection = Style.Selection(row, "white", 0.06)
		Style.AddHighlight(row, 0.05)
		row.name = Style.Text(row, Style.size.body)
		row.name:SetPoint("LEFT", 8, 0)
		row.icons = {}
		row.gain = Style.Text(row, Style.size.body, "green", true)
		row.gain:SetPoint("RIGHT", -4, 0)
		row:SetScript("OnClick", function(self)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			onPick(self.missingCount)
		end)
		rows[index] = row
		return row
	end
	local line = Style.Hairline(parent)

	return function(shown, pickedCount)
		head:SetShown(shown ~= nil)
		line:SetShown(shown ~= nil)
		local groupRows = shown and shown.rows or {}
		for index = #groupRows + 1, #rows do rows[index]:Hide() end
		if not shown then return 0 end
		head.setName, head.isCompleting, head.isOld, head.savedAt = shown.setName, shown.isCompleting, shown.isOld, shown.savedAt
		local isKept = shown.state == "keep"
		head.check:SetShown(isKept)
		head.name:ClearAllPoints()
		head.name:SetPoint("LEFT", isKept and 32 or 8, 0)
		head.name:SetText(shown.isCompleting and isKept and "Keep what you wear" or (isKept and "Keep " or shown.isCompleting and "Complete " or "Replace ") .. shown.setName)
		head.findButton:SetShown(shown.state == "none")
		head.againButton:SetShown(shown.state ~= "none")
		head.againButton.glyph:SetShown(not shown.isOld)
		head.oldGlyph:SetShown(shown.isOld == true)
		for index, groupRow in ipairs(groupRows) do
			local row, best = rowAt(index), groupRow.groups[1]
			local isPicked = groupRow.missingCount == pickedCount
			row.missingCount = groupRow.missingCount
			row.name:SetText(groupRow.missingCount == 0 and "Wear now" or groupRow.missingCount .. " to get")
			Style.SetTextColor(row.name, isPicked and "gold" or "text")
			row.selection:SetShown(isPicked)
			for pieceIndex, piece in ipairs(best.pieces) do
				local icon = row.icons[pieceIndex] or Planner.GearItemIcon(row, iconSize)
				row.icons[pieceIndex] = icon
				icon:SetPoint("LEFT", iconsLeft + (pieceIndex - 1) * (iconSize + 8), 0)
				icon:SetItem(piece.itemID)
				icon:SetOwned(piece.isOwned)
			end
			for pieceIndex = #best.pieces + 1, #row.icons do row.icons[pieceIndex]:Hide() end
			row.gain:SetText(gainText(best.gain))
			for _, part in ipairs({ row.name, row.gain }) do part:SetAlpha(shown.isOld and 0.75 or 1) end
			row:Show()
		end
		local height = headHeight + #groupRows * rowHeight
		line:ClearAllPoints()
		line:SetPoint("TOPLEFT", 8, -(height + 5))
		line:SetPoint("TOPRIGHT", -4, -(height + 5))
		return height + 10
	end
end

-- The pieces of the picked row on the right card: the gains on top switch between its groups. Returns draw(row, metric, savedAt):
-- row nil hides it.
function Planner.BuildUpgradeGroupPanel(card)
	local panel = CreateFrame("Frame", nil, card)
	panel:SetAllPoints(card)
	panel:Hide()
	local caption = Style.Caption(panel, "Wear together")
	caption:SetPoint("TOPLEFT", 16, -18)
	local note = Style.Text(panel, Style.size.caption, "textDim")
	-- One group has nothing to switch: its number is plain text.
	local onlyGain = Style.Text(panel, Style.size.body, "green", true)
	onlyGain:SetPoint("LEFT", caption, "RIGHT", 12, 0)
	local dropHead = Style.Text(panel, Style.size.caption, "faint")
	dropHead:SetPoint("TOPRIGHT", -16, -18)
	dropHead:SetText("Drop chance")
	local area = Style.ScrollArea(panel)
	area:SetPoint("TOPLEFT", 8, -52)
	area:SetPoint("BOTTOMRIGHT", -12, 12)
	local pickedIndex, rowNow, metricNow, savedAtNow = 1, nil, nil, nil
	-- A segment has fixed labels: one per list of numbers, made once.
	local segmentByKey, segment, segmentKey = {}, nil, nil
	local rows = {}
	local function rowAt(index)
		if rows[index] then return rows[index] end
		local row = CreateFrame("Frame", nil, area.content)
		row.isGroupPiece = true
		row:SetHeight(pieceHeight)
		row:SetPoint("TOPLEFT", 0, -(index - 1) * pieceHeight)
		row:SetPoint("TOPRIGHT", 0, -(index - 1) * pieceHeight)
		row.slot = Style.Text(row, Style.size.body, "textDim")
		row.slot:SetPoint("LEFT", 8, 0)
		row.worn = Planner.GearItemIcon(row, iconSize)
		row.worn:SetPoint("LEFT", 108, 0)
		row.worn:SetAlpha(0.6)
		local arrow = Style.Glyph(row, "chevron", 12, "faint")
		arrow:SetRotation(math.pi / 2)
		arrow:SetPoint("LEFT", 144, 0)
		row.icon = Planner.GearItemIcon(row, 36)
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
	local function draw(shownRow, metric, savedAt)
		if savedAt ~= savedAtNow or (shownRow and shownRow.missingCount) ~= (rowNow and rowNow.missingCount) then pickedIndex = 1 end
		rowNow, metricNow, savedAtNow = shownRow, metric, savedAt
		panel:SetShown(shownRow ~= nil)
		if not shownRow then return end
		pickedIndex = math.min(pickedIndex, #shownRow.groups)
		local labels = {}
		for index, group in ipairs(shownRow.groups) do labels[index] = gainText(group.gain) end
		local key = table.concat(labels, " ")
		local isOnly = #labels == 1
		if segment and key ~= segmentKey then segment:Hide() end
		if not isOnly then
			segmentByKey[key] = segmentByKey[key] or Style.Segment(panel, labels, function(index)
				pickedIndex = index
				draw(rowNow, metricNow, savedAtNow)
			end)
			segment = segmentByKey[key]
			segment:SetPoint("TOPLEFT", caption, "TOPRIGHT", 12, 8)
			segment:Show()
			segment:Select(pickedIndex)
		end
		segmentKey = key
		onlyGain:SetShown(isOnly)
		onlyGain:SetText(labels[1])
		note:ClearAllPoints()
		note:SetPoint("LEFT", isOnly and onlyGain or segment, "RIGHT", isOnly and 6 or 12, 0)
		note:SetText(metric)
		local pieces = shownRow.groups[pickedIndex].pieces
		for index, piece in ipairs(pieces) do
			local row = rowAt(index)
			row.slot:SetText(piece.slot)
			if piece.wornID ~= 0 then row.worn:SetItem(piece.wornID, piece.wornLink) else row.worn:Hide() end
			row.icon:SetItem(piece.itemID)
			row.icon:SetOwned(piece.isOwned)
			row.name:SetText(piece.name)
			row.detail:SetText(Planner.ItemSourceText(piece))
			row.chance:SetText(Planner.DropChanceText(piece))
			row:Show()
		end
		for index = #pieces + 1, #rows do rows[index]:Hide() end
		area:SetContentHeight(#pieces * pieceHeight)
	end
	return draw
end

-- The steps to find the groups. onResults(text) takes the paste: it returns what is wrong, or nil. steps.Open(plan, ownership)
-- shows them; steps.Update(plan, ownership) brings the pieces up to date while they are open.
function Planner.BuildUpgradeGroupSteps(parent, onResults)
	local steps = Planner.CreateSimSteps(parent, "Replace your set")
	-- The pieces it tries, by slot; a green check on the ones you have.
	local pieces = CreateFrame("Frame", nil, steps)
	pieces:SetHeight(54)
	local labels, icons = {}, {}
	local textBox = steps.CopyBox()
	local results = steps.PasteBox(function(text)
		local problem = onResults(text)
		steps.SetMessage(problem or "")
		if not problem then steps.Close() end
	end, function()
		-- A Drops result, megabytes of it, is the wrong file: enough read to say so.
		return function(text) return Planner.HasAllUpgradeGroups(text) or Planner.HasAllUpgrades(text) end
	end)
	steps.AddStep("Copy the pieces to try", { pieces, textBox })
	-- The site keeps the pieces of the last run, so they are cleared first.
	steps.AddStep("Add them on wowsims", { steps.Path({ "Upgrades", "Combinations", "Clear Items", "Import From Bags", "Paste" }) })
	local once = Style.Text(steps, Style.size.body, "textDim")
	once:SetHeight(20)
	once:SetText("No Top results there? Turn on " .. Style.Colorize("amber", "Show power tools") .. " in the site's options.")
	steps.AddStep("Sim every full set", { steps.Path({ "Top results", "All", "Find best combination" }), once })
	steps.AddStep("Paste the result here", { steps.Path({ "Results", "Export CSV", "Open in Notepad", "Copy all" }), results })
	steps.Finish()

	function steps.Update(plan, ownership)
		local found = Planner.UpgradeGroupPieces(plan, ownership)
		if not found then
			steps.Close(true)
			return
		end
		local left, iconCount = 0, 0
		for index, slot in ipairs(found.slots) do
			labels[index] = labels[index] or Style.Text(pieces, Style.size.caption, "faint")
			labels[index]:SetText(slot.name)
			labels[index]:ClearAllPoints()
			labels[index]:SetPoint("TOPLEFT", left, 0)
			labels[index]:Show()
			for itemIndex, item in ipairs(slot.items) do
				iconCount = iconCount + 1
				icons[iconCount] = icons[iconCount] or Planner.GearItemIcon(pieces, 30)
				icons[iconCount]:ClearAllPoints()
				icons[iconCount]:SetPoint("TOPLEFT", left + (itemIndex - 1) * 34, -22)
				icons[iconCount]:SetItem(item.itemID)
				icons[iconCount]:SetOwned(item.isOwned)
			end
			left = left + math.max(#slot.items * 34, math.ceil(labels[index]:GetStringWidth()) + 4) + 10
		end
		for index = #found.slots + 1, #labels do labels[index]:Hide() end
		for index = iconCount + 1, #icons do icons[index]:Hide() end
		textBox:UpdateCopyText(found.text)
	end
	function steps.Open(plan, ownership)
		steps.SetMessage("")
		steps.Update(plan, ownership)
		steps.ShowCard(true)
		textBox:SetFocus()
	end
	return steps
end
