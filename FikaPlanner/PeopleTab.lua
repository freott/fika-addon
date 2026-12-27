-- The People tab: players to remember, with tags and a note, whether they are online, a search and a filter, and
-- the editor popup. The data and the sharing are in People.lua, the online status in PeopleOnline.lua.
local _, Planner = ...
local Style = Planner.Style

-- The right column fits Checking, Whisper and Edit side by side.
local nameColumnWidth, rightColumnWidth, classRingSize = 210, 270, 32
local editorWidth = 560
local rowPadding = 12

local function dayText(at)
	return (date("%d %b", at):gsub("^0", ""))
end

local function agoText(at) return Planner.PeopleAgoText(at) end
local statusColors = { online = "green", offline = "faint", seen = "textDim" }

-- A round class icon in a ring of the class color, as on the Characters tab.
local function createClassRing(parent)
	local ring = parent:CreateTexture(nil, "ARTWORK", nil, 1)
	ring:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	ring:SetSize(classRingSize, classRingSize)
	local icon = parent:CreateTexture(nil, "ARTWORK", nil, 2)
	icon:SetSize(classRingSize - 4, classRingSize - 4)
	icon:SetPoint("CENTER", ring, "CENTER")
	local mask = parent:CreateMaskTexture()
	mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetAllPoints(icon)
	icon:AddMaskTexture(mask)
	function ring:SetClass(classFile)
		local classColor = classFile and RAID_CLASS_COLORS[classFile]
		self:SetShown(classColor ~= nil)
		icon:SetShown(classColor ~= nil)
		if not classColor then return end
		self:SetVertexColor(classColor.r, classColor.g, classColor.b)
		local classAtlas = Planner.ClassAtlas(classFile)
		if classAtlas then icon:SetAtlas(classAtlas) else icon:SetTexture("Interface\\Icons\\INV_Misc_Book_11") end
	end
	return ring
end

-- Places chips from the top left of parent in lines no wider than width; returns the height used.
local function layoutChips(chips, parent, width, top)
	local x, y = 0, top or 0
	for _, chip in ipairs(chips) do
		if chip:IsShown() then
			local chipWidth = chip:GetWidth()
			if x > 0 and x + chipWidth > width then x, y = 0, y + 30 end
			chip:ClearAllPoints()
			chip:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
			x = x + chipWidth + 6
		end
	end
	return x > 0 and (y - (top or 0) + 24) or (y - (top or 0))
end

----------------------------------------------------------------------------------------------------
-- The editor popup
----------------------------------------------------------------------------------------------------
local editor
local function createEditor(panel)
	local popup = CreateFrame("Frame", nil, panel)
	popup:SetFrameLevel(panel:GetFrameLevel() + 60)
	popup:EnableMouse(true)
	popup:SetWidth(editorWidth)
	popup:SetPoint("TOP", panel, "TOP", 0, -40)
	Style.Popover(popup)
	popup:Hide()

	popup.title = Style.Text(popup, Style.size.title, "title", true)
	popup.title:SetPoint("TOPLEFT", 20, -18)

	local function label(text, y)
		local fontString = Style.Text(popup, Style.size.caption, "textDim")
		fontString:SetPoint("TOPLEFT", 20, y)
		fontString:SetText(text)
		return fontString
	end
	label("Name", -56)
	popup.nameBox = Style.EditBox(popup, "First and last name")
	popup.nameBox:SetMaxLetters(Planner.peopleLimits.name)
	popup.nameBox:SetPoint("TOPLEFT", 20, -76)
	popup.targetButton = Style.Button(popup, "Use target", "secondary", function()
		local person = Planner.PersonFromUnit("target")
		if not person then return end
		popup.person = person
		popup.nameBox:SetText(person.name)
	end)
	popup.targetButton:SetPoint("TOPRIGHT", -20, -76)
	popup.nameBox:SetPoint("RIGHT", popup.targetButton, "LEFT", -8, 0)
	Style.SetTooltip(popup.targetButton, function()
		return "Use target", "Fills in the name, class and level of the player you target."
	end)

	label("Tags", -124)
	popup.tagsBox = Style.EditBox(popup, "Crafter, Portals")
	popup.tagsBox:SetPoint("TOPLEFT", 20, -144)
	popup.tagsBox:SetPoint("TOPRIGHT", -20, -144)
	popup.tagChipArea = CreateFrame("Frame", nil, popup)
	popup.tagChipArea:SetPoint("TOPLEFT", popup.tagsBox, "BOTTOMLEFT", 0, -8)
	popup.tagChipArea:SetPoint("RIGHT", -20, 0)
	popup.tagChips = {}

	popup.noteLabel = label("Note", -200)
	popup.noteBox = Style.EditBox(popup, "What they do, where to find them")
	popup.noteBox:SetMultiLine(true)
	popup.noteBox:SetHeight(104)
	popup.noteBox:SetTextInsets(12, 12, 8, 8)
	popup.noteBox:SetMaxLetters(Planner.peopleLimits.note)
	popup.noteBox:SetScript("OnEnterPressed", nil)
	popup.noteHint = Style.Text(popup, Style.size.caption, "faint")
	popup.noteHint:SetText("Shift-click an item or recipe to link it.")

	popup.saveButton = Style.Button(popup, "Save", "primary", function() popup.Save() end)
	popup.cancelButton = Style.Button(popup, "Cancel", "quiet", function() popup:Hide() end)
	popup.deleteButton = Style.Button(popup, "Delete", "quiet", function()
		if popup.id then Planner.DeletePerson(popup.id) end
		popup:Hide()
	end)

	-- The tags in use as chips under the field: a click adds the tag.
	function popup.LayoutTags()
		local tags = Planner.PeopleTags()
		for index, tagInfo in ipairs(tags) do
			local chip = popup.tagChips[index]
			if not chip then
				chip = CreateFrame("Button", nil, popup.tagChipArea)
				chip:SetHeight(24)
				chip.face = Style.Chip(chip, "neutral")
				chip.face:SetPoint("LEFT")
				-- The hover brightens the chip's own pill, so nothing shows outside its round ends.
				chip:SetScript("OnEnter", function(self)
					self.face.pill:SetColor("white", 0.1)
					Style.SetTextColor(self.face.label, "text")
				end)
				chip:SetScript("OnLeave", function(self) self.face:Set("neutral", "+ " .. self.tag) end)
				chip:SetScript("OnClick", function(self)
					PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
					local current = Planner.ParseTags(popup.tagsBox:GetText())
					current[#current + 1] = self.tag
					local text = table.concat(Planner.ParseTags(table.concat(current, ",")), ", ")
					popup.tagsBox:SetText(text)
				end)
				popup.tagChips[index] = chip
			end
			chip.tag = tagInfo.tag
			chip.face:Set("neutral", "+ " .. tagInfo.tag)
			chip:SetWidth(chip.face:GetWidth())
			chip:Show()
		end
		for index = #tags + 1, #popup.tagChips do popup.tagChips[index]:Hide() end
		local chipsHeight = layoutChips(popup.tagChips, popup.tagChipArea, editorWidth - 40)
		popup.tagChipArea:SetHeight(math.max(1, chipsHeight))
		local noteTop = -144 - 32 - (chipsHeight > 0 and (8 + chipsHeight) or 0) - 16
		popup.noteLabel:ClearAllPoints()
		popup.noteLabel:SetPoint("TOPLEFT", 20, noteTop)
		popup.noteBox:ClearAllPoints()
		popup.noteBox:SetPoint("TOPLEFT", 20, noteTop - 20)
		popup.noteBox:SetPoint("TOPRIGHT", -20, noteTop - 20)
		popup.noteHint:ClearAllPoints()
		popup.noteHint:SetPoint("TOPLEFT", popup.noteBox, "BOTTOMLEFT", 0, -6)
		local buttonsTop = noteTop - 20 - 104 - 6 - 18 - 20
		popup.saveButton:ClearAllPoints()
		popup.saveButton:SetPoint("TOPRIGHT", -20, buttonsTop)
		popup.cancelButton:ClearAllPoints()
		popup.cancelButton:SetPoint("RIGHT", popup.saveButton, "LEFT", -8, 0)
		popup.deleteButton:ClearAllPoints()
		popup.deleteButton:SetPoint("TOPLEFT", 20, buttonsTop)
		popup:SetHeight(-buttonsTop + 32 + 20)
	end

	function popup.UpdateSave()
		popup.saveButton:SetEnabled(Planner.PersonName(popup.nameBox:GetText()) ~= nil)
	end
	popup.nameBox:HookScript("OnTextChanged", popup.UpdateSave)

	function popup.Save()
		local name = Planner.PersonName(popup.nameBox:GetText())
		if not name then return end
		-- Class, level and GUID come from a unit: they stay only while the name is that unit's.
		local person = popup.person and popup.person.name == name and popup.person or {}
		local old = popup.id and Planner.PeopleEntries()
		local oldEntry
		for _, entry in ipairs(old or {}) do
			if entry.id == popup.id then oldEntry = entry end
		end
		local keepOld = oldEntry and oldEntry.name == name
		Planner.SavePerson({ name = name, tags = Planner.ParseTags(popup.tagsBox:GetText()), note = popup.noteBox:GetText(),
			classFile = person.classFile or keepOld and oldEntry.classFile or nil, level = person.level or keepOld and oldEntry.level or nil,
			guid = person.guid or keepOld and oldEntry.guid or nil }, popup.id)
		popup:Hide()
	end

	-- id: the entry to change, or nil for a new one. person: a name, class and level to start from.
	function popup.Open(id, person)
		local entry
		for _, candidate in ipairs(Planner.PeopleEntries()) do
			if candidate.id == id then entry = candidate end
		end
		popup.id = entry and entry.id
		popup.person = person
		popup.title:SetText(entry and "Edit person" or "Add person")
		popup.nameBox:SetText(entry and entry.name or person and person.name or "")
		popup.tagsBox:SetText(entry and table.concat(entry.tags or {}, ", ") or "")
		popup.noteBox:SetText(entry and entry.note or "")
		popup.deleteButton:SetShown(entry ~= nil)
		popup.LayoutTags()
		popup.UpdateSave()
		popup:Show()
		popup.nameBox:SetFocus()
		if popup.nameBox:GetText() ~= "" then popup.noteBox:SetFocus() end
	end

	for _, box in ipairs({ popup.nameBox, popup.tagsBox, popup.noteBox }) do
		box:HookScript("OnEscapePressed", function() popup:Hide() end)
	end
	popup:SetScript("OnHide", function()
		for _, box in ipairs({ popup.nameBox, popup.tagsBox, popup.noteBox }) do box:ClearFocus() end
	end)
	Style.MakeMovable(popup)

	-- Shift-click on an item or recipe while the note has the focus puts its link in the note.
	local insertLink = Planner.Measured("hook:people link", function(link)
		if link and popup:IsShown() and popup.noteBox:HasFocus() then popup.noteBox:Insert(link) end
	end)
	if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", insertLink) end
	return popup
end

----------------------------------------------------------------------------------------------------
-- A person row: class ring, name and level; tag chips and the note; the date, who saved it, Whisper and Edit
----------------------------------------------------------------------------------------------------
local function createRow(parent)
	local row = CreateFrame("Frame", nil, parent)
	row.line = Style.Fill(row, "BORDER", "white", 0.05)
	row.line:SetHeight(1)
	row.line:SetPoint("BOTTOMLEFT", 12, 0)
	row.line:SetPoint("BOTTOMRIGHT", -12, 0)
	row.classRing = createClassRing(row)
	row.classRing:SetPoint("TOPLEFT", 16, -rowPadding)
	row.name = Style.Wrap(Style.Text(row, Style.size.body, "text"))
	row.name:SetPoint("TOPLEFT", 16 + classRingSize + 12, -rowPadding)
	row.name:SetWidth(nameColumnWidth - classRingSize - 12)
	row.detail = Style.Text(row, Style.size.caption, "textDim")
	row.detail:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -4)
	-- Online status: a dot and "Online, Orgrimmar", "Offline" or "Seen 2 h ago"; its tooltip says where it comes from.
	row.statusDot = row:CreateTexture(nil, "ARTWORK")
	row.statusDot:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	row.statusDot:SetSize(8, 8)
	row.status = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"))
	row.status:SetWidth(nameColumnWidth - classRingSize - 12 - 14)
	row.statusDot:SetPoint("RIGHT", row.status, "TOPLEFT", -6, -8)
	row.statusHover = CreateFrame("Frame", nil, row)
	row.statusHover:SetPoint("TOPLEFT", row.status, "TOPLEFT", -14, 0)
	row.statusHover:SetPoint("BOTTOMRIGHT", row.status, "BOTTOMRIGHT")
	row.statusHover:EnableMouse(true)
	Style.SetTooltip(row.statusHover, function() return row.statusInfo and row.statusInfo.text, row.statusInfo and row.statusInfo.source end)
	row.tagArea = CreateFrame("Frame", nil, row)
	row.tagArea:SetPoint("TOPLEFT", 16 + nameColumnWidth + 16, -rowPadding)
	row.tagChips = {}
	row.note = Style.Wrap(Style.Text(row, Style.size.body, "text"))
	-- Links in the note: hover shows the item, shift-click links it in chat.
	row:SetHyperlinksEnabled(true)
	row:SetScript("OnHyperlinkEnter", function(self, link)
		GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
		GameTooltip:SetHyperlink(link)
		GameTooltip:Show()
	end)
	row:SetScript("OnHyperlinkLeave", function() GameTooltip:Hide() end)
	row:SetScript("OnHyperlinkClick", function(_, link, text, button)
		local itemID = tonumber(link:match("^item:(%d+)"))
		if button == "RightButton" and itemID and Planner.SearchItemAtAuction(itemID) then return end
		HandleModifiedItemClick(text or link)
	end)
	row.added = Style.Text(row, Style.size.body, "text")
	row.added:SetPoint("TOPLEFT", row, "TOPRIGHT", -rightColumnWidth, -rowPadding)
	row.by = Style.Wrap(Style.Text(row, Style.size.caption, "textDim"))
	row.by:SetPoint("TOPLEFT", row.added, "BOTTOMLEFT", 0, -4)
	row.by:SetWidth(rightColumnWidth - 16)
	row.checkButton = Style.Button(row, "Check", "quiet", function()
		if row.entry then Planner.CheckPersonOnline(row.entry) end
	end, nil, 24)
	Style.SetTooltip(row.checkButton, function()
		return "Check if online", InCombatLockdown() and "Not in combat."
			or "Asks the game with a Who search for this name. The game may show its Who list for the answer."
	end)
	row.whisperButton = Style.Button(row, "Whisper", "quiet", function(self)
		if row.entry and ChatFrame_SendTell then ChatFrame_SendTell(row.entry.name) end
	end, nil, 24)
	Style.SetTooltip(row.whisperButton, function() return "Whisper " .. (row.entry and row.entry.name or "") end)
	row.editButton = Style.Button(row, "Edit", "quiet", function()
		if row.entry then Planner.ShowPeopleEditor(row.entry.id) end
	end, nil, 24)
	row.editButton:SetPoint("LEFT", row.whisperButton, "RIGHT", 6, 0)
	return row
end

-- Fills a row for entry at width; returns its height.
local function fillRow(row, entry, width)
	row.entry = entry
	row.classRing:SetClass(entry.classFile)
	row.name:SetText(entry.name)
	local classColor = entry.classFile and RAID_CLASS_COLORS[entry.classFile]
	if classColor then row.name:SetTextColor(classColor.r, classColor.g, classColor.b) else Style.SetTextColor(row.name, "text") end
	local className = entry.classFile and Planner.ClassName(entry.classFile)
	local detail = (entry.level and ("Level " .. entry.level) or "") .. (className and ((entry.level and " " or "") .. className) or "")
	row.detail:SetText(detail)
	row.detail:SetShown(detail ~= "")
	local nameHeight = row.name:GetStringHeight() + (detail ~= "" and (4 + 18) or 0)
	local status = Planner.PersonStatus(entry)
	row.statusInfo = status
	row.status:SetShown(status ~= nil)
	row.statusDot:SetShown(status ~= nil)
	row.statusHover:SetShown(status ~= nil)
	if status then
		row.status:ClearAllPoints()
		row.status:SetPoint("TOPLEFT", row, "TOPLEFT", 16 + classRingSize + 12 + 14, -(rowPadding + nameHeight + 4))
		row.status:SetText(status.text)
		Style.SetTextColor(row.status, statusColors[status.state])
		local dotColor = Style.color[status.state == "online" and "green" or "faint"]
		row.statusDot:SetVertexColor(dotColor[1], dotColor[2], dotColor[3])
		nameHeight = nameHeight + 4 + row.status:GetStringHeight()
	end

	local noteWidth = math.max(120, width - (16 + nameColumnWidth + 16) - rightColumnWidth - 16)
	for index, tag in ipairs(entry.tags or {}) do
		local chip = row.tagChips[index] or Style.Chip(row.tagArea, "gold")
		row.tagChips[index] = chip
		chip:Set("gold", tag)
		chip:Show()
	end
	for index = #(entry.tags or {}) + 1, #row.tagChips do row.tagChips[index]:Hide() end
	local tagsHeight = layoutChips(row.tagChips, row.tagArea, noteWidth)
	row.tagArea:SetSize(noteWidth, math.max(1, tagsHeight))
	row.note:ClearAllPoints()
	row.note:SetPoint("TOPLEFT", row.tagArea, "TOPLEFT", 0, -(tagsHeight > 0 and (tagsHeight + 8) or 0))
	row.note:SetWidth(noteWidth)
	row.note:SetText(entry.note or "")
	local hasNote = (entry.note or "") ~= ""
	row.note:SetShown(hasNote)
	local noteHeight = tagsHeight + (hasNote and ((tagsHeight > 0 and 8 or 0) + row.note:GetStringHeight()) or 0)

	row.added:SetText(dayText(entry.at))
	row.by:SetText(Planner.IsOwnPerson(entry) and "by you" or ("by " .. (entry.by or "?")))
	local rightTextHeight = 20 + 4 + row.by:GetStringHeight()
	-- Check only while the guild, friend or group list does not know for sure.
	local buttonsTop = -(rowPadding + rightTextHeight + 8)
	local showsCheck = not (status and status.isSure)
	row.checkButton:SetShown(showsCheck)
	if showsCheck then
		local isPending = Planner.IsWhoPending()
		row.checkButton:SetLabel(isPending and "Checking" or "Check")
		row.checkButton:SetEnabled(not isPending and not InCombatLockdown())
		row.checkButton:ClearAllPoints()
		row.checkButton:SetPoint("TOPLEFT", row, "TOPRIGHT", -rightColumnWidth, buttonsTop)
	end
	row.whisperButton:ClearAllPoints()
	if showsCheck then
		row.whisperButton:SetPoint("LEFT", row.checkButton, "RIGHT", 6, 0)
	else
		row.whisperButton:SetPoint("TOPLEFT", row, "TOPRIGHT", -rightColumnWidth, buttonsTop)
	end
	local rightHeight = rightTextHeight + 8 + 24

	local height = rowPadding * 2 + math.max(classRingSize, nameHeight, noteHeight, rightHeight)
	row:SetHeight(height)
	return height
end

----------------------------------------------------------------------------------------------------
-- The tab
----------------------------------------------------------------------------------------------------
function Planner.BuildPeopleTab(panel)
	-- The filter: All (both off), Online, or one tag.
	local selectedTag, isOnlineOnly = nil, false
	local drawnKey

	local searchBox = Style.EditBox(panel, "Search name, tag or note")
	searchBox:SetPoint("TOPLEFT")
	searchBox:SetWidth(340)
	local addButton = Style.Button(panel, "Add", "primary", function() Planner.ShowPeopleEditor() end)
	addButton:SetPoint("TOPRIGHT")
	Style.SetTooltip(addButton, function()
		return "Add person", "Save a player with tags and a note. With a player targeted, the name, class and level fill in. You can also right-click a name and pick Save to People."
	end)
	searchBox:HookScript("OnTextChanged", function(_, isUserInput)
		if isUserInput then Planner.RefreshWindow() end
	end)

	-- The filter: All, Online, and each tag in use, most used first.
	local tagBar = CreateFrame("Frame", nil, panel)
	tagBar:SetPoint("TOPLEFT", 0, -44)
	tagBar:SetPoint("RIGHT")
	local tagButtons = {}
	local function tagButton(index)
		local button = tagButtons[index]
		if button then return button end
		button = Style.Button(tagBar, "", "quiet", function(self)
			selectedTag, isOnlineOnly = self.tag, self.isOnline or false
			Planner.RefreshWindow()
		end, nil, 24)
		tagButtons[index] = button
		return button
	end

	local card = Style.Card(panel)
	card:SetPoint("BOTTOMRIGHT", 0, 30)
	local area = Style.ScrollArea(card)
	area:SetPoint("TOPLEFT", 0, -8)
	area:SetPoint("BOTTOMRIGHT", -14, 8)
	local rows = {}
	local emptyText = Style.Wrap(Style.Text(area.content, Style.size.body, "textDim"))
	emptyText:SetPoint("TOPLEFT", 16, -12)
	emptyText:SetPoint("RIGHT", -16, 0)

	local footer = Style.StatusLine(panel, Style.size.caption)
	footer:SetPoint("BOTTOMLEFT", 0, 2)
	footer:SetPoint("RIGHT")
	footer:EnableMouse(true)
	Style.SetTooltip(footer, function()
		local peers = {}
		for name, at in pairs(Planner.PeoplePeers()) do peers[#peers + 1] = { name = name, at = at } end
		table.sort(peers, function(a, b) return a.at > b.at end)
		local lines = {}
		for index, peer in ipairs(peers) do
			if index > 12 then break end
			lines[#lines + 1] = peer.name .. ": " .. agoText(peer.at)
		end
		return "Shared list", "Everyone in your guild and your Battle.net friends in this game who have Fika Planner share one list. "
			.. "Anyone can add, change or delete. It syncs when you log in and on every change, while both are online."
			.. (#lines > 0 and ("\n\n" .. table.concat(lines, "\n")) or "")
	end)

	editor = createEditor(panel)

	card:SetScript("OnSizeChanged", function(self, width)
		if self:IsVisible() and drawnKey and not drawnKey:find(":" .. math.floor(width) .. "$") then Planner.RefreshWindow() end
	end)

	return function()
		-- Footer: who shares, and when we last heard from someone.
		local lastAt
		for _, at in pairs(Planner.PeoplePeers()) do lastAt = math.max(lastAt or 0, at) end
		footer:Set("Shared with your guild and Battle.net friends who have Fika Planner"
			.. (lastAt and (". Last sync " .. agoText(lastAt)) or ". No one else seen yet"), "faint", "info")

		Planner.AskPeopleLists()
		-- The list draws again only when an entry, a status, the minute (the "ago" texts), the filter, the search or the
		-- width changed.
		local function makeKey()
			return table.concat({ Planner.peopleVersion, Planner.peopleOnlineVersion, math.floor(time() / 60), tostring(Planner.IsWhoPending()),
				tostring(InCombatLockdown()), selectedTag or "", tostring(isOnlineOnly), searchBox:GetText(), math.floor(tagBar:GetWidth()),
				math.floor(card:GetWidth()) }, ":")
		end
		if makeKey() == drawnKey then return end
		local entries = Planner.PeopleEntries()
		local tags = Planner.PeopleTags()
		local hasSelectedTag = false
		for _, tagInfo in ipairs(tags) do
			if selectedTag and tagInfo.tag:lower() == selectedTag:lower() then hasSelectedTag = true end
		end
		if not hasSelectedTag then selectedTag = nil end

		-- Filter buttons: All, Online and the tags; with nobody saved the bar takes no room.
		local onlineCount, isOnline = 0, {}
		for _, entry in ipairs(entries) do
			local status = Planner.PersonStatus(entry)
			if status and status.state == "online" then
				onlineCount = onlineCount + 1
				isOnline[entry.id] = true
			end
		end
		local tagBarWidth = math.max(200, tagBar:GetWidth())
		local buttons = {}
		if #entries > 0 then
			local allButton = tagButton(1)
			allButton.tag, allButton.isOnline = nil, false
			allButton:SetLabel("All", tostring(#entries))
			allButton:SetActive(selectedTag == nil and not isOnlineOnly)
			local onlineButton = tagButton(2)
			onlineButton.tag, onlineButton.isOnline = nil, true
			onlineButton:SetLabel("Online", tostring(onlineCount))
			onlineButton:SetActive(isOnlineOnly)
			buttons[1], buttons[2] = allButton, onlineButton
			for index, tagInfo in ipairs(tags) do
				local button = tagButton(index + 2)
				button.tag, button.isOnline = tagInfo.tag, false
				button:SetLabel(tagInfo.tag, tostring(tagInfo.count))
				button:SetActive(selectedTag ~= nil and selectedTag:lower() == tagInfo.tag:lower())
				buttons[index + 2] = button
			end
		end
		for index, button in ipairs(tagButtons) do button:SetShown(index <= #buttons) end
		local tagBarHeight = layoutChips(buttons, tagBar, tagBarWidth)
		tagBar:SetHeight(math.max(1, tagBarHeight))
		card:ClearAllPoints()
		card:SetPoint("TOPLEFT", 0, -(44 + (tagBarHeight > 0 and (tagBarHeight + 12) or 0)))
		card:SetPoint("BOTTOMRIGHT", 0, 30)

		local shown = Planner.FilterPeople(entries, searchBox:GetText(), selectedTag)
		if isOnlineOnly then
			local onlineShown = {}
			for _, entry in ipairs(shown) do
				if isOnline[entry.id] then onlineShown[#onlineShown + 1] = entry end
			end
			shown = onlineShown
		end
		local width = math.floor(card:GetWidth() - 14)
		local y = 0
		for index, entry in ipairs(shown) do
			local row = rows[index] or createRow(area.content)
			rows[index] = row
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", 0, -y)
			row:SetPoint("RIGHT", area.content, "RIGHT")
			y = y + fillRow(row, entry, width)
			row:Show()
		end
		for index = #shown + 1, #rows do rows[index]:Hide() end
		emptyText:SetShown(#shown == 0)
		if #entries == 0 then
			emptyText:SetText("No people saved yet. Click Add, or right-click a player's name and pick Save to People.")
		elseif isOnlineOnly and #shown == 0 then
			emptyText:SetText("Nobody is known to be online. Check asks the game for one player.")
		else
			emptyText:SetText("Nobody matches.")
		end
		area:SetContentHeight(#shown == 0 and 48 or y)
		-- The selected tag can be gone (nobody has it now): the key is made after that check.
		drawnKey = makeKey()
	end
end

-- Opens the window on People with the editor: id to change an entry, person to start a new one from.
function Planner.ShowPeopleEditor(id, person)
	Planner.ShowPeopleTab()
	if editor then editor.Open(id, person) end
end
