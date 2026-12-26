-- The Tools tab: the Forever Export tools on the left and macro find and replace on the right. A button that cannot
-- work now stays visible and dimmed, with the reason next to it.

local _, Planner = ...
local Style = Planner.Style
local buttonMinWidth = 132
-- The left column is as wide as its tools need; the macro card takes the rest.
local leftWidth = 488
local matchRowHeight = 84
-- After a replace, "Changed 2 macros." and Undo stay this long.
local undoSeconds = 30

-- Why each tool cannot run now, or nil when it can. state: inCombat, isSorting,
-- isMailboxOpen, recipientName, isSelfRecipient, mailGearCount, findText, matchCount, checkedCount.
function Planner.ToolBlockers(state)
	local attachBlocker
	if state.recipientName == "" then
		attachBlocker = "Type a character name"
	elseif state.inCombat then
		attachBlocker = "Not in combat"
	elseif state.isSelfRecipient then
		attachBlocker = "That is this character"
	elseif not state.isMailboxOpen then
		attachBlocker = "Open a mailbox first"
	elseif state.mailGearCount == 0 then
		attachBlocker = "No gear to mail"
	end
	local replaceBlocker
	if strtrim(state.findText or "") == "" then
		replaceBlocker = "Type what to find"
	elseif (state.matchCount or 0) == 0 then
		replaceBlocker = "No macro has this text"
	elseif state.inCombat then
		replaceBlocker = "Not in combat"
	elseif (state.checkedCount or 0) == 0 then
		replaceBlocker = "Tick a macro to change"
	end
	return {
		sortBags = state.inCombat and "Not in combat" or state.isSorting and "Sorting now" or nil,
		attachMail = attachBlocker,
		replaceMacros = replaceBlocker,
	}
end

local function setButtonLabel(button, text)
	button:SetLabel(text)
	button:SetWidth(math.max(buttonMinWidth, button:GetWidth()))
end

-- One tool: icon, name with its chat command, what it does, the reason line and the button. Its height
-- follows its text (see layoutTool); the icon and the button sit in the middle of it.
local function createTool(parent, spec)
	local tool = CreateFrame("Frame", nil, parent)
	tool.icon = Style.Icon(tool, 36)
	tool.icon:SetIcon(spec.icon)
	tool.icon:SetPoint("LEFT")
	tool.name = Style.Text(tool, Style.size.body, "text", true)
	tool.name:SetPoint("TOPLEFT", 50, -16)
	tool.name:SetHeight(20)
	tool.name:SetText(spec.name)
	Style.CommandChip(tool, spec.command):SetPoint("LEFT", tool.name, "RIGHT", 8, 0)
	tool.button = Style.Button(tool, spec.buttonText, "secondary", spec.onClick)
	setButtonLabel(tool.button, spec.buttonText)
	tool.button:SetPoint("RIGHT")
	Style.SetTooltip(tool.button, function() return tool.tooltip or spec.tooltip end)
	tool.description = Style.Wrap(Style.Text(tool, Style.size.body, "textDim"))
	tool.description:SetText(spec.description)
	tool.reason = Style.StatusLine(tool)
	tool.reason:SetPoint("TOPLEFT", tool.description, "BOTTOMLEFT", 0, -8)
	tool.reason:SetPoint("TOPRIGHT", tool.description, "BOTTOMRIGHT", 0, -8)
	return tool
end

-- 16 above the name, the name (20), 4, the description (it ends 16 before the button), the reason line when
-- shown (8 + 22), and 16 under it.
local function layoutTool(tool)
	tool.description:ClearAllPoints()
	tool.description:SetPoint("TOPLEFT", tool, "TOPLEFT", 50, -40)
	tool.description:SetPoint("TOPRIGHT", tool, "TOPRIGHT", -(tool.button:GetWidth() + 16), -40)
	local height = 16 + 20 + 4 + tool.description:GetStringHeight() + (tool.reason:IsShown() and 30 or 0) + 16
	tool:SetHeight(height)
	return height
end

local function divider(parent, anchor)
	local line = Style.Hairline(parent)
	line:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT")
	line:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT")
end

local function setBlocker(tool, blocker)
	tool.button:SetEnabled(blocker == nil)
	tool.reason:Set(blocker, "amber", "lock")
end

-- "|" starts an escape code in a font string; macro text shows as typed.
local function plainText(text)
	return (text:gsub("|", "||"))
end

----------------------------------------------------------------------------------------------------
-- Macros: find and replace
----------------------------------------------------------------------------------------------------
-- One matching macro: checkbox, icon, name and scope, and the first changed line before and after, with the
-- found text struck through on a red tint and the new text on a gold tint.
local function createMatchRowParts(row, onToggle)
	row.checkbox = Style.Checkbox(row, function(isChecked) onToggle(row.match, isChecked) end)
	row.checkbox:SetPoint("TOPLEFT", 0, -8)
	row.icon = Style.Icon(row, 32)
	row.icon:SetPoint("TOPLEFT", 32, -6)
	row.name = Style.Text(row, Style.size.body)
	row.name:SetPoint("TOPLEFT", 76, -6)
	row.name:SetPoint("RIGHT", -8, 0)
	row.name:SetHeight(20)
	row.measure = Style.Text(row, Style.size.body)
	row.measure:Hide()
	for _, lineKey in ipairs({ "oldLine", "newLine" }) do
		local line = Style.Text(row, Style.size.body, "textDim")
		line:SetPoint("TOPLEFT", 76, lineKey == "oldLine" and -32 or -56)
		line:SetPoint("RIGHT", -8, 0)
		line:SetHeight(20)
		row[lineKey] = line
		row[lineKey .. "Tint"] = Style.Fill(row, "ARTWORK", lineKey == "oldLine" and "redHi" or "gold", lineKey == "oldLine" and 0.14 or 0.18)
	end
	row.strike = Style.Fill(row, "OVERLAY", "redHi", 0.9)
	row.strike:SetHeight(1)
	local line = Style.Hairline(row)
	line:SetPoint("BOTTOMLEFT")
	line:SetPoint("BOTTOMRIGHT")
	Style.AddHighlight(row, 0.04)
	-- A click anywhere on the row ticks it, like a click on the box.
	row:SetScript("OnClick", function(self)
		if not self.checkbox:IsEnabled() then return end
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		self.checkbox:SetChecked(not self.checkbox:GetChecked())
		onToggle(self.match, self.checkbox:GetChecked())
	end)
	row:HookScript("OnEnter", function(self)
		local match = self.match
		-- A macro too long after the change cannot be ticked: no hover, only its tooltip.
		self.highlight:SetShown(self.checkbox:IsEnabled())
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText(match.macro.name, 1, 1, 1)
		GameTooltip:AddLine("After the change:", Style.color.gold[1], Style.color.gold[2], Style.color.gold[3])
		for bodyLine in (match.newBody .. "\n"):gmatch("(.-)\n") do
			GameTooltip:AddLine(plainText(bodyLine), Style.color.textDim[1], Style.color.textDim[2], Style.color.textDim[3])
		end
		Style.ShowTooltip()
	end)
	row:SetScript("OnLeave", function() GameTooltip:Hide() end)
	-- The box is part of the row: the row stays lit under it.
	row.checkbox:HookScript("OnEnter", function()
		if not row.checkbox:IsEnabled() then return end
		row.highlight:SetShown(true)
		row:LockHighlight()
	end)
	row.checkbox:HookScript("OnLeave", function() row:UnlockHighlight() end)
end

-- Places a tint (and the strike line) behind the part of a line from prefix to prefix + part. Hidden when the
-- part does not fit in the shown width.
local function placeTint(row, line, tint, prefix, part)
	row.measure:SetText(plainText(prefix))
	local x = prefix == "" and 0 or row.measure:GetStringWidth()
	row.measure:SetText(plainText(part))
	local width = row.measure:GetStringWidth()
	local fits = part ~= "" and x + width <= line:GetWidth()
	tint:SetShown(fits)
	if fits then
		tint:ClearAllPoints()
		tint:SetPoint("TOPLEFT", line, "TOPLEFT", x - 2, 1)
		tint:SetSize(width + 4, 20)
	end
	return fits, x, width
end

local function fillMatchRow(row, data)
	local match, findLength = data.match, #data.findText
	row.match = match
	row.checkbox:SetChecked(data.isChecked)
	row.checkbox:SetEnabled(not match.isTooLong)
	row.icon:SetIcon(match.macro.icon)
	local meta = match.macro.isCharacter and "this character" or "all characters"
	if match.isTooLong then
		meta = Style.Colorize("amber", string.format("too long after the change (%d of %d)", #match.newBody, Planner.macroMaxLength))
	elseif match.changedLineCount > 1 then
		meta = meta .. " · " .. match.changedLineCount .. " lines change"
	end
	row.name:SetText(plainText(match.macro.name) .. Style.Colorize("textDim", " · " .. meta))
	local prefix = match.oldLine:sub(1, match.foundAt - 1)
	local found = match.oldLine:sub(match.foundAt, match.foundAt + findLength - 1)
	local suffix = match.oldLine:sub(match.foundAt + findLength)
	row.oldLine:SetText(plainText(prefix) .. Style.Colorize("redHi", plainText(found)) .. plainText(suffix))
	row.newLine:SetText(plainText(prefix) .. Style.Colorize("goldHover", plainText(data.replaceText)) .. plainText(suffix))
	local fits, x, width = placeTint(row, row.oldLine, row.oldLineTint, prefix, found)
	row.strike:SetShown(fits)
	if fits then
		row.strike:ClearAllPoints()
		row.strike:SetPoint("LEFT", row.oldLine, "TOPLEFT", x, -10)
		row.strike:SetWidth(width)
	end
	placeTint(row, row.newLine, row.newLineTint, prefix, data.replaceText)
end

-- The gear the macros use that this character no longer has, with the plan's item for that slot now.
local function findGearBanner(macros)
	local _, classFile = UnitClass("player")
	-- The spec's plan, else the class's plan: a macro naming the plan's old gear is worth the banner either way.
	local bands = Planner.GearBands(classFile, Planner.DetectSpecName()) or Planner.GearBands(classFile, nil)
	if not bands then return nil end
	-- Only gear of bands you have passed: a macro written ahead for a later piece is not about gear you lost.
	local level = UnitLevel("player")
	local itemByName = {}
	for _, band in ipairs(bands) do
		if band.maxLevel < level then
			for _, item in ipairs(band.items) do
				itemByName[item.name:lower()] = item
				local clientName = C_Item.GetItemInfo(item.itemID)
				if clientName then itemByName[clientName:lower()] = item end
			end
		end
	end
	local ownership = Planner.CollectOwnership({})
	local ownedIDs = {}
	for itemID in pairs(ownership.equipped) do ownedIDs[itemID] = true end
	for itemID, count in pairs(ownership.bags) do if count > 0 then ownedIDs[itemID] = true end end
	for itemID, count in pairs(ownership.bank) do if count > 0 then ownedIDs[itemID] = true end end
	local currentIndex = Planner.CurrentBandIndex(bands, UnitLevel("player"))
	local currentBand = currentIndex and bands[currentIndex]
	-- The plan's newest item for the slot that you own: your band's first, then the bands before it. None while
	-- the old item is still planned, and none you do not have yet (a macro with it would not work).
	local function replacementFor(item)
		if not currentBand then return nil end
		for _, candidate in ipairs(currentBand.items) do
			if candidate.itemID == item.itemID then return nil end
		end
		for bandIndex = currentIndex, 1, -1 do
			for _, candidate in ipairs(bands[bandIndex].items) do
				if candidate.slot == item.slot and candidate.itemID ~= item.itemID and ownedIDs[candidate.itemID] then return candidate end
			end
		end
	end
	return Planner.MacroGearBanner(macros, itemByName, ownedIDs, replacementFor)
end

local function itemNameOf(item)
	return C_Item.GetItemInfo(item.itemID) or item.name
end

local function coloredItemName(item)
	local _, _, quality = C_Item.GetItemInfo(item.itemID)
	local qualityColor = quality and ITEM_QUALITY_COLORS[quality]
	local name = itemNameOf(item)
	if qualityColor then
		return string.format("|cff%02x%02x%02x%s|r", qualityColor.r * 255 + 0.5, qualityColor.g * 255 + 0.5, qualityColor.b * 255 + 0.5, name)
	end
	return Style.Colorize("gold", name)
end

local function buildMacroCard(card)
	local caption = Style.Caption(card, "Macros: find and replace")
	caption:SetPoint("TOPLEFT", 16, -16)
	Style.CommandChip(card, "/fp macros"):SetPoint("TOPRIGHT", -16, -12)

	local checkedByKey = {}
	local lastChange -- { changed, token } for the result line and Undo
	local refresh

	local banner = CreateFrame("Frame", nil, card)
	banner:SetHeight(72)
	Style.RoundedFill(banner, Style.radius.control):SetColor("gold", 0.06)
	banner.icon = Style.Icon(banner, 32)
	banner.icon:SetPoint("LEFT", 14, 0)
	banner.fillButton = Style.Button(banner, "Fill in", "quiet", function()
		checkedByKey = {}
		banner.findBox:SetText(itemNameOf(banner.data.item))
		banner.replaceBox:SetText(itemNameOf(banner.data.replacement))
	end)
	banner.fillButton:SetPoint("RIGHT", -14, 0)
	banner.text = Style.Wrap(Style.Text(banner, Style.size.body), 2)
	banner.text:SetPoint("LEFT", banner.icon, "RIGHT", 12, 0)
	banner.text:SetPoint("RIGHT", banner.fillButton, "LEFT", -12, 0)

	local findLabel = Style.Text(card, Style.size.body, "textDim")
	findLabel:SetText("Find")
	local findBox = Style.EditBox(card, "Item name or any text")
	local replaceLabel = Style.Text(card, Style.size.body, "textDim")
	replaceLabel:SetText("Replace with")
	local replaceBox = Style.EditBox(card, "New text, or empty to delete it")
	banner.findBox, banner.replaceBox = findBox, replaceBox

	local matchesCaption = Style.Caption(card, "")
	local selectedText = Style.Text(card, Style.size.caption, "textDim")
	selectedText:SetJustifyH("RIGHT")
	local listTop = Style.Hairline(card)

	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(matchRowHeight)
	view:SetElementInitializer("Button", function(row, data)
		if not row.checkbox then
			createMatchRowParts(row, function(match, isChecked)
				checkedByKey[Planner.MacroKey(match.macro)] = isChecked
				refresh()
			end)
		end
		fillMatchRow(row, data)
	end)
	local listArea = CreateFrame("Frame", nil, card)
	listArea:SetPoint("BOTTOMRIGHT", -8, 72)
	local scrollBox = Style.ScrollList(listArea, view)
	local listMessage = Style.Wrap(Style.Text(card, Style.size.body, "textDim"))
	listMessage:SetJustifyH("CENTER")
	listMessage:SetPoint("TOPLEFT", listArea, "TOPLEFT", 16, -24)
	listMessage:SetPoint("TOPRIGHT", listArea, "TOPRIGHT", -16, -24)

	local footerLine = Style.Hairline(card)
	footerLine:SetPoint("BOTTOMLEFT", 16, 64)
	footerLine:SetPoint("BOTTOMRIGHT", -16, 64)
	local replaceButton
	replaceButton = Style.Button(card, "Replace in 0 macros", "primary", function()
		local checkedMatches = {}
		for _, match in ipairs(card.matches or {}) do
			if card.isChecked(match) and not match.isTooLong then checkedMatches[#checkedMatches + 1] = match end
		end
		local changed, reason = Planner.ReplaceInMacros(checkedMatches)
		if not changed then
			Planner.Print("macros cannot change now: " .. reason .. ".")
			return
		end
		local token = {}
		lastChange = { changed = changed, token = token }
		refresh()
		C_Timer.After(undoSeconds, function()
			if lastChange and lastChange.token == token then
				lastChange = nil
				refresh()
			end
		end)
	end)
	replaceButton:SetPoint("BOTTOMRIGHT", -16, 16)
	Style.SetTooltip(replaceButton, function() return card.replaceTooltip end)
	local footer = Style.StatusLine(card)
	footer:SetPoint("BOTTOMLEFT", 16, 21)
	footer:SetPoint("RIGHT", replaceButton, "LEFT", -16, 0)
	local undoLink = Style.Link(card, "Undo", nil, function()
		if InCombatLockdown() then
			Planner.Print("macros cannot change now: Not in combat.")
			return
		end
		local restoredCount = Planner.UndoMacroChanges(lastChange and lastChange.changed or {})
		Planner.Print(restoredCount == 1 and "1 macro is back as it was." or restoredCount .. " macros are back as they were.")
		lastChange = nil
		refresh()
	end)

	function card.isChecked(match)
		local key = Planner.MacroKey(match.macro)
		if checkedByKey[key] ~= nil then return checkedByKey[key] end
		return match.macro.isCharacter
	end

	-- Places the parts from the top; the banner only when it shows.
	local function layout(hasBanner)
		local y = 48
		banner:ClearAllPoints()
		if hasBanner then
			banner:SetPoint("TOPLEFT", 16, -y)
			banner:SetPoint("TOPRIGHT", -16, -y)
			y = y + 72 + 16
		end
		for _, pair in ipairs({ { findLabel, findBox }, { replaceLabel, replaceBox } }) do
			pair[1]:ClearAllPoints()
			pair[1]:SetPoint("TOPLEFT", 16, -(y + 7))
			pair[2]:ClearAllPoints()
			pair[2]:SetPoint("TOPLEFT", 128, -y)
			pair[2]:SetPoint("TOPRIGHT", -16, -y)
			y = y + 32 + 10
		end
		y = y + 8
		matchesCaption:ClearAllPoints()
		matchesCaption:SetPoint("TOPLEFT", 16, -y)
		selectedText:ClearAllPoints()
		selectedText:SetPoint("TOPRIGHT", -16, -y)
		listTop:ClearAllPoints()
		listTop:SetPoint("TOPLEFT", 16, -(y + 24))
		listTop:SetPoint("TOPRIGHT", -16, -(y + 24))
		listArea:SetPoint("TOPLEFT", 16, -(y + 26))
	end

	function refresh()
		local findText, replaceText = findBox:GetText(), replaceBox:GetText()
		local macros = Planner.ReadMacros()
		local bannerData = findGearBanner(macros)
		banner:SetShown(bannerData ~= nil)
		banner.data = bannerData
		if bannerData then
			banner.icon:SetIcon(C_Item.GetItemIconByID(bannerData.item.itemID))
			-- Short, so "Use ...?" stays on the banner's two lines.
			banner.text:SetText(string.format("%s is gone (%s). Use %s?", coloredItemName(bannerData.item),
				bannerData.macroCount == 1 and "1 macro" or (bannerData.macroCount .. " macros"), coloredItemName(bannerData.replacement)))
		end
		layout(bannerData ~= nil)

		local matches = Planner.FindMacroMatches(macros, findText, replaceText)
		card.matches = matches
		local rows, checkedCount = {}, 0
		for _, match in ipairs(matches) do
			local isChecked = card.isChecked(match) and not match.isTooLong
			if isChecked then checkedCount = checkedCount + 1 end
			rows[#rows + 1] = { match = match, isChecked = isChecked, findText = findText, replaceText = replaceText }
		end
		local signatureParts = {}
		for _, row in ipairs(rows) do signatureParts[#signatureParts + 1] = Planner.MacroKey(row.match.macro) end
		Style.ShowListData(scrollBox, table.concat(signatureParts, "\n"), rows, function() return CreateDataProvider(rows) end, fillMatchRow)
		local hasFind = strtrim(findText) ~= ""
		matchesCaption:SetText((#matches == 1 and "1 macro matches" or #matches .. " macros match"):upper())
		matchesCaption:SetShown(hasFind)
		selectedText:SetText(checkedCount .. " selected")
		selectedText:SetShown(#matches > 0)
		listMessage:SetShown(#matches == 0)
		listMessage:SetText(hasFind and string.format('No macro has "%s".', plainText(findText))
			or "Searches this character's and account macros")

		local blockers = Planner.ToolBlockers({ inCombat = InCombatLockdown(), findText = findText, matchCount = #matches, checkedCount = checkedCount })
		local blocker = blockers.replaceMacros
		replaceButton:SetLabel(checkedCount == 1 and "Replace in 1 macro" or "Replace in " .. checkedCount .. " macros")
		replaceButton:SetEnabled(blocker == nil)
		card.replaceTooltip = blocker
		undoLink:Hide()
		if lastChange and #lastChange.changed == 0 then
			footer:Set("Not changed: the macros changed since. Check the list.", "amber", "lock")
		elseif lastChange then
			local changedCount = #lastChange.changed
			footer:Set(changedCount == 1 and "Changed 1 macro." or "Changed " .. changedCount .. " macros.", "green", "check")
			undoLink:ClearAllPoints()
			undoLink:SetPoint("LEFT", footer, "LEFT", 22 + footer.label:GetStringWidth() + 10, 0)
			undoLink:SetShown(changedCount > 0)
		elseif blocker and hasFind then
			footer:Set(blocker, "amber", "lock")
		else
			footer:Set(nil)
		end
	end

	findBox:HookScript("OnTextChanged", function(_, isUserInput)
		-- New text to find: the ticks start over from the defaults.
		if isUserInput then checkedByKey = {} end
		refresh()
	end)
	replaceBox:HookScript("OnTextChanged", function() refresh() end)
	return refresh
end

----------------------------------------------------------------------------------------------------
-- The tab
----------------------------------------------------------------------------------------------------
function Planner.BuildToolsTab(panel)
	local aiCard, bagsCard, macroCard = Style.Card(panel), Style.Card(panel), Style.Card(panel)
	aiCard:SetPoint("TOPLEFT")
	aiCard:SetWidth(leftWidth)
	bagsCard:SetPoint("TOPLEFT", aiCard, "BOTTOMLEFT", 0, -16)
	bagsCard:SetPoint("BOTTOMLEFT")
	bagsCard:SetWidth(leftWidth)
	macroCard:SetPoint("TOPLEFT", leftWidth + 16, 0)
	macroCard:SetPoint("BOTTOMRIGHT")

	local function addCaption(card, text)
		Style.Caption(card, text):SetPoint("TOPLEFT", 16, -16)
	end
	local function place(tool, card, y)
		tool:ClearAllPoints()
		tool:SetPoint("TOPLEFT", card, "TOPLEFT", 16, y)
		tool:SetPoint("TOPRIGHT", card, "TOPRIGHT", -16, y)
	end

	addCaption(aiCard, "AI chat")
	local exportTool = createTool(aiCard, {
		icon = "Interface\\Icons\\INV_Scroll_03", name = "Character export", command = "/fe", buttonText = "Copy for AI chat",
		description = "Quests, gear, talents, bags, bank and macros as text.",
		onClick = function() Planner.ShowExport() end,
	})
	-- Or one part of it: a small button per part, wrapped to the card's width.
	local partsCaption = Style.Text(aiCard, Style.size.caption, "textDim")
	partsCaption:SetText("Or only one part")
	local partChips = {}
	for _, part in ipairs(Planner.exportParts) do
		local chip = CreateFrame("Button", nil, aiCard)
		chip:SetHeight(28)
		Style.ButtonFace(chip)
		local icon = Style.Icon(chip, 18)
		icon:SetIcon(part.icon)
		icon:SetPoint("LEFT", 6, 0)
		local name = Style.Text(chip, Style.size.body, "text")
		name:SetText(part.name)
		name:SetPoint("LEFT", 32, 0)
		local command = Style.Text(chip, Style.size.caption, "textDim")
		command:SetText("/fe " .. part.key)
		command:SetPoint("LEFT", name, "RIGHT", 8, 0)
		chip:SetWidth(32 + name:GetStringWidth() + 8 + command:GetStringWidth() + 12)
		chip:SetScript("OnClick", function()
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			Planner.ShowExport(part.key)
		end)
		Style.SetTooltip(chip, function() return part.name, part.tooltip end)
		partChips[#partChips + 1] = chip
	end
	-- Places the caption and chips from `top` down; returns their height with 16 under them.
	local function layoutPartChips(top)
		partsCaption:ClearAllPoints()
		partsCaption:SetPoint("TOPLEFT", aiCard, "TOPLEFT", 66, top)
		local rowWidth, x, y = aiCard:GetWidth() - 66 - 16, 0, top - 26
		for _, chip in ipairs(partChips) do
			if x > 0 and x + chip:GetWidth() > rowWidth then x, y = 0, y - 36 end
			chip:ClearAllPoints()
			chip:SetPoint("TOPLEFT", aiCard, "TOPLEFT", 66 + x, y)
			x = x + chip:GetWidth() + 8
		end
		return top - y + 28 + 16
	end

	addCaption(bagsCard, "Bags and mail")
	local sortTool = createTool(bagsCard, {
		icon = "Interface\\Icons\\INV_Misc_Bag_08", name = "Sort gear by level", command = "/fe sort", buttonText = "Sort my bags",
		description = "Gear first, lowest level first.",
		tooltip = "Then by slot. Profession bags stay as they are.",
		onClick = Planner.SortBags,
	})
	divider(bagsCard, sortTool)

	-- The mail tool: name, description and reason line next to the button, then the recipient under them.
	local mailTool = createTool(bagsCard, {
		icon = "Interface\\Icons\\INV_Letter_15", name = "Mail gear to an alt", command = "/fe mail", buttonText = "Attach items",
		description = "Puts the lowest-level gear in your bags into the mail, up to 12 items.",
		onClick = function(button) Planner.AttachNextBand(strtrim(button:GetParent().recipientBox:GetText())) end,
	})
	local recipientBox = Style.EditBox(mailTool, "Send to: character name")
	mailTool.recipientBox = recipientBox
	-- What goes into the next mail, as a row of icons (up to 12) under the text.
	local mailIcons = {}
	local mailIconSize, mailIconGap = 22, 4
	for index = 1, 12 do
		local icon = Style.Icon(mailTool, mailIconSize)
		icon:EnableMouse(true)
		icon:SetScript("OnEnter", function(self)
			if not self.itemID then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetItemByID(self.itemID)
			GameTooltip:Show()
		end)
		icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
		Planner.SearchItemOnRightClick(icon)
		mailIcons[index] = icon
	end
	local mailIconCount = 0

	local function layoutMailTool()
		local height = layoutTool(mailTool)
		mailTool.icon:ClearAllPoints()
		mailTool.icon:SetPoint("TOPLEFT", 0, -(height - 36) / 2)
		mailTool.button:ClearAllPoints()
		mailTool.button:SetPoint("TOPRIGHT", 0, -(height - 32) / 2)
		local iconsHeight = mailIconCount > 0 and (mailIconSize + 8) or 0
		for index, icon in ipairs(mailIcons) do
			icon:SetShown(index <= mailIconCount)
			icon:ClearAllPoints()
			icon:SetPoint("TOPLEFT", 50 + (index - 1) * (mailIconSize + mailIconGap), -(height - 8))
		end
		recipientBox:ClearAllPoints()
		recipientBox:SetPoint("TOPLEFT", 50, -(height - 4 + iconsHeight))
		recipientBox:SetPoint("TOPRIGHT", 0, -(height - 4 + iconsHeight))
		mailTool:SetHeight(height - 4 + iconsHeight + 32 + 16)
	end

	local auctionCaption = Style.Caption(bagsCard, "Auction House")
	local quickTool = createTool(bagsCard, {
		icon = "Interface\\Icons\\INV_Misc_Coin_02", name = "Quick Buy", command = "/fp buy", buttonText = "Open Quick Buy",
		description = "Buys one item under your price until you have the number you want. Each press of the button or its key searches AH or buys.",
		tooltip = "Set its key in Options > Keybindings > Fika. Away from AH the window says to open it.",
		onClick = function() Planner.ShowQuickBuy() end,
	})
	setBlocker(quickTool, nil)

	local function relayout()
		place(exportTool, aiCard, -40)
		local exportHeight = layoutTool(exportTool)
		aiCard:SetHeight(40 + exportHeight + layoutPartChips(-(40 + exportHeight)))
		place(sortTool, bagsCard, -40)
		place(mailTool, bagsCard, -40 - layoutTool(sortTool))
		layoutMailTool()
		local captionY = -40 - layoutTool(sortTool) - mailTool:GetHeight() - 8
		auctionCaption:ClearAllPoints()
		auctionCaption:SetPoint("TOPLEFT", 16, captionY)
		place(quickTool, bagsCard, captionY - 24)
		layoutTool(quickTool)
	end
	-- Wrapped text gets taller when the window gets narrower.
	panel:SetScript("OnSizeChanged", relayout)

	local mailGearCount = 0
	local function refreshMailButton()
		local recipientName = strtrim(recipientBox:GetText())
		local blockers = Planner.ToolBlockers({
			recipientName = recipientName, isSelfRecipient = Planner.IsThisCharacter(recipientName),
			isMailboxOpen = Planner.isMailboxOpen, mailGearCount = mailGearCount, inCombat = InCombatLockdown(),
		})
		setBlocker(mailTool, blockers.attachMail)
	end
	-- Saved as it is typed: a redraw (a bag change, the mailbox opening) fills the box from the saved name.
	recipientBox:HookScript("OnTextChanged", function(self, isUserInput)
		if isUserInput then
			local recipientName = strtrim(self:GetText())
			ForeverPlannerDB.mailRecipient = recipientName ~= "" and recipientName or nil
		end
		refreshMailButton()
		relayout()
	end)

	local refreshMacros = buildMacroCard(macroCard)

	return function()
		local bandStart, bandEnd, bandGear = Planner.NextMailBand()
		mailGearCount = bandStart and #bandGear or 0
		mailIconCount = mailGearCount
		for index, gear in ipairs(bandGear) do
			mailIcons[index].itemID = gear.itemID
			mailIcons[index]:SetIcon(C_Item.GetItemIconByID(gear.itemID), select(3, C_Item.GetItemInfo(gear.itemID)))
		end
		local isSorting = Planner.IsSortingBags()
		local blockers = Planner.ToolBlockers({
			inCombat = InCombatLockdown(), isMailboxOpen = Planner.isMailboxOpen, recipientName = "", mailGearCount = mailGearCount, isSorting = isSorting,
		})
		-- A status line starts shown; the export never has a reason, and a shown line would add to its height.
		setBlocker(exportTool, nil)
		setBlocker(sortTool, blockers.sortBags)
		setButtonLabel(sortTool.button, isSorting and "Sorting..." or "Sort my bags")


		if not recipientBox:HasFocus() then recipientBox:SetText(ForeverPlannerDB.mailRecipient or "") end
		setButtonLabel(mailTool.button, mailGearCount == 1 and "Attach 1 item" or "Attach " .. mailGearCount .. " items")
		mailTool.tooltip = not bandStart and "No gear to mail" or nil
		refreshMailButton()
		relayout()
		refreshMacros()
	end
end
