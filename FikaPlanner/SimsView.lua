-- The Gear tab's Sims view, from the player's wowsims runs. Left, every gear slot with the BiS pieces not worn and what each gives. Right,
-- the picked slot in the order of the BiS list: what each piece gives, and the other pieces it needs to be an upgrade. "Run sims"
-- opens the steps: copy the character, sim on wowsims, paste its CSV. The logic is SimUpgrades.lua and SimSlots.lua.

local _, Planner = ...
local Style = Planner.Style
local columnHead = Planner.SimColumnHead
local gap = Style.gap
local slotsWidth, slotHeight, pieceHeight, captionHeight, optionHeight = 600, 44, 52, 28, 34
-- A slot row: the slot's name, the piece's icon, its name.
local slotIconLeft, slotNameLeft, gainWidth = 104, 142, 104
-- An option on the right: its pieces stand in columns. Three and more show only their icons.
local optionLeft, optionColumnWidth, namedPieceCount = 56, 270, 2

local gainText = Planner.GainText

local function ordinal(rank)
	return rank .. (rank == 2 and "nd" or rank == 3 and "rd" or "th")
end

-- The item's tooltip with its gain in percent and every way to get it.
local function showPieceTooltip(owner, piece, metric)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	if piece.link then GameTooltip:SetHyperlink(piece.link) else GameTooltip:SetItemByID(piece.itemID) end
	local upgrade = piece.upgrade
	if upgrade then
		local rows = { { string.format("%s %s (%.1f%%)", gainText(upgrade.gain), metric, upgrade.percent), nil, "green" } }
		for _, source in ipairs(upgrade.sources) do
			local text = Planner.ItemSourceText({ who = source.kind == "reputation" and "" or source.who, place = source.place })
			rows[#rows + 1] = { text, source.chance and Planner.DropChanceText(source) or nil, "textDim" }
		end
		if upgrade.isOld then rows[#rows + 1] = { "Simmed against your old " .. upgrade.slot, nil, "amber" } end
		Style.AddTooltipBlock(rows)
	end
	GameTooltip:Show()
end

----------------------------------------------------------------------------------------------------
-- The steps
----------------------------------------------------------------------------------------------------
-- steps.Open(plan, isFirst) shows the steps (isFirst: no results yet, so they have no close). onResults(text) takes the
-- paste: it returns what is wrong, or nil. onClear drops the saved results.
local function buildSteps(parent, onResults, onClear)
	local classFile
	local steps = Planner.CreateSimSteps(parent, "Run sims")
	-- The second click clears.
	local clear
	local isClearAsked = false
	local function askClear(isAsked)
		isClearAsked = isAsked
		clear:SetLabel(isAsked and "Clear all?" or "Clear results")
	end
	clear = Style.Link(steps, "Clear results", nil, function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		local isConfirmed = isClearAsked
		askClear(not isConfirmed)
		if isConfirmed then
			steps.SetMessage("")
			onClear()
		end
	end)
	clear:SetPoint("TOPRIGHT", -44, -14)
	Style.SetTooltip(clear, function() return "Clear results", "Results for the same gear are added to the saved ones. Clear them to start over." end)

	local characterBox, addressBox = steps.CopyBox(), steps.CopyBox()
	local results = steps.PasteBox(function(text)
		local problem = onResults(text)
		steps.SetMessage(problem or "")
		if not problem then steps.Close() end
	end, function() return Planner.NewSimPasteCheck(classFile) end)
	steps.AddStep("Copy your character", { characterBox })
	steps.AddStep("Paste it on wowsims", { addressBox, steps.Path({ "Import", "Addon", "Paste" }) })
	-- World drops are many items; Vendors has the Tier 0.5 set, which no quick pick of the site covers.
	local selection = Style.Text(steps, Style.size.body, "textDim")
	selection:SetHeight(20)
	selection:SetText("Select all in every tab except " .. Style.Colorize("amber", "World drops") .. ". The site remembers it.")
	steps.AddStep("Sim the drops", { steps.Path({ "Upgrades", "Drops", "Browse all" }), selection, steps.Path({ "Find next upgrade" }) })
	steps.AddStep("Paste the results here", { steps.Path({ "Results", "Export CSV", "Open in Notepad", "Copy all" }), results })
	steps.Finish()

	-- isFocused: the Run sims click also selects the character's text, ready for Ctrl+C.
	function steps.Open(plan, isFirst, isFocused)
		classFile = plan.classFile
		clear:SetShown(not isFirst)
		if not steps:IsShown() or isFocused then
			-- The worn gear and the talents as they are now, not as last saved.
			if not plan.character then Planner.CollectState() end
			steps.SetMessage("")
			askClear(false)
		end
		characterBox:UpdateCopyText(Planner.SimImportText(plan))
		addressBox:UpdateCopyText(Planner.SimPageAddress(plan))
		steps.ShowCard(not isFirst)
		if isFocused then characterBox:SetFocus() end
	end
	return steps
end

----------------------------------------------------------------------------------------------------
-- The view
----------------------------------------------------------------------------------------------------
-- Builds the view in parent; its status line and Run sims go on viewSwitch's line. Returns the view and draw(plan).
function Planner.BuildSimsView(parent, viewSwitch)
	local view = CreateFrame("Frame", nil, parent)
	local slotsCard, piecesCard = Style.Card(view), Style.Card(view)
	slotsCard:SetPoint("TOPLEFT")
	slotsCard:SetPoint("BOTTOMLEFT")
	slotsCard:SetWidth(slotsWidth)
	piecesCard:SetPoint("TOPLEFT", slotsCard, "TOPRIGHT", gap, 0)
	piecesCard:SetPoint("BOTTOMRIGHT")
	local emptyText = Style.Text(view, Style.size.body, "textDim")
	emptyText:SetPoint("TOP", 0, -64)
	local state = {}
	-- The steps of Run sims and of Sim combinations: opening one closes the other.
	local steps, groupSteps

	-- The line beside the switch: the DPS and day of the sims, and in amber what changed since.
	local status = CreateFrame("Frame", nil, view)
	status:SetSize(1, 32)
	status:SetPoint("LEFT", viewSwitch, "RIGHT", 16, 0)
	status.value = Style.Text(status, Style.size.body, "text", true)
	status.value:SetPoint("LEFT")
	status.day = Style.Text(status, Style.size.body, "textDim")
	status.day:SetPoint("LEFT", status.value, "RIGHT", 6, 0)
	status.outdated = Style.Text(status, Style.size.body, "amber")
	status.icon = Style.Icon(status, 22)
	status.icon:SetPoint("LEFT", status.outdated, "RIGHT", 8, 0)
	status.icon:EnableMouse(true)
	status.icon:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(self.itemID)
		GameTooltip:Show()
	end)
	status.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Planner.SearchItemOnRightClick(status.icon)
	status.reason = Style.Text(status, Style.size.body, "amber")
	-- What the last paste did, until the view hides.
	status.done = Style.Text(status, Style.size.body, "textDim")
	status.done:SetPoint("LEFT", status.day, "RIGHT", 6, 0)
	local runButton = Style.Button(view, "Run sims", "secondary", function()
		groupSteps.Close(true)
		steps.Open(state.plan, false, true)
	end, "reset")
	runButton:SetPoint("BOTTOMRIGHT", view, "TOPRIGHT", 0, gap)

	-- For the pieces that are an upgrade only together.
	local groupButton = Style.Button(view, "Sim combinations", "secondary", function()
		steps.Close(true)
		groupSteps.Open(state.plan, state.ownership)
	end, "reset")
	groupButton:SetPoint("RIGHT", runButton, "LEFT", -8, 0)
	Style.SetTooltip(groupButton, function()
		return "Sim combinations", state.areGroupsOld and "Gear or talents changed since the last one." or "Finds the pieces that are an upgrade only together, like armor sets."
	end)

	-- "Slots | Biomes": the pick is kept.
	local listSwitch = Style.Segment(slotsCard, { "Slots", "Biomes" }, function(index)
		Planner.WindowState().isSimBiomes = index == 2 or nil
		state.isScrollToTop = true
		Planner.RefreshWindow()
	end)
	listSwitch:SetPoint("TOPLEFT", 16, -10)
	-- The Slots list's parts on both cards; Biomes has its own (BiomesView.lua).
	local slotsList, piecesList = CreateFrame("Frame", nil, slotsCard), CreateFrame("Frame", nil, piecesCard)
	slotsList:SetAllPoints(slotsCard)
	piecesList:SetAllPoints(piecesCard)
	local drawBiomes = Planner.BuildBiomesView(slotsCard, piecesCard, state)
	local slotGainHead = columnHead(slotsList, "DPS", 16, gainWidth)
	local slotsArea = Style.ScrollArea(slotsList)
	slotsArea:SetPoint("TOPLEFT", 8, -44)
	slotsArea:SetPoint("BOTTOMRIGHT", -12, 12)
	-- A gain with the note under it, or alone in the middle of the row.
	local function setGain(row, text, color, note)
		row.gain:ClearAllPoints()
		row.gain:SetPoint(note and "TOPRIGHT" or "RIGHT", -4, note and -4 or 0)
		row.gain:SetText(text)
		Style.SetTextColor(row.gain, color)
		row.note:SetText(note or "")
	end
	local function addPieceParts(row, iconSize, iconLeft)
		row.icon = Planner.GearItemIcon(row, iconSize)
		row.icon:SetPoint("LEFT", iconLeft, 0)
		row.icon:SetScript("OnEnter", function(self)
			row:LockHighlight()
			showPieceTooltip(self, row.piece, state.metric)
		end)
		row.icon:SetScript("OnLeave", function()
			row:UnlockHighlight()
			GameTooltip:Hide()
		end)
		row.name = Style.Text(row, Style.size.body)
		row.tag = Style.Text(row, Style.size.caption, "faint")
		row.tag:SetPoint("LEFT", row.name, "RIGHT", 10, 0)
		row.detail = Style.Text(row, Style.size.caption, "textDim")
		row.gain = Style.Text(row, Style.size.body, "green", true)
		row.note = Style.Text(row, Style.size.caption, "textDim")
		row.note:SetPoint("BOTTOMRIGHT", -4, 4)
		row.oldGlyph = Style.Glyph(row, "reset", 14, "amber")
		row.oldGlyph:SetPoint("RIGHT", row.gain, "LEFT", -6, 0)
	end
	local function setPiece(row, piece)
		row.piece = piece
		row.icon:SetItem(piece.itemID, piece.link)
		row.icon:SetOwned(piece.isOwned)
		row.name:SetText(piece.name)
		local isOld = piece.upgrade ~= nil and piece.upgrade.isOld
		row.oldGlyph:SetShown(isOld)
		for _, part in ipairs({ row.icon, row.name, row.detail, row.gain }) do part:SetAlpha(isOld and 0.75 or 1) end
	end
	local slotRows = {}
	local function slotRowAt(index)
		if slotRows[index] then return slotRows[index] end
		local row = CreateFrame("Button", nil, slotsArea.content)
		row.isSlotRow = true
		row:SetHeight(slotHeight)
		row:SetPoint("TOPLEFT", 0, -(index - 1) * slotHeight)
		row:SetPoint("TOPRIGHT", 0, -(index - 1) * slotHeight)
		row.selection = Style.Selection(row, "white", 0.06)
		Style.AddHighlight(row, 0.05)
		row.slotName = Style.Text(row, Style.size.body)
		row.slotName:SetPoint("LEFT", 8, 0)
		addPieceParts(row, 28, slotIconLeft)
		row.name:SetPoint("TOPLEFT", slotNameLeft, -3)
		row.detail:SetPoint("TOPLEFT", slotNameLeft, -23)
		row:SetScript("OnClick", function(self)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			Planner.WindowState().simSlot = self.slot.name
			state.isScrollToTop = true
			Planner.RefreshWindow()
		end)
		slotRows[index] = row
		return row
	end

	local piecesCaption = Style.Caption(piecesList, "")
	piecesCaption:SetPoint("TOPLEFT", 16, -18)
	local pieceGainHead = columnHead(piecesList, "DPS", 16, gainWidth)
	local piecesArea = Style.ScrollArea(piecesList)
	piecesArea:SetPoint("TOPLEFT", 8, -44)
	piecesArea:SetPoint("BOTTOMRIGHT", -12, 12)
	local pieceRows, optionCaptions, optionRows = {}, {}, {}
	local function pieceRowAt(index)
		if pieceRows[index] then return pieceRows[index] end
		local row = CreateFrame("Button", nil, piecesArea.content)
		row.isPieceRow = true
		row:SetHeight(pieceHeight)
		Style.AddHighlight(row, 0.05)
		addPieceParts(row, 36, 8)
		row.name:SetPoint("TOPLEFT", optionLeft, -6)
		row.detail:SetPoint("TOPLEFT", optionLeft, -29)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self, button)
			if button == "RightButton" then
				Planner.SearchItemAtAuction(self.piece.itemID)
			elseif IsModifiedClick() then
				local link = self.piece.link or select(2, C_Item.GetItemInfo(self.piece.itemID))
				if link then HandleModifiedItemClick(link) end
			end
		end)
		row:HookScript("OnEnter", function(self) showPieceTooltip(self, self.piece, state.metric) end)
		row:HookScript("OnLeave", function() GameTooltip:Hide() end)
		pieceRows[index] = row
		return row
	end
	local function optionCaptionAt(index)
		if not optionCaptions[index] then optionCaptions[index] = Style.Text(piecesArea.content, Style.size.caption, "textDim") end
		return optionCaptions[index]
	end
	local function optionRowAt(index)
		if optionRows[index] then return optionRows[index] end
		local row = CreateFrame("Frame", nil, piecesArea.content)
		row.isOptionRow = true
		row:SetHeight(optionHeight)
		row.icons, row.names, row.pluses = {}, {}, {}
		row.gain = Style.Text(row, Style.size.body, "green", true)
		row.gain:SetPoint("RIGHT", -4, 0)
		optionRows[index] = row
		return row
	end

	steps = buildSteps(view, function(text)
		local problem, done = Planner.SaveSimResults(state.plan, text)
		if not problem then
			state.done = done
			Planner.RefreshGearDot()
		end
		return problem
	end, function()
		Planner.ClearSimResults(state.plan)
		state.done = nil
		Planner.RefreshGearDot()
		Planner.RefreshWindow()
	end)
	steps.onClose = function() Planner.RefreshWindow() end
	groupSteps = Planner.BuildSimGroupSteps(view, function(text)
		local problem, done = Planner.SaveSimGroups(state.plan, state.ownership, text)
		if not problem then Planner.CheckSimGroups() end
		return problem, done
	end)
	groupSteps.onClose = function() Planner.RefreshWindow() end
	view:HookScript("OnHide", function()
		steps.Close(true)
		groupSteps.Close(true)
		state.done = nil
	end)

	local function drawStatus(model)
		status:SetShown(model ~= nil)
		if not model then return end
		local value = math.floor(model.sims.value + 0.5)
		status.value:SetText((BreakUpLargeNumbers and BreakUpLargeNumbers(value) or tostring(value)) .. " " .. state.metric)
		status.day:SetText("simmed " .. date("%d %b", model.sims.savedAt):gsub("^0", ""))
		local changes = model.changes
		status.done:SetShown(state.done ~= nil)
		status.done:SetText(state.done and ("· " .. state.done) or "")
		status.outdated:ClearAllPoints()
		status.outdated:SetPoint("LEFT", state.done and status.done or status.day, "RIGHT", 6, 0)
		local itemID = changes and changes.items[1]
		status.outdated:SetShown(changes ~= nil)
		status.outdated:SetText("· Out of date:")
		status.icon:SetShown(itemID ~= nil)
		status.reason:SetShown(changes ~= nil)
		status.reason:ClearAllPoints()
		if itemID then
			status.icon.itemID = itemID
			Planner.SetGearIcon(status.icon, itemID)
			local moreCount = #changes.items - 1
			status.reason:SetText((C_Item.GetItemInfo(itemID) or "new gear") .. (moreCount > 0 and (" and " .. moreCount .. " more") or "") .. " equipped"
				.. (changes.isTalents and ", talents changed" or ""))
			status.reason:SetPoint("LEFT", status.icon, "RIGHT", 8, 0)
		elseif changes then
			status.reason:SetText("talents changed")
			status.reason:SetPoint("LEFT", status.outdated, "RIGHT", 6, 0)
		end
		runButton:SetKind(changes and "warning" or "secondary")
	end

	local function drawSlots(slots, picked)
		local rowCount = 0
		for _, slot in ipairs(slots) do
			for index, piece in ipairs(slot.shown) do
				rowCount = rowCount + 1
				local row = slotRowAt(rowCount)
				row.slot = slot
				row.slotName:SetText(index == 1 and slot.name or "")
				Style.SetTextColor(row.slotName, slot == picked and "gold" or "text")
				row.selection:SetShown(slot == picked)
				setPiece(row, piece)
				row.detail:SetText(piece.isWorn and "Equipped" or piece.source.place or "")
				row.tag:SetText(not piece.isBis and piece.rank and piece.rank > 1 and ordinal(piece.rank) .. " BiS" or "")
				local option = piece.options and piece.options[1]
				if piece.upgrade then
					setGain(row, gainText(piece.upgrade.gain), "green")
				elseif option then
					setGain(row, gainText(option.gain), "green", #option.pieces > 0 and "with " .. #option.pieces .. " more" or nil)
				else
					setGain(row, piece.isWorn and "" or "0", "faint")
				end
				row:Show()
			end
		end
		for index = rowCount + 1, #slotRows do slotRows[index]:Hide() end
		slotsArea:SetContentHeight(rowCount * slotHeight)
	end

	local function drawOption(row, option)
		for index, piece in ipairs(option.pieces) do
			local isNamed = #option.pieces <= namedPieceCount
			local left = optionLeft + (index - 1) * (isNamed and optionColumnWidth or 44)
			local icon = row.icons[index]
			if not icon then
				icon = Planner.GearItemIcon(row, 24)
				row.icons[index], row.names[index] = icon, Style.Text(row, Style.size.body)
				row.pluses[index] = Style.Text(row, Style.size.body, "faint")
				row.pluses[index]:SetText("+")
				row.names[index]:SetPoint("LEFT", icon, "RIGHT", 10, 0)
				row.pluses[index]:SetPoint("RIGHT", icon, "LEFT", -6, 0)
			end
			icon:ClearAllPoints()
			icon:SetPoint("LEFT", left, 0)
			icon:SetItem(piece.itemID)
			icon:SetOwned(piece.isOwned)
			row.names[index]:SetText(isNamed and Planner.GearItemName(piece.itemID) or "")
			row.pluses[index]:SetShown(index > 1)
			row.names[index]:Show()
		end
		for index = #option.pieces + 1, #row.icons do
			for _, part in ipairs({ row.icons[index], row.names[index], row.pluses[index] }) do part:Hide() end
		end
		row.gain:SetText(gainText(option.gain))
	end

	local function drawPieces(slot)
		piecesCaption:SetText(slot.name:upper())
		local y, captionCount, optionCount = 0, 0, 0
		local function place(widget, left, height)
			widget:ClearAllPoints()
			widget:SetPoint("TOPLEFT", left, -y)
			widget:SetPoint("TOPRIGHT", 0, -y)
			widget:Show()
			y = y + height
		end
		for index, piece in ipairs(slot.pieces) do
			local row = pieceRowAt(index)
			setPiece(row, piece)
			local source = piece.source.kind and Planner.ItemSourceText(piece.source) or ""
			local chance = piece.source.kind and not piece.isSuffix and Planner.DropChanceText(piece.source) or ""
			row.detail:SetText(source .. (chance ~= "" and " · " .. chance or ""))
			row.tag:SetText(piece.isWorn and "Equipped" or piece.isBis and "BiS" or "")
			Style.SetTextColor(row.tag, piece.isWorn and "green" or "gold")
			local isUpgradeAlone = piece.options ~= nil and #piece.options[1].pieces == 0
			local hasOptions = piece.options ~= nil and not isUpgradeAlone
			if isUpgradeAlone then
				setGain(row, gainText(piece.options[1].gain), "green")
			elseif piece.upgrade then
				setGain(row, gainText(piece.upgrade.gain), "green")
			else
				setGain(row, piece.isWorn and "" or "0", "faint", hasOptions and "alone" or nil)
			end
			place(row, 0, pieceHeight)
			local lastCount
			for _, option in ipairs(hasOptions and piece.options or {}) do
				local count = #option.pieces
				if count ~= lastCount then
					captionCount = captionCount + 1
					local caption = optionCaptionAt(captionCount)
					caption:SetText(count == 1 and "With one of these pieces" or count == 2 and "With one of these pairs"
						or "With one of these groups of " .. count)
					y = y + 4
					place(caption, optionLeft, captionHeight - 4)
					lastCount = count
				end
				optionCount = optionCount + 1
				local optionRow = optionRowAt(optionCount)
				drawOption(optionRow, option)
				place(optionRow, 0, optionHeight)
			end
			if hasOptions then y = y + 10 end
		end
		for index = #slot.pieces + 1, #pieceRows do pieceRows[index]:Hide() end
		for index = captionCount + 1, #optionCaptions do optionCaptions[index]:Hide() end
		for index = optionCount + 1, #optionRows do optionRows[index]:Hide() end
		piecesArea:SetContentHeight(y)
		if state.isScrollToTop then
			piecesArea:ScrollToTop()
			state.isScrollToTop = nil
		end
	end

	local function draw(plan)
		local guid = plan.isClassPlan and plan.classFile or plan.characterGUID or UnitGUID("player")
		-- The steps hold the text of one character.
		if state.guid ~= guid then
			steps.Close(true)
			groupSteps.Close(true)
			state.isScrollToTop, state.done = true, nil
		end
		state.guid, state.plan = guid, plan
		local problem = plan.isClassPlan and "Pick one of your characters to sim its gear"
			or plan.level < Planner.upgradeSimLevel and ("wowsims only sims level " .. Planner.upgradeSimLevel) or nil
		local ownership = not problem and Planner.CollectOwnership(plan) or nil
		local model = not problem and Planner.SimUpgrades(plan, ownership) or nil
		state.ownership = ownership
		state.model = model
		state.metric = model and model.sims.metric:upper() or "DPS"
		emptyText:SetShown(problem ~= nil)
		emptyText:SetText(problem or "")
		-- Without results the steps are open already.
		runButton:SetShown(model ~= nil)
		if not model then groupButton:Hide() end
		slotsCard:SetShown(model ~= nil)
		piecesCard:SetShown(model ~= nil)
		drawStatus(model)
		local isAsked = Planner.isSimStepsAsked
		Planner.isSimStepsAsked = nil
		if not model then groupSteps.Close(true) elseif groupSteps:IsShown() then groupSteps.Update(plan, ownership) end
		if problem then
			steps.Close(true)
			return
		end
		if not model then
			steps.Open(plan, true, isAsked)
			return
		end
		if isAsked then groupSteps.Close(true) end
		if isAsked or steps:IsShown() then steps.Open(plan, false, isAsked) end
		slotGainHead.label:SetText(state.metric)
		pieceGainHead.label:SetText(state.metric)
		local groups = Planner.SimGroups(plan, ownership)
		state.areGroupsOld = groups ~= nil and groups.isOld == true
		groupButton:SetShown(groups ~= nil)
		groupButton:SetKind(state.areGroupsOld and "warning" or "secondary")
		local windowState = Planner.WindowState()
		local isBiomes = windowState.isSimBiomes == true
		listSwitch:Select(isBiomes and 2 or 1)
		slotsList:SetShown(not isBiomes)
		piecesList:SetShown(not isBiomes)
		drawBiomes(isBiomes and plan or nil, ownership)
		if isBiomes then return end
		local slots, slotByName = Planner.SimSlots(plan, ownership, model, groups)
		local picked = slotByName[windowState.simSlot or ""] or slots[1]
		drawSlots(slots, picked)
		drawPieces(picked)
	end
	return view, draw
end
