-- The Gear tab's Upgrades view: the results of a wowsims Drops run. Left, by the switch: each raid, dungeon or zone with
-- its upgrades and what a run gives, or each gear slot with what you wear and its best upgrade. Right: the upgrades of the
-- picked place or slot, or all, best first. "Run sims" opens the steps: copy the character, sim on wowsims, paste its CSV.
-- The logic is UpgradeSims.lua.

local _, Planner = ...
local Style = Planner.Style
local columnHead = Planner.SimColumnHead
local gap = Style.gap
local placesWidth, placeHeight, slotHeight, captionHeight, upgradeHeight = 600, 44, 40, 34, 52
-- The columns of the places, from the right: the DPS of a run, the chance, the item to soft reserve, the item count.
local gainWidth, chanceWidth, reserveWidth, countWidth = 84, 76, 56, 52
local groupTitles = { "Raids", "Dungeons and world", "Reputation", "Other" }
local reserveIconSize = 28
-- A slot row: up to two worn icons, the slot's name, its best upgrade with its name, the count and the gain.
local slotNameLeft, slotBestLeft = 80, 176

local gainText = Planner.GainText
local function chanceText(chance) return string.format("%.1f%%", chance) end

local function sourceText(entry, placeName)
	if entry.who ~= "" and placeName then return entry.who .. " · " .. placeName end
	return entry.who ~= "" and entry.who or placeName or ""
end

local function showUpgradeTooltip(owner, upgrade, metric, isReserve)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(upgrade.itemID)
	local rows = { { string.format("%s %s (%.1f%%)", gainText(upgrade.gain), metric, upgrade.percent), nil, "green" } }
	for _, source in ipairs(upgrade.sources) do
		local text = sourceText({ who = source.kind == "reputation" and "" or source.who }, source.place)
		rows[#rows + 1] = source.chance and { text, chanceText(source.chance), "textDim" } or { text, nil, "textDim" }
	end
	if upgrade.isOwned then rows[#rows + 1] = { "You have it", nil, "green" } end
	if upgrade.isOld then rows[#rows + 1] = { "Simmed against your old " .. upgrade.slot, nil, "amber" } end
	if isReserve then rows[#rows + 1] = { "Soft reserve: the most " .. metric .. " for its drop chance here", nil, "gold" } end
	Style.AddTooltipBlock(rows)
end

----------------------------------------------------------------------------------------------------
-- The steps
----------------------------------------------------------------------------------------------------
-- steps.Open(plan, isFirst) shows the steps (isFirst: no results yet, so they have no close). onResults(text) takes the
-- paste: it returns what is wrong, or nil. onClear drops the saved results.
local function buildSteps(parent, onResults, onClear)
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
	end, function() return Planner.HasAllUpgrades end)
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
function Planner.BuildUpgradesView(parent, viewSwitch)
	local view = CreateFrame("Frame", nil, parent)
	local placesCard, upgradesCard = Style.Card(view), Style.Card(view)
	placesCard:SetPoint("TOPLEFT")
	placesCard:SetPoint("BOTTOMLEFT")
	placesCard:SetWidth(placesWidth)
	upgradesCard:SetPoint("TOPLEFT", placesCard, "TOPRIGHT", gap, 0)
	upgradesCard:SetPoint("BOTTOMRIGHT")
	local emptyText = Style.Text(view, Style.size.body, "textDim")
	emptyText:SetPoint("TOP", 0, -64)
	local state = {}
	-- The steps of Run sims and of the upgrade groups: opening one closes the other.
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

	-- "Places | Slots": the pick is kept, and each list keeps its own picked row.
	local listSwitch = Style.Segment(placesCard, { "Places", "Slots" }, function(index)
		Planner.WindowState().isUpgradeSlots = index == 2 or nil
		state.isScrollToTop, state.isListScrollToTop = true, true
		Planner.RefreshWindow()
	end)
	listSwitch:SetPoint("TOPLEFT", 16, -10)
	local gainHead = columnHead(placesCard, "DPS a run", 16, gainWidth, "What a run gives on average: each upgrade's gain times its drop chance. An upgrade with no known drop chance (?) is not in it.")
	local placeHeads = { gainHead, columnHead(placesCard, "Chance", 16 + gainWidth, chanceWidth, "That a run drops at least one of these upgrades. Others can roll on it too."),
		-- Over its icons, not over the column.
		columnHead(placesCard, "SR", 16 + gainWidth + chanceWidth, reserveIconSize, "The item to soft reserve: the biggest gain for its drop chance.", true) }
	placeHeads[#placeHeads + 1] = columnHead(placesCard, "Items", 16 + gainWidth + chanceWidth + reserveWidth, countWidth)
	local slotGainHead = columnHead(placesCard, "DPS", 16, gainWidth)
	local slotHeads = { slotGainHead, columnHead(placesCard, "Items", 16 + gainWidth, countWidth),
		columnHead(placesCard, "Best", placesWidth - 8 - slotBestLeft - reserveIconSize, reserveIconSize, "The biggest upgrade you do not have yet.", true) }
	local placesArea = Style.ScrollArea(placesCard)
	placesArea:SetPoint("TOPLEFT", 8, -44)
	placesArea:SetPoint("BOTTOMRIGHT", -12, 12)
	local captions, placeRows = {}, {}
	local function captionAt(index)
		if not captions[index] then captions[index] = Style.Text(placesArea.content, Style.size.caption, "faint") end
		return captions[index]
	end
	-- A place's texts start 8 in from the area, and its numbers end 4 in, under their heads.
	local function placeRowAt(index)
		if placeRows[index] then return placeRows[index] end
		local row = CreateFrame("Button", nil, placesArea.content)
		row.isPlaceRow = true
		row:SetHeight(placeHeight)
		row.selection = Style.Selection(row, "white", 0.06)
		Style.AddHighlight(row, 0.05)
		row.gain = Style.Text(row, Style.size.body, "green", true)
		row.gain:SetPoint("RIGHT", -4, 0)
		row.chance = Style.Text(row, Style.size.body, "textDim")
		row.chance:SetPoint("RIGHT", -(4 + gainWidth), 0)
		row.reserve = Style.Icon(row, reserveIconSize)
		row.reserve:SetPoint("RIGHT", -(4 + gainWidth + chanceWidth), 0)
		row.reserve:EnableMouse(true)
		row.reserve:SetScript("OnEnter", function(self)
			row:LockHighlight()
			showUpgradeTooltip(self, self.entry.upgrade, state.metric, true)
		end)
		row.reserve:SetScript("OnLeave", function()
			row:UnlockHighlight()
			GameTooltip:Hide()
		end)
		row.reserve:SetScript("OnMouseUp", function(self, button)
			if button == "RightButton" then Planner.SearchItemAtAuction(self.entry.upgrade.itemID) else row:Click() end
		end)
		row.count = Style.Text(row, Style.size.body, "textDim")
		row.count:SetPoint("RIGHT", -(4 + gainWidth + chanceWidth + reserveWidth), 0)
		row.name = Style.Wrap(Style.Text(row, Style.size.body), 2)
		row.name:SetPoint("LEFT", 8, 0)
		row.name:SetPoint("RIGHT", -(4 + gainWidth + chanceWidth + reserveWidth + countWidth), 0)
		row:SetScript("OnClick", function(self)
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			local windowState = Planner.WindowState()
			-- A group on the right hides the place's list: the click brings it back.
			windowState.upgradePlace = (windowState.upgradeGroup or windowState.upgradePlace ~= self.place.name) and self.place.name or nil
			windowState.upgradeGroup = nil
			state.isScrollToTop = true
			Planner.RefreshWindow()
		end)
		placeRows[index] = row
		return row
	end

	local slotRows = {}
	-- An icon of a slot row: its tooltip, the search on right-click; else the row's own hover and click.
	local function slotIcon(row, left, showTooltip)
		local icon = Style.Icon(row, reserveIconSize)
		icon:SetPoint("LEFT", left, 0)
		icon:EnableMouse(true)
		icon:SetScript("OnEnter", function(self)
			if row.canPick then row:LockHighlight() end
			showTooltip(self)
		end)
		icon:SetScript("OnLeave", function()
			row:UnlockHighlight()
			GameTooltip:Hide()
		end)
		icon:SetScript("OnMouseUp", function(self, button)
			if button == "RightButton" then Planner.SearchItemAtAuction(self.itemID) else row:Click() end
		end)
		return icon
	end
	local function showWornTooltip(icon)
		GameTooltip:SetOwner(icon, "ANCHOR_RIGHT")
		-- The worn copy: its enchant and random suffix.
		if icon.link then GameTooltip:SetHyperlink(icon.link) else GameTooltip:SetItemByID(icon.itemID) end
		GameTooltip:Show()
	end
	local function slotRowAt(index)
		if slotRows[index] then return slotRows[index] end
		local row = CreateFrame("Button", nil, placesArea.content)
		row.isSlotRow = true
		row:SetHeight(slotHeight)
		row.selection = Style.Selection(row, "white", 0.06)
		Style.AddHighlight(row, 0.05)
		row:HookScript("OnEnter", function(self) self.highlight:SetShown(self.canPick) end)
		-- The first one next to the name.
		row.worn = { slotIcon(row, 8 + reserveIconSize + 4, showWornTooltip), slotIcon(row, 8, showWornTooltip) }
		row.name = Style.Text(row, Style.size.body)
		row.name:SetPoint("LEFT", slotNameLeft, 0)
		row.best = slotIcon(row, slotBestLeft, function(icon)
			if icon.entry then
				showUpgradeTooltip(icon, icon.entry.upgrade, state.metric)
			else
				GameTooltip:SetOwner(icon, "ANCHOR_RIGHT")
				GameTooltip:SetItemByID(icon.itemID)
				GameTooltip:Show()
			end
		end)
		-- A slot no single piece improves: its piece of the BiS list.
		row.bisLink = Style.Text(row, Style.size.caption, "faint")
		row.bisLink:SetPoint("RIGHT", -20, 0)
		row.bisLink:SetText("BiS list")
		row.bisArrow = Style.Glyph(row, "chevron", 12, "faint")
		row.bisArrow:SetRotation(math.pi / 2)
		row.bisArrow:SetPoint("RIGHT", -4, 0)
		row.check = Style.Glyph(row, "check", 16, "green")
		row.check:SetPoint("LEFT", slotBestLeft + 6, 0)
		row.bestName = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"), 2, 2)
		row.bestName:SetPoint("LEFT", slotBestLeft + reserveIconSize + 8, 0)
		row.bestName:SetPoint("RIGHT", -(4 + gainWidth + countWidth), 0)
		row.count = Style.Text(row, Style.size.body, "textDim")
		row.count:SetPoint("RIGHT", -(4 + gainWidth), 0)
		row.gain = Style.Text(row, Style.size.body, "green", true)
		row.gain:SetPoint("RIGHT", -4, 0)
		row.oldGlyph = Style.Glyph(row, "reset", 14, "amber")
		row.oldGlyph:SetPoint("RIGHT", row.gain, "LEFT", -6, 0)
		row:SetScript("OnClick", function(self)
			if not self.canPick then return end
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			local windowState = Planner.WindowState()
			-- Without an upgrade: the slot's ranking in the BiS view.
			if #self.slot.entries == 0 then
				windowState.gearView, windowState.bisSlot, windowState.isBisGuide = "bis", self.slot.name, nil
				-- The character's build, not the one looked at last.
				Planner.PickBisBuild(state.plan.classFile, nil)
			else
				windowState.upgradeSlot = (windowState.upgradeGroup or windowState.upgradeSlot ~= self.slot.name) and self.slot.name or nil
				windowState.upgradeGroup = nil
				state.isScrollToTop = true
			end
			Planner.RefreshWindow()
		end)
		slotRows[index] = row
		return row
	end

	-- The upgrade groups: rows over the places and the slots, and the pieces of the picked one on the right.
	local drawGroupRows = Planner.BuildUpgradeGroupRows(placesArea.content, function(missingCount)
		local windowState = Planner.WindowState()
		windowState.upgradeGroup = windowState.upgradeGroup ~= missingCount and missingCount or nil
		state.isScrollToTop = true
		Planner.RefreshWindow()
	end, function()
		steps.Close(true)
		groupSteps.Open(state.plan, state.ownership)
	end)
	local drawGroupPanel = Planner.BuildUpgradeGroupPanel(upgradesCard)

	-- The upgrades.
	local upgradesList = CreateFrame("Frame", nil, upgradesCard)
	upgradesList:SetAllPoints(upgradesCard)
	local upgradesCaption = Style.Caption(upgradesList, "Upgrades")
	upgradesCaption:SetPoint("TOPLEFT", 16, -18)
	local pickChip = CreateFrame("Button", nil, upgradesList)
	pickChip:SetHeight(24)
	pickChip:SetPoint("LEFT", upgradesCaption, "RIGHT", 12, 0)
	Style.Pill(pickChip, 24, "gold", 0.18)
	pickChip.label = Style.Text(pickChip, Style.size.caption, "goldHover")
	pickChip.label:SetPoint("LEFT", 12, 0)
	Style.Glyph(pickChip, "close", 12, "textDim"):SetPoint("RIGHT", -8, 0)
	pickChip:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
		local windowState = Planner.WindowState()
		if windowState.isUpgradeSlots then windowState.upgradeSlot = nil else windowState.upgradePlace = nil end
		state.isScrollToTop = true
		Planner.RefreshWindow()
	end)
	Style.SetTooltip(pickChip, function() return "Show every upgrade" end)
	columnHead(upgradesList, "Drop chance", 16, 100)
	local upgradeGainHead = columnHead(upgradesList, "DPS", 16 + 100, 84)
	local upgradesArea = Style.ScrollArea(upgradesList)
	upgradesArea:SetPoint("TOPLEFT", 8, -44)
	upgradesArea:SetPoint("BOTTOMRIGHT", -12, 12)
	local upgradeRows = {}
	local function upgradeRowAt(index)
		if upgradeRows[index] then return upgradeRows[index] end
		local row = CreateFrame("Button", nil, upgradesArea.content)
		row.isUpgradeRow = true
		row:SetHeight(upgradeHeight)
		row:SetPoint("TOPLEFT", 0, -(index - 1) * upgradeHeight)
		row:SetPoint("TOPRIGHT", 0, -(index - 1) * upgradeHeight)
		Style.AddHighlight(row, 0.05)
		row.icon = Style.Icon(row, 36)
		row.icon:SetPoint("LEFT", 8, 0)
		row.check = Style.Glyph(row.icon, "check", 20, "green", "OVERLAY")
		row.check:SetPoint("CENTER")
		row.chance = Style.Text(row, Style.size.body, "textDim")
		row.chance:SetPoint("RIGHT", -4, 0)
		row.gain = Style.Text(row, Style.size.body, "green", true)
		row.gain:SetPoint("RIGHT", -(4 + 100), 0)
		row.oldGlyph = Style.Glyph(row, "reset", 14, "amber")
		row.oldGlyph:SetPoint("RIGHT", row.gain, "LEFT", -6, 0)
		row.name = Style.Text(row, Style.size.body)
		row.name:SetPoint("TOPLEFT", 56, -6)
		row.detail = Style.Text(row, Style.size.caption, "textDim")
		row.detail:SetPoint("TOPLEFT", 56, -29)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetScript("OnClick", function(self, button)
			if button == "RightButton" then
				Planner.SearchItemAtAuction(self.entry.upgrade.itemID)
			elseif IsModifiedClick() then
				local link = select(2, C_Item.GetItemInfo(self.entry.upgrade.itemID))
				if link then HandleModifiedItemClick(link) end
			end
		end)
		row:HookScript("OnEnter", function(self) showUpgradeTooltip(self, self.entry.upgrade, state.metric, self.isReserve) end)
		row:HookScript("OnLeave", function() GameTooltip:Hide() end)
		upgradeRows[index] = row
		return row
	end

	steps = buildSteps(view, function(text)
		local problem, done = Planner.SaveSimResults(state.plan, text)
		if not problem then
			state.done = done
			local windowState = Planner.WindowState()
			windowState.upgradePlace, windowState.upgradeSlot, windowState.upgradeGroup = nil, nil, nil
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
	groupSteps = Planner.BuildUpgradeGroupSteps(view, function(text)
		local problem = Planner.SaveUpgradeGroups(state.plan, state.ownership, text)
		if not problem then
			Planner.WindowState().upgradeGroup = nil
			state.isListScrollToTop = true
		end
		return problem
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

	local function drawPlaces(model, pickedName, top)
		local y, captionCount, rowCount = top, 0, 0
		for groupIndex, group in ipairs(model.groups) do
			if #group > 0 then
				captionCount = captionCount + 1
				local caption = captionAt(captionCount)
				caption:SetText(groupTitles[groupIndex]:upper())
				caption:ClearAllPoints()
				caption:SetPoint("TOPLEFT", 8, -(y + 12))
				caption:Show()
				y = y + captionHeight
			end
			for _, place in ipairs(group) do
				rowCount = rowCount + 1
				local row = placeRowAt(rowCount)
				row.place = place
				row.name:SetText(place.name)
				Style.SetTextColor(row.name, place.name == pickedName and "gold" or "text")
				row.selection:SetShown(place.name == pickedName)
				row.count:SetText(#place.entries)
				local isDrop = place.kind == "raid" or place.kind == "dungeon" or place.kind == "world"
				local hasLive = false
				for _, entry in ipairs(place.entries) do hasLive = hasLive or not (entry.upgrade.isOwned or entry.upgrade.isOld) end
				-- "?": Wowhead knows no drop chance here yet.
				local unknown = isDrop and hasLive and "?" or ""
				row.chance:SetText(place.standing or (place.chance and string.format("%d%%", math.floor(place.chance + 0.5))) or unknown)
				row.gain:SetText(place.chance and gainText(place.gainPerRun) or unknown)
				Style.SetTextColor(row.gain, place.chance and "green" or "faint")
				row.reserve:SetShown(place.reserve ~= nil)
				row.reserve.entry = place.reserve
				if place.reserve then Planner.SetGearIcon(row.reserve, place.reserve.upgrade.itemID) end
				row:ClearAllPoints()
				row:SetPoint("TOPLEFT", 0, -y)
				row:SetPoint("TOPRIGHT", 0, -y)
				row:Show()
				y = y + placeHeight
			end
		end
		for index = captionCount + 1, #captions do captions[index]:Hide() end
		for index = rowCount + 1, #placeRows do placeRows[index]:Hide() end
		for _, row in ipairs(slotRows) do row:Hide() end
		placesArea:SetContentHeight(y)
	end

	local function drawSlots(model, pickedKey, top)
		for index, slot in ipairs(model.slots) do
			local row, best = slotRowAt(index), slot.best
			local bisPiece = #slot.entries == 0 and model.bisPieceBySlot[slot.name] or nil
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -(top + (index - 1) * slotHeight))
			row:SetPoint("TOPRIGHT", 0, -(top + (index - 1) * slotHeight))
			-- A slot with no upgrade has nothing to list: no hover, no click.
			row.slot, row.canPick = slot, #slot.entries > 0 or bisPiece ~= nil
			for wornIndex, icon in ipairs(row.worn) do
				local worn = slot.worn[wornIndex]
				icon:SetShown(worn ~= nil)
				if worn then
					icon.itemID, icon.link = worn.itemID, worn.link
					Planner.SetGearIcon(icon, worn.itemID)
					icon:SetAlpha(row.canPick and 1 or 0.55)
				end
			end
			row.name:SetText(slot.name)
			Style.SetTextColor(row.name, slot.name == pickedKey and "gold" or row.canPick and "text" or "faint")
			row.selection:SetShown(slot.name == pickedKey)
			row.count:SetText(#slot.entries > 0 and #slot.entries or "")
			row.best:SetShown(best ~= nil or bisPiece ~= nil)
			row.bisLink:SetShown(bisPiece ~= nil)
			row.bisArrow:SetShown(bisPiece ~= nil)
			-- You have every upgrade the sims found for it.
			row.check:SetShown(#slot.entries > 0 and best == nil)
			row.bestName:SetText(best and best.upgrade.name or bisPiece and Planner.GearItemName(bisPiece.itemID) or "")
			row.gain:SetText(best and gainText(best.upgrade.gain) or "")
			local isOld = best ~= nil and best.upgrade.isOld
			row.oldGlyph:SetShown(isOld)
			if best or bisPiece then
				row.best.entry, row.best.itemID = best, best and best.upgrade.itemID or bisPiece.itemID
				Planner.SetGearIcon(row.best, row.best.itemID)
			end
			for _, part in ipairs({ row.best, row.bestName, row.gain }) do part:SetAlpha(isOld and 0.75 or 1) end
			row:Show()
		end
		for _, caption in ipairs(captions) do caption:Hide() end
		for _, row in ipairs(placeRows) do row:Hide() end
		placesArea:SetContentHeight(top + #model.slots * slotHeight)
	end

	local function drawUpgrades(model, picked)
		pickChip:SetShown(picked ~= nil)
		if picked then
			pickChip.label:SetText(picked.name)
			pickChip:SetWidth(math.ceil(pickChip.label:GetStringWidth()) + 40)
		end
		local entries = picked and picked.entries
		if not entries then
			entries = {}
			for index, upgrade in ipairs(model.upgrades) do entries[index] = upgrade.entry end
		end
		for index, entry in ipairs(entries) do
			local row, upgrade = upgradeRowAt(index), entry.upgrade
			local kind = entry.kind or picked and picked.kind
			row.entry = entry
			row.isReserve = picked ~= nil and picked.reserve == entry
			Planner.SetGearIcon(row.icon, upgrade.itemID)
			row.icon:SetDone(upgrade.isOwned)
			row.check:SetShown(upgrade.isOwned)
			row.name:SetText(upgrade.name)
			local source = sourceText(entry, entry.place)
			-- The picked slot is on the chip.
			row.detail:SetText(picked and picked == model.slotByName[upgrade.slot] and source or upgrade.slot .. (source ~= "" and (" · " .. source) or ""))
			row.gain:SetText(gainText(upgrade.gain))
			row.oldGlyph:SetShown(upgrade.isOld)
			row.chance:SetText(entry.chance and chanceText(entry.chance) or (kind == "raid" or kind == "dungeon" or kind == "world") and "?" or "")
			for _, part in ipairs({ row.icon, row.name, row.detail, row.gain, row.chance }) do part:SetAlpha(upgrade.isOld and 0.75 or 1) end
			row:Show()
		end
		for index = #entries + 1, #upgradeRows do upgradeRows[index]:Hide() end
		upgradesArea:SetContentHeight(#entries * upgradeHeight)
		if state.isScrollToTop then
			upgradesArea:ScrollToTop()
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
		local model = not problem and Planner.UpgradeSims(plan, ownership) or nil
		state.ownership = ownership
		state.model = model
		state.metric = model and model.sims.metric:upper() or "DPS"
		emptyText:SetShown(problem ~= nil)
		emptyText:SetText(problem or "")
		-- Without results the steps are open already.
		runButton:SetShown(model ~= nil)
		placesCard:SetShown(model ~= nil)
		upgradesCard:SetShown(model ~= nil)
		drawStatus(model)
		local isAsked = Planner.isUpgradeStepsAsked
		Planner.isUpgradeStepsAsked = nil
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
		gainHead.label:SetText(state.metric .. " a run")
		upgradeGainHead.label:SetText(state.metric)
		slotGainHead.label:SetText(state.metric)
		local windowState = Planner.WindowState()
		local isSlots = windowState.isUpgradeSlots == true
		listSwitch:Select(isSlots and 2 or 1)
		for _, head in ipairs(placeHeads) do head:SetShown(not isSlots) end
		for _, head in ipairs(slotHeads) do head:SetShown(isSlots) end
		model.upgradeGroups = Planner.UpgradeGroups(plan, ownership)
		local shownRow
		for _, row in ipairs(model.upgradeGroups and model.upgradeGroups.rows or {}) do
			if row.missingCount == windowState.upgradeGroup then shownRow = row end
		end
		local top = drawGroupRows(model.upgradeGroups, shownRow and shownRow.missingCount)
		drawGroupPanel(shownRow, state.metric, model.upgradeGroups and model.upgradeGroups.savedAt)
		upgradesList:SetShown(not shownRow)
		if isSlots then
			-- Per slot the first piece of the BiS set that is not worn.
			model.bisPieceBySlot = {}
			local bisList = Planner.BisList(plan, ownership, Planner.CharacterBisBuild(plan))
			for _, slot in ipairs(bisList and bisList.slots or {}) do
				for _, item in ipairs(slot.items) do
					if item.isBis and not item.isWorn and not item.suffix then model.bisPieceBySlot[slot.name] = model.bisPieceBySlot[slot.name] or item end
				end
			end
			local picked = model.slotByName[windowState.upgradeSlot or ""]
			if picked and #picked.entries == 0 then picked = nil end
			drawSlots(model, not shownRow and picked and picked.name or nil, top)
			drawUpgrades(model, picked)
		else
			local picked = model.placeByName[windowState.upgradePlace or ""]
			drawPlaces(model, not shownRow and picked and picked.name or nil, top)
			drawUpgrades(model, picked)
		end
		if state.isListScrollToTop then
			placesArea:ScrollToTop()
			state.isListScrollToTop = nil
		end
	end
	return view, draw
end
