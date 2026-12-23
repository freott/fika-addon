-- The Gear tab's Upgrades view: the results of a wowsims Drops run. Left, by the switch: each raid, dungeon or zone with
-- its upgrades and what a run gives, or each gear slot with what you wear and its best upgrade. Right: the upgrades of the
-- picked place or slot, or all, best first. "Run sims" opens the steps: copy the character, sim on wowsims, paste its CSV.
-- The logic is UpgradeSims.lua.

local _, Planner = ...
local Style = Planner.Style
local gap = Style.gap
local placesWidth, placeHeight, captionHeight, upgradeHeight = 600, 44, 34, 52
-- The columns of the places, from the right: the DPS of a run, the chance, the item to soft reserve, the item count.
local gainWidth, chanceWidth, reserveWidth, countWidth = 84, 76, 56, 52
local groupTitles = { "Raids", "Dungeons and world", "Reputation", "Other" }
local reserveIconSize = 28
-- A slot row: up to two worn icons, the slot's name, its best upgrade with its name, the count and the gain.
local slotNameLeft, slotBestLeft = 80, 176
local stepsWidth, stepsPadding, stepIndent = 720, 20, 40

local function gainText(gain) return string.format("%+.1f", gain) end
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

-- A column head at the right of a card, with what the number means on hover.
local function columnHead(parent, text, right, width, tooltip, isCentered)
	local head = CreateFrame("Frame", nil, parent)
	head:SetSize(width, 24)
	head:SetPoint("TOPRIGHT", -right, -15)
	head.label = Style.Text(head, Style.size.caption, "faint")
	head.label:SetPoint(isCentered and "CENTER" or "RIGHT")
	head.label:SetText(text)
	if tooltip then
		head:EnableMouse(true)
		Style.SetTooltip(head, function() return head.label:GetText(), tooltip end)
	end
	return head
end

----------------------------------------------------------------------------------------------------
-- The steps
----------------------------------------------------------------------------------------------------
-- A box whose text is only there to copy: a click selects all of it, and typing puts it back.
local function copyBox(parent)
	local box = Style.EditBox(parent, "")
	box:SetMaxLetters(0)
	box:SetMaxBytes(0)
	box:SetTextInsets(10, 72, 0, 0)
	local key = Style.Text(box, Style.size.caption, "faint")
	key:SetPoint("RIGHT", -10, 0)
	key:SetText("Ctrl+C")
	function box:SetCopyText(text)
		self.copyText = text
		self:SetText(text)
		self:SetCursorPosition(0)
	end
	box:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
	box:HookScript("OnEditFocusLost", function(self) self:HighlightText(0, 0) end)
	box:SetScript("OnMouseUp", function(self) self:HighlightText() end)
	box:HookScript("OnTextChanged", function(self, isUserInput)
		if not isUserInput then return end
		self:SetCopyText(self.copyText or "")
		self:HighlightText()
	end)
	return box
end

-- A box that takes a paste of megabytes: the game hands each pasted character to OnChar in one frame, so the text is
-- collected there, and the box itself keeps only its first bytes. The call per character is what freezes the game, so
-- it stops once the text has all that counts (Planner.HasAllUpgrades): the game drops the rest by itself.
local function pasteBox(parent, onPaste)
	local box = Style.EditBox(parent, "Paste the CSV here")
	box:SetMultiLine(true)
	box:SetMaxLetters(0)
	box:SetMaxBytes(64)
	box:SetScript("OnEnterPressed", nil)
	box:SetTextInsets(10, 10, 8, 8)
	box.hint:ClearAllPoints()
	box.hint:SetPoint("TOPLEFT", 10, -8)
	local characters, count, parts, isCollecting, isLastPart = {}, 0, {}, false, false
	local collect
	local function finish()
		local text = table.concat(parts) .. table.concat(characters, "", 1, count)
		characters, count, parts, isCollecting, isLastPart = {}, 0, {}, false, false
		box:SetScript("OnChar", collect)
		box:SetText("")
		-- A key typed into the box is no paste.
		if #text > 20 and parent:IsShown() then onPaste(text) end
	end
	function collect(_, character)
		if not isCollecting then
			isCollecting = true
			C_Timer.After(0, finish)
		end
		count = count + 1
		characters[count] = character
		if count == 8192 then
			parts[#parts + 1] = table.concat(characters, "", 1, count)
			count = 0
			-- One part more than the one that ends the upgrades: a row can run into it.
			if isLastPart then
				box:SetScript("OnChar", nil)
			else
				isLastPart = Planner.HasAllUpgrades((parts[#parts - 1] or ""):sub(-10) .. parts[#parts])
			end
		end
	end
	box:SetScript("OnChar", collect)
	return box
end

-- "Import > Addon > Paste": the site's buttons to click, in order.
local function clickPath(parent, labels)
	local row = CreateFrame("Frame", nil, parent)
	row:SetHeight(24)
	local left = 0
	for index, label in ipairs(labels) do
		if index > 1 then
			local arrow = Style.Glyph(row, "chevron", 12, "faint")
			arrow:SetRotation(math.pi / 2)
			arrow:SetPoint("LEFT", left + 6, 0)
			left = left + 24
		end
		local chip = Style.Chip(row, "neutral")
		chip:Set("neutral", label)
		Style.SetTextColor(chip.label, "text")
		chip:SetPoint("LEFT", left, 0)
		left = left + chip:GetWidth()
	end
	row:SetWidth(left)
	return row
end

-- The steps card over the view. steps.Open(plan, isFirst) shows it (isFirst: no results yet, so it has no close), and
-- onResults(text) takes the paste: it returns what is wrong, or nil. onClear drops the saved results.
local function buildSteps(parent, onResults, onClear)
	local catcher = CreateFrame("Button", nil, parent)
	catcher:SetAllPoints(parent)
	catcher:SetFrameLevel(parent:GetFrameLevel() + 55)
	catcher:Hide()
	local steps = CreateFrame("Frame", nil, parent)
	steps:SetFrameLevel(parent:GetFrameLevel() + 60)
	steps:SetWidth(stepsWidth)
	steps:SetPoint("TOP", 0, -24)
	steps:EnableMouse(true)
	Style.Popover(steps)
	steps:Hide()
	local caption = Style.Caption(steps, "Run sims")
	caption:SetPoint("TOPLEFT", stepsPadding, -16)
	local close = Style.GlyphButton(steps, "close", function() steps.Close() end)
	close:SetPoint("TOPRIGHT", -8, -8)
	catcher:SetScript("OnClick", function() steps.Close() end)
	-- The second click clears.
	local setMessage, clear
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
			setMessage("")
			onClear()
		end
	end)
	clear:SetPoint("TOPRIGHT", -44, -14)
	Style.SetTooltip(clear, function() return "Clear results", "Results for the same gear are added to the saved ones. Clear them to start over." end)

	local y = 44
	local function addStep(number, title, parts)
		local line = Style.Hairline(steps)
		line:SetPoint("TOPLEFT", stepsPadding, -y)
		line:SetPoint("TOPRIGHT", -stepsPadding, -y)
		y = y + 14
		local badge = CreateFrame("Frame", nil, steps)
		badge:SetSize(26, 26)
		badge:SetPoint("TOPLEFT", stepsPadding, -y)
		Style.Pill(badge, 26, "gold", 1)
		local digit = Style.Text(badge, Style.size.caption, "ink", true)
		digit:SetPoint("CENTER")
		digit:SetText(number)
		local heading = Style.Text(steps, Style.size.body, "text", true)
		heading:SetPoint("TOPLEFT", stepsPadding + stepIndent, -(y + 3))
		heading:SetText(title)
		y = y + 34
		for _, part in ipairs(parts) do
			part:SetPoint("TOPLEFT", stepsPadding + stepIndent, -y)
			if not part.isPath then part:SetPoint("TOPRIGHT", -stepsPadding, -y) end
			y = y + part:GetHeight() + 10
		end
		y = y + 4
	end
	local function path(labels)
		local row = clickPath(steps, labels)
		row.isPath = true
		return row
	end
	local characterBox, addressBox = copyBox(steps), copyBox(steps)
	local message = Style.Wrap(Style.Text(steps, Style.size.body, "amber"), 2)
	-- The line under the paste box takes room only while it says something.
	local bareHeight
	function setMessage(text)
		message:SetText(text)
		message:SetShown(text ~= "")
		steps:SetHeight(bareHeight + (text ~= "" and 48 or 0))
	end
	local results = pasteBox(steps, function(text)
		local problem = onResults(text)
		setMessage(problem or "")
		if not problem then steps.Close() end
	end)
	results:SetHeight(84)
	addStep(1, "Copy your character", { characterBox })
	addStep(2, "Paste it on wowsims", { addressBox, path({ "Import", "Addon", "Paste" }) })
	-- World drops are many items; Vendors has the Tier 0.5 set, which no quick pick of the site covers.
	local selection = Style.Text(steps, Style.size.body, "textDim")
	selection:SetHeight(20)
	selection:SetText("Select all in every tab except " .. Style.Colorize("amber", "World drops") .. ". The site remembers it.")
	addStep(3, "Sim the drops", { path({ "Upgrades", "Drops", "Browse all" }), selection, path({ "Find next upgrade" }) })
	addStep(4, "Paste the results here", { path({ "Results", "Export CSV", "Open in Notepad", "Copy all" }), results })
	message:SetPoint("TOPLEFT", stepsPadding + stepIndent, -y)
	message:SetWidth(stepsWidth - 2 * stepsPadding - stepIndent)
	message:SetHeight(44)
	bareHeight = y + 4

	-- isFocused: the Run sims click also selects the character's text, ready for Ctrl+C.
	function steps.Open(plan, isFirst, isFocused)
		close:SetShown(not isFirst)
		clear:SetShown(not isFirst)
		catcher:SetShown(not isFirst)
		if not steps:IsShown() or isFocused then
			-- The worn gear and the talents as they are now, not as last saved.
			if not plan.character then Planner.CollectState() end
			setMessage("")
			askClear(false)
		end
		-- Other gear or talents while the steps are open: the text follows, still selected.
		local text = Planner.SimImportText(plan)
		if text ~= characterBox.copyText then
			characterBox:SetCopyText(text)
			if characterBox:HasFocus() then characterBox:HighlightText() end
		end
		addressBox:SetCopyText(Planner.SimPageAddress(plan))
		steps:Show()
		if isFocused then characterBox:SetFocus() end
	end
	-- isQuiet: closed by a draw or a hide, which needs no redraw.
	function steps.Close(isQuiet)
		catcher:Hide()
		if not steps:IsShown() then return end
		for _, box in ipairs({ characterBox, addressBox, results }) do box:ClearFocus() end
		steps:Hide()
		if not isQuiet and steps.onClose then steps.onClose() end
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
	local steps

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
	local runButton = Style.Button(view, "Run sims", "secondary", function() steps.Open(state.plan, false, true) end, "reset")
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
			windowState.upgradePlace = windowState.upgradePlace ~= self.place.name and self.place.name or nil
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
		row:SetHeight(placeHeight)
		row:SetPoint("TOPLEFT", 0, -(index - 1) * placeHeight)
		row:SetPoint("TOPRIGHT", 0, -(index - 1) * placeHeight)
		row.selection = Style.Selection(row, "white", 0.06)
		Style.AddHighlight(row, 0.05)
		row:HookScript("OnEnter", function(self) self.highlight:SetShown(self.canPick) end)
		-- The first one next to the name.
		row.worn = { slotIcon(row, 8 + reserveIconSize + 4, showWornTooltip), slotIcon(row, 8, showWornTooltip) }
		row.name = Style.Text(row, Style.size.body)
		row.name:SetPoint("LEFT", slotNameLeft, 0)
		row.best = slotIcon(row, slotBestLeft, function(icon) showUpgradeTooltip(icon, icon.entry.upgrade, state.metric) end)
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
			windowState.upgradeSlot = windowState.upgradeSlot ~= self.slot.name and self.slot.name or nil
			state.isScrollToTop = true
			Planner.RefreshWindow()
		end)
		slotRows[index] = row
		return row
	end

	-- The upgrades.
	local upgradesCaption = Style.Caption(upgradesCard, "Upgrades")
	upgradesCaption:SetPoint("TOPLEFT", 16, -18)
	local pickChip = CreateFrame("Button", nil, upgradesCard)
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
	columnHead(upgradesCard, "Drop", 16, 72)
	local upgradeGainHead = columnHead(upgradesCard, "DPS", 16 + 72, 84)
	local upgradesArea = Style.ScrollArea(upgradesCard)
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
		row.gain:SetPoint("RIGHT", -(4 + 72), 0)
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
			windowState.upgradePlace, windowState.upgradeSlot = nil, nil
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
	view:HookScript("OnHide", function()
		steps.Close(true)
		state.done = nil
	end)

	-- The quality comes with the item's data: asked for once, and the "items" redraw brings it.
	local function setItemIcon(icon, itemID)
		local quality = select(3, C_Item.GetItemInfo(itemID))
		if not quality then Planner.RequestItemData(itemID) end
		icon:SetIcon(C_Item.GetItemIconByID(itemID), quality)
	end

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
			setItemIcon(status.icon, itemID)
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

	local function drawPlaces(model, pickedName)
		local y, captionCount, rowCount = 0, 0, 0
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
				if place.reserve then setItemIcon(row.reserve, place.reserve.upgrade.itemID) end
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

	local function drawSlots(model, pickedName)
		for index, slot in ipairs(model.slots) do
			local row, best = slotRowAt(index), slot.best
			-- A slot with no upgrade has nothing to list: no hover, no click.
			row.slot, row.canPick = slot, #slot.entries > 0
			for wornIndex, icon in ipairs(row.worn) do
				local worn = slot.worn[wornIndex]
				icon:SetShown(worn ~= nil)
				if worn then
					icon.itemID, icon.link = worn.itemID, worn.link
					setItemIcon(icon, worn.itemID)
					icon:SetAlpha(row.canPick and 1 or 0.55)
				end
			end
			row.name:SetText(slot.name)
			Style.SetTextColor(row.name, slot.name == pickedName and "gold" or row.canPick and "text" or "faint")
			row.selection:SetShown(slot.name == pickedName)
			row.count:SetText(row.canPick and #slot.entries or "")
			row.best:SetShown(best ~= nil)
			-- You have every upgrade the sims found for it.
			row.check:SetShown(row.canPick and best == nil)
			row.bestName:SetText(best and best.upgrade.name or "")
			row.gain:SetText(best and gainText(best.upgrade.gain) or "")
			local isOld = best ~= nil and best.upgrade.isOld
			row.oldGlyph:SetShown(isOld)
			if best then
				row.best.entry, row.best.itemID = best, best.upgrade.itemID
				setItemIcon(row.best, best.upgrade.itemID)
			end
			for _, part in ipairs({ row.best, row.bestName, row.gain }) do part:SetAlpha(isOld and 0.75 or 1) end
			row:Show()
		end
		for _, caption in ipairs(captions) do caption:Hide() end
		for _, row in ipairs(placeRows) do row:Hide() end
		placesArea:SetContentHeight(#model.slots * placeHeight)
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
			setItemIcon(row.icon, upgrade.itemID)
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
			state.isScrollToTop, state.done = true, nil
		end
		state.guid, state.plan = guid, plan
		local problem = plan.isClassPlan and "Pick one of your characters to sim its gear"
			or plan.level < Planner.upgradeSimLevel and ("wowsims only sims level " .. Planner.upgradeSimLevel) or nil
		local model = not problem and Planner.UpgradeSims(plan, Planner.CollectOwnership(plan)) or nil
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
		if problem then
			steps.Close(true)
			return
		end
		if not model then
			steps.Open(plan, true, isAsked)
			return
		end
		if isAsked or steps:IsShown() then steps.Open(plan, false, isAsked) end
		gainHead.label:SetText(state.metric .. " a run")
		upgradeGainHead.label:SetText(state.metric)
		slotGainHead.label:SetText(state.metric)
		local windowState = Planner.WindowState()
		local isSlots = windowState.isUpgradeSlots == true
		listSwitch:Select(isSlots and 2 or 1)
		for _, head in ipairs(placeHeads) do head:SetShown(not isSlots) end
		for _, head in ipairs(slotHeads) do head:SetShown(isSlots) end
		if isSlots then
			local picked = model.slotByName[windowState.upgradeSlot or ""]
			if picked and #picked.entries == 0 then picked = nil end
			drawSlots(model, picked and picked.name)
			drawUpgrades(model, picked)
		else
			local picked = model.placeByName[windowState.upgradePlace or ""]
			drawPlaces(model, picked and picked.name)
			drawUpgrades(model, picked)
		end
		if state.isListScrollToTop then
			placesArea:ScrollToTop()
			state.isListScrollToTop = nil
		end
	end
	return view, draw
end
